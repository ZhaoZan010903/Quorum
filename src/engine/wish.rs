use crate::engine::{EngineHub, GateDecision};
use crate::git;
use crate::model::*;
use crate::runner::{RunDelta, RunRequest};
use crate::worktree;
use anyhow::{anyhow, Result};
use chrono::Utc;
use regex::Regex;
use serde::Deserialize;
use serde_json::Value;
use std::collections::{HashMap, HashSet};
use std::path::{Component, Path, PathBuf};
use std::sync::{Arc, Mutex, OnceLock};
use std::time::Instant;
use tokio::task::JoinHandle;
use walkdir::WalkDir;

#[derive(Debug, Clone, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct StartWishInput {
    pub wish_prompt: String,
    #[serde(default)]
    pub project_id: String,
    #[serde(default)]
    pub output_base_dir: String,
    #[serde(default)]
    pub use_existing_dir: bool,
    /// When true and output_base_dir is a Git repo, automatically creates an isolated Git Worktree sandbox.
    #[serde(default)]
    pub use_worktree: bool,
    #[serde(default = "default_true")]
    pub autopilot: bool,
    #[serde(default = "default_heal_rounds")]
    pub max_heal_rounds: usize,
    /// "leader_auto" (Leader designs workflow nodes & prompts dynamically) | "user_defined"
    #[serde(default)]
    pub workflow_mode: String,
    #[serde(default)]
    pub workflow_name: String,
    /// Optional workflow preset ("standard" | "fast" | "deep_consensus").
    #[serde(default)]
    pub workflow_preset: String,
    /// Optional complete free-form visual workflow node graph configured by the user.
    #[serde(default)]
    pub workflow_nodes: Vec<WishWorkflowNode>,
    /// Optional complete custom team table from the UI (free role names, provider, model, effort, permission).
    #[serde(default)]
    pub team: Vec<WishTeamMember>,
    #[serde(default)]
    pub role_overrides: HashMap<String, String>,
}

fn default_true() -> bool {
    true
}

fn default_heal_rounds() -> usize {
    2
}

#[derive(Debug, Clone, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct IterateWishInput {
    pub prompt: String,
}

// ─── Dynamic Capability-Based Auto-Team Assembly (Direct Model + Effort) ─────

struct RoleDemand<'a> {
    key: &'a str,
    title: &'a str,
    specialty: &'a str,
    cap_keywords: &'a [&'a str],
    default_perm: &'a str,
    default_effort: &'a str,
    color: &'a str,
    prefer_distinct_from: Option<&'a str>,
    responsibility: &'a str,
    deliverables: &'a str,
}

const ALL_ROLE_DEMANDS: &[RoleDemand<'static>] = &[
    RoleDemand {
        key: "pm",
        title: "Leader · 总控架构",
        specialty: "pm",
        cap_keywords: &["需求理解", "架构设计", "长上下文", "深度思考链", "深度推理"],
        default_perm: "read-only",
        default_effort: "high",
        color: "#111214",
        prefer_distinct_from: None,
        responsibility: "作为团队总控 Leader：拆解用户需求、制定全局架构契约，按每位 Worker 的能力与工具边界动态分配子任务，审核交付并在必要时打回重派。",
        deliverables: "无冲突任务派工单（含指派理由、依赖关系与验收标准）及最终交付总评。",
    },
    RoleDemand {
        key: "designer",
        title: "界面与交互",
        specialty: "designer",
        cap_keywords: &["视觉审美", "需求理解", "深度推理", "中文理解"],
        default_perm: "workspace-write",
        default_effort: "high",
        color: "#4f46e5",
        prefer_distinct_from: None,
        responsibility: "负责视觉层级、同心圆角、配色克制、响应式布局与交互反馈动效，打造无 AI 模板味的成品界面壳层。",
        deliverables: "完整的页面结构、设计 token / 样式表、交互状态规范与无错位组件。",
    },
    RoleDemand {
        key: "coder",
        title: "核心代码开发",
        specialty: "coder",
        cap_keywords: &["核心编码", "复杂重构", "代码生成", "自主执行", "沙箱执行"],
        default_perm: "workspace-write",
        default_effort: "high",
        color: "#0f766e",
        prefer_distinct_from: Some("pm"),
        responsibility: "负责核心业务逻辑、状态机、数据处理与关键算法实现，保证代码高内聚低耦合、无 TODO 占位与假交互。",
        deliverables: "完整可运行的核心源码模块、真实事件绑定与异常处理。",
    },
    RoleDemand {
        key: "coder_2",
        title: "并行模块开发",
        specialty: "coder",
        cap_keywords: &["工具链调用", "核心编码", "多模型路由", "工程落地", "代码实现"],
        default_perm: "workspace-write",
        default_effort: "medium",
        color: "#0284c7",
        prefer_distinct_from: Some("coder"),
        responsibility: "负责并行功能子模块、工具链集成、持久化存储与辅助交互组件，严格遵守共享接口契约避免文件覆盖。",
        deliverables: "独立无冲突的子模块源码与边界用例处理。",
    },
    RoleDemand {
        key: "integrator",
        title: "集成与打磨",
        specialty: "integrator",
        cap_keywords: &["视觉审美", "复杂重构", "工具链调用", "需求理解"],
        default_perm: "workspace-write",
        default_effort: "medium",
        color: "#059669",
        prefer_distinct_from: None,
        responsibility: "负责串联各并行模块的导入导出、DOM ID、样式一致性与端到端联调，消除断链和体验割裂。",
        deliverables: "开箱即可运行演示的完整集成成品。",
    },
    RoleDemand {
        key: "qa",
        title: "测试与验收",
        specialty: "qa",
        cap_keywords: &["代码审计", "深度推理", "需求理解", "视觉审美", "深度思考链"],
        default_perm: "read-only",
        default_effort: "high",
        color: "#b45309",
        prefer_distinct_from: Some("coder"),
        responsibility: "独立审查真实落盘代码、静态引用、构建测试日志与交互边界，给出严格评分、缺陷定位与可执行修复指引。",
        deliverables: "结构化 QA 验收报告、问题严重级清单与定向修复建议。",
    },
];

fn select_roles_for_preset(preset: &str) -> Vec<&'static RoleDemand<'static>> {
    let keys: &[&str] = match preset {
        "minimal" => &["pm", "coder"],
        "refactor" => &["pm", "coder", "qa"],
        "full" => &["pm", "designer", "coder", "coder_2", "integrator", "qa"],
        _ => &["pm", "designer", "coder", "qa"], // crisp 4-role standard default
    };
    keys.iter()
        .filter_map(|k| ALL_ROLE_DEMANDS.iter().find(|r| r.key == *k))
        .collect()
}

fn pick_default_effort_for_model(prov: &AgentProvider, model_slug: &str, fallback: &str) -> String {
    if let Some(m) = prov.models.iter().find(|m| m.slug == model_slug)
        && !m.supported_efforts.is_empty()
    {
        if m.supported_efforts.iter().any(|e| e == fallback) {
            return fallback.to_string();
        }
        if !m.default_effort.is_empty() {
            return m.default_effort.clone();
        }
        return m.supported_efforts[0].clone();
    }
    if let Some(m0) = prov.models.first()
        && !m0.supported_efforts.is_empty()
    {
        if m0.supported_efforts.iter().any(|e| e == fallback) {
            return fallback.to_string();
        }
        if !m0.default_effort.is_empty() {
            return m0.default_effort.clone();
        }
    }
    String::new()
}

/// Dynamically builds an editable role table (Provider + Model + Effort + Permission) from available engines.
pub fn preview_auto_team(
    hub: &Arc<EngineHub>,
    overrides: &HashMap<String, String>,
    preset: &str,
) -> Vec<WishTeamMember> {
    let state = hub.store.state_snapshot();
    let providers = hub.providers_snapshot();

    // Prefer truly USABLE providers first; fall back to installed only when zero are usable.
    let mut avail_providers: Vec<AgentProvider> = providers
        .iter()
        .filter(|p| p.usable && p.protocol != ProviderProtocol::Shell)
        .cloned()
        .collect();
    if avail_providers.is_empty() {
        avail_providers = providers
            .iter()
            .filter(|p| p.available && p.protocol != ProviderProtocol::Shell)
            .cloned()
            .collect();
    }
    if avail_providers.is_empty() {
        avail_providers = providers
            .iter()
            .filter(|p| p.protocol != ProviderProtocol::Shell)
            .take(4)
            .cloned()
            .collect();
    }

    let roles = select_roles_for_preset(preset);
    let mut chosen_map: HashMap<String, String> = HashMap::new();
    let mut team = Vec::new();

    for role in roles {
        if let Some(ov_id) = overrides.get(role.key).filter(|s| !s.trim().is_empty())
            && let Ok((per, prov)) = hub.resolve_persona_and_provider(ov_id)
        {
            let model = if !per.model.is_empty() {
                per.model.clone()
            } else {
                prov.default_model.clone()
            };
            let effort = if !per.effort.is_empty() {
                per.effort.clone()
            } else {
                pick_default_effort_for_model(&prov, &model, role.default_effort)
            };
            chosen_map.insert(role.key.to_string(), prov.id.clone());
            team.push(WishTeamMember {
                role_key: role.key.to_string(),
                role_title: role.title.to_string(),
                is_leader: role.key == "pm",
                persona_id: per.id,
                persona_name: if !model.is_empty() {
                    format!("{} · {}", prov.id, model)
                } else {
                    prov.name.clone()
                },
                provider_id: prov.id,
                model,
                effort,
                permission_mode: role.default_perm.to_string(),
                enable_plugins: true,
                selected_plugins: vec![],
                responsibility: role.responsibility.to_string(),
                deliverables: role.deliverables.to_string(),
                owned_paths: vec![],
                system_prompt: per.system_prompt,
                color: role.color.to_string(),
                rationale: "手动指定".into(),
            });
            continue;
        }

        let avoid_prov = role
            .prefer_distinct_from
            .and_then(|rk| chosen_map.get(rk))
            .cloned();

        let best = avail_providers.iter().max_by_key(|prov| {
            let mut score: i32 = 0;
            if prov.available {
                score += 50;
            }
            if state
                .personas
                .iter()
                .any(|p| p.provider_id == prov.id && p.specialties.iter().any(|s| s == role.specialty))
            {
                score += 35;
            }
            for kw in role.cap_keywords {
                if prov.capabilities.iter().any(|c| c.contains(kw)) {
                    score += 12;
                }
            }
            if let Some(ref av) = avoid_prov
                && &prov.id != av
            {
                score += 28;
            }
            if matches!(role.key, "coder" | "coder_2" | "designer" | "integrator")
                && prov.protocol == ProviderProtocol::Cli
            {
                score += 14;
            }
            score
        });

        if let Some(prov) = best {
            chosen_map.insert(role.key.to_string(), prov.id.clone());
            let matched_persona = state
                .personas
                .iter()
                .find(|p| p.provider_id == prov.id)
                .cloned();
            // When only 1 provider is usable (e.g. agy), use contrasting models across design vs coding roles
            let mut model = if !prov.default_model.is_empty() {
                prov.default_model.clone()
            } else {
                prov.models
                    .iter()
                    .find(|m| !m.slug.is_empty())
                    .map(|m| m.slug.clone())
                    .unwrap_or_default()
            };
            if avail_providers.len() == 1
                && matches!(role.key, "coder" | "coder_2" | "qa")
                && let Some(alt) = prov.models.iter().find(|m| {
                    !m.slug.is_empty()
                        && m.slug != model
                        && (m.slug.contains("claude") || m.slug.contains("gpt"))
                })
            {
                model = alt.slug.clone();
            }
            let effort = pick_default_effort_for_model(prov, &model, role.default_effort);
            let display = if !model.is_empty() {
                format!("{} / {}", prov.id, model)
            } else {
                prov.name.clone()
            };
            team.push(WishTeamMember {
                role_key: role.key.to_string(),
                role_title: role.title.to_string(),
                is_leader: role.key == "pm",
                persona_id: matched_persona
                    .as_ref()
                    .map(|p| p.id.clone())
                    .unwrap_or_else(|| prov.id.clone()),
                persona_name: display,
                provider_id: prov.id.clone(),
                model,
                effort,
                permission_mode: role.default_perm.to_string(),
                enable_plugins: true,
                selected_plugins: vec![],
                responsibility: role.responsibility.to_string(),
                deliverables: role.deliverables.to_string(),
                owned_paths: vec![],
                system_prompt: String::new(),
                color: role.color.to_string(),
                rationale: prov.capabilities.iter().take(2).cloned().collect::<Vec<_>>().join(" · "),
            });
        }
    }

    team
}

/// Resolves a WishTeamMember directly to its concrete Provider, Model, Effort, Permission & SystemPrompt.
/// Never discards user-selected provider_id, model, or effort!
fn resolve_member_request(
    hub: &Arc<EngineHub>,
    member: &WishTeamMember,
    fallback_perm: &str,
) -> Result<(AgentProvider, String, String, String, String)> {
    let providers = hub.providers_snapshot();
    let provider = providers
        .iter()
        .find(|p| p.id == member.provider_id)
        .cloned()
        .or_else(|| {
            hub.resolve_persona_and_provider(&member.persona_id)
                .ok()
                .map(|(_, pr)| pr)
        })
        .ok_or_else(|| anyhow!("未找到可用引擎 Provider: {}", member.provider_id))?;

    let model = if !member.model.trim().is_empty() {
        member.model.trim().to_string()
    } else {
        provider.default_model.clone()
    };
    let effort = member.effort.trim().to_string();
    let perm = if !member.permission_mode.trim().is_empty() {
        member.permission_mode.trim().to_string()
    } else {
        fallback_perm.to_string()
    };
    let sys = member.system_prompt.clone();
    Ok((provider, model, effort, perm, sys))
}

fn sanitize_team(hub: &Arc<EngineHub>, raw: Vec<WishTeamMember>) -> Vec<WishTeamMember> {
    let providers = hub.providers_snapshot();
    let mut cleaned: Vec<WishTeamMember> = raw
        .into_iter()
        .enumerate()
        .filter(|(_, m)| !m.provider_id.trim().is_empty())
        .map(|(i, mut m)| {
            if m.role_key.trim().is_empty() {
                m.role_key = format!("role_{}", i + 1);
            }
            if m.role_title.trim().is_empty() {
                m.role_title = format!("角色 {}", i + 1);
            }
            let prov_name = providers
                .iter()
                .find(|p| p.id == m.provider_id)
                .map(|p| p.name.clone())
                .unwrap_or_else(|| m.provider_id.clone());
            m.persona_name = if !m.model.trim().is_empty() {
                format!("{} / {}", m.provider_id, m.model.trim())
            } else {
                prov_name
            };
            if m.color.trim().is_empty() {
                m.color = "#3f3f46".into();
            }
            m
        })
        .collect();

    // Enforce exactly 1 explicit Leader: honor the first user-marked leader, else promote `pm` or index 0.
    if !cleaned.is_empty() {
        let leader_idx = cleaned
            .iter()
            .position(|m| m.is_leader)
            .or_else(|| cleaned.iter().position(|m| m.role_key == "pm" || m.role_key == "leader"))
            .unwrap_or(0);
        for (i, m) in cleaned.iter_mut().enumerate() {
            m.is_leader = i == leader_idx;
        }
    }
    cleaned
}

/// Seeds sensible initial standalone teams (Team 1, Team 2) dynamically from real usable providers.
pub fn default_saved_teams(hub: &Arc<EngineHub>) -> Vec<SavedTeam> {
    let empty = HashMap::new();
    let fullstack = preview_auto_team(hub, &empty, "standard");
    let fast_duo = preview_auto_team(hub, &empty, "minimal");
    let now = Some(Utc::now());
    vec![
        SavedTeam {
            id: "team-1".into(),
            name: "团队 1 · 全栈精锐 4 人组".into(),
            description: "Leader + 界面与交互 + 核心代码开发 + 测试与验收，适合完整产品从 0 到 1".into(),
            members: fullstack,
            builtin: false,
            updated_at: now,
        },
        SavedTeam {
            id: "team-2".into(),
            name: "团队 2 · 极速双人突击队".into(),
            description: "Leader + 核心开发双人组，适合工具脚本、快速原型与敏捷修 Bug".into(),
            members: fast_duo,
            builtin: false,
            updated_at: now,
        },
    ]
}

/// Builds a clean, editable visual workflow node graph from a preset and the active team roster.
pub fn default_workflow_nodes(
    preset: &str,
    team: &[WishTeamMember],
    autopilot: bool,
    max_heal_rounds: usize,
) -> Vec<WishWorkflowNode> {
    let leader_key = team
        .iter()
        .find(|m| m.is_leader)
        .or_else(|| team.first())
        .map(|m| m.role_key.clone())
        .unwrap_or_else(|| "pm".into());
    let all_roles: Vec<String> = team.iter().map(|m| m.role_key.clone()).collect();
    let workers: Vec<String> = team
        .iter()
        .filter(|m| m.role_key != leader_key)
        .map(|m| m.role_key.clone())
        .collect();
    let worker_or_all = if workers.is_empty() {
        all_roles.clone()
    } else {
        workers.clone()
    };
    let integrator_key = team
        .iter()
        .find(|m| matches!(m.role_key.as_str(), "integrator" | "designer" | "coder"))
        .map(|m| m.role_key.clone())
        .or_else(|| workers.first().cloned())
        .unwrap_or_else(|| leader_key.clone());
    let qa_key = team
        .iter()
        .find(|m| m.role_key == "qa")
        .map(|m| m.role_key.clone())
        .unwrap_or_else(|| leader_key.clone());
    let coder_key = team
        .iter()
        .find(|m| matches!(m.role_key.as_str(), "coder" | "dev" | "coder_2"))
        .map(|m| m.role_key.clone())
        .or_else(|| workers.first().cloned())
        .unwrap_or_else(|| leader_key.clone());
    let designer_key = team
        .iter()
        .find(|m| matches!(m.role_key.as_str(), "designer" | "frontend" | "ui"))
        .map(|m| m.role_key.clone())
        .or_else(|| workers.first().cloned())
        .unwrap_or_else(|| leader_key.clone());
    let loops = max_heal_rounds.min(5);

    match preset.trim() {
        "parallel_fullstack" => {
            let mut collab_pair = vec![designer_key.clone()];
            if coder_key != designer_key {
                collab_pair.push(coder_key.clone());
            }
            vec![
                WishWorkflowNode {
                    id: "roundtable".into(),
                    name: "圆桌定案与接口契约".into(),
                    kind: "roundtable".into(),
                    enabled: true,
                    depends_on: vec![],
                    granularity: "coarse".into(),
                    leader_authored_prompt: true,
                    participant_roles: all_roles,
                    synthesizer_role: leader_key.clone(),
                    consensus_mode: "single_pass".into(),
                    max_rounds: 3,
                    pause_for_review: !autopilot,
                    instruction: "明确产品原型、前后端数据接口契约与无冲突文件边界".into(),
                    permission_mode: "read-only".into(),
                    ..Default::default()
                },
                WishWorkflowNode {
                    id: "frontend_dev".into(),
                    name: "前端界面并行开发".into(),
                    kind: "agent_step".into(),
                    enabled: true,
                    depends_on: vec!["roundtable".into()],
                    granularity: "standard".into(),
                    leader_authored_prompt: true,
                    assignee_role: designer_key.clone(),
                    participant_roles: vec![designer_key.clone()],
                    instruction: "负责页面视觉、交互壳层与样式文件，与后端/核心逻辑并行开发".into(),
                    permission_mode: "workspace-write".into(),
                    ..Default::default()
                },
                WishWorkflowNode {
                    id: "backend_dev".into(),
                    name: "后端/核心引擎并行开发".into(),
                    kind: "agent_step".into(),
                    enabled: true,
                    depends_on: vec!["roundtable".into()],
                    granularity: "standard".into(),
                    leader_authored_prompt: true,
                    assignee_role: coder_key.clone(),
                    participant_roles: vec![coder_key.clone()],
                    instruction: "负责核心业务逻辑、状态机、数据层与接口实现，与前端并行落盘".into(),
                    permission_mode: "workspace-write".into(),
                    ..Default::default()
                },
                WishWorkflowNode {
                    id: "integrate".into(),
                    name: "前后端汇合联调".into(),
                    kind: "agent_step".into(),
                    enabled: true,
                    depends_on: vec!["frontend_dev".into(), "backend_dev".into()],
                    granularity: "fine".into(),
                    leader_authored_prompt: true,
                    assignee_role: designer_key,
                    participant_roles: collab_pair,
                    instruction: "对接前后端真实数据流、补齐异常状态并打磨交互手感".into(),
                    permission_mode: "workspace-write".into(),
                    ..Default::default()
                },
                WishWorkflowNode {
                    id: "verify".into(),
                    name: "质量检验与回环".into(),
                    kind: "verify_gate".into(),
                    enabled: true,
                    depends_on: vec!["integrate".into()],
                    granularity: "standard".into(),
                    leader_authored_prompt: true,
                    assignee_role: qa_key,
                    permission_mode: "read-only".into(),
                    run_static_checks: true,
                    use_ai_judge: true,
                    min_score: 85,
                    fail_strategy: "by_owner".into(),
                    fix_role: coder_key,
                    goto_node_id: "integrate".into(),
                    max_loops: loops,
                    ..Default::default()
                },
            ]
        }
        "fast" => vec![
            WishWorkflowNode {
                id: "plan".into(),
                name: "Leader 拆解派工".into(),
                kind: "leader_plan".into(),
                enabled: true,
                depends_on: vec![],
                granularity: "coarse".into(),
                leader_authored_prompt: true,
                assignee_role: leader_key.clone(),
                participant_roles: vec![],
                synthesizer_role: String::new(),
                consensus_mode: String::new(),
                max_rounds: 0,
                require_approval: !autopilot,
                instruction: String::new(),
                permission_mode: "read-only".into(),
                run_static_checks: false,
                shell_command: String::new(),
                use_ai_judge: false,
                min_score: 85,
                pass_keyword: String::new(),
                fail_strategy: "stop".into(),
                fix_role: String::new(),
                goto_node_id: String::new(),
                max_loops: 0,
                ..Default::default()
            },
            WishWorkflowNode {
                id: "dev".into(),
                name: "并行模块开发".into(),
                kind: "parallel_dev".into(),
                enabled: true,
                depends_on: vec!["plan".into()],
                granularity: "standard".into(),
                leader_authored_prompt: true,
                assignee_role: String::new(),
                participant_roles: worker_or_all,
                synthesizer_role: String::new(),
                consensus_mode: String::new(),
                max_rounds: 0,
                require_approval: false,
                instruction: String::new(),
                permission_mode: "workspace-write".into(),
                run_static_checks: false,
                shell_command: String::new(),
                use_ai_judge: false,
                min_score: 85,
                pass_keyword: String::new(),
                fail_strategy: "stop".into(),
                fix_role: String::new(),
                goto_node_id: String::new(),
                max_loops: 0,
                ..Default::default()
            },
            WishWorkflowNode {
                id: "verify".into(),
                name: "质量检验与回环".into(),
                kind: "verify_gate".into(),
                enabled: true,
                depends_on: vec!["dev".into()],
                granularity: "standard".into(),
                leader_authored_prompt: true,
                assignee_role: qa_key,
                participant_roles: vec![],
                synthesizer_role: String::new(),
                consensus_mode: String::new(),
                max_rounds: 0,
                require_approval: false,
                instruction: String::new(),
                permission_mode: "read-only".into(),
                run_static_checks: true,
                shell_command: String::new(),
                use_ai_judge: true,
                min_score: 85,
                pass_keyword: String::new(),
                fail_strategy: "by_owner".into(),
                fix_role: coder_key,
                goto_node_id: "dev".into(),
                max_loops: loops,
                ..Default::default()
            },
        ],
        "deep_consensus" => vec![
            WishWorkflowNode {
                id: "roundtable".into(),
                name: "圆桌共议定案".into(),
                kind: "roundtable".into(),
                enabled: true,
                assignee_role: String::new(),
                participant_roles: all_roles,
                synthesizer_role: leader_key.clone(),
                consensus_mode: "unanimous".into(),
                max_rounds: 0,
                require_approval: false,
                instruction: String::new(),
                permission_mode: "read-only".into(),
                run_static_checks: false,
                shell_command: String::new(),
                use_ai_judge: false,
                min_score: 85,
                pass_keyword: String::new(),
                fail_strategy: "stop".into(),
                fix_role: String::new(),
                goto_node_id: String::new(),
                max_loops: 0,
                ..Default::default()
            },
            WishWorkflowNode {
                id: "plan".into(),
                name: "Leader 拆解派工".into(),
                kind: "leader_plan".into(),
                enabled: true,
                assignee_role: leader_key,
                participant_roles: vec![],
                synthesizer_role: String::new(),
                consensus_mode: String::new(),
                max_rounds: 0,
                require_approval: true,
                instruction: String::new(),
                permission_mode: "read-only".into(),
                run_static_checks: false,
                shell_command: String::new(),
                use_ai_judge: false,
                min_score: 85,
                pass_keyword: String::new(),
                fail_strategy: "stop".into(),
                fix_role: String::new(),
                goto_node_id: String::new(),
                max_loops: 0,
                ..Default::default()
            },
            WishWorkflowNode {
                id: "dev".into(),
                name: "并行模块开发".into(),
                kind: "parallel_dev".into(),
                enabled: true,
                assignee_role: String::new(),
                participant_roles: worker_or_all,
                synthesizer_role: String::new(),
                consensus_mode: String::new(),
                max_rounds: 0,
                require_approval: false,
                instruction: String::new(),
                permission_mode: "workspace-write".into(),
                run_static_checks: false,
                shell_command: String::new(),
                use_ai_judge: false,
                min_score: 85,
                pass_keyword: String::new(),
                fail_strategy: "stop".into(),
                fix_role: String::new(),
                goto_node_id: String::new(),
                max_loops: 0,
                ..Default::default()
            },
            WishWorkflowNode {
                id: "integrate".into(),
                name: "集成与联调".into(),
                kind: "agent_step".into(),
                enabled: true,
                assignee_role: integrator_key,
                participant_roles: vec![],
                synthesizer_role: String::new(),
                consensus_mode: String::new(),
                max_rounds: 0,
                require_approval: false,
                instruction: String::new(),
                permission_mode: "workspace-write".into(),
                run_static_checks: false,
                shell_command: String::new(),
                use_ai_judge: false,
                min_score: 85,
                pass_keyword: String::new(),
                fail_strategy: "stop".into(),
                fix_role: String::new(),
                goto_node_id: String::new(),
                max_loops: 0,
                ..Default::default()
            },
            WishWorkflowNode {
                id: "verify".into(),
                name: "严格检验与回环".into(),
                kind: "verify_gate".into(),
                enabled: true,
                assignee_role: qa_key,
                participant_roles: vec![],
                synthesizer_role: String::new(),
                consensus_mode: String::new(),
                max_rounds: 0,
                require_approval: false,
                instruction: String::new(),
                permission_mode: "read-only".into(),
                run_static_checks: true,
                shell_command: String::new(),
                use_ai_judge: true,
                min_score: 90,
                pass_keyword: String::new(),
                fail_strategy: "by_owner".into(),
                fix_role: coder_key,
                goto_node_id: "dev".into(),
                max_loops: loops.max(3),
                ..Default::default()
            },
            WishWorkflowNode {
                id: "human_signoff".into(),
                name: "交付前人工终审".into(),
                kind: "human_gate".into(),
                enabled: true,
                assignee_role: String::new(),
                participant_roles: vec![],
                synthesizer_role: String::new(),
                consensus_mode: String::new(),
                max_rounds: 0,
                require_approval: true,
                instruction: "核对交付文件与验收报告后放行，或填意见打回重做。".into(),
                permission_mode: "read-only".into(),
                run_static_checks: false,
                shell_command: String::new(),
                use_ai_judge: false,
                min_score: 85,
                pass_keyword: String::new(),
                fail_strategy: "goto_node".into(),
                fix_role: String::new(),
                goto_node_id: "dev".into(),
                max_loops: 2,
                ..Default::default()
            },
        ],
        _ => vec![
            WishWorkflowNode {
                id: "roundtable".into(),
                name: "圆桌共议".into(),
                kind: "roundtable".into(),
                enabled: true,
                assignee_role: String::new(),
                participant_roles: all_roles,
                synthesizer_role: leader_key.clone(),
                consensus_mode: "single_pass".into(),
                max_rounds: 4,
                require_approval: false,
                instruction: String::new(),
                permission_mode: "read-only".into(),
                run_static_checks: false,
                shell_command: String::new(),
                use_ai_judge: false,
                min_score: 85,
                pass_keyword: String::new(),
                fail_strategy: "stop".into(),
                fix_role: String::new(),
                goto_node_id: String::new(),
                max_loops: 0,
                ..Default::default()
            },
            WishWorkflowNode {
                id: "plan".into(),
                name: "Leader 拆解派工".into(),
                kind: "leader_plan".into(),
                enabled: true,
                assignee_role: leader_key,
                participant_roles: vec![],
                synthesizer_role: String::new(),
                consensus_mode: String::new(),
                max_rounds: 0,
                require_approval: !autopilot,
                instruction: String::new(),
                permission_mode: "read-only".into(),
                run_static_checks: false,
                shell_command: String::new(),
                use_ai_judge: false,
                min_score: 85,
                pass_keyword: String::new(),
                fail_strategy: "stop".into(),
                fix_role: String::new(),
                goto_node_id: String::new(),
                max_loops: 0,
                ..Default::default()
            },
            WishWorkflowNode {
                id: "dev".into(),
                name: "并行模块开发".into(),
                kind: "parallel_dev".into(),
                enabled: true,
                assignee_role: String::new(),
                participant_roles: worker_or_all,
                synthesizer_role: String::new(),
                consensus_mode: String::new(),
                max_rounds: 0,
                require_approval: false,
                instruction: String::new(),
                permission_mode: "workspace-write".into(),
                run_static_checks: false,
                shell_command: String::new(),
                use_ai_judge: false,
                min_score: 85,
                pass_keyword: String::new(),
                fail_strategy: "stop".into(),
                fix_role: String::new(),
                goto_node_id: String::new(),
                max_loops: 0,
                ..Default::default()
            },
            WishWorkflowNode {
                id: "integrate".into(),
                name: "集成联调".into(),
                kind: "agent_step".into(),
                enabled: true,
                assignee_role: integrator_key,
                participant_roles: vec![],
                synthesizer_role: String::new(),
                consensus_mode: String::new(),
                max_rounds: 0,
                require_approval: false,
                instruction: String::new(),
                permission_mode: "workspace-write".into(),
                run_static_checks: false,
                shell_command: String::new(),
                use_ai_judge: false,
                min_score: 85,
                pass_keyword: String::new(),
                fail_strategy: "stop".into(),
                fix_role: String::new(),
                goto_node_id: String::new(),
                max_loops: 0,
                ..Default::default()
            },
            WishWorkflowNode {
                id: "verify".into(),
                name: "质量检验与回环".into(),
                kind: "verify_gate".into(),
                enabled: true,
                assignee_role: qa_key,
                participant_roles: vec![],
                synthesizer_role: String::new(),
                consensus_mode: String::new(),
                max_rounds: 0,
                require_approval: false,
                instruction: String::new(),
                permission_mode: "read-only".into(),
                run_static_checks: true,
                shell_command: String::new(),
                use_ai_judge: true,
                min_score: 85,
                pass_keyword: String::new(),
                fail_strategy: "by_owner".into(),
                fix_role: coder_key,
                goto_node_id: "dev".into(),
                max_loops: loops,
                ..Default::default()
            },
        ],
    }
}

fn sanitize_workflow_nodes(
    raw: Vec<WishWorkflowNode>,
    team: &[WishTeamMember],
    preset: &str,
    autopilot: bool,
    max_heal_rounds: usize,
) -> Vec<WishWorkflowNode> {
    if raw.is_empty() {
        return default_workflow_nodes(preset, team, autopilot, max_heal_rounds);
    }
    let mut seen = HashSet::new();
    let mut out = Vec::new();
    for (idx, mut n) in raw.into_iter().enumerate() {
        if n.id.trim().is_empty() || !seen.insert(n.id.clone()) {
            n.id = format!("node_{}", idx + 1);
            seen.insert(n.id.clone());
        }
        if n.name.trim().is_empty() {
            n.name = format!("步骤 {}", idx + 1);
        }
        if n.kind.trim().is_empty() {
            n.kind = "agent_step".into();
        }
        n.max_loops = n.max_loops.min(5);
        out.push(n);
    }
    out
}

pub(crate) fn init_node_runs(nodes: &[WishWorkflowNode]) -> Vec<WishWorkflowNodeRun> {
    nodes
        .iter()
        .map(|n| WishWorkflowNodeRun {
            node_id: n.id.clone(),
            node_name: n.name.clone(),
            kind: n.kind.clone(),
            status: if n.enabled {
                "pending".into()
            } else {
                "skipped".into()
            },
            ..Default::default()
        })
        .collect()
}

// ─── Start, Edit Team, Interject & Iterate ───────────────────────────────────

pub fn start_wish(
    hub: &Arc<EngineHub>,
    input: StartWishInput,
) -> Result<(WishRun, JoinHandle<()>)> {
    let prompt = input.wish_prompt.trim().to_string();
    if prompt.is_empty() {
        return Err(anyhow!("请先输入软件开发需求"));
    }

    let team = if !input.team.is_empty() {
        sanitize_team(hub, input.team.clone())
    } else {
        preview_auto_team(hub, &input.role_overrides, "standard")
    };
    if team.is_empty() {
        return Err(anyhow!(
            "当前没有可用的 CLI 或 HTTP 引擎，请先在「编排」页配置至少一个可用 Provider"
        ));
    }

    let wish_id = format!("wish-{}", &uuid::Uuid::new_v4().to_string()[..10]);
    let (project_dir, worktree_branch) = prepare_wish_directory(&prompt, &wish_id, &input)?;
    let title: String = prompt
        .lines()
        .next()
        .unwrap_or("新项目")
        .trim()
        .chars()
        .take(40)
        .collect();

    let now = Utc::now();
    let leader_role_key = team
        .iter()
        .find(|m| m.is_leader)
        .or_else(|| team.first())
        .map(|m| m.role_key.clone())
        .unwrap_or_default();
    let workflow_mode = if input.workflow_mode.trim().eq_ignore_ascii_case("leader_auto") {
        "leader_auto".to_string()
    } else {
        "user_defined".to_string()
    };
    let workflow_name = if !input.workflow_name.trim().is_empty() {
        input.workflow_name.trim().to_string()
    } else if workflow_mode == "leader_auto" {
        "Leader 自主规划中...".into()
    } else {
        match input.workflow_preset.trim() {
            "fast" => "极速 3 节点".into(),
            "deep_consensus" => "深度共识 6 节点".into(),
            _ => "标准 5 节点".into(),
        }
    };
    let (workflow_nodes, node_runs, active_node_id) = if workflow_mode == "leader_auto" {
        (vec![], vec![], String::new())
    } else {
        let wn = sanitize_workflow_nodes(
            input.workflow_nodes.clone(),
            &team,
            &input.workflow_preset,
            input.autopilot,
            input.max_heal_rounds,
        );
        let nr = init_node_runs(&wn);
        let act = wn
            .iter()
            .find(|n| n.enabled)
            .map(|n| n.id.clone())
            .unwrap_or_default();
        (wn, nr, act)
    };

    let run = WishRun {
        id: wish_id.clone(),
        project_id: input.project_id,
        title,
        wish_prompt: prompt,
        iteration: 1,
        project_dir: project_dir.to_string_lossy().to_string(),
        worktree_branch,
        leader_role_key,
        autopilot: input.autopilot,
        max_heal_rounds: input.max_heal_rounds.min(5),
        status: "running".into(),
        phase: "team".into(),
        active_node_id,
        waiting_gate_reason: String::new(),
        workflow_mode,
        workflow_name,
        workflow_rationale: String::new(),
        workflow_nodes,
        node_runs,
        team,
        blueprint: None,
        messages: vec![],
        modules: vec![],
        qa_rounds: vec![],
        deliverable_files: vec![],
        preview_entry: String::new(),
        boss_notes: vec![],
        total_input_tokens: 0,
        total_output_tokens: 0,
        total_elapsed_ms: 0,
        error: String::new(),
        created_at: now,
        updated_at: now,
        finished_at: None,
    };

    hub.store.save_wish_run(&run)?;
    hub.emit(StreamEvent::WishUpdated { run: Box::new(run.clone()) });

    let hub_c = Arc::clone(hub);
    let live = Arc::new(Mutex::new(run.clone()));
    let cancel_rx = hub.register_cancel(&wish_id);

    let handle = tokio::spawn(async move {
        let started = Instant::now();
        run_wish_pipeline(hub_c.clone(), live.clone(), cancel_rx, None).await;
        hub_c.clear_cancel(&wish_id);
        let final_run = {
            let mut g = live.lock().unwrap();
            g.total_elapsed_ms += started.elapsed().as_millis() as u64;
            g.updated_at = Utc::now();
            let _ = hub_c.store.save_wish_run(&g);
            g.clone()
        };
        hub_c.emit(StreamEvent::WishUpdated { run: Box::new(final_run) });
    });

    Ok((run, handle))
}

/// Allows updating any Wish project's team roles, models, efforts & permissions anytime (e.g. before next iteration).
pub fn update_wish_team(
    hub: &Arc<EngineHub>,
    wish_id: &str,
    team: Vec<WishTeamMember>,
) -> Result<WishRun> {
    let cleaned = sanitize_team(hub, team);
    if cleaned.is_empty() {
        return Err(anyhow!("团队至少需要保留一个角色"));
    }
    let mut run = hub.store.load_wish_run(wish_id)?;
    run.leader_role_key = cleaned
        .iter()
        .find(|m| m.is_leader)
        .or_else(|| cleaned.first())
        .map(|m| m.role_key.clone())
        .unwrap_or_default();
    run.team = cleaned;
    run.updated_at = Utc::now();
    hub.store.save_wish_run(&run)?;
    hub.emit(StreamEvent::WishUpdated { run: Box::new(run.clone()) });
    Ok(run)
}

/// Allows user (or Leader) to reassign any dispatched module/task to another team Worker
/// (e.g. during the Leader Dispatch confirmation gate before parallel execution).
pub fn reassign_wish_module(
    hub: &Arc<EngineHub>,
    wish_id: &str,
    module_id: &str,
    owner_role: &str,
) -> Result<WishRun> {
    let mut run = hub.store.load_wish_run(wish_id)?;
    let member = run
        .team
        .iter()
        .find(|m| m.role_key == owner_role)
        .cloned()
        .ok_or_else(|| anyhow!("未找到目标角色: {}", owner_role))?;
    let mod_slot = run
        .modules
        .iter_mut()
        .find(|m| m.id == module_id)
        .ok_or_else(|| anyhow!("未找到任务模块: {}", module_id))?;

    mod_slot.owner_role = member.role_key.clone();
    mod_slot.persona_id = member.persona_id.clone();
    mod_slot.persona_name = member.persona_name.clone();
    mod_slot.provider_id = member.provider_id.clone();
    mod_slot.model = member.model.clone();
    mod_slot.effort = member.effort.clone();
    mod_slot.permission_mode = member.permission_mode.clone();
    mod_slot.enable_plugins = member.enable_plugins;
    mod_slot.selected_plugins = member.selected_plugins.clone();
    mod_slot.responsibility = member.responsibility.clone();
    mod_slot.deliverables = member.deliverables.clone();
    mod_slot.system_prompt = member.system_prompt.clone();
    if !mod_slot.assign_reason.contains("人工改派") {
        mod_slot.assign_reason = format!("已人工改派给「{}」执行", member.role_title);
    }

    run.updated_at = Utc::now();
    hub.store.save_wish_run(&run)?;
    hub.emit(StreamEvent::WishUpdated { run: Box::new(run.clone()) });
    Ok(run)
}

/// Allows editing Leader's custom-authored prompt on any module before or between executions.
pub fn update_wish_module_prompt(
    hub: &Arc<EngineHub>,
    wish_id: &str,
    module_id: &str,
    worker_prompt: &str,
) -> Result<WishRun> {
    let mut run = hub.store.load_wish_run(wish_id)?;
    let mod_slot = run
        .modules
        .iter_mut()
        .find(|m| m.id == module_id)
        .ok_or_else(|| anyhow!("未找到任务模块: {}", module_id))?;
    mod_slot.worker_prompt = worker_prompt.trim().to_string();
    run.updated_at = Utc::now();
    hub.store.save_wish_run(&run)?;
    hub.emit(StreamEvent::WishUpdated {
        run: Box::new(run.clone()),
    });
    Ok(run)
}

/// Resumes/retries a failed or cancelled run cleanly from the first non-passed workflow node.
pub fn retry_wish(hub: &Arc<EngineHub>, wish_id: &str) -> Result<(WishRun, JoinHandle<()>)> {
    let mut run = hub.store.load_wish_run(wish_id)?;
    if run.status == "running" || run.status == "waiting_approval" {
        return Err(anyhow!("当前任务仍在运行中"));
    }
    run.status = "running".into();
    run.error.clear();
    run.waiting_gate_reason.clear();
    run.finished_at = None;
    for nr in &mut run.node_runs {
        if nr.status == "failed" || nr.status == "running" || nr.status == "waiting_gate" {
            nr.status = "pending".into();
        }
    }
    for m in &mut run.modules {
        if m.status == "failed" || m.status == "running" {
            m.status = "pending".into();
            m.error.clear();
        }
    }
    run.updated_at = Utc::now();
    hub.store.save_wish_run(&run)?;
    hub.emit(StreamEvent::WishUpdated {
        run: Box::new(run.clone()),
    });

    let hub_c = Arc::clone(hub);
    let wid = run.id.clone();
    let live = Arc::new(Mutex::new(run.clone()));
    let cancel_rx = hub.register_cancel(&wid);

    let handle = tokio::spawn(async move {
        let started = Instant::now();
        run_wish_pipeline(hub_c.clone(), live.clone(), cancel_rx, None).await;
        hub_c.clear_cancel(&wid);
        let final_run = {
            let mut g = live.lock().unwrap();
            g.total_elapsed_ms += started.elapsed().as_millis() as u64;
            g.updated_at = Utc::now();
            let _ = hub_c.store.save_wish_run(&g);
            g.clone()
        };
        hub_c.emit(StreamEvent::WishUpdated {
            run: Box::new(final_run),
        });
    });

    Ok((run, handle))
}

pub fn iterate_wish(
    hub: &Arc<EngineHub>,
    wish_id: &str,
    input: IterateWishInput,
) -> Result<(WishRun, JoinHandle<()>)> {
    let follow = input.prompt.trim().to_string();
    if follow.is_empty() {
        return Err(anyhow!("请输入本轮迭代的新要求"));
    }

    let mut run = hub.store.load_wish_run(wish_id)?;
    if run.status == "running" || run.status == "waiting_approval" {
        return Err(anyhow!("当前任务仍在运行，请等待完成或直接插入实时指导"));
    }

    run.iteration += 1;
    run.status = "running".into();
    run.phase = "roundtable".into();
    run.error.clear();
    run.waiting_gate_reason.clear();
    run.finished_at = None;
    if run.workflow_nodes.is_empty() {
        run.workflow_nodes = default_workflow_nodes(
            "standard",
            &run.team,
            run.autopilot,
            run.max_heal_rounds,
        );
    }
    run.node_runs = init_node_runs(&run.workflow_nodes);
    run.active_node_id = run
        .workflow_nodes
        .iter()
        .find(|n| n.enabled)
        .map(|n| n.id.clone())
        .unwrap_or_default();
    run.boss_notes.push(format!("[迭代 #{}] {}", run.iteration, follow));
    run.messages.push(WishMessage {
        id: format!("wm-{}", &uuid::Uuid::new_v4().to_string()[..8]),
        phase: "roundtable".into(),
        node_id: String::new(),
        round: run.iteration,
        speaker_role: "发起人".into(),
        speaker_name: "迭代需求".into(),
        provider_id: String::new(),
        color: "#18181b".into(),
        kind: "boss_note".into(),
        reply_to: "@全体成员".into(),
        content: format!("**第 {} 轮迭代需求**\n{}", run.iteration, follow),
        thinking: String::new(),
        dispatched_prompt: String::new(),
        elapsed_ms: 0,
        created_at: Utc::now(),
    });
    run.updated_at = Utc::now();
    hub.store.save_wish_run(&run)?;
    hub.emit(StreamEvent::WishUpdated { run: Box::new(run.clone()) });

    let hub_c = Arc::clone(hub);
    let wid = run.id.clone();
    let live = Arc::new(Mutex::new(run.clone()));
    let cancel_rx = hub.register_cancel(&wid);

    let handle = tokio::spawn(async move {
        let started = Instant::now();
        run_wish_pipeline(hub_c.clone(), live.clone(), cancel_rx, Some(follow)).await;
        hub_c.clear_cancel(&wid);
        let final_run = {
            let mut g = live.lock().unwrap();
            g.total_elapsed_ms += started.elapsed().as_millis() as u64;
            g.updated_at = Utc::now();
            let _ = hub_c.store.save_wish_run(&g);
            g.clone()
        };
        hub_c.emit(StreamEvent::WishUpdated { run: Box::new(final_run) });
    });

    Ok((run, handle))
}

pub fn add_boss_note(hub: &Arc<EngineHub>, wish_id: &str, note: &str) -> Result<WishRun> {
    let trimmed = note.trim();
    if trimmed.is_empty() {
        return Err(anyhow!("指导意见不能为空"));
    }
    let mut run = hub.store.load_wish_run(wish_id)?;
    run.boss_notes.push(trimmed.to_string());
    run.messages.push(WishMessage {
        id: format!("wm-{}", &uuid::Uuid::new_v4().to_string()[..8]),
        phase: run.phase.clone(),
        node_id: run.active_node_id.clone(),
        round: run.iteration,
        speaker_role: "发起人".into(),
        speaker_name: "实时指导".into(),
        provider_id: String::new(),
        color: "#18181b".into(),
        kind: "boss_note".into(),
        reply_to: "@全体成员".into(),
        content: trimmed.to_string(),
        thinking: String::new(),
        dispatched_prompt: String::new(),
        elapsed_ms: 0,
        created_at: Utc::now(),
    });
    run.updated_at = Utc::now();
    hub.store.save_wish_run(&run)?;
    hub.emit(StreamEvent::WishUpdated { run: Box::new(run.clone()) });
    Ok(run)
}

fn prepare_wish_directory(
    prompt: &str,
    wish_id: &str,
    input: &StartWishInput,
) -> Result<(PathBuf, String)> {
    let base = if !input.output_base_dir.trim().is_empty() {
        PathBuf::from(input.output_base_dir.trim())
    } else {
        dirs::document_dir()
            .or_else(dirs::home_dir)
            .unwrap_or_else(|| PathBuf::from("."))
            .join("Quorum-Projects")
    };

    let slug: String = prompt
        .chars()
        .filter(|c| c.is_ascii_alphanumeric() || *c == '-' || *c == '_')
        .take(18)
        .collect::<String>()
        .to_ascii_lowercase();
    let short_id = &wish_id[wish_id.len().saturating_sub(6)..];
    let wt_label = if slug.is_empty() {
        format!("build-{}", short_id)
    } else {
        format!("{}-{}", slug, short_id)
    };

    // Isolated Git Worktree sandbox directly on the active Git repository!
    if input.use_worktree && !input.output_base_dir.trim().is_empty() {
        let base_str = base.to_string_lossy().to_string();
        if let Ok(wt) = worktree::create(&base_str, &wt_label) {
            return Ok((PathBuf::from(wt.path), wt.branch));
        }
    }

    let target = if input.use_existing_dir && !input.output_base_dir.trim().is_empty() {
        base
    } else {
        let folder = if slug.is_empty() {
            format!("app-{}", short_id)
        } else {
            format!("{}-{}", slug, short_id)
        };
        base.join(folder)
    };

    std::fs::create_dir_all(&target)?;
    if !target.join(".git").exists() {
        let dir_str = target.to_string_lossy().to_string();
        let _ = git::run_git(&dir_str, &["init"]);
    }
    Ok((target, String::new()))
}

// ─── Core Free-Form Node Workflow Entrypoint ─────────────────────────────────

async fn run_wish_pipeline(
    hub: Arc<EngineHub>,
    live: Arc<Mutex<WishRun>>,
    cancel_rx: tokio::sync::watch::Receiver<bool>,
    delta_wish: Option<String>,
) {
    crate::engine::wish_graph::run_workflow_graph(hub, live, cancel_rx, delta_wish).await;
}

// ─── Helper Execution & Parsing Primitives ───────────────────────────────────

/// Assembles the explicit Role Contract injected into EVERY multi-agent invocation so each AI
/// knows its exact role boundary, expected deliverables, owned file paths, teammate boundaries,
/// allowed official plugins/MCP, and project AGENTS.md rules.
fn build_role_contract_system_prompt(
    member: &WishTeamMember,
    team: &[WishTeamMember],
    provider: &AgentProvider,
    cwd: &str,
) -> String {
    let mut parts: Vec<String> = Vec::new();
    parts.push(format!("【岗位分工契约 · {} (`{}`)】", member.role_title, member.role_key));
    if !member.responsibility.trim().is_empty() {
        parts.push(format!("- 核心职责边界：{}", member.responsibility.trim()));
    }
    if !member.deliverables.trim().is_empty() {
        parts.push(format!("- 预期交付成果：{}", member.deliverables.trim()));
    }
    if !member.owned_paths.is_empty() {
        parts.push(format!(
            "- 管辖目录/文件范围（避免越界修改其他成员文件）：{}",
            member.owned_paths.join(", ")
        ));
    }

    if !member.enable_plugins {
        parts.push("- 官方插件 / MCP：当前角色已关闭外部插件调用。".into());
    } else if !member.selected_plugins.is_empty() {
        parts.push(format!(
            "- 允许优先使用的官方插件 / MCP：{}",
            member.selected_plugins.join(", ")
        ));
    } else {
        let enabled: Vec<String> = provider
            .installed_plugins
            .iter()
            .filter(|pl| pl.enabled)
            .map(|pl| pl.name.clone())
            .collect();
        if !enabled.is_empty() {
            parts.push(format!(
                "- 本机可用官方插件 / MCP：{}",
                enabled.join(", ")
            ));
        }
    }

    if !team.is_empty() {
        let peers: Vec<String> = team
            .iter()
            .map(|t| {
                let me_tag = if t.role_key == member.role_key { "（你）" } else { "" };
                let r = if t.responsibility.trim().is_empty() {
                    String::new()
                } else {
                    format!("：{}", clip(t.responsibility.trim(), 60))
                };
                format!("  - {}{}{}", t.role_title, me_tag, r)
            })
            .collect();
        parts.push(format!(
            "- 团队其余角色分工（请专注自身职责并清晰对接上下游）：\n{}",
            peers.join("\n")
        ));
    }

    if !cwd.trim().is_empty() {
        let spec = git::read_project_spec(cwd);
        if !spec.trim().is_empty() {
            parts.push(format!("【项目规范 AGENTS.md】\n{}", clip(spec.trim(), 2000)));
        }
    }

    if !member.system_prompt.trim().is_empty() {
        parts.push(format!("【自定义补充规则】\n{}", member.system_prompt.trim()));
    }
    parts.join("\n")
}

#[allow(clippy::too_many_arguments)]
pub(crate) async fn invoke_roundtable_speaker(
    hub: &Arc<EngineHub>,
    live: &Arc<Mutex<WishRun>>,
    member: &WishTeamMember,
    team: &[WishTeamMember],
    phase: &str,
    node_id: &str,
    round: usize,
    kind: &str,
    reply_to: &str,
    prompt: &str,
    fallback_perm: &str,
    cancel_rx: tokio::sync::watch::Receiver<bool>,
) -> Result<String> {
    let (provider, model, effort, perm, _raw_sys) =
        resolve_member_request(hub, member, fallback_perm)?;
    let (wish_id, cwd) = {
        let g = live.lock().unwrap();
        (g.id.clone(), g.project_dir.clone())
    };
    let system_prompt = build_role_contract_system_prompt(member, team, &provider, &cwd);
    let dispatched_full = format!("{}\n\n---\n\n{}", system_prompt, prompt);

    let speaker_label = if !model.is_empty() {
        if !effort.is_empty() {
            format!("{} / {} · {}", provider.id, model, effort)
        } else {
            format!("{} / {}", provider.id, model)
        }
    } else {
        provider.name.clone()
    };

    let msg_id = format!("wm-{}", &uuid::Uuid::new_v4().to_string()[..10]);
    let msg = WishMessage {
        id: msg_id.clone(),
        phase: phase.to_string(),
        node_id: node_id.to_string(),
        round,
        speaker_role: member.role_title.clone(),
        speaker_name: speaker_label,
        provider_id: provider.id.clone(),
        color: member.color.clone(),
        kind: kind.to_string(),
        reply_to: reply_to.to_string(),
        content: String::new(),
        thinking: String::new(),
        dispatched_prompt: clip(&dispatched_full, 16_000),
        elapsed_ms: 0,
        created_at: Utc::now(),
    };
    {
        let mut g = live.lock().unwrap();
        g.messages.push(msg);
        g.updated_at = Utc::now();
        let _ = hub.store.save_wish_run(&g);
        hub.emit(StreamEvent::WishUpdated { run: Box::new(g.clone()) });
    }

    let eff_perm = if phase == "roundtable" {
        "read-only".to_string()
    } else {
        perm
    };

    let started_all = Instant::now();
    let mut last_err = anyhow!("未知执行错误");
    for attempt in 1..=2usize {
        if *cancel_rx.borrow() {
            last_err = anyhow!("任务已被用户取消");
            break;
        }
        if attempt > 1 {
            // Reset partial content before clean retry
            if let Ok(mut g) = live.lock()
                && let Some(m) = g.messages.iter_mut().find(|x| x.id == msg_id)
            {
                m.content.clear();
            }
            tokio::time::sleep(std::time::Duration::from_millis(1200)).await;
        }

        let req = RunRequest {
            provider: provider.clone(),
            cwd: cwd.clone(),
            prompt: prompt.to_string(),
            system_prompt: system_prompt.clone(),
            messages: vec![],
            model: model.clone(),
            effort: effort.clone(),
            permission_mode: eff_perm.clone(),
            enable_plugins: member.enable_plugins,
            session_id: String::new(),
            temperature: None,
            extra_env: HashMap::new(),
        };

        let hub_e = Arc::clone(hub);
        let live_e = Arc::clone(live);
        let wid_e = wish_id.clone();
        let mid_e = msg_id.clone();
        let emit = Arc::new(move |d: RunDelta| match d {
            RunDelta::Text(t) => {
                if let Ok(mut g) = live_e.lock()
                    && let Some(m) = g.messages.iter_mut().find(|x| x.id == mid_e)
                {
                    m.content.push_str(&t);
                }
                hub_e.emit(StreamEvent::WishMessageDelta {
                    wish_id: wid_e.clone(),
                    message_id: mid_e.clone(),
                    channel: "text".into(),
                    delta: t,
                });
            }
            RunDelta::ReplaceText(t) => {
                if let Ok(mut g) = live_e.lock()
                    && let Some(m) = g.messages.iter_mut().find(|x| x.id == mid_e)
                {
                    m.content = t.clone();
                }
                hub_e.emit(StreamEvent::WishMessageDelta {
                    wish_id: wid_e.clone(),
                    message_id: mid_e.clone(),
                    channel: "replace_text".into(),
                    delta: t,
                });
            }
            RunDelta::Thinking(t) => {
                if let Ok(mut g) = live_e.lock()
                    && let Some(m) = g.messages.iter_mut().find(|x| x.id == mid_e)
                {
                    m.thinking.push_str(&t);
                }
            }
            _ => {}
        });

        match hub.runner.execute(req, cancel_rx.clone(), emit).await {
            Ok(out) if !out.final_text.trim().is_empty() => {
                let mut g = live.lock().unwrap();
                g.total_input_tokens += out.input_tokens;
                g.total_output_tokens += out.output_tokens;
                if let Some(m) = g.messages.iter_mut().find(|x| x.id == msg_id) {
                    m.content = out.final_text.clone();
                    if !out.thinking.is_empty() {
                        m.thinking = out.thinking.clone();
                    }
                    m.elapsed_ms = out.elapsed_ms;
                }
                g.updated_at = Utc::now();
                let _ = hub.store.save_wish_run(&g);
                hub.emit(StreamEvent::WishUpdated { run: Box::new(g.clone()) });
                return Ok(out.final_text);
            }
            Ok(out) => {
                last_err = anyhow!(
                    "{} 返回空内容 (exit {})",
                    provider.name,
                    out.exit_code
                );
            }
            Err(e) => {
                last_err = e;
            }
        }
    }

    // Never leave the UI bubble frozen on "思考输出中...": surface exact error!
    let err_str = last_err.to_string();
    {
        let mut g = live.lock().unwrap();
        if let Some(m) = g.messages.iter_mut().find(|x| x.id == msg_id) {
            m.content = format!("[执行失败] {}", err_str);
            m.elapsed_ms = started_all.elapsed().as_millis() as u64;
        }
        g.updated_at = Utc::now();
        let _ = hub.store.save_wish_run(&g);
        hub.emit(StreamEvent::WishUpdated { run: Box::new(g.clone()) });
    }
    Err(last_err)
}

#[allow(clippy::too_many_arguments)]
pub(crate) async fn execute_wish_module(
    hub: &Arc<EngineHub>,
    wish_id: &str,
    project_dir: &str,
    original_wish: &str,
    delta_wish: Option<&str>,
    blueprint: &WishBlueprint,
    module: &WishModule,
    team: &[WishTeamMember],
    blackboard: &HashMap<String, String>,
    boss_notes: &str,
    cancel_rx: tokio::sync::watch::Receiver<bool>,
) -> Result<(WishModule, u64, u64)> {
    let role_member = team
        .iter()
        .find(|m| m.role_key == module.owner_role)
        .cloned()
        .unwrap_or_else(|| WishTeamMember {
            role_key: module.owner_role.clone(),
            role_title: module.title.clone(),
            is_leader: false,
            persona_id: module.persona_id.clone(),
            persona_name: module.persona_name.clone(),
            provider_id: module.provider_id.clone(),
            model: module.model.clone(),
            effort: module.effort.clone(),
            permission_mode: module.permission_mode.clone(),
            enable_plugins: module.enable_plugins,
            selected_plugins: module.selected_plugins.clone(),
            responsibility: module.responsibility.clone(),
            deliverables: module.deliverables.clone(),
            owned_paths: module.target_files.clone(),
            system_prompt: module.system_prompt.clone(),
            color: String::new(),
            rationale: String::new(),
        });
    let (provider, model, effort, perm, _raw_sys) =
        resolve_member_request(hub, &role_member, "workspace-write")?;
    let system_prompt = build_role_contract_system_prompt(&role_member, team, &provider, project_dir);

    let upstream_ctx = if module.depends_on.is_empty() {
        "（首层基础模块）".to_string()
    } else {
        module
            .depends_on
            .iter()
            .filter_map(|d| blackboard.get(d).cloned())
            .collect::<Vec<_>>()
            .join("\n\n")
    };

    let prompt = if !module.worker_prompt.trim().is_empty() {
        format!(
            "【由团队 Leader 亲笔下发的专属开发提示词 · 模块 {} (`{}`)】\n{}\n\n【工作环境与上下文】\n- 项目：{}（工作目录：`{}`）\n- 技术栈：{} | 入口文件：{}\n- 目标文件：{}\n- 共享契约：{}\n- 上游已完成模块：\n{}\n{}\n\n【落盘要求】\n1. 严格交付完整可运行代码，禁止 `// TODO` 或空壳占位；\n2. 本地 CLI 请直接写入磁盘文件；纯 HTTP 模型请用 ```ext:relative/path 输出完整文件内容。",
            module.title,
            module.id,
            module.worker_prompt.trim(),
            blueprint.project_name,
            project_dir,
            blueprint.tech_stack,
            blueprint.entry_file,
            module.target_files.join(", "),
            blueprint.architecture_notes,
            upstream_ctx,
            boss_notes,
        )
    } else {
        format!(
            "你正在协同开发项目「{}」（目录：`{}`），负责实现模块：**{} (`{}`)**。\n\n【目标需求】\n{}\n{}\n\n【技术架构】\n- 技术栈：{}\n- 入口文件：{}\n- 共享契约：{}\n\n【上游已完成模块】\n{}\n\n【本模块职责】\n- 说明：{}\n- 目标文件：{}\n- 接口契约：{}\n- 验收标准：{}\n\n【要求】\n1. 输出完整可运行代码，禁止 `// TODO` 或假按钮；\n2. 本地 CLI 请直接写盘；纯 HTTP 模型请按 ```ext:relative/path 输出完整文件内容。",
            blueprint.project_name,
            project_dir,
            module.title,
            module.id,
            delta_wish.unwrap_or(original_wish),
            boss_notes,
            blueprint.tech_stack,
            blueprint.entry_file,
            blueprint.architecture_notes,
            upstream_ctx,
            module.description,
            module.target_files.join(", "),
            module.contract,
            module.acceptance_criteria,
        )
    };
    let dispatched_full = format!("{}\n\n---\n\n{}", system_prompt, prompt);

    let req = RunRequest {
        provider: provider.clone(),
        cwd: project_dir.to_string(),
        prompt,
        system_prompt,
        messages: vec![],
        model: model.clone(),
        effort: effort.clone(),
        permission_mode: perm,
        enable_plugins: module.enable_plugins,
        session_id: String::new(),
        temperature: None,
        extra_env: HashMap::new(),
    };

    let hub_e = Arc::clone(hub);
    let wid_e = wish_id.to_string();
    let mid_e = module.id.clone();
    let emit = Arc::new(move |d: RunDelta| match d {
        RunDelta::Text(t) => hub_e.emit(StreamEvent::WishModuleDelta {
            wish_id: wid_e.clone(),
            module_id: mid_e.clone(),
            channel: "text".into(),
            delta: t,
        }),
        RunDelta::ReplaceText(t) => hub_e.emit(StreamEvent::WishModuleDelta {
            wish_id: wid_e.clone(),
            module_id: mid_e.clone(),
            channel: "replace_text".into(),
            delta: t,
        }),
        _ => {}
    });

    let out = hub.runner.execute(req, cancel_rx, emit).await?;
    let materialized = materialize_code_blocks(project_dir, &out.final_text);

    let mut done = module.clone();
    done.status = "completed".into();
    done.model = model;
    done.effort = effort;
    done.dispatched_prompt = clip(&dispatched_full, 16_000);
    done.output = out.final_text;
    done.touched_files = out.touched_files;
    done.materialized_files = materialized;
    done.elapsed_ms = out.elapsed_ms;
    done.error.clear();
    Ok((done, out.input_tokens, out.output_tokens))
}

pub(crate) async fn run_verification_shell(
    hub: &Arc<EngineHub>,
    project_dir: &str,
    command: &str,
    cancel_rx: tokio::sync::watch::Receiver<bool>,
) -> (Option<i32>, String) {
    let shell_provider = crate::registry::local_shell_runtime();
    let req = RunRequest {
        provider: shell_provider,
        cwd: project_dir.to_string(),
        prompt: command.to_string(),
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
    match hub.runner.execute(req, cancel_rx, Arc::new(|_| {})).await {
        Ok(out) => (Some(out.exit_code), out.final_text),
        Err(e) => (Some(1), e.to_string()),
    }
}

pub fn materialize_code_blocks(project_dir: &str, text: &str) -> Vec<String> {
    static FENCE_RE: OnceLock<Regex> = OnceLock::new();
    let re = FENCE_RE.get_or_init(|| {
        Regex::new(
            r#"(?m)(?:^(?:#{1,4}\s*(?:FILE|File|file)\s*[:：]\s*`?([^\r\n`]+)`?\s*\r?\n))?```[a-zA-Z0-9_+-]*(?:[:\s]+(?:file=)?["']?([a-zA-Z0-9_./-]+\.[a-zA-Z0-9]+)["']?)?\s*\r?\n([\s\S]*?)```"#,
        )
        .unwrap()
    });

    let mut written = Vec::new();
    let base = Path::new(project_dir);

    for cap in re.captures_iter(text) {
        let rel_opt = cap
            .get(2)
            .or_else(|| cap.get(1))
            .map(|m| m.as_str().trim().replace('\\', "/"));
        let Some(rel_raw) = rel_opt else {
            continue;
        };
        let rel = rel_raw.trim_start_matches("./");
        let Some(full_path) = safe_wish_path(base, rel) else {
            continue;
        };
        let content = cap.get(3).map(|m| m.as_str()).unwrap_or("");
        if content.trim().is_empty() {
            continue;
        }
        if let Some(parent) = full_path.parent() {
            let _ = std::fs::create_dir_all(parent);
        }
        if std::fs::write(&full_path, content).is_ok() && !written.contains(&rel.to_string()) {
            written.push(rel.to_string());
        }
    }
    written
}

pub fn safe_wish_path(base: &Path, rel: &str) -> Option<PathBuf> {
    let cleaned = rel.trim().replace('\\', "/");
    if cleaned.is_empty() || cleaned.starts_with('/') {
        return None;
    }
    let p = Path::new(&cleaned);
    for comp in p.components() {
        if matches!(
            comp,
            Component::ParentDir | Component::RootDir | Component::Prefix(_)
        ) {
            return None;
        }
    }
    Some(base.join(p))
}

pub fn run_builtin_static_checks(project_dir: &str, blueprint: &WishBlueprint) -> Vec<String> {
    let mut findings = Vec::new();
    let base = Path::new(project_dir);
    let files = scan_deliverable_files(project_dir);
    if files.is_empty() {
        findings.push("[ERROR] 项目目录尚未生成任何源码文件".into());
        return findings;
    }

    if !blueprint.entry_file.trim().is_empty() {
        let entry = base.join(blueprint.entry_file.trim());
        if !entry.is_file() {
            findings.push(format!(
                "[ERROR] 声明的入口文件 `{}` 不存在",
                blueprint.entry_file
            ));
        } else if blueprint.entry_file.to_ascii_lowercase().ends_with(".html")
            && let Ok(html) = std::fs::read_to_string(&entry)
        {
            static REF_RE: OnceLock<Regex> = OnceLock::new();
            let re = REF_RE.get_or_init(|| {
                Regex::new(r#"(?:src|href)\s*=\s*["']([^"']+)["']"#).unwrap()
            });
            let entry_dir = entry.parent().unwrap_or(base);
            for cap in re.captures_iter(&html) {
                let target = cap[1].trim();
                if target.is_empty()
                    || target.starts_with("http://")
                    || target.starts_with("https://")
                    || target.starts_with("data:")
                    || target.starts_with('#')
                {
                    continue;
                }
                let clean_ref = target.split(['?', '#']).next().unwrap_or(target);
                let resolved = entry_dir.join(clean_ref.trim_start_matches("./"));
                if !resolved.is_file() {
                    findings.push(format!(
                        "[ERROR] `{}` 引用的本地资源 `{}` 不存在",
                        blueprint.entry_file, clean_ref
                    ));
                }
            }
        }
    }
    findings
}

pub fn scan_deliverable_files(project_dir: &str) -> Vec<WishDeliverableFile> {
    let base = Path::new(project_dir);
    if !base.is_dir() {
        return vec![];
    }
    let skip = [".git", "node_modules", "target", ".venv", "__pycache__"];
    let mut files = Vec::new();
    for entry in WalkDir::new(base)
        .max_depth(6)
        .into_iter()
        .filter_entry(|e| {
            if e.depth() == 0 {
                return true;
            }
            if e.file_type().is_dir() {
                let name = e.file_name().to_string_lossy();
                return !skip.iter().any(|s| s.eq_ignore_ascii_case(&name));
            }
            true
        })
        .flatten()
    {
        if !entry.file_type().is_file() {
            continue;
        }
        let Ok(rel) = entry.path().strip_prefix(base) else {
            continue;
        };
        let rel_str = rel.to_string_lossy().replace('\\', "/");
        if rel_str == "AGENTS.md" {
            continue;
        }
        let size_bytes = entry.metadata().map(|m| m.len()).unwrap_or(0);
        let ext = entry
            .path()
            .extension()
            .map(|e| e.to_string_lossy().to_ascii_lowercase())
            .unwrap_or_default();
        files.push(WishDeliverableFile {
            path: rel_str,
            size_bytes,
            ext,
        });
    }
    files.sort_by(|a, b| a.path.cmp(&b.path));
    files
}

pub(crate) fn detect_preview_entry(
    project_dir: &str,
    hint: &str,
    files: &[WishDeliverableFile],
) -> String {
    let base = Path::new(project_dir);
    if !hint.trim().is_empty()
        && hint.to_ascii_lowercase().ends_with(".html")
        && base.join(hint.trim()).is_file()
    {
        return hint.trim().replace('\\', "/");
    }
    for cand in ["index.html", "dist/index.html", "public/index.html", "web/index.html"] {
        if base.join(cand).is_file() {
            return cand.to_string();
        }
    }
    files
        .iter()
        .find(|f| f.ext == "html")
        .map(|f| f.path.clone())
        .unwrap_or_default()
}

pub fn extract_json_value(raw: &str) -> Option<Value> {
    if let Ok(v) = serde_json::from_str::<Value>(raw.trim()) {
        return Some(v);
    }
    static JSON_BLOCK_RE: OnceLock<Regex> = OnceLock::new();
    let re = JSON_BLOCK_RE.get_or_init(|| Regex::new(r"```(?:json)?\s*\r?\n([\s\S]*?)```").unwrap());
    for cap in re.captures_iter(raw) {
        if let Ok(v) = serde_json::from_str::<Value>(cap[1].trim()) {
            return Some(v);
        }
    }
    if let (Some(start), Some(end)) = (raw.find('{'), raw.rfind('}'))
        && end > start
        && let Ok(v) = serde_json::from_str::<Value>(&raw[start..=end])
    {
        return Some(v);
    }
    None
}

pub(crate) fn parse_wish_plan(
    raw: &str,
    wish_prompt: &str,
    team: &[WishTeamMember],
) -> (WishBlueprint, Vec<WishModule>) {
    let lookup_member = |role_key: &str| -> WishTeamMember {
        team.iter()
            .find(|m| m.role_key == role_key)
            .or_else(|| team.iter().find(|m| m.role_key == "coder"))
            .or_else(|| team.first())
            .cloned()
            .expect("team non-empty")
    };

    if let Some(v) = extract_json_value(raw) {
        let s = |k: &str, def: &str| -> String {
            v.get(k)
                .and_then(|x| x.as_str())
                .map(str::trim)
                .filter(|x| !x.is_empty())
                .unwrap_or(def)
                .to_string()
        };
        let bp = WishBlueprint {
            project_name: s("projectName", "Quorum 协作项目"),
            summary: s("summary", wish_prompt),
            tech_stack: s("techStack", "HTML5 + CSS3 + ES Modules"),
            entry_file: s("entryFile", "index.html"),
            preview_type: s("previewType", "web"),
            build_command: s("buildCommand", ""),
            test_command: s("testCommand", ""),
            launch_command: s("launchCommand", ""),
            architecture_notes: s("architectureNotes", ""),
        };

        let mut mods = Vec::new();
        if let Some(arr) = v.get("modules").and_then(|x| x.as_array()) {
            for (idx, item) in arr.iter().take(6).enumerate() {
                let ms = |k: &str, def: &str| -> String {
                    item.get(k)
                        .and_then(|x| x.as_str())
                        .map(str::trim)
                        .filter(|x| !x.is_empty())
                        .unwrap_or(def)
                        .to_string()
                };
                let mv = |k: &str| -> Vec<String> {
                    item.get(k)
                        .and_then(|x| x.as_array())
                        .map(|a| {
                            a.iter()
                                .filter_map(|z| z.as_str().map(|s| s.trim().to_string()))
                                .filter(|s| !s.is_empty())
                                .collect()
                        })
                        .unwrap_or_default()
                };
                let owner_role = ms("ownerRole", if idx == 0 { "designer" } else { "coder" });
                let member = lookup_member(&owner_role);
                mods.push(WishModule {
                    id: ms("id", &format!("mod_{}", idx + 1)),
                    title: ms("title", &format!("功能模块 {}", idx + 1)),
                    description: ms("description", ""),
                    owner_role,
                    assign_reason: ms(
                        "assignReason",
                        &format!("由 Leader 按职责匹配指派给「{}」", member.role_title),
                    ),
                    worker_prompt: ms("workerPrompt", ""),
                    persona_id: member.persona_id,
                    persona_name: member.persona_name,
                    provider_id: member.provider_id,
                    model: member.model,
                    effort: member.effort,
                    permission_mode: member.permission_mode,
                    enable_plugins: member.enable_plugins,
                    selected_plugins: member.selected_plugins,
                    responsibility: member.responsibility,
                    deliverables: member.deliverables,
                    system_prompt: member.system_prompt,
                    dispatched_prompt: String::new(),
                    depends_on: mv("dependsOn"),
                    target_files: mv("targetFiles"),
                    contract: ms("contract", ""),
                    acceptance_criteria: ms("acceptanceCriteria", ""),
                    status: "pending".into(),
                    output: String::new(),
                    touched_files: vec![],
                    materialized_files: vec![],
                    error: String::new(),
                    elapsed_ms: 0,
                    attempts: 0,
                });
            }
        }
        if !mods.is_empty() {
            return (bp, mods);
        }
    }

    let designer = lookup_member("designer");
    let coder = lookup_member("coder");
    let bp = WishBlueprint {
        project_name: wish_prompt.chars().take(24).collect(),
        summary: wish_prompt.to_string(),
        tech_stack: "HTML5 + CSS3 + ES Modules".into(),
        entry_file: "index.html".into(),
        preview_type: "web".into(),
        build_command: String::new(),
        test_command: String::new(),
        launch_command: String::new(),
        architecture_notes: clip(raw, 2000),
    };
    let mods = vec![
        WishModule {
            id: "scaffold".into(),
            title: "壳层与视觉系统".into(),
            description: "构建入口页面结构、配色与排版体系".into(),
            owner_role: designer.role_key.clone(),
            assign_reason: format!("由 Leader 指派给「{}」负责界面结构与视觉", designer.role_title),
            worker_prompt: String::new(),
            persona_id: designer.persona_id,
            persona_name: designer.persona_name,
            provider_id: designer.provider_id,
            model: designer.model,
            effort: designer.effort,
            permission_mode: designer.permission_mode,
            enable_plugins: designer.enable_plugins,
            selected_plugins: designer.selected_plugins,
            responsibility: designer.responsibility,
            deliverables: designer.deliverables,
            system_prompt: designer.system_prompt,
            dispatched_prompt: String::new(),
            depends_on: vec![],
            target_files: vec!["index.html".into(), "css/styles.css".into()],
            contract: "定义语义 DOM ID 与脚本入口 js/app.js".into(),
            acceptance_criteria: "页面结构清晰无断链".into(),
            status: "pending".into(),
            output: String::new(),
            touched_files: vec![],
            materialized_files: vec![],
            error: String::new(),
            elapsed_ms: 0,
            attempts: 0,
        },
        WishModule {
            id: "core_engine".into(),
            title: "核心逻辑与交互".into(),
            description: "实现核心业务、状态管理与本地持久化".into(),
            owner_role: coder.role_key.clone(),
            assign_reason: format!("由 Leader 指派给「{}」负责核心逻辑编码", coder.role_title),
            worker_prompt: String::new(),
            persona_id: coder.persona_id,
            persona_name: coder.persona_name,
            provider_id: coder.provider_id,
            model: coder.model,
            effort: coder.effort,
            permission_mode: coder.permission_mode,
            enable_plugins: coder.enable_plugins,
            selected_plugins: coder.selected_plugins,
            responsibility: coder.responsibility,
            deliverables: coder.deliverables,
            system_prompt: coder.system_prompt,
            dispatched_prompt: String::new(),
            depends_on: vec!["scaffold".into()],
            target_files: vec!["js/app.js".into()],
            contract: "完整实现并绑定所有页面交互".into(),
            acceptance_criteria: "全部功能可交互且控制台零报错".into(),
            status: "pending".into(),
            output: String::new(),
            touched_files: vec![],
            materialized_files: vec![],
            error: String::new(),
            elapsed_ms: 0,
            attempts: 0,
        },
    ];
    (bp, mods)
}

pub(crate) fn parse_qa_verdict(raw: &str) -> (bool, u8, String, Vec<WishQaIssue>) {
    if let Some(v) = extract_json_value(raw) {
        let passed = v.get("passed").and_then(|x| x.as_bool()).unwrap_or(true);
        let score = v.get("score").and_then(|x| x.as_u64()).unwrap_or(85).min(100) as u8;
        let summary = v
            .get("summary")
            .and_then(|x| x.as_str())
            .unwrap_or("验收完成")
            .to_string();
        let issues: Vec<WishQaIssue> = v
            .get("issues")
            .and_then(|x| x.as_array())
            .map(|arr| {
                arr.iter()
                    .filter_map(|it| {
                        let desc = it.get("description").and_then(|x| x.as_str())?.trim();
                        if desc.is_empty() {
                            return None;
                        }
                        Some(WishQaIssue {
                            severity: it
                                .get("severity")
                                .and_then(|x| x.as_str())
                                .unwrap_or("major")
                                .to_string(),
                            file: it
                                .get("file")
                                .and_then(|x| x.as_str())
                                .unwrap_or("")
                                .to_string(),
                            description: desc.to_string(),
                            fix_hint: it
                                .get("fixHint")
                                .or_else(|| it.get("fix_hint"))
                                .and_then(|x| x.as_str())
                                .unwrap_or("")
                                .to_string(),
                        })
                    })
                    .collect()
            })
            .unwrap_or_default();
        return (passed, score, summary, issues);
    }
    let lower = raw.to_ascii_lowercase();
    let passed = !lower.contains("changes_requested") && !lower.contains("fail");
    (passed, if passed { 88 } else { 60 }, clip(raw, 200), vec![])
}

pub(crate) fn build_shared_spec_markdown(
    wish: &str,
    bp: &WishBlueprint,
    modules: &[WishModule],
    live: &Arc<Mutex<WishRun>>,
) -> String {
    let boss_notes = read_boss_notes_block(live);
    let mut md = format!(
        "# {} — 项目规范 (AGENTS.md)\n\n## 目标需求\n{}\n{}\n\n## 技术栈\n- 技术栈: {}\n- 入口: `{}`\n- 架构约定: {}\n\n## 模块契约\n",
        bp.project_name, wish, boss_notes, bp.tech_stack, bp.entry_file, bp.architecture_notes
    );
    for m in modules {
        md.push_str(&format!(
            "\n### {} (`{}`) · {} / {} ({})\n- 目标文件: {}\n- 接口契约: {}\n- 验收标准: {}\n",
            m.title,
            m.id,
            m.provider_id,
            m.model,
            m.effort,
            m.target_files.join(", "),
            m.contract,
            m.acceptance_criteria
        ));
    }
    md
}

pub(crate) fn summarize_disk_files(project_dir: &str) -> String {
    let files = scan_deliverable_files(project_dir);
    if files.is_empty() {
        return "（空目录）".into();
    }
    files
        .iter()
        .take(50)
        .map(|f| format!("- `{}` ({} bytes)", f.path, f.size_bytes))
        .collect::<Vec<_>>()
        .join("\n")
}

pub(crate) fn read_boss_notes_block(live: &Arc<Mutex<WishRun>>) -> String {
    let g = live.lock().unwrap();
    if g.boss_notes.is_empty() {
        return String::new();
    }
    format!(
        "\n\n【补充指导（最高优先级）】\n{}",
        g.boss_notes
            .iter()
            .map(|n| format!("- {}", n))
            .collect::<Vec<_>>()
            .join("\n")
    )
}

pub(crate) async fn wait_wish_approval(
    hub: &Arc<EngineHub>,
    live: &Arc<Mutex<WishRun>>,
    wish_id: &str,
) -> GateDecision {
    let rx = hub.register_gate(wish_id);
    {
        let mut g = live.lock().unwrap();
        g.phase = "blueprint_gate".into();
        g.status = "waiting_approval".into();
        g.updated_at = Utc::now();
        let _ = hub.store.save_wish_run(&g);
        hub.emit(StreamEvent::WishUpdated { run: Box::new(g.clone()) });
    }
    let decision = rx.await.unwrap_or(GateDecision {
        action: "cancel".into(),
        note: "审批已关闭".into(),
    });
    {
        let mut g = live.lock().unwrap();
        if decision.action != "cancel" {
            g.status = "running".into();
        }
        g.updated_at = Utc::now();
        let _ = hub.store.save_wish_run(&g);
        hub.emit(StreamEvent::WishUpdated { run: Box::new(g.clone()) });
    }
    decision
}

pub(crate) fn set_phase(hub: &Arc<EngineHub>, live: &Arc<Mutex<WishRun>>, phase: &str) {
    let mut g = live.lock().unwrap();
    g.phase = phase.to_string();
    g.updated_at = Utc::now();
    let _ = hub.store.save_wish_run(&g);
    hub.emit(StreamEvent::WishUpdated { run: Box::new(g.clone()) });
}

pub(crate) fn sync_modules(hub: &Arc<EngineHub>, live: &Arc<Mutex<WishRun>>, modules: &[WishModule]) {
    let mut g = live.lock().unwrap();
    g.modules = modules.to_vec();
    g.deliverable_files = scan_deliverable_files(&g.project_dir);
    g.updated_at = Utc::now();
    let _ = hub.store.save_wish_run(&g);
    hub.emit(StreamEvent::WishUpdated { run: Box::new(g.clone()) });
}

pub(crate) fn append_qa_round(hub: &Arc<EngineHub>, live: &Arc<Mutex<WishRun>>, record: WishQaRound) {
    let mut g = live.lock().unwrap();
    g.qa_rounds.push(record);
    g.deliverable_files = scan_deliverable_files(&g.project_dir);
    g.updated_at = Utc::now();
    let _ = hub.store.save_wish_run(&g);
    hub.emit(StreamEvent::WishUpdated { run: Box::new(g.clone()) });
}

pub(crate) fn push_system_msg(
    hub: &Arc<EngineHub>,
    live: &Arc<Mutex<WishRun>>,
    phase: &str,
    round: usize,
    content: &str,
) {
    let mut g = live.lock().unwrap();
    g.messages.push(WishMessage {
        id: format!("wm-{}", &uuid::Uuid::new_v4().to_string()[..8]),
        phase: phase.to_string(),
        node_id: String::new(),
        round,
        speaker_role: "调度器".into(),
        speaker_name: "Quorum".into(),
        provider_id: String::new(),
        color: "#71717a".into(),
        kind: "system".into(),
        reply_to: String::new(),
        content: content.to_string(),
        thinking: String::new(),
        dispatched_prompt: String::new(),
        elapsed_ms: 0,
        created_at: Utc::now(),
    });
    g.updated_at = Utc::now();
    let _ = hub.store.save_wish_run(&g);
    hub.emit(StreamEvent::WishUpdated { run: Box::new(g.clone()) });
}

pub(crate) fn add_tokens(live: &Arc<Mutex<WishRun>>, inp: u64, outp: u64) {
    let mut g = live.lock().unwrap();
    g.total_input_tokens += inp;
    g.total_output_tokens += outp;
}

pub(crate) fn mark_wish_failed_or_cancelled(
    hub: &Arc<EngineHub>,
    live: &Arc<Mutex<WishRun>>,
    cancelled: bool,
    err: &str,
) {
    let mut g = live.lock().unwrap();
    g.status = if cancelled { "cancelled" } else { "failed" }.into();
    g.error = err.to_string();
    g.finished_at = Some(Utc::now());
    g.updated_at = Utc::now();
    let _ = hub.store.save_wish_run(&g);
    hub.emit(StreamEvent::WishUpdated { run: Box::new(g.clone()) });
}

pub(crate) fn clip(s: &str, max_chars: usize) -> String {
    if s.chars().count() <= max_chars {
        s.to_string()
    } else {
        let mut out: String = s.chars().take(max_chars).collect();
        out.push_str("...");
        out
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::registry::builtin_providers;
    use crate::runner::{AgentRunner, EmitFn, RunFuture, RunOutput};
    use crate::store::Store;
    use std::sync::atomic::{AtomicUsize, Ordering};
    use tempfile::tempdir;

    struct WishMockRunner {
        qa_calls: AtomicUsize,
        seen_calls: Mutex<Vec<(String, String, String)>>, // (provider_id, model, effort)
    }

    impl AgentRunner for WishMockRunner {
        fn execute<'a>(
            &'a self,
            req: RunRequest,
            _cancel_rx: tokio::sync::watch::Receiver<bool>,
            emit: EmitFn,
        ) -> RunFuture<'a> {
            self.seen_calls
                .lock()
                .unwrap()
                .push((req.provider.id.clone(), req.model.clone(), req.effort.clone()));
            let qa_n = if req.prompt.contains("成品质量验收") {
                self.qa_calls.fetch_add(1, Ordering::SeqCst) + 1
            } else {
                0
            };
            Box::pin(async move {
                let text = if req.prompt.contains("nodePrompts") {
                    r#"```json
{
  "nodePrompts": {
    "fe_branch": "FIXED_FE_PROMPT: 实现前端页面 index.html 与样式",
    "be_branch": "FIXED_BE_PROMPT: 实现后端逻辑 js/server.js"
  }
}
```"#
                    .to_string()
                } else if req.prompt.contains("请作为团队总控 Leader") {
                    r#"```json
{
  "workflowName": "音乐软件定制协作流",
  "rationale": "由 Leader 按成员能力编排：先圆桌定案，再派工写专属提示词，双人联调后自测验收",
  "nodes": [
    {
      "id": "rt_auto",
      "name": "圆桌定案与原型",
      "kind": "roundtable",
      "participantRoles": ["pm", "designer", "coder"],
      "synthesizerRole": "pm",
      "consensusMode": "single_pass",
      "pauseForReview": false,
      "goal": "先发表观点，确定技术选型与原型设计"
    },
    {
      "id": "plan_auto",
      "name": "Leader 整理共识派工",
      "kind": "leader_plan",
      "assigneeRole": "pm",
      "requireApproval": false
    },
    {
      "id": "dev_auto",
      "name": "并行模块开发",
      "kind": "parallel_dev",
      "participantRoles": ["designer", "coder"]
    },
    {
      "id": "collab_auto",
      "name": "双人同节点联调",
      "kind": "agent_step",
      "participantRoles": ["designer", "coder"],
      "permissionMode": "workspace-write",
      "workerPrompt": "CUSTOM_LEADER_COLLAB_PROMPT: 请双人接力核对音频播放与视觉壳层"
    },
    {
      "id": "qa_auto",
      "name": "自测与回环",
      "kind": "verify_gate",
      "assigneeRole": "qa",
      "minScore": 85,
      "failStrategy": "by_owner",
      "maxLoops": 2
    }
  ]
}
```"#
                    .to_string()
                } else if req.prompt.contains("输出严格可解析的 JSON 蓝图") {
                    r#"```json
{
  "projectName": "VinylFlow",
  "summary": "桌面感网页音乐播放器",
  "techStack": "HTML5 + CSS3 + ES Modules",
  "entryFile": "index.html",
  "previewType": "web",
  "modules": [
    {
      "id": "ui_shell",
      "title": "播放器界面壳层",
      "ownerRole": "designer",
      "assignReason": "界面开发负责页面视觉与结构",
      "workerPrompt": "LEADER_PROMPT_UI: 创建 VinylFlow 播放器界面 index.html 与 css/styles.css",
      "dependsOn": [],
      "targetFiles": ["index.html", "css/styles.css"],
      "contract": "提供播放按钮",
      "acceptanceCriteria": "页面完整"
    },
    {
      "id": "audio_core",
      "title": "音频控制引擎",
      "ownerRole": "coder",
      "workerPrompt": "LEADER_PROMPT_AUDIO: 实现 Web Audio 控制引擎 js/app.js",
      "dependsOn": ["ui_shell"],
      "targetFiles": ["js/app.js"],
      "contract": "绑定播放事件",
      "acceptanceCriteria": "无报错"
    }
  ]
}
```"#
                    .to_string()
                } else if req.prompt.contains("FIXED_FE_PROMPT") {
                    "```html:index.html\n<!doctype html><html><body><h1>VideoApp</h1><script src=\"js/server.js\"></script></body></html>\n```".to_string()
                } else if req.prompt.contains("FIXED_BE_PROMPT") {
                    "```js:js/server.js\nconsole.log('backend ready');\n```".to_string()
                } else if req.prompt.contains("LEADER_PROMPT_AUDIO")
                    || req.prompt.contains("负责实现模块：**音频控制引擎")
                {
                    "```js:js/app.js\nconsole.log('ready');\n```".to_string()
                } else if req.prompt.contains("LEADER_PROMPT_UI")
                    || req.prompt.contains("负责实现模块：**播放器界面壳层")
                {
                    "```html:index.html\n<!doctype html><html><head><link rel=\"stylesheet\" href=\"css/styles.css\"></head><body><h1>VinylFlow</h1><script src=\"js/app.js\"></script></body></html>\n```\n```css:css/styles.css\nbody { background: #111; color: #fff; }\n```".to_string()
                } else if req.prompt.contains("成品质量验收") {
                    if qa_n == 1 {
                        r#"```json
{"passed": false, "score": 68, "summary": "缺音量控制", "issues": [{"severity": "major", "file": "js/app.js", "description": "缺音量", "fixHint": "补齐"}]}
```"#
                            .to_string()
                    } else {
                        r#"```json
{"passed": true, "score": 96, "summary": "验收通过", "issues": []}
```"#
                            .to_string()
                    }
                } else if req.prompt.contains("验收中发现以下必须修复的问题") {
                    "```js:js/app.js\nconsole.log('ready with volume');\n```".to_string()
                } else {
                    "方案讨论完成。".to_string()
                };
                emit(RunDelta::Text(text.clone()));
                Ok(RunOutput {
                    final_text: text,
                    input_tokens: 80,
                    output_tokens: 40,
                    exit_code: 0,
                    elapsed_ms: 10,
                    ..Default::default()
                })
            })
        }
    }

    #[test]
    fn test_materialize_blocks_and_static_checks() {
        let dir = tempdir().unwrap();
        let cwd = dir.path().to_string_lossy().to_string();
        let md = "### FILE: ../escape.txt\n```txt\nevil\n```\n```html:index.html\n<script src=\"js/missing.js\"></script>\n```";
        let written = materialize_code_blocks(&cwd, md);
        assert_eq!(written, vec!["index.html"]);
        assert!(!dir.path().join("../escape.txt").exists());

        let bp = WishBlueprint {
            project_name: "Demo".into(),
            summary: String::new(),
            tech_stack: "web".into(),
            entry_file: "index.html".into(),
            preview_type: "web".into(),
            build_command: String::new(),
            test_command: String::new(),
            launch_command: String::new(),
            architecture_notes: String::new(),
        };
        let checks = run_builtin_static_checks(&cwd, &bp);
        assert!(checks.iter().any(|c| c.contains("js/missing.js")));
    }

    #[tokio::test]
    async fn test_custom_team_direct_model_effort_and_full_lifecycle() {
        let dir = tempdir().unwrap();
        let store = Arc::new(Store::open_at(dir.path().join("store")).unwrap());
        let runner = Arc::new(WishMockRunner {
            qa_calls: AtomicUsize::new(0),
            seen_calls: Mutex::new(vec![]),
        });
        let runner_ref = Arc::clone(&runner);
        let hub = EngineHub::new(store, runner);
        let mut provs = builtin_providers();
        for p in &mut provs {
            if matches!(p.id.as_str(), "agy" | "codex" | "hermes") {
                p.available = true;
                p.resolved_path = "mock".into();
            }
        }
        hub.set_providers_for_test(provs);

        // User freely assigns Gemini Neon (xhigh) as Coder AND GPT-6.2-Astra (ultra) as Designer!
        let custom_team = vec![
            WishTeamMember {
                role_key: "pm".into(),
                role_title: "架构 PM".into(),
                persona_id: String::new(),
                persona_name: String::new(),
                provider_id: "agy".into(),
                model: "claude-opus-5-5-high".into(),
                effort: "high".into(),
                permission_mode: "read-only".into(),
                enable_plugins: true,
                responsibility: "负责音乐播放器的架构边界与接口契约定义".into(),
                deliverables: "蓝图 JSON 与模块契约".into(),
                ..Default::default()
            },
            WishTeamMember {
                role_key: "designer".into(),
                role_title: "界面开发".into(),
                provider_id: "codex".into(),
                model: "gpt-6.2-astra".into(),
                effort: "ultra".into(),
                permission_mode: "workspace-write".into(),
                enable_plugins: true,
                selected_plugins: vec!["figma".into()],
                responsibility: "负责播放器界面视觉、同心圆角与交互动效".into(),
                deliverables: "index.html + css/styles.css".into(),
                owned_paths: vec!["index.html".into(), "css/".into()],
                ..Default::default()
            },
            WishTeamMember {
                role_key: "coder".into(),
                role_title: "代码工具人".into(),
                provider_id: "agy".into(),
                model: "gemini-4-neon-xhigh".into(),
                effort: "max".into(),
                permission_mode: "workspace-write".into(),
                enable_plugins: true,
                responsibility: "负责 Web Audio 引擎与状态控制核心编码".into(),
                deliverables: "js/app.js".into(),
                owned_paths: vec!["js/".into()],
                ..Default::default()
            },
            WishTeamMember {
                role_key: "qa".into(),
                role_title: "独立 QA".into(),
                provider_id: "hermes".into(),
                model: String::new(),
                effort: "xhigh".into(),
                permission_mode: "read-only".into(),
                enable_plugins: true,
                responsibility: "负责独立质量验收与边界测试".into(),
                deliverables: "JSON 验收报告".into(),
                ..Default::default()
            },
        ];

        let out_base = dir.path().join("apps").to_string_lossy().to_string();
        let (run, handle) = start_wish(
            &hub,
            StartWishInput {
                wish_prompt: "制作一款音乐播放器软件".into(),
                project_id: "p1".into(),
                output_base_dir: out_base,
                use_existing_dir: false,
                use_worktree: false,
                autopilot: true,
                max_heal_rounds: 2,
                workflow_mode: "user_defined".into(),
                workflow_name: String::new(),
                workflow_preset: "standard".into(),
                workflow_nodes: vec![],
                team: custom_team,
                role_overrides: HashMap::new(),
            },
        )
        .unwrap();
        handle.await.unwrap();

        let delivered = hub.store.load_wish_run(&run.id).unwrap();
        assert_eq!(delivered.status, "completed");
        assert_eq!(delivered.leader_role_key, "pm");
        assert_eq!(delivered.preview_entry, "index.html");
        assert_eq!(delivered.qa_rounds.len(), 2);
        assert!(delivered.qa_rounds[1].passed);
        assert!(delivered
            .modules
            .iter()
            .any(|m| m.id == "ui_shell" && m.assign_reason.contains("界面开发")));
        // Verify interactive module reassignment works cleanly
        let reassigned = reassign_wish_module(&hub, &run.id, "ui_shell", "coder").unwrap();
        assert_eq!(
            reassigned
                .modules
                .iter()
                .find(|m| m.id == "ui_shell")
                .unwrap()
                .owner_role,
            "coder"
        );
        // Verify role contracts & cross-AI reply_to were genuinely dispatched and recorded!
        assert!(delivered
            .messages
            .iter()
            .any(|m| m.speaker_role == "界面开发" && m.reply_to == "@架构 PM" && m.dispatched_prompt.contains("负责播放器界面视觉")));
        assert!(delivered
            .messages
            .iter()
            .any(|m| m.speaker_role == "代码工具人" && m.reply_to == "@独立 QA" && m.phase == "qa_healing"));

        // Verify exact provider + model + effort were forwarded without Persona overriding them!
        let calls = runner_ref.seen_calls.lock().unwrap().clone();
        assert!(calls.contains(&("agy".into(), "gemini-4-neon-xhigh".into(), "max".into())));
        assert!(calls.contains(&("codex".into(), "gpt-6.2-astra".into(), "ultra".into())));
        assert!(calls.contains(&("agy".into(), "claude-opus-5-5-high".into(), "high".into())));
        assert!(calls.contains(&("hermes".into(), String::new(), "xhigh".into())));

        // Verify follow-up iteration works cleanly
        let (_, iter_h) = iterate_wish(
            &hub,
            &run.id,
            IterateWishInput {
                prompt: "增加均衡器".into(),
            },
        )
        .unwrap();
        iter_h.await.unwrap();
        assert_eq!(hub.store.load_wish_run(&run.id).unwrap().iteration, 2);
    }

    #[tokio::test]
    async fn test_custom_free_workflow_unanimous_roundtable_and_goto_loopback() {
        let dir = tempdir().unwrap();
        let store = Arc::new(Store::open_at(dir.path().join("store")).unwrap());
        let runner = Arc::new(WishMockRunner {
            qa_calls: AtomicUsize::new(0),
            seen_calls: Mutex::new(vec![]),
        });
        let hub = EngineHub::new(store, runner);
        let mut provs = builtin_providers();
        for p in &mut provs {
            if p.id == "agy" {
                p.available = true;
                p.usable = true;
                p.resolved_path = "mock".into();
            }
        }
        hub.set_providers_for_test(provs);

        let custom_team = vec![
            WishTeamMember {
                role_key: "pm".into(),
                role_title: "Leader · 架构".into(),
                is_leader: true,
                provider_id: "agy".into(),
                model: "gemini-4-neon".into(),
                effort: "high".into(),
                permission_mode: "read-only".into(),
                enable_plugins: true,
                ..Default::default()
            },
            WishTeamMember {
                role_key: "coder".into(),
                role_title: "开发工程师".into(),
                is_leader: false,
                provider_id: "agy".into(),
                model: "gemini-4-neon".into(),
                effort: "high".into(),
                permission_mode: "workspace-write".into(),
                enable_plugins: true,
                ..Default::default()
            },
            WishTeamMember {
                role_key: "qa".into(),
                role_title: "质量验收官".into(),
                is_leader: false,
                provider_id: "agy".into(),
                model: "gemini-4-neon".into(),
                effort: "high".into(),
                permission_mode: "read-only".into(),
                enable_plugins: true,
                ..Default::default()
            },
        ];

        // Custom 4-node graph: Unanimous Roundtable -> Leader Plan -> Parallel Dev -> Verify Gate (goto_node -> dev!)
        let custom_nodes = vec![
            WishWorkflowNode {
                id: "rt_custom".into(),
                name: "全员共识圆桌".into(),
                kind: "roundtable".into(),
                enabled: true,
                assignee_role: String::new(),
                participant_roles: vec!["pm".into(), "coder".into()],
                synthesizer_role: "pm".into(),
                consensus_mode: "unanimous".into(),
                max_rounds: 2,
                require_approval: false,
                instruction: String::new(),
                permission_mode: "read-only".into(),
                run_static_checks: false,
                shell_command: String::new(),
                use_ai_judge: false,
                min_score: 85,
                pass_keyword: String::new(),
                fail_strategy: "stop".into(),
                fix_role: String::new(),
                goto_node_id: String::new(),
                max_loops: 0,
                ..Default::default()
            },
            WishWorkflowNode {
                id: "plan_custom".into(),
                name: "Leader 派工".into(),
                kind: "leader_plan".into(),
                enabled: true,
                assignee_role: "pm".into(),
                participant_roles: vec![],
                synthesizer_role: String::new(),
                consensus_mode: String::new(),
                max_rounds: 0,
                require_approval: false,
                instruction: String::new(),
                permission_mode: "read-only".into(),
                run_static_checks: false,
                shell_command: String::new(),
                use_ai_judge: false,
                min_score: 85,
                pass_keyword: String::new(),
                fail_strategy: "stop".into(),
                fix_role: String::new(),
                goto_node_id: String::new(),
                max_loops: 0,
                ..Default::default()
            },
            WishWorkflowNode {
                id: "dev_custom".into(),
                name: "并行开发".into(),
                kind: "parallel_dev".into(),
                enabled: true,
                assignee_role: String::new(),
                participant_roles: vec!["coder".into()],
                synthesizer_role: String::new(),
                consensus_mode: String::new(),
                max_rounds: 0,
                require_approval: false,
                instruction: String::new(),
                permission_mode: "workspace-write".into(),
                run_static_checks: false,
                shell_command: String::new(),
                use_ai_judge: false,
                min_score: 85,
                pass_keyword: String::new(),
                fail_strategy: "stop".into(),
                fix_role: String::new(),
                goto_node_id: String::new(),
                max_loops: 0,
                ..Default::default()
            },
            WishWorkflowNode {
                id: "verify_custom".into(),
                name: "回跳检验门".into(),
                kind: "verify_gate".into(),
                enabled: true,
                assignee_role: "qa".into(),
                participant_roles: vec![],
                synthesizer_role: String::new(),
                consensus_mode: String::new(),
                max_rounds: 0,
                require_approval: false,
                instruction: String::new(),
                permission_mode: "read-only".into(),
                run_static_checks: true,
                shell_command: String::new(),
                use_ai_judge: true,
                min_score: 85,
                pass_keyword: String::new(),
                fail_strategy: "goto_node".into(),
                fix_role: String::new(),
                goto_node_id: "dev_custom".into(),
                max_loops: 2,
                ..Default::default()
            },
        ];

        let out_base = dir.path().join("apps_custom").to_string_lossy().to_string();
        let (run, handle) = start_wish(
            &hub,
            StartWishInput {
                wish_prompt: "制作一款音乐播放器软件".into(),
                project_id: "p-custom".into(),
                output_base_dir: out_base,
                use_existing_dir: false,
                use_worktree: false,
                autopilot: true,
                max_heal_rounds: 2,
                workflow_mode: "user_defined".into(),
                workflow_name: String::new(),
                workflow_preset: String::new(),
                workflow_nodes: custom_nodes,
                team: custom_team,
                role_overrides: HashMap::new(),
            },
        )
        .unwrap();
        handle.await.unwrap();

        let done = hub.store.load_wish_run(&run.id).unwrap();
        assert_eq!(done.status, "completed");
        assert_eq!(done.node_runs.len(), 4);
        // Verify goto_node loopback ACTUALLY re-ran dev_custom and verify_custom a 2nd time!
        let dev_nr = done.node_runs.iter().find(|n| n.node_id == "dev_custom").unwrap();
        let ver_nr = done.node_runs.iter().find(|n| n.node_id == "verify_custom").unwrap();
        assert_eq!(dev_nr.attempts, 2);
        assert_eq!(ver_nr.attempts, 2);
        assert_eq!(ver_nr.status, "passed");
        assert_eq!(ver_nr.score, Some(96));
        assert!(ver_nr.routed_to.contains("并行开发"));
    }

    #[tokio::test]
    async fn test_leader_auto_workflow_and_custom_worker_prompts() {
        let dir = tempdir().unwrap();
        let store = Arc::new(Store::open_at(dir.path().join("store")).unwrap());
        let runner = Arc::new(WishMockRunner {
            qa_calls: AtomicUsize::new(0),
            seen_calls: Mutex::new(vec![]),
        });
        let hub = EngineHub::new(store, runner);
        let mut provs = builtin_providers();
        for p in &mut provs {
            if p.id == "agy" {
                p.available = true;
                p.usable = true;
                p.resolved_path = "mock".into();
            }
        }
        hub.set_providers_for_test(provs);

        let team = vec![
            WishTeamMember {
                role_key: "pm".into(),
                role_title: "Leader · 总控".into(),
                is_leader: true,
                provider_id: "agy".into(),
                model: "gemini-4-neon".into(),
                effort: "high".into(),
                permission_mode: "read-only".into(),
                enable_plugins: true,
                ..Default::default()
            },
            WishTeamMember {
                role_key: "designer".into(),
                role_title: "Neon1 · 视觉".into(),
                is_leader: false,
                provider_id: "agy".into(),
                model: "gemini-4-neon".into(),
                effort: "high".into(),
                permission_mode: "workspace-write".into(),
                enable_plugins: true,
                ..Default::default()
            },
            WishTeamMember {
                role_key: "coder".into(),
                role_title: "Astra · 主程".into(),
                is_leader: false,
                provider_id: "agy".into(),
                model: "gemini-4-neon".into(),
                effort: "high".into(),
                permission_mode: "workspace-write".into(),
                enable_plugins: true,
                ..Default::default()
            },
            WishTeamMember {
                role_key: "qa".into(),
                role_title: "Sol · 验收".into(),
                is_leader: false,
                provider_id: "agy".into(),
                model: "gemini-4-neon".into(),
                effort: "high".into(),
                permission_mode: "read-only".into(),
                enable_plugins: true,
                ..Default::default()
            },
        ];

        let out_base = dir.path().join("apps_auto").to_string_lossy().to_string();
        let (run, handle) = start_wish(
            &hub,
            StartWishInput {
                wish_prompt: "制作一款音乐播放器软件".into(),
                project_id: "p-auto".into(),
                output_base_dir: out_base,
                use_existing_dir: false,
                use_worktree: false,
                autopilot: true,
                max_heal_rounds: 2,
                workflow_mode: "leader_auto".into(),
                workflow_name: String::new(),
                workflow_preset: String::new(),
                workflow_nodes: vec![],
                team,
                role_overrides: HashMap::new(),
            },
        )
        .unwrap();
        handle.await.unwrap();

        let done = hub.store.load_wish_run(&run.id).unwrap();
        assert_eq!(done.status, "completed");
        assert_eq!(done.workflow_mode, "leader_auto");
        assert_eq!(done.workflow_name, "音乐软件定制协作流");
        assert!(done.workflow_rationale.contains("按成员能力编排"));
        assert_eq!(done.workflow_nodes.len(), 5);
        // Verify Leader-written custom workerPrompt reached modules AND multi-agent collaborative node!
        assert!(done
            .modules
            .iter()
            .any(|m| m.id == "ui_shell" && m.worker_prompt.contains("LEADER_PROMPT_UI") && m.dispatched_prompt.contains("LEADER_PROMPT_UI")));
        assert!(done
            .messages
            .iter()
            .any(|m| m.speaker_role == "Astra · 主程" && m.reply_to == "@Neon1 · 视觉" && m.dispatched_prompt.contains("CUSTOM_LEADER_COLLAB_PROMPT")));
    }

    #[tokio::test]
    async fn test_parallel_dag_flowchart_and_fixed_node_leader_prompts() {
        let dir = tempdir().unwrap();
        let store = Arc::new(Store::open_at(dir.path().join("store")).unwrap());
        let runner = Arc::new(WishMockRunner {
            qa_calls: AtomicUsize::new(0),
            seen_calls: Mutex::new(vec![]),
        });
        let hub = EngineHub::new(store, runner);
        let mut provs = builtin_providers();
        for p in &mut provs {
            if p.id == "agy" {
                p.available = true;
                p.usable = true;
                p.resolved_path = "mock".into();
            }
        }
        hub.set_providers_for_test(provs);

        let team = preview_auto_team(&hub, &HashMap::new(), "standard");
        let dag_nodes = vec![
            WishWorkflowNode {
                id: "rt_root".into(),
                name: "需求与接口圆桌".into(),
                kind: "roundtable".into(),
                enabled: true,
                depends_on: vec![],
                granularity: "coarse".into(),
                leader_authored_prompt: false,
                participant_roles: vec!["pm".into(), "designer".into()],
                synthesizer_role: "pm".into(),
                consensus_mode: "single_pass".into(),
                permission_mode: "read-only".into(),
                ..Default::default()
            },
            WishWorkflowNode {
                id: "fe_branch".into(),
                name: "前端并行分支".into(),
                kind: "agent_step".into(),
                enabled: true,
                depends_on: vec!["rt_root".into()],
                granularity: "fine".into(),
                leader_authored_prompt: true,
                assignee_role: "designer".into(),
                participant_roles: vec!["designer".into()],
                permission_mode: "workspace-write".into(),
                ..Default::default()
            },
            WishWorkflowNode {
                id: "be_branch".into(),
                name: "后端并行分支".into(),
                kind: "agent_step".into(),
                enabled: true,
                depends_on: vec!["rt_root".into()],
                granularity: "fine".into(),
                leader_authored_prompt: true,
                assignee_role: "coder".into(),
                participant_roles: vec!["coder".into()],
                permission_mode: "workspace-write".into(),
                ..Default::default()
            },
            WishWorkflowNode {
                id: "join_step".into(),
                name: "前后端汇合联调".into(),
                kind: "agent_step".into(),
                enabled: true,
                depends_on: vec!["fe_branch".into(), "be_branch".into()],
                granularity: "standard".into(),
                leader_authored_prompt: false,
                assignee_role: "coder".into(),
                participant_roles: vec!["designer".into(), "coder".into()],
                permission_mode: "workspace-write".into(),
                ..Default::default()
            },
        ];

        let out_base = dir.path().join("apps_dag").to_string_lossy().to_string();
        let (run, handle) = start_wish(
            &hub,
            StartWishInput {
                wish_prompt: "制作一个视频网站".into(),
                project_id: "p-dag".into(),
                output_base_dir: out_base,
                use_existing_dir: false,
                use_worktree: false,
                autopilot: true,
                max_heal_rounds: 1,
                workflow_mode: "user_defined".into(),
                workflow_name: "前后端并行流程图".into(),
                workflow_preset: String::new(),
                workflow_nodes: dag_nodes,
                team,
                role_overrides: HashMap::new(),
            },
        )
        .unwrap();
        handle.await.unwrap();

        let done = hub.store.load_wish_run(&run.id).unwrap();
        assert_eq!(done.status, "completed");
        // Verify Phase 0.5 Leader auto-wrote workerPrompt for BOTH fixed parallel branches!
        let fe_node = done.workflow_nodes.iter().find(|n| n.id == "fe_branch").unwrap();
        let be_node = done.workflow_nodes.iter().find(|n| n.id == "be_branch").unwrap();
        assert!(fe_node.worker_prompt.contains("FIXED_FE_PROMPT"));
        assert!(be_node.worker_prompt.contains("FIXED_BE_PROMPT"));
        // Verify both parallel branches materialized their files AND tagged node_id on messages!
        assert!(done.deliverable_files.iter().any(|f| f.path == "index.html"));
        assert!(done.deliverable_files.iter().any(|f| f.path == "js/server.js"));
        assert!(done.messages.iter().any(|m| m.node_id == "fe_branch"));
        assert!(done.messages.iter().any(|m| m.node_id == "be_branch"));
        assert!(done.messages.iter().any(|m| m.node_id == "join_step"));
        assert!(done.node_runs.iter().all(|nr| nr.status == "passed"));
    }
}
