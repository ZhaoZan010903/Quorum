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

fn detect_roundtable_stance(text: &str) -> &'static str {
    let trimmed = text.trim();
    if trimmed.is_empty() {
        return "object";
    }
    let upper = trimmed.to_ascii_uppercase();
    if upper.contains("[OBJECT]") || upper.contains("[COUNTER]") {
        return "object";
    }
    if upper.contains("[GREEN]")
        || upper.contains("[AGREE]")
        || upper.contains("STANCE: AGREE")
        || trimmed.contains("亮绿灯")
        || trimmed.contains("立场：同意")
        || trimmed.contains("立场: 同意")
    {
        return "green";
    }
    if upper.contains("[AMEND]") || trimmed.contains("附条件通过") || trimmed.contains("补充修订") {
        return "amend";
    }
    let first_line = trimmed.lines().next().unwrap_or("").trim();
    if matches!(first_line, "同意" | "同意。" | "无异议" | "赞同" | "AGREE" | "GREEN")
        || (trimmed.chars().count() <= 80
            && (trimmed.contains("同意") || trimmed.contains("无异议") || trimmed.contains("赞同"))
            && !trimmed.contains("不同意")
            && !trimmed.contains("反对")
            && !trimmed.contains("异议"))
    {
        return "green";
    }
    "object"
}

fn detect_agree_stance(text: &str) -> bool {
    matches!(detect_roundtable_stance(text), "green" | "amend")
}

fn granularity_directive(g: &str) -> &'static str {
    match g.trim() {
        "coarse" => "\n【节点颗粒度：宏观阶段】聚焦全局方案、主干路径与核心接口契约，言简意赅避免过度发散。\n",
        "fine" => "\n【节点颗粒度：细粒度任务】请细致到具体文件、DOM/接口字段、边界异常与交互手感，完整落盘无占位。\n",
        _ => "",
    }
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

/// Computes effective DAG dependencies.
/// If any node defines explicit `depends_on`, honors exact flowchart edges (enabling true parallel branches!);
/// otherwise treats the node list as a clean sequential chain for full backward compatibility.
fn compute_effective_deps(nodes: &[WishWorkflowNode]) -> HashMap<String, Vec<String>> {
    let all_ids: HashSet<&str> = nodes.iter().map(|n| n.id.as_str()).collect();
    let has_explicit = nodes.iter().any(|n| {
        n.depends_on
            .iter()
            .any(|d| d != &n.id && all_ids.contains(d.as_str()))
    });
    let mut deps: HashMap<String, Vec<String>> = HashMap::new();
    if has_explicit {
        for n in nodes {
            let valid: Vec<String> = n
                .depends_on
                .iter()
                .filter(|d| *d != &n.id && all_ids.contains(d.as_str()))
                .cloned()
                .collect();
            deps.insert(n.id.clone(), valid);
        }
    } else {
        for (i, n) in nodes.iter().enumerate() {
            if i == 0 {
                deps.insert(n.id.clone(), vec![]);
            } else {
                deps.insert(n.id.clone(), vec![nodes[i - 1].id.clone()]);
            }
        }
    }
    deps
}

/// Resets `target_id` and all its transitive downstream dependents back to pending when a gate triggers `goto_node`.
fn reset_subgraph_for_rework(
    hub: &Arc<EngineHub>,
    live: &Arc<Mutex<WishRun>>,
    nodes: &[WishWorkflowNode],
    deps: &HashMap<String, Vec<String>>,
    target_id: &str,
    trigger_gate_id: &str,
    completed: &mut HashSet<String>,
) {
    let mut to_reset: HashSet<String> = HashSet::new();
    to_reset.insert(target_id.to_string());
    let mut changed = true;
    while changed {
        changed = false;
        for n in nodes {
            if to_reset.contains(&n.id) {
                continue;
            }
            if deps
                .get(&n.id)
                .is_some_and(|ds| ds.iter().any(|d| to_reset.contains(d)))
            {
                to_reset.insert(n.id.clone());
                changed = true;
            }
        }
    }
    for id in &to_reset {
        completed.remove(id);
    }
    {
        let mut g = live.lock().unwrap();
        for nr in &mut g.node_runs {
            if to_reset.contains(&nr.node_id) && nr.node_id != trigger_gate_id {
                nr.status = "pending".into();
            }
        }
        g.updated_at = Utc::now();
        let _ = hub.store.save_wish_run(&g);
        hub.emit(StreamEvent::WishUpdated {
            run: Box::new(g.clone()),
        });
    }
}

/// Parses Leader's dynamically authored flowchart DAG JSON (`workflowName`, `rationale`, `nodes[]`).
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
            .unwrap_or("Leader 动态编排流程图")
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
            for (i, item) in arr.iter().take(10).enumerate() {
                let s = |k: &str, def: &str| -> String {
                    item.get(k)
                        .and_then(|x| x.as_str())
                        .map(str::trim)
                        .filter(|z| !z.is_empty())
                        .unwrap_or(def)
                        .to_string()
                };
                let sv_roles = |k: &str| -> Vec<String> {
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
                let sv_strings = |k: &str| -> Vec<String> {
                    item.get(k)
                        .and_then(|x| x.as_array())
                        .map(|a| {
                            a.iter()
                                .filter_map(|z| z.as_str().map(str::trim))
                                .filter(|z| !z.is_empty())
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
                let participants = sv_roles("participantRoles");
                let assignee_role = if valid_keys.contains(raw_assignee.as_str()) {
                    raw_assignee
                } else if let Some(first_p) = participants.first() {
                    first_p.clone()
                } else {
                    leader_key.clone()
                };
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
                let raw_gran = s("granularity", "standard");
                let granularity = match raw_gran.as_str() {
                    "coarse" | "fine" => raw_gran,
                    _ => "standard".to_string(),
                };

                nodes.push(WishWorkflowNode {
                    id,
                    name: s("name", &format!("节点 {}", i + 1)),
                    kind: kind.clone(),
                    enabled: true,
                    depends_on: sv_strings("dependsOn"),
                    granularity,
                    leader_authored_prompt: true,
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
                        if matches!(
                            kind.as_str(),
                            "roundtable" | "leader_plan" | "verify_gate" | "human_gate"
                        ) {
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
                // Sanitize depends_on to valid node IDs in the planned graph
                let valid_ids: HashSet<String> = nodes.iter().map(|n| n.id.clone()).collect();
                for n in &mut nodes {
                    let me = n.id.clone();
                    n.depends_on.retain(|d| d != &me && valid_ids.contains(d));
                }
                return (wf_name, rationale, nodes);
            }
        }
    }

    (
        "前后端并行流程图".into(),
        "按团队成员能力自动编排：圆桌定案后前后端并行开发，再汇合联调与质量检验。".into(),
        default_workflow_nodes("parallel_fullstack", team, autopilot, max_heal_rounds),
    )
}

#[allow(clippy::too_many_arguments)]
async fn execute_agent_step_node(
    hub: Arc<EngineHub>,
    live: Arc<Mutex<WishRun>>,
    node: WishWorkflowNode,
    team: Vec<WishTeamMember>,
    default_coder: WishTeamMember,
    project_dir: String,
    original_wish: String,
    delta_wish: Option<String>,
    iteration: usize,
    roundtable_summary: String,
    arch_notes: String,
    entry_file: String,
    blackboard_snapshot: String,
    rework_feedback: String,
    cancel_rx: tokio::sync::watch::Receiver<bool>,
) -> (String, bool, String, String) {
    let node_started = Instant::now();
    let mut collaborators: Vec<WishTeamMember> = if !node.participant_roles.is_empty() {
        node.participant_roles
            .iter()
            .filter_map(|rk| team.iter().find(|m| m.role_key == *rk).cloned())
            .collect()
    } else {
        vec![]
    };
    if collaborators.is_empty() {
        collaborators.push(find_role(&team, &node.assignee_role, &default_coder).clone());
    }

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
            "在目录 `{}` 中高质量完成节点「{}」对应的工程实现与文件落盘，核对引用路径与交互闭环（入口 `{}`）。",
            project_dir, node.name, entry_file
        )
    };

    let mut collab_notes: Vec<String> = Vec::new();
    let mut total_written = 0usize;
    let mut any_ok = false;
    let mut last_err = String::new();

    for (ci, member) in collaborators.iter().enumerate() {
        if *cancel_rx.borrow() {
            return (node.id, false, String::new(), "协作节点已取消".into());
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
            "你担任「{}」{}，当前执行流程图节点「{}」。{}\n\n【目标需求】\n{}\n{}{}\n\n【上游圆桌共识】\n{}\n\n【架构约定】\n{}\n\n【当前磁盘文件】\n{}\n\n【上游节点/模块汇报】\n{}{}\n\n【本节点任务】\n{}\n\n本地 CLI 请直接改盘；纯 HTTP 模型请用 ```ext:relative/path 输出完整更新文件。",
            member.role_title,
            collab_label,
            node.name,
            granularity_directive(&node.granularity),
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
            blackboard_snapshot,
            peer_handover,
            base_brief,
        );

        let reply_target = if ci == 0 {
            if node.depends_on.is_empty() {
                "@Leader".to_string()
            } else {
                format!("@上游节点({})", node.depends_on.join(", "))
            }
        } else {
            format!("@{}", collaborators[ci - 1].role_title)
        };
        match invoke_roundtable_speaker(
            &hub,
            &live,
            member,
            &team,
            "integrating",
            &node.id,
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
        let summary_text = format!(
            "节点「{}」({}) 完成：\n{}",
            node.name,
            names,
            collab_notes.join("\n")
        );
        update_node_run(&hub, &live, &node.id, |nr| {
            nr.status = "passed".into();
            nr.verdict = if total_written > 0 {
                format!("{} 完成（更新 {} 个文件）", names, total_written)
            } else {
                format!("{} 执行完成", names)
            };
            nr.output_preview = clip(&collab_notes.join("\n"), 240);
            nr.elapsed_ms += node_started.elapsed().as_millis() as u64;
        });
        (node.id, true, summary_text, String::new())
    } else {
        update_node_run(&hub, &live, &node.id, |nr| {
            nr.status = "failed".into();
            nr.verdict = clip(&last_err, 140);
            nr.elapsed_ms += node_started.elapsed().as_millis() as u64;
        });
        (node.id, false, String::new(), last_err)
    }
}

/// Core free-form visual Flowchart DAG executor for Quorum Workbench.
/// Supports:
/// 1. `leader_auto`: Leader dynamically invents a real DAG flowchart (serial + parallel branches,
///    custom granularity, multi-member same-node & same-member multi-node, bespoke `workerPrompt`s).
/// 2. `user_defined`: Executes user's custom/saved flowchart DAG (including simultaneous parallel
///    branches like Frontend || Backend), with optional Phase 0.5 where Leader automatically authors
///    a tailored `workerPrompt` for every fixed node!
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

    // ─── PHASE 0: LEADER DYNAMIC FLOWCHART DAG DESIGN (`leader_auto`) ────────
    if workflow_mode == "leader_auto" && nodes.is_empty() {
        set_phase(&hub, &live, "team");
        let roster_desc = format_team_capability_roster(&hub, &team);
        let valid_keys: Vec<String> =
            team.iter().map(|m| format!("\"{}\"", m.role_key)).collect();

        let design_prompt = format!(
            "请作为团队总控 Leader「{}」为本项目**现场设计一张真正贴合需求与团队能力的研发流程图（DAG）**，并输出严格可解析的 ```json ... ``` 方案。\n\n【用户一句话目标】\n{}\n{}\n\n【当前目录已有文件】\n{}\n\n【团队全部成员与真实能力画像】\n{}\n\n【自由编排规则 — 严禁照抄固定模板！】\n1. **节点数与结构完全不固定（2~8 个节点）**：\n   - 轻量工具/修 Bug：可直接跳过圆桌，用 2~3 个节点快速交付；\n   - 网站/桌面软件/多端产品：可以用 `dependsOn` 编排**并行分支**（例如先开圆桌定接口契约，随后**「前端界面开发」与「后端/核心逻辑开发」共享同一个上游 `dependsOn` 同步并行执行**，再汇合到联调与独立 QA 检验门）；\n2. **自由粒度（`granularity`）**：每个节点按需指定 `\"coarse\"`（宏观阶段）/ `\"standard\"`（标准模块）/ `\"fine\"`（细粒度任务）；\n3. **灵活人员调度**：同一成员可负责多个节点；同一 `agent_step` 节点可在 `participantRoles` 里指定多个成员接力协作；\n4. **节点类型（`kind`）**：`roundtable`（圆桌共议）、`leader_plan`（蓝图拆解）、`parallel_dev`（按蓝图模块并发）、`agent_step`（可并行分支的专员/多人协作节点）、`verify_gate`（静态+命令+AI检验与回环）、`human_gate`（人工闸门）；\n5. **务必为每个执行节点亲手写具体可落地的 `workerPrompt`**（包含该节点负责的文件、契约与交付标准），并在 `assignReason` 说明选人理由；\n6. 用 `dependsOn: [\"上游节点id\"]` 表达流程图连线（起始节点为 `[]`；两个节点填相同 `dependsOn` 就会在引擎中**真正并发同步执行**！）。\n\n输出 JSON 结构：\n```json\n{{\n  \"workflowName\": \"贴合本项目的自定义流程名\",\n  \"rationale\": \"一句话说明为什么按当前需求和成员画出这张流程图\",\n  \"nodes\": [\n    {{\n      \"id\": \"英文唯一id\",\n      \"name\": \"中文节点名\",\n      \"kind\": \"roundtable | leader_plan | parallel_dev | agent_step | verify_gate | human_gate\",\n      \"dependsOn\": [],\n      \"granularity\": \"coarse | standard | fine\",\n      \"assigneeRole\": \"{}\",\n      \"participantRoles\": [{}],\n      \"synthesizerRole\": \"{}\",\n      \"consensusMode\": \"single_pass\",\n      \"pauseForReview\": false,\n      \"permissionMode\": \"workspace-write\",\n      \"workerPrompt\": \"给该节点成员量身编写的详细开发/评审提示词\",\n      \"assignReason\": \"选人依据\",\n      \"minScore\": 85,\n      \"failStrategy\": \"by_owner | goto_node\",\n      \"gotoNodeId\": \"\",\n      \"maxLoops\": 2\n    }}\n  ]\n}}\n```\n所有 roleKey 仅可从 [{}] 中选取。",
            initial_leader.role_title,
            delta_wish.as_deref().unwrap_or(&original_wish),
            read_boss_notes_block(&live),
            summarize_disk_files(&project_dir),
            roster_desc,
            initial_leader.role_key,
            valid_keys.join(", "),
            initial_leader.role_key,
            valid_keys.join(", "),
        );

        let design_reply = match invoke_roundtable_speaker(
            &hub,
            &live,
            &initial_leader,
            &team,
            "team",
            "",
            iteration,
            "proposal",
            "@全体成员",
            &design_prompt,
            "read-only",
            cancel_rx.clone(),
        )
        .await
        {
            Ok(r) => r,
            Err(e) => {
                mark_wish_failed_or_cancelled(
                    &hub,
                    &live,
                    check_cancel(),
                    &format!("Leader 自主规划流程图失败：{}", e),
                );
                return;
            }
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
                "Leader「{}」已自主绘制流程图：**{}**（{} 个节点）\n{}",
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
        nodes = default_workflow_nodes("parallel_fullstack", &team, autopilot, max_heal_rounds);
        let mut g = live.lock().unwrap();
        g.workflow_nodes = nodes.clone();
        g.node_runs = init_node_runs(&nodes);
        let _ = hub.store.save_wish_run(&g);
        hub.emit(StreamEvent::WishUpdated {
            run: Box::new(g.clone()),
        });
    }

    let deps = compute_effective_deps(&nodes);

    // Track already-completed nodes (supports breakpoint retry!)
    let mut completed: HashSet<String> = {
        let g = live.lock().unwrap();
        g.node_runs
            .iter()
            .filter(|nr| nr.status == "passed" || nr.status == "skipped")
            .map(|nr| nr.node_id.clone())
            .collect()
    };

    // Mark disabled nodes skipped right away
    for n in &nodes {
        if !n.enabled && !completed.contains(&n.id) {
            update_node_run(&hub, &live, &n.id, |nr| {
                nr.status = "skipped".into();
                nr.verdict = "节点已禁用，跳过".into();
            });
            completed.insert(n.id.clone());
        }
    }

    // ─── PHASE 0.5: LEADER AUTO-AUTHORS PROMPTS FOR FIXED/CUSTOM NODES ───────
    let need_leader_prompts: Vec<&WishWorkflowNode> = if workflow_mode != "leader_auto"
        && delta_wish.is_none()
        && completed.is_empty()
    {
        nodes
            .iter()
            .filter(|n| {
                n.enabled
                    && n.leader_authored_prompt
                    && n.worker_prompt.trim().is_empty()
                    && matches!(
                        n.kind.as_str(),
                        "roundtable" | "agent_step" | "parallel_dev" | "verify_gate"
                    )
            })
            .collect()
    } else {
        vec![]
    };

    if !need_leader_prompts.is_empty() {
        set_phase(&hub, &live, "team");
        let roster_desc = format_team_capability_roster(&hub, &team);
        let nodes_outline = nodes
            .iter()
            .filter(|n| n.enabled)
            .map(|n| {
                let d_list = deps.get(&n.id).cloned().unwrap_or_default().join(", ");
                let actors = if !n.participant_roles.is_empty() {
                    n.participant_roles.join("+")
                } else {
                    n.assignee_role.clone()
                };
                format!(
                    "- id=`{}` | 名称=「{}」 | 类型={} | 颗粒度={} | 依赖=[{}] | 负责人={} | 说明={}",
                    n.id,
                    n.name,
                    n.kind,
                    if n.granularity.is_empty() {
                        "standard"
                    } else {
                        &n.granularity
                    },
                    d_list,
                    actors,
                    n.instruction
                )
            })
            .collect::<Vec<_>>()
            .join("\n");
        let target_ids: Vec<String> = need_leader_prompts
            .iter()
            .map(|n| format!("\"{}\"", n.id))
            .collect();

        let prompt_author_req = format!(
            "你担任团队总控 Leader「{}」。用户已选定一套固定流程图，请你结合用户需求与团队成员能力，**为下列固定节点分别编写详尽、无文件冲突的专属执行提示词 (`workerPrompt`)**，输出严格 JSON。\n\n【用户目标】\n{}\n{}\n\n【团队能力画像】\n{}\n\n【用户固定流程图结构】\n{}\n\n请输出 ```json ... ```：\n```json\n{{\n  \"nodePrompts\": {{\n    \"节点id\": \"给该节点执行成员的清晰提示词（明确职责范围、目标文件、与并行兄弟节点的接口契约及验收要求）\"\n  }}\n}}\n```\n需要填写的节点 id：[{}]。",
            initial_leader.role_title,
            original_wish,
            read_boss_notes_block(&live),
            roster_desc,
            nodes_outline,
            target_ids.join(", "),
        );

        if let Ok(reply) = invoke_roundtable_speaker(
            &hub,
            &live,
            &initial_leader,
            &team,
            "team",
            "",
            iteration,
            "proposal",
            "@全体成员",
            &prompt_author_req,
            "read-only",
            cancel_rx.clone(),
        )
        .await
            && let Some(val) = extract_json_value(&reply)
            && let Some(map) = val
                .get("nodePrompts")
                .and_then(|x| x.as_object())
                .or_else(|| val.as_object())
        {
            let mut filled = 0usize;
            for n in &mut nodes {
                if n.leader_authored_prompt
                    && n.worker_prompt.trim().is_empty()
                    && let Some(p) = map
                        .get(&n.id)
                        .and_then(|x| x.as_str())
                        .map(str::trim)
                        .filter(|s| !s.is_empty())
                {
                    n.worker_prompt = p.to_string();
                    filled += 1;
                }
            }
            if filled > 0 {
                let mut g = live.lock().unwrap();
                g.workflow_nodes = nodes.clone();
                g.updated_at = Utc::now();
                let _ = hub.store.save_wish_run(&g);
                hub.emit(StreamEvent::WishUpdated {
                    run: Box::new(g.clone()),
                });
                drop(g);
                push_system_msg(
                    &hub,
                    &live,
                    "team",
                    iteration,
                    &format!(
                        "Leader「{}」已为固定流程图的 **{} 个节点** 自动撰写专属提示词。",
                        initial_leader.role_title, filled
                    ),
                );
            }
        }
        if check_cancel() {
            mark_wish_failed_or_cancelled(&hub, &live, true, "提示词编撰阶段已取消");
            return;
        }
    }

    if delta_wish.is_none() && completed.is_empty() && workflow_mode != "leader_auto" {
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
                "已按自定义流程图启动：{}\n工作目录：`{}`",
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

    // ─── MAIN TRUE-DAG FLOWCHART EXECUTION LOOP ──────────────────────────────
    loop {
        if check_cancel() {
            mark_wish_failed_or_cancelled(&hub, &live, true, "工作流已取消");
            return;
        }

        // Collect all enabled, uncompleted nodes whose dependencies are satisfied
        let mut ready_indices: Vec<usize> = Vec::new();
        for (i, n) in nodes.iter().enumerate() {
            if !n.enabled || completed.contains(&n.id) {
                continue;
            }
            let dep_ok = deps
                .get(&n.id)
                .map(|ds| ds.iter().all(|d| completed.contains(d)))
                .unwrap_or(true);
            if dep_ok {
                ready_indices.push(i);
            }
        }

        if ready_indices.is_empty() {
            // Cycle-breaker fallback if an uncompleted enabled node remains due to cyclic user edges
            if let Some(pos) = nodes
                .iter()
                .position(|n| n.enabled && !completed.contains(&n.id))
            {
                ready_indices.push(pos);
            } else {
                break;
            }
        }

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

        // ─── TRUE CONCURRENT PARALLEL BRANCHES (e.g. Frontend || Backend) ────
        let ready_agent_steps: Vec<usize> = ready_indices
            .iter()
            .copied()
            .filter(|&i| nodes[i].kind == "agent_step")
            .collect();

        if ready_agent_steps.len() >= 2 {
            set_phase(&hub, &live, "developing");
            let arch_notes = blueprint
                .as_ref()
                .map(|b| b.architecture_notes.clone())
                .unwrap_or_default();
            let entry_file = blueprint
                .as_ref()
                .map(|b| b.entry_file.clone())
                .unwrap_or_else(|| "index.html".into());
            let bb_snap = blackboard.values().cloned().collect::<Vec<_>>().join("\n\n");

            for &idx in &ready_agent_steps {
                let nid = nodes[idx].id.clone();
                update_node_run(&hub, &live, &nid, |nr| {
                    nr.status = "running".into();
                    nr.attempts += 1;
                    nr.verdict = "并行分支同步执行中...".into();
                });
            }

            let mut handles = Vec::new();
            for idx in ready_agent_steps {
                let n = nodes[idx].clone();
                handles.push(tokio::spawn(execute_agent_step_node(
                    Arc::clone(&hub),
                    Arc::clone(&live),
                    n,
                    team.clone(),
                    default_coder.clone(),
                    project_dir.clone(),
                    original_wish.clone(),
                    delta_wish.clone(),
                    iteration,
                    roundtable_summary.clone(),
                    arch_notes.clone(),
                    entry_file.clone(),
                    bb_snap.clone(),
                    rework_feedback.clone(),
                    cancel_rx.clone(),
                )));
            }

            let mut any_failed_err: Option<String> = None;
            for h in handles {
                if let Ok((nid, ok, summary_txt, err_msg)) = h.await {
                    if ok {
                        blackboard.insert(nid.clone(), summary_txt);
                        completed.insert(nid);
                    } else {
                        any_failed_err = Some(err_msg);
                    }
                }
            }
            if let Some(err) = any_failed_err {
                mark_wish_failed_or_cancelled(
                    &hub,
                    &live,
                    check_cancel(),
                    &format!("并行分支执行失败：{}", err),
                );
                return;
            }
            continue;
        }

        // Single ready node execution
        let cursor = ready_indices[0];
        let node = nodes[cursor].clone();
        let node_started = Instant::now();

        update_node_run(&hub, &live, &node.id, |nr| {
            nr.status = "running".into();
            nr.attempts += 1;
            nr.verdict.clear();
        });

        match node.kind.as_str() {
            // ─── 1. ROUNDTABLE CONSENSUS NODE ────────────────────────────────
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
                let gran_blk = granularity_directive(&node.granularity);

                if node.consensus_mode == "unanimous" && participants.len() >= 2 {
                    let mut transcript: Vec<String> = Vec::new();
                    let mut agreed_roles: HashSet<String> = HashSet::new();
                    let max_r = if node.max_rounds == 0 {
                        6
                    } else {
                        node.max_rounds.clamp(2, 12)
                    };
                    let mut reached = false;
                    let mut last_round_used = 1usize;

                    // ── ROUND 1: CONCURRENT INDEPENDENT PROPOSALS (3x faster, zero groupthink!) ──
                    update_node_run(&hub, &live, &node.id, |nr| {
                        nr.verdict = format!(
                            "第 1/{} 轮 · {} 位成员并发发表独立方案...",
                            max_r,
                            participants.len()
                        );
                    });

                    let mut r1_handles = Vec::new();
                    for spk in &participants {
                        let hub_c = Arc::clone(&hub);
                        let live_c = Arc::clone(&live);
                        let spk_c = spk.clone();
                        let team_c = team.clone();
                        let node_id_c = node.id.clone();
                        let cancel_c = cancel_rx.clone();
                        let prompt = format!(
                            "你担任「{}」，正在「{}」圆桌第 1 轮（并发独立提案）。{}\n\n【目标需求】\n{}\n{}{}{}\n【当前目录摘要（已提供，请勿再调用工具探测目录）】\n{}\n\n请直接从你的专业视角给出独立方案（320字以内）：\n1. 核心产品/体验观点与隐性风险；\n2. 推荐技术选型；\n3. 你负责的模块边界与跨角色接口契约。",
                            spk.role_title,
                            node.name,
                            gran_blk,
                            delta_wish.as_deref().unwrap_or(&original_wish),
                            read_boss_notes_block(&live),
                            extra_inst,
                            rework_blk,
                            existing_files,
                        );
                        r1_handles.push(tokio::spawn(async move {
                            let res = invoke_roundtable_speaker(
                                &hub_c,
                                &live_c,
                                &spk_c,
                                &team_c,
                                "roundtable",
                                &node_id_c,
                                1,
                                "proposal",
                                "@全体成员",
                                &prompt,
                                "read-only",
                                cancel_c,
                            )
                            .await;
                            (spk_c, res)
                        }));
                    }

                    let mut prev_speaker = synth.role_title.clone();
                    for h in r1_handles {
                        let Ok((spk, res)) = h.await else {
                            continue;
                        };
                        match res {
                            Ok(reply) => {
                                transcript.push(format!(
                                    "### R1 · @{}\n{}",
                                    spk.role_title,
                                    clip(&reply, 1400)
                                ));
                                prev_speaker = spk.role_title.clone();
                            }
                            Err(e) => {
                                let reason = format!("{} 第1轮提案失败：{}", spk.role_title, e);
                                update_node_run(&hub, &live, &node.id, |nr| {
                                    nr.status = "failed".into();
                                    nr.verdict = clip(&reason, 160);
                                });
                                mark_wish_failed_or_cancelled(
                                    &hub,
                                    &live,
                                    check_cancel(),
                                    &reason,
                                );
                                return;
                            }
                        }
                    }

                    // ── ROUNDS 2..=max_r: CROSS-CRITIQUE & EXPLICIT GREEN-LIGHT QUORUM ──
                    'debate: for r in 2..=max_r {
                        last_round_used = r;
                        for spk in &participants {
                            if check_cancel() {
                                mark_wish_failed_or_cancelled(&hub, &live, true, "圆桌阶段已取消");
                                return;
                            }
                            let prompt = format!(
                                "你担任「{}」，正在「{}」圆桌第 {}/{} 轮（交叉质疑与亮绿灯表决）。{}\n\n【目标需求】\n{}\n{}{}{}\n【已发言记录】\n{}\n\n请综合审阅所有队友意见并直接回应 @{}，**第一行必须明确表态标签**：\n- `[GREEN]`：🟢 亮绿灯，完全认同当前整合方案并确认你的模块边界与接口契约（附 2–3 条确认要点）；\n- `[AMEND]`：🟡 附条件亮绿灯，总体赞同但补充 1–2 条具体接口/边界补丁；\n- `[OBJECT]`：🔴 提出异议，指出明确阻塞隐患并给出可落地替代方案（280字以内）。",
                                spk.role_title,
                                node.name,
                                r,
                                max_r,
                                gran_blk,
                                delta_wish.as_deref().unwrap_or(&original_wish),
                                read_boss_notes_block(&live),
                                extra_inst,
                                rework_blk,
                                transcript.join("\n\n"),
                                prev_speaker,
                            );
                            let reply = match invoke_roundtable_speaker(
                                &hub,
                                &live,
                                spk,
                                &team,
                                "roundtable",
                                &node.id,
                                r,
                                "critique",
                                &format!("@{}", prev_speaker),
                                &prompt,
                                "read-only",
                                cancel_rx.clone(),
                            )
                            .await
                            {
                                Ok(txt) => txt,
                                Err(e) => {
                                    let reason = format!("{} 第{}轮表决失败：{}", spk.role_title, r, e);
                                    update_node_run(&hub, &live, &node.id, |nr| {
                                        nr.status = "failed".into();
                                        nr.verdict = clip(&reason, 160);
                                    });
                                    mark_wish_failed_or_cancelled(
                                        &hub,
                                        &live,
                                        check_cancel(),
                                        &reason,
                                    );
                                    return;
                                }
                            };
                            transcript.push(format!(
                                "### R{} · @{}\n{}",
                                r,
                                spk.role_title,
                                clip(&reply, 1400)
                            ));
                            prev_speaker = spk.role_title.clone();
                            if detect_agree_stance(&reply) {
                                agreed_roles.insert(spk.role_key.clone());
                            } else {
                                agreed_roles.clear();
                            }
                            let green_cnt = agreed_roles.len();
                            let total_cnt = participants.len();
                            update_node_run(&hub, &live, &node.id, |nr| {
                                nr.verdict = format!(
                                    "第 {}/{} 轮表决 · 🟢 已亮绿灯 {}/{}",
                                    r, max_r, green_cnt, total_cnt
                                );
                            });
                            if green_cnt >= total_cnt {
                                reached = true;
                                break 'debate;
                            }
                        }
                    }

                    // ── MANDATORY LEADER CLOSING SUMMARY & ENGINEERING CHARTER ──
                    update_node_run(&hub, &live, &node.id, |nr| {
                        nr.verdict = format!(
                            "{} · 等待 Leader「{}」终局总结与拍板...",
                            if reached {
                                format!("🟢 全员亮绿灯 ({}/{})", participants.len(), participants.len())
                            } else {
                                format!("已完成 {} 轮讨论", last_round_used)
                            },
                            synth.role_title
                        );
                    });

                    let synth_prompt = format!(
                        "你担任圆桌拍板官 Leader「{}」。全体参会成员已完成 {} 轮讨论（{}）。\n请发表**正式的终局总结与工程契约定案**，面向全体下游开发成员清晰输出：\n1. **表决与共识结论**：简要汇总各方核心共识与采纳的补丁；\n2. **最终技术选型与目录分工**：明确锁定的技术栈及各成员独占文件路径（严禁多人写同一文件冲突）；\n3. **跨模块接口契约**：锁定核心数据结构、函数/事件/API 名称；\n4. **交互与验收红线**：明确下游联调与 QA 必须守住的质量底线（550字以内）。\n\n【圆桌完整记录】\n{}",
                        synth.role_title,
                        last_round_used,
                        if reached {
                            format!("🟢 全员亮绿灯达成共识 {}/{}", participants.len(), participants.len())
                        } else {
                            "已达最大讨论轮次，请综合各方意见终局拍板".to_string()
                        },
                        transcript.join("\n\n")
                    );
                    let final_con = invoke_roundtable_speaker(
                        &hub,
                        &live,
                        &synth,
                        &team,
                        "roundtable",
                        &node.id,
                        last_round_used + 1,
                        "consensus",
                        "@全体成员",
                        &synth_prompt,
                        "read-only",
                        cancel_rx.clone(),
                    )
                    .await
                    .unwrap_or_else(|_| transcript.join("\n\n"));

                    roundtable_summary = format!(
                        "### 圆桌终局定案（@{} 拍板总结）\n{}\n\n---\n{}",
                        synth.role_title,
                        clip(&final_con, 2600),
                        transcript.join("\n\n"),
                    );
                    blackboard.insert(node.id.clone(), clip(&final_con, 2200));
                    update_node_run(&hub, &live, &node.id, |nr| {
                        nr.status = "passed".into();
                        nr.verdict = if reached {
                            format!("🟢 全员亮绿灯（{}/{}）· Leader 已终局拍板", participants.len(), participants.len())
                        } else {
                            format!("完成 {} 轮讨论 · Leader 已终局拍板", last_round_used)
                        };
                        nr.output_preview = clip(&final_con, 260);
                        nr.elapsed_ms += node_started.elapsed().as_millis() as u64;
                    });
                } else {
                    let lead_prompt = if let Some(ref delta) = delta_wish {
                        format!(
                            "你担任「{}」。发起人提出第 {} 轮迭代需求：{}{}\n\n【本轮需求】\n{}\n\n【原始目标】\n{}\n{}{}\n【当前目录摘要（已提供，请勿再调用工具探测目录）】\n{}\n\n请直接发表你的观点、技术选型建议与原型修改范围（450字以内）。",
                            synth.role_title,
                            iteration,
                            gran_blk,
                            read_boss_notes_block(&live),
                            delta,
                            original_wish,
                            extra_inst,
                            rework_blk,
                            existing_files
                        )
                    } else {
                        format!(
                            "你担任「{}」。请针对目标主持产品与架构圆桌首发方案：{}{}\n\n【目标需求】\n{}\n{}{}\n【当前目录摘要（已提供，请勿再调用工具探测目录）】\n{}\n\n请直接输出完整结论：1. 产品观点与核心功能边界（全部真实可用）；2. 技术选型（若未指定框架，优先零构建依赖 HTML5 + CSS3 + ES Modules）；3. 原型结构与交互设计；4. 清晰验收标准。",
                            synth.role_title,
                            gran_blk,
                            read_boss_notes_block(&live),
                            original_wish,
                            extra_inst,
                            rework_blk,
                            existing_files,
                        )
                    };
                    let lead_reply = match invoke_roundtable_speaker(
                        &hub,
                        &live,
                        &synth,
                        &team,
                        "roundtable",
                        &node.id,
                        1,
                        "proposal",
                        "@全体成员",
                        &lead_prompt,
                        "read-only",
                        cancel_rx.clone(),
                    )
                    .await
                    {
                        Ok(txt) => txt,
                        Err(e) => {
                            let reason = format!("{} 提案失败：{}", synth.role_title, e);
                            update_node_run(&hub, &live, &node.id, |nr| {
                                nr.status = "failed".into();
                                nr.verdict = clip(&reason, 160);
                            });
                            mark_wish_failed_or_cancelled(
                                &hub,
                                &live,
                                check_cancel(),
                                &reason,
                            );
                            return;
                        }
                    };

                    let mut notes = vec![format!(
                        "### @{} 初始提案\n{}",
                        synth.role_title,
                        clip(&lead_reply, 2200)
                    )];
                    let mut prev_title = synth.role_title.clone();
                    let mut green_count = 1usize;

                    for (round_no, rev) in
                        (2usize..).zip(participants.iter().filter(|m| m.role_key != synth.role_key))
                    {
                        if check_cancel() {
                            mark_wish_failed_or_cancelled(&hub, &live, true, "圆桌评审已取消");
                            return;
                        }
                        let critique_prompt = format!(
                            "你担任「{}」。请审阅前面队友的方案并直接回应 @{}（无需探测目录，直接发表观点）：\n\n{}\n\n【目标需求】\n{}\n{}\n\n首行请明确标注 `[GREEN]`（🟢 亮绿灯同意）、`[AMEND]`（🟡 补充修订）或 `[OBJECT]`（🔴 提出异议），再从你的专业视角锁定技术选型、原型隐患与你负责的接口/文件边界（320字以内）。",
                            rev.role_title,
                            prev_title,
                            notes.join("\n\n"),
                            delta_wish.as_deref().unwrap_or(&original_wish),
                            read_boss_notes_block(&live),
                        );
                        let rev_reply = match invoke_roundtable_speaker(
                            &hub,
                            &live,
                            rev,
                            &team,
                            "roundtable",
                            &node.id,
                            round_no,
                            "critique",
                            &format!("@{}", prev_title),
                            &critique_prompt,
                            "read-only",
                            cancel_rx.clone(),
                        )
                        .await
                        {
                            Ok(txt) => txt,
                            Err(e) => {
                                let reason = format!("{} 评审失败：{}", rev.role_title, e);
                                update_node_run(&hub, &live, &node.id, |nr| {
                                    nr.status = "failed".into();
                                    nr.verdict = clip(&reason, 160);
                                });
                                mark_wish_failed_or_cancelled(
                                    &hub,
                                    &live,
                                    check_cancel(),
                                    &reason,
                                );
                                return;
                            }
                        };
                        if detect_agree_stance(&rev_reply) {
                            green_count += 1;
                        }
                        notes.push(format!(
                            "### @{} 意见\n{}",
                            rev.role_title,
                            clip(&rev_reply, 1500)
                        ));
                        prev_title = rev.role_title.clone();
                    }

                    // Mandatory Leader Closing Summary even in single_pass mode!
                    let closing_prompt = format!(
                        "你担任圆桌主持人 Leader「{}」。所有成员已发表完意见，请你做**终局总结与拍板定案**（450字以内）：\n1. 总结各方共识与采纳的补充建议；\n2. 锁定技术选型、目录与独占文件边界；\n3. 明确跨模块接口契约与下游验收标准。\n\n【圆桌记录】\n{}",
                        synth.role_title,
                        notes.join("\n\n"),
                    );
                    let closing_reply = invoke_roundtable_speaker(
                        &hub,
                        &live,
                        &synth,
                        &team,
                        "roundtable",
                        &node.id,
                        participants.len() + 1,
                        "consensus",
                        "@全体成员",
                        &closing_prompt,
                        "read-only",
                        cancel_rx.clone(),
                    )
                    .await
                    .unwrap_or_else(|_| lead_reply.clone());

                    roundtable_summary = format!(
                        "### 圆桌终局定案（@{} 拍板总结）\n{}\n\n---\n{}",
                        synth.role_title,
                        clip(&closing_reply, 2400),
                        notes.join("\n\n"),
                    );
                    blackboard.insert(node.id.clone(), clip(&closing_reply, 2200));
                    update_node_run(&hub, &live, &node.id, |nr| {
                        nr.status = "passed".into();
                        nr.verdict = format!(
                            "🟢 绿灯 {}/{} · Leader 已完成终局总结定案",
                            green_count,
                            participants.len()
                        );
                        nr.output_preview = clip(&closing_reply, 260);
                        nr.elapsed_ms += node_started.elapsed().as_millis() as u64;
                    });
                }

                if node.pause_for_review {
                    {
                        let mut g = live.lock().unwrap();
                        g.waiting_gate_reason = format!(
                            "圆桌「{}」已完成技术选型与原型方案，请查看后点击放行，或填意见打回重议",
                            node.name
                        );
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

                blackboard.insert(node.id.clone(), clip(&roundtable_summary, 2400));
                completed.insert(node.id.clone());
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
                    "请作为团队 Leader「{}」整理圆桌共识并正式下达任务派工单，输出严格可解析的 JSON 蓝图（置于 ```json ... ``` 代码块中）。{}\n\n【目标需求】\n{}\n{}{}{}\n\n【上游圆桌共议结果（请充分吸收其中的技术选型与原型设计）】\n{}\n\n【当前目录已有文件】\n{}\n\n【团队编制与能力清单（同一成员可负责多个模块；请为每个模块在 `workerPrompt` 中亲手写一份给该成员量身定制的完整开发提示词！）】\n{}\n\nJSON 格式：\n```json\n{{\n  \"projectName\": \"项目名\",\n  \"summary\": \"一句话概述\",\n  \"techStack\": \"HTML5 + CSS3 + ES Modules\",\n  \"entryFile\": \"index.html\",\n  \"previewType\": \"web\",\n  \"buildCommand\": \"\",\n  \"testCommand\": \"\",\n  \"launchCommand\": \"\",\n  \"architectureNotes\": \"共享 DOM ID、CSS 变量、模块导出接口约定\",\n  \"modules\": [\n    {{\n      \"id\": \"scaffold\",\n      \"title\": \"壳层与视觉系统\",\n      \"description\": \"创建入口 HTML 与样式系统\",\n      \"ownerRole\": \"{}\",\n      \"assignReason\": \"该成员擅长现代视觉布局且具备写入权限\",\n      \"workerPrompt\": \"你是本项目的界面负责工程师，请严格按以下要求创建 index.html 与 css/styles.css...\",\n      \"dependsOn\": [],\n      \"targetFiles\": [\"index.html\", \"css/styles.css\"],\n      \"contract\": \"明确 DOM ID 与入口脚本路径\",\n      \"acceptanceCriteria\": \"结构完整、无错位\"\n    }}\n  ]\n}}\n```\nmodules 控制在 2~5 个，目标文件尽量不重叠以支持并行；ownerRole 仅可从 [{}] 中选择；每个模块都必须填写具体可执行的 `workerPrompt`。",
                    planner.role_title,
                    granularity_directive(&node.granularity),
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

                let plan_reply = match invoke_roundtable_speaker(
                    &hub,
                    &live,
                    &planner,
                    &team,
                    "roundtable",
                    &node.id,
                    iteration,
                    "consensus",
                    "@全体成员",
                    &plan_prompt,
                    "read-only",
                    cancel_rx.clone(),
                )
                .await
                {
                    Ok(txt) => txt,
                    Err(e) => {
                        let reason = format!("Leader 派工失败：{}", e);
                        update_node_run(&hub, &live, &node.id, |nr| {
                            nr.status = "failed".into();
                            nr.verdict = clip(&reason, 160);
                        });
                        mark_wish_failed_or_cancelled(&hub, &live, check_cancel(), &reason);
                        return;
                    }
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
                completed.insert(node.id.clone());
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
                                format!("流程图节点「{}」直接指派", node.name)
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
                                vec![
                                    "index.html".into(),
                                    "css/styles.css".into(),
                                    "js/app.js".into(),
                                ]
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

                    let mut mod_ready: Vec<usize> = Vec::new();
                    let mut claimed_files: HashSet<String> = HashSet::new();

                    for (i, m) in modules.iter().enumerate() {
                        if m.status != "pending" {
                            continue;
                        }
                        if !m.depends_on.iter().all(|d| completed_ids.contains(d)) {
                            continue;
                        }
                        let collides = !mod_ready.is_empty()
                            && m.target_files
                                .iter()
                                .any(|f| claimed_files.contains(&f.to_ascii_lowercase()));
                        if collides {
                            continue;
                        }
                        for f in &m.target_files {
                            claimed_files.insert(f.to_ascii_lowercase());
                        }
                        mod_ready.push(i);
                        if mod_ready.len() >= 3 {
                            break;
                        }
                    }

                    if mod_ready.is_empty() {
                        if let Some(pos) = modules.iter().position(|m| m.status == "pending") {
                            mod_ready.push(pos);
                        } else {
                            break;
                        }
                    }

                    for &i in &mod_ready {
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
                    boss_notes_now.push_str(granularity_directive(&node.granularity));

                    let mut handles = Vec::new();
                    for idx in mod_ready {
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
                completed.insert(node.id.clone());
            }

            // ─── 4. SINGLE SPECIALIST / MULTI-AGENT COLLABORATIVE STEP ───────
            "agent_step" => {
                set_phase(&hub, &live, "integrating");
                let arch_notes = blueprint
                    .as_ref()
                    .map(|b| b.architecture_notes.clone())
                    .unwrap_or_default();
                let entry_file = blueprint
                    .as_ref()
                    .map(|b| b.entry_file.clone())
                    .unwrap_or_else(|| "index.html".into());
                let bb_snap = blackboard.values().cloned().collect::<Vec<_>>().join("\n\n");
                let (nid, ok, summary_txt, err_msg) = execute_agent_step_node(
                    Arc::clone(&hub),
                    Arc::clone(&live),
                    node.clone(),
                    team.clone(),
                    default_coder.clone(),
                    project_dir.clone(),
                    original_wish.clone(),
                    delta_wish.clone(),
                    iteration,
                    roundtable_summary.clone(),
                    arch_notes,
                    entry_file,
                    bb_snap,
                    rework_feedback.clone(),
                    cancel_rx.clone(),
                )
                .await;
                if ok {
                    blackboard.insert(nid.clone(), summary_txt);
                    completed.insert(nid);
                } else if check_cancel() {
                    mark_wish_failed_or_cancelled(&hub, &live, true, "节点已取消");
                    return;
                } else {
                    mark_wish_failed_or_cancelled(
                        &hub,
                        &live,
                        false,
                        &format!("节点「{}」执行失败：{}", node.name, err_msg),
                    );
                    return;
                }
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
                        &node.id,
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
                    completed.insert(node.id.clone());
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
                    completed.insert(node.id.clone());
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
                    let target_id = nodes[target_idx].id.clone();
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
                        nr.verdict = format!("{} 分未达标，触发流程图回跳", score);
                        nr.elapsed_ms += node_started.elapsed().as_millis() as u64;
                    });
                    reset_subgraph_for_rework(
                        &hub,
                        &live,
                        &nodes,
                        &deps,
                        &target_id,
                        &node.id,
                        &mut completed,
                    );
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
                    &node.id,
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
                        let target_id = nodes[target_idx].id.clone();
                        let target_name = nodes[target_idx].name.clone();
                        update_node_run(&hub, &live, &node.id, |nr| {
                            nr.status = "looping".into();
                            nr.routed_to = format!("人工打回至「{}」", target_name);
                            nr.verdict = "人工要求返工".into();
                        });
                        reset_subgraph_for_rework(
                            &hub,
                            &live,
                            &nodes,
                            &deps,
                            &target_id,
                            &node.id,
                            &mut completed,
                        );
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
                        completed.insert(node.id.clone());
                    }
                }
            }

            _ => {
                completed.insert(node.id.clone());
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
