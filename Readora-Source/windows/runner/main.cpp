#include <flutter/dart_project.h>
#include <flutter/flutter_view_controller.h>
#include <windows.h>

#include <string>
#include <vector>

#include "flutter_window.h"
#include "updater.h"
#include "utils.h"

namespace {

BOOL CALLBACK FindPrimaryReadoraWindowProc(HWND hwnd, LPARAM lparam) {
  if (::GetPropW(hwnd, kReadoraPrimaryWindowProp) != nullptr) {
    *reinterpret_cast<HWND*>(lparam) = hwnd;
    return FALSE;
  }
  return TRUE;
}

HWND FindPrimaryReadoraWindow() {
  HWND found = nullptr;
  ::EnumWindows(FindPrimaryReadoraWindowProc, reinterpret_cast<LPARAM>(&found));
  return found;
}

bool HasFlag(const std::vector<std::string>& args, const std::string& flag) {
  for (const auto& arg : args) {
    if (arg == flag) return true;
  }
  return false;
}

std::string JoinFilePaths(const std::vector<std::string>& args) {
  std::string joined;
  for (size_t i = 0; i < args.size(); ++i) {
    const auto& arg = args[i];
    if (arg == "--open" && i + 1 < args.size()) {
      if (!joined.empty()) joined.push_back('\n');
      joined += args[++i];
      continue;
    }
    if (arg.rfind("--open=", 0) == 0) {
      if (!joined.empty()) joined.push_back('\n');
      joined += arg.substr(7);
      continue;
    }
    if (!arg.empty() && arg[0] != '-') {
      if (!joined.empty()) joined.push_back('\n');
      joined += arg;
    }
  }
  return joined;
}

}  // namespace

int APIENTRY wWinMain(_In_ HINSTANCE instance, _In_opt_ HINSTANCE prev,
                      _In_ wchar_t* command_line, _In_ int show_command) {
  if (update::RunIfAsked()) return EXIT_SUCCESS;

  // Attach to console when present (e.g., 'flutter run') or create a
  // new console when running with a debugger.
  if (!::AttachConsole(ATTACH_PARENT_PROCESS) && ::IsDebuggerPresent()) {
    CreateAndAttachConsole();
  }

  std::vector<std::string> command_line_arguments = GetCommandLineArguments();
  const bool explicit_new_window =
      HasFlag(command_line_arguments, "--new-window") ||
      HasFlag(command_line_arguments, "--window-mode");

  // Warm-start single-instance activation: when Readora is already running and
  // the launch was NOT an explicit native Window Mode spawn, forward the
  // incoming PDF path(s) to the primary window via WM_COPYDATA. The primary
  // instance then either opens new tab(s) (Tab Mode) or spawns a dedicated
  // native window (Window Mode).
  HWND primary_hwnd = FindPrimaryReadoraWindow();
  if (!explicit_new_window && primary_hwnd != nullptr) {
    const std::string payload = JoinFilePaths(command_line_arguments);
    if (!payload.empty()) {
      COPYDATASTRUCT cds{};
      cds.dwData = kReadoraCopyDataMagic;
      cds.cbData = static_cast<DWORD>(payload.size());
      cds.lpData = const_cast<char*>(payload.data());
      ::SendMessageW(primary_hwnd, WM_COPYDATA, 0,
                     reinterpret_cast<LPARAM>(&cds));
    } else {
      if (::IsIconic(primary_hwnd)) {
        ::ShowWindow(primary_hwnd, SW_RESTORE);
      }
      ::SetForegroundWindow(primary_hwnd);
    }
    return EXIT_SUCCESS;
  }

  if (!explicit_new_window && update::WentBack()) return EXIT_SUCCESS;

  // Initialize COM, so that it is available for use in the library and/or
  // plugins.
  ::CoInitializeEx(nullptr, COINIT_APARTMENTTHREADED);

  flutter::DartProject project(L"data");
  project.set_dart_entrypoint_arguments(std::move(command_line_arguments));

  // The first page shows in a third of the time, as Impeller prepares its shaders at each start.
  project.set_impeller_switch(flutter::ImpellerSwitch::Disabled);
  const bool become_primary = !explicit_new_window || primary_hwnd == nullptr;
  FlutterWindow window(project, become_primary);
  Win32Window::Point origin(10, 10);
  Win32Window::Size size(1280, 720);
  if (!window.Create(L"Readora", origin, size)) {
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
