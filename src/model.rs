use chrono::{DateTime, Utc};
use serde::{Deserialize, Serialize};
use std::collections::HashMap;

// ─── Data-Driven Provider / Adapter Specification ────────────────────────────

#[derive(Debug, Clone, Serialize, Deserialize, PartialEq, Eq, Default)]
#[serde(rename_all = "snake_case")]
pub enum ProviderProtocol {
    #[default]
    Cli,
    OpenaiHttp,
    AnthropicHttp,
    Shell,
}

#[derive(Debug, Clone, Serialize, Deserialize, PartialEq, Eq, Default)]
#[serde(rename_all = "snake_case")]
pub enum CliParserMode {
    #[default]
    StreamJson,
    CodexJsonl,
    PlainText,
}

#[derive(Debug, Clone, Serialize, Deserialize, PartialEq, Eq, Default)]
#[serde(rename_all = "snake_case")]
pub enum PromptTransport {
    #[default]
    Stdin,
    Arg,
}

#[derive(Debug, Clone, Serialize, Deserialize, PartialEq, Eq, Default)]
#[serde(rename_all = "snake_case")]
pub enum ModelProbeKind {
    #[default]
    None,
    CodexCache,
    AgyModels,
    OllamaList,
    OpenaiHttpModels,
}

#[derive(Debug, Clone, Serialize, Deserialize, Default)]
#[serde(rename_all = "camelCase")]
pub struct ModelOption {
    pub slug: String,
    pub display_name: String,
    #[serde(default)]
    pub default_effort: String,
    #[serde(default)]
    pub supported_efforts: Vec<String>,
    /// Optional mapping from reasoning effort -> concrete provider model slug (e.g. agy `gemini-4-neon` + `xhigh` -> `gemini-4-neon-xhigh`).
    #[serde(default)]
    pub effort_slug_map: HashMap<String, String>,
}

/// Completely data-driven CLI execution recipe (user-editable, zero hardcoding).
#[derive(Debug, Clone, Serialize, Deserialize, Default)]
#[serde(rename_all = "camelCase")]
pub struct CliRecipe {
    #[serde(default)]
    pub cmd_names: Vec<String>,
    #[serde(default)]
    pub well_known_paths: Vec<String>,
    #[serde(default)]
    pub manual_path: String,
    #[serde(default)]
    pub version_args: Vec<String>,
    #[serde(default)]
    pub model_probe: ModelProbeKind,
    #[serde(default)]
    pub prompt_transport: PromptTransport,
    /// Arguments when starting a fresh session. Supports {{cwd}}, {{perm}}, {{model}}, {{effort}}, {{prompt}}.
    #[serde(default)]
    pub base_args: Vec<String>,
    /// Optional replacement base_args when resuming a native session (e.g. Codex `exec resume`).
    #[serde(default)]
    pub resume_base_args: Vec<String>,
    /// Extra args appended only on Windows (e.g. Codex unelevated sandbox).
    #[serde(default)]
    pub windows_extra_args: Vec<String>,
    /// Map of permission_mode ("read-only" | "workspace-write" | "full-access") -> flag list OR single value when {{perm}} is in base_args.
    #[serde(default)]
    pub permission_flags: HashMap<String, Vec<String>>,
    /// Value substituted for `{{perm}}` placeholder when present.
    #[serde(default)]
    pub permission_values: HashMap<String, String>,
    /// Appended when model is non-empty (e.g. ["--model", "{{model}}"]).
    #[serde(default)]
    pub model_args: Vec<String>,
    /// Appended when effort is non-empty (e.g. ["--effort", "{{effort}}"]).
    #[serde(default)]
    pub effort_args: Vec<String>,
    /// Appended when cwd is non-empty and not in base_args (e.g. ["--in", "{{cwd}}"]).
    #[serde(default)]
    pub cwd_args: Vec<String>,
    /// Appended when resuming a native session (e.g. ["--resume", "{{session_id}}"]).
    #[serde(default)]
    pub resume_args: Vec<String>,
    /// Appended when starting a fresh session (not resuming), e.g. Goose `--no-session`.
    #[serde(default)]
    pub fresh_only_args: Vec<String>,
    /// Tail arguments appended at the very end (e.g. ["-"] or ["{{prompt}}"] or ["-p", "{{prompt}}"]).
    #[serde(default)]
    pub tail_args: Vec<String>,
    /// Extra args appended when official CLI plugins/MCP are explicitly enabled.
    #[serde(default)]
    pub enable_plugins_args: Vec<String>,
    /// Extra args appended when official CLI plugins/MCP are explicitly disabled.
    #[serde(default)]
    pub disable_plugins_args: Vec<String>,
    #[serde(default)]
    pub parser: CliParserMode,
    #[serde(default)]
    pub env: HashMap<String, String>,
}

/// Data-driven HTTP API recipe (OpenAI-compatible or Anthropic Messages).
#[derive(Debug, Clone, Serialize, Deserialize, Default)]
#[serde(rename_all = "camelCase")]
pub struct HttpRecipe {
    #[serde(default)]
    pub base_url: String,
    #[serde(default)]
    pub api_key: String,
    #[serde(default)]
    pub api_key_env: String,
    #[serde(default)]
    pub temperature: Option<f32>,
    #[serde(default)]
    pub max_tokens: Option<u32>,
    #[serde(default)]
    pub extra_headers: HashMap<String, String>,
    #[serde(default)]
    pub system_prompt: String,
}

/// Data-driven Shell verification / automation runner recipe.
#[derive(Debug, Clone, Serialize, Deserialize, Default)]
#[serde(rename_all = "camelCase")]
pub struct ShellRecipe {
    #[serde(default)]
    pub executable: String,
    #[serde(default)]
    pub args_prefix: Vec<String>,
    #[serde(default)]
    pub env: HashMap<String, String>,
}

#[derive(Debug, Clone, Serialize, Deserialize, Default)]
#[serde(rename_all = "camelCase")]
pub struct QuotaItem {
    pub label: String,
    #[serde(default)]
    pub remaining_percent: Option<f64>,
    #[serde(default)]
    pub used_percent: Option<f64>,
    #[serde(default)]
    pub reset_at: String,
    #[serde(default)]
    pub detail: String,
}

#[derive(Debug, Clone, Serialize, Deserialize, Default)]
#[serde(rename_all = "camelCase")]
pub struct PluginSummary {
    pub name: String,
    #[serde(default)]
    pub kind: String, // plugin | mcp | skill
    #[serde(default = "default_true")]
    pub enabled: bool,
    #[serde(default)]
    pub detail: String,
}

/// Unified Agent Provider definition (CLI, OpenAI HTTP, Anthropic HTTP).
#[derive(Debug, Clone, Serialize, Deserialize, Default)]
#[serde(rename_all = "camelCase")]
pub struct AgentProvider {
    pub id: String,
    pub name: String,
    pub protocol: ProviderProtocol,
    #[serde(default)]
    pub category: String,
    #[serde(default)]
    pub description: String,
    #[serde(default)]
    pub install_hint: String,
    #[serde(default)]
    pub capabilities: Vec<String>,
    #[serde(default)]
    pub supports_resume: bool,
    #[serde(default)]
    pub default_model: String,
    #[serde(default)]
    pub models: Vec<ModelOption>,
    #[serde(default)]
    pub builtin: bool,
    #[serde(default)]
    pub enabled: bool,

    // Runtime probed fields (updated by discovery::Scanner)
    #[serde(default)]
    pub available: bool,
    /// True ONLY when this provider is installed/configured AND genuinely ready to execute prompts (keys/auth/quota valid).
    #[serde(default)]
    pub usable: bool,
    #[serde(default)]
    pub resolved_path: String,
    #[serde(default)]
    pub source: String,
    #[serde(default)]
    pub version: String,
    #[serde(default)]
    pub status_note: String,
    /// online | unconfigured | degraded | auth_required | offline | uninstalled | unknown
    #[serde(default)]
    pub online_status: String,
    #[serde(default)]
    pub online_detail: String,
    /// Optional 1-click CLI command hint when provider is unconfigured / auth_required (e.g. `hermes setup`, `codex login`).
    #[serde(default)]
    pub setup_command: String,
    #[serde(default)]
    pub account_plan: String,
    #[serde(default)]
    pub quota_items: Vec<QuotaItem>,
    #[serde(default)]
    pub installed_plugins: Vec<PluginSummary>,
    #[serde(default)]
    pub latency_ms: Option<u64>,
    #[serde(default)]
    pub last_checked_at: Option<DateTime<Utc>>,

    // Protocol-specific recipes
    #[serde(default)]
    pub cli: Option<CliRecipe>,
    #[serde(default)]
    pub http: Option<HttpRecipe>,
    #[serde(default)]
    pub shell: Option<ShellRecipe>,
}

// ─── Personas (Reusable Team Roles) ──────────────────────────────────────────

#[derive(Debug, Clone, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct Persona {
    pub id: String,
    pub name: String,
    #[serde(default)]
    pub role_tag: String,
    pub provider_id: String,
    #[serde(default)]
    pub model: String,
    #[serde(default)]
    pub effort: String,
    #[serde(default = "default_permission_mode")]
    pub permission_mode: String,
    #[serde(default)]
    pub system_prompt: String,
    #[serde(default)]
    pub color: String,
    #[serde(default)]
    pub temperature: Option<f32>,
    #[serde(default)]
    pub extra_env: HashMap<String, String>,
    /// Functional strengths used by Wish Studio Auto-Team Assembly:
    /// e.g. ["pm", "architect", "designer", "coder", "integrator", "qa"].
    #[serde(default)]
    pub specialties: Vec<String>,
    #[serde(default)]
    pub builtin: bool,
}

fn default_permission_mode() -> String {
    "workspace-write".to_string()
}

// ─── Projects & Git ──────────────────────────────────────────────────────────

#[derive(Debug, Clone, Serialize, Deserialize, Default)]
#[serde(rename_all = "camelCase")]
pub struct ProjectConfig {
    #[serde(default)]
    pub default_provider_id: String,
    #[serde(default)]
    pub default_model: String,
    #[serde(default)]
    pub default_effort: String,
    #[serde(default)]
    pub default_permission_mode: String,
    #[serde(default)]
    pub default_enable_plugins: Option<bool>,
    #[serde(default)]
    pub roundtable_participants: Vec<RoundtableParticipant>,
    #[serde(default)]
    pub active_team_id: String,
    #[serde(default)]
    pub wish_team: Vec<WishTeamMember>,
    /// "leader_auto" (Leader designs workflow dynamically) | "user_defined" (use saved/custom nodes)
    #[serde(default)]
    pub workflow_mode: String,
    #[serde(default)]
    pub saved_workflow_id: String,
    #[serde(default)]
    pub workflow_preset: String,
    #[serde(default)]
    pub workflow_nodes: Vec<WishWorkflowNode>,
    #[serde(default)]
    pub autopilot: Option<bool>,
    #[serde(default)]
    pub max_heal_rounds: Option<usize>,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct Project {
    pub id: String,
    pub name: String,
    pub path: String,
    pub added_at: DateTime<Utc>,
    #[serde(default)]
    pub default_worktree: bool,
    #[serde(default)]
    pub config: ProjectConfig,
}

#[derive(Debug, Clone, Serialize, Deserialize, Default)]
#[serde(rename_all = "camelCase")]
pub struct GitFileDiff {
    pub path: String,
    pub status: String,
    pub staged: bool,
    pub added: usize,
    pub removed: usize,
    pub diff: String,
}

#[derive(Debug, Clone, Serialize, Deserialize, Default)]
#[serde(rename_all = "camelCase")]
pub struct GitCommitEntry {
    pub hash: String,
    pub short_hash: String,
    pub author: String,
    pub date: String,
    pub subject: String,
}

#[derive(Debug, Clone, Serialize, Deserialize, Default)]
#[serde(rename_all = "camelCase")]
pub struct GitStatusInfo {
    pub is_repo: bool,
    pub branch: String,
    pub branches: Vec<String>,
    pub clean: bool,
    pub changed_files: Vec<String>,
    pub summary: String,
    pub diff_stat: String,
    pub diff_text: String,
    pub file_diffs: Vec<GitFileDiff>,
    pub recent_commits: Vec<GitCommitEntry>,
}

#[derive(Debug, Clone, Serialize, Deserialize, Default)]
#[serde(rename_all = "camelCase")]
pub struct WorktreeInfo {
    pub path: String,
    pub branch: String,
    pub head: String,
    pub is_main: bool,
    pub dirty: bool,
    pub changed_count: usize,
}

// ─── Tool Calls & Long-Chain Conversations (Sessions) ────────────────────────

#[derive(Debug, Clone, Serialize, Deserialize, Default)]
#[serde(rename_all = "camelCase")]
pub struct ToolCallItem {
    pub id: String,
    pub name: String,
    #[serde(default)]
    pub summary: String,
    #[serde(default)]
    pub detail: String,
    #[serde(default)]
    pub path: String,
    #[serde(default)]
    pub added: usize,
    #[serde(default)]
    pub removed: usize,
    #[serde(default = "default_true")]
    pub ok: bool,
    #[serde(default)]
    pub duration_ms: u64,
}

fn default_true() -> bool {
    true
}

#[derive(Debug, Clone, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct SessionTurn {
    pub id: String,
    pub index: usize,
    pub persona_id: String,
    pub persona_name: String,
    pub provider_id: String,
    #[serde(default)]
    pub model: String,
    #[serde(default)]
    pub effort: String,
    #[serde(default)]
    pub permission_mode: String,
    pub prompt: String,
    #[serde(default)]
    pub attached_files: Vec<String>,
    #[serde(default)]
    pub response: String,
    #[serde(default)]
    pub thinking: String,
    #[serde(default)]
    pub tool_calls: Vec<ToolCallItem>,
    #[serde(default)]
    pub touched_files: Vec<String>,
    #[serde(default)]
    pub warnings: Vec<String>,
    #[serde(default)]
    pub raw_log: String,
    #[serde(default)]
    pub status: String, // running | completed | failed | cancelled
    #[serde(default)]
    pub error: String,
    #[serde(default)]
    pub exit_code: i32,
    #[serde(default)]
    pub input_tokens: u64,
    #[serde(default)]
    pub output_tokens: u64,
    #[serde(default)]
    pub elapsed_ms: u64,
    #[serde(default)]
    pub native_session_id: String,
    #[serde(default)]
    pub handoff_injected: bool,
    pub created_at: DateTime<Utc>,
    #[serde(default)]
    pub finished_at: Option<DateTime<Utc>>,
}

/// First-class Long-Chain Multi-Turn Conversation supporting cross-agent handoff,
/// branching/forking, pinned files, AGENTS.md injection, worktrees, and compaction.
#[derive(Debug, Clone, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct Session {
    pub id: String,
    pub title: String,
    #[serde(default)]
    pub project_id: String,
    pub cwd: String,
    #[serde(default)]
    pub worktree_path: String,
    #[serde(default)]
    pub worktree_branch: String,
    #[serde(default)]
    pub board_card_id: String,
    #[serde(default)]
    pub forked_from_session_id: String,
    #[serde(default)]
    pub forked_from_turn: Option<usize>,
    #[serde(default)]
    pub pinned_files: Vec<String>,
    #[serde(default = "default_true")]
    pub include_project_spec: bool,
    #[serde(default)]
    pub compacted_summary: String,
    #[serde(default)]
    pub compacted_up_to_turn: usize,
    /// Maps provider_id -> native CLI thread/session ID so resuming stays native per provider.
    #[serde(default)]
    pub native_sessions: HashMap<String, String>,
    #[serde(default)]
    pub active_persona_id: String,
    #[serde(default)]
    pub status: String, // idle | running | completed | failed | cancelled
    #[serde(default)]
    pub turns: Vec<SessionTurn>,
    pub created_at: DateTime<Utc>,
    pub updated_at: DateTime<Utc>,
}

// ─── Flexible Multi-Stage Workflow / DAG Engine ──────────────────────────────

#[derive(Debug, Clone, Serialize, Deserialize, PartialEq, Eq, Default)]
#[serde(rename_all = "snake_case")]
pub enum StageKind {
    #[default]
    Agent,
    Parallel,
    Shell,
    HumanGate,
}

#[derive(Debug, Clone, Serialize, Deserialize, PartialEq, Eq, Default)]
#[serde(rename_all = "snake_case")]
pub enum PassRule {
    #[default]
    Always,
    ExitZero,
    RegexPass,
    RegexReject,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct WorkflowStage {
    pub id: String,
    pub name: String,
    #[serde(default)]
    pub kind: StageKind,
    #[serde(default)]
    pub persona_id: String,
    #[serde(default)]
    pub parallel_persona_ids: Vec<String>,
    #[serde(default)]
    pub shell_command: String,
    #[serde(default)]
    pub prompt_template: String,
    #[serde(default)]
    pub pass_rule: PassRule,
    #[serde(default)]
    pub pass_pattern: String,
    #[serde(default)]
    pub reject_pattern: String,
    #[serde(default)]
    pub on_fail_goto_stage: String,
    #[serde(default)]
    pub max_rework_rounds: usize,
    #[serde(default)]
    pub require_approval: bool,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct WorkflowTemplate {
    pub id: String,
    pub name: String,
    #[serde(default)]
    pub description: String,
    #[serde(default)]
    pub tags: Vec<String>,
    pub stages: Vec<WorkflowStage>,
    #[serde(default)]
    pub builtin: bool,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct StageExecution {
    pub id: String,
    pub stage_id: String,
    pub stage_name: String,
    pub kind: StageKind,
    pub round: usize,
    #[serde(default)]
    pub persona_id: String,
    #[serde(default)]
    pub persona_name: String,
    #[serde(default)]
    pub provider_id: String,
    #[serde(default)]
    pub model: String,
    #[serde(default)]
    pub prompt: String,
    #[serde(default)]
    pub response: String,
    #[serde(default)]
    pub thinking: String,
    #[serde(default)]
    pub tool_calls: Vec<ToolCallItem>,
    #[serde(default)]
    pub touched_files: Vec<String>,
    #[serde(default)]
    pub raw_log: String,
    #[serde(default)]
    pub status: String, // running | completed | failed | cancelled | waiting_gate | skipped
    #[serde(default)]
    pub passed: bool,
    #[serde(default)]
    pub verdict_reason: String,
    #[serde(default)]
    pub exit_code: i32,
    #[serde(default)]
    pub elapsed_ms: u64,
    #[serde(default)]
    pub parallel_outputs: Vec<ParallelSlotOutput>,
    pub started_at: DateTime<Utc>,
    #[serde(default)]
    pub finished_at: Option<DateTime<Utc>>,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct ParallelSlotOutput {
    pub persona_id: String,
    pub persona_name: String,
    pub provider_id: String,
    #[serde(default)]
    pub model: String,
    pub status: String,
    #[serde(default)]
    pub response: String,
    #[serde(default)]
    pub thinking: String,
    #[serde(default)]
    pub error: String,
    #[serde(default)]
    pub elapsed_ms: u64,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct WorkflowRun {
    pub id: String,
    pub template_id: String,
    pub template_name: String,
    #[serde(default)]
    pub project_id: String,
    pub cwd: String,
    #[serde(default)]
    pub worktree_path: String,
    #[serde(default)]
    pub worktree_branch: String,
    #[serde(default)]
    pub board_card_id: String,
    pub goal: String,
    #[serde(default)]
    pub attached_files: Vec<String>,
    pub stages: Vec<WorkflowStage>,
    pub executions: Vec<StageExecution>,
    #[serde(default)]
    pub current_stage_index: usize,
    #[serde(default)]
    pub status: String, // running | waiting_gate | completed | failed | cancelled
    #[serde(default)]
    pub waiting_gate_stage_id: String,
    #[serde(default)]
    pub waiting_gate_reason: String,
    #[serde(default)]
    pub error: String,
    pub created_at: DateTime<Utc>,
    pub updated_at: DateTime<Utc>,
    #[serde(default)]
    pub finished_at: Option<DateTime<Utc>>,
}

// ─── Customizable Kanban Board & Prompt Snippets ─────────────────────────────

#[derive(Debug, Clone, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct BoardColumn {
    pub id: String,
    pub name: String,
    #[serde(default)]
    pub color: String,
    #[serde(default)]
    pub auto_role: String, // "" | "backlog" | "running" | "review" | "done"
}

#[derive(Debug, Clone, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct BoardCard {
    pub id: String,
    pub title: String,
    #[serde(default)]
    pub description: String,
    pub column_id: String,
    #[serde(default = "default_priority")]
    pub priority: String, // low | medium | high | urgent
    #[serde(default)]
    pub tags: Vec<String>,
    #[serde(default)]
    pub project_id: String,
    #[serde(default = "default_launch_mode")]
    pub launch_mode: String, // session | workflow
    #[serde(default)]
    pub persona_id: String,
    #[serde(default)]
    pub workflow_template_id: String,
    #[serde(default)]
    pub use_worktree: bool,
    #[serde(default)]
    pub linked_run_kind: String,
    #[serde(default)]
    pub linked_run_id: String,
    pub created_at: DateTime<Utc>,
    pub updated_at: DateTime<Utc>,
}

fn default_priority() -> String {
    "medium".to_string()
}

fn default_launch_mode() -> String {
    "session".to_string()
}

#[derive(Debug, Clone, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct PromptSnippet {
    pub id: String,
    pub title: String,
    #[serde(default)]
    pub slash_cmd: String,
    #[serde(default)]
    pub category: String,
    pub content: String,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct AppSettings {
    #[serde(default = "default_theme")]
    pub theme: String,
    #[serde(default = "default_compact_threshold")]
    pub auto_compact_turns: usize,
    #[serde(default = "default_true")]
    pub watch_git_files: bool,
    #[serde(default = "default_true")]
    pub include_agents_md_by_default: bool,
}

fn default_theme() -> String {
    "light".to_string()
}

fn default_compact_threshold() -> usize {
    12
}

impl Default for AppSettings {
    fn default() -> Self {
        Self {
            theme: default_theme(),
            auto_compact_turns: default_compact_threshold(),
            watch_git_files: true,
            include_agents_md_by_default: true,
        }
    }
}

// ─── Persisted State & Bootstrap Payload ─────────────────────────────────────

#[derive(Debug, Clone, Serialize, Deserialize, Default)]
#[serde(rename_all = "camelCase")]
pub struct PersistedState {
    #[serde(default)]
    pub settings: AppSettings,
    #[serde(default)]
    pub active_project_id: String,
    #[serde(default)]
    pub projects: Vec<Project>,
    /// User overrides and custom providers keyed by provider.id (data-driven!).
    #[serde(default)]
    pub provider_overrides: HashMap<String, AgentProvider>,
    #[serde(default)]
    pub deleted_builtin_providers: Vec<String>,
    #[serde(default)]
    pub personas: Vec<Persona>,
    #[serde(default)]
    pub workflows: Vec<WorkflowTemplate>,
    /// User-saved free-form visual collaboration workflows (multiple named presets!).
    #[serde(default)]
    pub wish_workflows: Vec<SavedWishWorkflow>,
    /// Standalone reusable Team rosters (Team 1, Team 2, etc.) selectable independently from workflows.
    #[serde(default)]
    pub saved_teams: Vec<SavedTeam>,
    #[serde(default)]
    pub board_columns: Vec<BoardColumn>,
    #[serde(default)]
    pub board_cards: Vec<BoardCard>,
    #[serde(default)]
    pub prompt_snippets: Vec<PromptSnippet>,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct BootstrapState {
    pub version: String,
    pub runtime: String,
    pub settings: AppSettings,
    pub active_project_id: String,
    pub projects: Vec<Project>,
    pub providers: Vec<AgentProvider>,
    pub personas: Vec<Persona>,
    pub workflows: Vec<WorkflowTemplate>,
    #[serde(default)]
    pub wish_workflows: Vec<SavedWishWorkflow>,
    #[serde(default)]
    pub saved_teams: Vec<SavedTeam>,
    pub board_columns: Vec<BoardColumn>,
    pub board_cards: Vec<BoardCard>,
    pub prompt_snippets: Vec<PromptSnippet>,
    pub sessions: Vec<Session>,
    pub workflow_runs: Vec<WorkflowRun>,
    pub wish_runs: Vec<WishRun>,
    #[serde(default)]
    pub roundtable_runs: Vec<RoundtableRun>,
    pub active_git: Option<GitStatusInfo>,
}

// ─── Wish Studio (One-Sentence Autonomous Multi-Agent Software Company) ──────

#[derive(Debug, Clone, Serialize, Deserialize, Default)]
#[serde(rename_all = "camelCase")]
pub struct SavedTeam {
    pub id: String,
    pub name: String,
    #[serde(default)]
    pub description: String,
    #[serde(default)]
    pub members: Vec<WishTeamMember>,
    #[serde(default)]
    pub builtin: bool,
    #[serde(default)]
    pub updated_at: Option<DateTime<Utc>>,
}

#[derive(Debug, Clone, Serialize, Deserialize, Default)]
#[serde(rename_all = "camelCase")]
pub struct WishTeamMember {
    pub role_key: String, // pm | designer | coder | coder_2 | integrator | qa | custom
    pub role_title: String,
    /// When true, this agent acts as Team Leader: decomposes user goals, assigns tasks to Workers,
    /// reviews deliverables, and dispatches reworks when QA fails.
    #[serde(default)]
    pub is_leader: bool,
    #[serde(default)]
    pub persona_id: String,
    #[serde(default)]
    pub persona_name: String,
    pub provider_id: String,
    #[serde(default)]
    pub model: String,
    #[serde(default)]
    pub effort: String,
    #[serde(default = "default_permission_mode")]
    pub permission_mode: String,
    #[serde(default = "default_true")]
    pub enable_plugins: bool,
    /// Optional fine-grained subset of official plugins/MCP enabled for this role. Empty = inherit all enabled plugins.
    #[serde(default)]
    pub selected_plugins: Vec<String>,
    /// Explicit role charter / boundary injected into every invocation so the model knows its exact assignment.
    #[serde(default)]
    pub responsibility: String,
    /// Explicit expected deliverables contract for this role.
    #[serde(default)]
    pub deliverables: String,
    /// Optional owned directories / file globs to prevent multi-agent write collisions.
    #[serde(default)]
    pub owned_paths: Vec<String>,
    #[serde(default)]
    pub system_prompt: String,
    #[serde(default)]
    pub color: String,
    #[serde(default)]
    pub rationale: String,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct WishBlueprint {
    pub project_name: String,
    pub summary: String,
    #[serde(default)]
    pub tech_stack: String,
    #[serde(default)]
    pub entry_file: String,
    #[serde(default)]
    pub preview_type: String, // web | cli | desktop | library
    #[serde(default)]
    pub build_command: String,
    #[serde(default)]
    pub test_command: String,
    #[serde(default)]
    pub launch_command: String,
    #[serde(default)]
    pub architecture_notes: String,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct WishMessage {
    pub id: String,
    pub phase: String,
    /// Flowchart node ID that produced this message (isolates parallel branches cleanly!).
    #[serde(default)]
    pub node_id: String,
    pub round: usize,
    pub speaker_role: String,
    pub speaker_name: String,
    #[serde(default)]
    pub provider_id: String,
    #[serde(default)]
    pub color: String,
    pub kind: String, // proposal | critique | consensus | progress | qa_report | boss_note | system
    #[serde(default)]
    pub reply_to: String,
    #[serde(default)]
    pub content: String,
    #[serde(default)]
    pub thinking: String,
    #[serde(default)]
    pub dispatched_prompt: String,
    #[serde(default)]
    pub elapsed_ms: u64,
    pub created_at: DateTime<Utc>,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct WishModule {
    pub id: String,
    pub title: String,
    #[serde(default)]
    pub description: String,
    #[serde(default)]
    pub owner_role: String,
    /// Explicit rationale written by the Team Leader explaining why this task was dispatched to this Worker.
    #[serde(default)]
    pub assign_reason: String,
    /// Complete custom development prompt authored by the Team Leader specifically for this Worker.
    #[serde(default)]
    pub worker_prompt: String,
    #[serde(default)]
    pub persona_id: String,
    #[serde(default)]
    pub persona_name: String,
    #[serde(default)]
    pub provider_id: String,
    #[serde(default)]
    pub model: String,
    #[serde(default)]
    pub effort: String,
    #[serde(default)]
    pub permission_mode: String,
    #[serde(default = "default_true")]
    pub enable_plugins: bool,
    #[serde(default)]
    pub selected_plugins: Vec<String>,
    #[serde(default)]
    pub responsibility: String,
    #[serde(default)]
    pub deliverables: String,
    #[serde(default)]
    pub system_prompt: String,
    #[serde(default)]
    pub dispatched_prompt: String,
    #[serde(default)]
    pub depends_on: Vec<String>,
    #[serde(default)]
    pub target_files: Vec<String>,
    #[serde(default)]
    pub contract: String,
    #[serde(default)]
    pub acceptance_criteria: String,
    #[serde(default)]
    pub status: String, // pending | running | completed | failed | skipped
    #[serde(default)]
    pub output: String,
    #[serde(default)]
    pub touched_files: Vec<String>,
    #[serde(default)]
    pub materialized_files: Vec<String>,
    #[serde(default)]
    pub error: String,
    #[serde(default)]
    pub elapsed_ms: u64,
    #[serde(default)]
    pub attempts: usize,
}

#[derive(Debug, Clone, Serialize, Deserialize, Default)]
#[serde(rename_all = "camelCase")]
pub struct WishQaIssue {
    pub severity: String, // critical | major | minor
    #[serde(default)]
    pub file: String,
    pub description: String,
    #[serde(default)]
    pub fix_hint: String,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct WishQaRound {
    pub round: usize,
    #[serde(default)]
    pub build_cmd: String,
    #[serde(default)]
    pub build_exit_code: Option<i32>,
    #[serde(default)]
    pub build_output: String,
    #[serde(default)]
    pub test_cmd: String,
    #[serde(default)]
    pub test_exit_code: Option<i32>,
    #[serde(default)]
    pub test_output: String,
    #[serde(default)]
    pub static_checks: Vec<String>,
    #[serde(default)]
    pub qa_persona_name: String,
    pub passed: bool,
    #[serde(default)]
    pub score: u8,
    #[serde(default)]
    pub summary: String,
    #[serde(default)]
    pub issues: Vec<WishQaIssue>,
    #[serde(default)]
    pub fix_summary: String,
    pub created_at: DateTime<Utc>,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct WishDeliverableFile {
    pub path: String,
    pub size_bytes: u64,
    #[serde(default)]
    pub ext: String,
}

#[derive(Debug, Clone, Serialize, Deserialize, Default)]
#[serde(rename_all = "camelCase")]
pub struct SavedWishWorkflow {
    pub id: String,
    pub name: String,
    #[serde(default)]
    pub description: String,
    #[serde(default)]
    pub nodes: Vec<WishWorkflowNode>,
    #[serde(default)]
    pub builtin: bool,
    #[serde(default)]
    pub updated_at: Option<DateTime<Utc>>,
}

#[derive(Debug, Clone, Serialize, Deserialize, Default)]
#[serde(rename_all = "camelCase")]
pub struct WishWorkflowNode {
    pub id: String,
    pub name: String,
    /// roundtable | leader_plan | parallel_dev | agent_step | verify_gate | human_gate
    pub kind: String,
    #[serde(default = "default_true")]
    pub enabled: bool,
    /// Explicit upstream DAG node IDs. Multiple nodes sharing the same `depends_on` run in PARALLEL!
    #[serde(default)]
    pub depends_on: Vec<String>,
    /// Free node granularity: "coarse" (宏观阶段) | "standard" (标准模块) | "fine" (细粒度原子任务)
    #[serde(default)]
    pub granularity: String,
    /// When true on a fixed/custom workflow node, Leader writes a tailored `workerPrompt` for this node before execution.
    #[serde(default = "default_true")]
    pub leader_authored_prompt: bool,
    #[serde(default)]
    pub assignee_role: String,
    #[serde(default)]
    pub participant_roles: Vec<String>,
    #[serde(default)]
    pub synthesizer_role: String,
    /// unanimous | single_pass
    #[serde(default)]
    pub consensus_mode: String,
    #[serde(default)]
    pub max_rounds: usize,
    #[serde(default)]
    pub require_approval: bool,
    /// Pause after this node completes (e.g. Roundtable tech-stack/prototype view) so user can review.
    #[serde(default)]
    pub pause_for_review: bool,
    /// Goal / supplementary instruction for this node.
    #[serde(default)]
    pub instruction: String,
    /// Tailored prompt authored by Leader (or user) specifically for the member(s) executing this node.
    #[serde(default)]
    pub worker_prompt: String,
    /// Leader's explanation of why these specific member(s) were assigned to this node.
    #[serde(default)]
    pub assign_reason: String,
    #[serde(default)]
    pub permission_mode: String,
    #[serde(default = "default_true")]
    pub run_static_checks: bool,
    #[serde(default)]
    pub shell_command: String,
    #[serde(default = "default_true")]
    pub use_ai_judge: bool,
    #[serde(default = "default_min_score")]
    pub min_score: u8,
    #[serde(default)]
    pub pass_keyword: String,
    /// by_owner | specific_role | goto_node | stop
    #[serde(default)]
    pub fail_strategy: String,
    #[serde(default)]
    pub fix_role: String,
    #[serde(default)]
    pub goto_node_id: String,
    #[serde(default = "default_heal_rounds")]
    pub max_loops: usize,
}

#[derive(Debug, Clone, Serialize, Deserialize, Default)]
#[serde(rename_all = "camelCase")]
pub struct WishWorkflowNodeRun {
    pub node_id: String,
    pub node_name: String,
    pub kind: String,
    /// pending | running | waiting_gate | looping | passed | failed | skipped
    pub status: String,
    #[serde(default)]
    pub attempts: usize,
    #[serde(default)]
    pub score: Option<u8>,
    #[serde(default)]
    pub verdict: String,
    #[serde(default)]
    pub routed_to: String,
    #[serde(default)]
    pub output_preview: String,
    #[serde(default)]
    pub elapsed_ms: u64,
}

fn default_min_score() -> u8 {
    85
}

#[derive(Debug, Clone, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct WishRun {
    pub id: String,
    #[serde(default)]
    pub project_id: String,
    pub title: String,
    pub wish_prompt: String,
    #[serde(default = "default_one")]
    pub iteration: usize,
    pub project_dir: String,
    #[serde(default)]
    pub worktree_branch: String,
    #[serde(default)]
    pub leader_role_key: String,
    #[serde(default = "default_true")]
    pub autopilot: bool,
    #[serde(default = "default_heal_rounds")]
    pub max_heal_rounds: usize,
    pub status: String, // running | waiting_approval | completed | failed | cancelled
    pub phase: String,  // team | roundtable | blueprint_gate | developing | integrating | qa_healing | delivered
    #[serde(default)]
    pub active_node_id: String,
    #[serde(default)]
    pub waiting_gate_reason: String,
    /// "leader_auto" (Leader designed flow dynamically) | "user_defined"
    #[serde(default)]
    pub workflow_mode: String,
    #[serde(default)]
    pub workflow_name: String,
    #[serde(default)]
    pub workflow_rationale: String,
    #[serde(default)]
    pub workflow_nodes: Vec<WishWorkflowNode>,
    #[serde(default)]
    pub node_runs: Vec<WishWorkflowNodeRun>,
    #[serde(default)]
    pub team: Vec<WishTeamMember>,
    #[serde(default)]
    pub blueprint: Option<WishBlueprint>,
    #[serde(default)]
    pub messages: Vec<WishMessage>,
    #[serde(default)]
    pub modules: Vec<WishModule>,
    #[serde(default)]
    pub qa_rounds: Vec<WishQaRound>,
    #[serde(default)]
    pub deliverable_files: Vec<WishDeliverableFile>,
    #[serde(default)]
    pub preview_entry: String,
    #[serde(default)]
    pub boss_notes: Vec<String>,
    #[serde(default)]
    pub total_input_tokens: u64,
    #[serde(default)]
    pub total_output_tokens: u64,
    #[serde(default)]
    pub total_elapsed_ms: u64,
    #[serde(default)]
    pub error: String,
    pub created_at: DateTime<Utc>,
    pub updated_at: DateTime<Utc>,
    #[serde(default)]
    pub finished_at: Option<DateTime<Utc>>,
}

fn default_one() -> usize {
    1
}

fn default_heal_rounds() -> usize {
    2
}

// ─── Real-Time WebSocket Stream Events ───────────────────────────────────────

#[derive(Debug, Clone, Serialize, Deserialize)]
#[serde(tag = "kind", rename_all = "snake_case")]
pub enum StreamEvent {
    SessionUpdated {
        session: Session,
    },
    SessionTurnDelta {
        session_id: String,
        turn_id: String,
        channel: String, // text | replace_text | thinking | log | warning
        delta: String,
    },
    SessionTurnTool {
        session_id: String,
        turn_id: String,
        tool_call: ToolCallItem,
    },
    WorkflowUpdated {
        run: WorkflowRun,
    },
    WorkflowStageDelta {
        run_id: String,
        execution_id: String,
        slot_index: Option<usize>,
        channel: String,
        delta: String,
    },
    BoardUpdated {
        columns: Vec<BoardColumn>,
        cards: Vec<BoardCard>,
    },
    GitUpdated {
        project_path: String,
        status: GitStatusInfo,
    },
    ProvidersUpdated {
        providers: Vec<AgentProvider>,
    },
    ShellOutput {
        run_id: String,
        chunk: String,
        done: bool,
        exit_code: Option<i32>,
    },
    WishUpdated {
        run: Box<WishRun>,
    },
    WishMessageDelta {
        wish_id: String,
        message_id: String,
        channel: String,
        delta: String,
    },
    WishModuleDelta {
        wish_id: String,
        module_id: String,
        channel: String,
        delta: String,
    },
    RoundtableUpdated {
        run: Box<RoundtableRun>,
    },
    RoundtableTurnDelta {
        roundtable_id: String,
        turn_id: String,
        channel: String,
        delta: String,
    },
    RoundtableTurnTool {
        roundtable_id: String,
        turn_id: String,
        tool_call: ToolCallItem,
    },
}

// ─── Unlimited-Round Multi-AI Roundtable Consensus ───────────────────────────

#[derive(Debug, Clone, Serialize, Deserialize, Default)]
#[serde(rename_all = "camelCase")]
pub struct RoundtableParticipant {
    #[serde(default)]
    pub id: String,
    #[serde(default)]
    pub alias: String, // Short label e.g. "N", "C", "H"
    #[serde(default)]
    pub name: String,
    #[serde(default)]
    pub role: String, // Optional perspective e.g. "架构与体验", "工程实现"
    pub provider_id: String,
    #[serde(default)]
    pub model: String,
    #[serde(default)]
    pub effort: String,
    #[serde(default = "default_roundtable_perm")]
    pub permission_mode: String,
    #[serde(default = "default_true")]
    pub enable_plugins: bool,
    /// Optional fine-grained plugin/MCP names for this participant. Empty = all enabled plugins on the CLI.
    #[serde(default)]
    pub selected_plugins: Vec<String>,
    /// Explicit analytical responsibility & boundary injected into every turn prompt.
    #[serde(default)]
    pub responsibility: String,
    #[serde(default)]
    pub system_prompt: String,
    #[serde(default)]
    pub color: String,
    /// pending | discussing | agreed | objecting
    #[serde(default = "default_stance_pending")]
    pub stance: String,
    #[serde(default)]
    pub native_session_id: String,
}

fn default_roundtable_perm() -> String {
    "read-only".to_string()
}

fn default_stance_pending() -> String {
    "pending".to_string()
}

#[derive(Debug, Clone, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct RoundtableTurn {
    pub id: String,
    pub round: usize,
    pub turn_index: usize,
    #[serde(default)]
    pub participant_id: String,
    #[serde(default)]
    pub alias: String,
    #[serde(default)]
    pub speaker_name: String,
    #[serde(default)]
    pub role: String,
    #[serde(default)]
    pub provider_id: String,
    #[serde(default)]
    pub model: String,
    #[serde(default)]
    pub effort: String,
    #[serde(default)]
    pub color: String,
    /// speech | moderator | consensus | system
    #[serde(default)]
    pub kind: String,
    /// discussing | agreed | objecting | neutral
    #[serde(default)]
    pub stance: String,
    /// Explicit speaker/target this turn responded to (e.g. "@N", "@C", "@主持人", "全体")
    #[serde(default)]
    pub reply_to: String,
    #[serde(default)]
    pub content: String,
    #[serde(default)]
    pub thinking: String,
    #[serde(default)]
    pub tool_calls: Vec<ToolCallItem>,
    #[serde(default)]
    pub active_plugins: Vec<String>,
    /// Exact assembled prompt dispatched to this model (transparent inspection in UI)
    #[serde(default)]
    pub dispatched_prompt: String,
    /// running | completed | failed
    #[serde(default)]
    pub status: String,
    #[serde(default)]
    pub elapsed_ms: u64,
    #[serde(default)]
    pub input_tokens: u64,
    #[serde(default)]
    pub output_tokens: u64,
    #[serde(default)]
    pub raw_log: String,
    #[serde(default)]
    pub error: String,
    pub created_at: DateTime<Utc>,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct RoundtableRun {
    pub id: String,
    #[serde(default)]
    pub project_id: String,
    #[serde(default)]
    pub cwd: String,
    pub title: String,
    pub topic: String,
    #[serde(default)]
    pub participants: Vec<RoundtableParticipant>,
    /// 0 means unlimited rounds until unanimous consensus or user action.
    #[serde(default)]
    pub max_rounds: usize,
    #[serde(default)]
    pub current_round: usize,
    /// running | consensus | stopped | failed
    #[serde(default)]
    pub status: String,
    #[serde(default)]
    pub turns: Vec<RoundtableTurn>,
    #[serde(default)]
    pub final_consensus: String,
    #[serde(default)]
    pub synthesizer_participant_id: String,
    #[serde(default)]
    pub total_input_tokens: u64,
    #[serde(default)]
    pub total_output_tokens: u64,
    #[serde(default)]
    pub total_elapsed_ms: u64,
    #[serde(default)]
    pub error: String,
    pub created_at: DateTime<Utc>,
    pub updated_at: DateTime<Utc>,
    #[serde(default)]
    pub finished_at: Option<DateTime<Utc>>,
}
