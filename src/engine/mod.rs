pub mod roundtable;
pub mod session;
pub mod wish;
pub mod wish_graph;
pub mod workflow;

use crate::discovery::DiscoveryScanner;
use crate::model::*;
use crate::runner::{AgentRunner, RealRunner};
use crate::store::Store;
use anyhow::{anyhow, Result};
use std::collections::HashMap;
use std::sync::atomic::AtomicBool;
use std::sync::{Arc, Mutex, RwLock};
use tokio::sync::{broadcast, oneshot, watch};

#[derive(Debug, Clone)]
pub struct GateDecision {
    pub action: String, // "approve" | "rework" | "skip" | "cancel"
    pub note: String,
}

type LiveRoundtableEntry = (Arc<Mutex<RoundtableRun>>, Arc<AtomicBool>);

pub struct EngineHub {
    pub store: Arc<Store>,
    pub runner: Arc<dyn AgentRunner>,
    pub providers: Arc<RwLock<Vec<AgentProvider>>>,
    pub events_tx: broadcast::Sender<StreamEvent>,
    cancel_tokens: Arc<Mutex<HashMap<String, watch::Sender<bool>>>>,
    gate_waiters: Arc<Mutex<HashMap<String, oneshot::Sender<GateDecision>>>>,
    live_roundtables: Arc<Mutex<HashMap<String, LiveRoundtableEntry>>>,
}

impl EngineHub {
    pub fn new(store: Arc<Store>, runner: Arc<dyn AgentRunner>) -> Arc<Self> {
        let (events_tx, _) = broadcast::channel(512);
        Arc::new(Self {
            store,
            runner,
            providers: Arc::new(RwLock::new(vec![])),
            events_tx,
            cancel_tokens: Arc::new(Mutex::new(HashMap::new())),
            gate_waiters: Arc::new(Mutex::new(HashMap::new())),
            live_roundtables: Arc::new(Mutex::new(HashMap::new())),
        })
    }

    pub fn new_real(store: Arc<Store>) -> Arc<Self> {
        Self::new(store, Arc::new(RealRunner))
    }

    pub fn emit(&self, ev: StreamEvent) {
        let _ = self.events_tx.send(ev);
    }

    /// Fast non-blocking initial population (resolves binary paths without spawning `--version`)
    /// so `/api/bootstrap` never returns an empty providers list during the first 2 seconds.
    pub async fn seed_providers_fast(&self) {
        let state = self.store.state_snapshot();
        let mut scanner = DiscoveryScanner::new();
        scanner.probe_exec = false;
        let list = scanner
            .scan_all(&state.provider_overrides, &state.deleted_builtin_providers)
            .await;
        let mut guard = self.providers.write().unwrap();
        if guard.is_empty() {
            *guard = list;
        }
    }

    pub async fn rescan_providers(&self) -> Vec<AgentProvider> {
        let state = self.store.state_snapshot();
        let scanner = DiscoveryScanner::new();
        let list = scanner
            .scan_all(&state.provider_overrides, &state.deleted_builtin_providers)
            .await;
        {
            let mut guard = self.providers.write().unwrap();
            *guard = list.clone();
        }
        self.emit(StreamEvent::ProvidersUpdated {
            providers: list.clone(),
        });
        list
    }

    pub fn providers_snapshot(&self) -> Vec<AgentProvider> {
        self.providers.read().unwrap().clone()
    }

    #[cfg(test)]
    pub fn set_providers_for_test(&self, list: Vec<AgentProvider>) {
        *self.providers.write().unwrap() = list;
    }

    pub fn resolve_persona_and_provider(&self, persona_id: &str) -> Result<(Persona, AgentProvider)> {
        let state = self.store.state_snapshot();
        let providers = self.providers_snapshot();

        // Direct persona match
        if let Some(p) = state.personas.iter().find(|x| x.id == persona_id) {
            let prov = providers
                .iter()
                .find(|pr| pr.id == p.provider_id)
                .cloned()
                .ok_or_else(|| anyhow!("角色 {} 绑定的 Provider ({}) 不存在", p.name, p.provider_id))?;
            return Ok((p.clone(), prov));
        }

        // Also allow passing a raw provider_id directly (flexibility: no rigid persona requirement!)
        if let Some(prov) = providers.iter().find(|pr| pr.id == persona_id) {
            let synthetic = Persona {
                id: prov.id.clone(),
                name: prov.name.clone(),
                role_tag: prov.category.clone(),
                provider_id: prov.id.clone(),
                model: prov.default_model.clone(),
                effort: String::new(),
                permission_mode: "workspace-write".into(),
                system_prompt: String::new(),
                color: "#2563eb".into(),
                temperature: None,
                extra_env: HashMap::new(),
                specialties: vec![],
                builtin: false,
            };
            return Ok((synthetic, prov.clone()));
        }

        Err(anyhow!("未找到角色或 Provider: {}", persona_id))
    }

    pub fn register_cancel(&self, key: &str) -> watch::Receiver<bool> {
        let (tx, rx) = watch::channel(false);
        self.cancel_tokens
            .lock()
            .unwrap()
            .insert(key.to_string(), tx);
        rx
    }

    pub fn clear_cancel(&self, key: &str) {
        self.cancel_tokens.lock().unwrap().remove(key);
    }

    pub fn cancel_run(&self, key: &str) -> bool {
        if let Some(tx) = self.cancel_tokens.lock().unwrap().get(key) {
            let _ = tx.send(true);
            return true;
        }
        // Also cancel pending human gate if waiting
        if let Some(gtx) = self.gate_waiters.lock().unwrap().remove(key) {
            let _ = gtx.send(GateDecision {
                action: "cancel".into(),
                note: "用户取消".into(),
            });
            return true;
        }
        false
    }

    pub fn register_gate(&self, run_id: &str) -> oneshot::Receiver<GateDecision> {
        let (tx, rx) = oneshot::channel();
        self.gate_waiters
            .lock()
            .unwrap()
            .insert(run_id.to_string(), tx);
        rx
    }

    pub fn resolve_gate(&self, run_id: &str, decision: GateDecision) -> bool {
        if let Some(tx) = self.gate_waiters.lock().unwrap().remove(run_id) {
            let _ = tx.send(decision);
            return true;
        }
        false
    }

    pub fn register_live_roundtable(
        &self,
        id: &str,
        state: Arc<Mutex<RoundtableRun>>,
        conclude_flag: Arc<AtomicBool>,
    ) {
        self.live_roundtables
            .lock()
            .unwrap()
            .insert(id.to_string(), (state, conclude_flag));
    }

    pub fn get_live_roundtable(&self, id: &str) -> Option<Arc<Mutex<RoundtableRun>>> {
        self.live_roundtables
            .lock()
            .unwrap()
            .get(id)
            .map(|(s, _)| Arc::clone(s))
    }

    pub fn get_roundtable_conclude_flag(&self, id: &str) -> Option<Arc<AtomicBool>> {
        self.live_roundtables
            .lock()
            .unwrap()
            .get(id)
            .map(|(_, f)| Arc::clone(f))
    }

    pub fn clear_live_roundtable(&self, id: &str) {
        self.live_roundtables.lock().unwrap().remove(id);
    }

    pub fn update_single_provider(&self, updated: AgentProvider) {
        let mut guard = self.providers.write().unwrap();
        if let Some(slot) = guard.iter_mut().find(|p| p.id == updated.id) {
            *slot = updated;
        } else {
            guard.push(updated);
        }
        let snapshot = guard.clone();
        drop(guard);
        self.emit(StreamEvent::ProvidersUpdated {
            providers: snapshot,
        });
    }

    pub fn auto_move_board_card(&self, card_id: &str, target_role: &str) {
        if card_id.trim().is_empty() {
            return;
        }
        let res = self.store.mutate_state(|st| {
            let target_col = st
                .board_columns
                .iter()
                .find(|c| c.auto_role == target_role)
                .map(|c| c.id.clone());
            if let Some(col_id) = target_col
                && let Some(card) = st.board_cards.iter_mut().find(|c| c.id == card_id) {
                    card.column_id = col_id;
                    card.updated_at = chrono::Utc::now();
                }
            (st.board_columns.clone(), st.board_cards.clone())
        });
        if let Ok((columns, cards)) = res {
            self.emit(StreamEvent::BoardUpdated { columns, cards });
        }
    }

    #[allow(dead_code)]
    pub fn active_running_count(&self) -> usize {
        self.cancel_tokens.lock().unwrap().len()
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::registry::builtin_providers;
    use crate::runner::{EmitFn, RunDelta, RunFuture, RunOutput, RunRequest};
    use std::sync::atomic::{AtomicUsize, Ordering};
    use tempfile::tempdir;

    struct MockRunner {
        calls: AtomicUsize,
    }

    impl AgentRunner for MockRunner {
        fn execute<'a>(
            &'a self,
            req: RunRequest,
            _cancel_rx: watch::Receiver<bool>,
            emit: EmitFn,
        ) -> RunFuture<'a> {
            let n = self.calls.fetch_add(1, Ordering::SeqCst) + 1;
            Box::pin(async move {
                let text = if req.provider.protocol == ProviderProtocol::Shell {
                    if n <= 2 {
                        "test failed: assertion error".to_string()
                    } else {
                        "all tests passed".to_string()
                    }
                } else if req.prompt.contains("VERDICT: APPROVE") {
                    if n <= 3 {
                        "发现边距需要调整\nVERDICT: CHANGES_REQUESTED".to_string()
                    } else {
                        "已修复完善\nVERDICT: APPROVE".to_string()
                    }
                } else {
                    format!(
                        "[mock:{}:call#{}] reply to: {}",
                        req.provider.id,
                        n,
                        req.prompt.chars().take(60).collect::<String>()
                    )
                };
                emit(RunDelta::Text(text.clone()));
                Ok(RunOutput {
                    final_text: text,
                    session_id: format!("native-sid-{}-{}", req.provider.id, n),
                    exit_code: if req.provider.protocol == ProviderProtocol::Shell && n <= 2 {
                        1
                    } else {
                        0
                    },
                    input_tokens: 100,
                    output_tokens: 50,
                    elapsed_ms: 12,
                    ..Default::default()
                })
            })
        }
    }

    fn test_hub() -> (tempfile::TempDir, Arc<EngineHub>) {
        let dir = tempdir().unwrap();
        let store = Arc::new(Store::open_at(dir.path().to_path_buf()).unwrap());
        let runner = Arc::new(MockRunner {
            calls: AtomicUsize::new(0),
        });
        let hub = EngineHub::new(store, runner);
        let mut provs = builtin_providers();
        for p in &mut provs {
            p.available = true;
            p.usable = true;
            p.online_status = "online".into();
            p.resolved_path = "mock".into();
        }
        hub.set_providers_for_test(provs);
        (dir, hub)
    }

    #[tokio::test]
    async fn test_long_chain_session_cross_agent_handoff_fork_and_compact() {
        let (dir, hub) = test_hub();
        let cwd = dir.path().to_string_lossy().to_string();

        // Turn 1 with Codex
        let s = session::create_session(
            &hub,
            session::CreateSessionInput {
                title: "重构登录流".into(),
                project_id: "p1".into(),
                cwd: cwd.clone(),
                use_worktree: false,
                board_card_id: String::new(),
                pinned_files: vec![],
                include_project_spec: true,
                persona_id: "persona-codex-engineer".into(),
            },
        )
        .unwrap();

        let (s1, h1) = session::send_turn(
            &hub,
            &s.id,
            session::SendTurnInput {
                prompt: "先设计并实现认证中间件".into(),
                persona_id: "persona-codex-engineer".into(),
                model: String::new(),
                effort: String::new(),
                permission_mode: String::new(),
                enable_plugins: true,
                attached_files: vec![],
            },
        )
        .unwrap();
        assert_eq!(s1.turns.len(), 1);
        h1.await.unwrap();

        // Turn 2 switches mid-conversation to Agy (cross-agent handoff!)
        let (_, h2) = session::send_turn(
            &hub,
            &s.id,
            session::SendTurnInput {
                prompt: "从用户体验与安全视角审查刚才的实现".into(),
                persona_id: "persona-agy-architect".into(),
                model: String::new(),
                effort: String::new(),
                permission_mode: String::new(),
                enable_plugins: true,
                attached_files: vec![],
            },
        )
        .unwrap();
        h2.await.unwrap();

        let loaded = hub.store.load_session(&s.id).unwrap();
        assert_eq!(loaded.turns.len(), 2);
        assert_eq!(loaded.turns[0].provider_id, "codex");
        assert_eq!(loaded.turns[1].provider_id, "agy");
        assert!(loaded.turns[1].handoff_injected);
        assert!(loaded.native_sessions.contains_key("codex"));
        assert!(loaded.native_sessions.contains_key("agy"));

        // Fork from Turn 1
        let forked = session::fork_session(&hub, &s.id, 0).unwrap();
        assert_eq!(forked.turns.len(), 1);
        assert_eq!(forked.forked_from_session_id, s.id);
        assert!(forked.native_sessions.is_empty());

        // Deterministic Compaction
        let compacted = session::compact_session(&hub, &s.id, None).await.unwrap();
        assert!(!compacted.compacted_summary.is_empty());
    }

    #[tokio::test]
    async fn test_dynamic_workflow_auto_rework_loop() {
        let (dir, hub) = test_hub();
        let cwd = dir.path().to_string_lossy().to_string();
        let (run, handle) = workflow::start_workflow(
            &hub,
            workflow::StartWorkflowInput {
                template_id: "wf-complementary-dev".into(),
                project_id: "p1".into(),
                cwd,
                goal: "优化仪表盘卡片排版".into(),
                attached_files: vec![],
                use_worktree: false,
                board_card_id: String::new(),
            },
        )
        .unwrap();
        handle.await.unwrap();
        let done = hub.store.load_workflow_run(&run.id).unwrap();
        assert_eq!(done.status, "completed");
        // spec (1) + implement (2) + review fail (3) + implement rework (4) + review pass (5)
        assert_eq!(done.executions.len(), 5);
    }

    #[tokio::test]
    async fn test_roundtable_default_picks_only_usable_providers_and_splits_models() {
        let (_dir, hub) = test_hub();
        let mut provs = builtin_providers();
        for p in &mut provs {
            p.available = false;
            p.usable = false;
            p.online_status = "uninstalled".into();
        }
        if let Some(agy) = provs.iter_mut().find(|p| p.id == "agy") {
            agy.available = true;
            agy.usable = true;
            agy.online_status = "online".into();
            agy.default_model = "gemini-4-neon".into();
            agy.models = vec![
                ModelOption {
                    slug: "gemini-4-neon".into(),
                    display_name: "Gemini 4 Neon".into(),
                    default_effort: "high".into(),
                    supported_efforts: vec!["low".into(), "medium".into(), "high".into(), "xhigh".into()],
                    effort_slug_map: HashMap::new(),
                },
                ModelOption {
                    slug: "claude-opus-5-5".into(),
                    display_name: "Claude Opus 5.5".into(),
                    default_effort: "high".into(),
                    supported_efforts: vec!["low".into(), "medium".into(), "high".into()],
                    effort_slug_map: HashMap::new(),
                },
            ];
        }
        if let Some(hermes) = provs.iter_mut().find(|p| p.id == "hermes") {
            hermes.available = true;
            hermes.usable = false;
            hermes.online_status = "unconfigured".into();
        }
        if let Some(codex) = provs.iter_mut().find(|p| p.id == "codex") {
            codex.available = true;
            codex.usable = false;
            codex.online_status = "degraded".into();
        }
        hub.set_providers_for_test(provs);

        let parts = roundtable::default_participants(&hub, 2);
        assert_eq!(parts.len(), 2);
        assert!(parts.iter().all(|p| p.provider_id == "agy"));
        assert_ne!(parts[0].model, parts[1].model);
        assert_eq!(parts[0].model, "gemini-4-neon");
        assert_eq!(parts[1].model, "claude-opus-5-5");
        assert_ne!(parts[0].alias, parts[1].alias);
    }
}
