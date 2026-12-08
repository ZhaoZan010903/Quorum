use crate::engine::wish::{
    add_boss_note, add_tokens, append_qa_round, build_shared_spec_markdown, clip,
    default_workflow_nodes, detect_preview_entry, execute_wish_module, extract_json_value,
    init_node_runs, invoke_roundtable_speaker, mark_wish_failed_or_cancelled,
    materialize_code_blocks, parse_qa_verdict, parse_wish_plan, push_system_msg,
    read_boss_notes_block, run_builtin_static_checks, run_verification_shell,
    scan_deliverable_files, set_phase, summarize_disk_files, sync_modules, wait_wish_approval,
};
use crate::engine::EngineHub;
use crate::git;
use crate::model::*;
use chrono::Utc;
use std::collections::{HashMap, HashSet};
use std::sync::{Arc, Mutex};
use std::time::Instant;

fn detect_agree_stance(text: &str) -> bool {
    let trimmed = text.trim();
    if trimmed.is_empty() {
        return false;
    }
    let upper = trimmed.to_ascii_uppercase();
    if upper.contains("[AGREE]")
        || upper.contains("STANCE: AGREE")
        || upper.contains("立场：同意")
        || upper.contains("立场: 同意")
    {
        return true;
    }
    let first_line = trimmed.lines().next().unwrap_or("").trim();
    matches!(first_line, "同意" | "同意。" | "无异议" | "赞同" | "AGREE")
        || (trimmed.chars().count() <= 60
            && (trimmed.contains("同意") || trimmed.contains("无异议"))
            && !trimmed.contains("不同意")
            && !trimmed.contains("反对")
            && !trimmed.contains("补充修改"))
}

fn update_node_run<F>(hub: &Arc<EngineHub>, live: &Arc<Mutex<WishRun>>, node_id: &str, f: F)
where
    F: FnOnce(&mut WishWorkflowNodeRun),
{
    let mut g = live.lock().unwrap();
    g.active_node_id = node_id.to_string();
    if let Some(nr) = g.node_runs.iter_mut().find(|n| n.node_id == node_id) {
        f(nr);
    }
    g.updated_at = Utc::now();
    let _ = hub.store.save_wish_run(&g);
    hub.emit(StreamEvent::WishUpdated {
        run: Box::new(g.clone()),
    });
}

fn find_role<'a>(
    team: &'a [WishTeamMember],
    role_key: &str,
    fallback: &'a WishTeamMember,
) -> &'a WishTeamMember {
    if !role_key.trim().is_empty()
        && let Some(m) = team.iter().find(|t| t.role_key == role_key)
    {
        return m;
    }
    fallback
}

fn format_team_capability_roster(hub: &Arc<EngineHub>, team: &[WishTeamMember]) -> String {
    let all_provs = hub.providers_snapshot();
    team.iter()
        .map(|m| {
            let tier = if m.is_leader {
                "Leader · 总控"
            } else {
                "Worker · 执行"
            };
            let proto_tag = all_provs
                .iter()
                .find(|p| p.id == m.provider_id)
                .map(|p| match p.protocol {
                    ProviderProtocol::Cli => "本地 CLI（可读写文件/跑命令/调插件）",
                    _ => "HTTP API（纯模型推理/输出代码块）",
                })
                .unwrap_or("引擎");
            let resp = if m.responsibility.trim().is_empty() {
                String::new()
            } else {
                format!(" | 职责: {}", clip(m.responsibility.trim(), 90))
            };
            let paths = if m.owned_paths.is_empty() {
                String::new()
            } else {
                format!(" | 管辖路径: {}", m.owned_paths.join(", "))
            };
            format!(
                "- `{}` [{}] ({}, `{}` / `{}` · {}{}{})",
                m.role_key,
                tier,
                m.role_title,
                m.provider_id,
                if m.model.is_empty() {
                    "default"
                } else {
                    &m.model
                },
                proto_tag,
                resp,
                paths
            )
        })
        .collect::<Vec<_>>()
        .join("\n")
}

/// Parses Leader's dynamically authored workflow JSON (`workflowName`, `rationale`, `nodes[]`).
fn parse_leader_auto_workflow(
    raw: &str,
    team: &[WishTeamMember],
    autopilot: bool,
    max_heal_rounds: usize,
) -> (String, String, Vec<WishWorkflowNode>) {
    let valid_keys: HashSet<&str> = team.iter().map(|m| m.role_key.as_str()).collect();
    let leader_key = team
        .iter()
        .find(|m| m.is_leader)
        .or_else(|| team.first())
        .map(|m| m.role_key.clone())
        .unwrap_or_else(|| "pm".into());

    if let Some(v) = extract_json_value(raw) {
        let wf_name = v
            .get("workflowName")
            .and_then(|x| x.as_str())
            .map(str::trim)
            .filter(|s| !s.is_empty())
            .unwrap_or("Leader 定制工作流")
            .to_string();
        let rationale = v
            .get("rationale")
            .and_then(|x| x.as_str())
            .map(str::trim)
            .unwrap_or("")
            .to_string();

        if let Some(arr) = v.get("nodes").and_then(|x| x.as_array()) {
            let mut nodes = Vec::new();
            let mut seen_ids = HashSet::new();
            for (i, item) in arr.iter().take(8).enumerate() {
                let s = |k: &str, def: &str| -> String {
                    item.get(k)
                        .and_then(|x| x.as_str())
                        .map(str::trim)
                        .filter(|z| !z.is_empty())
                        .unwrap_or(def)
                        .to_string()
                };
                let sv = |k: &str| -> Vec<String> {
                    item.get(k)
                        .and_then(|x| x.as_array())
                        .map(|a| {
                            a.iter()
                                .filter_map(|z| z.as_str().map(str::trim))
                                .filter(|rk| valid_keys.contains(*rk))
                                .map(str::to_string)
                                .collect()
                        })
                        .unwrap_or_default()
                };
                let raw_kind = s("kind", "agent_step");
                let kind = match raw_kind.as_str() {
                    "roundtable" | "leader_plan" | "parallel_dev" | "agent_step"
                    | "verify_gate" | "human_gate" => raw_kind,
                    _ => "agent_step".to_string(),
                };
                let mut id = s("id", &format!("{}_{}", kind, i + 1));
                if !seen_ids.insert(id.clone()) {
                    id = format!("{}_{}", kind, i + 1);
                    seen_ids.insert(id.clone());
                }
                let raw_assignee = s("assigneeRole", "");
                let assignee_role = if valid_keys.contains(raw_assignee.as_str()) {
                    raw_assignee
                } else {
                    leader_key.clone()
                };
                let participants = sv("participantRoles");
                let raw_synth = s("synthesizerRole", &leader_key);
                let synthesizer_role = if valid_keys.contains(raw_synth.as_str()) {
                    raw_synth
                } else {
                    leader_key.clone()
                };
                let raw_fix = s("fixRole", "");
                let fix_role = if valid_keys.contains(raw_fix.as_str()) {
                    raw_fix
                } else {
                    String::new()
                };

                nodes.push(WishWorkflowNode {
                    id,
                    name: s("name", &format!("节点 {}", i + 1)),
                    kind: kind.clone(),
                    enabled: true,
                    assignee_role,
                    participant_roles: participants,
                    synthesizer_role,
                    consensus_mode: s(
                        "consensusMode",
                        if kind == "roundtable" {
                            "unanimous"
                        } else {
                            ""
                        },
                    ),
                    max_rounds: item
                        .get("maxRounds")
                        .and_then(|x| x.as_u64())
                        .map(|x| x.min(6) as usize)
                        .unwrap_or(3),
                    require_approval: item
                        .get("requireApproval")
                        .and_then(|x| x.as_bool())
                        .unwrap_or(!autopilot && kind == "leader_plan"),
                    pause_for_review: item
                        .get("pauseForReview")
                        .and_then(|x| x.as_bool())
                        .unwrap_or(!autopilot && kind == "roundtable"),
                    instruction: s("goal", &s("instruction", "")),
                    worker_prompt: s("workerPrompt", ""),
                    assign_reason: s("assignReason", ""),
                    permission_mode: s(
                        "permissionMode",
                        if matches!(kind.as_str(), "roundtable" | "leader_plan" | "verify_gate" | "human_gate") {
                            "read-only"
                        } else {
                            "workspace-write"
                        },
                    ),
                    run_static_checks: item
                        .get("runStaticChecks")
                        .and_then(|x| x.as_bool())
                        .unwrap_or(true),
                    shell_command: s("shellCommand", ""),
                    use_ai_judge: item
                        .get("useAiJudge")
                        .and_then(|x| x.as_bool())
                        .unwrap_or(true),
                    min_score: item
                        .get("minScore")
                        .and_then(|x| x.as_u64())
                        .map(|x| x.clamp(60, 100) as u8)
                        .unwrap_or(85),
                    pass_keyword: s("passKeyword", ""),
                    fail_strategy: s("failStrategy", "by_owner"),
                    fix_role,
                    goto_node_id: s("gotoNodeId", ""),
                    max_loops: item
                        .get("maxLoops")
                        .and_then(|x| x.as_u64())
                        .map(|x| x.min(5) as usize)
                        .unwrap_or(max_heal_rounds.min(5)),
                });
            }
            if !nodes.is_empty() {
                return (wf_name, rationale, nodes);
            }
        }
    }

    (
        "Leader 自主标准流".into(),
        "按团队成员能力自动编排：圆桌共议 → Leader 派工 → 并行开发 → 联调 → 检验回环。".into(),
        default_workflow_nodes("standard", team, autopilot, max_heal_rounds),
    )
}

/// Core free-form visual workflow node executor for Quorum Workbench.
/// Supports BOTH:
/// 1. `leader_auto`: Leader dynamically authors the entire node graph + tailored `workerPrompt`s
///    tailored to the team's capabilities (multi-member same-node + same-member multi-node),
///    immediately broadcasts the visual graph to UI, and executes end-to-end autonomously.
/// 2. `user_defined`: Executes the user's saved/custom workflow nodes while Leader still synthesizes
///    roundtable consensus and writes tailored `workerPrompt`s for each worker/module!
pub async fn run_workflow_graph(
    hub: Arc<EngineHub>,
    live: Arc<Mutex<WishRun>>,
    cancel_rx: tokio::sync::watch::Receiver<bool>,
    delta_wish: Option<String>,
) {
    let check_cancel = || -> bool { *cancel_rx.borrow() };
    let (
        wish_id,
        project_dir,
        original_wish,
        mut team,
        autopilot,
        max_heal_rounds,
        iteration,
        workflow_mode,
        mut nodes,
    ) = {
        let g = live.lock().unwrap();
        (
            g.id.clone(),
            g.project_dir.clone(),
            g.wish_prompt.clone(),
            g.team.clone(),
            g.autopilot,
            g.max_heal_rounds,
            g.iteration,
            g.workflow_mode.clone(),
            g.workflow_nodes.clone(),
        )
    };

    if team.is_empty() {
        mark_wish_failed_or_cancelled(&hub, &live, false, "团队成员列表为空，无法执行工作流");
        return;
    }

    let initial_leader = team
        .iter()
        .find(|m| m.is_leader)
        .or_else(|| team.first())
        .cloned()
        .expect("team non-empty");

    // ─── PHASE 0: LEADER AUTO-WORKFLOW DESIGN (when workflowMode == "leader_auto") ───
    if workflow_mode == "leader_auto" && nodes.is_empty() {
        set_phase(&hub, &live, "team");
        let roster_desc = format_team_capability_roster(&hub, &team);
        let valid_keys: Vec<String> =
            team.iter().map(|m| format!("\"{}\"", m.role_key)).collect();

        let design_prompt = format!(
            "请作为团队总控 Leader「{}」自主规划一套专属于本项目的完整研发工作流，并输出严格可解析的 ```json ... ``` 方案。\n\n【用户一句话目标】\n{}\n{}\n\n【当前目录已有文件】\n{}\n\n【团队全部成员与真实能力画像】\n{}\n\n【编排原则（非常重要）】\n1. 根据成员能力水平自由划分 3~6 个节点；**同一个成员可以负责多个节点，同一个节点也可以在 `participantRoles` 里指定多个成员协同合作**；\n2. 复杂或需创意定型的项目，请先放一个 `roundtable` 圆桌节点（让最相关的多成员先各抒己见、定技术选型与原型设计）；随后由你通过 `leader_plan` 整理圆桌共识并下发开发；\n3. **请为每个执行节点亲手撰写详尽的 `workerPrompt`（给该节点成员量身定制的开发提示词）**，并在 `assignReason` 中写明选人依据；\n4. 尾部务必安排 `verify_gate` 质量检验与回环节点，确保「自己派活、自己定目标、自己干活、自己测试，交付可用成品」。\n\nJSON 格式：\n```json\n{{\n  \"workflowName\": \"音乐播放器全流程研发流\",\n  \"rationale\": \"一句话说明为什么为当前团队这样划分节点与分工\",\n  \"nodes\": [\n    {{\n      \"id\": \"rt_design\",\n      \"name\": \"圆桌定案与原型设计\",\n      \"kind\": \"roundtable\",\n      \"participantRoles\": [{}],\n      \"synthesizerRole\": \"{}\",\n      \"consensusMode\": \"single_pass\",\n      \"maxRounds\": 3,\n      \"pauseForReview\": false,\n      \"goal\": \"先各自发表观点，确定技术选型、视觉原型与接口契约\",\n      \"assignReason\": \"聚集多模型从产品、视觉与工程多视角定型\"\n    }},\n    {{\n      \"id\": \"plan_dispatch\",\n      \"name\": \"Leader 整理共识与派工\",\n      \"kind\": \"leader_plan\",\n      \"assigneeRole\": \"{}\",\n      \"requireApproval\": false,\n      \"goal\": \"吸收圆桌共识，拆解模块并给每位成员写专属开发提示词\",\n      \"assignReason\": \"由 Leader 统一统筹模块边界与提示词\"\n    }},\n    {{\n      \"id\": \"parallel_build\",\n      \"name\": \"多成员并行开发\",\n      \"kind\": \"parallel_dev\",\n      \"participantRoles\": [{}],\n      \"goal\": \"按模块派工单与专属提示词并行落盘\",\n      \"assignReason\": \"多模块无文件冲突并行提速\"\n    }},\n    {{\n      \"id\": \"polish_collab\",\n      \"name\": \"视觉与核心联调打磨\",\n      \"kind\": \"agent_step\",\n      \"participantRoles\": [{}],\n      \"permissionMode\": \"workspace-write\",\n      \"workerPrompt\": \"请核对入口文件与全部脚本引用、补齐交互反馈与边界处理...\",\n      \"assignReason\": \"双人同节点协作完成最终联调\"\n    }},\n    {{\n      \"id\": \"qa_verify\",\n      \"name\": \"自测检验与打回修复\",\n      \"kind\": \"verify_gate\",\n      \"assigneeRole\": \"{}\",\n      \"runStaticChecks\": true,\n      \"useAiJudge\": true,\n      \"minScore\": 85,\n      \"failStrategy\": \"by_owner\",\n      \"maxLoops\": 2,\n      \"assignReason\": \"独立审查真实落盘文件并定向打回修复\"\n    }}\n  ]\n}}\n```\n所有 roleKey 只能从 [{}] 中选取。",
            initial_leader.role_title,
            delta_wish.as_deref().unwrap_or(&original_wish),
            read_boss_notes_block(&live),
            summarize_disk_files(&project_dir),
            roster_desc,
            valid_keys.join(", "),
            initial_leader.role_key,
            initial_leader.role_key,
            valid_keys.join(", "),
            valid_keys.iter().take(2).cloned().collect::<Vec<_>>().join(", "),
            team.iter()
                .find(|m| m.role_key == "qa")
                .map(|m| m.role_key.as_str())
                .unwrap_or(&initial_leader.role_key),
            valid_keys.join(", "),
        );

        let Ok(design_reply) = invoke_roundtable_speaker(
            &hub,
            &live,
            &initial_leader,
            &team,
            "team",
            iteration,
            "proposal",
            "@全体成员",
            &design_prompt,
            "read-only",
            cancel_rx.clone(),
        )
        .await
        else {
            mark_wish_failed_or_cancelled(&hub, &live, check_cancel(), "Leader 自主规划工作流失败");
            return;
        };
        if check_cancel() {
            mark_wish_failed_or_cancelled(&hub, &live, true, "规划阶段已取消");
            return;
        }

        let (wf_name, rationale, planned_nodes) =
            parse_leader_auto_workflow(&design_reply, &team, autopilot, max_heal_rounds);
        nodes = planned_nodes;
        let nr_init = init_node_runs(&nodes);
        let first_id = nodes
            .iter()
            .find(|n| n.enabled)
            .map(|n| n.id.clone())
            .unwrap_or_default();

        {
            let mut g = live.lock().unwrap();
            g.workflow_name = wf_name.clone();
            g.workflow_rationale = rationale.clone();
            g.workflow_nodes = nodes.clone();
            g.node_runs = nr_init;
            g.active_node_id = first_id;
            g.updated_at = Utc::now();
            let _ = hub.store.save_wish_run(&g);
            hub.emit(StreamEvent::WishUpdated {
                run: Box::new(g.clone()),
            });
        }

        push_system_msg(
            &hub,
            &live,
            "team",
            iteration,
            &format!(
                "Leader「{}」已自主编排流程：**{}**（{} 个节点）\n{}",
                initial_leader.role_title,
                wf_name,
                nodes.len(),
                if rationale.is_empty() {
                    nodes
                        .iter()
                        .map(|n| n.name.as_str())
                        .collect::<Vec<_>>()
                        .join(" → ")
                } else {
                    rationale
                }
            ),
        );
    } else if nodes.is_empty() {
        nodes = default_workflow_nodes("standard", &team, autopilot, max_heal_rounds);
        let mut g = live.lock().unwrap();
        g.workflow_nodes = nodes.clone();
        g.node_runs = init_node_runs(&nodes);
        let _ = hub.store.save_wish_run(&g);
        hub.emit(StreamEvent::WishUpdated {
            run: Box::new(g.clone()),
        });
    }

    // Resume from first non-passed node when retrying after a failure!
    let start_cursor = {
        let g = live.lock().unwrap();
        nodes
            .iter()
            .position(|n| {
                g.node_runs
                    .iter()
                    .find(|nr| nr.node_id == n.id)
                    .map(|nr| nr.status != "passed" && nr.status != "skipped")
                    .unwrap_or(true)
            })
            .unwrap_or(0)
    };

    if delta_wish.is_none() && start_cursor == 0 && workflow_mode != "leader_auto" {
        let node_chain = nodes
            .iter()
            .filter(|n| n.enabled)
            .map(|n| n.name.as_str())
            .collect::<Vec<_>>()
            .join(" → ");
        push_system_msg(
            &hub,
            &live,
            "team",
            iteration,
            &format!(
                "已按自定义工作流启动：{}\n工作目录：`{}`",
                node_chain, project_dir
            ),
        );
    }

    let mut blueprint: Option<WishBlueprint> = { live.lock().unwrap().blueprint.clone() };
    let mut modules: Vec<WishModule> = { live.lock().unwrap().modules.clone() };
    let mut blackboard: HashMap<String, String> = HashMap::new();
    let mut roundtable_summary = String::new();
    let mut rework_feedback = String::new();
    let mut node_loop_counts: HashMap<String, usize> = HashMap::new();
    let mut cursor: usize = start_cursor;

    while cursor < nodes.len() {
        if check_cancel() {
            mark_wish_failed_or_cancelled(&hub, &live, true, "工作流已取消");
            return;
        }

        let node = nodes[cursor].clone();
        if !node.enabled {
            update_node_run(&hub, &live, &node.id, |nr| {
                nr.status = "skipped".into();
                nr.verdict = "节点已禁用，跳过".into();
            });
            cursor += 1;
            continue;
        }

        let node_started = Instant::now();
        let leader = team
            .iter()
            .find(|m| m.is_leader)
            .or_else(|| team.first())
            .cloned()
            .expect("team non-empty");
        let workers: Vec<WishTeamMember> = team
            .iter()
            .filter(|m| m.role_key != leader.role_key)
            .cloned()
            .collect();
        let default_coder = workers
            .iter()
            .find(|m| matches!(m.role_key.as_str(), "coder" | "dev" | "coder_2"))
            .or_else(|| workers.first())
            .cloned()
            .unwrap_or_else(|| leader.clone());
        let default_qa = workers
            .iter()
            .find(|m| m.role_key == "qa")
            .cloned()
            .unwrap_or_else(|| leader.clone());

        update_node_run(&hub, &live, &node.id, |nr| {
            nr.status = "running".into();
            nr.attempts += 1;
            nr.verdict.clear();
        });

        match node.kind.as_str() {
            // ─── 1. ROUNDTABLE CONSENSUS NODE (Views -> Tech Stack -> Prototype) ───
            "roundtable" => {
                set_phase(&hub, &live, "roundtable");
                let synth = find_role(&team, &node.synthesizer_role, &leader).clone();
                let mut participants: Vec<WishTeamMember> = if node.participant_roles.is_empty() {
                    team.clone()
                } else {
                    node.participant_roles
                        .iter()
                        .filter_map(|rk| team.iter().find(|m| m.role_key == *rk).cloned())
                        .collect()
                };
                if participants.is_empty() {
                    participants.push(synth.clone());
                }

                let existing_files = summarize_disk_files(&project_dir);
                let extra_inst = if !node.worker_prompt.trim().is_empty() {
                    format!("\n【Leader 圆桌议题指示】\n{}\n", node.worker_prompt.trim())
                } else if !node.instruction.trim().is_empty() {
                    format!("\n【圆桌目标】\n{}\n", node.instruction.trim())
                } else {
                    String::new()
                };
                let rework_blk = if rework_feedback.trim().is_empty() {
                    String::new()
                } else {
                    format!("\n【上游打回修改要求】\n{}\n", rework_feedback.trim())
                };

                if node.consensus_mode == "unanimous" && participants.len() >= 2 {
                    let mut transcript: Vec<String> = Vec::new();
                    let mut agreed_roles: HashSet<String> = HashSet::new();
                    let max_r = if node.max_rounds == 0 {
                        12
                    } else {
                        node.max_rounds.min(12)
                    };
                    let mut reached = false;
                    let mut prev_speaker = "发起人".to_string();

                    'debate: for r in 1..=max_r {
                        for spk in &participants {
                            if check_cancel() {
                                mark_wish_failed_or_cancelled(&hub, &live, true, "圆桌阶段已取消");
                                return;
                            }
                            let hist = if transcript.is_empty() {
                                "（尚无发言，请你首发观点、技术选型与原型构想）".into()
                            } else {
                                transcript.join("\n\n")
                            };
                            let prompt = format!(
                                "你担任「{}」，正在「{}」圆桌第 {} 轮讨论。\n\n【目标需求】\n{}\n{}{}{}\n【当前目录】\n{}\n\n【历史讨论】\n{}\n\n请围绕「产品观点 → 技术选型 → 原型与架构设计」直接回应 @{}：\n- 若完全赞同当前方案且无遗漏，请在首行输出 `[AGREE]` 并简述确认要点；\n- 若需补充或反驳，请在首行输出 `[COUNTER]` 并给出具体可落地修正方案（350字以内）。",
                                spk.role_title,
                                node.name,
                                r,
                                delta_wish.as_deref().unwrap_or(&original_wish),
                                read_boss_notes_block(&live),
                                extra_inst,
                                rework_blk,
                                existing_files,
                                hist,
                                prev_speaker,
                            );
                            let Ok(reply) = invoke_roundtable_speaker(
                                &hub,
                                &live,
                                spk,
                                &team,
                                "roundtable",
                                r,
                                if r == 1 && transcript.is_empty() {
                                    "proposal"
                                } else {
                                    "critique"
                                },
                                &format!("@{}", prev_speaker),
                                &prompt,
                                "read-only",
                                cancel_rx.clone(),
                            )
                            .await
                            else {
                                update_node_run(&hub, &live, &node.id, |nr| {
                                    nr.status = "failed".into();
                                    nr.verdict = format!("{} 发言失败", spk.role_title);
                                });
                                mark_wish_failed_or_cancelled(
                                    &hub,
                                    &live,
                                    check_cancel(),
                                    &format!("圆桌节点 {} 发言失败", spk.role_title),
                                );
                                return;
                            };
                            transcript.push(format!(
                                "### R{} · @{}\n{}",
                                r,
                                spk.role_title,
                                clip(&reply, 1500)
                            ));
                            prev_speaker = spk.role_title.clone();
                            if detect_agree_stance(&reply) {
                                agreed_roles.insert(spk.role_key.clone());
                            } else {
                                agreed_roles.clear();
                                agreed_roles.insert(spk.role_key.clone());
                            }
                            if r >= 2 && agreed_roles.len() >= participants.len() {
                                reached = true;
                                break 'debate;
                            }
                        }
                    }

                    let synth_prompt = format!(
                        "你担任圆桌拍板官「{}」。全体参会成员已完成讨论（{}）。请将本次圆桌内容系统整理为最终定案，清晰列出：\n1. 核心产品定位与功能清单；\n2. 最终技术选型；\n3. 界面原型与交互布局方案；\n4. 给下游开发成员的关键接口契约与红线（500字以内）。\n\n【圆桌记录】\n{}",
                        synth.role_title,
                        if reached {
                            "已达成全员共识"
                        } else {
                            "已达最大轮次，请综合拍板"
                        },
                        transcript.join("\n\n")
                    );
                    let final_con = invoke_roundtable_speaker(
                        &hub,
                        &live,
                        &synth,
                        &team,
                        "roundtable",
                        max_r,
                        "consensus",
                        "@全体成员",
                        &synth_prompt,
                        "read-only",
                        cancel_rx.clone(),
                    )
                    .await
                    .unwrap_or_else(|_| transcript.join("\n\n"));

                    roundtable_summary = format!(
                        "{}\n\n### 圆桌定案（@{} 整理）\n{}",
                        transcript.join("\n\n"),
                        synth.role_title,
                        clip(&final_con, 2400)
                    );
                    update_node_run(&hub, &live, &node.id, |nr| {
                        nr.status = "passed".into();
                        nr.verdict = if reached {
                            format!("全员达成共识（{} 人）", participants.len())
                        } else {
                            format!("已整理技术选型与原型定案（{} 人）", participants.len())
                        };
                        nr.output_preview = clip(&final_con, 260);
                        nr.elapsed_ms += node_started.elapsed().as_millis() as u64;
                    });
                } else {
                    let lead_prompt = if let Some(ref delta) = delta_wish {
                        format!(
                            "你担任「{}」。发起人提出第 {} 轮迭代需求：\n\n【本轮需求】\n{}\n\n【原始目标】\n{}\n{}{}{}\n【当前文件】\n{}\n\n请先发表你的观点、技术选型建议与原型修改范围（450字以内）。",
                            synth.role_title,
                            iteration,
                            delta,
                            original_wish,
                            read_boss_notes_block(&live),
                            extra_inst,
                            rework_blk,
                            existing_files
                        )
                    } else {
                        format!(
                            "你担任「{}」。请针对目标主持产品与架构圆桌首发方案：\n\n【目标需求】\n{}\n{}{}{}\n\n请系统给出：1. 产品观点与核心功能边界（全部真实可用）；2. 技术选型（若未指定框架，优先零构建依赖 HTML5 + CSS3 + ES Modules）；3. 原型结构与交互设计；4. 清晰验收标准。",
                            synth.role_title,
                            original_wish,
                            read_boss_notes_block(&live),
                            extra_inst,
                            rework_blk,
                        )
                    };
                    let Ok(lead_reply) = invoke_roundtable_speaker(
                        &hub,
                        &live,
                        &synth,
                        &team,
                        "roundtable",
                        1,
                        "proposal",
                        "@全体成员",
                        &lead_prompt,
                        "read-only",
                        cancel_rx.clone(),
                    )
                    .await
                    else {
                        update_node_run(&hub, &live, &node.id, |nr| {
                            nr.status = "failed".into();
                            nr.verdict = "提案生成失败".into();
                        });
                        mark_wish_failed_or_cancelled(&hub, &live, check_cancel(), "圆桌提案失败");
                        return;
                    };

                    let mut notes = vec![format!(
                        "### @{} 初始提案\n{}",
                        synth.role_title,
                        clip(&lead_reply, 2200)
                    )];
                    let mut prev_title = synth.role_title.clone();

                    for (round_no, rev) in
                        (2usize..).zip(participants.iter().filter(|m| m.role_key != synth.role_key))
                    {
                        if check_cancel() {
                            mark_wish_failed_or_cancelled(&hub, &live, true, "圆桌评审已取消");
                            return;
                        }
                        let critique_prompt = format!(
                            "你担任「{}」。请审阅前面队友的方案并直接回应 @{}：\n\n{}\n\n【目标需求】\n{}\n{}\n\n请从你的专业视角发表独立看法，聚焦技术选型、原型设计隐患以及你岗位管辖的接口契约或文件边界（350字以内）。",
                            rev.role_title,
                            prev_title,
                            notes.join("\n\n"),
                            delta_wish.as_deref().unwrap_or(&original_wish),
                            read_boss_notes_block(&live),
                        );
                        let Ok(rev_reply) = invoke_roundtable_speaker(
                            &hub,
                            &live,
                            rev,
                            &team,
                            "roundtable",
                            round_no,
                            "critique",
                            &format!("@{}", prev_title),
                            &critique_prompt,
                            "read-only",
                            cancel_rx.clone(),
                        )
                        .await
                        else {
                            update_node_run(&hub, &live, &node.id, |nr| {
                                nr.status = "failed".into();
                                nr.verdict = format!("{} 评审失败", rev.role_title);
                            });
                            mark_wish_failed_or_cancelled(
                                &hub,
                                &live,
                                check_cancel(),
                                &format!("{} 评审失败", rev.role_title),
                            );
                            return;
                        };
                        notes.push(format!(
                            "### @{} 意见\n{}",
                            rev.role_title,
                            clip(&rev_reply, 1500)
                        ));
                        prev_title = rev.role_title.clone();
                    }

                    roundtable_summary = notes.join("\n\n");
                    update_node_run(&hub, &live, &node.id, |nr| {
                        nr.status = "passed".into();
                        nr.verdict = format!("完成 {} 人圆桌方案与原型评审", participants.len());
                        nr.output_preview = clip(&lead_reply, 260);
                        nr.elapsed_ms += node_started.elapsed().as_millis() as u64;
                    });
                }

                // Optional user review pause after Roundtable (tech selection & prototype design view!)
                if node.pause_for_review {
                    {
                        let mut g = live.lock().unwrap();
                        g.waiting_gate_reason =
                            format!("圆桌「{}」已完成技术选型与原型方案，请查看后点击放行，或填意见打回重议", node.name);
                    }
                    update_node_run(&hub, &live, &node.id, |nr| {
                        nr.status = "waiting_gate".into();
                        nr.verdict = "圆桌定案等待用户查看".into();
                    });
                    let decision = wait_wish_approval(&hub, &live, &wish_id).await;
                    {
                        let mut g = live.lock().unwrap();
                        g.waiting_gate_reason.clear();
                    }
                    if decision.action == "cancel" {
                        mark_wish_failed_or_cancelled(&hub, &live, true, "圆桌审阅阶段已取消");
                        return;
                    }
                    if !decision.note.trim().is_empty() {
                        let _ = add_boss_note(&hub, &wish_id, &decision.note);
                    }
                    if decision.action == "rework" {
                        rework_feedback = decision.note;
                        update_node_run(&hub, &live, &node.id, |nr| {
                            nr.status = "looping".into();
                            nr.routed_to = "按用户意见重新圆桌讨论".into();
                        });
                        continue;
                    }
                    update_node_run(&hub, &live, &node.id, |nr| {
                        nr.status = "passed".into();
                        nr.verdict = "用户已确认圆桌方案".into();
                    });
                }

                cursor += 1;
            }

            // ─── 2. LEADER PLAN & HAND-WRITTEN WORKER PROMPT DISPATCH ────────
            "leader_plan" => {
                set_phase(&hub, &live, "roundtable");
                let planner = find_role(&team, &node.assignee_role, &leader).clone();
                let roster_desc = format_team_capability_roster(&hub, &team);
                let valid_keys: Vec<String> =
                    team.iter().map(|m| format!("\"{}\"", m.role_key)).collect();
                let default_worker = workers
                    .first()
                    .map(|m| m.role_key.as_str())
                    .unwrap_or(&planner.role_key);

                let plan_prompt = format!(
                    "请作为团队 Leader「{}」整理圆桌共识并正式下达任务派工单，输出严格可解析的 JSON 蓝图（置于 ```json ... ``` 代码块中）。\n\n【目标需求】\n{}\n{}{}{}\n\n【上游圆桌共议结果（请充分吸收其中的技术选型与原型设计）】\n{}\n\n【当前目录已有文件】\n{}\n\n【团队编制与能力清单（同一成员可负责多个模块；请为每个模块在 `workerPrompt` 中亲手写一份给该成员量身定制的完整开发提示词！）】\n{}\n\nJSON 格式：\n```json\n{{\n  \"projectName\": \"项目名\",\n  \"summary\": \"一句话概述\",\n  \"techStack\": \"HTML5 + CSS3 + ES Modules\",\n  \"entryFile\": \"index.html\",\n  \"previewType\": \"web\",\n  \"buildCommand\": \"\",\n  \"testCommand\": \"\",\n  \"launchCommand\": \"\",\n  \"architectureNotes\": \"共享 DOM ID、CSS 变量、模块导出接口约定\",\n  \"modules\": [\n    {{\n      \"id\": \"scaffold\",\n      \"title\": \"壳层与视觉系统\",\n      \"description\": \"创建入口 HTML 与样式系统\",\n      \"ownerRole\": \"{}\",\n      \"assignReason\": \"该成员擅长现代视觉布局且具备写入权限\",\n      \"workerPrompt\": \"你是本项目的界面负责工程师，请严格按以下要求创建 index.html 与 css/styles.css：1) 布局分为左侧歌单栏、主播放区与底部控制条... 2) 必须提供 #playBtn、#waveformCanvas 等精确 DOM ID... 3) 禁止使用占位死按钮...\",\n      \"dependsOn\": [],\n      \"targetFiles\": [\"index.html\", \"css/styles.css\"],\n      \"contract\": \"明确 DOM ID 与入口脚本路径\",\n      \"acceptanceCriteria\": \"结构完整、无错位\"\n    }}\n  ]\n}}\n```\nmodules 控制在 2~5 个，目标文件尽量不重叠以支持并行；ownerRole 仅可从 [{}] 中选择；每个模块都必须填写具体可执行的 `workerPrompt`。",
                    planner.role_title,
                    delta_wish.as_deref().unwrap_or(&original_wish),
                    read_boss_notes_block(&live),
                    if node.instruction.trim().is_empty() {
                        String::new()
                    } else {
                        format!("\n【节点目标】\n{}\n", node.instruction.trim())
                    },
                    if rework_feedback.trim().is_empty() {
                        String::new()
                    } else {
                        format!("\n【打回修订要求】\n{}\n", rework_feedback.trim())
                    },
                    if roundtable_summary.is_empty() {
                        "（本流程未经过前置圆桌，请直接根据需求与团队能力规划）"
                    } else {
                        &roundtable_summary
                    },
                    summarize_disk_files(&project_dir),
                    roster_desc,
                    default_worker,
                    valid_keys.join(", "),
                );

                let Ok(plan_reply) = invoke_roundtable_speaker(
                    &hub,
                    &live,
                    &planner,
                    &team,
                    "roundtable",
                    iteration,
                    "consensus",
                    "@全体成员",
                    &plan_prompt,
                    "read-only",
                    cancel_rx.clone(),
                )
                .await
                else {
                    update_node_run(&hub, &live, &node.id, |nr| {
                        nr.status = "failed".into();
                        nr.verdict = "蓝图派工失败".into();
                    });
                    mark_wish_failed_or_cancelled(&hub, &live, check_cancel(), "Leader 派工失败");
                    return;
                };

                let (bp, mods) = parse_wish_plan(
                    &plan_reply,
                    delta_wish.as_deref().unwrap_or(&original_wish),
                    &team,
                );
                let spec_doc = build_shared_spec_markdown(&original_wish, &bp, &mods, &live);
                let _ = git::write_project_spec(&project_dir, &spec_doc);

                blueprint = Some(bp.clone());
                modules = mods.clone();
                {
                    let mut g = live.lock().unwrap();
                    g.blueprint = Some(bp.clone());
                    g.modules = mods.clone();
                    if !bp.project_name.trim().is_empty() && delta_wish.is_none() {
                        g.title = bp.project_name.clone();
                    }
                    g.updated_at = Utc::now();
                    let _ = hub.store.save_wish_run(&g);
                    hub.emit(StreamEvent::WishUpdated {
                        run: Box::new(g.clone()),
                    });
                }

                if node.require_approval || node.pause_for_review || !autopilot {
                    {
                        let mut g = live.lock().unwrap();
                        g.waiting_gate_reason = format!(
                            "Leader 已完成 {} 个模块派工并写好各自专属提示词，可核对、修改提示词或改派后放行",
                            modules.len()
                        );
                    }
                    update_node_run(&hub, &live, &node.id, |nr| {
                        nr.status = "waiting_gate".into();
                        nr.verdict = format!("等待确认 {} 个任务派工", modules.len());
                    });
                    let decision = wait_wish_approval(&hub, &live, &wish_id).await;
                    {
                        let mut g = live.lock().unwrap();
                        g.waiting_gate_reason.clear();
                    }
                    if decision.action == "cancel" {
                        mark_wish_failed_or_cancelled(&hub, &live, true, "派工确认阶段已取消");
                        return;
                    }
                    if !decision.note.trim().is_empty() {
                        let _ = add_boss_note(&hub, &wish_id, &decision.note);
                    }
                    if decision.action == "rework" {
                        rework_feedback = decision.note;
                        update_node_run(&hub, &live, &node.id, |nr| {
                            nr.status = "looping".into();
                            nr.routed_to = "按人工意见重新拆解派工".into();
                        });
                        continue;
                    }
                    if let Ok(reloaded) = hub.store.load_wish_run(&wish_id) {
                        modules = reloaded.modules.clone();
                        team = reloaded.team.clone();
                        let mut g = live.lock().unwrap();
                        g.boss_notes = reloaded.boss_notes;
                        g.messages = reloaded.messages;
                        g.modules = reloaded.modules;
                        g.team = reloaded.team;
                    }
                }

                update_node_run(&hub, &live, &node.id, |nr| {
                    nr.status = "passed".into();
                    nr.verdict = format!("已派发 {} 个模块并写入专属提示词", modules.len());
                    nr.output_preview = bp.summary.clone();
                    nr.elapsed_ms += node_started.elapsed().as_millis() as u64;
                });
                cursor += 1;
            }

            // ─── 3. PARALLEL WORKER MODULE EXECUTION NODE ────────────────────
            "parallel_dev" => {
                set_phase(&hub, &live, "developing");
                let bp = blueprint.clone().unwrap_or_else(|| WishBlueprint {
                    project_name: {
                        let g = live.lock().unwrap();
                        g.title.clone()
                    },
                    summary: delta_wish.clone().unwrap_or_else(|| original_wish.clone()),
                    tech_stack: "HTML5 + CSS3 + ES Modules".into(),
                    entry_file: "index.html".into(),
                    preview_type: "web".into(),
                    build_command: String::new(),
                    test_command: String::new(),
                    launch_command: String::new(),
                    architecture_notes: roundtable_summary.clone(),
                });
                if blueprint.is_none() {
                    blueprint = Some(bp.clone());
                }

                if modules.is_empty() {
                    let chosen: Vec<WishTeamMember> = if !node.participant_roles.is_empty() {
                        node.participant_roles
                            .iter()
                            .filter_map(|rk| team.iter().find(|m| m.role_key == *rk).cloned())
                            .collect()
                    } else {
                        vec![default_coder.clone()]
                    };
                    let active_devs = if chosen.is_empty() {
                        vec![default_coder.clone()]
                    } else {
                        chosen
                    };
                    for (i, dev) in active_devs.iter().enumerate() {
                        modules.push(WishModule {
                            id: format!("mod_{}", i + 1),
                            title: format!("{} 实现任务", dev.role_title),
                            description: delta_wish.clone().unwrap_or_else(|| original_wish.clone()),
                            owner_role: dev.role_key.clone(),
                            assign_reason: if node.assign_reason.is_empty() {
                                format!("工作流节点「{}」直接指派", node.name)
                            } else {
                                node.assign_reason.clone()
                            },
                            worker_prompt: node.worker_prompt.clone(),
                            persona_id: dev.persona_id.clone(),
                            persona_name: dev.persona_name.clone(),
                            provider_id: dev.provider_id.clone(),
                            model: dev.model.clone(),
                            effort: dev.effort.clone(),
                            permission_mode: dev.permission_mode.clone(),
                            enable_plugins: dev.enable_plugins,
                            selected_plugins: dev.selected_plugins.clone(),
                            responsibility: dev.responsibility.clone(),
                            deliverables: dev.deliverables.clone(),
                            system_prompt: dev.system_prompt.clone(),
                            dispatched_prompt: String::new(),
                            depends_on: vec![],
                            target_files: if i == 0 {
                                vec!["index.html".into(), "css/styles.css".into(), "js/app.js".into()]
                            } else {
                                dev.owned_paths.clone()
                            },
                            contract: roundtable_summary.clone(),
                            acceptance_criteria: "代码完整可运行，无 TODO 占位".into(),
                            status: "pending".into(),
                            output: String::new(),
                            touched_files: vec![],
                            materialized_files: vec![],
                            error: String::new(),
                            elapsed_ms: 0,
                            attempts: 0,
                        });
                    }
                    sync_modules(&hub, &live, &modules);
                } else if modules.iter().all(|m| m.status != "pending") {
                    for m in &mut modules {
                        m.status = "pending".into();
                        m.error.clear();
                    }
                    sync_modules(&hub, &live, &modules);
                }

                let mut failed_cnt = 0usize;
                loop {
                    if check_cancel() {
                        mark_wish_failed_or_cancelled(&hub, &live, true, "开发中已取消");
                        return;
                    }
                    let completed_ids: HashSet<String> = modules
                        .iter()
                        .filter(|m| m.status == "completed" || m.status == "skipped")
                        .map(|m| m.id.clone())
                        .collect();

                    let mut ready_indices: Vec<usize> = Vec::new();
                    let mut claimed_files: HashSet<String> = HashSet::new();

                    for (i, m) in modules.iter().enumerate() {
                        if m.status != "pending" {
                            continue;
                        }
                        if !m.depends_on.iter().all(|d| completed_ids.contains(d)) {
                            continue;
                        }
                        let collides = !ready_indices.is_empty()
                            && m.target_files
                                .iter()
                                .any(|f| claimed_files.contains(&f.to_ascii_lowercase()));
                        if collides {
                            continue;
                        }
                        for f in &m.target_files {
                            claimed_files.insert(f.to_ascii_lowercase());
                        }
                        ready_indices.push(i);
                        if ready_indices.len() >= 3 {
                            break;
                        }
                    }

                    if ready_indices.is_empty() {
                        if let Some(pos) = modules.iter().position(|m| m.status == "pending") {
                            ready_indices.push(pos);
                        } else {
                            break;
                        }
                    }

                    for &i in &ready_indices {
                        modules[i].status = "running".into();
                        modules[i].attempts += 1;
                    }
                    sync_modules(&hub, &live, &modules);

                    let mut boss_notes_now = read_boss_notes_block(&live);
                    if !rework_feedback.trim().is_empty() {
                        boss_notes_now.push_str(&format!(
                            "\n\n【本轮打回必须修复的问题】\n{}",
                            rework_feedback.trim()
                        ));
                    }
                    if !node.instruction.trim().is_empty() {
                        boss_notes_now.push_str(&format!(
                            "\n\n【开发节点附加指令】\n{}",
                            node.instruction.trim()
                        ));
                    }

                    let mut handles = Vec::new();
                    for idx in ready_indices {
                        let m = modules[idx].clone();
                        let hub_s = Arc::clone(&hub);
                        let wid_s = wish_id.clone();
                        let dir_s = project_dir.clone();
                        let orig_s = original_wish.clone();
                        let delta_s = delta_wish.clone();
                        let bp_s = bp.clone();
                        let team_s = team.clone();
                        let bb_s = blackboard.clone();
                        let boss_s = boss_notes_now.clone();
                        let cancel_s = cancel_rx.clone();

                        handles.push(tokio::spawn(async move {
                            let res = execute_wish_module(
                                &hub_s,
                                &wid_s,
                                &dir_s,
                                &orig_s,
                                delta_s.as_deref(),
                                &bp_s,
                                &m,
                                &team_s,
                                &bb_s,
                                &boss_s,
                                cancel_s,
                            )
                            .await;
                            (idx, res)
                        }));
                    }

                    for h in handles {
                        if let Ok((idx, res)) = h.await {
                            match res {
                                Ok((updated_mod, in_tok, out_tok)) => {
                                    blackboard.insert(
                                        updated_mod.id.clone(),
                                        format!(
                                            "模块「{}」({} / {}) 完成；文件：{:?}\n摘要：{}",
                                            updated_mod.title,
                                            updated_mod.provider_id,
                                            updated_mod.model,
                                            updated_mod
                                                .materialized_files
                                                .iter()
                                                .chain(updated_mod.touched_files.iter())
                                                .collect::<Vec<_>>(),
                                            clip(&updated_mod.output, 1400)
                                        ),
                                    );
                                    modules[idx] = updated_mod;
                                    add_tokens(&live, in_tok, out_tok);
                                }
                                Err(e) => {
                                    failed_cnt += 1;
                                    modules[idx].status = "failed".into();
                                    modules[idx].error = e.to_string();
                                }
                            }
                        }
                    }
                    sync_modules(&hub, &live, &modules);
                }

                let ok_cnt = modules.iter().filter(|m| m.status == "completed").count();
                update_node_run(&hub, &live, &node.id, |nr| {
                    nr.status = if ok_cnt > 0 { "passed" } else { "failed" }.into();
                    nr.verdict = format!(
                        "完成 {}/{} 个模块{}",
                        ok_cnt,
                        modules.len(),
                        if failed_cnt > 0 {
                            format!("（{} 失败）", failed_cnt)
                        } else {
                            String::new()
                        }
                    );
                    nr.elapsed_ms += node_started.elapsed().as_millis() as u64;
                });
                cursor += 1;
            }

            // ─── 4. SPECIALIST / MULTI-AGENT COLLABORATIVE STEP ──────────────
            // Supports BOTH 1 specialist AND multiple collaborating members inside ONE node!
            "agent_step" => {
                set_phase(&hub, &live, "integrating");
                let mut collaborators: Vec<WishTeamMember> = if !node.participant_roles.is_empty() {
                    node.participant_roles
                        .iter()
                        .filter_map(|rk| team.iter().find(|m| m.role_key == *rk).cloned())
                        .collect()
                } else {
                    vec![]
                };
                if collaborators.is_empty() {
                    collaborators
                        .push(find_role(&team, &node.assignee_role, &default_coder).clone());
                }

                let arch_notes = blueprint
                    .as_ref()
                    .map(|b| b.architecture_notes.as_str())
                    .unwrap_or("");
                let entry_file = blueprint
                    .as_ref()
                    .map(|b| b.entry_file.as_str())
                    .unwrap_or("index.html");
                let perm = if node.permission_mode.trim().is_empty() {
                    "workspace-write"
                } else {
                    node.permission_mode.trim()
                };

                let base_brief = if !node.worker_prompt.trim().is_empty() {
                    format!(
                        "【Leader 亲笔下发给本节点的专属提示词】\n{}",
                        node.worker_prompt.trim()
                    )
                } else if !node.instruction.trim().is_empty() {
                    node.instruction.trim().to_string()
                } else {
                    format!(
                        "对目录 `{}` 中所有已生成文件进行系统集成与体验打磨：\n1. 核对 HTML/JS/CSS 引用路径、导入导出、DOM ID 与事件监听完整无遗漏；\n2. 补齐缺失细节与交互状态；\n3. 确保入口 `{}` 打开即可运行。",
                        project_dir, entry_file
                    )
                };

                let mut collab_notes: Vec<String> = Vec::new();
                let mut total_written = 0usize;
                let mut any_ok = false;
                let mut last_err = String::new();

                for (ci, member) in collaborators.iter().enumerate() {
                    if check_cancel() {
                        mark_wish_failed_or_cancelled(&hub, &live, true, "协作节点已取消");
                        return;
                    }
                    let disk_inventory = summarize_disk_files(&project_dir);
                    let peer_handover = if collab_notes.is_empty() {
                        String::new()
                    } else {
                        format!(
                            "\n\n【本节点前序协作成员产出（请在此基础上接力完善，勿重复覆盖）】\n{}\n",
                            collab_notes.join("\n\n")
                        )
                    };
                    let collab_label = if collaborators.len() > 1 {
                        format!("（同节点第 {}/{} 位协作成员）", ci + 1, collaborators.len())
                    } else {
                        String::new()
                    };
                    let step_prompt = format!(
                        "你担任「{}」{}，当前执行工作流节点「{}」。\n\n【目标需求】\n{}\n{}{}\n\n【上游圆桌共识】\n{}\n\n【架构约定】\n{}\n\n【当前磁盘文件】\n{}\n\n【各模块汇报】\n{}{}\n\n【本节点任务】\n{}\n\n本地 CLI 请直接改盘；纯 HTTP 模型请用 ```ext:relative/path 输出完整更新文件。",
                        member.role_title,
                        collab_label,
                        node.name,
                        delta_wish.as_deref().unwrap_or(&original_wish),
                        read_boss_notes_block(&live),
                        if rework_feedback.trim().is_empty() {
                            String::new()
                        } else {
                            format!("\n【打回修订要求】\n{}\n", rework_feedback.trim())
                        },
                        if roundtable_summary.is_empty() {
                            "（无）"
                        } else {
                            &roundtable_summary
                        },
                        arch_notes,
                        disk_inventory,
                        blackboard.values().cloned().collect::<Vec<_>>().join("\n\n"),
                        peer_handover,
                        base_brief,
                    );

                    let reply_target = if ci == 0 {
                        "@并行开发团队".to_string()
                    } else {
                        format!("@{}", collaborators[ci - 1].role_title)
                    };
                    match invoke_roundtable_speaker(
                        &hub,
                        &live,
                        member,
                        &team,
                        "integrating",
                        iteration,
                        "progress",
                        &reply_target,
                        &step_prompt,
                        perm,
                        cancel_rx.clone(),
                    )
                    .await
                    {
                        Ok(out) => {
                            any_ok = true;
                            let written = materialize_code_blocks(&project_dir, &out);
                            total_written += written.len();
                            collab_notes.push(format!(
                                "### @{} 完成内容\n{}",
                                member.role_title,
                                clip(&out, 1200)
                            ));
                        }
                        Err(e) => {
                            last_err = e.to_string();
                        }
                    }
                }

                let names = collaborators
                    .iter()
                    .map(|m| m.role_title.as_str())
                    .collect::<Vec<_>>()
                    .join(" + ");
                if any_ok {
                    blackboard.insert(
                        node.id.clone(),
                        format!(
                            "节点「{}」({}) 完成：\n{}",
                            node.name,
                            names,
                            collab_notes.join("\n")
                        ),
                    );
                    update_node_run(&hub, &live, &node.id, |nr| {
                        nr.status = "passed".into();
                        nr.verdict = if total_written > 0 {
                            format!("{} 协作更新 {} 个文件", names, total_written)
                        } else {
                            format!("{} 协作完成", names)
                        };
                        nr.output_preview = clip(&collab_notes.join("\n"), 240);
                        nr.elapsed_ms += node_started.elapsed().as_millis() as u64;
                    });
                } else {
                    update_node_run(&hub, &live, &node.id, |nr| {
                        nr.status = "failed".into();
                        nr.verdict = clip(&last_err, 140);
                        nr.elapsed_ms += node_started.elapsed().as_millis() as u64;
                    });
                }
                cursor += 1;
            }

            // ─── 5. CONDITIONAL VERIFICATION & REWORK ROUTING GATE ───────────
            "verify_gate" => {
                set_phase(&hub, &live, "qa_healing");
                let judge = find_role(&team, &node.assignee_role, &default_qa).clone();
                let bp_ref = blueprint.clone().unwrap_or_else(|| WishBlueprint {
                    project_name: String::new(),
                    summary: String::new(),
                    tech_stack: String::new(),
                    entry_file: "index.html".into(),
                    preview_type: "web".into(),
                    build_command: String::new(),
                    test_command: String::new(),
                    launch_command: String::new(),
                    architecture_notes: String::new(),
                });

                let qa_round = { live.lock().unwrap().qa_rounds.len() + 1 };

                let static_issues = if node.run_static_checks {
                    run_builtin_static_checks(&project_dir, &bp_ref)
                } else {
                    vec![]
                };

                let (build_cmd, build_code, build_out) = if !node.shell_command.trim().is_empty() {
                    let (code, out) = run_verification_shell(
                        &hub,
                        &project_dir,
                        node.shell_command.trim(),
                        cancel_rx.clone(),
                    )
                    .await;
                    (node.shell_command.trim().to_string(), code, out)
                } else if !bp_ref.build_command.trim().is_empty() {
                    let (code, out) = run_verification_shell(
                        &hub,
                        &project_dir,
                        &bp_ref.build_command,
                        cancel_rx.clone(),
                    )
                    .await;
                    (bp_ref.build_command.clone(), code, out)
                } else {
                    (String::new(), None, String::new())
                };

                let (test_cmd, test_code, test_out) =
                    if node.shell_command.trim().is_empty() && !bp_ref.test_command.trim().is_empty()
                    {
                        let (code, out) = run_verification_shell(
                            &hub,
                            &project_dir,
                            &bp_ref.test_command,
                            cancel_rx.clone(),
                        )
                        .await;
                        (bp_ref.test_command.clone(), code, out)
                    } else {
                        (String::new(), None, String::new())
                    };

                let (mut passed, mut score, mut summary, mut issues, qa_raw) = if node.use_ai_judge {
                    let cur_files = summarize_disk_files(&project_dir);
                    let qa_prompt = format!(
                        "你担任「{}」，执行第 {} 轮成品质量验收（最低通过分：{}）。请依据真实文件与检查结果返回 JSON 结论。\n\n【目标需求】\n{}\n{}{}\n\n【项目文件】\n{}\n\n【静态完整性检查】\n{}\n\n【构建/命令 ({}) exit={:?}】\n{}\n\n【测试 ({}) exit={:?}】\n{}\n\n请严格输出 ```json ... ```：\n```json\n{{\n  \"passed\": true,\n  \"score\": 92,\n  \"summary\": \"一句话总结\",\n  \"issues\": [\n    {{\"severity\": \"critical\", \"file\": \"index.html\", \"description\": \"问题描述\", \"fixHint\": \"修复建议\"}}\n  ]\n}}\n```",
                        judge.role_title,
                        qa_round,
                        node.min_score,
                        delta_wish.as_deref().unwrap_or(&original_wish),
                        read_boss_notes_block(&live),
                        if !node.worker_prompt.trim().is_empty() {
                            format!("\n【Leader 验收重点】\n{}\n", node.worker_prompt.trim())
                        } else if !node.instruction.trim().is_empty() {
                            format!("\n【附加验收标准】\n{}\n", node.instruction.trim())
                        } else {
                            String::new()
                        },
                        cur_files,
                        if static_issues.is_empty() {
                            "全部通过".into()
                        } else {
                            static_issues.join("\n")
                        },
                        build_cmd,
                        build_code,
                        clip(&build_out, 2200),
                        test_cmd,
                        test_code,
                        clip(&test_out, 2200),
                    );
                    let reply = invoke_roundtable_speaker(
                        &hub,
                        &live,
                        &judge,
                        &team,
                        "qa_healing",
                        qa_round,
                        "qa_report",
                        "@开发团队",
                        &qa_prompt,
                        "read-only",
                        cancel_rx.clone(),
                    )
                    .await
                    .unwrap_or_default();
                    let (p, sc, sum, iss) = parse_qa_verdict(&reply);
                    (p, sc, sum, iss, reply)
                } else {
                    (true, 100u8, "已完成静态与命令校验".into(), vec![], String::new())
                };

                if build_code.is_some_and(|c| c != 0) {
                    passed = false;
                    issues.push(WishQaIssue {
                        severity: "critical".into(),
                        file: String::new(),
                        description: format!(
                            "校验命令失败 (exit {:?}): {}",
                            build_code,
                            clip(&build_out, 400)
                        ),
                        fix_hint: "根据构建/命令报错修复".into(),
                    });
                }
                if test_code.is_some_and(|c| c != 0) {
                    passed = false;
                    issues.push(WishQaIssue {
                        severity: "critical".into(),
                        file: String::new(),
                        description: format!(
                            "测试失败 (exit {:?}): {}",
                            test_code,
                            clip(&test_out, 400)
                        ),
                        fix_hint: "根据测试报错修复".into(),
                    });
                }
                for si in &static_issues {
                    if si.starts_with("[ERROR]") {
                        passed = false;
                        issues.push(WishQaIssue {
                            severity: "critical".into(),
                            file: String::new(),
                            description: si.clone(),
                            fix_hint: "补齐缺失文件或修正引用".into(),
                        });
                    }
                }
                if node.use_ai_judge && score < node.min_score {
                    passed = false;
                    if summary.is_empty() {
                        summary = format!("得分 {} 低于门槛 {}", score, node.min_score);
                    }
                }
                if !node.pass_keyword.trim().is_empty()
                    && !qa_raw.contains(node.pass_keyword.trim())
                {
                    passed = false;
                    issues.push(WishQaIssue {
                        severity: "major".into(),
                        file: String::new(),
                        description: format!("未命中必含通过关键字 `{}`", node.pass_keyword.trim()),
                        fix_hint: "按要求补全目标内容".into(),
                    });
                }
                if !passed && score >= node.min_score && !issues.is_empty() {
                    score = node.min_score.saturating_sub(1);
                }

                let mut qa_record = WishQaRound {
                    round: qa_round,
                    build_cmd: build_cmd.clone(),
                    build_exit_code: build_code,
                    build_output: clip(&build_out, 4000),
                    test_cmd: test_cmd.clone(),
                    test_exit_code: test_code,
                    test_output: clip(&test_out, 4000),
                    static_checks: static_issues.clone(),
                    qa_persona_name: judge.persona_name.clone(),
                    passed,
                    score,
                    summary: summary.clone(),
                    issues: issues.clone(),
                    fix_summary: String::new(),
                    created_at: Utc::now(),
                };

                if passed {
                    append_qa_round(&hub, &live, qa_record);
                    rework_feedback.clear();
                    update_node_run(&hub, &live, &node.id, |nr| {
                        nr.status = "passed".into();
                        nr.score = Some(score);
                        nr.verdict = format!("验收通过 · {} 分（门槛 {}）", score, node.min_score);
                        nr.output_preview = clip(&summary, 240);
                        nr.elapsed_ms += node_started.elapsed().as_millis() as u64;
                    });
                    cursor += 1;
                    continue;
                }

                let loops_used = *node_loop_counts.get(&node.id).unwrap_or(&0);
                if loops_used >= node.max_loops || node.fail_strategy == "stop" {
                    append_qa_round(&hub, &live, qa_record);
                    update_node_run(&hub, &live, &node.id, |nr| {
                        nr.status = "failed".into();
                        nr.score = Some(score);
                        nr.verdict = format!(
                            "未通过（{} 分，已达最大回环上限 {} 轮）",
                            score, node.max_loops
                        );
                        nr.output_preview = clip(&summary, 240);
                        nr.elapsed_ms += node_started.elapsed().as_millis() as u64;
                    });
                    cursor += 1;
                    continue;
                }

                let next_loop = loops_used + 1;
                node_loop_counts.insert(node.id.clone(), next_loop);

                let issue_lines = if issues.is_empty() {
                    format!("- 评分 {} 低于门槛 {}：{}", score, node.min_score, summary)
                } else {
                    issues
                        .iter()
                        .map(|is| {
                            format!(
                                "- [{}] {} : {} (建议: {})",
                                is.severity, is.file, is.description, is.fix_hint
                            )
                        })
                        .collect::<Vec<_>>()
                        .join("\n")
                };

                if node.fail_strategy == "goto_node" {
                    let target_idx = nodes
                        .iter()
                        .position(|n| n.id == node.goto_node_id && n.id != node.id)
                        .or_else(|| {
                            nodes[..cursor]
                                .iter()
                                .rposition(|n| n.kind == "parallel_dev" || n.kind == "agent_step")
                        })
                        .unwrap_or_else(|| cursor.saturating_sub(1));
                    let target_name = nodes[target_idx].name.clone();
                    rework_feedback = format!(
                        "检验节点「{}」第 {} 轮未通过（{} 分 / 门槛 {}）：\n{}\n\n构建输出：{}\n测试输出：{}",
                        node.name,
                        qa_round,
                        score,
                        node.min_score,
                        issue_lines,
                        clip(&build_out, 1000),
                        clip(&test_out, 1000)
                    );
                    let route_label =
                        format!("回跳至「{}」重做（第 {} 轮）", target_name, next_loop);
                    qa_record.fix_summary = route_label.clone();
                    append_qa_round(&hub, &live, qa_record);
                    update_node_run(&hub, &live, &node.id, |nr| {
                        nr.status = "looping".into();
                        nr.score = Some(score);
                        nr.routed_to = route_label;
                        nr.verdict = format!("{} 分未达标，触发工作流回跳", score);
                        nr.elapsed_ms += node_started.elapsed().as_millis() as u64;
                    });
                    cursor = target_idx;
                    continue;
                }

                let fix_member = if node.fail_strategy == "specific_role"
                    && !node.fix_role.trim().is_empty()
                {
                    find_role(&team, &node.fix_role, &default_coder).clone()
                } else {
                    issues
                        .iter()
                        .find(|is| !is.file.trim().is_empty())
                        .and_then(|is| {
                            let f = is.file.trim().to_ascii_lowercase();
                            modules
                                .iter()
                                .find(|m| {
                                    m.target_files
                                        .iter()
                                        .chain(m.materialized_files.iter())
                                        .any(|tf| {
                                            tf.to_ascii_lowercase().contains(&f)
                                                || f.contains(&tf.to_ascii_lowercase())
                                        })
                                })
                                .and_then(|m| team.iter().find(|tm| tm.role_key == m.owner_role))
                                .or_else(|| {
                                    team.iter().find(|tm| {
                                        tm.owned_paths.iter().any(|op| {
                                            f.starts_with(
                                                &op.trim_start_matches("./").to_ascii_lowercase(),
                                            )
                                        })
                                    })
                                })
                        })
                        .cloned()
                        .unwrap_or_else(|| default_coder.clone())
                };

                let route_label =
                    format!("打回给「{}」修复（第 {} 轮）", fix_member.role_title, next_loop);
                update_node_run(&hub, &live, &node.id, |nr| {
                    nr.status = "looping".into();
                    nr.score = Some(score);
                    nr.routed_to = route_label.clone();
                    nr.verdict = format!("{} 分未达标，{}", score, route_label);
                });

                let fix_prompt = format!(
                    "你担任「{}」。@{} 在第 {} 轮验收中发现以下必须修复的问题，请直接响应并在目录 `{}` 中完成修复：\n\n{}\n\n【构建/测试原始输出】\n{}\n{}\n\n请直接修改磁盘文件（纯 HTTP 模型请用 ```ext:relative/path 输出完整修复文件），并说明每个问题的修复方案。",
                    fix_member.role_title,
                    judge.role_title,
                    qa_round,
                    project_dir,
                    issue_lines,
                    clip(&build_out, 1800),
                    clip(&test_out, 1800),
                );
                let fix_reply = invoke_roundtable_speaker(
                    &hub,
                    &live,
                    &fix_member,
                    &team,
                    "qa_healing",
                    qa_round,
                    "progress",
                    &format!("@{}", judge.role_title),
                    &fix_prompt,
                    "workspace-write",
                    cancel_rx.clone(),
                )
                .await
                .unwrap_or_default();
                let _ = materialize_code_blocks(&project_dir, &fix_reply);
                qa_record.fix_summary = format!("{}：{}", route_label, clip(&fix_reply, 520));
                append_qa_round(&hub, &live, qa_record);
                continue;
            }

            // ─── 6. HUMAN CHECKPOINT GATE ────────────────────────────────────
            "human_gate" => {
                {
                    let mut g = live.lock().unwrap();
                    g.waiting_gate_reason = if node.instruction.trim().is_empty() {
                        format!("人工审阅节点「{}」等待放行或打回", node.name)
                    } else {
                        node.instruction.clone()
                    };
                }
                update_node_run(&hub, &live, &node.id, |nr| {
                    nr.status = "waiting_gate".into();
                    nr.verdict = "等待人工确认".into();
                });
                let decision = wait_wish_approval(&hub, &live, &wish_id).await;
                {
                    let mut g = live.lock().unwrap();
                    g.waiting_gate_reason.clear();
                }
                match decision.action.as_str() {
                    "cancel" => {
                        mark_wish_failed_or_cancelled(&hub, &live, true, "人工闸门已取消任务");
                        return;
                    }
                    "rework" => {
                        if !decision.note.trim().is_empty() {
                            let _ = add_boss_note(&hub, &wish_id, &decision.note);
                        }
                        rework_feedback = decision.note;
                        let target_idx = nodes
                            .iter()
                            .position(|n| n.id == node.goto_node_id && n.id != node.id)
                            .unwrap_or_else(|| cursor.saturating_sub(1));
                        let target_name = nodes[target_idx].name.clone();
                        update_node_run(&hub, &live, &node.id, |nr| {
                            nr.status = "looping".into();
                            nr.routed_to = format!("人工打回至「{}」", target_name);
                            nr.verdict = "人工要求返工".into();
                        });
                        cursor = target_idx;
                        continue;
                    }
                    _ => {
                        if !decision.note.trim().is_empty() {
                            let _ = add_boss_note(&hub, &wish_id, &decision.note);
                        }
                        update_node_run(&hub, &live, &node.id, |nr| {
                            nr.status = "passed".into();
                            nr.verdict = "人工审核通过".into();
                            nr.elapsed_ms += node_started.elapsed().as_millis() as u64;
                        });
                        cursor += 1;
                    }
                }
            }

            _ => {
                cursor += 1;
            }
        }
    }

    // ─── FINAL DELIVERY SNAPSHOT ─────────────────────────────────────────────
    let entry_hint = blueprint
        .as_ref()
        .map(|b| b.entry_file.as_str())
        .unwrap_or("index.html");
    let deliverables = scan_deliverable_files(&project_dir);
    let preview_entry = detect_preview_entry(&project_dir, entry_hint, &deliverables);
    let _ = git::commit_all(
        &project_dir,
        &format!("Quorum Build Iteration #{}", iteration),
        false,
    );

    push_system_msg(
        &hub,
        &live,
        "delivered",
        iteration,
        &format!(
            "成果已交付，共生成 **{} 个文件**，目录：`{}`{}",
            deliverables.len(),
            project_dir,
            if !preview_entry.is_empty() {
                format!("\n入口文件：`{}`。", preview_entry)
            } else {
                String::new()
            }
        ),
    );

    {
        let mut g = live.lock().unwrap();
        g.deliverable_files = deliverables;
        g.preview_entry = preview_entry;
        g.active_node_id.clear();
        g.waiting_gate_reason.clear();
        g.phase = "delivered".into();
        g.status = "completed".into();
        g.finished_at = Some(Utc::now());
        g.updated_at = Utc::now();
        let _ = hub.store.save_wish_run(&g);
        hub.emit(StreamEvent::WishUpdated {
            run: Box::new(g.clone()),
        });
    }
}
