#include "flutter_window.h"

#include <dwmapi.h>
#include <windowsx.h>

#include <optional>
#include <string>

#include "flutter/generated_plugin_registrant.h"

namespace {

#ifndef DWMWA_USE_IMMERSIVE_DARK_MODE
#define DWMWA_USE_IMMERSIVE_DARK_MODE 20
#endif

#ifndef DWMWA_WINDOW_CORNER_PREFERENCE
#define DWMWA_WINDOW_CORNER_PREFERENCE 33
#endif

constexpr DWORD kDwmwcpRound = 2;

}  // namespace

FlutterWindow::FlutterWindow(const flutter::DartProject& project)
    : project_(project) {}

FlutterWindow::~FlutterWindow() {}

bool FlutterWindow::OnCreate() {
  if (!Win32Window::OnCreate()) {
    return false;
  }

  ApplyWin11FramelessStyle(GetHandle());

  RECT frame = GetClientArea();

  flutter_controller_ = std::make_unique<flutter::FlutterViewController>(
      frame.right - frame.left, frame.bottom - frame.top, project_);
  if (!flutter_controller_->engine() || !flutter_controller_->view()) {
    return false;
  }
  RegisterPlugins(flutter_controller_->engine());
  SetupWindowChannel();
  SetChildContent(flutter_controller_->view()->GetNativeWindow());

  // Stay hidden until Flutter paints frame #1 (prevents startup black flash).
  flutter_controller_->engine()->SetNextFrameCallback([&]() {
    this->Show();
  });

  flutter_controller_->ForceRedraw();
  return true;
}

void FlutterWindow::ApplyWin11FramelessStyle(HWND hwnd) {
  if (!hwnd) return;
  const DWORD corner = kDwmwcpRound;
  ::DwmSetWindowAttribute(hwnd, DWMWA_WINDOW_CORNER_PREFERENCE, &corner,
                          sizeof(corner));
  const MARGINS margins = {1, 1, 1, 1};
  ::DwmExtendFrameIntoClientArea(hwnd, &margins);
  ::SetWindowPos(hwnd, nullptr, 0, 0, 0, 0,
                 SWP_FRAMECHANGED | SWP_NOMOVE | SWP_NOSIZE | SWP_NOZORDER |
                     SWP_NOOWNERZORDER);
}

void FlutterWindow::SetDarkTitleMode(HWND hwnd, bool dark) {
  if (!hwnd) return;
  const BOOL val = dark ? TRUE : FALSE;
  ::DwmSetWindowAttribute(hwnd, DWMWA_USE_IMMERSIVE_DARK_MODE, &val,
                          sizeof(val));
}

void FlutterWindow::SetupWindowChannel() {
  window_channel_ =
      std::make_unique<flutter::MethodChannel<flutter::EncodableValue>>(
          flutter_controller_->engine()->messenger(), "quorum/window",
          &flutter::StandardMethodCodec::GetInstance());

  window_channel_->SetMethodCallHandler(
      [this](const flutter::MethodCall<flutter::EncodableValue>& call,
             std::unique_ptr<flutter::MethodResult<flutter::EncodableValue>>
                 result) {
        if (call.method_name() != "command") {
          result->NotImplemented();
          return;
        }
        const auto* cmd = std::get_if<std::string>(call.arguments());
        HWND hwnd = GetHandle();
        if (cmd && hwnd) {
          if (*cmd == "win:drag") {
            ::ReleaseCapture();
            ::SendMessage(hwnd, WM_NCLBUTTONDOWN, HTCAPTION, 0);
          } else if (*cmd == "win:minimize") {
            ::ShowWindow(hwnd, SW_MINIMIZE);
          } else if (*cmd == "win:maximize") {
            ::ShowWindow(hwnd, ::IsZoomed(hwnd) ? SW_RESTORE : SW_MAXIMIZE);
          } else if (*cmd == "win:close") {
            ::PostMessage(hwnd, WM_CLOSE, 0, 0);
          } else if (*cmd == "win:theme:dark") {
            SetDarkTitleMode(hwnd, true);
          } else if (*cmd == "win:theme:light") {
            SetDarkTitleMode(hwnd, false);
          }
        }
        result->Success();
      });
}

void FlutterWindow::OnDestroy() {
  window_channel_ = nullptr;
  if (flutter_controller_) {
    flutter_controller_ = nullptr;
  }

  Win32Window::OnDestroy();
}

LRESULT
FlutterWindow::MessageHandler(HWND hwnd, UINT const message,
                              WPARAM const wparam,
                              LPARAM const lparam) noexcept {
  // Borderless integrated Windows 11 frame: hide legacy OS titlebar while keeping
  // native DWM drop shadow, rounded corners, and Aero Snap resize borders.
  if (message == WM_NCCALCSIZE && wparam == TRUE) {
    if (::IsZoomed(hwnd)) {
      auto* params = reinterpret_cast<NCCALCSIZE_PARAMS*>(lparam);
      HMONITOR mon = ::MonitorFromWindow(hwnd, MONITOR_DEFAULTTONEAREST);
      MONITORINFO mi{};
      mi.cbSize = sizeof(mi);
      if (::GetMonitorInfo(mon, &mi)) {
        params->rgrc[0] = mi.rcWork;
      }
    }
    return 0;
  }

  if (message == WM_GETMINMAXINFO) {
    auto* mmi = reinterpret_cast<MINMAXINFO*>(lparam);
    mmi->ptMinTrackSize.x = 1024;
    mmi->ptMinTrackSize.y = 660;
    return 0;
  }

  if (message == WM_NCHITTEST) {
    RECT wr{};
    ::GetWindowRect(hwnd, &wr);
    const int x = GET_X_LPARAM(lparam);
    const int y = GET_Y_LPARAM(lparam);
    const int border = 6;
    if (!::IsZoomed(hwnd)) {
      const bool left = x < wr.left + border;
      const bool right = x >= wr.right - border;
      const bool top = y < wr.top + border;
      const bool bottom = y >= wr.bottom - border;
      if (top && left) return HTTOPLEFT;
      if (top && right) return HTTOPRIGHT;
      if (bottom && left) return HTBOTTOMLEFT;
      if (bottom && right) return HTBOTTOMRIGHT;
      if (left) return HTLEFT;
      if (right) return HTRIGHT;
      if (top) return HTTOP;
      if (bottom) return HTBOTTOM;
    }
  }

  if (flutter_controller_) {
    std::optional<LRESULT> result =
        flutter_controller_->HandleTopLevelWindowProc(hwnd, message, wparam,
                                                      lparam);
    if (result) {
      return *result;
    }
  }

  switch (message) {
    case WM_FONTCHANGE:
      flutter_controller_->engine()->ReloadSystemFonts();
      break;
  }

  return Win32Window::MessageHandler(hwnd, message, wparam, lparam);
}
