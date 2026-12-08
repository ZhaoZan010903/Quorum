pub mod cli;
pub mod http;
pub mod shell;

use crate::model::*;
use anyhow::Result;
use std::collections::HashMap;
use std::future::Future;
use std::pin::Pin;
use std::sync::Arc;
use tokio::sync::watch;

#[derive(Debug, Clone)]
pub struct ChatMessage {
    pub role: String, // "system" | "user" | "assistant"
    pub content: String,
}

#[derive(Debug, Clone)]
pub struct RunRequest {
    pub provider: AgentProvider,
    pub cwd: String,
    pub prompt: String,
    pub system_prompt: String,
    pub messages: Vec<ChatMessage>,
    pub model: String,
    pub effort: String,
    pub permission_mode: String,
    pub enable_plugins: bool,
    pub session_id: String,
    pub temperature: Option<f32>,
    pub extra_env: HashMap<String, String>,
}

#[derive(Debug, Clone, Default)]
pub struct RunOutput {
    pub final_text: String,
    pub thinking: String,
    pub tool_calls: Vec<ToolCallItem>,
    pub touched_files: Vec<String>,
    pub warnings: Vec<String>,
    pub raw_log: String,
    pub session_id: String,
    pub input_tokens: u64,
    pub output_tokens: u64,
    pub exit_code: i32,
    pub elapsed_ms: u64,
}

#[derive(Debug, Clone)]
pub enum RunDelta {
    Text(String),
    ReplaceText(String),
    Thinking(String),
    Log(String),
    Warning(String),
    ToolCall(ToolCallItem),
    TouchedFile(String),
    SessionId(String),
    Usage { input: u64, output: u64 },
}

pub type EmitFn = Arc<dyn Fn(RunDelta) + Send + Sync>;

pub type RunFuture<'a> = Pin<Box<dyn Future<Output = Result<RunOutput>> + Send + 'a>>;

pub trait AgentRunner: Send + Sync {
    fn execute<'a>(
        &'a self,
        req: RunRequest,
        cancel_rx: watch::Receiver<bool>,
        emit: EmitFn,
    ) -> RunFuture<'a>;
}

#[derive(Default)]
pub struct RealRunner;

impl AgentRunner for RealRunner {
    fn execute<'a>(
        &'a self,
        req: RunRequest,
        cancel_rx: watch::Receiver<bool>,
        emit: EmitFn,
    ) -> RunFuture<'a> {
        Box::pin(async move {
            match req.provider.protocol {
                ProviderProtocol::Cli => cli::run_cli(req, cancel_rx, emit).await,
                ProviderProtocol::OpenaiHttp => http::run_openai_http(req, cancel_rx, emit).await,
                ProviderProtocol::AnthropicHttp => {
                    http::run_anthropic_http(req, cancel_rx, emit).await
                }
                ProviderProtocol::Shell => shell::run_shell(req, cancel_rx, emit).await,
            }
        })
    }
}
