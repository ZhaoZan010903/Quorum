#![cfg_attr(all(not(debug_assertions), target_os = "windows"), windows_subsystem = "windows")]

use quorum::discovery::DiscoveryScanner;
use quorum::engine::EngineHub;
use quorum::server::{build_router, AppServerState};
use quorum::store::Store;
use rand::Rng;
use std::net::SocketAddr;
use std::sync::{Arc, Mutex};
use tao::dpi::LogicalSize;
use tao::event::{Event, WindowEvent};
use tao::event_loop::{ControlFlow, EventLoopBuilder};
use tao::window::WindowBuilder;
use wry::{WebContext, WebViewBuilder};

#[derive(Debug, Clone)]
enum DesktopCmd {
    Drag,
    Minimize,
    ToggleMaximize,
    Close,
    SetDark(bool),
}

fn generate_token() -> String {
    let mut rng = rand::rng();
    let bytes: [u8; 20] = rng.random();
    bytes.iter().map(|b| format!("{:02x}", b)).collect()
}

#[cfg(target_os = "windows")]
mod win_dwm {
    use tao::platform::windows::WindowExtWindows;
    use tao::window::Window;

    #[repr(C)]
    struct Margins {
        cx_left_width: i32,
        cx_right_width: i32,
        cy_top_height: i32,
        cy_bottom_height: i32,
    }

    type DwmSetAttrFn = unsafe extern "system" fn(
        hwnd: isize,
        dw_attribute: u32,
        pv_attribute: *const core::ffi::c_void,
        cb_attribute: u32,
    ) -> i32;
    type DwmExtendFn = unsafe extern "system" fn(hwnd: isize, p_mar_inset: *const Margins) -> i32;

    #[link(name = "kernel32")]
    unsafe extern "system" {
        fn LoadLibraryA(lp_lib_file_name: *const u8) -> isize;
        fn GetProcAddress(h_module: isize, lp_proc_name: *const u8) -> *const core::ffi::c_void;
    }

    const DWMWA_USE_IMMERSIVE_DARK_MODE: u32 = 20;
    const DWMWA_WINDOW_CORNER_PREFERENCE: u32 = 33;
    const DWMWCP_ROUND: u32 = 2;

    fn dwm_module() -> Option<isize> {
        let h = unsafe { LoadLibraryA(c"dwmapi.dll".as_ptr().cast()) };
        if h == 0 { None } else { Some(h) }
    }

    /// Applies Windows 11 native rounded corners and subtle DWM drop-shadow to a borderless window.
    pub fn apply_win11_style(window: &Window, dark: bool) {
        let Some(hmod) = dwm_module() else {
            return;
        };
        let hwnd = window.hwnd();
        unsafe {
            let p_set = GetProcAddress(hmod, c"DwmSetWindowAttribute".as_ptr().cast());
            if !p_set.is_null() {
                let set_attr: DwmSetAttrFn = std::mem::transmute(p_set);
                let corner = DWMWCP_ROUND;
                let _ = set_attr(
                    hwnd,
                    DWMWA_WINDOW_CORNER_PREFERENCE,
                    (&corner as *const u32).cast(),
                    std::mem::size_of::<u32>() as u32,
                );
            }
            let p_ext = GetProcAddress(hmod, c"DwmExtendFrameIntoClientArea".as_ptr().cast());
            if !p_ext.is_null() {
                let extend: DwmExtendFn = std::mem::transmute(p_ext);
                let margins = Margins {
                    cx_left_width: 1,
                    cx_right_width: 1,
                    cy_top_height: 1,
                    cy_bottom_height: 1,
                };
                let _ = extend(hwnd, &margins);
            }
        }
        set_dark_mode(window, dark);
    }

    pub fn set_dark_mode(window: &Window, dark: bool) {
        let Some(hmod) = dwm_module() else {
            return;
        };
        let hwnd = window.hwnd();
        let val: i32 = if dark { 1 } else { 0 };
        unsafe {
            let p_set = GetProcAddress(hmod, c"DwmSetWindowAttribute".as_ptr().cast());
            if !p_set.is_null() {
                let set_attr: DwmSetAttrFn = std::mem::transmute(p_set);
                let _ = set_attr(
                    hwnd,
                    DWMWA_USE_IMMERSIVE_DARK_MODE,
                    (&val as *const i32).cast(),
                    std::mem::size_of::<i32>() as u32,
                );
            }
        }
    }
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
            println!(
                "{}",
                serde_json::to_string_pretty(&list).unwrap_or_else(|_| "[]".into())
            );
        });
        return;
    }

    let headless = args.iter().any(|a| a == "--serve");
    let sidecar_mode = args.iter().any(|a| a == "--sidecar");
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
    let initial_dark = store.state_snapshot().settings.theme == "dark";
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

    // Bind embedded Axum REST + WebSocket server on background Tokio runtime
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

    let addr = addr_rx.recv().expect("等待内嵌 Rust 服务端口失败");
    let base_url = format!("http://127.0.0.1:{}", addr.port());

    if sidecar_mode {
        use std::io::{Read, Write};
        let ready = serde_json::json!({
            "ready": true,
            "port": addr.port(),
            "url": base_url,
            "token": auth_token,
        });
        println!("{}", ready);
        let _ = std::io::stdout().flush();

        // Exit cleanly when parent stdin closes
        let mut buf = [0u8; 64];
        let mut stdin = std::io::stdin();
        loop {
            match stdin.read(&mut buf) {
                Ok(0) | Err(_) => std::process::exit(0),
                Ok(_) => {}
            }
        }
    }

    if headless {
        println!(
            "Quorum Rust Server listening at {}/?token={}",
            base_url, auth_token
        );
        loop {
            std::thread::sleep(std::time::Duration::from_secs(3600));
        }
    }

    // Launch native borderless Windows 11 integrated window with WebView2
    let event_loop = EventLoopBuilder::<DesktopCmd>::with_user_event().build();
    let proxy = event_loop.create_proxy();

    let mut wb = WindowBuilder::new()
        .with_title("Quorum")
        .with_decorations(false)
        .with_resizable(true)
        .with_inner_size(LogicalSize::new(1420.0, 880.0))
        .with_min_inner_size(LogicalSize::new(1024.0, 660.0));
    if let Some(icon) = build_quorum_window_icon() {
        wb = wb.with_window_icon(Some(icon));
    }
    let window = wb.build(&event_loop).expect("创建桌面窗口失败");

    #[cfg(target_os = "windows")]
    win_dwm::apply_win11_style(&window, initial_dark);

    let wv_data_dir = dirs::data_local_dir()
        .unwrap_or_else(|| std::path::PathBuf::from("."))
        .join("Quorum")
        .join("WebView2");
    let _ = std::fs::create_dir_all(&wv_data_dir);
    let mut web_context = WebContext::new(Some(wv_data_dir));

    let init_script = format!(
        "window.__AGENTWEAVE_TOKEN__ = {}; window.__AGENTWEAVE_API__ = {}; window.__QUORUM_DESKTOP__ = true;",
        serde_json::to_string(&auth_token).unwrap(),
        serde_json::to_string(&base_url).unwrap()
    );

    let ipc_proxy = proxy.clone();
    let webview = WebViewBuilder::with_web_context(&mut web_context)
        .with_url(&base_url)
        .with_initialization_script(&init_script)
        .with_devtools(cfg!(debug_assertions))
        .with_ipc_handler(move |req| {
            let cmd = match req.body().as_str() {
                "win:drag" => Some(DesktopCmd::Drag),
                "win:minimize" => Some(DesktopCmd::Minimize),
                "win:maximize" => Some(DesktopCmd::ToggleMaximize),
                "win:close" => Some(DesktopCmd::Close),
                "win:theme:dark" => Some(DesktopCmd::SetDark(true)),
                "win:theme:light" => Some(DesktopCmd::SetDark(false)),
                _ => None,
            };
            if let Some(c) = cmd {
                let _ = ipc_proxy.send_event(c);
            }
        })
        .build(&window)
        .expect("初始化 WebView2 失败（请确认已安装 Microsoft Edge WebView2 Runtime）");

    event_loop.run(move |event, _, control_flow| {
        *control_flow = ControlFlow::Wait;
        let _ = &webview;
        match event {
            Event::WindowEvent {
                event: WindowEvent::CloseRequested,
                ..
            } => {
                *control_flow = ControlFlow::Exit;
            }
            Event::UserEvent(cmd) => match cmd {
                DesktopCmd::Drag => {
                    let _ = window.drag_window();
                }
                DesktopCmd::Minimize => {
                    window.set_minimized(true);
                }
                DesktopCmd::ToggleMaximize => {
                    window.set_maximized(!window.is_maximized());
                }
                DesktopCmd::Close => {
                    *control_flow = ControlFlow::Exit;
                }
                DesktopCmd::SetDark(dark) => {
                    #[cfg(target_os = "windows")]
                    win_dwm::set_dark_mode(&window, dark);
                    #[cfg(not(target_os = "windows"))]
                    let _ = dark;
                }
            },
            _ => {}
        }
    });
}

/// Renders the Quorum dual-concentric-arc Q icon (64x64 RGBA, 4x4 supersampled) for the Windows taskbar.
fn build_quorum_window_icon() -> Option<tao::window::Icon> {
    const SIZE: u32 = 64;
    let mut rgba = vec![0u8; (SIZE * SIZE * 4) as usize];
    for py in 0..SIZE {
        for px in 0..SIZE {
            let mut acc = [0.0f32; 4];
            for sy in 0..4 {
                for sx in 0..4 {
                    let x = px as f32 + (sx as f32 + 0.5) * 0.25;
                    let y = py as f32 + (sy as f32 + 0.5) * 0.25;
                    let dx = (x - 32.0).abs() - 15.0;
                    let dy = (y - 32.0).abs() - 15.0;
                    let sdf = (dx.max(0.0).hypot(dy.max(0.0))) + dx.max(dy).min(0.0) - 15.0;
                    if sdf > 0.0 {
                        continue;
                    }
                    let t = (y / 64.0).clamp(0.0, 1.0);
                    let mut col = [
                        24.0 - 9.0 * t,
                        27.0 - 10.0 * t,
                        35.0 - 13.0 * t,
                        255.0,
                    ];
                    if sdf > -1.2 {
                        let rim = (1.0 - t) * 28.0;
                        col[0] += rim;
                        col[1] += rim;
                        col[2] += rim;
                    }

                    let vx = x - 32.0;
                    let vy = y - 32.0;
                    let r = vx.hypot(vy);
                    let diag = (vx + vy) * std::f32::consts::FRAC_1_SQRT_2;
                    let on_outer = (16.1..=20.9).contains(&r);
                    let on_inner = (10.1..=14.3).contains(&r);
                    let perp_tail = (vx - vy).abs() * std::f32::consts::FRAC_1_SQRT_2;
                    let proj_tail = (vx + vy) * std::f32::consts::FRAC_1_SQRT_2;
                    let on_tail = perp_tail <= 2.6 && (16.5..=26.2).contains(&proj_tail);

                    if on_tail {
                        col = [20.0, 184.0, 166.0, 255.0];
                    } else if (on_outer || on_inner) && diag < -2.3 {
                        col = [250.0, 250.0, 250.0, 255.0];
                    } else if (on_outer || on_inner) && diag > 2.3 {
                        col = [20.0, 184.0, 166.0, 255.0];
                    }
                    for c in 0..4 {
                        acc[c] += col[c];
                    }
                }
            }
            let idx = ((py * SIZE + px) * 4) as usize;
            if acc[3] > 1.0 {
                rgba[idx] = (acc[0] * 255.0 / acc[3]).clamp(0.0, 255.0) as u8;
                rgba[idx + 1] = (acc[1] * 255.0 / acc[3]).clamp(0.0, 255.0) as u8;
                rgba[idx + 2] = (acc[2] * 255.0 / acc[3]).clamp(0.0, 255.0) as u8;
                rgba[idx + 3] = (acc[3] / 16.0).clamp(0.0, 255.0) as u8;
            }
        }
    }
    tao::window::Icon::from_rgba(rgba, SIZE, SIZE).ok()
}
