use crate::model::*;
use crate::runner::{EmitFn, RunDelta, RunOutput, RunRequest};
use anyhow::{anyhow, Result};
use serde_json::Value;
use std::collections::HashSet;
use std::path::Path;
use std::process::Stdio;
use std::time::Instant;
use tokio::io::{AsyncBufReadExt, AsyncWriteExt, BufReader};
use tokio::process::Command;
use tokio::sync::watch;

#[cfg(target_os = "windows")]
const CREATE_NO_WINDOW: u32 = 0x08000000;

/// Builds CLI argv + optional stdin payload purely from declarative CliRecipe (zero hardcoded CLI switch).
pub fn build_cli_invocation(
    recipe: &CliRecipe,
    req: &RunRequest,
) -> Result<(Vec<String>, Option<String>)> {
    let raw_model = if !req.model.trim().is_empty() {
        req.model.trim().to_string()
    } else {
        req.provider.default_model.trim().to_string()
    };
    let effort = req.effort.trim().to_string();
    // Resolve decoupled base model + effort -> concrete CLI model slug if effort_slug_map is defined
    let model = if let Some(m) = req.provider.models.iter().find(|m| m.slug == raw_model)
        && !m.effort_slug_map.is_empty()
    {
        if !effort.is_empty()
            && let Some(mapped) = m.effort_slug_map.get(&effort)
        {
            mapped.clone()
        } else if !m.default_effort.is_empty()
            && let Some(mapped) = m.effort_slug_map.get(&m.default_effort)
        {
            mapped.clone()
        } else {
            m.effort_slug_map
                .values()
                .next()
                .cloned()
                .unwrap_or(raw_model)
        }
    } else {
        raw_model
    };
    let sid = req.session_id.trim().to_string();
    let is_resume = !sid.is_empty();
    let perm_key = if req.permission_mode.trim().is_empty() {
        "workspace-write"
    } else {
        req.permission_mode.trim()
    };
    let perm_val = recipe
        .permission_values
        .get(perm_key)
        .or_else(|| recipe.permission_values.get("workspace-write"))
        .cloned()
        .unwrap_or_else(|| perm_key.to_string());

    let read_only_guard = if perm_key == "read-only" {
        "【只读讨论与评审模式】严禁创建或修改项目文件，不要反复运行终端命令探测空目录，请直接基于上下文输出完整专业结论。\n"
    } else {
        ""
    };
    let prompt_payload = if !req.system_prompt.trim().is_empty() && !is_resume {
        format!(
            "[System Instructions]\n{}{}\n\n[Task]\n{}",
            read_only_guard,
            req.system_prompt.trim(),
            req.prompt
        )
    } else if !read_only_guard.is_empty() && !is_resume {
        format!("{}{}", read_only_guard, req.prompt)
    } else {
        req.prompt.clone()
    };

    let render = |tpl: &str| -> String {
        tpl.replace("{{cwd}}", req.cwd.trim())
            .replace("{{perm}}", &perm_val)
            .replace("{{model}}", &model)
            .replace("{{effort}}", &effort)
            .replace("{{session_id}}", &sid)
            .replace("{{prompt}}", &prompt_payload)
    };

    let mut args: Vec<String> = Vec::new();
    let base = if is_resume && !recipe.resume_base_args.is_empty() {
        &recipe.resume_base_args
    } else {
        &recipe.base_args
    };
    for a in base {
        let rendered = render(a);
        if a.contains("{{model}}") && model.is_empty() {
            return Err(anyhow!(
                "{} 需要指定模型名称（例如 qwen2.5-coder:latest），请在配置中填写模型名",
                req.provider.name
            ));
        }
        args.push(rendered);
    }

    if cfg!(target_os = "windows") {
        for a in &recipe.windows_extra_args {
            args.push(render(a));
        }
    }

    if !req.cwd.trim().is_empty() && !recipe.cwd_args.is_empty() {
        for a in &recipe.cwd_args {
            args.push(render(a));
        }
    }

    if let Some(pflags) = recipe.permission_flags.get(perm_key) {
        for a in pflags {
            args.push(render(a));
        }
    }

    if !model.is_empty() && !recipe.model_args.is_empty() {
        for a in &recipe.model_args {
            args.push(render(a));
        }
    }

    if !effort.is_empty() && !recipe.effort_args.is_empty() {
        for a in &recipe.effort_args {
            args.push(render(a));
        }
    }

    if req.enable_plugins && !recipe.enable_plugins_args.is_empty() {
        for a in &recipe.enable_plugins_args {
            args.push(render(a));
        }
    } else if !req.enable_plugins && !recipe.disable_plugins_args.is_empty() {
        for a in &recipe.disable_plugins_args {
            args.push(render(a));
        }
    }

    if is_resume && !recipe.resume_args.is_empty() {
        for a in &recipe.resume_args {
            args.push(render(a));
        }
    } else if !is_resume && !recipe.fresh_only_args.is_empty() {
        for a in &recipe.fresh_only_args {
            args.push(render(a));
        }
    }

    for a in &recipe.tail_args {
        args.push(render(a));
    }

    let stdin_data = match recipe.prompt_transport {
        PromptTransport::Stdin => Some(prompt_payload),
        PromptTransport::Arg => None,
    };

    Ok((args, stdin_data))
}

pub async fn run_cli(
    req: RunRequest,
    mut cancel_rx: watch::Receiver<bool>,
    emit: EmitFn,
) -> Result<RunOutput> {
    let started = Instant::now();
    let recipe = req
        .provider
        .cli
        .clone()
        .ok_or_else(|| anyhow!("Provider {} 缺少 CLI 配方", req.provider.id))?;

    let bin = if !req.provider.resolved_path.trim().is_empty() {
        req.provider.resolved_path.trim().to_string()
    } else if !recipe.manual_path.trim().is_empty() {
        recipe.manual_path.trim().to_string()
    } else {
        return Err(anyhow!(
            "未检测到 {} 的可执行文件，请前往「Provider 与团队」面板配置路径或先安装该 CLI",
            req.provider.name
        ));
    };

    let (args, stdin_payload) = build_cli_invocation(&recipe, &req)?;

    let mut cmd = if cfg!(target_os = "windows")
        && (bin.to_ascii_lowercase().ends_with(".cmd")
            || bin.to_ascii_lowercase().ends_with(".bat"))
    {
        let mut c = Command::new("cmd.exe");
        c.arg("/C").arg(&bin).args(&args);
        c
    } else {
        let mut c = Command::new(&bin);
        c.args(&args);
        c
    };

    if !req.cwd.trim().is_empty() && Path::new(&req.cwd).is_dir() {
        cmd.current_dir(&req.cwd);
    }

    for (k, v) in &recipe.env {
        cmd.env(k, v);
    }
    for (k, v) in &req.extra_env {
        cmd.env(k, v);
    }

    cmd.stdin(if stdin_payload.is_some() {
        Stdio::piped()
    } else {
        Stdio::null()
    })
    .stdout(Stdio::piped())
    .stderr(Stdio::piped());

    #[cfg(target_os = "windows")]
    cmd.creation_flags(CREATE_NO_WINDOW);

    let mut child = cmd.spawn().map_err(|e| anyhow!("启动 {} 失败: {}", bin, e))?;
    let pid = child.id();

    if let (Some(payload), Some(mut stdin)) = (stdin_payload, child.stdin.take()) {
        tokio::spawn(async move {
            let _ = stdin.write_all(payload.as_bytes()).await;
            let _ = stdin.write_all(b"\n").await;
            let _ = stdin.flush().await;
            drop(stdin); // Send EOF so CLI begins processing
        });
    }

    let stdout = child.stdout.take().unwrap();
    let stderr = child.stderr.take().unwrap();

    let (line_tx, mut line_rx) = tokio::sync::mpsc::unbounded_channel::<(bool, String)>();
    let tx_out = line_tx.clone();
    tokio::spawn(async move {
        let mut reader = BufReader::new(stdout).lines();
        while let Ok(Some(line)) = reader.next_line().await {
            let _ = tx_out.send((false, line));
        }
    });
    tokio::spawn(async move {
        let mut reader = BufReader::new(stderr).lines();
        while let Ok(Some(line)) = reader.next_line().await {
            let _ = line_tx.send((true, line));
        }
    });

    let mut out = RunOutput {
        session_id: req.session_id.trim().to_string(),
        ..Default::default()
    };
    let mut touched_seen = HashSet::new();
    let mut stderr_lines: Vec<String> = Vec::new();
    let mut turn_failed_msg = String::new();
    let mut turn_completed = false;
    let mut cancelled = false;

    loop {
        tokio::select! {
            _ = cancel_rx.changed() => {
                if *cancel_rx.borrow() {
                    cancelled = true;
                    if let Some(p) = pid {
                        kill_process_tree(p).await;
                    }
                    let _ = child.kill().await;
                    break;
                }
            }
            maybe_line = line_rx.recv() => {
                let Some((is_err, line)) = maybe_line else {
                    break;
                };
                if is_err {
                    let trimmed = line.trim();
                    if !trimmed.is_empty() {
                        let log_line = format!("[stderr] {}", trimmed);
                        append_raw_log(&mut out.raw_log, &log_line);
                        emit(RunDelta::Log(log_line));
                        if stderr_lines.len() < 40 {
                            stderr_lines.push(trimmed.to_string());
                        }
                    }
                    continue;
                }

                append_raw_log(&mut out.raw_log, &line);
                emit(RunDelta::Log(line.clone()));

                match recipe.parser {
                    CliParserMode::PlainText => {
                        let chunk = format!("{}\n", line);
                        out.final_text.push_str(&chunk);
                        emit(RunDelta::Text(chunk));
                    }
                    CliParserMode::CodexJsonl => {
                        let trimmed = line.trim();
                        if trimmed.is_empty() { continue; }
                        if let Ok(val) = serde_json::from_str::<Value>(trimmed) {
                            parse_codex_jsonl_event(
                                &val,
                                &req.cwd,
                                &mut out,
                                &mut touched_seen,
                                &mut turn_completed,
                                &mut turn_failed_msg,
                                &emit,
                            );
                        } else if out.final_text.is_empty() {
                            out.final_text = trimmed.to_string();
                            emit(RunDelta::ReplaceText(out.final_text.clone()));
                        }
                    }
                    CliParserMode::StreamJson => {
                        let trimmed = line.trim();
                        if trimmed.is_empty() { continue; }
                        if let Ok(val) = serde_json::from_str::<Value>(trimmed) {
                            parse_generic_stream_json(
                                &val,
                                &req.cwd,
                                &mut out,
                                &mut touched_seen,
                                &mut turn_failed_msg,
                                &emit,
                            );
                        } else {
                            let chunk = format!("{}\n", line);
                            out.final_text.push_str(&chunk);
                            emit(RunDelta::Text(chunk));
                        }
                    }
                }
            }
        }
    }

    let status = child.wait().await.ok();
    out.exit_code = status.and_then(|s| s.code()).unwrap_or(if cancelled { -1 } else { 1 });
    out.elapsed_ms = started.elapsed().as_millis() as u64;

    if cancelled {
        return Err(anyhow!("任务已被用户取消"));
    }
    if !turn_failed_msg.is_empty() {
        return Err(anyhow!("{} 执行失败: {}", req.provider.name, turn_failed_msg));
    }
    if out.exit_code != 0 && !(turn_completed && out.exit_code == 0) {
        let detail = stderr_lines.join(" | ");
        if !detail.is_empty() {
            return Err(anyhow!(
                "{} 退出异常 (exit {}): {}",
                req.provider.name,
                out.exit_code,
                detail
            ));
        }
        return Err(anyhow!("{} 退出异常 (exit {})", req.provider.name, out.exit_code));
    }

    Ok(out)
}

async fn kill_process_tree(pid: u32) {
    #[cfg(target_os = "windows")]
    {
        let mut cmd = Command::new("taskkill.exe");
        cmd.args(["/PID", &pid.to_string(), "/T", "/F"])
            .stdout(Stdio::null())
            .stderr(Stdio::null())
            .creation_flags(CREATE_NO_WINDOW);
        let _ = cmd.status().await;
    }
    #[cfg(not(target_os = "windows"))]
    {
        let _ = pid;
    }
}

fn append_raw_log(buf: &mut String, line: &str) {
    if buf.len() > 240_000 {
        return;
    }
    if !buf.is_empty() {
        buf.push('\n');
    }
    buf.push_str(line);
}

fn s_field<'a>(v: &'a Value, keys: &[&str]) -> &'a str {
    for k in keys {
        if let Some(s) = v.get(*k).and_then(|x| x.as_str())
            && !s.is_empty() {
                return s;
            }
    }
    ""
}

fn u_field(v: &Value, keys: &[&str]) -> u64 {
    for k in keys {
        if let Some(n) = v.get(*k).and_then(|x| x.as_u64()) {
            return n;
        }
    }
    0
}

fn normalize_rel_path(cwd: &str, path: &str) -> String {
    let p = path.trim();
    if p.is_empty() {
        return String::new();
    }
    if let Ok(rel) = Path::new(p).strip_prefix(Path::new(cwd)) {
        return rel.to_string_lossy().replace('\\', "/");
    }
    p.replace('\\', "/")
}

fn truncate(s: &str, max: usize) -> String {
    if s.chars().count() <= max {
        s.to_string()
    } else {
        let mut out: String = s.chars().take(max).collect();
        out.push_str("...");
        out
    }
}

pub fn parse_codex_jsonl_event(
    ev: &Value,
    cwd: &str,
    out: &mut RunOutput,
    touched_seen: &mut HashSet<String>,
    turn_completed: &mut bool,
    turn_failed_msg: &mut String,
    emit: &EmitFn,
) {
    let ev_type = s_field(ev, &["type"]);
    match ev_type {
        "thread.started" => {
            let tid = s_field(ev, &["thread_id", "threadId", "session_id"]);
            if !tid.is_empty() {
                out.session_id = tid.to_string();
                emit(RunDelta::SessionId(out.session_id.clone()));
            }
        }
        "turn.completed" => {
            *turn_completed = true;
            if let Some(u) = ev.get("usage") {
                out.input_tokens = u_field(u, &["input_tokens", "inputTokens"]);
                out.output_tokens = u_field(u, &["output_tokens", "outputTokens"]);
                emit(RunDelta::Usage {
                    input: out.input_tokens,
                    output: out.output_tokens,
                });
            }
        }
        "turn.failed" | "error" => {
            let msg = extract_error_msg(ev);
            if !msg.is_empty() {
                *turn_failed_msg = msg;
            }
        }
        "item.completed" => {
            let item = ev.get("item").unwrap_or(ev);
            let item_type = s_field(item, &["type"]);
            match item_type {
                "reasoning" => {
                    let txt = extract_item_text(item);
                    if !txt.is_empty() {
                        if !out.thinking.is_empty() {
                            out.thinking.push_str("\n\n");
                        }
                        out.thinking.push_str(&txt);
                        emit(RunDelta::Thinking(format!("{}\n\n", txt)));
                    }
                }
                "agent_message" => {
                    let txt = extract_item_text(item);
                    if !txt.is_empty() {
                        out.final_text = txt.clone();
                        emit(RunDelta::ReplaceText(txt));
                    }
                }
                "command_execution" => {
                    let cmd_str = s_field(item, &["command", "cmd"]);
                    let code = item
                        .get("exit_code")
                        .or_else(|| item.get("exitCode"))
                        .and_then(|v| v.as_i64())
                        .unwrap_or(0);
                    let ok = s_field(item, &["status"]) != "failed" && code == 0;
                    let dur = u_field(item, &["duration_ms", "durationMs"]);
                    let detail = s_field(item, &["aggregated_output", "output", "stdout"]);
                    let tc = ToolCallItem {
                        id: {
                            let id = s_field(item, &["id"]);
                            if id.is_empty() {
                                format!("cmd-{}", out.tool_calls.len() + 1)
                            } else {
                                id.to_string()
                            }
                        },
                        name: "run_command".into(),
                        summary: format!("{} (exit {})", truncate(cmd_str, 80), code),
                        detail: truncate(detail, 4096),
                        ok,
                        duration_ms: dur,
                        ..Default::default()
                    };
                    out.tool_calls.push(tc.clone());
                    emit(RunDelta::ToolCall(tc));
                }
                "file_change" => {
                    let item_ok = s_field(item, &["status"]) != "failed";
                    let changes: Vec<&Value> = item
                        .get("changes")
                        .and_then(|v| v.as_array())
                        .map(|a| a.iter().collect())
                        .filter(|v: &Vec<&Value>| !v.is_empty())
                        .unwrap_or_else(|| vec![item]);
                    for ch in changes {
                        let rel = normalize_rel_path(cwd, s_field(ch, &["path"]));
                        let added = u_field(ch, &["added", "added_lines", "addedLines"]) as usize;
                        let removed =
                            u_field(ch, &["removed", "removed_lines", "removedLines"]) as usize;
                        let diff_text = s_field(ch, &["diff"]);
                        let tc = ToolCallItem {
                            id: format!("patch-{}", out.tool_calls.len() + 1),
                            name: "apply_patch".into(),
                            summary: format!(
                                "{} (+{} -{})",
                                if rel.is_empty() { "file" } else { &rel },
                                added,
                                removed
                            ),
                            detail: truncate(diff_text, 4096),
                            path: rel.clone(),
                            added,
                            removed,
                            ok: item_ok,
                            duration_ms: 0,
                        };
                        out.tool_calls.push(tc.clone());
                        if !rel.is_empty() && touched_seen.insert(rel.clone()) {
                            out.touched_files.push(rel.clone());
                            emit(RunDelta::TouchedFile(rel));
                        }
                        emit(RunDelta::ToolCall(tc));
                    }
                }
                "error" => {
                    let msg = extract_error_msg(item);
                    if !msg.is_empty() {
                        out.warnings.push(msg.clone());
                        emit(RunDelta::Warning(msg));
                    }
                }
                _ if !item_type.is_empty() && item_type != "user_message" => {
                    let name = s_field(item, &["name", "tool"]);
                    let name = if name.is_empty() { item_type } else { name };
                    let tc = ToolCallItem {
                        id: format!("tool-{}", out.tool_calls.len() + 1),
                        name: name.to_string(),
                        summary: s_field(item, &["summary", "query", "name"]).to_string(),
                        detail: truncate(s_field(item, &["output", "text"]), 2048),
                        ok: s_field(item, &["status"]) != "failed",
                        ..Default::default()
                    };
                    out.tool_calls.push(tc.clone());
                    emit(RunDelta::ToolCall(tc));
                }
                _ => {}
            }
        }
        _ => {}
    }
}

pub fn parse_generic_stream_json(
    ev: &Value,
    cwd: &str,
    out: &mut RunOutput,
    touched_seen: &mut HashSet<String>,
    turn_failed_msg: &mut String,
    emit: &EmitFn,
) {
    let sid = s_field(
        ev,
        &[
            "session_id",
            "sessionId",
            "conversation_id",
            "conversationId",
            "thread_id",
        ],
    );
    if !sid.is_empty() && out.session_id != sid {
        out.session_id = sid.to_string();
        emit(RunDelta::SessionId(out.session_id.clone()));
    }

    // Native Antigravity CLI (`agy --output-format stream-json`) envelope:
    // {"event": "init" | "step_update" | "result", ...}
    let agy_event = s_field(ev, &["event"]);
    if !agy_event.is_empty() {
        match agy_event {
            "init" => return,
            "step_update" => {
                if let Some(su) = ev.get("step_update") {
                    let su_cid = s_field(su, &["conversation_id", "conversationId"]);
                    if !su_cid.is_empty() && out.session_id != su_cid {
                        out.session_id = su_cid.to_string();
                        emit(RunDelta::SessionId(out.session_id.clone()));
                    }
                    let td = s_field(su, &["text_delta", "textDelta"]);
                    if !td.is_empty() {
                        out.final_text.push_str(td);
                        emit(RunDelta::Text(td.to_string()));
                    }
                    let thd = s_field(su, &["thinking_delta", "thinkingDelta", "thought_delta"]);
                    if !thd.is_empty() {
                        out.thinking.push_str(thd);
                        emit(RunDelta::Thinking(thd.to_string()));
                    }
                    let step_type = s_field(su, &["step_type", "stepType"]);
                    let state = s_field(su, &["state"]);
                    if step_type == "tool" && (state == "DONE" || state == "ERROR") {
                        let tool_info = su.get("tool_info");
                        let name = {
                            let n = s_field(su, &["tool_name", "toolName"]);
                            if !n.is_empty() {
                                n
                            } else if let Some(ti) = tool_info {
                                s_field(ti, &["name"])
                            } else {
                                "tool"
                            }
                        };
                        let params = tool_info.and_then(|ti| ti.get("parameters"));
                        let raw_path = params
                            .map(|p| {
                                s_field(
                                    p,
                                    &[
                                        "Path",
                                        "TargetFile",
                                        "path",
                                        "file_path",
                                        "AbsolutePath",
                                    ],
                                )
                            })
                            .unwrap_or("");
                        let rel = normalize_rel_path(cwd, raw_path);
                        let cmd_preview = params
                            .map(|p| s_field(p, &["CommandLine", "command", "cmd"]))
                            .unwrap_or("");
                        let err_msg = tool_info
                            .and_then(|ti| ti.get("error"))
                            .map(extract_error_msg)
                            .unwrap_or_default();
                        let summary = if !rel.is_empty() {
                            rel.clone()
                        } else if !cmd_preview.is_empty() {
                            truncate(cmd_preview, 80)
                        } else {
                            name.to_string()
                        };
                        let dur_ms = su
                            .get("duration_seconds")
                            .and_then(|v| v.as_f64())
                            .map(|s| (s * 1000.0) as u64)
                            .unwrap_or(0);
                        let tc = ToolCallItem {
                            id: format!("tool-{}", out.tool_calls.len() + 1),
                            name: name.to_string(),
                            summary,
                            detail: truncate(&err_msg, 2048),
                            path: rel.clone(),
                            ok: state != "ERROR",
                            duration_ms: dur_ms,
                            ..Default::default()
                        };
                        out.tool_calls.push(tc.clone());
                        let is_write_tool = matches!(
                            name,
                            "write_to_file"
                                | "write_file"
                                | "edit_file"
                                | "replace_file_content"
                                | "multi_replace_file_content"
                                | "sed_file"
                        );
                        if is_write_tool
                            && state != "ERROR"
                            && !rel.is_empty()
                            && touched_seen.insert(rel.clone())
                        {
                            out.touched_files.push(rel.clone());
                            emit(RunDelta::TouchedFile(rel));
                        }
                        emit(RunDelta::ToolCall(tc));
                    }
                    if let Some(u) = su.get("usage") {
                        let inp = u_field(u, &["input_tokens", "inputTokens"]);
                        let outp = u_field(u, &["output_tokens", "outputTokens"]);
                        if inp > 0 || outp > 0 {
                            out.input_tokens = inp;
                            out.output_tokens = outp;
                            emit(RunDelta::Usage {
                                input: inp,
                                output: outp,
                            });
                        }
                    }
                }
                return;
            }
            "result" => {
                if let Some(res) = ev.get("result").and_then(|v| v.as_object()) {
                    let res_val = Value::Object(res.clone());
                    let r_cid = s_field(&res_val, &["conversation_id", "conversationId"]);
                    if !r_cid.is_empty() && out.session_id != r_cid {
                        out.session_id = r_cid.to_string();
                        emit(RunDelta::SessionId(out.session_id.clone()));
                    }
                    let resp_txt = s_field(&res_val, &["response", "text", "content"]);
                    if !resp_txt.is_empty() {
                        out.final_text = resp_txt.to_string();
                        emit(RunDelta::ReplaceText(out.final_text.clone()));
                    }
                    if let Some(u) = res_val.get("usage") {
                        let inp = u_field(u, &["input_tokens", "inputTokens"]);
                        let outp = u_field(u, &["output_tokens", "outputTokens"]);
                        if inp > 0 || outp > 0 {
                            out.input_tokens = inp;
                            out.output_tokens = outp;
                            emit(RunDelta::Usage {
                                input: inp,
                                output: outp,
                            });
                        }
                    }
                    let status = s_field(&res_val, &["status"]);
                    let err = extract_error_msg(&res_val);
                    if status.eq_ignore_ascii_case("ERROR") && !err.is_empty() {
                        *turn_failed_msg = err;
                    }
                    if let Some(denied) = res_val.get("denied_actions").and_then(|v| v.as_array())
                        && !denied.is_empty()
                        && out.final_text.trim().is_empty()
                        && turn_failed_msg.is_empty()
                    {
                        *turn_failed_msg =
                            "CLI 工具权限在无头模式下被拒绝且无输出，请切换为写入/完全权限模式".into();
                    }
                }
                return;
            }
            _ => {}
        }
    }

    let ev_type = s_field(ev, &["type"]);
    match ev_type {
        "system" | "init" | "session" => return,
        "result" => {
            let txt = s_field(ev, &["result", "response"]);
            if !txt.is_empty() {
                out.final_text = txt.to_string();
                emit(RunDelta::ReplaceText(out.final_text.clone()));
            }
            if let Some(u) = ev.get("usage") {
                out.input_tokens = u_field(u, &["input_tokens", "inputTokens"]);
                out.output_tokens = u_field(u, &["output_tokens", "outputTokens"]);
                emit(RunDelta::Usage {
                    input: out.input_tokens,
                    output: out.output_tokens,
                });
            }
            return;
        }
        "assistant" => {
            let msg = ev.get("message").unwrap_or(ev);
            extract_assistant_blocks(msg, cwd, out, touched_seen, emit);
            return;
        }
        "stream_event" => {
            if let Some(delta) = ev.get("event").and_then(|e| e.get("delta")) {
                if s_field(delta, &["type"]) == "thinking_delta" {
                    let t = s_field(delta, &["thinking"]);
                    if !t.is_empty() {
                        out.thinking.push_str(t);
                        emit(RunDelta::Thinking(t.to_string()));
                    }
                } else {
                    let t = s_field(delta, &["text", "text_delta"]);
                    if !t.is_empty() {
                        out.final_text.push_str(t);
                        emit(RunDelta::Text(t.to_string()));
                    }
                }
            }
            return;
        }
        "message" => {
            let role = s_field(ev, &["role"]);
            if role.is_empty() || role == "assistant" {
                let txt = s_field(ev, &["content", "text"]);
                if !txt.is_empty() {
                    if ev.get("delta").and_then(|v| v.as_bool()).unwrap_or(false) {
                        out.final_text.push_str(txt);
                        emit(RunDelta::Text(txt.to_string()));
                    } else {
                        out.final_text = txt.to_string();
                        emit(RunDelta::ReplaceText(out.final_text.clone()));
                    }
                } else {
                    extract_assistant_blocks(ev, cwd, out, touched_seen, emit);
                }
            }
            return;
        }
        "thinking" | "reasoning" => {
            let t = s_field(ev, &["thinking", "text", "delta", "content"]);
            if !t.is_empty() {
                if !out.thinking.is_empty() {
                    out.thinking.push('\n');
                }
                out.thinking.push_str(t);
                emit(RunDelta::Thinking(t.to_string()));
            }
            return;
        }
        "tool_use" | "tool_call" => {
            let name = s_field(ev, &["tool_name", "name", "tool"]);
            let tc = ToolCallItem {
                id: format!("tool-{}", out.tool_calls.len() + 1),
                name: if name.is_empty() { "tool" } else { name }.to_string(),
                summary: s_field(ev, &["summary", "title", "name"]).to_string(),
                ok: true,
                ..Default::default()
            };
            out.tool_calls.push(tc.clone());
            emit(RunDelta::ToolCall(tc));
            return;
        }
        _ => {}
    }

    if let Some(delta_obj) = ev.get("delta").and_then(|v| v.as_object()) {
        let delta_val = Value::Object(delta_obj.clone());
        let t = s_field(&delta_val, &["text", "content"]);
        if !t.is_empty() {
            out.final_text.push_str(t);
            emit(RunDelta::Text(t.to_string()));
            return;
        }
        let th = s_field(&delta_val, &["thinking"]);
        if !th.is_empty() {
            out.thinking.push_str(th);
            emit(RunDelta::Thinking(th.to_string()));
            return;
        }
    }
    if let Some(d) = ev.get("delta").and_then(|v| v.as_str())
        && !d.is_empty() {
            out.final_text.push_str(d);
            emit(RunDelta::Text(d.to_string()));
            return;
        }
    if let Some(part) = ev.get("part") {
        let t = s_field(part, &["text"]);
        if !t.is_empty() {
            out.final_text.push_str(t);
            emit(RunDelta::Text(t.to_string()));
            return;
        }
    }
    if ev_type != "user" {
        let txt = s_field(ev, &["text", "content"]);
        if !txt.is_empty() {
            out.final_text = txt.to_string();
            emit(RunDelta::ReplaceText(out.final_text.clone()));
        }
    }
}

fn extract_assistant_blocks(
    obj: &Value,
    cwd: &str,
    out: &mut RunOutput,
    touched_seen: &mut HashSet<String>,
    emit: &EmitFn,
) {
    let direct = s_field(obj, &["text"]);
    if !direct.is_empty() {
        out.final_text = direct.to_string();
        emit(RunDelta::ReplaceText(out.final_text.clone()));
    }
    let Some(blocks) = obj.get("content").and_then(|v| v.as_array()) else {
        return;
    };
    let mut text_parts = Vec::new();
    for blk in blocks {
        match s_field(blk, &["type"]) {
            "thinking" => {
                let t = s_field(blk, &["thinking", "text"]);
                if !t.is_empty() {
                    if !out.thinking.is_empty() {
                        out.thinking.push_str("\n\n");
                    }
                    out.thinking.push_str(t);
                    emit(RunDelta::Thinking(format!("{}\n\n", t)));
                }
            }
            "text" => {
                let t = s_field(blk, &["text"]);
                if !t.is_empty() {
                    text_parts.push(t.to_string());
                }
            }
            "tool_use" => {
                let name = s_field(blk, &["name"]);
                let path = blk
                    .get("input")
                    .map(|inp| {
                        normalize_rel_path(cwd, s_field(inp, &["path", "file_path", "TargetFile"]))
                    })
                    .unwrap_or_default();
                let tc = ToolCallItem {
                    id: format!("tool-{}", out.tool_calls.len() + 1),
                    name: if name.is_empty() { "tool" } else { name }.to_string(),
                    summary: if path.is_empty() {
                        name.to_string()
                    } else {
                        path.clone()
                    },
                    path: path.clone(),
                    ok: true,
                    ..Default::default()
                };
                out.tool_calls.push(tc.clone());
                if !path.is_empty() && touched_seen.insert(path.clone()) {
                    out.touched_files.push(path.clone());
                    emit(RunDelta::TouchedFile(path));
                }
                emit(RunDelta::ToolCall(tc));
            }
            _ => {}
        }
    }
    if !text_parts.is_empty() {
        let joined = text_parts.join("\n");
        out.final_text = joined.clone();
        emit(RunDelta::ReplaceText(joined));
    }
}

fn extract_item_text(item: &Value) -> String {
    let direct = s_field(item, &["text", "message"]);
    if !direct.is_empty() {
        return direct.to_string();
    }
    if let Some(arr) = item.get("content").and_then(|v| v.as_array()) {
        let parts: Vec<&str> = arr
            .iter()
            .map(|c| s_field(c, &["text", "content"]))
            .filter(|s| !s.is_empty())
            .collect();
        return parts.join("\n");
    }
    String::new()
}

fn extract_error_msg(v: &Value) -> String {
    let m = s_field(v, &["message"]);
    if !m.is_empty() {
        return m.to_string();
    }
    if let Some(err) = v.get("error") {
        if let Some(s) = err.as_str() {
            return s.to_string();
        }
        let inner = s_field(err, &["message"]);
        if !inner.is_empty() {
            return inner.to_string();
        }
    }
    String::new()
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::registry::builtin_providers;
    use std::collections::HashMap;
    use std::sync::Arc;

    #[test]
    fn test_data_driven_codex_and_agy_args() {
        let providers = builtin_providers();
        let codex = providers.iter().find(|p| p.id == "codex").unwrap().clone();
        let req = RunRequest {
            provider: codex.clone(),
            cwd: "D:\\proj".into(),
            prompt: "fix bug".into(),
            system_prompt: String::new(),
            messages: vec![],
            model: "gpt-6.2-sol".into(),
            effort: "high".into(),
            permission_mode: "workspace-write".into(),
            enable_plugins: true,
            session_id: String::new(),
            temperature: None,
            extra_env: HashMap::new(),
        };
        let (args, stdin) = build_cli_invocation(codex.cli.as_ref().unwrap(), &req).unwrap();
        assert_eq!(args[0], "exec");
        assert!(args.contains(&"--json".to_string()));
        assert!(args.contains(&"gpt-6.2-sol".to_string()));
        assert_eq!(args.last().unwrap(), "-");
        assert_eq!(stdin.unwrap(), "fix bug");

        // Resume mode switches cleanly via declarative resume_base_args
        let mut req_resume = req.clone();
        req_resume.session_id = "thr-123".into();
        let (rargs, _) = build_cli_invocation(codex.cli.as_ref().unwrap(), &req_resume).unwrap();
        assert_eq!(rargs[0], "exec");
        assert_eq!(rargs[1], "resume");
        assert!(rargs.contains(&"thr-123".to_string()));
    }

    #[test]
    fn test_parse_codex_jsonl_stream() {
        let emit: EmitFn = Arc::new(|_| {});
        let mut out = RunOutput::default();
        let mut seen = HashSet::new();
        let mut done = false;
        let mut fail = String::new();

        let lines = [
            r#"{"type":"thread.started","thread_id":"t-99"}"#,
            r#"{"type":"item.completed","item":{"type":"reasoning","text":"checking code"}}"#,
            r#"{"type":"item.completed","item":{"type":"agent_message","text":"All fixed!"}}"#,
            r#"{"type":"turn.completed","usage":{"input_tokens":120,"output_tokens":45}}"#,
        ];
        for l in lines {
            let v: Value = serde_json::from_str(l).unwrap();
            parse_codex_jsonl_event(&v, ".", &mut out, &mut seen, &mut done, &mut fail, &emit);
        }
        assert!(done);
        assert!(fail.is_empty());
        assert_eq!(out.session_id, "t-99");
        assert_eq!(out.final_text, "All fixed!");
        assert_eq!(out.input_tokens, 120);
        assert_eq!(out.output_tokens, 45);
    }

    #[test]
    fn test_parse_agy_real_stream_json_and_args() {
        let providers = builtin_providers();
        let agy = providers.iter().find(|p| p.id == "agy").unwrap().clone();
        let req = RunRequest {
            provider: agy.clone(),
            cwd: "D:\\proj".into(),
            prompt: "hello".into(),
            system_prompt: String::new(),
            messages: vec![],
            model: "gemini-4-neon".into(),
            effort: "high".into(),
            permission_mode: "workspace-write".into(),
            enable_plugins: true,
            session_id: String::new(),
            temperature: None,
            extra_env: HashMap::new(),
        };
        let (args, stdin) = build_cli_invocation(agy.cli.as_ref().unwrap(), &req).unwrap();
        assert_eq!(args[0], "--input-format");
        assert_eq!(args[1], "text");
        assert!(args.contains(&"--dangerously-skip-permissions".to_string()));
        assert!(!args.contains(&"-p".to_string()));
        assert_eq!(stdin.unwrap(), "hello");

        let emit: EmitFn = Arc::new(|_| {});
        let mut out = RunOutput::default();
        let mut seen = HashSet::new();
        let mut fail = String::new();
        let lines = [
            r#"{"event":"init","conversation_id":"conv-77","init":{"model":"gemini-4-neon"}}"#,
            r#"{"event":"step_update","step_update":{"conversation_id":"conv-77","step_index":1,"state":"ACTIVE","step_type":"agent_response","text_delta":"PO"}}"#,
            r#"{"event":"step_update","step_update":{"conversation_id":"conv-77","step_index":1,"state":"DONE","step_type":"agent_response","text_delta":"NG"}}"#,
            r#"{"event":"step_update","step_update":{"conversation_id":"conv-77","step_index":2,"state":"DONE","step_type":"tool","tool_name":"write_to_file","tool_info":{"name":"write_to_file","parameters":{"Path":"D:\\proj\\index.html"}}}}"#,
            r#"{"event":"result","result":{"conversation_id":"conv-77","status":"SUCCESS","response":"PONG\n","usage":{"input_tokens":180,"output_tokens":42}}}"#,
        ];
        for l in lines {
            let v: Value = serde_json::from_str(l).unwrap();
            parse_generic_stream_json(&v, "D:\\proj", &mut out, &mut seen, &mut fail, &emit);
        }
        assert!(fail.is_empty());
        assert_eq!(out.session_id, "conv-77");
        assert_eq!(out.final_text, "PONG\n");
        assert_eq!(out.touched_files, vec!["index.html".to_string()]);
        assert_eq!(out.input_tokens, 180);
        assert_eq!(out.output_tokens, 42);
    }
}
