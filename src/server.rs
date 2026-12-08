use crate::discovery::DiscoveryScanner;
use crate::engine::{roundtable, session, wish, workflow, EngineHub, GateDecision};
use crate::git;
use crate::model::*;
use crate::registry::builtin_providers;
use crate::runner::{RunDelta, RunRequest};
use crate::worktree;
use axum::{
    extract::{
        ws::{Message, WebSocket, WebSocketUpgrade},
        Path as AxumPath, Query, State,
    },
    http::{header, HeaderMap, HeaderValue, Method, Request, StatusCode, Uri},
    middleware::{self, Next},
    response::{IntoResponse, Response},
    routing::{delete, get, patch, post},
    Json, Router,
};
use chrono::Utc;
use futures_util::{SinkExt, StreamExt};
use rust_embed::RustEmbed;
use serde::Deserialize;
use serde_json::{json, Value};
use std::collections::HashMap;
use std::path::Path;
use std::sync::{Arc, Mutex};

#[derive(RustEmbed)]
#[folder = "embedded_web/"]
struct FrontendAssets;

pub struct AppServerState {
    pub hub: Arc<EngineHub>,
    pub auth_token: String,
    pub watcher_stop: Mutex<Option<tokio::sync::oneshot::Sender<()>>>,
}

impl AppServerState {
    pub fn restart_git_watcher(&self, project_path: String) {
        let mut guard = self.watcher_stop.lock().unwrap();
        if let Some(old) = guard.take() {
            let _ = old.send(());
        }
        if self.hub.store.state_snapshot().settings.watch_git_files {
            *guard = git::spawn_git_watcher(project_path, self.hub.events_tx.clone());
        }
    }
}

pub fn build_router(state: Arc<AppServerState>) -> Router {
    Router::new()
        .route("/ws", get(ws_handler))
        // Bootstrap & Settings
        .route("/api/bootstrap", get(api_bootstrap))
        .route("/api/settings", post(api_save_settings))
        // Projects & System
        .route("/api/projects/pick", post(api_pick_project))
        .route("/api/projects", post(api_add_project))
        .route("/api/projects/active", post(api_set_active_project))
        .route("/api/projects/{id}/config", patch(api_save_project_config))
        .route("/api/projects/{id}", delete(api_remove_project))
        .route("/api/system/open-folder", post(api_open_folder))
        // Git, Spec, Files & Quick Shell
        .route("/api/git/inspect", post(api_git_inspect))
        .route("/api/git/stage", post(api_git_stage))
        .route("/api/git/unstage", post(api_git_unstage))
        .route("/api/git/discard", post(api_git_discard))
        .route("/api/git/commit", post(api_git_commit))
        .route("/api/git/checkout", post(api_git_checkout))
        .route("/api/git/commit-message", post(api_generate_commit_msg))
        .route("/api/files/list", post(api_list_files))
        .route("/api/spec/read", post(api_read_spec))
        .route("/api/spec/save", post(api_save_spec))
        .route("/api/shell/exec", post(api_exec_quick_shell))
        // Worktrees
        .route("/api/worktrees/list", post(api_list_worktrees))
        .route("/api/worktrees/create", post(api_create_worktree))
        .route("/api/worktrees/merge", post(api_merge_worktree))
        .route("/api/worktrees/remove", post(api_remove_worktree))
        // Data-Driven Providers
        .route("/api/providers/scan", post(api_scan_providers))
        .route("/api/providers/probe", post(api_probe_provider))
        .route("/api/providers/{id}/test", post(api_test_provider_online))
        .route("/api/providers", post(api_save_provider))
        .route("/api/providers/{id}/reset", post(api_reset_provider))
        .route("/api/providers/{id}", delete(api_delete_provider))
        // Personas, Workflow Templates, Prompt Snippets
        .route("/api/personas", post(api_save_persona))
        .route("/api/personas/{id}", delete(api_delete_persona))
        .route("/api/workflows/templates", post(api_save_workflow_template))
        .route(
            "/api/workflows/templates/{id}",
            delete(api_delete_workflow_template),
        )
        .route("/api/snippets", post(api_save_snippet))
        .route("/api/snippets/{id}", delete(api_delete_snippet))
        // Customizable Kanban Board
        .route("/api/board/columns", post(api_save_board_columns))
        .route("/api/board/cards", post(api_save_board_card))
        .route("/api/board/cards/{id}", delete(api_delete_board_card))
        .route("/api/board/cards/{id}/move", post(api_move_board_card))
        .route("/api/board/cards/{id}/launch", post(api_launch_board_card))
        // Long-Chain Sessions
        .route("/api/sessions", post(api_create_session))
        .route("/api/sessions/{id}", get(api_get_session))
        .route("/api/sessions/{id}", patch(api_update_session))
        .route("/api/sessions/{id}", delete(api_delete_session))
        .route("/api/sessions/{id}/turns", post(api_send_session_turn))
        .route("/api/sessions/{id}/retry", post(api_retry_session_turn))
        .route("/api/sessions/{id}/fork", post(api_fork_session))
        .route("/api/sessions/{id}/compact", post(api_compact_session))
        .route("/api/sessions/{id}/export", get(api_export_session))
        .route("/api/sessions/{id}/cancel", post(api_cancel_run))
        // Dynamic Workflow Runs
        .route("/api/workflows/runs", post(api_start_workflow))
        .route("/api/workflows/runs/{id}", get(api_get_workflow_run))
        .route("/api/workflows/runs/{id}", delete(api_delete_workflow_run))
        .route("/api/workflows/runs/{id}/gate", post(api_resolve_gate))
        .route("/api/workflows/runs/{id}/cancel", post(api_cancel_run))
        // Wish Studio (One-Sentence Autonomous Multi-Agent Software Company)
        .route("/api/wishes/team-preview", post(api_wish_team_preview))
        .route("/api/wishes/workflow-preset", post(api_wish_workflow_preset))
        .route("/api/wish-workflows", get(api_list_wish_workflows).post(api_save_wish_workflow))
        .route("/api/wish-workflows/{id}", delete(api_delete_wish_workflow))
        .route("/api/teams", get(api_list_teams).post(api_save_team))
        .route("/api/teams/{id}", delete(api_delete_team))
        .route("/api/wishes/pick-dir", post(api_wish_pick_dir))
        .route("/api/wishes", post(api_start_wish))
        .route("/api/wishes/{id}", get(api_get_wish))
        .route("/api/wishes/{id}/team", patch(api_update_wish_team))
        .route(
            "/api/wishes/{id}/modules/{module_id}/assign",
            patch(api_reassign_wish_module),
        )
        .route(
            "/api/wishes/{id}/modules/{module_id}/prompt",
            patch(api_update_wish_module_prompt),
        )
        .route("/api/wishes/{id}/retry", post(api_retry_wish))
        .route("/api/wishes/{id}", delete(api_delete_wish))
        .route("/api/wishes/{id}/note", post(api_wish_boss_note))
        .route("/api/wishes/{id}/approve", post(api_wish_approve))
        .route("/api/wishes/{id}/iterate", post(api_iterate_wish))
        .route("/api/wishes/{id}/cancel", post(api_cancel_run))
        .route("/api/wishes/{id}/file", get(api_wish_read_file))
        .route("/api/wishes/{id}/launch", post(api_wish_launch))
        // Multi-AI Unlimited-Round Roundtable Consensus
        .route(
            "/api/roundtables/default-participants",
            post(api_roundtable_default_participants),
        )
        .route("/api/roundtables", post(api_start_roundtable))
        .route("/api/roundtables/{id}", get(api_get_roundtable))
        .route("/api/roundtables/{id}", delete(api_delete_roundtable))
        .route("/api/roundtables/{id}/interject", post(api_interject_roundtable))
        .route("/api/roundtables/{id}/conclude", post(api_conclude_roundtable))
        .route("/api/roundtables/{id}/cancel", post(api_cancel_roundtable))
        // Live Embedded HTTP Preview Server (with optional ?design=1 element inspector)
        .route("/preview/{wish_id}", get(preview_wish_index))
        .route("/preview/{wish_id}/", get(preview_wish_index))
        .route("/preview/{wish_id}/{*file}", get(preview_wish_asset))
        .route("/preview-project/{project_id}", get(preview_project_index))
        .route("/preview-project/{project_id}/", get(preview_project_index))
        .route("/preview-project/{project_id}/{*file}", get(preview_project_asset))
        // Embedded Static Assets Fallback
        .fallback(static_handler)
        .layer(middleware::from_fn(localhost_cors_middleware))
        .with_state(state)
}

async fn localhost_cors_middleware(req: Request<axum::body::Body>, next: Next) -> Response {
    let origin = req
        .headers()
        .get(header::ORIGIN)
        .and_then(|v| v.to_str().ok())
        .map(String::from);
    let allowed = origin
        .as_deref()
        .is_some_and(|o| o.starts_with("http://127.0.0.1:") || o.starts_with("http://localhost:") || o == "http://127.0.0.1" || o == "http://localhost");

    if req.method() == Method::OPTIONS && allowed {
        let mut resp = StatusCode::NO_CONTENT.into_response();
        apply_cors_headers(resp.headers_mut(), origin.as_deref().unwrap());
        return resp;
    }

    let mut resp = next.run(req).await;
    if allowed && let Some(ref o) = origin {
        apply_cors_headers(resp.headers_mut(), o);
    }
    resp
}

fn apply_cors_headers(headers: &mut HeaderMap, origin: &str) {
    if let Ok(val) = HeaderValue::from_str(origin) {
        headers.insert(header::ACCESS_CONTROL_ALLOW_ORIGIN, val);
    }
    headers.insert(
        header::ACCESS_CONTROL_ALLOW_METHODS,
        HeaderValue::from_static("GET, POST, PATCH, PUT, DELETE, OPTIONS"),
    );
    headers.insert(
        header::ACCESS_CONTROL_ALLOW_HEADERS,
        HeaderValue::from_static("Content-Type, X-AgentWeave-Token"),
    );
}

fn check_auth(state: &AppServerState, headers: &HeaderMap) -> Result<(), (StatusCode, Json<Value>)> {
    if let Some(v) = headers.get("x-agentweave-token").and_then(|h| h.to_str().ok())
        && v == state.auth_token {
            return Ok(());
        }
    Err((
        StatusCode::UNAUTHORIZED,
        Json(json!({"error": "未授权访问（Token 不匹配）"})),
    ))
}

fn err_resp(status: StatusCode, msg: impl Into<String>) -> (StatusCode, Json<Value>) {
    (status, Json(json!({"error": msg.into()})))
}

#[cfg(debug_assertions)]
fn locate_dev_flutter_web_dir() -> Option<std::path::PathBuf> {
    let dev = std::path::PathBuf::from("flutter_app").join("build").join("web");
    if dev.join("flutter_bootstrap.js").is_file() {
        return Some(dev);
    }
    None
}

async fn static_handler(uri: Uri) -> Response {
    let raw = uri.path().trim_start_matches('/');
    let path = if raw.is_empty() { "index.html" } else { raw };

    #[cfg(debug_assertions)]
    if let Some(web_dir) = locate_dev_flutter_web_dir()
        && let Some(full) = wish::safe_wish_path(&web_dir, path)
        && full.is_file()
        && let Ok(bytes) = std::fs::read(&full)
    {
        let mime = mime_guess::from_path(&full).first_or_octet_stream();
        return (
            [
                (axum::http::header::CONTENT_TYPE, mime.as_ref()),
                (axum::http::header::CACHE_CONTROL, "no-cache"),
            ],
            bytes,
        )
            .into_response();
    }

    if let Some(file) = FrontendAssets::get(path) {
        let mime = mime_guess::from_path(path).first_or_octet_stream();
        let cache = if path == "index.html" || path == "flutter_bootstrap.js" {
            "no-cache"
        } else {
            "public, max-age=86400"
        };
        return (
            [
                (axum::http::header::CONTENT_TYPE, mime.as_ref()),
                (axum::http::header::CACHE_CONTROL, cache),
            ],
            file.data.into_owned(),
        )
            .into_response();
    }

    if !path.contains('.')
        && let Some(index) = FrontendAssets::get("index.html")
    {
        return (
            [
                (axum::http::header::CONTENT_TYPE, "text/html; charset=utf-8"),
                (axum::http::header::CACHE_CONTROL, "no-cache"),
            ],
            index.data.into_owned(),
        )
            .into_response();
    }

    (StatusCode::NOT_FOUND, "Not Found").into_response()
}

#[derive(Deserialize)]
struct WsQuery {
    token: Option<String>,
}

async fn ws_handler(
    ws: WebSocketUpgrade,
    Query(q): Query<WsQuery>,
    State(state): State<Arc<AppServerState>>,
) -> Response {
    if q.token.as_deref() != Some(&state.auth_token) {
        return (StatusCode::UNAUTHORIZED, "Unauthorized").into_response();
    }
    ws.on_upgrade(move |socket| handle_ws(socket, state))
}

async fn handle_ws(socket: WebSocket, state: Arc<AppServerState>) {
    let (mut sender, mut receiver) = socket.split();
    let mut rx = state.hub.events_tx.subscribe();

    let send_task = tokio::spawn(async move {
        while let Ok(ev) = rx.recv().await {
            if let Ok(txt) = serde_json::to_string(&ev)
                && sender.send(Message::Text(txt.into())).await.is_err() {
                    break;
                }
        }
    });

    while let Some(Ok(msg)) = receiver.next().await {
        if matches!(msg, Message::Close(_)) {
            break;
        }
    }
    send_task.abort();
}

// ─── Bootstrap & Settings ────────────────────────────────────────────────────

async fn api_bootstrap(
    headers: HeaderMap,
    State(state): State<Arc<AppServerState>>,
) -> Result<Json<BootstrapState>, (StatusCode, Json<Value>)> {
    check_auth(&state, &headers)?;
    let mut persisted = state.hub.store.state_snapshot();
    if persisted.saved_teams.is_empty() {
        let seeded = wish::default_saved_teams(&state.hub);
        let _ = state.hub.store.mutate_state(|st| {
            if st.saved_teams.is_empty() {
                st.saved_teams = seeded.clone();
            }
        });
        persisted.saved_teams = seeded;
    }
    let providers = state.hub.providers_snapshot();
    let active_proj = persisted
        .projects
        .iter()
        .find(|p| p.id == persisted.active_project_id)
        .or_else(|| persisted.projects.first())
        .cloned();
    let active_git = if let Some(ref ap) = active_proj {
        let p = ap.path.clone();
        tokio::task::spawn_blocking(move || Some(git::inspect(&p)))
            .await
            .unwrap_or(None)
    } else {
        None
    };

    Ok(Json(BootstrapState {
        version: env!("CARGO_PKG_VERSION").to_string(),
        runtime: "Quorum · Rust (tokio + axum + wry WebView2)".into(),
        settings: persisted.settings,
        active_project_id: active_proj
            .map(|p| p.id)
            .unwrap_or(persisted.active_project_id),
        projects: persisted.projects,
        providers,
        personas: persisted.personas,
        workflows: persisted.workflows,
        wish_workflows: persisted.wish_workflows,
        saved_teams: persisted.saved_teams,
        board_columns: persisted.board_columns,
        board_cards: persisted.board_cards,
        prompt_snippets: persisted.prompt_snippets,
        sessions: state.hub.store.list_sessions(),
        workflow_runs: state.hub.store.list_workflow_runs(),
        wish_runs: state.hub.store.list_wish_runs(),
        roundtable_runs: state.hub.store.list_roundtables(),
        active_git,
    }))
}

async fn api_save_settings(
    headers: HeaderMap,
    State(state): State<Arc<AppServerState>>,
    Json(settings): Json<AppSettings>,
) -> Result<Json<AppSettings>, (StatusCode, Json<Value>)> {
    check_auth(&state, &headers)?;
    state
        .hub
        .store
        .mutate_state(|st| {
            st.settings = settings.clone();
        })
        .map_err(|e| err_resp(StatusCode::INTERNAL_SERVER_ERROR, e.to_string()))?;
    Ok(Json(settings))
}

// ─── Projects & System ───────────────────────────────────────────────────────

async fn api_pick_project(
    headers: HeaderMap,
    State(state): State<Arc<AppServerState>>,
) -> Result<Json<Value>, (StatusCode, Json<Value>)> {
    check_auth(&state, &headers)?;
    let picked = tokio::task::spawn_blocking(|| rfd::FileDialog::new().set_title("选择本地项目目录").pick_folder())
        .await
        .map_err(|e| err_resp(StatusCode::INTERNAL_SERVER_ERROR, e.to_string()))?;
    let Some(folder) = picked else {
        return Ok(Json(json!({"cancelled": true})));
    };
    let path_str = folder.to_string_lossy().to_string();
    let proj = upsert_project(&state, &path_str)?;
    Ok(Json(json!({"cancelled": false, "project": proj})))
}

#[derive(Deserialize)]
struct PathPayload {
    path: String,
}

async fn api_add_project(
    headers: HeaderMap,
    State(state): State<Arc<AppServerState>>,
    Json(body): Json<PathPayload>,
) -> Result<Json<Project>, (StatusCode, Json<Value>)> {
    check_auth(&state, &headers)?;
    let proj = upsert_project(&state, &body.path)?;
    Ok(Json(proj))
}

fn upsert_project(
    state: &Arc<AppServerState>,
    raw_path: &str,
) -> Result<Project, (StatusCode, Json<Value>)> {
    let trimmed = raw_path.trim();
    if trimmed.is_empty() || !Path::new(trimmed).is_dir() {
        return Err(err_resp(StatusCode::BAD_REQUEST, "目录不存在或路径无效"));
    }
    let proj = state
        .hub
        .store
        .mutate_state(|st| {
            if let Some(existing) = st
                .projects
                .iter()
                .find(|p| p.path.eq_ignore_ascii_case(trimmed))
                .cloned()
            {
                st.active_project_id = existing.id.clone();
                return existing;
            }
            let p = Project {
                id: format!("proj-{}", &uuid::Uuid::new_v4().to_string()[..10]),
                name: Path::new(trimmed)
                    .file_name()
                    .map(|s| s.to_string_lossy().to_string())
                    .unwrap_or_else(|| trimmed.to_string()),
                path: trimmed.to_string(),
                added_at: Utc::now(),
                default_worktree: false,
                config: ProjectConfig::default(),
            };
            st.active_project_id = p.id.clone();
            st.projects.push(p.clone());
            p
        })
        .map_err(|e| err_resp(StatusCode::INTERNAL_SERVER_ERROR, e.to_string()))?;
    state.restart_git_watcher(proj.path.clone());
    Ok(proj)
}

#[derive(Deserialize)]
struct IdPayload {
    id: String,
}

async fn api_set_active_project(
    headers: HeaderMap,
    State(state): State<Arc<AppServerState>>,
    Json(body): Json<IdPayload>,
) -> Result<Json<Value>, (StatusCode, Json<Value>)> {
    check_auth(&state, &headers)?;
    let path_opt = state
        .hub
        .store
        .mutate_state(|st| {
            st.active_project_id = body.id.clone();
            st.projects
                .iter()
                .find(|p| p.id == body.id)
                .map(|p| p.path.clone())
        })
        .map_err(|e| err_resp(StatusCode::INTERNAL_SERVER_ERROR, e.to_string()))?;
    if let Some(ref p) = path_opt {
        state.restart_git_watcher(p.clone());
        let p2 = p.clone();
        let g = tokio::task::spawn_blocking(move || git::inspect(&p2))
            .await
            .unwrap_or_default();
        return Ok(Json(json!({"activeProjectId": body.id, "git": g})));
    }
    Ok(Json(json!({"activeProjectId": body.id})))
}

async fn api_save_project_config(
    headers: HeaderMap,
    AxumPath(id): AxumPath<String>,
    State(state): State<Arc<AppServerState>>,
    Json(config): Json<ProjectConfig>,
) -> Result<Json<Project>, (StatusCode, Json<Value>)> {
    check_auth(&state, &headers)?;
    let updated = state
        .hub
        .store
        .mutate_state(|st| {
            if let Some(p) = st.projects.iter_mut().find(|x| x.id == id) {
                p.config = config;
                return Some(p.clone());
            }
            None
        })
        .map_err(|e| err_resp(StatusCode::INTERNAL_SERVER_ERROR, e.to_string()))?;
    updated
        .map(Json)
        .ok_or_else(|| err_resp(StatusCode::NOT_FOUND, "项目不存在"))
}

async fn api_remove_project(
    headers: HeaderMap,
    AxumPath(id): AxumPath<String>,
    State(state): State<Arc<AppServerState>>,
) -> Result<Json<Value>, (StatusCode, Json<Value>)> {
    check_auth(&state, &headers)?;
    state
        .hub
        .store
        .mutate_state(|st| {
            st.projects.retain(|p| p.id != id);
            if st.active_project_id == id {
                st.active_project_id = st.projects.first().map(|p| p.id.clone()).unwrap_or_default();
            }
        })
        .map_err(|e| err_resp(StatusCode::INTERNAL_SERVER_ERROR, e.to_string()))?;
    Ok(Json(json!({"ok": true})))
}

async fn api_open_folder(
    headers: HeaderMap,
    State(state): State<Arc<AppServerState>>,
    Json(body): Json<PathPayload>,
) -> Result<Json<Value>, (StatusCode, Json<Value>)> {
    check_auth(&state, &headers)?;
    open::that(&body.path).map_err(|e| err_resp(StatusCode::BAD_REQUEST, e.to_string()))?;
    Ok(Json(json!({"ok": true})))
}

// ─── Git, Files, Spec & Quick Shell ──────────────────────────────────────────

async fn api_git_inspect(
    headers: HeaderMap,
    State(state): State<Arc<AppServerState>>,
    Json(body): Json<PathPayload>,
) -> Result<Json<GitStatusInfo>, (StatusCode, Json<Value>)> {
    check_auth(&state, &headers)?;
    let p = body.path;
    let info = tokio::task::spawn_blocking(move || git::inspect(&p))
        .await
        .map_err(|e| err_resp(StatusCode::INTERNAL_SERVER_ERROR, e.to_string()))?;
    Ok(Json(info))
}

#[derive(Deserialize)]
#[serde(rename_all = "camelCase")]
struct GitFilePayload {
    path: String,
    rel_path: String,
}

async fn api_git_stage(
    headers: HeaderMap,
    State(state): State<Arc<AppServerState>>,
    Json(body): Json<GitFilePayload>,
) -> Result<Json<GitStatusInfo>, (StatusCode, Json<Value>)> {
    check_auth(&state, &headers)?;
    let p = body.path.clone();
    let r = body.rel_path;
    tokio::task::spawn_blocking(move || {
        git::stage_file(&p, &r)?;
        Ok::<GitStatusInfo, anyhow::Error>(git::inspect(&p))
    })
    .await
    .map_err(|e| err_resp(StatusCode::INTERNAL_SERVER_ERROR, e.to_string()))?
    .map(Json)
    .map_err(|e| err_resp(StatusCode::BAD_REQUEST, e.to_string()))
}

async fn api_git_unstage(
    headers: HeaderMap,
    State(state): State<Arc<AppServerState>>,
    Json(body): Json<GitFilePayload>,
) -> Result<Json<GitStatusInfo>, (StatusCode, Json<Value>)> {
    check_auth(&state, &headers)?;
    let p = body.path.clone();
    let r = body.rel_path;
    tokio::task::spawn_blocking(move || {
        git::unstage_file(&p, &r)?;
        Ok::<GitStatusInfo, anyhow::Error>(git::inspect(&p))
    })
    .await
    .map_err(|e| err_resp(StatusCode::INTERNAL_SERVER_ERROR, e.to_string()))?
    .map(Json)
    .map_err(|e| err_resp(StatusCode::BAD_REQUEST, e.to_string()))
}

async fn api_git_discard(
    headers: HeaderMap,
    State(state): State<Arc<AppServerState>>,
    Json(body): Json<GitFilePayload>,
) -> Result<Json<GitStatusInfo>, (StatusCode, Json<Value>)> {
    check_auth(&state, &headers)?;
    let p = body.path.clone();
    let r = body.rel_path;
    tokio::task::spawn_blocking(move || {
        git::discard_file(&p, &r)?;
        Ok::<GitStatusInfo, anyhow::Error>(git::inspect(&p))
    })
    .await
    .map_err(|e| err_resp(StatusCode::INTERNAL_SERVER_ERROR, e.to_string()))?
    .map(Json)
    .map_err(|e| err_resp(StatusCode::BAD_REQUEST, e.to_string()))
}

#[derive(Deserialize)]
#[serde(rename_all = "camelCase")]
struct GitCommitPayload {
    path: String,
    message: String,
    #[serde(default)]
    staged_only: bool,
}

async fn api_git_commit(
    headers: HeaderMap,
    State(state): State<Arc<AppServerState>>,
    Json(body): Json<GitCommitPayload>,
) -> Result<Json<Value>, (StatusCode, Json<Value>)> {
    check_auth(&state, &headers)?;
    let p = body.path.clone();
    let m = body.message;
    let so = body.staged_only;
    let (out, status) = tokio::task::spawn_blocking(move || {
        let o = git::commit_all(&p, &m, so)?;
        Ok::<(String, GitStatusInfo), anyhow::Error>((o, git::inspect(&p)))
    })
    .await
    .map_err(|e| err_resp(StatusCode::INTERNAL_SERVER_ERROR, e.to_string()))?
    .map_err(|e| err_resp(StatusCode::BAD_REQUEST, e.to_string()))?;
    Ok(Json(json!({"output": out, "git": status})))
}

#[derive(Deserialize)]
struct GitBranchPayload {
    path: String,
    branch: String,
}

async fn api_git_checkout(
    headers: HeaderMap,
    State(state): State<Arc<AppServerState>>,
    Json(body): Json<GitBranchPayload>,
) -> Result<Json<GitStatusInfo>, (StatusCode, Json<Value>)> {
    check_auth(&state, &headers)?;
    let p = body.path;
    let b = body.branch;
    tokio::task::spawn_blocking(move || {
        git::checkout_branch(&p, &b)?;
        Ok::<GitStatusInfo, anyhow::Error>(git::inspect(&p))
    })
    .await
    .map_err(|e| err_resp(StatusCode::INTERNAL_SERVER_ERROR, e.to_string()))?
    .map(Json)
    .map_err(|e| err_resp(StatusCode::BAD_REQUEST, e.to_string()))
}

#[derive(Deserialize)]
#[serde(rename_all = "camelCase")]
struct CommitMsgPayload {
    path: String,
    #[serde(default)]
    persona_id: Option<String>,
}

async fn api_generate_commit_msg(
    headers: HeaderMap,
    State(state): State<Arc<AppServerState>>,
    Json(body): Json<CommitMsgPayload>,
) -> Result<Json<Value>, (StatusCode, Json<Value>)> {
    check_auth(&state, &headers)?;
    let msg = session::generate_commit_message(
        &state.hub,
        &body.path,
        body.persona_id.as_deref(),
    )
    .await
    .map_err(|e| err_resp(StatusCode::BAD_REQUEST, e.to_string()))?;
    Ok(Json(json!({"message": msg})))
}

#[derive(Deserialize)]
struct FilesQueryPayload {
    path: String,
    #[serde(default)]
    query: String,
}

async fn api_list_files(
    headers: HeaderMap,
    State(state): State<Arc<AppServerState>>,
    Json(body): Json<FilesQueryPayload>,
) -> Result<Json<Vec<String>>, (StatusCode, Json<Value>)> {
    check_auth(&state, &headers)?;
    let list = tokio::task::spawn_blocking(move || git::list_project_files(&body.path, &body.query, 80))
        .await
        .unwrap_or_default();
    Ok(Json(list))
}

async fn api_read_spec(
    headers: HeaderMap,
    State(state): State<Arc<AppServerState>>,
    Json(body): Json<PathPayload>,
) -> Result<Json<Value>, (StatusCode, Json<Value>)> {
    check_auth(&state, &headers)?;
    let content = git::read_project_spec(&body.path);
    Ok(Json(json!({"content": content})))
}

#[derive(Deserialize)]
struct SaveSpecPayload {
    path: String,
    content: String,
}

async fn api_save_spec(
    headers: HeaderMap,
    State(state): State<Arc<AppServerState>>,
    Json(body): Json<SaveSpecPayload>,
) -> Result<Json<Value>, (StatusCode, Json<Value>)> {
    check_auth(&state, &headers)?;
    git::write_project_spec(&body.path, &body.content)
        .map_err(|e| err_resp(StatusCode::BAD_REQUEST, e.to_string()))?;
    Ok(Json(json!({"ok": true})))
}

#[derive(Deserialize)]
struct QuickShellPayload {
    cwd: String,
    command: String,
}

async fn api_exec_quick_shell(
    headers: HeaderMap,
    State(state): State<Arc<AppServerState>>,
    Json(body): Json<QuickShellPayload>,
) -> Result<Json<Value>, (StatusCode, Json<Value>)> {
    check_auth(&state, &headers)?;
    let run_id = format!("sh-{}", &uuid::Uuid::new_v4().to_string()[..10]);
    let provider = crate::registry::local_shell_runtime();
    let req = RunRequest {
        provider,
        cwd: body.cwd,
        prompt: body.command,
        system_prompt: String::new(),
        messages: vec![],
        model: String::new(),
        effort: String::new(),
        permission_mode: "workspace-write".into(),
        enable_plugins: false,
        session_id: String::new(),
        temperature: None,
        extra_env: HashMap::new(),
    };
    let hub_c = Arc::clone(&state.hub);
    let rid = run_id.clone();
    let cancel_rx = state.hub.register_cancel(&rid);
    tokio::spawn(async move {
        let hub_e = Arc::clone(&hub_c);
        let rid_e = rid.clone();
        let emit = Arc::new(move |d: RunDelta| {
            if let RunDelta::Text(t) = d {
                hub_e.emit(StreamEvent::ShellOutput {
                    run_id: rid_e.clone(),
                    chunk: t,
                    done: false,
                    exit_code: None,
                });
            }
        });
        let res = hub_c.runner.execute(req, cancel_rx, emit).await;
        hub_c.clear_cancel(&rid);
        match res {
            Ok(out) => hub_c.emit(StreamEvent::ShellOutput {
                run_id: rid,
                chunk: String::new(),
                done: true,
                exit_code: Some(out.exit_code),
            }),
            Err(e) => hub_c.emit(StreamEvent::ShellOutput {
                run_id: rid,
                chunk: format!("\n[error] {}\n", e),
                done: true,
                exit_code: Some(1),
            }),
        }
    });
    Ok(Json(json!({"runId": run_id})))
}

// ─── Worktrees ───────────────────────────────────────────────────────────────

async fn api_list_worktrees(
    headers: HeaderMap,
    State(state): State<Arc<AppServerState>>,
    Json(body): Json<PathPayload>,
) -> Result<Json<Vec<WorktreeInfo>>, (StatusCode, Json<Value>)> {
    check_auth(&state, &headers)?;
    let list = tokio::task::spawn_blocking(move || worktree::list(&body.path))
        .await
        .unwrap_or_default();
    Ok(Json(list))
}

#[derive(Deserialize)]
struct CreateWorktreePayload {
    path: String,
    label: String,
}

async fn api_create_worktree(
    headers: HeaderMap,
    State(state): State<Arc<AppServerState>>,
    Json(body): Json<CreateWorktreePayload>,
) -> Result<Json<WorktreeInfo>, (StatusCode, Json<Value>)> {
    check_auth(&state, &headers)?;
    tokio::task::spawn_blocking(move || worktree::create(&body.path, &body.label))
        .await
        .map_err(|e| err_resp(StatusCode::INTERNAL_SERVER_ERROR, e.to_string()))?
        .map(Json)
        .map_err(|e| err_resp(StatusCode::BAD_REQUEST, e.to_string()))
}

#[derive(Deserialize)]
#[serde(rename_all = "camelCase")]
struct WorktreeOpPayload {
    path: String,
    branch: String,
    wt_path: String,
}

async fn api_merge_worktree(
    headers: HeaderMap,
    State(state): State<Arc<AppServerState>>,
    Json(body): Json<WorktreeOpPayload>,
) -> Result<Json<Value>, (StatusCode, Json<Value>)> {
    check_auth(&state, &headers)?;
    let out = tokio::task::spawn_blocking(move || {
        worktree::merge_into_main(&body.path, &body.branch, &body.wt_path)
    })
    .await
    .map_err(|e| err_resp(StatusCode::INTERNAL_SERVER_ERROR, e.to_string()))?
    .map_err(|e| err_resp(StatusCode::BAD_REQUEST, e.to_string()))?;
    Ok(Json(json!({"output": out})))
}

async fn api_remove_worktree(
    headers: HeaderMap,
    State(state): State<Arc<AppServerState>>,
    Json(body): Json<WorktreeOpPayload>,
) -> Result<Json<Value>, (StatusCode, Json<Value>)> {
    check_auth(&state, &headers)?;
    tokio::task::spawn_blocking(move || worktree::remove(&body.path, &body.wt_path, &body.branch))
        .await
        .map_err(|e| err_resp(StatusCode::INTERNAL_SERVER_ERROR, e.to_string()))?
        .map_err(|e| err_resp(StatusCode::BAD_REQUEST, e.to_string()))?;
    Ok(Json(json!({"ok": true})))
}

// ─── Data-Driven Providers ───────────────────────────────────────────────────

async fn api_scan_providers(
    headers: HeaderMap,
    State(state): State<Arc<AppServerState>>,
) -> Result<Json<Vec<AgentProvider>>, (StatusCode, Json<Value>)> {
    check_auth(&state, &headers)?;
    Ok(Json(state.hub.rescan_providers().await))
}

async fn api_probe_provider(
    headers: HeaderMap,
    State(state): State<Arc<AppServerState>>,
    Json(provider): Json<AgentProvider>,
) -> Result<Json<AgentProvider>, (StatusCode, Json<Value>)> {
    check_auth(&state, &headers)?;
    let probed = DiscoveryScanner::new().test_provider_deep(provider).await;
    Ok(Json(probed))
}

async fn api_test_provider_online(
    headers: HeaderMap,
    AxumPath(id): AxumPath<String>,
    State(state): State<Arc<AppServerState>>,
) -> Result<Json<AgentProvider>, (StatusCode, Json<Value>)> {
    check_auth(&state, &headers)?;
    let existing = state
        .hub
        .providers_snapshot()
        .into_iter()
        .find(|p| p.id == id)
        .ok_or_else(|| err_resp(StatusCode::NOT_FOUND, "未找到该引擎"))?;
    let tested = DiscoveryScanner::new().test_provider_deep(existing).await;
    state.hub.update_single_provider(tested.clone());
    Ok(Json(tested))
}

async fn api_save_provider(
    headers: HeaderMap,
    State(state): State<Arc<AppServerState>>,
    Json(mut provider): Json<AgentProvider>,
) -> Result<Json<Vec<AgentProvider>>, (StatusCode, Json<Value>)> {
    check_auth(&state, &headers)?;
    if provider.id.trim().is_empty() {
        provider.id = format!("custom-{}", &uuid::Uuid::new_v4().to_string()[..8]);
    }
    if provider.name.trim().is_empty() {
        return Err(err_resp(StatusCode::BAD_REQUEST, "Provider 名称不能为空"));
    }
    state
        .hub
        .store
        .mutate_state(|st| {
            st.deleted_builtin_providers.retain(|d| d != &provider.id);
            st.provider_overrides.insert(provider.id.clone(), provider);
        })
        .map_err(|e| err_resp(StatusCode::INTERNAL_SERVER_ERROR, e.to_string()))?;
    Ok(Json(state.hub.rescan_providers().await))
}

async fn api_reset_provider(
    headers: HeaderMap,
    AxumPath(id): AxumPath<String>,
    State(state): State<Arc<AppServerState>>,
) -> Result<Json<Vec<AgentProvider>>, (StatusCode, Json<Value>)> {
    check_auth(&state, &headers)?;
    state
        .hub
        .store
        .mutate_state(|st| {
            st.provider_overrides.remove(&id);
            st.deleted_builtin_providers.retain(|d| d != &id);
        })
        .map_err(|e| err_resp(StatusCode::INTERNAL_SERVER_ERROR, e.to_string()))?;
    Ok(Json(state.hub.rescan_providers().await))
}

async fn api_delete_provider(
    headers: HeaderMap,
    AxumPath(id): AxumPath<String>,
    State(state): State<Arc<AppServerState>>,
) -> Result<Json<Vec<AgentProvider>>, (StatusCode, Json<Value>)> {
    check_auth(&state, &headers)?;
    let is_builtin = builtin_providers().iter().any(|b| b.id == id);
    state
        .hub
        .store
        .mutate_state(|st| {
            st.provider_overrides.remove(&id);
            if is_builtin && !st.deleted_builtin_providers.contains(&id) {
                st.deleted_builtin_providers.push(id.clone());
            }
        })
        .map_err(|e| err_resp(StatusCode::INTERNAL_SERVER_ERROR, e.to_string()))?;
    Ok(Json(state.hub.rescan_providers().await))
}

// ─── Personas, Workflows Templates, Snippets ─────────────────────────────────

async fn api_save_persona(
    headers: HeaderMap,
    State(state): State<Arc<AppServerState>>,
    Json(mut persona): Json<Persona>,
) -> Result<Json<Vec<Persona>>, (StatusCode, Json<Value>)> {
    check_auth(&state, &headers)?;
    if persona.id.trim().is_empty() {
        persona.id = format!("persona-{}", &uuid::Uuid::new_v4().to_string()[..8]);
    }
    let list = state
        .hub
        .store
        .mutate_state(|st| {
            if let Some(ex) = st.personas.iter_mut().find(|x| x.id == persona.id) {
                *ex = persona;
            } else {
                st.personas.push(persona);
            }
            st.personas.clone()
        })
        .map_err(|e| err_resp(StatusCode::INTERNAL_SERVER_ERROR, e.to_string()))?;
    Ok(Json(list))
}

async fn api_delete_persona(
    headers: HeaderMap,
    AxumPath(id): AxumPath<String>,
    State(state): State<Arc<AppServerState>>,
) -> Result<Json<Vec<Persona>>, (StatusCode, Json<Value>)> {
    check_auth(&state, &headers)?;
    let list = state
        .hub
        .store
        .mutate_state(|st| {
            st.personas.retain(|x| x.id != id);
            st.personas.clone()
        })
        .map_err(|e| err_resp(StatusCode::INTERNAL_SERVER_ERROR, e.to_string()))?;
    Ok(Json(list))
}

async fn api_save_workflow_template(
    headers: HeaderMap,
    State(state): State<Arc<AppServerState>>,
    Json(mut tpl): Json<WorkflowTemplate>,
) -> Result<Json<Vec<WorkflowTemplate>>, (StatusCode, Json<Value>)> {
    check_auth(&state, &headers)?;
    if tpl.id.trim().is_empty() {
        tpl.id = format!("wf-tpl-{}", &uuid::Uuid::new_v4().to_string()[..8]);
    }
    let list = state
        .hub
        .store
        .mutate_state(|st| {
            if let Some(ex) = st.workflows.iter_mut().find(|x| x.id == tpl.id) {
                *ex = tpl;
            } else {
                st.workflows.push(tpl);
            }
            st.workflows.clone()
        })
        .map_err(|e| err_resp(StatusCode::INTERNAL_SERVER_ERROR, e.to_string()))?;
    Ok(Json(list))
}

async fn api_delete_workflow_template(
    headers: HeaderMap,
    AxumPath(id): AxumPath<String>,
    State(state): State<Arc<AppServerState>>,
) -> Result<Json<Vec<WorkflowTemplate>>, (StatusCode, Json<Value>)> {
    check_auth(&state, &headers)?;
    let list = state
        .hub
        .store
        .mutate_state(|st| {
            st.workflows.retain(|x| x.id != id);
            st.workflows.clone()
        })
        .map_err(|e| err_resp(StatusCode::INTERNAL_SERVER_ERROR, e.to_string()))?;
    Ok(Json(list))
}

async fn api_save_snippet(
    headers: HeaderMap,
    State(state): State<Arc<AppServerState>>,
    Json(mut sn): Json<PromptSnippet>,
) -> Result<Json<Vec<PromptSnippet>>, (StatusCode, Json<Value>)> {
    check_auth(&state, &headers)?;
    if sn.id.trim().is_empty() {
        sn.id = format!("sn-{}", &uuid::Uuid::new_v4().to_string()[..8]);
    }
    let list = state
        .hub
        .store
        .mutate_state(|st| {
            if let Some(ex) = st.prompt_snippets.iter_mut().find(|x| x.id == sn.id) {
                *ex = sn;
            } else {
                st.prompt_snippets.push(sn);
            }
            st.prompt_snippets.clone()
        })
        .map_err(|e| err_resp(StatusCode::INTERNAL_SERVER_ERROR, e.to_string()))?;
    Ok(Json(list))
}

async fn api_delete_snippet(
    headers: HeaderMap,
    AxumPath(id): AxumPath<String>,
    State(state): State<Arc<AppServerState>>,
) -> Result<Json<Vec<PromptSnippet>>, (StatusCode, Json<Value>)> {
    check_auth(&state, &headers)?;
    let list = state
        .hub
        .store
        .mutate_state(|st| {
            st.prompt_snippets.retain(|x| x.id != id);
            st.prompt_snippets.clone()
        })
        .map_err(|e| err_resp(StatusCode::INTERNAL_SERVER_ERROR, e.to_string()))?;
    Ok(Json(list))
}

// ─── Customizable Board ──────────────────────────────────────────────────────

async fn api_save_board_columns(
    headers: HeaderMap,
    State(state): State<Arc<AppServerState>>,
    Json(columns): Json<Vec<BoardColumn>>,
) -> Result<Json<Vec<BoardColumn>>, (StatusCode, Json<Value>)> {
    check_auth(&state, &headers)?;
    if columns.is_empty() {
        return Err(err_resp(StatusCode::BAD_REQUEST, "看板至少保留一个列"));
    }
    let (cols, cards) = state
        .hub
        .store
        .mutate_state(|st| {
            st.board_columns = columns;
            (st.board_columns.clone(), st.board_cards.clone())
        })
        .map_err(|e| err_resp(StatusCode::INTERNAL_SERVER_ERROR, e.to_string()))?;
    state.hub.emit(StreamEvent::BoardUpdated {
        columns: cols.clone(),
        cards,
    });
    Ok(Json(cols))
}

async fn api_save_board_card(
    headers: HeaderMap,
    State(state): State<Arc<AppServerState>>,
    Json(mut card): Json<BoardCard>,
) -> Result<Json<Vec<BoardCard>>, (StatusCode, Json<Value>)> {
    check_auth(&state, &headers)?;
    let now = Utc::now();
    if card.id.trim().is_empty() {
        card.id = format!("card-{}", &uuid::Uuid::new_v4().to_string()[..10]);
        card.created_at = now;
    }
    card.updated_at = now;
    let (cols, cards) = state
        .hub
        .store
        .mutate_state(|st| {
            if card.column_id.is_empty() {
                card.column_id = st
                    .board_columns
                    .first()
                    .map(|c| c.id.clone())
                    .unwrap_or_else(|| "backlog".into());
            }
            if let Some(ex) = st.board_cards.iter_mut().find(|c| c.id == card.id) {
                *ex = card;
            } else {
                st.board_cards.insert(0, card);
            }
            (st.board_columns.clone(), st.board_cards.clone())
        })
        .map_err(|e| err_resp(StatusCode::INTERNAL_SERVER_ERROR, e.to_string()))?;
    state.hub.emit(StreamEvent::BoardUpdated {
        columns: cols,
        cards: cards.clone(),
    });
    Ok(Json(cards))
}

async fn api_delete_board_card(
    headers: HeaderMap,
    AxumPath(id): AxumPath<String>,
    State(state): State<Arc<AppServerState>>,
) -> Result<Json<Vec<BoardCard>>, (StatusCode, Json<Value>)> {
    check_auth(&state, &headers)?;
    let (cols, cards) = state
        .hub
        .store
        .mutate_state(|st| {
            st.board_cards.retain(|c| c.id != id);
            (st.board_columns.clone(), st.board_cards.clone())
        })
        .map_err(|e| err_resp(StatusCode::INTERNAL_SERVER_ERROR, e.to_string()))?;
    state.hub.emit(StreamEvent::BoardUpdated {
        columns: cols,
        cards: cards.clone(),
    });
    Ok(Json(cards))
}

#[derive(Deserialize)]
#[serde(rename_all = "camelCase")]
struct MoveCardPayload {
    column_id: String,
}

async fn api_move_board_card(
    headers: HeaderMap,
    AxumPath(id): AxumPath<String>,
    State(state): State<Arc<AppServerState>>,
    Json(body): Json<MoveCardPayload>,
) -> Result<Json<Vec<BoardCard>>, (StatusCode, Json<Value>)> {
    check_auth(&state, &headers)?;
    let (cols, cards) = state
        .hub
        .store
        .mutate_state(|st| {
            if let Some(c) = st.board_cards.iter_mut().find(|c| c.id == id) {
                c.column_id = body.column_id;
                c.updated_at = Utc::now();
            }
            (st.board_columns.clone(), st.board_cards.clone())
        })
        .map_err(|e| err_resp(StatusCode::INTERNAL_SERVER_ERROR, e.to_string()))?;
    state.hub.emit(StreamEvent::BoardUpdated {
        columns: cols,
        cards: cards.clone(),
    });
    Ok(Json(cards))
}

async fn api_launch_board_card(
    headers: HeaderMap,
    AxumPath(id): AxumPath<String>,
    State(state): State<Arc<AppServerState>>,
) -> Result<Json<Value>, (StatusCode, Json<Value>)> {
    check_auth(&state, &headers)?;
    let snap = state.hub.store.state_snapshot();
    let card = snap
        .board_cards
        .iter()
        .find(|c| c.id == id)
        .cloned()
        .ok_or_else(|| err_resp(StatusCode::NOT_FOUND, "看板卡片不存在"))?;
    let proj = snap
        .projects
        .iter()
        .find(|p| p.id == card.project_id)
        .or_else(|| snap.projects.iter().find(|p| p.id == snap.active_project_id))
        .or_else(|| snap.projects.first())
        .cloned()
        .ok_or_else(|| err_resp(StatusCode::BAD_REQUEST, "请先添加一个本地项目目录"))?;
    let prompt = if card.description.trim().is_empty() {
        card.title.clone()
    } else {
        format!("{}\n\n{}", card.title, card.description)
    };

    match card.launch_mode.as_str() {
        "workflow" => {
            let tpl_id = if card.workflow_template_id.is_empty() {
                snap.workflows
                    .first()
                    .map(|w| w.id.clone())
                    .unwrap_or_default()
            } else {
                card.workflow_template_id.clone()
            };
            let (run, _) = workflow::start_workflow(
                &state.hub,
                workflow::StartWorkflowInput {
                    template_id: tpl_id,
                    project_id: proj.id,
                    cwd: proj.path,
                    goal: prompt,
                    attached_files: vec![],
                    use_worktree: card.use_worktree,
                    board_card_id: card.id.clone(),
                },
            )
            .map_err(|e| err_resp(StatusCode::BAD_REQUEST, e.to_string()))?;
            link_card_run(&state, &card.id, "workflow", &run.id);
            Ok(Json(json!({"kind": "workflow", "id": run.id, "run": run})))
        }
        _ => {
            let pid = if card.persona_id.is_empty() {
                snap.personas
                    .first()
                    .map(|p| p.id.clone())
                    .unwrap_or_default()
            } else {
                card.persona_id.clone()
            };
            let s = session::create_session(
                &state.hub,
                session::CreateSessionInput {
                    title: card.title,
                    project_id: proj.id,
                    cwd: proj.path,
                    use_worktree: card.use_worktree,
                    board_card_id: card.id.clone(),
                    pinned_files: vec![],
                    include_project_spec: snap.settings.include_agents_md_by_default,
                    persona_id: pid.clone(),
                },
            )
            .map_err(|e| err_resp(StatusCode::BAD_REQUEST, e.to_string()))?;
            let (updated, _) = session::send_turn(
                &state.hub,
                &s.id,
                session::SendTurnInput {
                    prompt,
                    persona_id: pid,
                    model: String::new(),
                    effort: String::new(),
                    permission_mode: String::new(),
                    enable_plugins: true,
                    attached_files: vec![],
                },
            )
            .map_err(|e| err_resp(StatusCode::BAD_REQUEST, e.to_string()))?;
            link_card_run(&state, &card.id, "session", &updated.id);
            Ok(Json(json!({"kind": "session", "id": updated.id, "session": updated})))
        }
    }
}

fn link_card_run(state: &Arc<AppServerState>, card_id: &str, kind: &str, run_id: &str) {
    let _ = state.hub.store.mutate_state(|st| {
        if let Some(c) = st.board_cards.iter_mut().find(|x| x.id == card_id) {
            c.linked_run_kind = kind.to_string();
            c.linked_run_id = run_id.to_string();
            c.updated_at = Utc::now();
        }
    });
}

// ─── Long-Chain Sessions ─────────────────────────────────────────────────────

async fn api_create_session(
    headers: HeaderMap,
    State(state): State<Arc<AppServerState>>,
    Json(input): Json<session::CreateSessionInput>,
) -> Result<Json<Session>, (StatusCode, Json<Value>)> {
    check_auth(&state, &headers)?;
    let s = session::create_session(&state.hub, input)
        .map_err(|e| err_resp(StatusCode::BAD_REQUEST, e.to_string()))?;
    Ok(Json(s))
}

async fn api_get_session(
    headers: HeaderMap,
    AxumPath(id): AxumPath<String>,
    State(state): State<Arc<AppServerState>>,
) -> Result<Json<Session>, (StatusCode, Json<Value>)> {
    check_auth(&state, &headers)?;
    let s = state
        .hub
        .store
        .load_session(&id)
        .map_err(|e| err_resp(StatusCode::NOT_FOUND, e.to_string()))?;
    Ok(Json(s))
}

#[derive(Deserialize)]
#[serde(rename_all = "camelCase")]
struct PatchSessionPayload {
    title: Option<String>,
    pinned_files: Option<Vec<String>>,
    include_project_spec: Option<bool>,
    active_persona_id: Option<String>,
}

async fn api_update_session(
    headers: HeaderMap,
    AxumPath(id): AxumPath<String>,
    State(state): State<Arc<AppServerState>>,
    Json(patch): Json<PatchSessionPayload>,
) -> Result<Json<Session>, (StatusCode, Json<Value>)> {
    check_auth(&state, &headers)?;
    let mut s = state
        .hub
        .store
        .load_session(&id)
        .map_err(|e| err_resp(StatusCode::NOT_FOUND, e.to_string()))?;
    if let Some(t) = patch.title
        && !t.trim().is_empty() {
            s.title = t.trim().to_string();
        }
    if let Some(pf) = patch.pinned_files {
        s.pinned_files = pf;
    }
    if let Some(inc) = patch.include_project_spec {
        s.include_project_spec = inc;
    }
    if let Some(pid) = patch.active_persona_id {
        s.active_persona_id = pid;
    }
    s.updated_at = Utc::now();
    state
        .hub
        .store
        .save_session(&s)
        .map_err(|e| err_resp(StatusCode::INTERNAL_SERVER_ERROR, e.to_string()))?;
    state
        .hub
        .emit(StreamEvent::SessionUpdated { session: s.clone() });
    Ok(Json(s))
}

async fn api_delete_session(
    headers: HeaderMap,
    AxumPath(id): AxumPath<String>,
    State(state): State<Arc<AppServerState>>,
) -> Result<Json<Value>, (StatusCode, Json<Value>)> {
    check_auth(&state, &headers)?;
    state.hub.cancel_run(&id);
    state
        .hub
        .store
        .delete_session(&id)
        .map_err(|e| err_resp(StatusCode::INTERNAL_SERVER_ERROR, e.to_string()))?;
    Ok(Json(json!({"ok": true})))
}

async fn api_send_session_turn(
    headers: HeaderMap,
    AxumPath(id): AxumPath<String>,
    State(state): State<Arc<AppServerState>>,
    Json(input): Json<session::SendTurnInput>,
) -> Result<Json<Session>, (StatusCode, Json<Value>)> {
    check_auth(&state, &headers)?;
    let (s, _) = session::send_turn(&state.hub, &id, input)
        .map_err(|e| err_resp(StatusCode::BAD_REQUEST, e.to_string()))?;
    Ok(Json(s))
}

#[derive(Deserialize)]
#[serde(rename_all = "camelCase")]
struct RetryTurnPayload {
    #[serde(default)]
    persona_id: Option<String>,
    #[serde(default)]
    model: Option<String>,
    #[serde(default)]
    effort: Option<String>,
    #[serde(default)]
    permission_mode: Option<String>,
}

async fn api_retry_session_turn(
    headers: HeaderMap,
    AxumPath(id): AxumPath<String>,
    State(state): State<Arc<AppServerState>>,
    Json(body): Json<RetryTurnPayload>,
) -> Result<Json<Session>, (StatusCode, Json<Value>)> {
    check_auth(&state, &headers)?;
    let (s, _) = session::retry_last_turn(
        &state.hub,
        &id,
        body.persona_id,
        body.model,
        body.effort,
        body.permission_mode,
    )
    .map_err(|e| err_resp(StatusCode::BAD_REQUEST, e.to_string()))?;
    Ok(Json(s))
}

#[derive(Deserialize)]
#[serde(rename_all = "camelCase")]
struct ForkPayload {
    turn_index: usize,
}

async fn api_fork_session(
    headers: HeaderMap,
    AxumPath(id): AxumPath<String>,
    State(state): State<Arc<AppServerState>>,
    Json(body): Json<ForkPayload>,
) -> Result<Json<Session>, (StatusCode, Json<Value>)> {
    check_auth(&state, &headers)?;
    let forked = session::fork_session(&state.hub, &id, body.turn_index)
        .map_err(|e| err_resp(StatusCode::BAD_REQUEST, e.to_string()))?;
    Ok(Json(forked))
}

#[derive(Deserialize)]
#[serde(rename_all = "camelCase")]
struct CompactPayload {
    #[serde(default)]
    persona_id: Option<String>,
}

async fn api_compact_session(
    headers: HeaderMap,
    AxumPath(id): AxumPath<String>,
    State(state): State<Arc<AppServerState>>,
    Json(body): Json<CompactPayload>,
) -> Result<Json<Session>, (StatusCode, Json<Value>)> {
    check_auth(&state, &headers)?;
    let s = session::compact_session(&state.hub, &id, body.persona_id.as_deref())
        .await
        .map_err(|e| err_resp(StatusCode::BAD_REQUEST, e.to_string()))?;
    Ok(Json(s))
}

async fn api_export_session(
    headers: HeaderMap,
    AxumPath(id): AxumPath<String>,
    State(state): State<Arc<AppServerState>>,
) -> Result<Json<Value>, (StatusCode, Json<Value>)> {
    check_auth(&state, &headers)?;
    let s = state
        .hub
        .store
        .load_session(&id)
        .map_err(|e| err_resp(StatusCode::NOT_FOUND, e.to_string()))?;
    Ok(Json(json!({"markdown": session::export_session_markdown(&s)})))
}

async fn api_cancel_run(
    headers: HeaderMap,
    AxumPath(id): AxumPath<String>,
    State(state): State<Arc<AppServerState>>,
) -> Result<Json<Value>, (StatusCode, Json<Value>)> {
    check_auth(&state, &headers)?;
    let cancelled = state.hub.cancel_run(&id);
    Ok(Json(json!({"cancelled": cancelled})))
}

// ─── Dynamic Workflows ───────────────────────────────────────────────────────

async fn api_start_workflow(
    headers: HeaderMap,
    State(state): State<Arc<AppServerState>>,
    Json(input): Json<workflow::StartWorkflowInput>,
) -> Result<Json<WorkflowRun>, (StatusCode, Json<Value>)> {
    check_auth(&state, &headers)?;
    let (run, _) = workflow::start_workflow(&state.hub, input)
        .map_err(|e| err_resp(StatusCode::BAD_REQUEST, e.to_string()))?;
    Ok(Json(run))
}

async fn api_get_workflow_run(
    headers: HeaderMap,
    AxumPath(id): AxumPath<String>,
    State(state): State<Arc<AppServerState>>,
) -> Result<Json<WorkflowRun>, (StatusCode, Json<Value>)> {
    check_auth(&state, &headers)?;
    let run = state
        .hub
        .store
        .load_workflow_run(&id)
        .map_err(|e| err_resp(StatusCode::NOT_FOUND, e.to_string()))?;
    Ok(Json(run))
}

async fn api_delete_workflow_run(
    headers: HeaderMap,
    AxumPath(id): AxumPath<String>,
    State(state): State<Arc<AppServerState>>,
) -> Result<Json<Value>, (StatusCode, Json<Value>)> {
    check_auth(&state, &headers)?;
    state.hub.cancel_run(&id);
    state
        .hub
        .store
        .delete_workflow_run(&id)
        .map_err(|e| err_resp(StatusCode::INTERNAL_SERVER_ERROR, e.to_string()))?;
    Ok(Json(json!({"ok": true})))
}

#[derive(Deserialize)]
struct GatePayload {
    action: String,
    #[serde(default)]
    note: String,
}

async fn api_resolve_gate(
    headers: HeaderMap,
    AxumPath(id): AxumPath<String>,
    State(state): State<Arc<AppServerState>>,
    Json(body): Json<GatePayload>,
) -> Result<Json<Value>, (StatusCode, Json<Value>)> {
    check_auth(&state, &headers)?;
    let ok = state.hub.resolve_gate(
        &id,
        GateDecision {
            action: body.action,
            note: body.note,
        },
    );
    Ok(Json(json!({"resolved": ok})))
}

// ─── Wish Studio APIs & Live Deliverable Preview Server ──────────────────────

#[derive(Deserialize, Default)]
#[serde(rename_all = "camelCase")]
struct TeamPreviewPayload {
    #[serde(default)]
    role_overrides: HashMap<String, String>,
    #[serde(default)]
    preset: String,
}

async fn api_wish_team_preview(
    headers: HeaderMap,
    State(state): State<Arc<AppServerState>>,
    Json(body): Json<TeamPreviewPayload>,
) -> Result<Json<Vec<WishTeamMember>>, (StatusCode, Json<Value>)> {
    check_auth(&state, &headers)?;
    let preset = if body.preset.trim().is_empty() {
        "standard"
    } else {
        body.preset.trim()
    };
    Ok(Json(wish::preview_auto_team(
        &state.hub,
        &body.role_overrides,
        preset,
    )))
}

#[derive(Deserialize, Default)]
#[serde(rename_all = "camelCase")]
struct WorkflowPresetPayload {
    #[serde(default)]
    preset: String,
    #[serde(default)]
    team: Vec<WishTeamMember>,
    #[serde(default)]
    autopilot: Option<bool>,
    #[serde(default)]
    max_heal_rounds: Option<usize>,
}

async fn api_wish_workflow_preset(
    headers: HeaderMap,
    State(state): State<Arc<AppServerState>>,
    Json(body): Json<WorkflowPresetPayload>,
) -> Result<Json<Vec<WishWorkflowNode>>, (StatusCode, Json<Value>)> {
    check_auth(&state, &headers)?;
    let preset = if body.preset.trim().is_empty() {
        "standard"
    } else {
        body.preset.trim()
    };
    let team = if body.team.is_empty() {
        wish::preview_auto_team(&state.hub, &HashMap::new(), "standard")
    } else {
        body.team
    };
    Ok(Json(wish::default_workflow_nodes(
        preset,
        &team,
        body.autopilot.unwrap_or(true),
        body.max_heal_rounds.unwrap_or(2),
    )))
}

async fn api_list_wish_workflows(
    headers: HeaderMap,
    State(state): State<Arc<AppServerState>>,
) -> Result<Json<Vec<SavedWishWorkflow>>, (StatusCode, Json<Value>)> {
    check_auth(&state, &headers)?;
    Ok(Json(state.hub.store.state_snapshot().wish_workflows))
}

async fn api_save_wish_workflow(
    headers: HeaderMap,
    State(state): State<Arc<AppServerState>>,
    Json(mut wf): Json<SavedWishWorkflow>,
) -> Result<Json<SavedWishWorkflow>, (StatusCode, Json<Value>)> {
    check_auth(&state, &headers)?;
    if wf.name.trim().is_empty() {
        return Err(err_resp(StatusCode::BAD_REQUEST, "工作流名称不能为空"));
    }
    if wf.id.trim().is_empty() {
        wf.id = format!("uwf-{}", &uuid::Uuid::new_v4().to_string()[..8]);
    }
    wf.builtin = false;
    wf.updated_at = Some(Utc::now());
    let saved = wf.clone();
    state
        .hub
        .store
        .mutate_state(|st| {
            if let Some(slot) = st.wish_workflows.iter_mut().find(|w| w.id == saved.id) {
                *slot = saved.clone();
            } else {
                st.wish_workflows.insert(0, saved.clone());
            }
        })
        .map_err(|e| err_resp(StatusCode::INTERNAL_SERVER_ERROR, e.to_string()))?;
    Ok(Json(saved))
}

async fn api_delete_wish_workflow(
    headers: HeaderMap,
    AxumPath(id): AxumPath<String>,
    State(state): State<Arc<AppServerState>>,
) -> Result<Json<Value>, (StatusCode, Json<Value>)> {
    check_auth(&state, &headers)?;
    state
        .hub
        .store
        .mutate_state(|st| {
            st.wish_workflows.retain(|w| w.id != id);
        })
        .map_err(|e| err_resp(StatusCode::INTERNAL_SERVER_ERROR, e.to_string()))?;
    Ok(Json(json!({"ok": true})))
}

async fn api_list_teams(
    headers: HeaderMap,
    State(state): State<Arc<AppServerState>>,
) -> Result<Json<Vec<SavedTeam>>, (StatusCode, Json<Value>)> {
    check_auth(&state, &headers)?;
    let mut teams = state.hub.store.state_snapshot().saved_teams;
    if teams.is_empty() {
        teams = wish::default_saved_teams(&state.hub);
    }
    Ok(Json(teams))
}

async fn api_save_team(
    headers: HeaderMap,
    State(state): State<Arc<AppServerState>>,
    Json(mut team): Json<SavedTeam>,
) -> Result<Json<SavedTeam>, (StatusCode, Json<Value>)> {
    check_auth(&state, &headers)?;
    if team.name.trim().is_empty() {
        return Err(err_resp(StatusCode::BAD_REQUEST, "团队名称不能为空"));
    }
    if team.members.is_empty() {
        return Err(err_resp(StatusCode::BAD_REQUEST, "团队至少需要 1 名成员"));
    }
    if team.id.trim().is_empty() {
        team.id = format!("team-{}", &uuid::Uuid::new_v4().to_string()[..8]);
    }
    // Guarantee exactly 1 Leader inside every saved team
    let leader_idx = team
        .members
        .iter()
        .position(|m| m.is_leader)
        .unwrap_or(0);
    for (i, m) in team.members.iter_mut().enumerate() {
        m.is_leader = i == leader_idx;
    }
    team.builtin = false;
    team.updated_at = Some(Utc::now());
    let saved = team.clone();
    state
        .hub
        .store
        .mutate_state(|st| {
            if let Some(slot) = st.saved_teams.iter_mut().find(|t| t.id == saved.id) {
                *slot = saved.clone();
            } else {
                st.saved_teams.push(saved.clone());
            }
        })
        .map_err(|e| err_resp(StatusCode::INTERNAL_SERVER_ERROR, e.to_string()))?;
    Ok(Json(saved))
}

async fn api_delete_team(
    headers: HeaderMap,
    AxumPath(id): AxumPath<String>,
    State(state): State<Arc<AppServerState>>,
) -> Result<Json<Value>, (StatusCode, Json<Value>)> {
    check_auth(&state, &headers)?;
    state
        .hub
        .store
        .mutate_state(|st| {
            st.saved_teams.retain(|t| t.id != id);
        })
        .map_err(|e| err_resp(StatusCode::INTERNAL_SERVER_ERROR, e.to_string()))?;
    Ok(Json(json!({"ok": true})))
}

#[derive(Deserialize)]
#[serde(rename_all = "camelCase")]
struct UpdateModulePromptPayload {
    worker_prompt: String,
}

async fn api_update_wish_module_prompt(
    headers: HeaderMap,
    AxumPath((id, module_id)): AxumPath<(String, String)>,
    State(state): State<Arc<AppServerState>>,
    Json(body): Json<UpdateModulePromptPayload>,
) -> Result<Json<WishRun>, (StatusCode, Json<Value>)> {
    check_auth(&state, &headers)?;
    let updated =
        wish::update_wish_module_prompt(&state.hub, &id, &module_id, &body.worker_prompt)
            .map_err(|e| err_resp(StatusCode::BAD_REQUEST, e.to_string()))?;
    Ok(Json(updated))
}

async fn api_retry_wish(
    headers: HeaderMap,
    AxumPath(id): AxumPath<String>,
    State(state): State<Arc<AppServerState>>,
) -> Result<Json<WishRun>, (StatusCode, Json<Value>)> {
    check_auth(&state, &headers)?;
    let (run, handle) = wish::retry_wish(&state.hub, &id)
        .map_err(|e| err_resp(StatusCode::BAD_REQUEST, e.to_string()))?;
    std::mem::drop(handle);
    Ok(Json(run))
}

#[derive(Deserialize)]
struct UpdateWishTeamPayload {
    team: Vec<WishTeamMember>,
}

async fn api_update_wish_team(
    headers: HeaderMap,
    AxumPath(id): AxumPath<String>,
    State(state): State<Arc<AppServerState>>,
    Json(body): Json<UpdateWishTeamPayload>,
) -> Result<Json<WishRun>, (StatusCode, Json<Value>)> {
    check_auth(&state, &headers)?;
    let updated = wish::update_wish_team(&state.hub, &id, body.team)
        .map_err(|e| err_resp(StatusCode::BAD_REQUEST, e.to_string()))?;
    Ok(Json(updated))
}

async fn api_wish_pick_dir(
    headers: HeaderMap,
    State(state): State<Arc<AppServerState>>,
) -> Result<Json<Value>, (StatusCode, Json<Value>)> {
    check_auth(&state, &headers)?;
    let picked = tokio::task::spawn_blocking(|| {
        rfd::FileDialog::new()
            .set_title("选择许愿成品存放目录")
            .pick_folder()
    })
    .await
    .map_err(|e| err_resp(StatusCode::INTERNAL_SERVER_ERROR, e.to_string()))?;
    if let Some(folder) = picked {
        Ok(Json(json!({
            "cancelled": false,
            "path": folder.to_string_lossy().to_string()
        })))
    } else {
        Ok(Json(json!({"cancelled": true})))
    }
}

async fn api_start_wish(
    headers: HeaderMap,
    State(state): State<Arc<AppServerState>>,
    Json(input): Json<wish::StartWishInput>,
) -> Result<Json<WishRun>, (StatusCode, Json<Value>)> {
    check_auth(&state, &headers)?;
    let (run, handle) = wish::start_wish(&state.hub, input)
        .map_err(|e| err_resp(StatusCode::BAD_REQUEST, e.to_string()))?;
    std::mem::drop(handle);
    Ok(Json(run))
}

async fn api_get_wish(
    headers: HeaderMap,
    AxumPath(id): AxumPath<String>,
    State(state): State<Arc<AppServerState>>,
) -> Result<Json<WishRun>, (StatusCode, Json<Value>)> {
    check_auth(&state, &headers)?;
    let mut run = state
        .hub
        .store
        .load_wish_run(&id)
        .map_err(|e| err_resp(StatusCode::NOT_FOUND, e.to_string()))?;
    run.deliverable_files = wish::scan_deliverable_files(&run.project_dir);
    Ok(Json(run))
}

#[derive(Deserialize)]
#[serde(rename_all = "camelCase")]
struct ReassignModulePayload {
    owner_role: String,
}

async fn api_reassign_wish_module(
    headers: HeaderMap,
    AxumPath((id, module_id)): AxumPath<(String, String)>,
    State(state): State<Arc<AppServerState>>,
    Json(body): Json<ReassignModulePayload>,
) -> Result<Json<WishRun>, (StatusCode, Json<Value>)> {
    check_auth(&state, &headers)?;
    let updated = wish::reassign_wish_module(&state.hub, &id, &module_id, &body.owner_role)
        .map_err(|e| err_resp(StatusCode::BAD_REQUEST, e.to_string()))?;
    Ok(Json(updated))
}

async fn api_delete_wish(
    headers: HeaderMap,
    AxumPath(id): AxumPath<String>,
    State(state): State<Arc<AppServerState>>,
) -> Result<Json<Value>, (StatusCode, Json<Value>)> {
    check_auth(&state, &headers)?;
    state.hub.cancel_run(&id);
    state
        .hub
        .store
        .delete_wish_run(&id)
        .map_err(|e| err_resp(StatusCode::INTERNAL_SERVER_ERROR, e.to_string()))?;
    Ok(Json(json!({"ok": true})))
}

#[derive(Deserialize)]
struct BossNotePayload {
    note: String,
}

async fn api_wish_boss_note(
    headers: HeaderMap,
    AxumPath(id): AxumPath<String>,
    State(state): State<Arc<AppServerState>>,
    Json(body): Json<BossNotePayload>,
) -> Result<Json<WishRun>, (StatusCode, Json<Value>)> {
    check_auth(&state, &headers)?;
    let updated = wish::add_boss_note(&state.hub, &id, &body.note)
        .map_err(|e| err_resp(StatusCode::BAD_REQUEST, e.to_string()))?;
    Ok(Json(updated))
}

async fn api_wish_approve(
    headers: HeaderMap,
    AxumPath(id): AxumPath<String>,
    State(state): State<Arc<AppServerState>>,
    Json(body): Json<GatePayload>,
) -> Result<Json<Value>, (StatusCode, Json<Value>)> {
    check_auth(&state, &headers)?;
    let resolved = state.hub.resolve_gate(
        &id,
        GateDecision {
            action: body.action,
            note: body.note,
        },
    );
    Ok(Json(json!({"resolved": resolved})))
}

async fn api_iterate_wish(
    headers: HeaderMap,
    AxumPath(id): AxumPath<String>,
    State(state): State<Arc<AppServerState>>,
    Json(input): Json<wish::IterateWishInput>,
) -> Result<Json<WishRun>, (StatusCode, Json<Value>)> {
    check_auth(&state, &headers)?;
    let (run, handle) = wish::iterate_wish(&state.hub, &id, input)
        .map_err(|e| err_resp(StatusCode::BAD_REQUEST, e.to_string()))?;
    std::mem::drop(handle);
    Ok(Json(run))
}

#[derive(Deserialize)]
struct ReadFileQuery {
    path: String,
}

async fn api_wish_read_file(
    headers: HeaderMap,
    AxumPath(id): AxumPath<String>,
    Query(q): Query<ReadFileQuery>,
    State(state): State<Arc<AppServerState>>,
) -> Result<Json<Value>, (StatusCode, Json<Value>)> {
    check_auth(&state, &headers)?;
    let run = state
        .hub
        .store
        .load_wish_run(&id)
        .map_err(|e| err_resp(StatusCode::NOT_FOUND, e.to_string()))?;
    let full = wish::safe_wish_path(Path::new(&run.project_dir), &q.path)
        .ok_or_else(|| err_resp(StatusCode::BAD_REQUEST, "非法文件路径"))?;
    let bytes = std::fs::read(&full)
        .map_err(|e| err_resp(StatusCode::NOT_FOUND, format!("无法读取文件: {}", e)))?;
    let is_binary = bytes.iter().take(4096).any(|&b| b == 0);
    if is_binary {
        return Ok(Json(json!({
            "path": q.path,
            "binary": true,
            "sizeBytes": bytes.len(),
            "content": "（二进制文件，不支持文本预览）"
        })));
    }
    let content = String::from_utf8_lossy(&bytes).to_string();
    Ok(Json(json!({
        "path": q.path,
        "binary": false,
        "sizeBytes": bytes.len(),
        "content": content
    })))
}

async fn api_wish_launch(
    headers: HeaderMap,
    AxumPath(id): AxumPath<String>,
    State(state): State<Arc<AppServerState>>,
) -> Result<Json<Value>, (StatusCode, Json<Value>)> {
    check_auth(&state, &headers)?;
    let run = state
        .hub
        .store
        .load_wish_run(&id)
        .map_err(|e| err_resp(StatusCode::NOT_FOUND, e.to_string()))?;
    if !run.preview_entry.trim().is_empty() {
        let host = headers
            .get("host")
            .and_then(|v| v.to_str().ok())
            .unwrap_or("127.0.0.1");
        let url = format!("http://{}/preview/{}/{}", host, run.id, run.preview_entry);
        open::that(&url).map_err(|e| err_resp(StatusCode::BAD_REQUEST, e.to_string()))?;
        return Ok(Json(json!({"opened": url})));
    }
    open::that(&run.project_dir).map_err(|e| err_resp(StatusCode::BAD_REQUEST, e.to_string()))?;
    Ok(Json(json!({"opened": run.project_dir})))
}

// ─── Multi-AI Unlimited-Round Roundtable Consensus ───────────────────────────

#[derive(Deserialize, Default)]
#[serde(rename_all = "camelCase")]
struct DefaultParticipantsPayload {
    #[serde(default)]
    count: usize,
    #[serde(default)]
    preset: String,
}

async fn api_roundtable_default_participants(
    headers: HeaderMap,
    State(state): State<Arc<AppServerState>>,
    Json(body): Json<DefaultParticipantsPayload>,
) -> Result<Json<Vec<RoundtableParticipant>>, (StatusCode, Json<Value>)> {
    check_auth(&state, &headers)?;
    if !body.preset.trim().is_empty() {
        return Ok(Json(roundtable::preset_participants(&state.hub, body.preset.trim())));
    }
    let count = if body.count == 0 { 2 } else { body.count };
    Ok(Json(roundtable::default_participants(&state.hub, count)))
}

async fn api_start_roundtable(
    headers: HeaderMap,
    State(state): State<Arc<AppServerState>>,
    Json(input): Json<roundtable::StartRoundtableInput>,
) -> Result<Json<RoundtableRun>, (StatusCode, Json<Value>)> {
    check_auth(&state, &headers)?;
    let run = roundtable::start_roundtable(Arc::clone(&state.hub), input)
        .map_err(|e| err_resp(StatusCode::BAD_REQUEST, e.to_string()))?;
    Ok(Json(run))
}

async fn api_get_roundtable(
    headers: HeaderMap,
    AxumPath(id): AxumPath<String>,
    State(state): State<Arc<AppServerState>>,
) -> Result<Json<RoundtableRun>, (StatusCode, Json<Value>)> {
    check_auth(&state, &headers)?;
    let run = state
        .hub
        .store
        .load_roundtable(&id)
        .map_err(|e| err_resp(StatusCode::NOT_FOUND, e.to_string()))?;
    Ok(Json(run))
}

#[derive(Deserialize)]
struct InterjectPayload {
    message: String,
}

async fn api_interject_roundtable(
    headers: HeaderMap,
    AxumPath(id): AxumPath<String>,
    State(state): State<Arc<AppServerState>>,
    Json(body): Json<InterjectPayload>,
) -> Result<Json<RoundtableRun>, (StatusCode, Json<Value>)> {
    check_auth(&state, &headers)?;
    let run = roundtable::interject_roundtable(Arc::clone(&state.hub), &id, &body.message)
        .map_err(|e| err_resp(StatusCode::BAD_REQUEST, e.to_string()))?;
    Ok(Json(run))
}

async fn api_conclude_roundtable(
    headers: HeaderMap,
    AxumPath(id): AxumPath<String>,
    State(state): State<Arc<AppServerState>>,
) -> Result<Json<RoundtableRun>, (StatusCode, Json<Value>)> {
    check_auth(&state, &headers)?;
    let run = roundtable::conclude_roundtable(Arc::clone(&state.hub), &id)
        .map_err(|e| err_resp(StatusCode::BAD_REQUEST, e.to_string()))?;
    Ok(Json(run))
}

async fn api_cancel_roundtable(
    headers: HeaderMap,
    AxumPath(id): AxumPath<String>,
    State(state): State<Arc<AppServerState>>,
) -> Result<Json<Value>, (StatusCode, Json<Value>)> {
    check_auth(&state, &headers)?;
    let stopped = roundtable::cancel_roundtable(&state.hub, &id);
    Ok(Json(json!({ "stopped": stopped })))
}

async fn api_delete_roundtable(
    headers: HeaderMap,
    AxumPath(id): AxumPath<String>,
    State(state): State<Arc<AppServerState>>,
) -> Result<Json<Value>, (StatusCode, Json<Value>)> {
    check_auth(&state, &headers)?;
    roundtable::cancel_roundtable(&state.hub, &id);
    state
        .hub
        .store
        .delete_roundtable(&id)
        .map_err(|e| err_resp(StatusCode::INTERNAL_SERVER_ERROR, e.to_string()))?;
    Ok(Json(json!({ "deleted": id })))
}

#[derive(Deserialize, Default)]
struct PreviewQuery {
    #[serde(default)]
    design: Option<u8>,
}

const DESIGN_MODE_INSPECTOR_SCRIPT: &str = r#"
<script data-quorum-inspector="1">
(function(){
  if (window.__quorumInspectorLoaded) return;
  window.__quorumInspectorLoaded = true;
  let active = true;
  const box = document.createElement('div');
  box.style.cssText = 'position:fixed;z-index:2147483647;pointer-events:none;border:2px solid #0f766e;background:rgba(20,184,166,0.12);border-radius:4px;display:none;transition:all 60ms ease-out;';
  const tag = document.createElement('div');
  tag.style.cssText = 'position:fixed;z-index:2147483647;pointer-events:none;background:#111318;color:#fafafa;font:11px/1.3 ui-monospace,monospace;padding:2px 6px;border-radius:4px;display:none;white-space:nowrap;';
  document.documentElement.appendChild(box);
  document.documentElement.appendChild(tag);
  window.addEventListener('message', (ev) => {
    if (ev.data && ev.data.type === 'quorum-design-toggle') {
      active = Boolean(ev.data.active);
      if (!active) { box.style.display = 'none'; tag.style.display = 'none'; }
    }
  });
  function cssSelector(el) {
    if (!el || el.nodeType !== 1) return '';
    if (el.id) return '#' + el.id;
    const cls = (el.className && typeof el.className === 'string')
      ? el.className.trim().split(/\s+/).filter(Boolean).slice(0, 2).map(c => '.' + c).join('')
      : '';
    return el.tagName.toLowerCase() + cls;
  }
  document.addEventListener('mousemove', (e) => {
    if (!active) return;
    const el = document.elementFromPoint(e.clientX, e.clientY);
    if (!el || el === box || el === tag || el === document.documentElement || el === document.body) {
      box.style.display = 'none'; tag.style.display = 'none'; return;
    }
    const r = el.getBoundingClientRect();
    box.style.display = 'block';
    box.style.left = r.left + 'px'; box.style.top = r.top + 'px';
    box.style.width = r.width + 'px'; box.style.height = r.height + 'px';
    tag.style.display = 'block';
    tag.textContent = cssSelector(el) + ' (' + Math.round(r.width) + 'x' + Math.round(r.height) + ')';
    tag.style.left = Math.max(4, Math.min(window.innerWidth - 200, r.left)) + 'px';
    tag.style.top = (r.top > 24 ? r.top - 22 : r.bottom + 4) + 'px';
  }, true);
  document.addEventListener('click', (e) => {
    if (!active) return;
    const el = document.elementFromPoint(e.clientX, e.clientY);
    if (!el || el === box || el === tag) return;
    e.preventDefault(); e.stopPropagation();
    const r = el.getBoundingClientRect();
    const cs = getComputedStyle(el);
    window.parent.postMessage({
      type: 'quorum-design-pick',
      selector: cssSelector(el),
      tag: el.tagName.toLowerCase(),
      text: (el.innerText || '').trim().slice(0, 120),
      size: Math.round(r.width) + 'x' + Math.round(r.height),
      font: cs.fontSize + ' ' + cs.fontWeight,
      color: cs.color,
      bg: cs.backgroundColor,
      snippet: (el.outerHTML || '').slice(0, 360),
    }, '*');
  }, true);
})();
</script>
"#;

async fn preview_wish_index(
    AxumPath(wish_id): AxumPath<String>,
    Query(q): Query<PreviewQuery>,
    State(state): State<Arc<AppServerState>>,
) -> Response {
    let Ok(run) = state.hub.store.load_wish_run(&wish_id) else {
        return (StatusCode::NOT_FOUND, "Wish project not found").into_response();
    };
    let entry = if !run.preview_entry.trim().is_empty() {
        run.preview_entry
    } else {
        "index.html".to_string()
    };
    serve_static_preview_file(&run.project_dir, &entry, q.design == Some(1))
}

async fn preview_wish_asset(
    AxumPath((wish_id, file)): AxumPath<(String, String)>,
    Query(q): Query<PreviewQuery>,
    State(state): State<Arc<AppServerState>>,
) -> Response {
    let Ok(run) = state.hub.store.load_wish_run(&wish_id) else {
        return (StatusCode::NOT_FOUND, "Wish project not found").into_response();
    };
    serve_static_preview_file(&run.project_dir, &file, q.design == Some(1))
}

async fn preview_project_index(
    AxumPath(project_id): AxumPath<String>,
    Query(q): Query<PreviewQuery>,
    State(state): State<Arc<AppServerState>>,
) -> Response {
    let snap = state.hub.store.state_snapshot();
    let Some(proj) = snap.projects.iter().find(|p| p.id == project_id) else {
        return (StatusCode::NOT_FOUND, "Project not found").into_response();
    };
    for cand in ["index.html", "frontend/index.html", "public/index.html", "dist/index.html"] {
        if let Some(full) = wish::safe_wish_path(Path::new(&proj.path), cand)
            && full.is_file()
        {
            return serve_static_preview_file(&proj.path, cand, q.design == Some(1));
        }
    }
    (
        StatusCode::NOT_FOUND,
        "当前项目根目录未找到 index.html（可在预览栏输入 http://localhost:端口 直接预览开发服务）",
    )
        .into_response()
}

async fn preview_project_asset(
    AxumPath((project_id, file)): AxumPath<(String, String)>,
    Query(q): Query<PreviewQuery>,
    State(state): State<Arc<AppServerState>>,
) -> Response {
    let snap = state.hub.store.state_snapshot();
    let Some(proj) = snap.projects.iter().find(|p| p.id == project_id) else {
        return (StatusCode::NOT_FOUND, "Project not found").into_response();
    };
    let clean = file.trim_start_matches('/');
    for prefix in ["", "frontend/", "public/", "dist/"] {
        let rel = format!("{}{}", prefix, clean);
        if let Some(full) = wish::safe_wish_path(Path::new(&proj.path), &rel)
            && full.is_file()
        {
            return serve_static_preview_file(&proj.path, &rel, q.design == Some(1));
        }
    }
    (StatusCode::NOT_FOUND, "File not found").into_response()
}

fn serve_static_preview_file(project_dir: &str, rel_file: &str, inject_design: bool) -> Response {
    let Some(full) = wish::safe_wish_path(Path::new(project_dir), rel_file) else {
        return (StatusCode::BAD_REQUEST, "Invalid path").into_response();
    };
    let Ok(mut bytes) = std::fs::read(&full) else {
        return (StatusCode::NOT_FOUND, "File not found").into_response();
    };
    let mime = mime_guess::from_path(&full).first_or_octet_stream();
    if inject_design && mime.as_ref().starts_with("text/html") {
        let html = String::from_utf8_lossy(&bytes);
        let injected = if let Some(idx) = html.rfind("</body>") {
            format!("{}{}{}", &html[..idx], DESIGN_MODE_INSPECTOR_SCRIPT, &html[idx..])
        } else {
            format!("{}{}", html, DESIGN_MODE_INSPECTOR_SCRIPT)
        };
        bytes = injected.into_bytes();
    }
    (
        [
            (axum::http::header::CONTENT_TYPE, mime.as_ref()),
            (axum::http::header::CACHE_CONTROL, "no-store"),
        ],
        bytes,
    )
        .into_response()
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::store::Store;
    use tempfile::tempdir;

    #[tokio::test]
    async fn test_http_api_auth_bootstrap_session_and_custom_provider_e2e() {
        let dir = tempdir().unwrap();
        let store = Arc::new(Store::open_at(dir.path().to_path_buf()).unwrap());
        let hub = EngineHub::new_real(store);
        hub.set_providers_for_test(builtin_providers());

        let state = Arc::new(AppServerState {
            hub,
            auth_token: "secret-tok-123".into(),
            watcher_stop: Mutex::new(None),
        });

        let listener = tokio::net::TcpListener::bind("127.0.0.1:0").await.unwrap();
        let addr = listener.local_addr().unwrap();
        let app = build_router(state);
        let srv = tokio::spawn(async move {
            let _ = axum::serve(listener, app).await;
        });

        let client = reqwest::Client::new();
        let base = format!("http://127.0.0.1:{}", addr.port());

        // 1. Unauthorized rejected
        let r_unauth = client
            .get(format!("{}/api/bootstrap", base))
            .send()
            .await
            .unwrap();
        assert_eq!(r_unauth.status(), reqwest::StatusCode::UNAUTHORIZED);

        // 2. Authorized bootstrap returns full state
        let boot: BootstrapState = client
            .get(format!("{}/api/bootstrap", base))
            .header("X-AgentWeave-Token", "secret-tok-123")
            .send()
            .await
            .unwrap()
            .json()
            .await
            .unwrap();
        assert!(boot.providers.len() >= 20);
        assert!(boot.providers.iter().all(|p| p.id != "shell-runner" && p.protocol != ProviderProtocol::Shell));
        assert_eq!(boot.board_columns.len(), 4);
        assert!(boot.workflows.len() >= 3);

        // 2b. Default roundtable participants endpoint
        let rt_parts: Vec<RoundtableParticipant> = client
            .post(format!("{}/api/roundtables/default-participants", base))
            .header("X-AgentWeave-Token", "secret-tok-123")
            .json(&json!({ "count": 3 }))
            .send()
            .await
            .unwrap()
            .json()
            .await
            .unwrap();
        assert_eq!(rt_parts.len(), 3);

        // 3. Create & patch & export long-chain session over HTTP
        let created: Session = client
            .post(format!("{}/api/sessions", base))
            .header("X-AgentWeave-Token", "secret-tok-123")
            .json(&json!({
                "title": "端到端长链路测试",
                "cwd": dir.path().to_string_lossy().to_string(),
                "personaId": "persona-codex-engineer"
            }))
            .send()
            .await
            .unwrap()
            .json()
            .await
            .unwrap();
        assert_eq!(created.title, "端到端长链路测试");

        let patched: Session = client
            .patch(format!("{}/api/sessions/{}", base, created.id))
            .header("X-AgentWeave-Token", "secret-tok-123")
            .json(&json!({ "pinnedFiles": ["Cargo.toml"] }))
            .send()
            .await
            .unwrap()
            .json()
            .await
            .unwrap();
        assert_eq!(patched.pinned_files, vec!["Cargo.toml"]);

        let exported: Value = client
            .get(format!("{}/api/sessions/{}/export", base, created.id))
            .header("X-AgentWeave-Token", "secret-tok-123")
            .send()
            .await
            .unwrap()
            .json()
            .await
            .unwrap();
        assert!(exported["markdown"].as_str().unwrap().contains("端到端长链路测试"));

        // 4. Embedded frontend index.html served cleanly
        let index_resp = client.get(format!("{}/", base)).send().await.unwrap();
        assert_eq!(index_resp.status(), reqwest::StatusCode::OK);
        assert!(index_resp.text().await.unwrap().contains("Quorum"));

        // 5. Wish Studio auto-team preview (presets) + per-project config persistence + live deliverable /preview/ server
        let team: Vec<WishTeamMember> = client
            .post(format!("{}/api/wishes/team-preview", base))
            .header("X-AgentWeave-Token", "secret-tok-123")
            .json(&json!({}))
            .send()
            .await
            .unwrap()
            .json()
            .await
            .unwrap();
        assert_eq!(team.len(), 4);

        let team_min: Vec<WishTeamMember> = client
            .post(format!("{}/api/wishes/team-preview", base))
            .header("X-AgentWeave-Token", "secret-tok-123")
            .json(&json!({ "preset": "minimal" }))
            .send()
            .await
            .unwrap()
            .json()
            .await
            .unwrap();
        assert_eq!(team_min.len(), 2);

        // 5b. Per-project config persistence (save custom model, effort & wish team per project)
        let proj_id = boot.projects[0].id.clone();
        let saved_proj: Project = client
            .patch(format!("{}/api/projects/{}/config", base, proj_id))
            .header("X-AgentWeave-Token", "secret-tok-123")
            .json(&json!({
                "defaultProviderId": "codex",
                "defaultModel": "gpt-6.2-astra",
                "defaultEffort": "ultra",
                "defaultPermissionMode": "full",
                "autopilot": false,
                "maxHealRounds": 3,
                "wishTeam": [
                    {
                        "roleKey": "coder",
                        "roleTitle": "核心代码工具人",
                        "providerId": "agy",
                        "model": "gemini-4-neon-xhigh",
                        "effort": "max",
                        "permissionMode": "workspace-write"
                    }
                ]
            }))
            .send()
            .await
            .unwrap()
            .json()
            .await
            .unwrap();
        assert_eq!(saved_proj.config.default_provider_id, "codex");
        assert_eq!(saved_proj.config.default_model, "gpt-6.2-astra");
        assert_eq!(saved_proj.config.default_effort, "ultra");
        assert_eq!(saved_proj.config.wish_team.len(), 1);
        assert_eq!(saved_proj.config.wish_team[0].model, "gemini-4-neon-xhigh");
        assert_eq!(saved_proj.config.wish_team[0].effort, "max");

        let app_dir = dir.path().join("music-demo");
        std::fs::create_dir_all(app_dir.join("js")).unwrap();
        std::fs::write(app_dir.join("index.html"), "<!doctype html><h1>MusicApp</h1>").unwrap();
        std::fs::write(app_dir.join("js/app.js"), "console.log('ok');").unwrap();

        let demo_wish = WishRun {
            id: "wish-preview-1".into(),
            project_id: String::new(),
            title: "MusicApp".into(),
            wish_prompt: "做一个音乐播放器".into(),
            iteration: 1,
            project_dir: app_dir.to_string_lossy().to_string(),
            worktree_branch: String::new(),
            leader_role_key: String::new(),
            autopilot: true,
            max_heal_rounds: 2,
            status: "completed".into(),
            phase: "delivered".into(),
            active_node_id: String::new(),
            waiting_gate_reason: String::new(),
            workflow_mode: "user_defined".into(),
            workflow_name: String::new(),
            workflow_rationale: String::new(),
            workflow_nodes: vec![],
            node_runs: vec![],
            team: vec![],
            blueprint: None,
            messages: vec![],
            modules: vec![],
            qa_rounds: vec![],
            deliverable_files: wish::scan_deliverable_files(&app_dir.to_string_lossy()),
            preview_entry: "index.html".into(),
            boss_notes: vec![],
            total_input_tokens: 0,
            total_output_tokens: 0,
            total_elapsed_ms: 0,
            error: String::new(),
            created_at: Utc::now(),
            updated_at: Utc::now(),
            finished_at: Some(Utc::now()),
        };
        let store_ref = Store::open_at(dir.path().to_path_buf()).unwrap();
        store_ref.save_wish_run(&demo_wish).unwrap();

        let prev_html = client
            .get(format!("{}/preview/wish-preview-1/", base))
            .send()
            .await
            .unwrap();
        assert_eq!(prev_html.status(), reqwest::StatusCode::OK);
        assert!(prev_html.text().await.unwrap().contains("MusicApp"));

        let prev_js = client
            .get(format!("{}/preview/wish-preview-1/js/app.js", base))
            .send()
            .await
            .unwrap();
        assert_eq!(prev_js.status(), reqwest::StatusCode::OK);

        let file_api: Value = client
            .get(format!("{}/api/wishes/wish-preview-1/file?path=js/app.js", base))
            .header("X-AgentWeave-Token", "secret-tok-123")
            .send()
            .await
            .unwrap()
            .json()
            .await
            .unwrap();
        assert!(file_api["content"].as_str().unwrap().contains("console.log"));

        let bad_trav = client
            .get(format!("{}/api/wishes/wish-preview-1/file?path=../secret.txt", base))
            .header("X-AgentWeave-Token", "secret-tok-123")
            .send()
            .await
            .unwrap();
        assert_eq!(bad_trav.status(), reqwest::StatusCode::BAD_REQUEST);

        srv.abort();
    }
}
