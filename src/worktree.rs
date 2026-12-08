use crate::git::run_git;
use crate::model::WorktreeInfo;
use anyhow::{anyhow, Result};
use std::path::{Path, PathBuf};

pub fn worktree_root(repo_path: &str) -> Result<PathBuf> {
    let repo = Path::new(repo_path);
    let parent = repo.parent().ok_or_else(|| anyhow!("无法定位仓库父目录"))?;
    let name = repo
        .file_name()
        .map(|s| s.to_string_lossy().to_string())
        .unwrap_or_else(|| "repo".into());
    Ok(parent.join(".agentweave-worktrees").join(name))
}

pub fn create(repo_path: &str, label: &str) -> Result<WorktreeInfo> {
    let root = worktree_root(repo_path)?;
    create_in_root(repo_path, &root, label)
}

pub fn create_in_root(repo_path: &str, root: &Path, label: &str) -> Result<WorktreeInfo> {
    std::fs::create_dir_all(root)?;
    let slug: String = label
        .chars()
        .map(|c| if c.is_ascii_alphanumeric() || c == '-' { c.to_ascii_lowercase() } else { '-' })
        .collect::<String>()
        .trim_matches('-')
        .chars()
        .take(28)
        .collect();
    let slug = if slug.is_empty() { "task".to_string() } else { slug };
    let suffix = &uuid::Uuid::new_v4().to_string()[..6];
    let folder_name = format!("{}-{}", slug, suffix);
    let branch = format!("aw/{}", folder_name);
    let target = root.join(&folder_name);
    let target_str = target.to_string_lossy().to_string();

    let (ok, _, err) = run_git(repo_path, &["worktree", "add", "-b", &branch, &target_str]);
    if !ok {
        return Err(anyhow!("创建 Git Worktree 失败: {}", err.trim()));
    }

    // Sync local env files into isolated sandbox
    for env_name in [".env", ".env.local", ".env.development", ".env.test"] {
        let src = Path::new(repo_path).join(env_name);
        let dst = target.join(env_name);
        if src.is_file() && !dst.exists() {
            let _ = std::fs::copy(&src, &dst);
        }
    }

    let (_, head, _) = run_git(&target_str, &["rev-parse", "--short", "HEAD"]);
    Ok(WorktreeInfo {
        path: target_str,
        branch,
        head: head.trim().to_string(),
        is_main: false,
        dirty: false,
        changed_count: 0,
    })
}

pub fn list(repo_path: &str) -> Vec<WorktreeInfo> {
    let (ok, out, _) = run_git(repo_path, &["worktree", "list", "--porcelain"]);
    if !ok {
        return vec![];
    }
    let main_canon = std::fs::canonicalize(repo_path)
        .map(|p| p.to_string_lossy().to_ascii_lowercase())
        .unwrap_or_else(|_| repo_path.to_ascii_lowercase());

    let mut items = Vec::new();
    let mut cur_path = String::new();
    let mut cur_head = String::new();
    let mut cur_branch = String::new();

    let flush = |items: &mut Vec<WorktreeInfo>, path: &str, head: &str, branch: &str| {
        if path.is_empty() {
            return;
        }
        let canon = std::fs::canonicalize(path)
            .map(|p| p.to_string_lossy().to_ascii_lowercase())
            .unwrap_or_else(|_| path.to_ascii_lowercase());
        let is_main = canon == main_canon;
        let (_, por, _) = run_git(path, &["status", "--porcelain=v1"]);
        let changed = por.lines().filter(|l| !l.trim().is_empty()).count();
        items.push(WorktreeInfo {
            path: path.to_string(),
            branch: branch.to_string(),
            head: head.chars().take(8).collect(),
            is_main,
            dirty: changed > 0,
            changed_count: changed,
        });
    };

    for line in out.lines() {
        let t = line.trim();
        if t.is_empty() {
            flush(&mut items, &cur_path, &cur_head, &cur_branch);
            cur_path.clear();
            cur_head.clear();
            cur_branch.clear();
            continue;
        }
        if let Some(p) = t.strip_prefix("worktree ") {
            cur_path = p.trim().to_string();
        } else if let Some(h) = t.strip_prefix("HEAD ") {
            cur_head = h.trim().to_string();
        } else if let Some(b) = t.strip_prefix("branch ") {
            cur_branch = b.trim().trim_start_matches("refs/heads/").to_string();
        }
    }
    flush(&mut items, &cur_path, &cur_head, &cur_branch);
    items
}

pub fn merge_into_main(repo_path: &str, branch: &str, wt_path: &str) -> Result<String> {
    // Auto-commit uncommitted work inside sandbox worktree first
    if !wt_path.trim().is_empty() && Path::new(wt_path).is_dir() {
        let (_, st, _) = run_git(wt_path, &["status", "--porcelain=v1"]);
        if !st.trim().is_empty() {
            let _ = run_git(wt_path, &["add", "-A"]);
            let _ = run_git(
                wt_path,
                &["commit", "-m", &format!("AgentWeave sandbox snapshot ({})", branch)],
            );
        }
    }
    let (ok, out, err) = run_git(repo_path, &["merge", "--no-ff", branch, "-m", &format!("Merge sandbox {}", branch)]);
    if !ok {
        let _ = run_git(repo_path, &["merge", "--abort"]);
        return Err(anyhow!(
            "合并分支 {} 存在冲突（已自动执行 git merge --abort 保护主工作区）: {}",
            branch,
            err.trim()
        ));
    }
    Ok(out.trim().to_string())
}

pub fn remove(repo_path: &str, wt_path: &str, branch: &str) -> Result<()> {
    let (ok, _, err) = run_git(repo_path, &["worktree", "remove", "--force", wt_path]);
    if !ok && Path::new(wt_path).exists() {
        let _ = std::fs::remove_dir_all(wt_path);
        let _ = run_git(repo_path, &["worktree", "prune"]);
        if Path::new(wt_path).exists() {
            return Err(anyhow!("删除 Worktree 失败: {}", err.trim()));
        }
    }
    if !branch.trim().is_empty() && branch.starts_with("aw/") {
        let _ = run_git(repo_path, &["branch", "-D", branch]);
    }
    Ok(())
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::git::commit_all;
    use tempfile::tempdir;

    #[test]
    fn test_worktree_create_list_merge_and_remove() {
        let base = tempdir().unwrap();
        let repo = base.path().join("demo");
        let wt_root = base.path().join("wts");
        std::fs::create_dir_all(&repo).unwrap();
        let repo_str = repo.to_string_lossy().to_string();

        assert!(run_git(&repo_str, &["init"]).0);
        assert!(run_git(&repo_str, &["config", "user.email", "t@t.dev"]).0);
        assert!(run_git(&repo_str, &["config", "user.name", "T"]).0);
        std::fs::write(repo.join("README.md"), "base\n").unwrap();
        std::fs::write(repo.join(".env.local"), "API=1\n").unwrap();
        commit_all(&repo_str, "init", false).unwrap();

        let wt = create_in_root(&repo_str, &wt_root, "feature-x").unwrap();
        assert!(Path::new(&wt.path).join(".env.local").is_file());
        assert_eq!(list(&repo_str).len(), 2);

        std::fs::write(Path::new(&wt.path).join("added.txt"), "sandbox work\n").unwrap();
        merge_into_main(&repo_str, &wt.branch, &wt.path).unwrap();
        assert!(repo.join("added.txt").is_file());

        remove(&repo_str, &wt.path, &wt.branch).unwrap();
        assert_eq!(list(&repo_str).len(), 1);
    }
}
