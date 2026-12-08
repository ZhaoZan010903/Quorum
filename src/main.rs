// Pure Windows GUI subsystem (PE Subsystem = 2): prevents Windows from EVER
// flashing or spawning a black console box when launched by Flutter Windows desktop.
// Piped stdout/stdin from Process.start(..., runInShell: false) continues to work seamlessly!
#![cfg_attr(target_os = "windows", windows_subsystem = "windows")]

use quorum::discovery::DiscoveryScanner;
use quorum::engine::EngineHub;
use quorum::server::{build_router, AppServerState};
use quorum::store::Store;
use rand::Rng;
use std::io::{Read, Write};
use std::net::SocketAddr;
use std::sync::{Arc, Mutex};

fn generate_token() -> String {
    let mut rng = rand::rng();
    let bytes: [u8; 20] = rng.random();
    bytes.iter().map(|b| format!("{:02x}", b)).collect()
}

fn main() {
    let args: Vec<String> = std::env::args().collect();

    // --probe: scan local CLIs & HTTP providers and print JSON summary to stdout
    if args.iter().any(|a| a == "--probe") {
        let rt = tokio::runtime::Runtime::new().expect("tokio runtime");
        rt.block_on(async {
            let store = Store::open_default().ok();
            let (ov, del) = store
                .map(|s| {
                    let st = s.state_snapshot();
                    (st.provider_overrides, st.deleted_builtin_providers)
                })
                .unwrap_or_default();
            let list = DiscoveryScanner::new().scan_all(&ov, &del).await;
            let _ = writeln!(
                std::io::stdout(),
                "{}",
                serde_json::to_string_pretty(&list).unwrap_or_else(|_| "[]".into())
            );
            let _ = std::io::stdout().flush();
        });
        return;
    }

    let serve_mode = args.iter().any(|a| a == "--serve");
    let custom_port: u16 = args
        .windows(2)
        .find(|w| w[0] == "--port")
        .and_then(|w| w[1].parse().ok())
        .unwrap_or(0);
    let custom_token = args
        .windows(2)
        .find(|w| w[0] == "--token")
        .map(|w| w[1].clone())
        .filter(|s| !s.trim().is_empty());

    let store = Arc::new(Store::open_default().expect("无法初始化本地配置存储"));
    let hub = EngineHub::new_real(Arc::clone(&store));
    let auth_token = custom_token.unwrap_or_else(generate_token);

    let server_state = Arc::new(AppServerState {
        hub: Arc::clone(&hub),
        auth_token: auth_token.clone(),
        watcher_stop: Mutex::new(None),
    });

    // Start live git watcher for active project
    {
        let st = store.state_snapshot();
        if let Some(proj) = st
            .projects
            .iter()
            .find(|p| p.id == st.active_project_id)
            .or_else(|| st.projects.first())
        {
            server_state.restart_git_watcher(proj.path.clone());
        }
    }

    // Bind local Axum REST + WebSocket engine on background Tokio runtime
    let (addr_tx, addr_rx) = std::sync::mpsc::channel::<SocketAddr>();
    let srv_state = Arc::clone(&server_state);
    let hub_scan = Arc::clone(&hub);

    std::thread::spawn(move || {
        let rt = tokio::runtime::Builder::new_multi_thread()
            .enable_all()
            .build()
            .expect("tokio multi-thread runtime");
        rt.block_on(async move {
            hub_scan.seed_providers_fast().await;

            let bind_addr = SocketAddr::from(([127, 0, 0, 1], custom_port));
            let listener = tokio::net::TcpListener::bind(bind_addr)
                .await
                .expect("无法绑定本地端口");
            let local_addr = listener.local_addr().expect("local_addr");
            let _ = addr_tx.send(local_addr);

            tokio::spawn(async move {
                hub_scan.rescan_providers().await;
            });

            let router = build_router(srv_state);
            let _ = axum::serve(listener, router).await;
        });
    });

    let addr = addr_rx.recv().expect("等待本地 Rust 引擎端口失败");
    let base_url = format!("http://127.0.0.1:{}", addr.port());

    if serve_mode {
        let _ = writeln!(
            std::io::stdout(),
            "Quorum Engine listening at {} (token={})",
            base_url,
            auth_token
        );
        let _ = std::io::stdout().flush();
        loop {
            std::thread::sleep(std::time::Duration::from_secs(3600));
        }
    }

    // Default native Flutter sidecar handshake protocol (stdin-lifecycle bound)
    let ready = serde_json::json!({
        "ready": true,
        "port": addr.port(),
        "url": base_url,
        "token": auth_token,
    });
    let _ = writeln!(std::io::stdout(), "{}", ready);
    let _ = std::io::stdout().flush();

    // Exit cleanly the moment the parent native Flutter desktop app closes stdin
    let mut buf = [0u8; 64];
    let mut stdin = std::io::stdin();
    loop {
        match stdin.read(&mut buf) {
            Ok(0) | Err(_) => std::process::exit(0),
            Ok(_) => {}
        }
    }
}
