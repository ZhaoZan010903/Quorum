use crate::runner::{EmitFn, RunDelta, RunOutput, RunRequest};
use anyhow::{anyhow, Result};
use futures_util::StreamExt;
use serde_json::{json, Value};
use std::time::{Duration, Instant};
use tokio::sync::watch;

fn resolve_api_key(req: &RunRequest) -> Result<String> {
    let http = req
        .provider
        .http
        .as_ref()
        .ok_or_else(|| anyhow!("Provider {} 缺少 HTTP 配置", req.provider.id))?;
    if !http.api_key.trim().is_empty() {
        return Ok(http.api_key.trim().to_string());
    }
    if !http.api_key_env.trim().is_empty()
        && let Ok(v) = std::env::var(http.api_key_env.trim())
            && !v.trim().is_empty() {
                return Ok(v.trim().to_string());
            }
    let base = http.base_url.to_ascii_lowercase();
    if base.contains("127.0.0.1") || base.contains("localhost") {
        return Ok("local".into());
    }
    Err(anyhow!(
        "Provider {} 尚未配置 API Key（请填写 Key 或设置环境变量 {}）",
        req.provider.name,
        http.api_key_env
    ))
}

pub async fn run_openai_http(
    req: RunRequest,
    mut cancel_rx: watch::Receiver<bool>,
    emit: EmitFn,
) -> Result<RunOutput> {
    let started = Instant::now();
    let http = req
        .provider
        .http
        .clone()
        .ok_or_else(|| anyhow!("缺少 HTTP 配置"))?;
    let api_key = resolve_api_key(&req)?;
    let base = http.base_url.trim().trim_end_matches('/');
    let url = format!("{}/chat/completions", base);
    let model = if !req.model.trim().is_empty() {
        req.model.trim().to_string()
    } else {
        req.provider.default_model.trim().to_string()
    };
    if model.is_empty() {
        return Err(anyhow!("请先为 {} 指定模型名", req.provider.name));
    }

    let mut msgs: Vec<Value> = Vec::new();
    let sys = if !req.system_prompt.trim().is_empty() {
        req.system_prompt.trim()
    } else {
        http.system_prompt.trim()
    };
    if !sys.is_empty() {
        msgs.push(json!({"role": "system", "content": sys}));
    }
    if !req.messages.is_empty() {
        for m in &req.messages {
            msgs.push(json!({"role": m.role, "content": m.content}));
        }
    } else {
        msgs.push(json!({"role": "user", "content": req.prompt}));
    }

    let mut body = json!({
        "model": model,
        "messages": msgs,
        "stream": true,
    });
    if let Some(t) = req.temperature.or(http.temperature) {
        body["temperature"] = json!(t);
    }
    if let Some(mt) = http.max_tokens {
        body["max_tokens"] = json!(mt);
    }

    let client = reqwest::Client::builder()
        .connect_timeout(Duration::from_secs(15))
        .build()?;

    let mut rb = client
        .post(&url)
        .header("Authorization", format!("Bearer {}", api_key))
        .header("Content-Type", "application/json");
    for (k, v) in &http.extra_headers {
        rb = rb.header(k, v);
    }

    emit(RunDelta::Log(format!("[HTTP] POST {} (model={})", url, model)));
    let resp = rb.json(&body).send().await?;
    if !resp.status().is_success() {
        let code = resp.status();
        let err_txt = resp.text().await.unwrap_or_default();
        return Err(anyhow!("HTTP {} 错误: {}", code, err_txt));
    }

    let mut out = RunOutput::default();
    let mut stream = resp.bytes_stream();
    let mut line_buf = String::new();

    loop {
        tokio::select! {
            _ = cancel_rx.changed() => {
                if *cancel_rx.borrow() {
                    return Err(anyhow!("请求已被用户取消"));
                }
            }
            item = stream.next() => {
                let Some(chunk) = item else { break; };
                let bytes = chunk?;
                let text = String::from_utf8_lossy(&bytes);
                line_buf.push_str(&text);

                while let Some(pos) = line_buf.find('\n') {
                    let line = line_buf[..pos].trim().to_string();
                    line_buf.drain(..=pos);
                    if !line.starts_with("data:") {
                        continue;
                    }
                    let data = line.trim_start_matches("data:").trim();
                    if data == "[DONE]" || data.is_empty() {
                        continue;
                    }
                    if let Ok(val) = serde_json::from_str::<Value>(data) {
                        if let Some(u) = val.get("usage") {
                            let inp = u.get("prompt_tokens").and_then(|x| x.as_u64()).unwrap_or(0);
                            let outp = u.get("completion_tokens").and_then(|x| x.as_u64()).unwrap_or(0);
                            if inp > 0 || outp > 0 {
                                out.input_tokens = inp;
                                out.output_tokens = outp;
                                emit(RunDelta::Usage { input: inp, output: outp });
                            }
                        }
                        if let Some(delta) = val
                            .get("choices")
                            .and_then(|c| c.get(0))
                            .and_then(|c0| c0.get("delta"))
                        {
                            if let Some(r) = delta
                                .get("reasoning_content")
                                .or_else(|| delta.get("reasoning"))
                                .and_then(|v| v.as_str())
                                && !r.is_empty() {
                                    out.thinking.push_str(r);
                                    emit(RunDelta::Thinking(r.to_string()));
                                }
                            if let Some(c) = delta.get("content").and_then(|v| v.as_str())
                                && !c.is_empty() {
                                    out.final_text.push_str(c);
                                    emit(RunDelta::Text(c.to_string()));
                                }
                        }
                    }
                }
            }
        }
    }

    out.elapsed_ms = started.elapsed().as_millis() as u64;
    out.exit_code = 0;
    Ok(out)
}

pub async fn run_anthropic_http(
    req: RunRequest,
    mut cancel_rx: watch::Receiver<bool>,
    emit: EmitFn,
) -> Result<RunOutput> {
    let started = Instant::now();
    let http = req
        .provider
        .http
        .clone()
        .ok_or_else(|| anyhow!("缺少 HTTP 配置"))?;
    let api_key = resolve_api_key(&req)?;
    let base = http.base_url.trim().trim_end_matches('/');
    let url = if base.ends_with("/v1") {
        format!("{}/messages", base)
    } else {
        format!("{}/v1/messages", base)
    };
    let model = if !req.model.trim().is_empty() {
        req.model.trim().to_string()
    } else {
        req.provider.default_model.trim().to_string()
    };

    let mut msgs: Vec<Value> = Vec::new();
    if !req.messages.is_empty() {
        for m in &req.messages {
            if m.role != "system" {
                msgs.push(json!({"role": m.role, "content": m.content}));
            }
        }
    } else {
        msgs.push(json!({"role": "user", "content": req.prompt}));
    }

    let mut body = json!({
        "model": model,
        "max_tokens": http.max_tokens.unwrap_or(4096),
        "messages": msgs,
        "stream": true,
    });
    let sys = if !req.system_prompt.trim().is_empty() {
        req.system_prompt.trim()
    } else {
        http.system_prompt.trim()
    };
    if !sys.is_empty() {
        body["system"] = json!(sys);
    }

    let client = reqwest::Client::builder()
        .connect_timeout(Duration::from_secs(15))
        .build()?;

    let mut rb = client
        .post(&url)
        .header("x-api-key", api_key)
        .header("anthropic-version", "2023-06-01")
        .header("Content-Type", "application/json");
    for (k, v) in &http.extra_headers {
        rb = rb.header(k, v);
    }

    emit(RunDelta::Log(format!("[Anthropic] POST {} (model={})", url, model)));
    let resp = rb.json(&body).send().await?;
    if !resp.status().is_success() {
        let code = resp.status();
        let err_txt = resp.text().await.unwrap_or_default();
        return Err(anyhow!("Anthropic HTTP {} 错误: {}", code, err_txt));
    }

    let mut out = RunOutput::default();
    let mut stream = resp.bytes_stream();
    let mut line_buf = String::new();

    loop {
        tokio::select! {
            _ = cancel_rx.changed() => {
                if *cancel_rx.borrow() {
                    return Err(anyhow!("请求已被用户取消"));
                }
            }
            item = stream.next() => {
                let Some(chunk) = item else { break; };
                let bytes = chunk?;
                line_buf.push_str(&String::from_utf8_lossy(&bytes));
                while let Some(pos) = line_buf.find('\n') {
                    let line = line_buf[..pos].trim().to_string();
                    line_buf.drain(..=pos);
                    if !line.starts_with("data:") { continue; }
                    let data = line.trim_start_matches("data:").trim();
                    if let Ok(val) = serde_json::from_str::<Value>(data) {
                        match val.get("type").and_then(|v| v.as_str()).unwrap_or("") {
                            "content_block_delta" => {
                                if let Some(d) = val.get("delta") {
                                    if let Some(t) = d.get("thinking").and_then(|v| v.as_str()) {
                                        out.thinking.push_str(t);
                                        emit(RunDelta::Thinking(t.to_string()));
                                    } else if let Some(t) = d.get("text").and_then(|v| v.as_str()) {
                                        out.final_text.push_str(t);
                                        emit(RunDelta::Text(t.to_string()));
                                    }
                                }
                            }
                            "message_start" => {
                                if let Some(u) = val.get("message").and_then(|m| m.get("usage")) {
                                    out.input_tokens = u.get("input_tokens").and_then(|x| x.as_u64()).unwrap_or(0);
                                }
                            }
                            "message_delta" => {
                                if let Some(u) = val.get("usage") {
                                    out.output_tokens = u.get("output_tokens").and_then(|x| x.as_u64()).unwrap_or(0);
                                    emit(RunDelta::Usage { input: out.input_tokens, output: out.output_tokens });
                                }
                            }
                            _ => {}
                        }
                    }
                }
            }
        }
    }

    out.elapsed_ms = started.elapsed().as_millis() as u64;
    out.exit_code = 0;
    Ok(out)
}
