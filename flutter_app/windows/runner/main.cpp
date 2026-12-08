#include <flutter/dart_project.h>
#include <flutter/flutter_view_controller.h>
#include <windows.h>

#include "flutter_window.h"
#include "utils.h"

int APIENTRY wWinMain(_In_ HINSTANCE instance, _In_opt_ HINSTANCE prev,
                      _In_ wchar_t* command_line, _In_ int show_command) {
#ifdef _DEBUG
  // Only attach to an existing parent console in debug runs (never pop a new black console box!).
  ::AttachConsole(ATTACH_PARENT_PROCESS);
#endif

  // Initialize COM for Win32 APIs and plugins.
  ::CoInitializeEx(nullptr, COINIT_APARTMENTTHREADED);

  flutter::DartProject project(L"data");

  std::vector<std::string> command_line_arguments =
      GetCommandLineArguments();

  project.set_dart_entrypoint_arguments(std::move(command_line_arguments));

  const int screen_w = ::GetSystemMetrics(SM_CXSCREEN);
  const int screen_h = ::GetSystemMetrics(SM_CYSCREEN);
  const unsigned int init_w = 1420;
  const unsigned int init_h = 880;
  const unsigned int origin_x =
      screen_w > static_cast<int>(init_w) ? (screen_w - init_w) / 2 : 24;
  const unsigned int origin_y =
      screen_h > static_cast<int>(init_h) ? (screen_h - init_h) / 2 : 24;

  FlutterWindow window(project);
  Win32Window::Point origin(origin_x, origin_y);
  Win32Window::Size size(init_w, init_h);
  if (!window.Create(L"Quorum", origin, size)) {
    return EXIT_FAILURE;
  }
  window.SetQuitOnClose(true);

  ::MSG msg;
  while (::GetMessage(&msg, nullptr, 0, 0)) {
    ::TranslateMessage(&msg);
    ::DispatchMessage(&msg);
  }

  ::CoUninitialize();
  return EXIT_SUCCESS;
}
