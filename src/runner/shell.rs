use crate::runner::{EmitFn, RunDelta, RunOutput, RunRequest};
use anyhow::{anyhow, Result};
use std::path::Path;
use std::process::Stdio;
use std::time::Instant;
use tokio::io::{AsyncBufReadExt, BufReader};
use tokio::process::Command;
use tokio::sync::watch;

#[cfg(target_os = "windows")]
const CREATE_NO_WINDOW: u32 = 0x08000000;

pub async fn run_shell(
    req: RunRequest,
    mut cancel_rx: watch::Receiver<bool>,
    emit: EmitFn,
) -> Result<RunOutput> {
    let started = Instant::now();
    let recipe = req.provider.shell.clone().unwrap_or_default();
    let exe = if !recipe.executable.trim().is_empty() {
        recipe.executable.trim().to_string()
    } else if cfg!(target_os = "windows") {
        "powershell.exe".to_string()
    } else {
        "sh".to_string()
    };
    let prefix = if !recipe.args_prefix.is_empty() {
        recipe.args_prefix.clone()
    } else if cfg!(target_os = "windows") {
        vec!["-NoProfile".to_string(), "-Command".to_string()]
    } else {
        vec!["-c".to_string()]
    };

    let mut cmd = Command::new(&exe);
    cmd.args(&prefix).arg(&req.prompt);
    if !req.cwd.trim().is_empty() && Path::new(&req.cwd).is_dir() {
        cmd.current_dir(&req.cwd);
    }
    for (k, v) in &recipe.env {
        cmd.env(k, v);
    }
    for (k, v) in &req.extra_env {
        cmd.env(k, v);
    }
    cmd.stdin(Stdio::null())
        .stdout(Stdio::piped())
        .stderr(Stdio::piped());

    #[cfg(target_os = "windows")]
    cmd.creation_flags(CREATE_NO_WINDOW);

    emit(RunDelta::Log(format!("$ {}", req.prompt)));
    let mut child = cmd.spawn().map_err(|e| anyhow!("无法启动 Shell {}: {}", exe, e))?;
    let pid = child.id();

    let stdout = child.stdout.take().unwrap();
    let stderr = child.stderr.take().unwrap();
    let (tx, mut rx) = tokio::sync::mpsc::unbounded_channel::<String>();
    let tx2 = tx.clone();

    tokio::spawn(async move {
        let mut r = BufReader::new(stdout).lines();
        while let Ok(Some(l)) = r.next_line().await {
            let _ = tx.send(l);
        }
    });
    tokio::spawn(async move {
        let mut r = BufReader::new(stderr).lines();
        while let Ok(Some(l)) = r.next_line().await {
            let _ = tx2.send(format!("[stderr] {}", l));
        }
    });

    let mut out = RunOutput::default();
    let mut cancelled = false;
    loop {
        tokio::select! {
            _ = cancel_rx.changed() => {
                if *cancel_rx.borrow() {
                    cancelled = true;
                    #[cfg(target_os = "windows")]
                    if let Some(p) = pid {
                        let mut tk = Command::new("taskkill.exe");
                        tk.args(["/PID", &p.to_string(), "/T", "/F"])
                            .stdout(Stdio::null())
                            .stderr(Stdio::null())
                            .creation_flags(CREATE_NO_WINDOW);
                        let _ = tk.status().await;
                    }
                    let _ = child.kill().await;
                    break;
                }
            }
            maybe = rx.recv() => {
                let Some(line) = maybe else { break; };
                let chunk = format!("{}\n", line);
                out.final_text.push_str(&chunk);
                out.raw_log.push_str(&chunk);
                emit(RunDelta::Log(line));
                emit(RunDelta::Text(chunk));
            }
        }
    }

    let status = child.wait().await.ok();
    out.exit_code = status.and_then(|s| s.code()).unwrap_or(1);
    out.elapsed_ms = started.elapsed().as_millis() as u64;

    if cancelled {
        return Err(anyhow!("Shell 命令已被取消"));
    }
    Ok(out)
}
