use crate::engine::EngineHub;
use crate::model::*;
use crate::runner::{EmitFn, RunDelta, RunRequest};
use anyhow::{anyhow, Result};
use chrono::Utc;
use serde::Deserialize;
use std::collections::HashMap;
use std::sync::atomic::{AtomicBool, Ordering};
use std::sync::{Arc, Mutex};
use tokio::sync::watch;

const HARD_ROUND_CAP: usize = 100;

#[derive(Debug, Clone, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct StartRoundtableInput {
    #[serde(default)]
    pub project_id: String,
    #[serde(default)]
    pub cwd: String,
    #[serde(default)]
    pub title: String,
    pub topic: String,
    #[serde(default)]
    pub participants: Vec<RoundtableParticipant>,
    /// 0 = unlimited rounds until unanimous consensus
    #[serde(default)]
    pub max_rounds: usize,
    #[serde(default)]
    pub synthesizer_participant_id: String,
}

const DEFAULT_COLORS: &[&str] = &["#2563eb", "#0f766e", "#b45309", "#475569", "#4f46e5", "#be123c"];

struct SeatSpec<'a> {
    alias: &'a str,
    role: &'a str,
    responsibility: &'a str,
}

fn scenario_specs(preset: &str, count: usize) -> Vec<SeatSpec<'static>> {
    match preset {
        "review" => vec![
            SeatSpec {
                alias: "R1",
                role: "正确性与边界审查",
                responsibility: "重点核查逻辑漏洞、状态竞态、异常路径、空值边界与数据一致性，发现隐患必须给出具体文件与复现条件。",
            },
            SeatSpec {
                alias: "R2",
                role: "架构与可维护性审查",
                responsibility: "评估模块解耦程度、接口契约清晰度、代码重复与长期演进成本，避免过度设计或硬编码耦合。",
            },
            SeatSpec {
                alias: "R3",
                role: "性能、安全与体验审查",
                responsibility: "审查渲染帧率、阻塞 IO、权限与注入风险以及真实用户交互链路，给出可验证的量化改进项。",
            },
        ],
        "product" => vec![
            SeatSpec {
                alias: "P",
                role: "产品价值与范围",
                responsibility: "定义核心用户痛点、MVP 边界与主路径闭环，砍掉无意义的演示功能和伪需求。",
            },
            SeatSpec {
                alias: "D",
                role: "视觉与交互工艺",
                responsibility: "把关信息层级、圆角间距一致性、动效克制与反馈清晰度，拒绝浮夸装饰与臃肿表单。",
            },
            SeatSpec {
                alias: "E",
                role: "工程可行性与交付",
                responsibility: "评估实现成本、依赖风险、数据模型与测试验证方案，确保拍板后的方案能高确定性落地。",
            },
        ],
        "trio" => vec![
            SeatSpec {
                alias: "N",
                role: "架构与体验视角",
                responsibility: "提出整体架构、核心交互路径与产品取舍，平衡美观度与系统简洁性。",
            },
            SeatSpec {
                alias: "C",
                role: "工程实现与边界视角",
                responsibility: "从工程落地、接口契约、数据结构、并发与异常边界角度审查并完善方案。",
            },
            SeatSpec {
                alias: "H",
                role: "红队质疑与工具链视角",
                responsibility: "专门寻找方案盲区、隐藏耦合、工具链与运维风险，必要时调用本机插件/文件查证事实并提出反例。",
            },
        ],
        _ => {
            let all = [
                SeatSpec {
                    alias: "N",
                    role: "架构与体验视角",
                    responsibility: "提出整体架构、核心交互路径与产品取舍，平衡美观度与系统简洁性。",
                },
                SeatSpec {
                    alias: "C",
                    role: "工程实现与边界视角",
                    responsibility: "从工程落地、接口契约、数据结构、并发与异常边界角度审查并完善方案。",
                },
                SeatSpec {
                    alias: "H",
                    role: "红队质疑与工具链视角",
                    responsibility: "专门寻找方案盲区、隐藏耦合、工具链与运维风险，必要时调用本机插件/文件查证事实并提出反例。",
                },
                SeatSpec {
                    alias: "D",
                    role: "安全与性能审查",
                    responsibility: "识别性能瓶颈、资源泄漏、权限越界与输入校验漏洞。",
                },
                SeatSpec {
                    alias: "E",
                    role: "产品与用户视角",
                    responsibility: "站在最终使用者角度检验学习成本、文案清晰度与操作链路是否顺畅。",
                },
                SeatSpec {
                    alias: "F",
                    role: "测试与验收视角",
                    responsibility: "定义可复现的验收标准、回归测试矩阵与失败兜底策略。",
                },
            ];
            let target = count.clamp(2, 6);
            all.into_iter().take(target).collect()
        }
    }
}

pub fn preset_participants(hub: &Arc<EngineHub>, preset: &str) -> Vec<RoundtableParticipant> {
    let specs = scenario_specs(preset, if preset == "trio" { 3 } else { 2 });
    build_participants_from_specs(hub, &specs)
}

/// Generates a clean default lineup of 2-6 debating AI participants strictly from USABLE AI CLIs/APIs.
/// When only 1 provider is usable on the host (e.g. `agy` while `hermes` is unconfigured and `codex` is 402),
/// it intelligently pairs distinct contrasting models from that usable provider (e.g. Gemini 4 Neon <-> Claude Opus 5.5).
pub fn default_participants(hub: &Arc<EngineHub>, count: usize) -> Vec<RoundtableParticipant> {
    let specs = scenario_specs("debate", count);
    build_participants_from_specs(hub, &specs)
}

fn build_participants_from_specs(
    hub: &Arc<EngineHub>,
    specs: &[SeatSpec<'_>],
) -> Vec<RoundtableParticipant> {
    let providers = hub.providers_snapshot();
    let ai_provs: Vec<&AgentProvider> = providers
        .iter()
        .filter(|p| p.protocol != ProviderProtocol::Shell && p.enabled)
        .collect();
    let usable_provs: Vec<&AgentProvider> = ai_provs
        .iter()
        .copied()
        .filter(|p| p.usable)
        .collect();
    let avail_provs: Vec<&AgentProvider> = ai_provs
        .iter()
        .copied()
        .filter(|p| p.available)
        .collect();
    let pool = if !usable_provs.is_empty() {
        usable_provs
    } else if !avail_provs.is_empty() {
        avail_provs
    } else {
        ai_provs
    };
    if pool.is_empty() {
        return vec![];
    }

    let mut out = Vec::with_capacity(specs.len());
    let mut used_models_per_prov: HashMap<String, Vec<String>> = HashMap::new();

    for (idx, spec) in specs.iter().enumerate() {
        let prov = pool[idx % pool.len()];
        let already_used = used_models_per_prov.entry(prov.id.clone()).or_default();

        // Pick a contrasting distinct model if the same provider is reused across multiple seats
        let model = if already_used.is_empty() {
            if !prov.default_model.is_empty() {
                prov.default_model.clone()
            } else {
                prov.models
                    .iter()
                    .find(|m| !m.slug.is_empty())
                    .map(|m| m.slug.clone())
                    .unwrap_or_default()
            }
        } else {
            let first_family = already_used
                .first()
                .map(|s| s.split('-').next().unwrap_or("").to_lowercase())
                .unwrap_or_default();
            prov.models
                .iter()
                .find(|m| {
                    !m.slug.is_empty()
                        && !already_used.contains(&m.slug)
                        && !first_family.is_empty()
                        && m.slug.split('-').next().unwrap_or("").to_lowercase() != first_family
                })
                .or_else(|| {
                    prov.models
                        .iter()
                        .find(|m| !m.slug.is_empty() && !already_used.contains(&m.slug))
                })
                .map(|m| m.slug.clone())
                .unwrap_or_else(|| prov.default_model.clone())
        };
        if !model.is_empty() {
            already_used.push(model.clone());
        }

        let effort = prov
            .models
            .iter()
            .find(|m| m.slug == model)
            .map(|m| {
                if !m.default_effort.is_empty() {
                    m.default_effort.clone()
                } else if m.supported_efforts.iter().any(|e| e == "high") {
                    "high".into()
                } else {
                    m.supported_efforts.first().cloned().unwrap_or_default()
                }
            })
            .unwrap_or_default();

        let model_low = model.to_lowercase();
        let preferred_alias = if matches!(spec.alias, "R1" | "R2" | "R3" | "P" | "D" | "E") {
            spec.alias.to_string()
        } else if model_low.contains("claude") {
            "C".to_string()
        } else if model_low.contains("neon") {
            "N".to_string()
        } else if model_low.contains("gpt") || prov.id == "codex" {
            "G".to_string()
        } else {
            match prov.id.as_str() {
                "agy" => "N".to_string(),
                "hermes" => "H".to_string(),
                "claude" => "C".to_string(),
                "gemini" => "G".to_string(),
                _ => spec.alias.to_string(),
            }
        };
        let final_alias = if out.iter().any(|p: &RoundtableParticipant| p.alias == preferred_alias) {
            if !out.iter().any(|p: &RoundtableParticipant| p.alias == spec.alias) {
                spec.alias.to_string()
            } else {
                format!("{}{}", preferred_alias, idx + 1)
            }
        } else {
            preferred_alias
        };

        let disp_model = prov
            .models
            .iter()
            .find(|m| m.slug == model)
            .map(|m| m.display_name.clone())
            .filter(|s| !s.is_empty())
            .unwrap_or_else(|| {
                if !model.is_empty() {
                    model.clone()
                } else {
                    prov.name.clone()
                }
            });

        out.push(RoundtableParticipant {
            id: format!("p-{}", idx + 1),
            alias: final_alias,
            name: disp_model,
            role: spec.role.to_string(),
            provider_id: prov.id.clone(),
            model,
            effort,
            permission_mode: "read-only".into(),
            enable_plugins: true,
            selected_plugins: vec![],
            responsibility: spec.responsibility.to_string(),
            system_prompt: String::new(),
            color: DEFAULT_COLORS[idx % DEFAULT_COLORS.len()].to_string(),
            stance: "pending".into(),
            native_session_id: String::new(),
        });
    }
    out
}

/// Parses speaker reply into (visible_text, stance: "agreed" | "objecting" | "discussing", reply_to).
pub fn parse_turn_directives(raw: &str) -> (String, String, String) {
    let trimmed = raw.trim();
    if trimmed.is_empty() {
        return (String::new(), "discussing".into(), String::new());
    }

    let mut stance: Option<&'static str> = None;
    let mut reply_to = String::new();
    let mut cleaned_lines: Vec<&str> = Vec::new();
    for line in trimmed.lines() {
        let t = line.trim();
        let up = t.to_ascii_uppercase();
        if let Some(rest) = up
            .strip_prefix("[REPLY_TO:")
            .or_else(|| up.strip_prefix("REPLY_TO:"))
        {
            // Extract original casing from `t`
            let colon_pos = t.find(':').map(|i| i + 1).unwrap_or(t.len());
            let raw_val = t[colon_pos..].trim().trim_end_matches(']').trim();
            if !raw_val.is_empty() && !rest.trim().is_empty() {
                reply_to = raw_val.to_string();
            }
            continue;
        }
        if up == "[STANCE: AGREE]"
            || up == "[STANCE:AGREE]"
            || up == "STANCE: AGREE"
            || up == "[AGREE]"
        {
            stance = Some("agreed");
            continue;
        }
        if up == "[STANCE: CHALLENGE]"
            || up == "[STANCE:CHALLENGE]"
            || up == "STANCE: CHALLENGE"
            || up == "[STANCE: OBJECT]"
            || up == "[STANCE:OBJECT]"
            || up == "[OBJECT]"
        {
            stance = Some("objecting");
            continue;
        }
        if up == "[STANCE: DISCUSS]"
            || up == "[STANCE:DISCUSS]"
            || up == "STANCE: DISCUSS"
            || up == "[STANCE: PROPOSE]"
            || up == "[STANCE: REFINE]"
            || up == "[DISCUSS]"
        {
            stance = Some("discussing");
            continue;
        }
        cleaned_lines.push(line);
    }

    let mut clean = cleaned_lines.join("\n").trim().to_string();
    for (tag, st) in [
        ("[STANCE: AGREE]", "agreed"),
        ("[STANCE:AGREE]", "agreed"),
        ("[stance: agree]", "agreed"),
        ("[STANCE: CHALLENGE]", "objecting"),
        ("[STANCE:CHALLENGE]", "objecting"),
        ("[STANCE: OBJECT]", "objecting"),
        ("[STANCE: DISCUSS]", "discussing"),
        ("[STANCE:DISCUSS]", "discussing"),
        ("[stance: discuss]", "discussing"),
    ] {
        if clean.ends_with(tag) {
            stance = Some(st);
            clean = clean.trim_end_matches(tag).trim().to_string();
        }
    }

    let final_stance = if let Some(s) = stance {
        s.to_string()
    } else {
        infer_stance_from_text(&clean).to_string()
    };

    if clean.is_empty() && final_stance == "agreed" {
        clean = "同意当前方案。".into();
    }

    (clean, final_stance, reply_to)
}

/// Backward-compatible wrapper returning (visible_text, stance).
pub fn parse_stance(raw: &str) -> (String, String) {
    let (clean, stance, _) = parse_turn_directives(raw);
    (clean, stance)
}

fn infer_stance_from_text(text: &str) -> &'static str {
    let low = text.trim().to_lowercase();
    let char_count = text.chars().count();
    let has_objection = [
        "但是",
        "不过",
        "反对",
        "异议",
        "不同意",
        "建议修改",
        "还需",
        "补充一点",
        "有个问题",
        "however",
        "disagree",
        "object",
        "but ",
    ]
    .iter()
    .any(|kw| low.contains(kw));
    if has_objection {
        return "discussing";
    }
    let agrees = [
        "同意",
        "完全同意",
        "赞同",
        "一致同意",
        "达成一致",
        "没有异议",
        "无异议",
        "可以定案",
        "agree",
        "agreed",
        "lgtm",
        "consensus",
    ]
    .iter()
    .any(|kw| low.contains(kw));
    if agrees && char_count <= 260 {
        "agreed"
    } else {
        "discussing"
    }
}

pub fn start_roundtable(
    hub: Arc<EngineHub>,
    input: StartRoundtableInput,
) -> Result<RoundtableRun> {
    let topic = input.topic.trim().to_string();
    if topic.is_empty() {
        return Err(anyhow!("请输入圆桌讨论议题"));
    }

    let mut participants = if input.participants.is_empty() {
        default_participants(&hub, 2)
    } else {
        input.participants
    };
    if participants.len() < 2 {
        return Err(anyhow!("圆桌讨论至少需要 2 位参与模型"));
    }

    let providers = hub.providers_snapshot();
    for (idx, p) in participants.iter_mut().enumerate() {
        if p.id.trim().is_empty() {
            p.id = format!("p-{}", idx + 1);
        }
        if p.alias.trim().is_empty() {
            p.alias = format!("A{}", idx + 1);
        }
        if p.color.trim().is_empty() {
            p.color = DEFAULT_COLORS[idx % DEFAULT_COLORS.len()].to_string();
        }
        if p.permission_mode.trim().is_empty() {
            p.permission_mode = "read-only".into();
        }
        if p.name.trim().is_empty() {
            let prov_name = providers
                .iter()
                .find(|pr| pr.id == p.provider_id)
                .map(|pr| pr.name.clone())
                .unwrap_or_else(|| p.provider_id.clone());
            p.name = if !p.model.is_empty() {
                p.model.clone()
            } else {
                prov_name
            };
        }
        p.stance = "pending".into();
    }

    let title = if !input.title.trim().is_empty() {
        input.title.trim().to_string()
    } else {
        topic
            .lines()
            .next()
            .unwrap_or("多模型圆桌讨论")
            .chars()
            .take(36)
            .collect()
    };

    let now = Utc::now();
    let run = RoundtableRun {
        id: format!("rt-{}", uuid::Uuid::new_v4().simple()),
        project_id: input.project_id,
        cwd: input.cwd,
        title,
        topic,
        synthesizer_participant_id: if !input.synthesizer_participant_id.is_empty() {
            input.synthesizer_participant_id
        } else {
            participants[0].id.clone()
        },
        participants,
        max_rounds: input.max_rounds,
        current_round: 1,
        status: "running".into(),
        turns: vec![],
        final_consensus: String::new(),
        total_input_tokens: 0,
        total_output_tokens: 0,
        total_elapsed_ms: 0,
        error: String::new(),
        created_at: now,
        updated_at: now,
        finished_at: None,
    };

    hub.store.save_roundtable(&run)?;
    hub.emit(StreamEvent::RoundtableUpdated {
        run: Box::new(run.clone()),
    });

    spawn_roundtable_worker(hub, run.clone());
    Ok(run)
}

/// Host/Moderator interjects mid-discussion OR reopens a completed/stopped roundtable to continue debating.
pub fn interject_roundtable(
    hub: Arc<EngineHub>,
    id: &str,
    message: &str,
) -> Result<RoundtableRun> {
    let msg = message.trim();
    if msg.is_empty() {
        return Err(anyhow!("请输入主持人插话内容"));
    }

    // If a live worker is running, append directly into its shared state so it takes effect on the next speaker!
    if let Some(live_arc) = hub.get_live_roundtable(id) {
        let updated = {
            let mut guard = live_arc.lock().unwrap();
            let turn_index = guard.turns.len();
            let cur_round = guard.current_round.max(1);
            guard.turns.push(RoundtableTurn {
                id: format!("rtm-{}", uuid::Uuid::new_v4().simple()),
                round: cur_round,
                turn_index,
                participant_id: "moderator".into(),
                alias: "主持人".into(),
                speaker_name: "用户".into(),
                role: "主持人".into(),
                provider_id: String::new(),
                model: String::new(),
                effort: String::new(),
                color: "#b45309".into(),
                kind: "moderator".into(),
                stance: "neutral".into(),
                reply_to: "@全体".into(),
                content: msg.to_string(),
                thinking: String::new(),
                tool_calls: vec![],
                active_plugins: vec![],
                dispatched_prompt: String::new(),
                status: "completed".into(),
                elapsed_ms: 0,
                input_tokens: 0,
                output_tokens: 0,
                raw_log: String::new(),
                error: String::new(),
                created_at: Utc::now(),
            });
            for p in &mut guard.participants {
                p.stance = "discussing".into();
            }
            guard.updated_at = Utc::now();
            guard.clone()
        };
        let _ = hub.store.save_roundtable(&updated);
        hub.emit(StreamEvent::RoundtableUpdated {
            run: Box::new(updated.clone()),
        });
        return Ok(updated);
    }

    // Otherwise load from store, append moderator message, and restart the discussion seamlessly!
    let mut run = hub.store.load_roundtable(id)?;
    let turn_index = run.turns.len();
    run.current_round = run.current_round.saturating_add(1).max(1);
    run.turns.push(RoundtableTurn {
        id: format!("rtm-{}", uuid::Uuid::new_v4().simple()),
        round: run.current_round,
        turn_index,
        participant_id: "moderator".into(),
        alias: "主持人".into(),
        speaker_name: "用户".into(),
        role: "主持人".into(),
        provider_id: String::new(),
        model: String::new(),
        effort: String::new(),
        color: "#b45309".into(),
        kind: "moderator".into(),
        stance: "neutral".into(),
        reply_to: "@全体".into(),
        content: msg.to_string(),
        thinking: String::new(),
        tool_calls: vec![],
        active_plugins: vec![],
        dispatched_prompt: String::new(),
        status: "completed".into(),
        elapsed_ms: 0,
        input_tokens: 0,
        output_tokens: 0,
        raw_log: String::new(),
        error: String::new(),
        created_at: Utc::now(),
    });
    for p in &mut run.participants {
        p.stance = "discussing".into();
    }
    run.status = "running".into();
    run.error.clear();
    run.finished_at = None;
    run.updated_at = Utc::now();
    hub.store.save_roundtable(&run)?;
    hub.emit(StreamEvent::RoundtableUpdated {
        run: Box::new(run.clone()),
    });

    spawn_roundtable_worker(hub, run.clone());
    Ok(run)
}

/// Immediately asks the roundtable to synthesize the final consensus based on current discussion.
pub fn conclude_roundtable(hub: Arc<EngineHub>, id: &str) -> Result<RoundtableRun> {
    if let Some(flag) = hub.get_roundtable_conclude_flag(id) {
        flag.store(true, Ordering::SeqCst);
        let run = hub.store.load_roundtable(id)?;
        return Ok(run);
    }

    let mut run = hub.store.load_roundtable(id)?;
    run.status = "running".into();
    run.error.clear();
    run.updated_at = Utc::now();
    hub.store.save_roundtable(&run)?;
    hub.emit(StreamEvent::RoundtableUpdated {
        run: Box::new(run.clone()),
    });

    let hub_c = Arc::clone(&hub);
    let run_c = run.clone();
    tokio::spawn(async move {
        let cancel_key = format!("roundtable:{}", run_c.id);
        let cancel_rx = hub_c.register_cancel(&cancel_key);
        let shared = Arc::new(Mutex::new(run_c.clone()));
        let _ = run_consensus_synthesis(&hub_c, &shared, cancel_rx).await;
        hub_c.clear_cancel(&cancel_key);
    });

    Ok(run)
}

pub fn cancel_roundtable(hub: &Arc<EngineHub>, id: &str) -> bool {
    hub.cancel_run(&format!("roundtable:{}", id))
}

fn spawn_roundtable_worker(hub: Arc<EngineHub>, initial_run: RoundtableRun) {
    let run_id = initial_run.id.clone();
    let shared = Arc::new(Mutex::new(initial_run));
    let conclude_flag = Arc::new(AtomicBool::new(false));
    hub.register_live_roundtable(&run_id, Arc::clone(&shared), Arc::clone(&conclude_flag));

    tokio::spawn(async move {
        let cancel_key = format!("roundtable:{}", run_id);
        let cancel_rx = hub.register_cancel(&cancel_key);

        let res = execute_roundtable_loop(&hub, &shared, cancel_rx, Arc::clone(&conclude_flag)).await;
        if let Err(err) = res {
            let final_run = {
                let mut g = shared.lock().unwrap();
                let is_cancel = err.to_string().contains("取消");
                g.status = if is_cancel {
                    "stopped".into()
                } else {
                    "failed".into()
                };
                if !is_cancel {
                    g.error = err.to_string();
                }
                g.updated_at = Utc::now();
                g.finished_at = Some(Utc::now());
                g.clone()
            };
            let _ = hub.store.save_roundtable(&final_run);
            hub.emit(StreamEvent::RoundtableUpdated {
                run: Box::new(final_run),
            });
        }

        hub.clear_live_roundtable(&run_id);
        hub.clear_cancel(&cancel_key);
    });
}

async fn execute_roundtable_loop(
    hub: &Arc<EngineHub>,
    shared: &Arc<Mutex<RoundtableRun>>,
    cancel_rx: watch::Receiver<bool>,
    conclude_flag: Arc<AtomicBool>,
) -> Result<()> {
    let (max_rounds, p_count, start_round) = {
        let g = shared.lock().unwrap();
        let cap = if g.max_rounds == 0 {
            HARD_ROUND_CAP
        } else {
            g.max_rounds.min(HARD_ROUND_CAP)
        };
        (cap, g.participants.len(), g.current_round.max(1))
    };

    let mut consecutive_agrees: usize = 0;
    let mut last_seen_turn_count: usize = { shared.lock().unwrap().turns.len() };
    let mut substantive_speeches: usize = {
        shared
            .lock()
            .unwrap()
            .turns
            .iter()
            .filter(|t| t.kind == "speech" && t.status == "completed")
            .count()
    };

    let mut reached_consensus = false;

    'outer: for round in start_round..=(start_round + max_rounds - 1) {
        {
            let mut g = shared.lock().unwrap();
            g.current_round = round;
            g.updated_at = Utc::now();
            let snap = g.clone();
            drop(g);
            let _ = hub.store.save_roundtable(&snap);
            hub.emit(StreamEvent::RoundtableUpdated {
                run: Box::new(snap),
            });
        }

        for p_idx in 0..p_count {
            if *cancel_rx.borrow() {
                return Err(anyhow!("圆桌讨论已被用户取消"));
            }
            if conclude_flag.load(Ordering::SeqCst) {
                reached_consensus = true;
                break 'outer;
            }

            // Detect moderator interjection that arrived while previous speaker was running
            {
                let g = shared.lock().unwrap();
                if g.turns.len() > last_seen_turn_count {
                    consecutive_agrees = 0;
                }
            }

            let stance = run_single_speaker_turn(hub, shared, round, p_idx, cancel_rx.clone()).await?;
            last_seen_turn_count = shared.lock().unwrap().turns.len();

            if stance == "agreed" {
                consecutive_agrees += 1;
                let snap = {
                    let mut g = shared.lock().unwrap();
                    if let Some(p) = g.participants.get_mut(p_idx) {
                        p.stance = "agreed".into();
                    }
                    g.updated_at = Utc::now();
                    g.clone()
                };
                let _ = hub.store.save_roundtable(&snap);
                hub.emit(StreamEvent::RoundtableUpdated {
                    run: Box::new(snap),
                });

                // Unanimous consensus! All participants consecutively agreed after at least 1 substantive speech.
                if consecutive_agrees >= p_count && substantive_speeches >= 1 {
                    reached_consensus = true;
                    break 'outer;
                }
            } else {
                substantive_speeches += 1;
                consecutive_agrees = 0;
                let next_stance = if stance == "objecting" {
                    "objecting"
                } else {
                    "discussing"
                };
                let snap = {
                    let mut g = shared.lock().unwrap();
                    for (i, p) in g.participants.iter_mut().enumerate() {
                        if i == p_idx {
                            p.stance = next_stance.into();
                        } else if p.stance == "agreed" {
                            p.stance = "discussing".into();
                        }
                    }
                    g.updated_at = Utc::now();
                    g.clone()
                };
                let _ = hub.store.save_roundtable(&snap);
                hub.emit(StreamEvent::RoundtableUpdated {
                    run: Box::new(snap),
                });
            }

            if conclude_flag.load(Ordering::SeqCst) {
                reached_consensus = true;
                break 'outer;
            }
        }
    }

    if reached_consensus || conclude_flag.load(Ordering::SeqCst) {
        run_consensus_synthesis(hub, shared, cancel_rx).await?;
    } else {
        // Max round limit reached — still synthesize final consensus cleanly so user gets a result!
        run_consensus_synthesis(hub, shared, cancel_rx).await?;
    }
    Ok(())
}

fn resolve_active_plugins(p: &RoundtableParticipant, provider: &AgentProvider) -> Vec<String> {
    if !p.enable_plugins {
        return vec![];
    }
    if !p.selected_plugins.is_empty() {
        return p.selected_plugins.clone();
    }
    provider
        .installed_plugins
        .iter()
        .filter(|pl| pl.enabled)
        .map(|pl| pl.name.clone())
        .collect()
}

fn clip_prompt_log(s: &str, max_chars: usize) -> String {
    if s.chars().count() <= max_chars {
        s.to_string()
    } else {
        let mut out: String = s.chars().take(max_chars).collect();
        out.push_str("\n...[已截断]");
        out
    }
}

async fn run_single_speaker_turn(
    hub: &Arc<EngineHub>,
    shared: &Arc<Mutex<RoundtableRun>>,
    round: usize,
    p_idx: usize,
    cancel_rx: watch::Receiver<bool>,
) -> Result<String> {
    let (run_id, cwd, participant) = {
        let g = shared.lock().unwrap();
        let p = g
            .participants
            .get(p_idx)
            .cloned()
            .ok_or_else(|| anyhow!("参与成员索引越界"))?;
        (g.id.clone(), g.cwd.clone(), p)
    };

    let providers = hub.providers_snapshot();
    let provider = providers
        .iter()
        .find(|pr| pr.id == participant.provider_id)
        .cloned()
        .ok_or_else(|| anyhow!("未找到引擎: {}", participant.provider_id))?;

    let active_plugins = resolve_active_plugins(&participant, &provider);
    let (prompt_text, default_reply_to) = {
        let g = shared.lock().unwrap();
        let last_other = g
            .turns
            .iter()
            .rev()
            .find(|t| {
                t.status == "completed"
                    && t.participant_id != participant.id
                    && !t.content.trim().is_empty()
            })
            .map(|t| format!("@{}", t.alias))
            .unwrap_or_default();
        (
            build_speaker_prompt(&g, &participant, &active_plugins, round),
            last_other,
        )
    };
    let full_dispatched = if !participant.system_prompt.trim().is_empty() {
        format!(
            "[自定义补充规则]\n{}\n\n{}",
            participant.system_prompt.trim(),
            prompt_text
        )
    } else {
        prompt_text.clone()
    };

    let turn_id = format!("rtt-{}", uuid::Uuid::new_v4().simple());
    let turn_snap = {
        let mut g = shared.lock().unwrap();
        let turn_index = g.turns.len();
        let t = RoundtableTurn {
            id: turn_id.clone(),
            round,
            turn_index,
            participant_id: participant.id.clone(),
            alias: participant.alias.clone(),
            speaker_name: participant.name.clone(),
            role: participant.role.clone(),
            provider_id: participant.provider_id.clone(),
            model: participant.model.clone(),
            effort: participant.effort.clone(),
            color: participant.color.clone(),
            kind: "speech".into(),
            stance: "discussing".into(),
            reply_to: default_reply_to.clone(),
            content: String::new(),
            thinking: String::new(),
            tool_calls: vec![],
            active_plugins: active_plugins.clone(),
            dispatched_prompt: clip_prompt_log(&full_dispatched, 16_000),
            status: "running".into(),
            elapsed_ms: 0,
            input_tokens: 0,
            output_tokens: 0,
            raw_log: String::new(),
            error: String::new(),
            created_at: Utc::now(),
        };
        g.turns.push(t);
        g.updated_at = Utc::now();
        g.clone()
    };
    let _ = hub.store.save_roundtable(&turn_snap);
    hub.emit(StreamEvent::RoundtableUpdated {
        run: Box::new(turn_snap),
    });

    let req = RunRequest {
        provider,
        cwd,
        prompt: prompt_text,
        system_prompt: participant.system_prompt.clone(),
        messages: vec![],
        model: participant.model.clone(),
        effort: participant.effort.clone(),
        permission_mode: participant.permission_mode.clone(),
        enable_plugins: participant.enable_plugins,
        session_id: String::new(),
        temperature: None,
        extra_env: HashMap::new(),
    };

    let hub_e = Arc::clone(hub);
    let rid_e = run_id.clone();
    let tid_e = turn_id.clone();
    let emit: EmitFn = Arc::new(move |delta| match delta {
        RunDelta::Text(d) => hub_e.emit(StreamEvent::RoundtableTurnDelta {
            roundtable_id: rid_e.clone(),
            turn_id: tid_e.clone(),
            channel: "text".into(),
            delta: d,
        }),
        RunDelta::ReplaceText(d) => hub_e.emit(StreamEvent::RoundtableTurnDelta {
            roundtable_id: rid_e.clone(),
            turn_id: tid_e.clone(),
            channel: "replace_text".into(),
            delta: d,
        }),
        RunDelta::Thinking(d) => hub_e.emit(StreamEvent::RoundtableTurnDelta {
            roundtable_id: rid_e.clone(),
            turn_id: tid_e.clone(),
            channel: "thinking".into(),
            delta: d,
        }),
        RunDelta::ToolCall(tc) => hub_e.emit(StreamEvent::RoundtableTurnTool {
            roundtable_id: rid_e.clone(),
            turn_id: tid_e.clone(),
            tool_call: tc,
        }),
        RunDelta::Log(l) => hub_e.emit(StreamEvent::RoundtableTurnDelta {
            roundtable_id: rid_e.clone(),
            turn_id: tid_e.clone(),
            channel: "log".into(),
            delta: l,
        }),
        _ => {}
    });

    let res = hub.runner.execute(req, cancel_rx, emit).await;
    match res {
        Ok(out) => {
            let (clean_text, stance, parsed_reply_to) = parse_turn_directives(&out.final_text);
            let final_reply_to = if !parsed_reply_to.is_empty() {
                parsed_reply_to
            } else {
                default_reply_to
            };
            let snap = {
                let mut g = shared.lock().unwrap();
                if let Some(t) = g.turns.iter_mut().find(|x| x.id == turn_id) {
                    t.content = clean_text;
                    t.thinking = out.thinking;
                    t.tool_calls = out.tool_calls;
                    t.stance = stance.clone();
                    t.reply_to = final_reply_to;
                    t.status = "completed".into();
                    t.elapsed_ms = out.elapsed_ms;
                    t.input_tokens = out.input_tokens;
                    t.output_tokens = out.output_tokens;
                    t.raw_log = out.raw_log;
                }
                g.total_input_tokens += out.input_tokens;
                g.total_output_tokens += out.output_tokens;
                g.total_elapsed_ms += out.elapsed_ms;
                g.updated_at = Utc::now();
                g.clone()
            };
            let _ = hub.store.save_roundtable(&snap);
            hub.emit(StreamEvent::RoundtableUpdated {
                run: Box::new(snap),
            });
            Ok(stance)
        }
        Err(err) => {
            let snap = {
                let mut g = shared.lock().unwrap();
                if let Some(t) = g.turns.iter_mut().find(|x| x.id == turn_id) {
                    t.status = "failed".into();
                    t.error = err.to_string();
                }
                g.updated_at = Utc::now();
                g.clone()
            };
            let _ = hub.store.save_roundtable(&snap);
            hub.emit(StreamEvent::RoundtableUpdated {
                run: Box::new(snap),
            });
            Err(err)
        }
    }
}

async fn run_consensus_synthesis(
    hub: &Arc<EngineHub>,
    shared: &Arc<Mutex<RoundtableRun>>,
    cancel_rx: watch::Receiver<bool>,
) -> Result<()> {
    let (run_id, cwd, synth_participant, synth_prompt, round) = {
        let g = shared.lock().unwrap();
        let sp = g
            .participants
            .iter()
            .find(|p| p.id == g.synthesizer_participant_id)
            .or_else(|| g.participants.first())
            .cloned()
            .ok_or_else(|| anyhow!("缺少定案汇总成员"))?;
        let prompt = build_consensus_synthesis_prompt(&g);
        (g.id.clone(), g.cwd.clone(), sp, prompt, g.current_round.max(1))
    };

    let providers = hub.providers_snapshot();
    let provider = providers
        .iter()
        .find(|pr| pr.id == synth_participant.provider_id)
        .cloned()
        .ok_or_else(|| anyhow!("未找到定案引擎: {}", synth_participant.provider_id))?;

    let turn_id = format!("rtc-{}", uuid::Uuid::new_v4().simple());
    let snap = {
        let mut g = shared.lock().unwrap();
        let turn_index = g.turns.len();
        g.turns.push(RoundtableTurn {
            id: turn_id.clone(),
            round,
            turn_index,
            participant_id: synth_participant.id.clone(),
            alias: "定案".into(),
            speaker_name: format!("{}（最终定案汇总）", synth_participant.alias),
            role: "共识汇总".into(),
            provider_id: synth_participant.provider_id.clone(),
            model: synth_participant.model.clone(),
            effort: synth_participant.effort.clone(),
            color: "#0f766e".into(),
            kind: "consensus".into(),
            stance: "agreed".into(),
            reply_to: "@全体".into(),
            content: String::new(),
            thinking: String::new(),
            tool_calls: vec![],
            active_plugins: resolve_active_plugins(&synth_participant, &provider),
            dispatched_prompt: clip_prompt_log(&synth_prompt, 16_000),
            status: "running".into(),
            elapsed_ms: 0,
            input_tokens: 0,
            output_tokens: 0,
            raw_log: String::new(),
            error: String::new(),
            created_at: Utc::now(),
        });
        g.updated_at = Utc::now();
        g.clone()
    };
    let _ = hub.store.save_roundtable(&snap);
    hub.emit(StreamEvent::RoundtableUpdated {
        run: Box::new(snap),
    });

    let req = RunRequest {
        provider,
        cwd,
        prompt: synth_prompt,
        system_prompt: String::new(),
        messages: vec![],
        model: synth_participant.model.clone(),
        effort: synth_participant.effort.clone(),
        permission_mode: "read-only".into(),
        enable_plugins: synth_participant.enable_plugins,
        session_id: String::new(),
        temperature: None,
        extra_env: HashMap::new(),
    };

    let hub_e = Arc::clone(hub);
    let rid_e = run_id.clone();
    let tid_e = turn_id.clone();
    let emit: EmitFn = Arc::new(move |delta| match delta {
        RunDelta::Text(d) => hub_e.emit(StreamEvent::RoundtableTurnDelta {
            roundtable_id: rid_e.clone(),
            turn_id: tid_e.clone(),
            channel: "text".into(),
            delta: d,
        }),
        RunDelta::ReplaceText(d) => hub_e.emit(StreamEvent::RoundtableTurnDelta {
            roundtable_id: rid_e.clone(),
            turn_id: tid_e.clone(),
            channel: "replace_text".into(),
            delta: d,
        }),
        _ => {}
    });

    let out = hub.runner.execute(req, cancel_rx, emit).await?;
    let final_snap = {
        let mut g = shared.lock().unwrap();
        if let Some(t) = g.turns.iter_mut().find(|x| x.id == turn_id) {
            t.content = out.final_text.trim().to_string();
            t.thinking = out.thinking;
            t.tool_calls = out.tool_calls;
            t.status = "completed".into();
            t.elapsed_ms = out.elapsed_ms;
            t.input_tokens = out.input_tokens;
            t.output_tokens = out.output_tokens;
            t.raw_log = out.raw_log;
        }
        g.final_consensus = out.final_text.trim().to_string();
        g.status = "consensus".into();
        g.total_input_tokens += out.input_tokens;
        g.total_output_tokens += out.output_tokens;
        g.total_elapsed_ms += out.elapsed_ms;
        g.updated_at = Utc::now();
        g.finished_at = Some(Utc::now());
        g.clone()
    };
    hub.store.save_roundtable(&final_snap)?;
    hub.emit(StreamEvent::RoundtableUpdated {
        run: Box::new(final_snap),
    });
    Ok(())
}

fn format_transcript(run: &RoundtableRun) -> String {
    let completed: Vec<&RoundtableTurn> = run
        .turns
        .iter()
        .filter(|t| t.status == "completed" && !t.content.trim().is_empty())
        .collect();
    if completed.is_empty() {
        return "（尚无发言，你是首位发言者，请直接提出清晰的初始方案或核心观点。）".into();
    }

    // Compact very old turns if discussion exceeds 14 turns so context stays sharp & fast
    let mut lines = Vec::new();
    let total = completed.len();
    if total > 14 {
        lines.push(format!("（前 {} 条较早讨论要点摘要）", total - 12));
        for t in &completed[..(total - 12)] {
            let short: String = t.content.chars().take(180).collect();
            lines.push(format!("- [R{} {}]: {}", t.round, t.alias, short.replace('\n', " ")));
        }
        lines.push("\n（近期完整讨论记录）".into());
        for t in &completed[(total - 12)..] {
            let st_tag = if t.stance == "agreed" { " [已同意]" } else { "" };
            lines.push(format!(
                "### 第 {} 轮 · {} ({}){}\n{}",
                t.round, t.alias, t.speaker_name, st_tag, t.content
            ));
        }
    } else {
        for t in &completed {
            let st_tag = if t.stance == "agreed" { " [已同意]" } else { "" };
            lines.push(format!(
                "### 第 {} 轮 · {} ({}){}\n{}",
                t.round, t.alias, t.speaker_name, st_tag, t.content
            ));
        }
    }
    lines.join("\n\n")
}

fn build_speaker_prompt(
    run: &RoundtableRun,
    me: &RoundtableParticipant,
    active_plugins: &[String],
    round: usize,
) -> String {
    let roster: Vec<String> = run
        .participants
        .iter()
        .map(|p| {
            let mark = if p.id == me.id { "（你）" } else { "" };
            let st_label = match p.stance.as_str() {
                "agreed" => "已同意",
                "objecting" => "有异议",
                "discussing" => "讨论中",
                _ => "待发言",
            };
            let resp = if p.responsibility.trim().is_empty() {
                String::new()
            } else {
                format!(" — 分工边界：{}", p.responsibility.trim())
            };
            format!(
                "- @{} · {}{}{} [当前立场: {}]{}",
                p.alias,
                p.name,
                if p.role.is_empty() {
                    String::new()
                } else {
                    format!(" ({})", p.role)
                },
                mark,
                st_label,
                resp
            )
        })
        .collect();

    let my_contract = if me.responsibility.trim().is_empty() {
        if me.role.trim().is_empty() {
            "从客观工程与产品事实出发独立判断，与其余成员充分交锋直至达成唯一高质量定案。".to_string()
        } else {
            format!("严格立足「{}」视角提出独立判断，不与其余席位重复空话。", me.role.trim())
        }
    } else {
        me.responsibility.trim().to_string()
    };

    let plugin_hint = if !me.enable_plugins {
        "当前席位已关闭外部插件调用，请仅凭推理与已有讨论内容作答。".to_string()
    } else if !active_plugins.is_empty() {
        format!(
            "当前席位允许调用以下官方插件 / MCP（按需取证，不要编造未查证的事实）：{}。",
            active_plugins.join(", ")
        )
    } else {
        "你可以按需调用本机 CLI 已启用的官方插件、MCP 工具或读取当前项目文件来查证事实，再给出有依据的判断。".to_string()
    };

    let agents_md = if !run.cwd.trim().is_empty() {
        let raw_spec = crate::git::read_project_spec(&run.cwd);
        if raw_spec.trim().is_empty() {
            String::new()
        } else {
            format!(
                "\n【项目共享规范 (AGENTS.md)】\n{}\n",
                clip_prompt_log(raw_spec.trim(), 2400)
            )
        }
    } else {
        String::new()
    };

    let prev_turn = run
        .turns
        .iter()
        .rev()
        .find(|t| t.status == "completed" && !t.content.trim().is_empty());
    let focus_hint = match prev_turn {
        None => "你是本场会议首位发言者，请围绕你的岗位分工直接给出清晰、可落地、经得起质询的初始方案。".to_string(),
        Some(prev) => format!(
            "上一位发言者是「@{} ({})」[{}]。你必须先直接回应 @{} 提出的具体观点/质疑（逐条说明：哪些同意、哪些反对及理由、具体修改建议），再给出更新后的收敛方案。",
            prev.alias,
            prev.role,
            if prev.stance == "objecting" { "提出了异议" } else if prev.stance == "agreed" { "表示同意" } else { "提出了方案/补充" },
            prev.alias
        ),
    };

    let r1_rule = if round == 1 && prev_turn.is_some() {
        "（首轮审查原则：除非上一位方案已经无懈可击，否则请务必从你的专属职责视角指出至少 1~2 个真实盲区、边界风险或可优化细节，避免敷衍附和。）\n"
    } else {
        ""
    };

    format!(
        "你正在参加一场多 AI 圆桌共识会议（Quorum），目标是与其余成员分工交锋并收敛出唯一可直接落地的最终定案。\n\
         \n\
         【会议议题】\n{}\n\
         \n\
         【你的岗位职责契约】\n\
         - 席位代号：@{} ({})\n\
         - 负责视角：{}\n\
         - 职责边界：{}\n\
         - 当前轮次：第 {} 轮\n\
         - 插件与查证能力：{}\n\
         \n\
         【全体参会阵容与分工（请尊重彼此分工边界，不要越界重复）】\n{}\n\
         {}\n\
         【历史讨论记录】\n{}\n\
         \n\
         【本轮回应焦点】\n{}\n\
         {}\
         【严格发言与状态协议】\n\
         1. 直接切入实质：优先回应上一位成员或主持人（用户）的最新指示，引用其代号（如 @N / @C）逐点讨论。\n\
         2. 如有主持人（用户）插话，必须将其视为最高优先级约束。\n\
         3. 在回复的**倒数第二行**单独写明你主要回应的对象，例如：`[REPLY_TO: @N]`（首发可写 `[REPLY_TO: @全体]`）。\n\
         4. 在回复的**最后一行**单独写明你的立场标记（三选一）：\n\
            - 有明确反驳或关键风险需修改：`[STANCE: CHALLENGE]`\n\
            - 提出方案、补充细化或仍有待决项：`[STANCE: DISCUSS]`\n\
            - 完全认同当前最新方案且无需再改：`[STANCE: AGREE]`\n\
         5. 当所有参会成员连续一致输出 `[STANCE: AGREE]` 后，会议自动收束并汇总最终定案。",
        run.topic,
        me.alias,
        me.name,
        if me.role.is_empty() { "自由讨论" } else { &me.role },
        my_contract,
        round,
        plugin_hint,
        roster.join("\n"),
        agents_md,
        format_transcript(run),
        focus_hint,
        r1_rule,
    )
}

fn build_consensus_synthesis_prompt(run: &RoundtableRun) -> String {
    format!(
        "全体参会 AI 成员已就以下议题完成圆桌讨论并达成共识，请你整理输出一份清晰、可直接落地的**最终定案**。\n\
         \n\
         【原始议题】\n{}\n\
         \n\
         【完整圆桌讨论记录】\n{}\n\
         \n\
         【输出要求】\n\
         请用简洁专业的中文 Markdown 输出，开头直接标明「最终结果确定：...」，包含：\n\
         1. 核心结论与最终拍板方案\n\
         2. 关键技术/产品/交互决策与取舍理由\n\
         3. 下一步可直接执行的任务分工清单（如适用于开发实施）",
        run.topic,
        format_transcript(run),
    )
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::runner::{AgentRunner, RunFuture, RunOutput};
    use crate::store::Store;
    use std::sync::atomic::AtomicUsize;
    use tempfile::tempdir;

    struct DebateMockRunner {
        step: AtomicUsize,
        recorded: Mutex<Vec<(String, String, String, bool)>>,
    }

    impl AgentRunner for DebateMockRunner {
        fn execute<'a>(
            &'a self,
            req: RunRequest,
            _cancel_rx: watch::Receiver<bool>,
            emit: EmitFn,
        ) -> RunFuture<'a> {
            self.recorded.lock().unwrap().push((
                req.provider.id.clone(),
                req.model.clone(),
                req.effort.clone(),
                req.enable_plugins,
            ));
            let n = self.step.fetch_add(1, Ordering::SeqCst);
            Box::pin(async move {
                // Simulate: N proposes -> C challenges @N -> N agrees @C -> C agrees @N -> Final Consensus Synthesis!
                let (text, tools) = match n {
                    0 => (
                        "建议用 Rust + Flutter，界面走瑞士极简风。\n[REPLY_TO: @全体]\n[STANCE: DISCUSS]",
                        vec![ToolCallItem {
                            id: "tc-1".into(),
                            name: "figma_inspect".into(),
                            summary: "Checked design tokens via official plugin".into(),
                            ok: true,
                            ..Default::default()
                        }],
                    ),
                    1 => (
                        "@N 架构赞同，但建议把模型与思考强度彻底拆开成独立选项。\n[REPLY_TO: @N]\n[STANCE: CHALLENGE]",
                        vec![],
                    ),
                    2 => ("@C 完全同意拆开模型与思考强度。\n[REPLY_TO: @C]\n[STANCE: AGREE]", vec![]),
                    3 => ("@N 同意。\n[REPLY_TO: @N]\n[STANCE: AGREE]", vec![]),
                    _ => (
                        "最终结果确定：采用 Rust + Flutter 架构，模型与思考强度解耦，极简克制界面。",
                        vec![],
                    ),
                };
                for tc in &tools {
                    emit(RunDelta::ToolCall(tc.clone()));
                }
                emit(RunDelta::ReplaceText(text.to_string()));
                Ok(RunOutput {
                    final_text: text.to_string(),
                    tool_calls: tools,
                    input_tokens: 100,
                    output_tokens: 50,
                    elapsed_ms: 15,
                    ..Default::default()
                })
            })
        }
    }

    #[tokio::test]
    async fn test_unlimited_roundtable_reaches_unanimous_consensus() {
        let dir = tempdir().unwrap();
        let store = Arc::new(Store::open_at(dir.path().to_path_buf()).unwrap());
        let mock = Arc::new(DebateMockRunner {
            step: AtomicUsize::new(0),
            recorded: Mutex::new(vec![]),
        });
        let hub = EngineHub::new(store, mock.clone());
        let mut provs = crate::registry::builtin_providers();
        for p in &mut provs {
            if matches!(p.id.as_str(), "agy" | "codex") {
                p.available = true;
                p.usable = true;
                p.online_status = "online".into();
            }
        }
        hub.set_providers_for_test(provs);

        let run = start_roundtable(
            Arc::clone(&hub),
            StartRoundtableInput {
                project_id: "p1".into(),
                cwd: dir.path().to_string_lossy().to_string(),
                title: "音乐播放器技术选型".into(),
                topic: "讨论一款桌面音乐播放器的最佳技术架构与交互方案".into(),
                participants: vec![
                    RoundtableParticipant {
                        id: "p-n".into(),
                        alias: "N".into(),
                        name: "Gemini 4 Neon".into(),
                        role: "架构与体验".into(),
                        provider_id: "agy".into(),
                        model: "gemini-4-neon".into(),
                        effort: "xhigh".into(),
                        permission_mode: "read-only".into(),
                        enable_plugins: true,
                        selected_plugins: vec!["figma".into()],
                        responsibility: "负责系统架构与交互审美把关".into(),
                        ..Default::default()
                    },
                    RoundtableParticipant {
                        id: "p-c".into(),
                        alias: "C".into(),
                        name: "GPT-6.2-Astra".into(),
                        role: "核心工程".into(),
                        provider_id: "codex".into(),
                        model: "gpt-6.2-astra".into(),
                        effort: "high".into(),
                        permission_mode: "read-only".into(),
                        enable_plugins: true,
                        selected_plugins: vec![],
                        responsibility: "负责工程落地与边界异常审查".into(),
                        ..Default::default()
                    },
                ],
                max_rounds: 0, // unlimited!
                synthesizer_participant_id: "p-n".into(),
            },
        )
        .unwrap();

        for _ in 0..100 {
            tokio::time::sleep(std::time::Duration::from_millis(20)).await;
            let cur = hub.store.load_roundtable(&run.id).unwrap();
            if cur.status != "running" {
                assert_eq!(cur.status, "consensus");
                assert!(cur.final_consensus.contains("最终结果确定"));
                // 4 speeches (N, C, N-agree, C-agree) + 1 final consensus turn = 5 turns
                assert_eq!(cur.turns.len(), 5);
                assert_eq!(cur.turns[0].tool_calls.len(), 1);
                assert_eq!(cur.turns[0].active_plugins, vec!["figma".to_string()]);
                assert!(cur.turns[0].dispatched_prompt.contains("负责系统架构与交互审美把关"));
                assert_eq!(cur.turns[1].stance, "objecting");
                assert_eq!(cur.turns[1].reply_to, "@N");
                assert!(cur.turns[1].dispatched_prompt.contains("建议用 Rust + Flutter"));
                assert_eq!(cur.turns[2].stance, "agreed");
                assert_eq!(cur.turns[2].reply_to, "@C");
                assert_eq!(cur.turns[3].stance, "agreed");
                assert_eq!(cur.turns[4].kind, "consensus");
                let rec = mock.recorded.lock().unwrap();
                assert_eq!(rec[0], ("agy".into(), "gemini-4-neon".into(), "xhigh".into(), true));
                assert_eq!(rec[1], ("codex".into(), "gpt-6.2-astra".into(), "high".into(), true));
                return;
            }
        }
        panic!("Roundtable did not reach consensus in time");
    }
}
