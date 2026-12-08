use crate::model::*;
use crate::registry::*;
use anyhow::{Context, Result};
use chrono::Utc;
use std::fs;
use std::path::{Path, PathBuf};
use std::sync::RwLock;

pub struct Store {
    base_dir: PathBuf,
    state: RwLock<PersistedState>,
}

impl Store {
    pub fn open_default() -> Result<Self> {
        let root = std::env::var("QUORUM_DATA_DIR")
            .ok()
            .filter(|s| !s.trim().is_empty())
            .or_else(|| {
                std::env::var("AGENTWEAVE_DATA_DIR")
                    .ok()
                    .filter(|s| !s.trim().is_empty())
            })
            .map(PathBuf::from)
            .unwrap_or_else(|| {
                let cfg = dirs::config_dir().unwrap_or_else(|| PathBuf::from("."));
                let legacy = cfg.join("AgentWeave").join("v3");
                let quorum = cfg.join("Quorum").join("v1");
                if quorum.exists() || !legacy.exists() {
                    quorum
                } else {
                    legacy
                }
            });
        Self::open_at(root)
    }

    pub fn open_at(base_dir: PathBuf) -> Result<Self> {
        fs::create_dir_all(base_dir.join("sessions"))?;
        fs::create_dir_all(base_dir.join("workflows"))?;
        fs::create_dir_all(base_dir.join("wishes"))?;
        fs::create_dir_all(base_dir.join("roundtables"))?;

        let state_path = base_dir.join("state.json");
        let mut state: PersistedState = if state_path.is_file() {
            let raw = fs::read_to_string(&state_path).unwrap_or_default();
            serde_json::from_str(&raw).unwrap_or_default()
        } else {
            PersistedState::default()
        };

        let mut dirty = false;
        if state.personas.is_empty() {
            state.personas = default_personas();
            dirty = true;
        }
        if state.workflows.is_empty() {
            state.workflows = default_workflows();
            dirty = true;
        }
        if state.board_columns.is_empty() {
            state.board_columns = default_board_columns();
            dirty = true;
        }
        if state.prompt_snippets.is_empty() {
            state.prompt_snippets = default_prompt_snippets();
            dirty = true;
        }
        if state.projects.is_empty()
            && let Ok(cwd) = std::env::current_dir() {
                let p = Project {
                    id: uuid::Uuid::new_v4().to_string(),
                    name: cwd
                        .file_name()
                        .map(|s| s.to_string_lossy().to_string())
                        .unwrap_or_else(|| "Workspace".into()),
                    path: cwd.to_string_lossy().to_string(),
                    added_at: Utc::now(),
                    default_worktree: false,
                    config: ProjectConfig::default(),
                };
                state.active_project_id = p.id.clone();
                state.projects.push(p);
                dirty = true;
            }

        let store = Self {
            base_dir,
            state: RwLock::new(state),
        };
        if dirty || !state_path.is_file() {
            store.persist_state()?;
        }
        Ok(store)
    }

    pub fn state_snapshot(&self) -> PersistedState {
        self.state.read().unwrap().clone()
    }

    pub fn mutate_state<F, R>(&self, f: F) -> Result<R>
    where
        F: FnOnce(&mut PersistedState) -> R,
    {
        let res = {
            let mut guard = self.state.write().unwrap();
            f(&mut guard)
        };
        self.persist_state()?;
        Ok(res)
    }

    fn persist_state(&self) -> Result<()> {
        let snapshot = self.state_snapshot();
        atomic_write_json(&self.base_dir.join("state.json"), &snapshot)
    }

    // ─── Sessions ────────────────────────────────────────────────────────────

    pub fn save_session(&self, session: &Session) -> Result<()> {
        let path = self.base_dir.join("sessions").join(format!("{}.json", safe_id(&session.id)));
        atomic_write_json(&path, session)
    }

    pub fn load_session(&self, id: &str) -> Result<Session> {
        let path = self.base_dir.join("sessions").join(format!("{}.json", safe_id(id)));
        let raw = fs::read_to_string(&path).with_context(|| format!("Session {} not found", id))?;
        Ok(serde_json::from_str(&raw)?)
    }

    pub fn list_sessions(&self) -> Vec<Session> {
        let mut items: Vec<Session> = load_dir_json(&self.base_dir.join("sessions"));
        items.sort_by_key(|a| std::cmp::Reverse(a.updated_at));
        items
    }

    pub fn delete_session(&self, id: &str) -> Result<()> {
        let path = self.base_dir.join("sessions").join(format!("{}.json", safe_id(id)));
        if path.exists() {
            fs::remove_file(path)?;
        }
        Ok(())
    }

    // ─── Workflow Runs ───────────────────────────────────────────────────────

    pub fn save_workflow_run(&self, run: &WorkflowRun) -> Result<()> {
        let path = self.base_dir.join("workflows").join(format!("{}.json", safe_id(&run.id)));
        atomic_write_json(&path, run)
    }

    pub fn load_workflow_run(&self, id: &str) -> Result<WorkflowRun> {
        let path = self.base_dir.join("workflows").join(format!("{}.json", safe_id(id)));
        let raw = fs::read_to_string(&path).with_context(|| format!("WorkflowRun {} not found", id))?;
        Ok(serde_json::from_str(&raw)?)
    }

    pub fn list_workflow_runs(&self) -> Vec<WorkflowRun> {
        let mut items: Vec<WorkflowRun> = load_dir_json(&self.base_dir.join("workflows"));
        items.sort_by_key(|a| std::cmp::Reverse(a.updated_at));
        items
    }

    pub fn delete_workflow_run(&self, id: &str) -> Result<()> {
        let path = self.base_dir.join("workflows").join(format!("{}.json", safe_id(id)));
        if path.exists() {
            fs::remove_file(path)?;
        }
        Ok(())
    }

    // ─── Wish Studio Runs ────────────────────────────────────────────────────

    pub fn save_wish_run(&self, run: &WishRun) -> Result<()> {
        let path = self.base_dir.join("wishes").join(format!("{}.json", safe_id(&run.id)));
        atomic_write_json(&path, run)
    }

    pub fn load_wish_run(&self, id: &str) -> Result<WishRun> {
        let path = self.base_dir.join("wishes").join(format!("{}.json", safe_id(id)));
        let raw = fs::read_to_string(&path).with_context(|| format!("WishRun {} not found", id))?;
        Ok(serde_json::from_str(&raw)?)
    }

    pub fn list_wish_runs(&self) -> Vec<WishRun> {
        let mut items: Vec<WishRun> = load_dir_json(&self.base_dir.join("wishes"));
        items.sort_by_key(|a| std::cmp::Reverse(a.updated_at));
        items
    }

    pub fn delete_wish_run(&self, id: &str) -> Result<()> {
        let path = self.base_dir.join("wishes").join(format!("{}.json", safe_id(id)));
        if path.exists() {
            fs::remove_file(path)?;
        }
        Ok(())
    }

    // ─── Multi-AI Roundtable Consensus Runs ──────────────────────────────────

    pub fn save_roundtable(&self, run: &RoundtableRun) -> Result<()> {
        let path = self
            .base_dir
            .join("roundtables")
            .join(format!("{}.json", safe_id(&run.id)));
        atomic_write_json(&path, run)
    }

    pub fn load_roundtable(&self, id: &str) -> Result<RoundtableRun> {
        let path = self
            .base_dir
            .join("roundtables")
            .join(format!("{}.json", safe_id(id)));
        let raw = fs::read_to_string(&path).with_context(|| format!("Roundtable {} not found", id))?;
        Ok(serde_json::from_str(&raw)?)
    }

    pub fn list_roundtables(&self) -> Vec<RoundtableRun> {
        let mut items: Vec<RoundtableRun> = load_dir_json(&self.base_dir.join("roundtables"));
        items.sort_by_key(|a| std::cmp::Reverse(a.updated_at));
        items
    }

    pub fn delete_roundtable(&self, id: &str) -> Result<()> {
        let path = self
            .base_dir
            .join("roundtables")
            .join(format!("{}.json", safe_id(id)));
        if path.exists() {
            fs::remove_file(path)?;
        }
        Ok(())
    }
}

fn safe_id(id: &str) -> String {
    id.chars()
        .map(|c| if c.is_ascii_alphanumeric() || c == '-' || c == '_' { c } else { '_' })
        .collect()
}

fn atomic_write_json<T: serde::Serialize>(path: &Path, data: &T) -> Result<()> {
    let bytes = serde_json::to_vec_pretty(data)?;
    let tmp = path.with_extension(format!("tmp.{}", uuid::Uuid::new_v4()));
    fs::write(&tmp, &bytes)?;
    if path.exists() {
        let _ = fs::remove_file(path);
    }
    fs::rename(&tmp, path)?;
    Ok(())
}

fn load_dir_json<T: serde::de::DeserializeOwned>(dir: &Path) -> Vec<T> {
    let Ok(rd) = fs::read_dir(dir) else {
        return vec![];
    };
    let mut out = Vec::new();
    for entry in rd.flatten() {
        let p = entry.path();
        if p.extension().and_then(|e| e.to_str()) == Some("json")
            && let Ok(raw) = fs::read_to_string(&p)
                && let Ok(item) = serde_json::from_str::<T>(&raw) {
                    out.push(item);
                }
    }
    out
}

#[cfg(test)]
mod tests {
    use super::*;
    use std::collections::HashMap;
    use tempfile::tempdir;

    #[test]
    fn test_store_seed_and_crud() {
        let dir = tempdir().unwrap();
        let store = Store::open_at(dir.path().to_path_buf()).unwrap();
        let snap = store.state_snapshot();
        assert!(snap.personas.len() >= 3);
        assert!(snap.workflows.len() >= 3);
        assert_eq!(snap.board_columns.len(), 4);
        assert!(snap.prompt_snippets.len() >= 6);

        let s = Session {
            id: "sess-1".into(),
            title: "长链路测试会话".into(),
            project_id: "p1".into(),
            cwd: ".".into(),
            worktree_path: String::new(),
            worktree_branch: String::new(),
            board_card_id: String::new(),
            forked_from_session_id: String::new(),
            forked_from_turn: None,
            pinned_files: vec!["Cargo.toml".into()],
            include_project_spec: true,
            compacted_summary: String::new(),
            compacted_up_to_turn: 0,
            native_sessions: HashMap::new(),
            active_persona_id: "persona-codex-engineer".into(),
            status: "idle".into(),
            turns: vec![],
            created_at: Utc::now(),
            updated_at: Utc::now(),
        };
        store.save_session(&s).unwrap();
        assert_eq!(store.list_sessions().len(), 1);
        assert_eq!(store.load_session("sess-1").unwrap().title, "长链路测试会话");
        store.delete_session("sess-1").unwrap();
        assert_eq!(store.list_sessions().len(), 0);
    }
}
