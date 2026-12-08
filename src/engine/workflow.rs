use crate::engine::{EngineHub, GateDecision};
use crate::git;
use crate::model::*;
use crate::runner::{RunDelta, RunRequest};
use crate::worktree;
use anyhow::{anyhow, Result};
use chrono::Utc;
use regex::Regex;
use serde::Deserialize;
use std::collections::HashMap;
use std::sync::{Arc, Mutex};
use tokio::task::JoinHandle;

#[derive(Debug, Clone, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct StartWorkflowInput {
    pub template_id: String,
    #[serde(default)]
    pub project_id: String,
    pub cwd: String,
    pub goal: String,
    #[serde(default)]
    pub attached_files: Vec<String>,
    #[serde(default)]
    pub use_worktree: bool,
    #[serde(default)]
    pub board_card_id: String,
}

pub fn start_workflow(
    hub: &Arc<EngineHub>,
    input: StartWorkflowInput,
) -> Result<(WorkflowRun, JoinHandle<()>)> {
    if input.goal.trim().is_empty() {
        return Err(anyhow!("工作流目标不能为空"));
    }
    let state = hub.store.state_snapshot();
    let tpl = state
        .workflows
        .iter()
        .find(|w| w.id == input.template_id)
        .cloned()
        .ok_or_else(|| anyhow!("未找到工作流模板: {}", input.template_id))?;
    if tpl.stages.is_empty() {
        return Err(anyhow!("工作流模板「{}」尚未配置任何阶段", tpl.name));
    }

    let mut cwd = input.cwd.trim().to_string();
    let mut wt_path = String::new();
    let mut wt_branch = String::new();
    if input.use_worktree && !cwd.is_empty() {
        let wt = worktree::create(&cwd, &tpl.id)?;
        wt_path = wt.path.clone();
        wt_branch = wt.branch.clone();
        cwd = wt.path;
    }

    let now = Utc::now();
    let run = WorkflowRun {
        id: format!("wf-{}", &uuid::Uuid::new_v4().to_string()[..12]),
        template_id: tpl.id.clone(),
        template_name: tpl.name.clone(),
        project_id: input.project_id,
        cwd,
        worktree_path: wt_path,
        worktree_branch: wt_branch,
        board_card_id: input.board_card_id,
        goal: input.goal,
        attached_files: input.attached_files,
        stages: tpl.stages,
        executions: vec![],
        current_stage_index: 0,
        status: "running".into(),
        waiting_gate_stage_id: String::new(),
        waiting_gate_reason: String::new(),
        error: String::new(),
        created_at: now,
        updated_at: now,
        finished_at: None,
    };

    hub.store.save_workflow_run(&run)?;
    hub.emit(StreamEvent::WorkflowUpdated { run: run.clone() });
    hub.auto_move_board_card(&run.board_card_id, "running");

    let hub_c = Arc::clone(hub);
    let run_id = run.id.clone();
    let cancel_rx = hub.register_cancel(&run_id);
    let live = Arc::new(Mutex::new(run.clone()));

    let handle = tokio::spawn(async move {
        execute_workflow_loop(hub_c.clone(), live.clone(), cancel_rx).await;
        hub_c.clear_cancel(&run_id);
        let final_run = live.lock().unwrap().clone();
        let _ = hub_c.store.save_workflow_run(&final_run);
        hub_c.emit(StreamEvent::WorkflowUpdated {
            run: final_run.clone(),
        });
        if final_run.status == "completed" {
            hub_c.auto_move_board_card(&final_run.board_card_id, "review");
        }
    });

    Ok((run, handle))
}

async fn execute_workflow_loop(
    hub: Arc<EngineHub>,
    live: Arc<Mutex<WorkflowRun>>,
    cancel_rx: tokio::sync::watch::Receiver<bool>,
) {
    let mut stage_outputs: HashMap<String, String> = HashMap::new();
    let mut rework_counts: HashMap<String, usize> = HashMap::new();
    let mut prev_output = String::new();
    let mut prev_stage_name = String::new();
    let mut rework_feedback = String::new();
    let mut idx: usize = 0;

    loop {
        if *cancel_rx.borrow() {
            mark_workflow_terminal(&hub, &live, "cancelled", "工作流已被用户取消");
            return;
        }

        let (stages_len, stage, run_id, cwd, goal, attached_files) = {
            let mut guard = live.lock().unwrap();
            if idx >= guard.stages.len() {
                guard.status = "completed".into();
                guard.finished_at = Some(Utc::now());
                guard.updated_at = Utc::now();
                return;
            }
            guard.current_stage_index = idx;
            guard.updated_at = Utc::now();
            (
                guard.stages.len(),
                guard.stages[idx].clone(),
                guard.id.clone(),
                guard.cwd.clone(),
                guard.goal.clone(),
                guard.attached_files.clone(),
            )
        };
        let _ = stages_len;

        let round = *rework_counts.get(&stage.id).unwrap_or(&0) + 1;
        let exec_id = format!("ex-{}", &uuid::Uuid::new_v4().to_string()[..10]);

        // Handle pure HumanGate stage
        if stage.kind == StageKind::HumanGate {
            let decision = wait_human_gate(&hub, &live, &run_id, &stage.id, &stage.name).await;
            match decision.action.as_str() {
                "cancel" => {
                    mark_workflow_terminal(&hub, &live, "cancelled", &decision.note);
                    return;
                }
                "rework" => {
                    rework_feedback = decision.note;
                    if let Some(target_idx) = find_stage_index(&live, &stage.on_fail_goto_stage) {
                        idx = target_idx;
                        continue;
                    }
                    idx = idx.saturating_sub(1);
                    continue;
                }
                _ => {
                    if !decision.note.trim().is_empty() {
                        prev_output = decision.note;
                    }
                    idx += 1;
                    continue;
                }
            }
        }

        let prompt = render_stage_template(
            &stage.prompt_template,
            &goal,
            &prev_output,
            &prev_stage_name,
            &rework_feedback,
            round,
            &stage_outputs,
            &cwd,
            &attached_files,
        );

        let mut exec = StageExecution {
            id: exec_id.clone(),
            stage_id: stage.id.clone(),
            stage_name: stage.name.clone(),
            kind: stage.kind.clone(),
            round,
            persona_id: stage.persona_id.clone(),
            persona_name: String::new(),
            provider_id: String::new(),
            model: String::new(),
            prompt: if stage.kind == StageKind::Shell {
                stage.shell_command.clone()
            } else {
                prompt.clone()
            },
            response: String::new(),
            thinking: String::new(),
            tool_calls: vec![],
            touched_files: vec![],
            raw_log: String::new(),
            status: "running".into(),
            passed: false,
            verdict_reason: String::new(),
            exit_code: 0,
            elapsed_ms: 0,
            parallel_outputs: vec![],
            started_at: Utc::now(),
            finished_at: None,
        };

        {
            let mut guard = live.lock().unwrap();
            guard.executions.push(exec.clone());
            let _ = hub.store.save_workflow_run(&guard);
            hub.emit(StreamEvent::WorkflowUpdated { run: guard.clone() });
        }

        match stage.kind {
            StageKind::Parallel => {
                let mut handles = Vec::new();
                for (slot_i, pid) in stage.parallel_persona_ids.iter().enumerate() {
                    let Ok((persona, provider)) = hub.resolve_persona_and_provider(pid) else {
                        continue;
                    };
                    let req = RunRequest {
                        provider: provider.clone(),
                        cwd: cwd.clone(),
                        prompt: prompt.clone(),
                        system_prompt: persona.system_prompt.clone(),
                        messages: vec![],
                        model: persona.model.clone(),
                        effort: persona.effort.clone(),
                        permission_mode: persona.permission_mode.clone(),
                        enable_plugins: true,
                        session_id: String::new(),
                        temperature: persona.temperature,
                        extra_env: persona.extra_env.clone(),
                    };
                    let hub_s = Arc::clone(&hub);
                    let run_s = run_id.clone();
                    let ex_s = exec_id.clone();
                    let cancel_s = cancel_rx.clone();
                    handles.push(tokio::spawn(async move {
                        let hub_e = Arc::clone(&hub_s);
                        let run_e = run_s.clone();
                        let ex_e = ex_s.clone();
                        let emit = Arc::new(move |d: RunDelta| {
                            if let RunDelta::Text(t) | RunDelta::ReplaceText(t) = d {
                                hub_e.emit(StreamEvent::WorkflowStageDelta {
                                    run_id: run_e.clone(),
                                    execution_id: ex_e.clone(),
                                    slot_index: Some(slot_i),
                                    channel: "text".into(),
                                    delta: t,
                                });
                            }
                        });
                        match hub_s.runner.execute(req, cancel_s, emit).await {
                            Ok(out) => ParallelSlotOutput {
                                persona_id: persona.id,
                                persona_name: persona.name,
                                provider_id: provider.id,
                                model: persona.model,
                                status: "completed".into(),
                                response: out.final_text,
                                thinking: out.thinking,
                                error: String::new(),
                                elapsed_ms: out.elapsed_ms,
                            },
                            Err(e) => ParallelSlotOutput {
                                persona_id: persona.id,
                                persona_name: persona.name,
                                provider_id: provider.id,
                                model: persona.model,
                                status: "failed".into(),
                                response: String::new(),
                                thinking: String::new(),
                                error: e.to_string(),
                                elapsed_ms: 0,
                            },
                        }
                    }));
                }

                let mut outputs = Vec::new();
                let mut combined = String::new();
                for h in handles {
                    if let Ok(o) = h.await {
                        combined.push_str(&format!(
                            "### {} ({})\n{}\n\n",
                            o.persona_name,
                            o.provider_id,
                            if o.response.is_empty() {
                                format!("(错误: {})", o.error)
                            } else {
                                o.response.clone()
                            }
                        ));
                        outputs.push(o);
                    }
                }
                exec.parallel_outputs = outputs;
                exec.response = combined;
                exec.status = "completed".into();
                exec.passed = true;
                exec.finished_at = Some(Utc::now());
            }
            StageKind::Shell => {
                let shell_provider = crate::registry::local_shell_runtime();
                exec.provider_id = shell_provider.id.clone();
                exec.persona_name = "Shell 门禁".into();
                let cmd_str = render_stage_template(
                    &stage.shell_command,
                    &goal,
                    &prev_output,
                    &prev_stage_name,
                    &rework_feedback,
                    round,
                    &stage_outputs,
                    &cwd,
                    &[],
                );
                let req = RunRequest {
                    provider: shell_provider,
                    cwd: cwd.clone(),
                    prompt: cmd_str,
                    system_prompt: String::new(),
                    messages: vec![],
                    model: String::new(),
                    effort: String::new(),
                    permission_mode: "workspace-write".into(),
                    enable_plugins: false,
                    session_id: String::new(),
                    temperature: None,
                    extra_env: HashMap::new(),
                };
                let hub_e = Arc::clone(&hub);
                let run_e = run_id.clone();
                let ex_e = exec_id.clone();
                let emit = Arc::new(move |d: RunDelta| {
                    if let RunDelta::Text(t) | RunDelta::Log(t) = d {
                        hub_e.emit(StreamEvent::WorkflowStageDelta {
                            run_id: run_e.clone(),
                            execution_id: ex_e.clone(),
                            slot_index: None,
                            channel: "text".into(),
                            delta: t,
                        });
                    }
                });
                match hub.runner.execute(req, cancel_rx.clone(), emit).await {
                    Ok(out) => {
                        exec.response = out.final_text;
                        exec.raw_log = out.raw_log;
                        exec.exit_code = out.exit_code;
                        exec.elapsed_ms = out.elapsed_ms;
                        exec.status = "completed".into();
                        exec.finished_at = Some(Utc::now());
                    }
                    Err(e) => {
                        exec.status = "failed".into();
                        exec.response = e.to_string();
                        exec.exit_code = 1;
                        exec.finished_at = Some(Utc::now());
                    }
                }
            }
            StageKind::Agent => {
                let resolved = hub.resolve_persona_and_provider(&stage.persona_id);
                let Ok((persona, provider)) = resolved else {
                    mark_workflow_terminal(
                        &hub,
                        &live,
                        "failed",
                        &format!("阶段「{}」未找到有效角色/Provider: {}", stage.name, stage.persona_id),
                    );
                    return;
                };
                exec.persona_name = persona.name.clone();
                exec.provider_id = provider.id.clone();
                exec.model = if !persona.model.is_empty() {
                    persona.model.clone()
                } else {
                    provider.default_model.clone()
                };

                let req = RunRequest {
                    provider,
                    cwd: cwd.clone(),
                    prompt: prompt.clone(),
                    system_prompt: persona.system_prompt,
                    messages: vec![],
                    model: exec.model.clone(),
                    effort: persona.effort,
                    permission_mode: persona.permission_mode,
                    enable_plugins: true,
                    session_id: String::new(),
                    temperature: persona.temperature,
                    extra_env: persona.extra_env,
                };
                let hub_e = Arc::clone(&hub);
                let run_e = run_id.clone();
                let ex_e = exec_id.clone();
                let emit = Arc::new(move |d: RunDelta| match d {
                    RunDelta::Text(t) => hub_e.emit(StreamEvent::WorkflowStageDelta {
                        run_id: run_e.clone(),
                        execution_id: ex_e.clone(),
                        slot_index: None,
                        channel: "text".into(),
                        delta: t,
                    }),
                    RunDelta::ReplaceText(t) => hub_e.emit(StreamEvent::WorkflowStageDelta {
                        run_id: run_e.clone(),
                        execution_id: ex_e.clone(),
                        slot_index: None,
                        channel: "replace_text".into(),
                        delta: t,
                    }),
                    RunDelta::Thinking(t) => hub_e.emit(StreamEvent::WorkflowStageDelta {
                        run_id: run_e.clone(),
                        execution_id: ex_e.clone(),
                        slot_index: None,
                        channel: "thinking".into(),
                        delta: t,
                    }),
                    RunDelta::Log(l) => hub_e.emit(StreamEvent::WorkflowStageDelta {
                        run_id: run_e.clone(),
                        execution_id: ex_e.clone(),
                        slot_index: None,
                        channel: "log".into(),
                        delta: l,
                    }),
                    _ => {}
                });

                match hub.runner.execute(req, cancel_rx.clone(), emit).await {
                    Ok(out) => {
                        exec.response = out.final_text;
                        exec.thinking = out.thinking;
                        exec.tool_calls = out.tool_calls;
                        exec.touched_files = out.touched_files;
                        exec.raw_log = out.raw_log;
                        exec.exit_code = out.exit_code;
                        exec.elapsed_ms = out.elapsed_ms;
                        exec.status = "completed".into();
                        exec.finished_at = Some(Utc::now());
                    }
                    Err(e) => {
                        let is_cancel = e.to_string().contains("取消");
                        exec.status = if is_cancel { "cancelled" } else { "failed" }.into();
                        exec.response = e.to_string();
                        exec.exit_code = 1;
                        exec.finished_at = Some(Utc::now());
                        update_execution(&hub, &live, exec);
                        mark_workflow_terminal(
                            &hub,
                            &live,
                            if is_cancel { "cancelled" } else { "failed" },
                            &e.to_string(),
                        );
                        return;
                    }
                }
            }
            StageKind::HumanGate => {}
        }

        // Evaluate stage PassRule
        let (passed, reason) = evaluate_pass_rule(&stage, &exec);
        exec.passed = passed;
        exec.verdict_reason = reason.clone();

        stage_outputs.insert(stage.id.clone(), exec.response.clone());
        prev_output = exec.response.clone();
        prev_stage_name = stage.name.clone();
        update_execution(&hub, &live, exec.clone());

        if !passed {
            let count = *rework_counts.get(&stage.id).unwrap_or(&0);
            if !stage.on_fail_goto_stage.trim().is_empty() && count < stage.max_rework_rounds {
                rework_counts.insert(stage.id.clone(), count + 1);
                rework_feedback = format!(
                    "来自阶段「{}」第 {} 轮未通过（{}）：\n{}",
                    stage.name,
                    count + 1,
                    reason,
                    exec.response
                );
                if let Some(target_idx) = find_stage_index(&live, &stage.on_fail_goto_stage) {
                    idx = target_idx;
                    continue;
                }
            }
            // Exhausted rework rounds or no rework target
            if stage.pass_rule == PassRule::ExitZero {
                mark_workflow_terminal(
                    &hub,
                    &live,
                    "failed",
                    &format!("阶段「{}」在 {} 轮尝试后仍未通过（{}）", stage.name, count + 1, reason),
                );
                return;
            }
        } else {
            rework_feedback.clear();
        }

        // Optional human gate approval after stage
        if stage.require_approval {
            let decision =
                wait_human_gate(&hub, &live, &run_id, &stage.id, &format!("确认阶段「{}」产出", stage.name))
                    .await;
            match decision.action.as_str() {
                "cancel" => {
                    mark_workflow_terminal(&hub, &live, "cancelled", &decision.note);
                    return;
                }
                "rework" => {
                    rework_feedback = decision.note;
                    if let Some(target_idx) = find_stage_index(&live, &stage.on_fail_goto_stage) {
                        idx = target_idx;
                        continue;
                    }
                    // Repeat current stage if no goto target specified
                    continue;
                }
                _ => {
                    if !decision.note.trim().is_empty() {
                        prev_output.push_str(&format!("\n\n【人工审批补充说明】\n{}", decision.note));
                    }
                }
            }
        }

        idx += 1;
    }
}

fn evaluate_pass_rule(stage: &WorkflowStage, exec: &StageExecution) -> (bool, String) {
    match stage.pass_rule {
        PassRule::Always => (true, "自动放行".into()),
        PassRule::ExitZero => {
            if exec.exit_code == 0 {
                (true, "退出码 0（通过）".into())
            } else {
                (false, format!("退出码 {}（未通过）", exec.exit_code))
            }
        }
        PassRule::RegexPass => {
            if !stage.reject_pattern.trim().is_empty()
                && let Ok(rej) = Regex::new(&stage.reject_pattern)
                    && rej.is_match(&exec.response) {
                        return (false, "命中打回规则".into());
                    }
            if stage.pass_pattern.trim().is_empty() {
                return (true, "未配置通过正则，默认放行".into());
            }
            match Regex::new(&stage.pass_pattern) {
                Ok(re) if re.is_match(&exec.response) => (true, "命中验收通过信号".into()),
                Ok(_) => (false, "未检测到通过信号".into()),
                Err(_) => (true, "正则无效，默认放行".into()),
            }
        }
        PassRule::RegexReject => {
            if stage.reject_pattern.trim().is_empty() {
                return (true, "默认通过".into());
            }
            match Regex::new(&stage.reject_pattern) {
                Ok(re) if re.is_match(&exec.response) => (false, "命中打回关键词".into()),
                _ => (true, "未命中打回规则".into()),
            }
        }
    }
}

#[allow(clippy::too_many_arguments)]
fn render_stage_template(
    tpl: &str,
    goal: &str,
    prev_output: &str,
    prev_stage: &str,
    rework_feedback: &str,
    round: usize,
    stage_outputs: &HashMap<String, String>,
    cwd: &str,
    attached_files: &[String],
) -> String {
    let mut rendered = if tpl.trim().is_empty() {
        goal.to_string()
    } else {
        tpl.to_string()
    };

    rendered = rendered
        .replace("{{goal}}", goal)
        .replace("{{prev_output}}", prev_output)
        .replace("{{prev_stage}}", prev_stage)
        .replace(
            "{{rework_feedback}}",
            if rework_feedback.trim().is_empty() {
                "（无，首轮执行）"
            } else {
                rework_feedback
            },
        )
        .replace("{{round}}", &round.to_string());

    if rendered.contains("{{project_spec}}") {
        let spec = git::read_project_spec(cwd);
        rendered = rendered.replace(
            "{{project_spec}}",
            if spec.trim().is_empty() {
                "（当前项目未配置 AGENTS.md）"
            } else {
                &spec
            },
        );
    }

    if rendered.contains("{{git_diff}}") || rendered.contains("{{git_status}}") {
        let g = git::inspect(cwd);
        rendered = rendered
            .replace("{{git_status}}", &g.summary)
            .replace(
                "{{git_diff}}",
                if g.diff_text.trim().is_empty() {
                    "（当前工作区无 Diff）"
                } else {
                    &g.diff_text
                },
            );
    }

    if rendered.contains("{{all_outputs}}") {
        let mut all = String::new();
        for (k, v) in stage_outputs {
            all.push_str(&format!("### Stage `{}`\n{}\n\n", k, v));
        }
        rendered = rendered.replace("{{all_outputs}}", &all);
    }

    for (sid, out) in stage_outputs {
        let token = format!("{{{{stage.{}.output}}}}", sid);
        if rendered.contains(&token) {
            rendered = rendered.replace(&token, out);
        }
    }

    if !attached_files.is_empty() {
        let files_ctx = git::read_attached_files_context(cwd, attached_files);
        if !files_ctx.is_empty() {
            rendered.push_str("\n\n---\n【随附参考文件】\n");
            rendered.push_str(&files_ctx);
        }
    }

    rendered
}

async fn wait_human_gate(
    hub: &Arc<EngineHub>,
    live: &Arc<Mutex<WorkflowRun>>,
    run_id: &str,
    stage_id: &str,
    reason: &str,
) -> GateDecision {
    let rx = hub.register_gate(run_id);
    {
        let mut guard = live.lock().unwrap();
        guard.status = "waiting_gate".into();
        guard.waiting_gate_stage_id = stage_id.to_string();
        guard.waiting_gate_reason = reason.to_string();
        guard.updated_at = Utc::now();
        let _ = hub.store.save_workflow_run(&guard);
        hub.emit(StreamEvent::WorkflowUpdated { run: guard.clone() });
    }
    let decision = rx.await.unwrap_or(GateDecision {
        action: "cancel".into(),
        note: "审批通道已关闭".into(),
    });
    {
        let mut guard = live.lock().unwrap();
        guard.status = "running".into();
        guard.waiting_gate_stage_id.clear();
        guard.waiting_gate_reason.clear();
        guard.updated_at = Utc::now();
        let _ = hub.store.save_workflow_run(&guard);
        hub.emit(StreamEvent::WorkflowUpdated { run: guard.clone() });
    }
    decision
}

fn find_stage_index(live: &Arc<Mutex<WorkflowRun>>, stage_id: &str) -> Option<usize> {
    let guard = live.lock().unwrap();
    guard.stages.iter().position(|s| s.id == stage_id)
}

fn update_execution(hub: &Arc<EngineHub>, live: &Arc<Mutex<WorkflowRun>>, exec: StageExecution) {
    let mut guard = live.lock().unwrap();
    if let Some(slot) = guard.executions.iter_mut().find(|e| e.id == exec.id) {
        *slot = exec;
    }
    guard.updated_at = Utc::now();
    let _ = hub.store.save_workflow_run(&guard);
    hub.emit(StreamEvent::WorkflowUpdated { run: guard.clone() });
}

fn mark_workflow_terminal(
    hub: &Arc<EngineHub>,
    live: &Arc<Mutex<WorkflowRun>>,
    status: &str,
    err: &str,
) {
    let mut guard = live.lock().unwrap();
    guard.status = status.to_string();
    guard.error = err.to_string();
    guard.finished_at = Some(Utc::now());
    guard.updated_at = Utc::now();
    let _ = hub.store.save_workflow_run(&guard);
    hub.emit(StreamEvent::WorkflowUpdated { run: guard.clone() });
}
