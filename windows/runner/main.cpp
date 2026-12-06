#include <flutter/dart_project.h>
#include <flutter/flutter_view_controller.h>
#include <windows.h>
#include <dwmapi.h>

#pragma comment(lib, "dwmapi.lib")

#include "flutter_window.h"
#include "utils.h"

int APIENTRY wWinMain(_In_ HINSTANCE instance, _In_opt_ HINSTANCE prev,
                      _In_ wchar_t *command_line, _In_ int show_command) {
  if (!::AttachConsole(ATTACH_PARENT_PROCESS) && ::IsDebuggerPresent()) {
    CreateAndAttachConsole();
  }

  ::CoInitializeEx(nullptr, COINIT_APARTMENTTHREADED);

  flutter::DartProject project(L"data");

  std::vector<std::string> command_line_arguments =
      GetCommandLineArguments();

  project.set_dart_entrypoint_arguments(std::move(command_line_arguments));

  FlutterWindow window(project);
  Win32Window::Point origin(48, 36);
  Win32Window::Size size(1360, 860);
  if (!window.Create(L"DaliHub — Portfolio & Release Vault", origin, size)) {
    return EXIT_FAILURE;
  }

  // Enable immersive obsidian dark titlebar on Windows 10/11
  HWND hwnd = window.GetHandle();
  if (hwnd != nullptr) {
    BOOL dark = TRUE;
    constexpr DWORD kUseImmersiveDarkMode = 20;
    constexpr DWORD kUseImmersiveDarkModeLegacy = 19;
    if (FAILED(::DwmSetWindowAttribute(hwnd, kUseImmersiveDarkMode, &dark, sizeof(dark)))) {
      ::DwmSetWindowAttribute(hwnd, kUseImmersiveDarkModeLegacy, &dark, sizeof(dark));
    }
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
