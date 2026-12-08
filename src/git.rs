use crate::model::*;
use anyhow::{anyhow, Result};
use notify::{RecommendedWatcher, RecursiveMode, Watcher};
use std::collections::{HashMap, HashSet};
use std::path::{Component, Path, PathBuf};
use std::process::{Command, Stdio};
use std::sync::mpsc;
use std::time::{Duration, Instant};
use tokio::sync::broadcast;
use walkdir::WalkDir;

#[cfg(target_os = "windows")]
use std::os::windows::process::CommandExt;
#[cfg(target_os = "windows")]
const CREATE_NO_WINDOW: u32 = 0x08000000;

pub fn run_git(cwd: &str, args: &[&str]) -> (bool, String, String) {
    let mut cmd = Command::new("git");
    cmd.args(args)
        .current_dir(cwd)
        .stdout(Stdio::piped())
        .stderr(Stdio::piped());
    #[cfg(target_os = "windows")]
    cmd.creation_flags(CREATE_NO_WINDOW);

    match cmd.output() {
        Ok(out) => (
            out.status.success(),
            String::from_utf8_lossy(&out.stdout).to_string(),
            String::from_utf8_lossy(&out.stderr).to_string(),
        ),
        Err(e) => (false, String::new(), e.to_string()),
    }
}

pub fn inspect(cwd: &str) -> GitStatusInfo {
    let mut info = GitStatusInfo::default();
    if cwd.trim().is_empty() || !Path::new(cwd).is_dir() {
        return info;
    }

    let (ok, inside, _) = run_git(cwd, &["rev-parse", "--is-inside-work-tree"]);
    if !ok || inside.trim() != "true" {
        return info;
    }
    info.is_repo = true;

    let (_, br, _) = run_git(cwd, &["rev-parse", "--abbrev-ref", "HEAD"]);
    info.branch = br.trim().to_string();

    let (ok_b, blist, _) = run_git(cwd, &["branch", "--format=%(refname:short)"]);
    if ok_b {
        info.branches = blist
            .lines()
            .map(str::trim)
            .filter(|s| !s.is_empty())
            .map(str::to_string)
            .collect();
    }

    let (_, porcelain, _) = run_git(cwd, &["status", "--porcelain=v1", "-uall"]);
    let mut status_map: HashMap<String, (String, bool)> = HashMap::new();
    let mut untracked: Vec<String> = Vec::new();
    for line in porcelain.lines() {
        if line.len() < 4 {
            continue;
        }
        let code = &line[..2];
        let mut path = line[3..].trim().trim_matches('"').to_string();
        if let Some((_, right)) = path.split_once(" -> ") {
            path = right.trim().trim_matches('"').to_string();
        }
        let norm = path.replace('\\', "/");
        if norm.is_empty() {
            continue;
        }
        let x = code.as_bytes()[0] as char;
        let y = code.as_bytes()[1] as char;
        let staged = x != ' ' && x != '?';
        let st_label = if code == "??" {
            untracked.push(norm.clone());
            "untracked".to_string()
        } else if x == 'D' || y == 'D' {
            "deleted".to_string()
        } else if x == 'A' || y == 'A' {
            "added".to_string()
        } else if x == 'R' || y == 'R' {
            "renamed".to_string()
        } else {
            "modified".to_string()
        };
        info.changed_files.push(norm.clone());
        status_map.insert(norm, (st_label, staged));
    }

    info.clean = info.changed_files.is_empty();
    info.summary = if info.clean {
        format!("{} · 工作区干净", info.branch)
    } else {
        format!("{} · {} 个变更文件", info.branch, info.changed_files.len())
    };

    let (_, diff_stat, _) = run_git(cwd, &["diff", "HEAD", "--stat"]);
    info.diff_stat = diff_stat.trim().to_string();

    let (_, numstat, _) = run_git(cwd, &["diff", "HEAD", "--numstat"]);
    let mut stats_map: HashMap<String, (usize, usize)> = HashMap::new();
    for line in numstat.lines() {
        let parts: Vec<&str> = line.split('\t').collect();
        if parts.len() >= 3 {
            let add = parts[0].parse::<usize>().unwrap_or(0);
            let del = parts[1].parse::<usize>().unwrap_or(0);
            stats_map.insert(parts[2].replace('\\', "/"), (add, del));
        }
    }

    let (ok_d, mut full_diff, _) = run_git(cwd, &["diff", "HEAD"]);
    if !ok_d {
        // Fresh repo without HEAD commit yet
        let (_, staged_d, _) = run_git(cwd, &["diff", "--cached"]);
        let (_, wt_d, _) = run_git(cwd, &["diff"]);
        full_diff = format!("{}{}", staged_d, wt_d);
    }
    info.diff_text = truncate_bytes(&full_diff, 120_000);

    let per_file_diff = split_unified_diff(&full_diff);
    let mut seen = HashSet::new();
    for path in &info.changed_files {
        if !seen.insert(path.clone()) {
            continue;
        }
        let (status, staged) = status_map
            .get(path)
            .cloned()
            .unwrap_or_else(|| ("modified".into(), false));
        let (mut added, removed) = stats_map.get(path).copied().unwrap_or((0, 0));
        let mut diff = per_file_diff.get(path).cloned().unwrap_or_default();

        if status == "untracked" && diff.is_empty()
            && let Ok(full_p) = safe_join_repo(cwd, path)
                && let Ok(bytes) = std::fs::read(&full_p) {
                    if !bytes.contains(&0) {
                        let txt = String::from_utf8_lossy(&bytes);
                        let lines: Vec<&str> = txt.lines().take(200).collect();
                        added = lines.len();
                        let mut preview = format!("--- /dev/null\n+++ b/{}\n@@ -0,0 +1,{} @@\n", path, added);
                        for l in lines {
                            preview.push('+');
                            preview.push_str(l);
                            preview.push('\n');
                        }
                        diff = preview;
                    } else {
                        diff = "(二进制新文件)".into();
                    }
                }

        info.file_diffs.push(GitFileDiff {
            path: path.clone(),
            status,
            staged,
            added,
            removed,
            diff: truncate_bytes(&diff, 36_000),
        });
    }

    // Recent commits
    let (ok_log, log_out, _) = run_git(
        cwd,
        &["log", "-n", "15", "--pretty=format:%H%x1f%h%x1f%an%x1f%ar%x1f%s"],
    );
    if ok_log {
        for line in log_out.lines() {
            let parts: Vec<&str> = line.split('\x1f').collect();
            if parts.len() >= 5 {
                info.recent_commits.push(GitCommitEntry {
                    hash: parts[0].to_string(),
                    short_hash: parts[1].to_string(),
                    author: parts[2].to_string(),
                    date: parts[3].to_string(),
                    subject: parts[4].to_string(),
                });
            }
        }
    }

    info
}

fn split_unified_diff(raw: &str) -> HashMap<String, String> {
    let mut map = HashMap::new();
    let mut current_path = String::new();
    let mut current_buf = String::new();

    for line in raw.lines() {
        if line.starts_with("diff --git ") {
            if !current_path.is_empty() {
                map.insert(current_path.clone(), current_buf.clone());
            }
            current_buf.clear();
            current_path = parse_diff_git_path(line);
        }
        if !current_path.is_empty() {
            current_buf.push_str(line);
            current_buf.push('\n');
        }
    }
    if !current_path.is_empty() {
        map.insert(current_path, current_buf);
    }
    map
}

fn parse_diff_git_path(header: &str) -> String {
    if let Some(pos) = header.rfind(" b/") {
        return header[pos + 3..].trim().trim_matches('"').replace('\\', "/");
    }
    header
        .split_whitespace()
        .last()
        .unwrap_or("")
        .trim_start_matches("b/")
        .trim_matches('"')
        .replace('\\', "/")
}

fn safe_join_repo(cwd: &str, rel_path: &str) -> Result<PathBuf> {
    let cleaned = rel_path.trim().replace('\\', "/");
    if cleaned.is_empty() || cleaned.starts_with('/') {
        return Err(anyhow!("非法相对路径: {}", rel_path));
    }
    let rel = Path::new(&cleaned);
    for comp in rel.components() {
        if matches!(comp, Component::ParentDir | Component::RootDir | Component::Prefix(_)) {
            return Err(anyhow!("禁止越界路径访问: {}", rel_path));
        }
    }
    Ok(Path::new(cwd).join(rel))
}

pub fn stage_file(cwd: &str, rel_path: &str) -> Result<()> {
    let _ = safe_join_repo(cwd, rel_path)?;
    let (ok, _, err) = run_git(cwd, &["add", "--", rel_path]);
    if !ok {
        return Err(anyhow!("暂存失败: {}", err.trim()));
    }
    Ok(())
}

pub fn unstage_file(cwd: &str, rel_path: &str) -> Result<()> {
    let _ = safe_join_repo(cwd, rel_path)?;
    let (ok, _, err) = run_git(cwd, &["reset", "HEAD", "--", rel_path]);
    if !ok {
        let (ok2, _, err2) = run_git(cwd, &["rm", "--cached", "--", rel_path]);
        if !ok2 {
            return Err(anyhow!("取消暂存失败: {} / {}", err.trim(), err2.trim()));
        }
    }
    Ok(())
}

pub fn discard_file(cwd: &str, rel_path: &str) -> Result<()> {
    let full = safe_join_repo(cwd, rel_path)?;
    let (ok_tr, out_tr, _) = run_git(cwd, &["ls-files", "--error-unmatch", "--", rel_path]);
    if ok_tr && !out_tr.trim().is_empty() {
        let _ = run_git(cwd, &["reset", "HEAD", "--", rel_path]);
        let (ok, _, err) = run_git(cwd, &["checkout", "--", rel_path]);
        if !ok {
            return Err(anyhow!("放弃文件变更失败: {}", err.trim()));
        }
    } else if full.is_file() {
        std::fs::remove_file(&full)?;
    }
    Ok(())
}

pub fn commit_all(cwd: &str, message: &str, staged_only: bool) -> Result<String> {
    let msg = message.trim();
    if msg.is_empty() {
        return Err(anyhow!("提交信息不能为空"));
    }
    if !staged_only {
        let (ok, _, err) = run_git(cwd, &["add", "-A"]);
        if !ok {
            return Err(anyhow!("git add -A 失败: {}", err.trim()));
        }
    }
    let (ok, out, err) = run_git(cwd, &["commit", "-m", msg]);
    if !ok {
        return Err(anyhow!("git commit 失败: {}", err.trim()));
    }
    Ok(out.trim().to_string())
}

pub fn checkout_branch(cwd: &str, branch: &str) -> Result<()> {
    let b = branch.trim();
    if b.is_empty() {
        return Err(anyhow!("分支名不能为空"));
    }
    let (ok, _, err) = run_git(cwd, &["checkout", b]);
    if !ok {
        return Err(anyhow!("切换分支失败: {}", err.trim()));
    }
    Ok(())
}

pub fn list_project_files(cwd: &str, query: &str, limit: usize) -> Vec<String> {
    if cwd.trim().is_empty() || !Path::new(cwd).is_dir() {
        return vec![];
    }
    let q = query.trim().to_ascii_lowercase();
    let skip_dirs = [
        ".git",
        "node_modules",
        "target",
        "dist",
        ".next",
        "vendor",
        "__pycache__",
        ".venv",
        ".agentweave-worktrees",
    ];
    let mut results = Vec::new();
    for entry in WalkDir::new(cwd)
        .max_depth(8)
        .into_iter()
        .filter_entry(|e| {
            if e.depth() == 0 {
                return true;
            }
            if e.file_type().is_dir() {
                let name = e.file_name().to_string_lossy();
                return !skip_dirs.iter().any(|s| s.eq_ignore_ascii_case(&name));
            }
            true
        })
        .flatten()
    {
        if !entry.file_type().is_file() {
            continue;
        }
        let Ok(rel) = entry.path().strip_prefix(cwd) else {
            continue;
        };
        let s = rel.to_string_lossy().replace('\\', "/");
        if q.is_empty() || s.to_ascii_lowercase().contains(&q) {
            results.push(s);
            if results.len() >= limit {
                break;
            }
        }
    }
    results.sort();
    results
}

pub fn read_project_spec(cwd: &str) -> String {
    for name in ["AGENTS.md", "CLAUDE.md"] {
        let p = Path::new(cwd).join(name);
        if let Ok(content) = std::fs::read_to_string(&p) {
            return content;
        }
    }
    String::new()
}

pub fn write_project_spec(cwd: &str, content: &str) -> Result<()> {
    if cwd.trim().is_empty() || !Path::new(cwd).is_dir() {
        return Err(anyhow!("项目路径无效"));
    }
    std::fs::write(Path::new(cwd).join("AGENTS.md"), content)?;
    Ok(())
}

pub fn read_attached_files_context(cwd: &str, files: &[String]) -> String {
    if files.is_empty() || cwd.trim().is_empty() {
        return String::new();
    }
    let mut out = String::new();
    let mut total_bytes = 0usize;
    for f in files {
        let Ok(full) = safe_join_repo(cwd, f) else {
            continue;
        };
        let Ok(bytes) = std::fs::read(&full) else {
            continue;
        };
        if bytes.contains(&0) {
            continue;
        }
        let txt = String::from_utf8_lossy(&bytes);
        let clipped = truncate_bytes(&txt, 14_000);
        total_bytes += clipped.len();
        out.push_str(&format!("\n### 文件: `{}`\n```\n{}\n```\n", f, clipped));
        if total_bytes >= 48_000 {
            break;
        }
    }
    out
}

/// Starts a lightweight background filesystem watcher that broadcasts debounced `GitUpdated` events.
pub fn spawn_git_watcher(
    project_path: String,
    tx: broadcast::Sender<StreamEvent>,
) -> Option<tokio::sync::oneshot::Sender<()>> {
    if project_path.trim().is_empty() || !Path::new(&project_path).is_dir() {
        return None;
    }
    let (stop_tx, mut stop_rx) = tokio::sync::oneshot::channel::<()>();
    std::thread::spawn(move || {
        let (ev_tx, ev_rx) = mpsc::channel();
        let Ok(mut watcher) = RecommendedWatcher::new(
            move |res| {
                let _ = ev_tx.send(res);
            },
            notify::Config::default(),
        ) else {
            return;
        };
        if watcher
            .watch(Path::new(&project_path), RecursiveMode::Recursive)
            .is_err()
        {
            return;
        }
        let mut last_dirty: Option<Instant> = None;
        loop {
            if stop_rx.try_recv().is_ok() {
                break;
            }
            match ev_rx.recv_timeout(Duration::from_millis(350)) {
                Ok(Ok(ev)) => {
                    let relevant = ev.paths.iter().any(|p| {
                        let s = p.to_string_lossy();
                        !s.contains("\\target\\")
                            && !s.contains("/target/")
                            && !s.contains("\\node_modules\\")
                            && !s.contains("/node_modules/")
                            && !s.contains("\\.git\\objects\\")
                    });
                    if relevant {
                        last_dirty = Some(Instant::now());
                    }
                }
                Ok(Err(_)) => {}
                Err(mpsc::RecvTimeoutError::Timeout) => {
                    if let Some(t) = last_dirty
                        && t.elapsed() >= Duration::from_millis(650) {
                            last_dirty = None;
                            let st = inspect(&project_path);
                            let _ = tx.send(StreamEvent::GitUpdated {
                                project_path: project_path.clone(),
                                status: st,
                            });
                        }
                }
                Err(mpsc::RecvTimeoutError::Disconnected) => break,
            }
        }
    });
    Some(stop_tx)
}

fn truncate_bytes(s: &str, max_bytes: usize) -> String {
    if s.len() <= max_bytes {
        return s.to_string();
    }
    let mut end = max_bytes;
    while end > 0 && !s.is_char_boundary(end) {
        end -= 1;
    }
    format!("{}...\n(已截断)", &s[..end])
}

#[cfg(test)]
mod tests {
    use super::*;
    use tempfile::tempdir;

    #[test]
    fn test_git_inspect_stage_discard_commit_and_spec() {
        let dir = tempdir().unwrap();
        let cwd = dir.path().to_string_lossy().to_string();
        assert!(run_git(&cwd, &["init"]).0);
        assert!(run_git(&cwd, &["config", "user.email", "test@agentweave.dev"]).0);
        assert!(run_git(&cwd, &["config", "user.name", "Tester"]).0);

        std::fs::write(dir.path().join("hello.txt"), "line1\n").unwrap();
        commit_all(&cwd, "init", false).unwrap();

        std::fs::write(dir.path().join("hello.txt"), "line1\nline2\n").unwrap();
        std::fs::write(dir.path().join("new.txt"), "fresh\n").unwrap();

        let info = inspect(&cwd);
        assert!(info.is_repo);
        assert!(!info.clean);
        assert_eq!(info.file_diffs.len(), 2);
        assert!(info.recent_commits.len() == 1);

        // Traversal protection
        assert!(discard_file(&cwd, "../escape.txt").is_err());

        discard_file(&cwd, "new.txt").unwrap();
        assert!(!dir.path().join("new.txt").exists());

        stage_file(&cwd, "hello.txt").unwrap();
        commit_all(&cwd, "second commit", true).unwrap();
        let after = inspect(&cwd);
        assert!(after.clean);
        assert_eq!(after.recent_commits.len(), 2);

        write_project_spec(&cwd, "# Project Rules\nUse Rust.").unwrap();
        assert!(read_project_spec(&cwd).contains("Use Rust"));
        let files = list_project_files(&cwd, "AGENTS", 10);
        assert!(files.iter().any(|f| f == "AGENTS.md"));
    }
}
