use crate::engine::EngineHub;
use crate::git;
use crate::model::*;
use crate::runner::{ChatMessage, RunDelta, RunRequest};
use crate::worktree;
use anyhow::{anyhow, Result};
use chrono::Utc;
use serde::Deserialize;
use std::collections::HashMap;
use std::sync::{Arc, Mutex};
use tokio::task::JoinHandle;

#[derive(Debug, Clone, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct CreateSessionInput {
    #[serde(default)]
    pub title: String,
    #[serde(default)]
    pub project_id: String,
    pub cwd: String,
    #[serde(default)]
    pub use_worktree: bool,
    #[serde(default)]
    pub board_card_id: String,
    #[serde(default)]
    pub pinned_files: Vec<String>,
    #[serde(default = "default_true")]
    pub include_project_spec: bool,
    #[serde(default)]
    pub persona_id: String,
}

fn default_true() -> bool {
    true
}

#[derive(Debug, Clone, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct SendTurnInput {
    pub prompt: String,
    pub persona_id: String,
    #[serde(default)]
    pub model: String,
    #[serde(default)]
    pub effort: String,
    #[serde(default)]
    pub permission_mode: String,
    #[serde(default = "default_true")]
    pub enable_plugins: bool,
    #[serde(default)]
    pub attached_files: Vec<String>,
}

pub fn create_session(hub: &Arc<EngineHub>, input: CreateSessionInput) -> Result<Session> {
    let mut cwd = input.cwd.trim().to_string();
    let mut wt_path = String::new();
    let mut wt_branch = String::new();

    if input.use_worktree && !cwd.is_empty() {
        let label = if input.title.trim().is_empty() {
            "session"
        } else {
            input.title.trim()
        };
        let wt = worktree::create(&cwd, label)?;
        wt_path = wt.path.clone();
        wt_branch = wt.branch.clone();
        cwd = wt.path;
    }

    let now = Utc::now();
    let session = Session {
        id: format!("sess-{}", &uuid::Uuid::new_v4().to_string()[..12]),
        title: if input.title.trim().is_empty() {
            "新长链路对话".into()
        } else {
            input.title.trim().to_string()
        },
        project_id: input.project_id,
        cwd,
        worktree_path: wt_path,
        worktree_branch: wt_branch,
        board_card_id: input.board_card_id,
        forked_from_session_id: String::new(),
        forked_from_turn: None,
        pinned_files: input.pinned_files,
        include_project_spec: input.include_project_spec,
        compacted_summary: String::new(),
        compacted_up_to_turn: 0,
        native_sessions: HashMap::new(),
        active_persona_id: input.persona_id,
        status: "idle".into(),
        turns: vec![],
        created_at: now,
        updated_at: now,
    };

    hub.store.save_session(&session)?;
    hub.emit(StreamEvent::SessionUpdated {
        session: session.clone(),
    });
    Ok(session)
}

/// Sends a new turn inside an existing Long-Chain Session.
/// Supports switching Agents/Models mid-conversation with automatic structured handoff context,
/// native CLI session resume when continuing the same CLI, and full `messages[]` for HTTP APIs.
pub fn send_turn(
    hub: &Arc<EngineHub>,
    session_id: &str,
    input: SendTurnInput,
) -> Result<(Session, JoinHandle<()>)> {
    if input.prompt.trim().is_empty() {
        return Err(anyhow!("消息内容不能为空"));
    }

    let mut session = hub.store.load_session(session_id)?;
    if session.status == "running" {
        return Err(anyhow!("当前会话仍有任务正在执行，请等待完成或先中止"));
    }

    let (persona, provider) = hub.resolve_persona_and_provider(&input.persona_id)?;
    let model = if !input.model.trim().is_empty() {
        input.model.trim().to_string()
    } else if !persona.model.trim().is_empty() {
        persona.model.clone()
    } else {
        provider.default_model.clone()
    };
    let effort = if !input.effort.trim().is_empty() {
        input.effort.trim().to_string()
    } else {
        persona.effort.clone()
    };
    let perm = if !input.permission_mode.trim().is_empty() {
        input.permission_mode.trim().to_string()
    } else {
        persona.permission_mode.clone()
    };

    // Auto-title session from first prompt if still generic
    if session.turns.is_empty()
        && (session.title == "新长链路对话" || session.title.trim().is_empty())
    {
        session.title = input
            .prompt
            .lines()
            .next()
            .unwrap_or("新对话")
            .trim()
            .chars()
            .take(36)
            .collect();
    }

    let last_completed = session
        .turns
        .iter()
        .rev()
        .find(|t| t.status == "completed");
    let same_provider_as_last = last_completed
        .map(|t| t.provider_id == provider.id)
        .unwrap_or(false);

    let existing_native_sid = session
        .native_sessions
        .get(&provider.id)
        .cloned()
        .unwrap_or_default();
    let can_native_resume = provider.protocol == ProviderProtocol::Cli
        && provider.supports_resume
        && !existing_native_sid.is_empty()
        && same_provider_as_last;

    let handoff_injected = !session.turns.is_empty() && !can_native_resume;

    // Build context-rich prompt & HTTP chat messages
    let (assembled_prompt, chat_messages) = build_long_chain_context(
        &session,
        &provider,
        &input.prompt,
        &input.attached_files,
        can_native_resume,
    );

    let turn_index = session.turns.len();
    let turn_id = format!("turn-{}", &uuid::Uuid::new_v4().to_string()[..10]);
    let turn = SessionTurn {
        id: turn_id.clone(),
        index: turn_index,
        persona_id: persona.id.clone(),
        persona_name: persona.name.clone(),
        provider_id: provider.id.clone(),
        model: model.clone(),
        effort: effort.clone(),
        permission_mode: perm.clone(),
        prompt: input.prompt.clone(),
        attached_files: input.attached_files.clone(),
        response: String::new(),
        thinking: String::new(),
        tool_calls: vec![],
        touched_files: vec![],
        warnings: vec![],
        raw_log: String::new(),
        status: "running".into(),
        error: String::new(),
        exit_code: 0,
        input_tokens: 0,
        output_tokens: 0,
        elapsed_ms: 0,
        native_session_id: if can_native_resume {
            existing_native_sid.clone()
        } else {
            String::new()
        },
        handoff_injected,
        created_at: Utc::now(),
        finished_at: None,
    };

    session.turns.push(turn);
    session.active_persona_id = persona.id.clone();
    session.status = "running".into();
    session.updated_at = Utc::now();
    hub.store.save_session(&session)?;
    hub.emit(StreamEvent::SessionUpdated {
        session: session.clone(),
    });
    hub.auto_move_board_card(&session.board_card_id, "running");

    let run_req = RunRequest {
        provider: provider.clone(),
        cwd: session.cwd.clone(),
        prompt: assembled_prompt,
        system_prompt: persona.system_prompt.clone(),
        messages: chat_messages,
        model,
        effort,
        permission_mode: perm,
        enable_plugins: input.enable_plugins,
        session_id: if can_native_resume {
            existing_native_sid
        } else {
            String::new()
        },
        temperature: persona.temperature,
        extra_env: persona.extra_env.clone(),
    };

    let hub_c = Arc::clone(hub);
    let sid = session.id.clone();
    let tid = turn_id.clone();
    let cancel_rx = hub.register_cancel(&sid);
    let live_session = Arc::new(Mutex::new(session.clone()));
    let live_c = Arc::clone(&live_session);

    let handle = tokio::spawn(async move {
        let hub_emit = Arc::clone(&hub_c);
        let sid_emit = sid.clone();
        let tid_emit = tid.clone();
        let live_emit = Arc::clone(&live_c);

        let emit = Arc::new(move |delta: RunDelta| {
            match delta {
                RunDelta::Text(t) => {
                    if let Ok(mut guard) = live_emit.lock()
                        && let Some(turn) = guard.turns.iter_mut().find(|x| x.id == tid_emit) {
                            turn.response.push_str(&t);
                        }
                    hub_emit.emit(StreamEvent::SessionTurnDelta {
                        session_id: sid_emit.clone(),
                        turn_id: tid_emit.clone(),
                        channel: "text".into(),
                        delta: t,
                    });
                }
                RunDelta::ReplaceText(t) => {
                    if let Ok(mut guard) = live_emit.lock()
                        && let Some(turn) = guard.turns.iter_mut().find(|x| x.id == tid_emit) {
                            turn.response = t.clone();
                        }
                    hub_emit.emit(StreamEvent::SessionTurnDelta {
                        session_id: sid_emit.clone(),
                        turn_id: tid_emit.clone(),
                        channel: "replace_text".into(),
                        delta: t,
                    });
                }
                RunDelta::Thinking(t) => {
                    if let Ok(mut guard) = live_emit.lock()
                        && let Some(turn) = guard.turns.iter_mut().find(|x| x.id == tid_emit) {
                            turn.thinking.push_str(&t);
                        }
                    hub_emit.emit(StreamEvent::SessionTurnDelta {
                        session_id: sid_emit.clone(),
                        turn_id: tid_emit.clone(),
                        channel: "thinking".into(),
                        delta: t,
                    });
                }
                RunDelta::Log(l) => {
                    hub_emit.emit(StreamEvent::SessionTurnDelta {
                        session_id: sid_emit.clone(),
                        turn_id: tid_emit.clone(),
                        channel: "log".into(),
                        delta: l,
                    });
                }
                RunDelta::Warning(w) => {
                    hub_emit.emit(StreamEvent::SessionTurnDelta {
                        session_id: sid_emit.clone(),
                        turn_id: tid_emit.clone(),
                        channel: "warning".into(),
                        delta: w,
                    });
                }
                RunDelta::ToolCall(tc) => {
                    if let Ok(mut guard) = live_emit.lock()
                        && let Some(turn) = guard.turns.iter_mut().find(|x| x.id == tid_emit) {
                            turn.tool_calls.push(tc.clone());
                        }
                    hub_emit.emit(StreamEvent::SessionTurnTool {
                        session_id: sid_emit.clone(),
                        turn_id: tid_emit.clone(),
                        tool_call: tc,
                    });
                }
                RunDelta::TouchedFile(path) => {
                    if let Ok(mut guard) = live_emit.lock()
                        && let Some(turn) = guard.turns.iter_mut().find(|x| x.id == tid_emit)
                            && !path.is_empty() && !turn.touched_files.contains(&path) {
                                turn.touched_files.push(path);
                            }
                }
                RunDelta::SessionId(nsid) => {
                    if let Ok(mut guard) = live_emit.lock()
                        && let Some(turn) = guard.turns.iter_mut().find(|x| x.id == tid_emit) {
                            turn.native_session_id = nsid.clone();
                            let pid = turn.provider_id.clone();
                            guard.native_sessions.insert(pid, nsid);
                        }
                }
                RunDelta::Usage { input, output } => {
                    if let Ok(mut guard) = live_emit.lock()
                        && let Some(turn) = guard.turns.iter_mut().find(|x| x.id == tid_emit) {
                            turn.input_tokens = input;
                            turn.output_tokens = output;
                        }
                }
            }
        });

        let result = hub_c.runner.execute(run_req, cancel_rx, emit).await;
        hub_c.clear_cancel(&sid);

        let mut final_session = live_c.lock().unwrap().clone();
        let now = Utc::now();

        match result {
            Ok(out) => {
                if let Some(turn) = final_session.turns.iter_mut().find(|x| x.id == tid) {
                    if !out.final_text.is_empty() {
                        turn.response = out.final_text;
                    }
                    if !out.thinking.is_empty() {
                        turn.thinking = out.thinking;
                    }
                    turn.tool_calls = out.tool_calls;
                    turn.touched_files = out.touched_files;
                    turn.warnings = out.warnings;
                    turn.raw_log = out.raw_log;
                    turn.exit_code = out.exit_code;
                    turn.input_tokens = out.input_tokens;
                    turn.output_tokens = out.output_tokens;
                    turn.elapsed_ms = out.elapsed_ms;
                    if !out.session_id.is_empty() {
                        turn.native_session_id = out.session_id.clone();
                        final_session
                            .native_sessions
                            .insert(turn.provider_id.clone(), out.session_id);
                    }
                    turn.status = "completed".into();
                    turn.finished_at = Some(now);
                }
                final_session.status = "completed".into();
                final_session.updated_at = now;
            }
            Err(e) => {
                let is_cancel = e.to_string().contains("取消");
                if let Some(turn) = final_session.turns.iter_mut().find(|x| x.id == tid) {
                    turn.status = if is_cancel { "cancelled" } else { "failed" }.into();
                    turn.error = e.to_string();
                    turn.finished_at = Some(now);
                }
                final_session.status = if is_cancel { "cancelled" } else { "failed" }.into();
                final_session.updated_at = now;
            }
        }

        let _ = hub_c.store.save_session(&final_session);
        hub_c.emit(StreamEvent::SessionUpdated {
            session: final_session.clone(),
        });
        if final_session.status == "completed" {
            hub_c.auto_move_board_card(&final_session.board_card_id, "review");
        }
    });

    Ok((session, handle))
}

fn build_long_chain_context(
    session: &Session,
    provider: &AgentProvider,
    user_prompt: &str,
    attached_files: &[String],
    can_native_resume: bool,
) -> (String, Vec<ChatMessage>) {
    // Combine pinned + turn-attached files (deduplicated)
    let mut all_files = session.pinned_files.clone();
    for f in attached_files {
        if !all_files.contains(f) {
            all_files.push(f.clone());
        }
    }

    let spec = if session.include_project_spec {
        git::read_project_spec(&session.cwd)
    } else {
        String::new()
    };

    // For Shell runner, keep exact user command untouched!
    if provider.protocol == ProviderProtocol::Shell {
        return (user_prompt.to_string(), vec![]);
    }

    // Native HTTP APIs get clean multi-turn `messages[]` array
    if matches!(
        provider.protocol,
        ProviderProtocol::OpenaiHttp | ProviderProtocol::AnthropicHttp
    ) {
        let mut msgs = Vec::new();
        if !spec.trim().is_empty() {
            msgs.push(ChatMessage {
                role: "system".into(),
                content: format!("项目共享规范 (AGENTS.md):\n{}", spec),
            });
        }
        if !session.compacted_summary.trim().is_empty() {
            msgs.push(ChatMessage {
                role: "system".into(),
                content: format!("此前多轮对话压缩摘要:\n{}", session.compacted_summary),
            });
        }
        for turn in session
            .turns
            .iter()
            .skip(session.compacted_up_to_turn)
            .filter(|t| t.status == "completed")
        {
            msgs.push(ChatMessage {
                role: "user".into(),
                content: turn.prompt.clone(),
            });
            let mut reply = format!("[来自 {}]\n{}", turn.persona_name, turn.response);
            if !turn.touched_files.is_empty() {
                reply.push_str(&format!("\n\n(本轮改动文件: {})", turn.touched_files.join(", ")));
            }
            msgs.push(ChatMessage {
                role: "assistant".into(),
                content: reply,
            });
        }
        let mut current_user = user_prompt.to_string();
        let file_ctx = git::read_attached_files_context(&session.cwd, &all_files);
        if !file_ctx.is_empty() {
            current_user.push_str("\n\n---\n【随附参考文件内容】\n");
            current_user.push_str(&file_ctx);
        }
        msgs.push(ChatMessage {
            role: "user".into(),
            content: current_user.clone(),
        });
        return (current_user, msgs);
    }

    // CLI provider with native resume on the exact same CLI
    if can_native_resume {
        let mut p = user_prompt.to_string();
        if !attached_files.is_empty() {
            let file_ctx = git::read_attached_files_context(&session.cwd, attached_files);
            if !file_ctx.is_empty() {
                p.push_str("\n\n---\n【本轮新增参考文件】\n");
                p.push_str(&file_ctx);
            }
        }
        return (p, vec![]);
    }

    // Fresh CLI or Cross-Agent Handoff mid-conversation!
    let mut sections: Vec<String> = Vec::new();
    if !spec.trim().is_empty() {
        sections.push(format!("## 项目规范 (AGENTS.md)\n{}", spec.trim()));
    }
    if !session.compacted_summary.trim().is_empty() {
        sections.push(format!(
            "## 历史轮次压缩摘要 (第 1~{} 轮)\n{}",
            session.compacted_up_to_turn,
            session.compacted_summary.trim()
        ));
    }
    let prior: Vec<&SessionTurn> = session
        .turns
        .iter()
        .skip(session.compacted_up_to_turn)
        .filter(|t| t.status == "completed")
        .collect();
    if !prior.is_empty() {
        let mut history = String::from("## 跨 Agent 长链路交接上下文（请延续以下进展，不要重复造轮子）\n");
        let start_idx = prior.len().saturating_sub(6);
        for t in &prior[start_idx..] {
            history.push_str(&format!(
                "\n### 第 {} 轮 · 用户指令\n{}\n\n### 第 {} 轮 · {} ({}) 回复\n{}\n",
                t.index + 1,
                clip(&t.prompt, 1200),
                t.index + 1,
                t.persona_name,
                t.provider_id,
                clip(&t.response, 2800),
            ));
            if !t.touched_files.is_empty() {
                history.push_str(&format!("本轮改动文件: {}\n", t.touched_files.join(", ")));
            }
        }
        sections.push(history);
    }

    let file_ctx = git::read_attached_files_context(&session.cwd, &all_files);
    if !file_ctx.is_empty() {
        sections.push(format!("## 固定/引用项目文件内容\n{}", file_ctx));
    }

    if sections.is_empty() {
        return (user_prompt.to_string(), vec![]);
    }

    sections.push(format!("## 当前本轮任务\n{}", user_prompt));
    (sections.join("\n\n---\n\n"), vec![])
}

/// Retries the latest turn (optionally with a newly chosen persona/model/effort/permission).
pub fn retry_last_turn(
    hub: &Arc<EngineHub>,
    session_id: &str,
    override_persona_id: Option<String>,
    override_model: Option<String>,
    override_effort: Option<String>,
    override_permission: Option<String>,
) -> Result<(Session, JoinHandle<()>)> {
    let mut session = hub.store.load_session(session_id)?;
    if session.status == "running" {
        return Err(anyhow!("当前会话正在执行，请先中止再重试"));
    }
    let last = session
        .turns
        .pop()
        .ok_or_else(|| anyhow!("该会话暂无可重试的轮次"))?;
    session.updated_at = Utc::now();
    session.status = "idle".into();
    hub.store.save_session(&session)?;

    send_turn(
        hub,
        session_id,
        SendTurnInput {
            prompt: last.prompt,
            persona_id: override_persona_id
                .filter(|s| !s.trim().is_empty())
                .unwrap_or(last.persona_id),
            model: override_model.unwrap_or(last.model),
            effort: override_effort.unwrap_or(last.effort),
            permission_mode: override_permission
                .filter(|s| !s.trim().is_empty())
                .unwrap_or(last.permission_mode),
            enable_plugins: true,
            attached_files: last.attached_files,
        },
    )
}

/// Forks a long-chain session at `turn_index` (inclusive) into a new independent branch.
pub fn fork_session(hub: &Arc<EngineHub>, session_id: &str, turn_index: usize) -> Result<Session> {
    let orig = hub.store.load_session(session_id)?;
    let keep = (turn_index + 1).min(orig.turns.len());
    let now = Utc::now();
    let mut forked = orig.clone();
    forked.id = format!("sess-{}", &uuid::Uuid::new_v4().to_string()[..12]);
    forked.title = format!("{} (分支 #{})", orig.title, keep);
    forked.forked_from_session_id = orig.id;
    forked.forked_from_turn = Some(turn_index);
    forked.turns = orig.turns.into_iter().take(keep).collect();
    // Clear native CLI thread IDs so parent thread is never mutated by the fork
    forked.native_sessions.clear();
    forked.status = "idle".into();
    forked.created_at = now;
    forked.updated_at = now;

    hub.store.save_session(&forked)?;
    hub.emit(StreamEvent::SessionUpdated {
        session: forked.clone(),
    });
    Ok(forked)
}

/// Compacts earlier turns of a long-chain session into `compacted_summary`
/// either via an Agent persona or via instant deterministic extraction.
pub async fn compact_session(
    hub: &Arc<EngineHub>,
    session_id: &str,
    persona_id: Option<&str>,
) -> Result<Session> {
    let mut session = hub.store.load_session(session_id)?;
    if session.turns.is_empty() {
        return Ok(session);
    }
    let keep_recent = if session.turns.len() > 2 { 2 } else { 0 };
    let compact_until = session.turns.len().saturating_sub(keep_recent);
    if compact_until == 0 {
        return Ok(session);
    }

    let mut digest = String::new();
    if !session.compacted_summary.trim().is_empty() {
        digest.push_str(&session.compacted_summary);
        digest.push_str("\n\n");
    }
    for t in &session.turns[session.compacted_up_to_turn..compact_until] {
        digest.push_str(&format!(
            "- **第 {} 轮 ({})**: 用户「{}」→ 结果摘要: {}",
            t.index + 1,
            t.persona_name,
            clip(&t.prompt, 180),
            clip(&t.response, 420),
        ));
        if !t.touched_files.is_empty() {
            digest.push_str(&format!(" [改动: {}]", t.touched_files.join(", ")));
        }
        digest.push('\n');
    }

    let summary = if let Some(pid) = persona_id.filter(|s| !s.trim().is_empty()) {
        if let Ok((persona, provider)) = hub.resolve_persona_and_provider(pid) {
            let prompt = format!(
                "请将以下长链路多轮研发对话浓缩为高密度的技术交接摘要（保留关键架构决策、修改文件路径、未解决事项与约束，500字以内）：\n\n{}",
                digest
            );
            let req = RunRequest {
                provider,
                cwd: session.cwd.clone(),
                prompt,
                system_prompt: persona.system_prompt,
                messages: vec![],
                model: persona.model,
                effort: persona.effort,
                permission_mode: "read-only".into(),
                enable_plugins: false,
                session_id: String::new(),
                temperature: Some(0.1),
                extra_env: persona.extra_env,
            };
            let (_, cancel_rx) = tokio::sync::watch::channel(false);
            match hub.runner.execute(req, cancel_rx, Arc::new(|_| {})).await {
                Ok(out) if !out.final_text.trim().is_empty() => out.final_text.trim().to_string(),
                _ => digest,
            }
        } else {
            digest
        }
    } else {
        digest
    };

    session.compacted_summary = summary;
    session.compacted_up_to_turn = compact_until;
    session.updated_at = Utc::now();
    hub.store.save_session(&session)?;
    hub.emit(StreamEvent::SessionUpdated {
        session: session.clone(),
    });
    Ok(session)
}

pub fn export_session_markdown(session: &Session) -> String {
    let mut md = format!(
        "# {}\n\n- **Session ID**: `{}`\n- **工作目录**: `{}`\n- **轮次**: {}\n",
        session.title,
        session.id,
        session.cwd,
        session.turns.len()
    );
    if !session.worktree_branch.is_empty() {
        md.push_str(&format!("- **Worktree 分支**: `{}`\n", session.worktree_branch));
    }
    if !session.compacted_summary.is_empty() {
        md.push_str(&format!(
            "\n## 历史压缩摘要\n\n{}\n",
            session.compacted_summary
        ));
    }
    for t in &session.turns {
        md.push_str(&format!(
            "\n---\n\n## 第 {} 轮 · {} (`{}` / `{}`)\n\n### 用户输入\n\n{}\n\n### Agent 回复\n\n{}\n",
            t.index + 1,
            t.persona_name,
            t.provider_id,
            t.model,
            t.prompt,
            t.response
        ));
        if !t.touched_files.is_empty() {
            md.push_str(&format!(
                "\n**涉及文件**: {}\n",
                t.touched_files
                    .iter()
                    .map(|f| format!("`{}`", f))
                    .collect::<Vec<_>>()
                    .join(", ")
            ));
        }
    }
    md
}

pub async fn generate_commit_message(
    hub: &Arc<EngineHub>,
    cwd: &str,
    persona_id: Option<&str>,
) -> Result<String> {
    let info = git::inspect(cwd);
    if !info.is_repo || info.clean {
        return Err(anyhow!("当前仓库没有待提交变更"));
    }
    let fallback = format!(
        "chore: update {} ({} files)",
        info.changed_files
            .first()
            .cloned()
            .unwrap_or_else(|| "workspace".into()),
        info.changed_files.len()
    );
    let Some(pid) = persona_id.filter(|s| !s.trim().is_empty()) else {
        return Ok(fallback);
    };
    let Ok((persona, provider)) = hub.resolve_persona_and_provider(pid) else {
        return Ok(fallback);
    };
    let prompt = format!(
        "请根据以下 git diff 生成一条简洁、准确的 Conventional Commit 提交信息（仅输出一行提交标题，不要引号和额外解释）：\n\n变更统计:\n{}\n\nDiff 片段:\n{}",
        info.diff_stat,
        clip(&info.diff_text, 6000)
    );
    let req = RunRequest {
        provider,
        cwd: cwd.to_string(),
        prompt,
        system_prompt: String::new(),
        messages: vec![],
        model: persona.model,
        effort: String::new(),
        permission_mode: "read-only".into(),
        enable_plugins: false,
        session_id: String::new(),
        temperature: Some(0.1),
        extra_env: HashMap::new(),
    };
    let (_, cancel_rx) = tokio::sync::watch::channel(false);
    match hub.runner.execute(req, cancel_rx, Arc::new(|_| {})).await {
        Ok(out) => {
            let line = out
                .final_text
                .lines()
                .map(str::trim)
                .find(|l| !l.is_empty())
                .unwrap_or(&fallback)
                .trim_matches('`')
                .trim_matches('"')
                .to_string();
            Ok(line)
        }
        Err(_) => Ok(fallback),
    }
}

fn clip(s: &str, max_chars: usize) -> String {
    if s.chars().count() <= max_chars {
        s.to_string()
    } else {
        let mut out: String = s.chars().take(max_chars).collect();
        out.push_str("...");
        out
    }
}
