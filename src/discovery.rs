use crate::model::*;
use crate::registry::builtin_providers;
use chrono::{DateTime, Utc};
use regex::Regex;
use std::collections::HashMap;
use std::path::{Path, PathBuf};
use std::sync::OnceLock;
use std::time::{Duration, Instant};
use tokio::process::Command;

#[cfg(target_os = "windows")]
const CREATE_NO_WINDOW: u32 = 0x08000000;

fn semver_re() -> &'static Regex {
    static RE: OnceLock<Regex> = OnceLock::new();
    RE.get_or_init(|| Regex::new(r"\b\d+\.\d+\.\d+(?:-[0-9A-Za-z.-]+)?\b").unwrap())
}

#[derive(Debug, Clone)]
pub struct DiscoveryScanner {
    pub home_dir: PathBuf,
    pub probe_exec: bool,
}

impl Default for DiscoveryScanner {
    fn default() -> Self {
        Self::new()
    }
}

impl DiscoveryScanner {
    pub fn new() -> Self {
        Self {
            home_dir: dirs::home_dir().unwrap_or_default(),
            probe_exec: true,
        }
    }

    /// Merges built-in declarative AI providers with persisted user overrides & custom providers,
    /// then concurrently probes availability, versions, clean base models, online status, quotas & official plugins.
    pub async fn scan_all(
        &self,
        overrides: &HashMap<String, AgentProvider>,
        deleted_builtins: &[String],
    ) -> Vec<AgentProvider> {
        let mut merged: Vec<AgentProvider> = Vec::new();
        let mut seen = std::collections::HashSet::new();

        for mut bp in builtin_providers() {
            if deleted_builtins.iter().any(|d| d == &bp.id) {
                continue;
            }
            if let Some(ov) = overrides.get(&bp.id) {
                let builtin_cli = bp.cli.clone();
                bp = ov.clone();
                bp.builtin = true;
                // Auto-migrate legacy broken agy CLI recipe (`-p --output-format stream-json`)
                if bp.id == "agy"
                    && let (Some(cli), Some(bcli)) = (bp.cli.as_mut(), builtin_cli)
                    && cli.base_args.first().map(|s| s.as_str()) == Some("-p")
                {
                    cli.base_args = bcli.base_args;
                    cli.permission_flags = bcli.permission_flags;
                }
            }
            seen.insert(bp.id.clone());
            merged.push(bp);
        }

        // Append user-created custom AI providers (ignore any legacy shell-runner overrides)
        let mut customs: Vec<AgentProvider> = overrides
            .values()
            .filter(|p| {
                !seen.contains(&p.id)
                    && p.id != "shell-runner"
                    && p.protocol != ProviderProtocol::Shell
            })
            .cloned()
            .collect();
        customs.sort_by(|a, b| a.name.cmp(&b.name));
        merged.extend(customs);

        let mut handles = Vec::with_capacity(merged.len());
        for provider in merged {
            let scanner = self.clone();
            handles.push(tokio::spawn(async move {
                scanner.probe_provider(provider).await
            }));
        }

        let mut results = Vec::with_capacity(handles.len());
        for h in handles {
            if let Ok(p) = h.await {
                results.push(p);
            }
        }

        // Stable sort: usable first, then installed-but-not-usable, then uninstalled
        results.sort_by_key(|p| {
            if p.usable {
                0
            } else if p.available {
                1
            } else {
                2
            }
        });
        results
    }

    pub async fn probe_provider(&self, mut p: AgentProvider) -> AgentProvider {
        self.probe_provider_inner(&mut p, false).await;
        p
    }

    /// Deep live connectivity + quota + official plugin check triggered by user "测试在线与刷新额度" button.
    pub async fn test_provider_deep(&self, mut p: AgentProvider) -> AgentProvider {
        self.probe_provider_inner(&mut p, true).await;
        p
    }

    async fn probe_provider_inner(&self, p: &mut AgentProvider, deep: bool) {
        p.usable = false;
        p.setup_command.clear();

        if !p.enabled {
            p.available = false;
            p.usable = false;
            p.online_status = "offline".into();
            p.status_note = "已禁用".into();
            p.online_detail = "已手动禁用".into();
            return;
        }

        match p.protocol {
            ProviderProtocol::Shell => {
                p.available = false;
                p.usable = false;
                p.online_status = "offline".into();
                p.status_note = "Shell 执行器不作为 AI 引擎".into();
            }
            ProviderProtocol::OpenaiHttp | ProviderProtocol::AnthropicHttp => {
                self.probe_http_provider(p, deep).await;
            }
            ProviderProtocol::Cli => {
                self.probe_cli_provider(p, deep).await;
            }
        }
        p.last_checked_at = Some(Utc::now());
    }

    async fn probe_http_provider(&self, p: &mut AgentProvider, deep: bool) {
        let Some(http) = p.http.clone() else {
            p.available = false;
            p.online_status = "offline".into();
            p.status_note = "缺少 HTTP 配置".into();
            return;
        };
        let base = http.base_url.trim().trim_end_matches('/').to_string();
        if base.is_empty() {
            p.available = false;
            p.online_status = "offline".into();
            p.status_note = "未填写 Base URL".into();
            return;
        }
        let resolved_key = if !http.api_key.trim().is_empty() {
            http.api_key.trim().to_string()
        } else if !http.api_key_env.trim().is_empty() {
            std::env::var(http.api_key_env.trim()).unwrap_or_default()
        } else {
            String::new()
        };

        let is_local = base.contains("127.0.0.1") || base.contains("localhost");
        p.resolved_path = base.clone();
        p.source = "http".into();

        if !is_local && resolved_key.is_empty() {
            p.available = false;
            p.online_status = "unconfigured".into();
            p.status_note = if !http.api_key_env.is_empty() {
                format!("待配置 API Key（或环境变量 {}）", http.api_key_env)
            } else {
                "待配置 API Key".into()
            };
            p.online_detail = p.status_note.clone();
            return;
        }

        p.account_plan = if is_local {
            "本地推理服务".into()
        } else {
            "API 按量计费".into()
        };

        // Live online reachability probe for local servers OR when deep check / configured key
        let should_ping = self.probe_exec && (is_local || deep);
        if should_ping {
            let timeout_ms = if is_local { 1400 } else { 4500 };
            if let Ok(client) = reqwest::Client::builder()
                .timeout(Duration::from_millis(timeout_ms))
                .build()
            {
                let url = format!("{}/models", base);
                let mut req_b = client.get(&url);
                if p.protocol == ProviderProtocol::AnthropicHttp {
                    if !resolved_key.is_empty() {
                        req_b = req_b
                            .header("x-api-key", &resolved_key)
                            .header("anthropic-version", "2023-06-01");
                    }
                } else if !resolved_key.is_empty() {
                    req_b = req_b.bearer_auth(&resolved_key);
                }
                for (k, v) in &http.extra_headers {
                    req_b = req_b.header(k, v);
                }

                let t0 = Instant::now();
                match req_b.send().await {
                    Ok(resp) => {
                        let ms = t0.elapsed().as_millis() as u64;
                        p.latency_ms = Some(ms);
                        let st = resp.status();
                        if st.is_success() {
                            p.available = true;
                            p.usable = true;
                            p.online_status = "online".into();
                            p.status_note = format!("可用 ({}ms)", ms);
                            p.online_detail = format!("HTTP {} · 接口鉴权与连通正常 ({}ms)", st.as_u16(), ms);
                            if let Ok(val) = resp.json::<serde_json::Value>().await {
                                let parsed = parse_openai_models_json(&val);
                                if !parsed.is_empty() {
                                    if p.default_model.is_empty() {
                                        p.default_model = parsed[0].slug.clone();
                                    }
                                    p.models = parsed;
                                }
                            }
                        } else if st.as_u16() == 401 || st.as_u16() == 403 {
                            p.available = true;
                            p.usable = false;
                            p.online_status = "auth_required".into();
                            p.status_note = format!("鉴权失败 (HTTP {})", st.as_u16());
                            p.online_detail = format!("API Key 无效或无权限 (HTTP {})", st.as_u16());
                        } else if st.as_u16() == 402 {
                            p.available = true;
                            p.usable = false;
                            p.online_status = "degraded".into();
                            p.status_note = "余额不足 (HTTP 402)".into();
                            p.online_detail = "账号余额不足或套餐已停用 (HTTP 402)".into();
                        } else {
                            p.available = !is_local;
                            p.usable = false;
                            p.online_status = if is_local { "offline".into() } else { "degraded".into() };
                            p.status_note = format!("HTTP {}", st.as_u16());
                            p.online_detail = format!("服务返回 HTTP {} ({}ms)", st.as_u16(), ms);
                        }
                    }
                    Err(e) => {
                        p.available = !is_local;
                        p.usable = false;
                        p.online_status = "offline".into();
                        p.status_note = if is_local {
                            "本地端口未启动".into()
                        } else {
                            "网络无法连接".into()
                        };
                        p.online_detail = format!("连接失败: {}", e);
                    }
                }
            }
            return;
        }

        // Remote HTTP provider with key configured (fast scan without remote ping)
        p.available = true;
        p.usable = !resolved_key.is_empty();
        p.online_status = if p.usable { "unknown".into() } else { "unconfigured".into() };
        p.status_note = if !http.api_key.trim().is_empty() {
            "API Key 已配置（点击测试可用性）".into()
        } else {
            format!("环境变量 {} 已就绪", http.api_key_env)
        };
        p.online_detail = p.status_note.clone();
    }

    async fn probe_cli_provider(&self, p: &mut AgentProvider, deep: bool) {
        let Some(cli) = p.cli.clone() else {
            p.available = false;
            p.online_status = "uninstalled".into();
            p.status_note = "缺少 CLI 配方".into();
            return;
        };

        let (bin_path, source) =
            self.resolve_binary(&cli.manual_path, &cli.cmd_names, &cli.well_known_paths);
        p.resolved_path = bin_path.clone();
        p.source = source;
        p.available = !bin_path.is_empty();

        if !p.available {
            p.online_status = "uninstalled".into();
            p.status_note = if !p.install_hint.is_empty() {
                format!("未安装 · {}", p.install_hint)
            } else {
                "未检测到可执行文件".into()
            };
            p.online_detail = p.status_note.clone();
            return;
        }

        if !self.probe_exec {
            p.status_note = "正在实测认证、可用性与额度...".into();
            p.online_status = "probing".into();
            p.online_detail = "正在并发探测 CLI 可用性、订阅额度与官方插件...".into();
        } else {
            p.status_note = "本地 CLI 就绪".into();
            p.online_status = "unknown".into();
        }

        if self.probe_exec {
            let ver_args = if cli.version_args.is_empty() {
                vec!["--version".to_string()]
            } else {
                cli.version_args.clone()
            };
            p.version = probe_cli_version(&bin_path, &ver_args).await;
        }

        match cli.model_probe {
            ModelProbeKind::CodexCache => {
                let (models, def) = self.load_codex_models();
                if !models.is_empty() {
                    p.models = models;
                }
                if !def.is_empty() {
                    p.default_model = def;
                } else if p.default_model.is_empty() && !p.models.is_empty() {
                    p.default_model = p.models[0].slug.clone();
                }
            }
            ModelProbeKind::AgyModels => {
                if self.probe_exec {
                    let probed = probe_agy_models(&bin_path).await;
                    if !probed.is_empty() {
                        if !probed.iter().any(|m| m.slug == p.default_model) {
                            p.default_model = probed[0].slug.clone();
                        }
                        p.models = probed;
                    }
                }
            }
            ModelProbeKind::OllamaList if self.probe_exec => {
                let probed = probe_ollama_models(&bin_path).await;
                if !probed.is_empty() {
                    p.default_model = probed[0].slug.clone();
                    p.models = probed;
                }
            }
            _ => {}
        }

        // Live usability + online status + real subscription remaining quotas + official CLI plugins/MCP
        if self.probe_exec {
            match p.id.as_str() {
                "agy" => self.enrich_agy_status(p, &bin_path).await,
                "codex" => self.enrich_codex_status(p, &bin_path, deep).await,
                "hermes" => self.enrich_hermes_status(p, &bin_path, deep).await,
                _ => self.enrich_generic_cli_usability(p).await,
            }
        }
    }

    async fn enrich_generic_cli_usability(&self, p: &mut AgentProvider) {
        let ver_suffix = if p.version.is_empty() {
            String::new()
        } else {
            format!(" (v{})", p.version)
        };
        match p.id.as_str() {
            "ollama" => {
                let has_models = p.models.iter().any(|m| !m.slug.is_empty());
                if has_models {
                    p.usable = true;
                    p.online_status = "online".into();
                    p.status_note = format!("本地模型就绪 ({} 个)", p.models.len());
                    p.online_detail = format!("Ollama 本地服务与模型就绪{}", ver_suffix);
                } else {
                    p.usable = false;
                    p.online_status = "unconfigured".into();
                    p.status_note = "已安装但尚未拉取本地模型".into();
                    p.online_detail = "未检测到已下载的 Ollama 模型，请先执行 ollama pull 拉取模型".into();
                    p.setup_command = "ollama pull qwen2.5-coder".into();
                }
            }
            "claude" => {
                let has_key = std::env::var("ANTHROPIC_API_KEY").is_ok_and(|s| !s.trim().is_empty());
                let has_auth = self.home_dir.join(".claude.json").is_file()
                    || self.home_dir.join(".claude").join(".credentials.json").is_file();
                if has_key || has_auth {
                    p.usable = true;
                    p.online_status = "online".into();
                    p.online_detail = format!("Claude Code 凭据就绪{}", ver_suffix);
                } else {
                    p.usable = false;
                    p.online_status = "auth_required".into();
                    p.status_note = "已安装但未登录或未配置 Key".into();
                    p.online_detail = "未检测到 Claude 登录凭据或 ANTHROPIC_API_KEY，请运行 claude login".into();
                    p.setup_command = "claude login".into();
                }
            }
            "gemini" => {
                let has_key = std::env::var("GEMINI_API_KEY").is_ok_and(|s| !s.trim().is_empty())
                    || std::env::var("GOOGLE_API_KEY").is_ok_and(|s| !s.trim().is_empty());
                let has_auth = self.home_dir.join(".gemini").join("oauth_creds.json").is_file();
                if has_key || has_auth {
                    p.usable = true;
                    p.online_status = "online".into();
                    p.online_detail = format!("Gemini CLI 凭据就绪{}", ver_suffix);
                } else {
                    p.usable = false;
                    p.online_status = "auth_required".into();
                    p.status_note = "已安装但未完成登录/Key 配置".into();
                    p.online_detail = "未检测到 Gemini OAuth 凭据或 GEMINI_API_KEY，请运行 gemini 完成登录".into();
                    p.setup_command = "gemini".into();
                }
            }
            _ => {
                p.usable = true;
                p.online_status = "online".into();
                p.online_detail = format!("本地 CLI 已就绪{}", ver_suffix);
            }
        }
    }

    async fn enrich_agy_status(&self, p: &mut AgentProvider, bin: &str) {
        let t0 = Instant::now();
        let (usage_res, plugins_res, mcp_res) = tokio::join!(
            run_quick_cmd_with_status(bin, &["usage"], 12000),
            run_quick_cmd_with_status(bin, &["plugin", "list"], 6000),
            run_quick_cmd_with_status(bin, &["mcp", "list"], 5000),
        );
        let ms = t0.elapsed().as_millis() as u64;
        p.latency_ms = Some(ms);

        let quotas = parse_agy_usage_output(&usage_res.output);
        if !quotas.is_empty() {
            p.quota_items = quotas;
            p.usable = true;
            p.online_status = "online".into();
            p.account_plan = "Antigravity 订阅".into();
            p.status_note = "立即可用 · 订阅额度已同步".into();
            p.online_detail = format!("已登录并实时连通 Antigravity 服务端 ({}ms)", ms);
        } else if usage_res.ok {
            p.usable = true;
            p.online_status = "online".into();
            p.account_plan = "Antigravity CLI".into();
            p.status_note = "立即可用".into();
            p.online_detail = format!("服务连通正常 ({}ms)", ms);
        } else {
            p.usable = false;
            let low = usage_res.output.to_lowercase();
            if low.contains("login") || low.contains("auth") || low.contains("unauthenticated") {
                p.online_status = "auth_required".into();
                p.status_note = "需要登录 Antigravity".into();
                p.online_detail = "请先在终端运行 agy login 登录账号".into();
                p.setup_command = "agy login".into();
            } else {
                p.online_status = "degraded".into();
                p.status_note = "额度查询超时或受限".into();
                p.online_detail = usage_res
                    .output
                    .lines()
                    .find(|l| !l.trim().is_empty())
                    .unwrap_or("无法获取实时额度")
                    .chars()
                    .take(120)
                    .collect();
            }
        }

        let mut plugins = parse_agy_plugins_output(&plugins_res.output);
        plugins.extend(parse_simple_mcp_list(&mcp_res.output));
        p.installed_plugins = plugins;
    }

    async fn enrich_codex_status(&self, p: &mut AgentProvider, bin: &str, deep: bool) {
        let t0 = Instant::now();
        let (login_res, plugin_res, mcp_res) = tokio::join!(
            run_quick_cmd_with_status(bin, &["login", "status"], 6000),
            run_quick_cmd_with_status(bin, &["plugin", "list"], 8000),
            run_quick_cmd_with_status(bin, &["mcp", "list"], 8000),
        );
        let ms = t0.elapsed().as_millis() as u64;
        p.latency_ms = Some(ms);

        let login_txt = login_res.output.trim();
        let logged_in = login_txt.to_lowercase().contains("logged in");
        let combined_plugin_out = plugin_res.output.clone();
        let has_402 = combined_plugin_out.contains("402 Payment Required")
            || combined_plugin_out.contains("deactivated_workspace");

        // Parse local session rate limits for real subscription plan & remaining quota
        let codex_home = std::env::var("CODEX_HOME")
            .ok()
            .filter(|s| !s.trim().is_empty())
            .map(PathBuf::from)
            .unwrap_or_else(|| self.home_dir.join(".codex"));
        let (plan, quotas) = load_codex_latest_rate_limits(&codex_home);
        if !plan.is_empty() {
            p.account_plan = format_codex_plan_label(&plan);
        } else if logged_in {
            p.account_plan = login_txt.to_string();
        }
        p.quota_items = quotas;

        let mut plugins = parse_codex_plugins_output(&combined_plugin_out);
        plugins.extend(parse_codex_mcp_output(&mcp_res.output));
        p.installed_plugins = plugins;

        // Optional deep check via `codex doctor` for accurate live network/402 diagnostics
        let mut doctor_warn = String::new();
        if deep {
            let doc_res = run_quick_cmd_with_status(bin, &["doctor"], 8000).await;
            let txt = doc_res.output;
            if txt.contains("402 Payment Required") || txt.contains("deactivated_workspace") {
                doctor_warn = "云端返回 402 Payment Required（工作区已停用或订阅过期，暂不可调用）".into();
            } else if txt.contains("fail") && !txt.contains("0 fail") {
                doctor_warn = "codex doctor 检测到异常项，建议在终端运行 codex doctor".into();
            }
            p.latency_ms = Some(t0.elapsed().as_millis() as u64);
        }

        if !logged_in {
            p.usable = false;
            p.online_status = "auth_required".into();
            p.status_note = "已安装但未登录，无法调用".into();
            p.online_detail = "请运行 codex login 完成 ChatGPT 或 API Key 登录".into();
            p.setup_command = "codex login".into();
        } else if has_402 || !doctor_warn.is_empty() {
            p.usable = false;
            p.online_status = "degraded".into();
            p.status_note = "不可用 · 工作区返回 402".into();
            p.online_detail = if !doctor_warn.is_empty() {
                doctor_warn
            } else {
                "已登录 ChatGPT，但云端接口返回 402 Payment Required (deactivated_workspace)，无法执行任务，需检查订阅/工作区状态".into()
            };
            p.setup_command = "codex doctor".into();
        } else {
            p.usable = true;
            p.online_status = "online".into();
            p.status_note = format!("立即可用 · {}", login_txt);
            p.online_detail = format!("{} · 本地插件与 MCP 就绪", login_txt);
        }
    }

    async fn enrich_hermes_status(&self, p: &mut AgentProvider, bin: &str, deep: bool) {
        let t0 = Instant::now();
        let (status_res, cfg_res) = tokio::join!(
            run_quick_cmd_with_status(bin, &["status"], 9000),
            run_quick_cmd_with_status(bin, &["config"], 8000),
        );
        let ms = t0.elapsed().as_millis() as u64;
        p.latency_ms = Some(ms);

        // Remove empty-slug placeholder models so Hermes never shows blank model slots
        p.models.retain(|m| !m.slug.trim().is_empty());

        let h_status = parse_hermes_status_output(&status_res.output);
        let (cfg_model, base_url) = parse_hermes_config_output(&cfg_res.output);
        let model_slug = if !h_status.model.is_empty() {
            h_status.model.clone()
        } else {
            cfg_model
        };

        if !model_slug.is_empty() {
            p.default_model = model_slug.clone();
            if !p.models.iter().any(|m| m.slug == model_slug) {
                p.models.insert(
                    0,
                    ModelOption {
                        slug: model_slug.clone(),
                        display_name: model_slug.clone(),
                        default_effort: "high".into(),
                        supported_efforts: vec![
                            "none".into(),
                            "minimal".into(),
                            "low".into(),
                            "medium".into(),
                            "high".into(),
                            "xhigh".into(),
                            "max".into(),
                            "ultra".into(),
                        ],
                        effort_slug_map: HashMap::new(),
                    },
                );
            }
        }

        // Real usability check: `hermes status` reports `Providers: none connected` when no API Key / OAuth is set!
        if !h_status.has_connected_provider {
            p.usable = false;
            p.online_status = "unconfigured".into();
            p.account_plan = "未配置模型密钥".into();
            p.status_note = "已安装但未配置推理提供商，无法调用".into();
            p.online_detail = format!(
                "实测 hermes status 显示 Providers: {}（未配置任何 API Key 或 OAuth 凭据），无法实际运行。请先在终端运行 hermes setup 或 hermes model 配置可用模型。",
                if h_status.providers_line.is_empty() {
                    "none connected"
                } else {
                    h_status.providers_line.as_str()
                }
            );
            p.setup_command = "hermes setup".into();
            return;
        }

        p.account_plan = if !h_status.providers_line.is_empty() {
            format!("已接入: {}", h_status.providers_line)
        } else if base_url.contains("openrouter") {
            "OpenRouter 路由".into()
        } else {
            "Hermes 已配置".into()
        };

        if deep && !base_url.is_empty() {
            let t_http = Instant::now();
            if let Ok(client) = reqwest::Client::builder()
                .timeout(Duration::from_millis(3500))
                .build()
            {
                let url = format!("{}/models", base_url.trim_end_matches('/'));
                match client.get(&url).send().await {
                    Ok(resp) => {
                        let http_ms = t_http.elapsed().as_millis() as u64;
                        p.latency_ms = Some(http_ms);
                        p.usable = true;
                        p.online_status = "online".into();
                        p.status_note = format!("立即可用 ({}ms)", http_ms);
                        p.online_detail = format!(
                            "已接入 {} · 上游 {} 连通 (HTTP {}, {}ms)",
                            h_status.providers_line,
                            base_url,
                            resp.status().as_u16(),
                            http_ms
                        );
                        return;
                    }
                    Err(e) => {
                        p.usable = false;
                        p.online_status = "offline".into();
                        p.status_note = "上游端点不可达".into();
                        p.online_detail = format!("已配置提供商，但无法连接 {}: {}", base_url, e);
                        return;
                    }
                }
            }
        }

        p.usable = true;
        p.online_status = "online".into();
        p.status_note = format!("立即可用 · {}", model_slug);
        p.online_detail = format!(
            "已接入 {} · 默认模型 {}",
            h_status.providers_line, model_slug
        );
    }

    fn resolve_binary(
        &self,
        manual: &str,
        cmd_names: &[String],
        well_known_templates: &[String],
    ) -> (String, String) {
        let manual = manual.trim();
        if !manual.is_empty() {
            if Path::new(manual).is_file() {
                return (manual.to_string(), "manual".into());
            }
            if let Some(found) = self.find_in_path(manual) {
                return (found, "manual".into());
            }
        }
        for cmd in cmd_names {
            if let Some(found) = self.find_in_path(cmd) {
                return (found, "path".into());
            }
        }
        for tpl in well_known_templates {
            let expanded = self.expand_path_vars(tpl);
            if expanded.is_empty() {
                continue;
            }
            if expanded.contains('*') || expanded.contains('?') {
                if let Ok(paths) = glob::glob(&expanded) {
                    for entry in paths.flatten() {
                        if entry.is_file() {
                            return (entry.to_string_lossy().to_string(), "well-known".into());
                        }
                    }
                }
            } else {
                let p = PathBuf::from(&expanded);
                if p.is_file() {
                    return (p.to_string_lossy().to_string(), "well-known".into());
                }
            }
        }
        (String::new(), String::new())
    }

    fn expand_path_vars(&self, tpl: &str) -> String {
        let home = self.home_dir.to_string_lossy().to_string();
        let local_app = std::env::var("LOCALAPPDATA").unwrap_or_default();
        let app_data = std::env::var("APPDATA").unwrap_or_default();
        let codex_home = std::env::var("CODEX_HOME")
            .ok()
            .filter(|s| !s.trim().is_empty())
            .unwrap_or_else(|| self.home_dir.join(".codex").to_string_lossy().to_string());

        let out = tpl
            .replace("{{HOME}}", &home)
            .replace("{{LOCALAPPDATA}}", &local_app)
            .replace("{{APPDATA}}", &app_data)
            .replace("{{CODEX_HOME}}", &codex_home);

        if cfg!(target_os = "windows") {
            out.replace('/', "\\")
        } else {
            out
        }
    }

    fn find_in_path(&self, name: &str) -> Option<String> {
        let candidate = Path::new(name);
        if candidate.is_absolute() && candidate.is_file() {
            return Some(candidate.to_string_lossy().to_string());
        }
        let path_var = std::env::var_os("PATH")?;
        for dir in std::env::split_paths(&path_var) {
            let full = dir.join(name);
            if full.is_file() {
                return Some(full.to_string_lossy().to_string());
            }
            #[cfg(target_os = "windows")]
            if !name.contains('.') {
                for ext in [".exe", ".cmd", ".bat"] {
                    let with_ext = dir.join(format!("{}{}", name, ext));
                    if with_ext.is_file() {
                        return Some(with_ext.to_string_lossy().to_string());
                    }
                }
            }
        }
        None
    }

    fn load_codex_models(&self) -> (Vec<ModelOption>, String) {
        let codex_home = std::env::var("CODEX_HOME")
            .ok()
            .filter(|s| !s.trim().is_empty())
            .map(PathBuf::from)
            .unwrap_or_else(|| self.home_dir.join(".codex"));

        let def_model = read_codex_config_default_model(&codex_home.join("config.toml"));
        for fname in ["models_cache.json", "models_cache.codex_work_desktop.json"] {
            let path = codex_home.join(fname);
            let Ok(raw) = std::fs::read_to_string(&path) else {
                continue;
            };
            let Ok(val) = serde_json::from_str::<serde_json::Value>(&raw) else {
                continue;
            };
            let Some(arr) = val.get("models").and_then(|v| v.as_array()) else {
                continue;
            };
            let mut visible = Vec::new();
            let mut all = Vec::new();
            for m in arr {
                let slug = m
                    .get("slug")
                    .and_then(|v| v.as_str())
                    .unwrap_or("")
                    .trim()
                    .to_string();
                if slug.is_empty() {
                    continue;
                }
                let disp = m
                    .get("display_name")
                    .and_then(|v| v.as_str())
                    .filter(|s| !s.is_empty())
                    .unwrap_or(&slug)
                    .to_string();
                let def_effort = m
                    .get("default_reasoning_level")
                    .and_then(|v| v.as_str())
                    .unwrap_or("")
                    .to_string();
                let efforts: Vec<String> = m
                    .get("supported_reasoning_levels")
                    .and_then(|v| v.as_array())
                    .map(|levels| {
                        levels
                            .iter()
                            .filter_map(|e| e.get("effort").and_then(|x| x.as_str()).map(str::to_string))
                            .collect()
                    })
                    .unwrap_or_default();
                let opt = ModelOption {
                    slug,
                    display_name: disp,
                    default_effort: def_effort,
                    supported_efforts: efforts,
                    effort_slug_map: HashMap::new(),
                };
                let hidden = m
                    .get("visibility")
                    .and_then(|v| v.as_str())
                    .map(|s| s.eq_ignore_ascii_case("hide"))
                    .unwrap_or(false);
                all.push(opt.clone());
                if !hidden {
                    visible.push(opt);
                }
            }
            if !visible.is_empty() {
                return (visible, def_model);
            }
            if !all.is_empty() {
                return (all, def_model);
            }
        }
        (vec![], def_model)
    }
}

struct CmdProbeResult {
    ok: bool,
    output: String,
}

async fn run_quick_cmd_with_status(bin: &str, args: &[&str], timeout_ms: u64) -> CmdProbeResult {
    let mut cmd = {
        #[cfg(target_os = "windows")]
        {
            let lower = bin.to_ascii_lowercase();
            if lower.ends_with(".cmd") || lower.ends_with(".bat") {
                let mut c = Command::new("cmd.exe");
                c.arg("/C").arg(bin).args(args);
                c
            } else {
                let mut c = Command::new(bin);
                c.args(args);
                c
            }
        }
        #[cfg(not(target_os = "windows"))]
        {
            let mut c = Command::new(bin);
            c.args(args);
            c
        }
    };
    cmd.stdout(std::process::Stdio::piped())
        .stderr(std::process::Stdio::piped());
    #[cfg(target_os = "windows")]
    cmd.creation_flags(CREATE_NO_WINDOW);

    let Ok(Ok(out)) = tokio::time::timeout(Duration::from_millis(timeout_ms), cmd.output()).await
    else {
        return CmdProbeResult {
            ok: false,
            output: String::new(),
        };
    };
    let stdout = String::from_utf8_lossy(&out.stdout).to_string();
    let stderr = String::from_utf8_lossy(&out.stderr).to_string();
    let combined = if stdout.trim().is_empty() {
        stderr
    } else if stderr.trim().is_empty() {
        stdout
    } else {
        format!("{}\n{}", stdout, stderr)
    };
    CmdProbeResult {
        ok: out.status.success(),
        output: combined,
    }
}

async fn run_quick_cmd(bin: &str, args: &[&str], timeout_ms: u64) -> String {
    run_quick_cmd_with_status(bin, args, timeout_ms).await.output
}

async fn probe_cli_version(bin: &str, args: &[String]) -> String {
    let refs: Vec<&str> = args.iter().map(|s| s.as_str()).collect();
    let out = run_quick_cmd(bin, &refs, 4500).await;
    if let Some(m) = semver_re().find(&out) {
        return m.as_str().to_string();
    }
    out.lines()
        .map(str::trim)
        .find(|l| !l.is_empty())
        .unwrap_or("")
        .chars()
        .take(40)
        .collect()
}

/// Decouples agy model variants (`gemini-4-neon-high`, `gemini-4-neon-xhigh`, ...) into pure Model + Reasoning Effort!
pub fn parse_agy_models_grouped(raw: &str) -> Vec<ModelOption> {
    let effort_order = ["low", "medium", "high", "xhigh", "max"];
    let mut order: Vec<String> = Vec::new();
    let mut map: HashMap<String, ModelOption> = HashMap::new();

    for line in raw.replace("\r\n", "\n").lines() {
        let t = line.trim();
        if t.is_empty() || t.starts_with("Fetching") {
            continue;
        }
        let Some((slug_raw, disp_raw)) = t.split_once('\t') else {
            continue;
        };
        let slug = slug_raw.trim();
        let disp = disp_raw.trim();
        if slug.is_empty() || slug.contains(' ') {
            continue;
        }

        // Split trailing effort suffix (-low | -medium | -high | -xhigh | -max)
        let mut found_effort: Option<&str> = None;
        let mut base_slug = slug.to_string();
        for eff in &effort_order {
            let suffix = format!("-{}", eff);
            if let Some(stripped) = slug.strip_suffix(&suffix) {
                found_effort = Some(eff);
                base_slug = stripped.to_string();
                break;
            }
        }

        let clean_display = if found_effort.is_some() {
            // Strip trailing "(High)", "(XHigh)", "(Medium)", "(Low)", "(Max)"
            if let Some(idx) = disp.rfind(" (") {
                disp[..idx].trim().to_string()
            } else {
                disp.to_string()
            }
        } else {
            disp.to_string()
        };

        let entry = map.entry(base_slug.clone()).or_insert_with(|| {
            order.push(base_slug.clone());
            ModelOption {
                slug: base_slug.clone(),
                display_name: clean_display,
                default_effort: String::new(),
                supported_efforts: vec![],
                effort_slug_map: HashMap::new(),
            }
        });

        if let Some(eff) = found_effort {
            entry
                .effort_slug_map
                .insert(eff.to_string(), slug.to_string());
            if !entry.supported_efforts.iter().any(|e| e == eff) {
                entry.supported_efforts.push(eff.to_string());
            }
        }
    }

    let mut out = Vec::with_capacity(order.len());
    for key in order {
        if let Some(mut m) = map.remove(&key) {
            // Sort supported efforts in canonical order low -> medium -> high -> xhigh -> max
            m.supported_efforts.sort_by_key(|e| {
                effort_order
                    .iter()
                    .position(|x| x == e)
                    .unwrap_or(99)
            });
            if m.supported_efforts.iter().any(|e| e == "high") {
                m.default_effort = "high".into();
            } else if let Some(first) = m.supported_efforts.first() {
                m.default_effort = first.clone();
            }
            out.push(m);
        }
    }
    out
}

async fn probe_agy_models(bin: &str) -> Vec<ModelOption> {
    let out = run_quick_cmd(bin, &["models"], 4500).await;
    parse_agy_models_grouped(&out)
}

pub fn parse_agy_usage_output(raw: &str) -> Vec<QuotaItem> {
    let mut items = Vec::new();
    for line in raw.replace("\r\n", "\n").lines() {
        let parts: Vec<&str> = line.split('\t').map(str::trim).collect();
        if parts.len() < 3 {
            continue;
        }
        let group = parts[0];
        let window_raw = parts[1];
        let pct_str = parts[2].trim_end_matches('%');
        let Ok(rem_pct) = pct_str.parse::<f64>() else {
            continue;
        };
        let reset_raw = parts.get(3).copied().unwrap_or("");
        let reset_at = if reset_raw.starts_with("1970-") {
            String::new()
        } else {
            reset_raw.to_string()
        };
        let window_zh = if window_raw.to_lowercase().contains("five hour") {
            "5小时额度"
        } else if window_raw.to_lowercase().contains("weekly") {
            "周额度"
        } else {
            window_raw
        };
        items.push(QuotaItem {
            label: format!("{} · {}", group, window_zh),
            remaining_percent: Some(rem_pct),
            used_percent: Some((100.0 - rem_pct).max(0.0)),
            reset_at,
            detail: format!("剩余 {:.0}%", rem_pct),
        });
    }
    items
}

pub fn parse_agy_plugins_output(raw: &str) -> Vec<PluginSummary> {
    let mut out = Vec::new();
    let mut current: Option<PluginSummary> = None;
    for line in raw.replace("\r\n", "\n").lines() {
        let t = line.trim();
        if let Some(rest) = t.strip_prefix("- ") {
            if let Some(prev) = current.take() {
                out.push(prev);
            }
            let (name, meta) = rest
                .split_once(" (")
                .map(|(n, m)| (n.trim(), m.trim_end_matches(')')))
                .unwrap_or((rest.trim(), ""));
            let enabled = !meta.contains("disabled");
            current = Some(PluginSummary {
                name: name.to_string(),
                kind: "plugin".into(),
                enabled,
                detail: meta.to_string(),
            });
        } else if let Some(comp) = t.strip_prefix("Components:")
            && let Some(ref mut cur) = current
        {
            cur.detail = comp.trim().to_string();
        }
    }
    if let Some(prev) = current {
        out.push(prev);
    }
    out
}

pub fn parse_codex_plugins_output(raw: &str) -> Vec<PluginSummary> {
    let mut out = Vec::new();
    for line in raw.replace("\r\n", "\n").lines() {
        let t = line.trim();
        if t.contains("installed, enabled") {
            let parts: Vec<&str> = t.split_whitespace().collect();
            if let Some(full_name) = parts.first() {
                let short = full_name.split('@').next().unwrap_or(full_name);
                out.push(PluginSummary {
                    name: short.to_string(),
                    kind: "plugin".into(),
                    enabled: true,
                    detail: (*full_name).to_string(),
                });
            }
        }
    }
    out
}

pub fn parse_codex_mcp_output(raw: &str) -> Vec<PluginSummary> {
    let mut out = Vec::new();
    for line in raw.replace("\r\n", "\n").lines() {
        let t = line.trim();
        let low = t.to_lowercase();
        if t.is_empty()
            || t.starts_with("Name ")
            || t.starts_with("Warning:")
            || !low.contains("enabled")
        {
            continue;
        }
        if let Some(name) = t.split_whitespace().next()
            && !name.is_empty()
            && name != "Name"
        {
            out.push(PluginSummary {
                name: name.to_string(),
                kind: "mcp".into(),
                enabled: true,
                detail: "MCP Server".into(),
            });
        }
    }
    out
}

#[derive(Debug, Clone, Default)]
pub struct HermesStatusInfo {
    pub model: String,
    pub providers_line: String,
    pub has_connected_provider: bool,
}

pub fn parse_hermes_status_output(raw: &str) -> HermesStatusInfo {
    let mut info = HermesStatusInfo::default();
    let mut saw_providers_line = false;
    for line in raw.replace("\r\n", "\n").lines() {
        let t = line.trim();
        if let Some(rest) = t.strip_prefix("Model:") {
            let val = rest.trim();
            if !val.is_empty() && !val.eq_ignore_ascii_case("none") {
                info.model = val.to_string();
            }
        } else if let Some(rest) = t.strip_prefix("Providers:") {
            saw_providers_line = true;
            let val = rest.trim();
            info.providers_line = val.to_string();
            let low = val.to_lowercase();
            info.has_connected_provider = !val.is_empty()
                && !low.contains("none")
                && !low.contains("not configured")
                && !low.contains("0 connected");
        }
    }
    if !saw_providers_line {
        // Fallback when running older hermes without `Providers:` summary line
        let low = raw.to_lowercase();
        info.has_connected_provider = low.contains("connected") && !low.contains("none connected");
    }
    info
}

fn parse_simple_mcp_list(raw: &str) -> Vec<PluginSummary> {
    let mut out = Vec::new();
    for line in raw.replace("\r\n", "\n").lines() {
        let t = line.trim();
        if let Some(rest) = t.strip_prefix("- ") {
            let name = rest.split_whitespace().next().unwrap_or("").trim();
            if !name.is_empty() {
                out.push(PluginSummary {
                    name: name.to_string(),
                    kind: "mcp".into(),
                    enabled: !rest.contains("disabled"),
                    detail: "MCP".into(),
                });
            }
        }
    }
    out
}

fn parse_hermes_config_output(raw: &str) -> (String, String) {
    let mut model = String::new();
    let mut base_url = String::new();
    for line in raw.replace("\r\n", "\n").lines() {
        if line.contains("'default':")
            && let Some(after) = line.split("'default':").nth(1)
        {
            let val = after
                .trim()
                .trim_start_matches('\'')
                .split('\'')
                .next()
                .unwrap_or("")
                .trim();
            if !val.is_empty() {
                model = val.to_string();
            }
        }
        if line.contains("'base_url':")
            && let Some(after) = line.split("'base_url':").nth(1)
        {
            let val = after
                .trim()
                .trim_start_matches('\'')
                .split('\'')
                .next()
                .unwrap_or("")
                .trim();
            if !val.is_empty() {
                base_url = val.to_string();
            }
        }
    }
    (model, base_url)
}

fn format_codex_plan_label(plan: &str) -> String {
    match plan {
        "self_serve_business_prolite" => "ChatGPT Business / Pro Lite".into(),
        "plus" => "ChatGPT Plus".into(),
        "pro" => "ChatGPT Pro".into(),
        "team" => "ChatGPT Team".into(),
        "enterprise" => "ChatGPT Enterprise".into(),
        other => other.to_string(),
    }
}

fn load_codex_latest_rate_limits(codex_home: &Path) -> (String, Vec<QuotaItem>) {
    let sessions_dir = codex_home.join("sessions");
    if !sessions_dir.is_dir() {
        return (String::new(), vec![]);
    }
    let mut jsonls: Vec<(std::time::SystemTime, PathBuf)> = Vec::new();
    for entry in walkdir::WalkDir::new(&sessions_dir)
        .max_depth(5)
        .into_iter()
        .flatten()
    {
        let p = entry.path();
        if p.extension().and_then(|e| e.to_str()) == Some("jsonl")
            && let Ok(meta) = entry.metadata()
            && let Ok(mtime) = meta.modified()
        {
            jsonls.push((mtime, p.to_path_buf()));
        }
    }
    jsonls.sort_by_key(|a| std::cmp::Reverse(a.0));

    for (_, path) in jsonls.into_iter().take(12) {
        let Ok(raw) = std::fs::read_to_string(&path) else {
            continue;
        };
        for line in raw.lines().rev() {
            if !line.contains("\"rate_limits\"") {
                continue;
            }
            let Ok(v) = serde_json::from_str::<serde_json::Value>(line) else {
                continue;
            };
            let rl = v
                .pointer("/payload/rate_limits")
                .or_else(|| v.get("rate_limits"));
            let Some(rl) = rl else {
                continue;
            };
            if rl.is_null() {
                continue;
            }
            let plan = rl
                .get("plan_type")
                .and_then(|x| x.as_str())
                .unwrap_or("")
                .to_string();
            let mut items = Vec::new();
            for (key, fallback_lbl) in [("primary", "主周期额度"), ("secondary", "次周期额度")] {
                if let Some(bucket) = rl.get(key)
                    && let Some(used) = bucket.get("used_percent").and_then(|x| x.as_f64())
                {
                    let rem = (100.0 - used).clamp(0.0, 100.0);
                    let mins = bucket
                        .get("window_minutes")
                        .and_then(|x| x.as_u64())
                        .unwrap_or(0);
                    let label = if mins >= 10000 {
                        "Codex · 周额度".to_string()
                    } else if mins > 0 && mins <= 360 {
                        format!("Codex · {}小时额度", (mins / 60).max(1))
                    } else {
                        format!("Codex · {}", fallback_lbl)
                    };
                    let reset_at = bucket
                        .get("resets_at")
                        .and_then(|x| x.as_i64())
                        .and_then(|ts| DateTime::<Utc>::from_timestamp(ts, 0))
                        .map(|dt| dt.to_rfc3339())
                        .unwrap_or_default();
                    items.push(QuotaItem {
                        label,
                        remaining_percent: Some(rem),
                        used_percent: Some(used),
                        reset_at,
                        detail: format!("剩余 {:.0}%（来自最近会话上报）", rem),
                    });
                }
            }
            if !items.is_empty() || !plan.is_empty() {
                return (plan, items);
            }
        }
    }
    (String::new(), vec![])
}

fn read_codex_config_default_model(path: &Path) -> String {
    let Ok(raw) = std::fs::read_to_string(path) else {
        return String::new();
    };
    for line in raw.lines() {
        let t = line.trim();
        if t.starts_with('#') || t.starts_with('[') {
            continue;
        }
        if let Some(rest) = t.strip_prefix("model") {
            let rest = rest.trim_start();
            if let Some(val) = rest.strip_prefix('=') {
                return val.trim().trim_matches('"').trim_matches('\'').to_string();
            }
        }
    }
    String::new()
}

pub fn parse_ollama_list_output(raw: &str) -> Vec<ModelOption> {
    let mut models = Vec::new();
    for (idx, line) in raw.replace("\r\n", "\n").lines().enumerate() {
        let t = line.trim();
        if t.is_empty() {
            continue;
        }
        let Some(name) = t.split_whitespace().next() else {
            continue;
        };
        if idx == 0 && name.eq_ignore_ascii_case("NAME") {
            continue;
        }
        models.push(ModelOption {
            slug: name.to_string(),
            display_name: name.to_string(),
            default_effort: String::new(),
            supported_efforts: vec![],
            effort_slug_map: HashMap::new(),
        });
    }
    models
}

async fn probe_ollama_models(bin: &str) -> Vec<ModelOption> {
    let out = run_quick_cmd(bin, &["list"], 3000).await;
    parse_ollama_list_output(&out)
}

pub fn parse_openai_models_json(val: &serde_json::Value) -> Vec<ModelOption> {
    val.get("data")
        .and_then(|v| v.as_array())
        .map(|arr| {
            arr.iter()
                .filter_map(|item| {
                    let id = item.get("id").and_then(|x| x.as_str())?.trim();
                    if id.is_empty() {
                        return None;
                    }
                    Some(ModelOption {
                        slug: id.to_string(),
                        display_name: id.to_string(),
                        default_effort: String::new(),
                        supported_efforts: vec![],
                        effort_slug_map: HashMap::new(),
                    })
                })
                .collect()
        })
        .unwrap_or_default()
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn test_parse_ollama_list_output() {
        let raw = "NAME                   ID        SIZE\nqwen2.5-coder:latest   abc123    4.7 GB\ndeepseek-r1:14b        def456    9.0 GB\n";
        let list = parse_ollama_list_output(raw);
        assert_eq!(list.len(), 2);
        assert_eq!(list[0].slug, "qwen2.5-coder:latest");
        assert_eq!(list[1].slug, "deepseek-r1:14b");
    }

    #[test]
    fn test_parse_agy_models_decouples_effort_and_usage() {
        let raw = "Fetching available models...\ngemini-4-neon-high\tGemini 4 Neon (High)\ngemini-4-neon-xhigh\tGemini 4 Neon (XHigh)\ngemini-4-neon-low\tGemini 4 Neon (Low)\nclaude-opus-5-5-high\tClaude Opus 5.5 (High)\nclaude-opus-5-5-low\tClaude Opus 5.5 (Low)\n";
        let grouped = parse_agy_models_grouped(raw);
        assert_eq!(grouped.len(), 2);
        assert_eq!(grouped[0].slug, "gemini-4-neon");
        assert_eq!(grouped[0].display_name, "Gemini 4 Neon");
        assert_eq!(grouped[0].supported_efforts, vec!["low", "high", "xhigh"]);
        assert_eq!(
            grouped[0].effort_slug_map.get("xhigh").map(String::as_str),
            Some("gemini-4-neon-xhigh")
        );
        assert_eq!(grouped[1].slug, "claude-opus-5-5");

        let usage = "Gemini Models\tWeekly Limit Remaining\t85%\t2026-12-13T07:06:17Z\nGemini Models\tFive Hour Limit Remaining\t93%\t2026-12-07T12:26:24Z\n";
        let q = parse_agy_usage_output(usage);
        assert_eq!(q.len(), 2);
        assert_eq!(q[0].remaining_percent, Some(85.0));
        assert_eq!(q[1].remaining_percent, Some(93.0));
    }

    #[test]
    fn test_hermes_status_unconfigured_marks_not_usable() {
        let unconfigured = "  Model:        anthropic/claude-opus-4.6\n  Provider:     Auto\n  Providers:    none connected\n  Gateway:      ✗ stopped\n";
        let st1 = parse_hermes_status_output(unconfigured);
        assert_eq!(st1.model, "anthropic/claude-opus-4.6");
        assert!(!st1.has_connected_provider);

        let configured = "  Model:        anthropic/claude-opus-4.6\n  Provider:     OpenRouter\n  Providers:    openrouter, anthropic\n";
        let st2 = parse_hermes_status_output(configured);
        assert!(st2.has_connected_provider);
    }

    #[tokio::test]
    async fn test_scanner_excludes_shell_runner_and_lists_real_ai_providers() {
        let mut scanner = DiscoveryScanner::new();
        scanner.probe_exec = false;
        let list = scanner.scan_all(&HashMap::new(), &[]).await;
        assert!(list.len() >= 20);
        assert!(list.iter().all(|p| p.id != "shell-runner" && p.protocol != ProviderProtocol::Shell));
    }
}
