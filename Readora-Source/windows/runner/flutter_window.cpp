#include "flutter_window.h"

#include <shellapi.h>

#include <flutter/method_result_functions.h>

#include <memory>

#include <optional>
#include <sstream>

#include "flutter/generated_plugin_registrant.h"
#include "updater.h"
#include "utils.h"

FlutterWindow::FlutterWindow(const flutter::DartProject& project,
                             bool is_primary)
    : project_(project), is_primary_(is_primary) {}

FlutterWindow::~FlutterWindow() {
  // Messages that come while Flutter closes must not reach a controller that is half gone, which
  // crashed Readora each time it was closed.
  Destroy();
}

bool FlutterWindow::OnCreate() {
  if (!Win32Window::OnCreate()) {
    return false;
  }

  if (is_primary_) {
    ::SetPropW(GetHandle(), kReadoraPrimaryWindowProp,
               reinterpret_cast<HANDLE>(1));
  }
  ::DragAcceptFiles(GetHandle(), TRUE);

  RECT frame = GetClientArea();

  // The size here must match the window dimensions to avoid unnecessary surface
  // creation / destruction in the startup path.
  flutter_controller_ = std::make_unique<flutter::FlutterViewController>(
      frame.right - frame.left, frame.bottom - frame.top, project_);
  // Ensure that basic setup of the controller was successful.
  if (!flutter_controller_->engine() || !flutter_controller_->view()) {
    return false;
  }
  RegisterPlugins(flutter_controller_->engine());
  SetupActivationChannel();
  SetChildContent(flutter_controller_->view()->GetNativeWindow());

  flutter_controller_->engine()->SetNextFrameCallback([&]() {
    this->Show();
  });

  // Flutter can complete the first frame before the "show window" callback is
  // registered. The following call ensures a frame is pending to ensure the
  // window is shown. It is a no-op if the first frame hasn't completed yet.
  flutter_controller_->ForceRedraw();

  return true;
}

void FlutterWindow::SetupActivationChannel() {
  activation_channel_ =
      std::make_unique<flutter::MethodChannel<flutter::EncodableValue>>(
          flutter_controller_->engine()->messenger(),
          "app.readora/activation",
          &flutter::StandardMethodCodec::GetInstance());
  window_channel_ =
      std::make_unique<flutter::MethodChannel<flutter::EncodableValue>>(
          flutter_controller_->engine()->messenger(), "app.readora/window",
          &flutter::StandardMethodCodec::GetInstance());

  activation_channel_->SetMethodCallHandler(
      [this](const flutter::MethodCall<flutter::EncodableValue>& call,
             std::unique_ptr<flutter::MethodResult<flutter::EncodableValue>>
                 result) {
        if (call.method_name() == "consumeInitialDocuments") {
          dart_ready_ = true;
          flutter::EncodableList list;
          for (const auto& path : pending_paths_) {
            list.emplace_back(path);
          }
          pending_paths_.clear();
          result->Success(flutter::EncodableValue(list));
          return;
        }
        result->NotImplemented();
      });
}

void FlutterWindow::DeliverActivatedPaths(
    const std::vector<std::string>& paths) {
  if (paths.empty()) return;
  if (!dart_ready_ || !activation_channel_) {
    pending_paths_.insert(pending_paths_.end(), paths.begin(), paths.end());
    return;
  }
  flutter::EncodableList list;
  for (const auto& path : paths) {
    list.emplace_back(path);
  }
  activation_channel_->InvokeMethod(
      "onDocumentsOpened",
      std::make_unique<flutter::EncodableValue>(list));
}

void FlutterWindow::SaveBeforeShutdown() {
  if (!window_channel_ || !dart_ready_) return;
  ::ShutdownBlockReasonCreate(GetHandle(), L"Saving your PDF");
  // The answer can come after this function has given up.
  auto done = std::make_shared<bool>(false);
  const auto finish = [done]() { *done = true; };
  window_channel_->InvokeMethod(
      "saveNow", nullptr,
      std::make_unique<flutter::MethodResultFunctions<flutter::EncodableValue>>(
          [finish](const flutter::EncodableValue*) { finish(); },
          [finish](const std::string&, const std::string&,
                   const flutter::EncodableValue*) { finish(); },
          finish));
  const ULONGLONG end = ::GetTickCount64() + 4500;
  while (!*done && ::GetTickCount64() < end) {
    ::MsgWaitForMultipleObjects(0, nullptr, FALSE, 50, QS_ALLINPUT);
    MSG message;
    while (!*done && ::PeekMessage(&message, nullptr, 0, 0, PM_REMOVE)) {
      ::TranslateMessage(&message);
      ::DispatchMessage(&message);
    }
  }
  ::ShutdownBlockReasonDestroy(GetHandle());
}

void FlutterWindow::OnDestroy() {
  if (is_primary_ && GetHandle()) {
    ::RemovePropW(GetHandle(), kReadoraPrimaryWindowProp);
  }
  activation_channel_.reset();
  window_channel_.reset();
  if (flutter_controller_) {
    flutter_controller_ = nullptr;
  }

  Win32Window::OnDestroy();
}

LRESULT
FlutterWindow::MessageHandler(HWND hwnd, UINT const message,
                              WPARAM const wparam,
                              LPARAM const lparam) noexcept {
  if (message == WM_COPYDATA) {
    const auto* cds = reinterpret_cast<const COPYDATASTRUCT*>(lparam);
    if (cds != nullptr && cds->dwData == kReadoraCopyDataMagic &&
        cds->lpData != nullptr && cds->cbData > 0) {
      std::string payload(reinterpret_cast<const char*>(cds->lpData),
                          cds->cbData);
      std::vector<std::string> paths;
      std::istringstream stream(payload);
      std::string line;
      while (std::getline(stream, line)) {
        if (!line.empty() && line.back() == '\r') {
          line.pop_back();
        }
        if (!line.empty()) {
          paths.push_back(line);
        }
      }
      if (::IsIconic(hwnd)) {
        ::ShowWindow(hwnd, SW_RESTORE);
      }
      ::SetForegroundWindow(hwnd);
      DeliverActivatedPaths(paths);
      return TRUE;
    }
  }

  if (message == WM_QUERYENDSESSION) {
    return TRUE;
  }
  if (message == WM_ENDSESSION) {
    if (wparam) SaveBeforeShutdown();
    return 0;
  }

  if (message == WM_DROPFILES) {
    HDROP hdrop = reinterpret_cast<HDROP>(wparam);
    const UINT count = ::DragQueryFileW(hdrop, 0xFFFFFFFF, nullptr, 0);
    std::vector<std::string> paths;
    for (UINT i = 0; i < count; ++i) {
      const UINT chars = ::DragQueryFileW(hdrop, i, nullptr, 0);
      if (chars == 0) continue;
      std::vector<wchar_t> buffer(chars + 1, L'\0');
      if (::DragQueryFileW(hdrop, i, buffer.data(), chars + 1) > 0) {
        std::string utf8 = Utf8FromUtf16(buffer.data());
        if (!utf8.empty()) {
          paths.push_back(utf8);
        }
      }
    }
    ::DragFinish(hdrop);
    if (!paths.empty()) {
      if (::IsIconic(hwnd)) {
        ::ShowWindow(hwnd, SW_RESTORE);
      }
      ::SetForegroundWindow(hwnd);
      DeliverActivatedPaths(paths);
    }
    return 0;
  }

  // Give Flutter, including plugins, an opportunity to handle window messages.
  if (flutter_controller_) {
    std::optional<LRESULT> result =
        flutter_controller_->HandleTopLevelWindowProc(hwnd, message, wparam,
                                                      lparam);
    if (result) {
      return *result;
    }
    if (message == WM_CLOSE &&
        update::AskBeforeClose(hwnd, flutter_controller_->engine()->messenger())) {
      return 0;
    }
  }

  switch (message) {
    case WM_FONTCHANGE:
      if (flutter_controller_) {
        flutter_controller_->engine()->ReloadSystemFonts();
      }
      break;
  }

  return Win32Window::MessageHandler(hwnd, message, wparam, lparam);
}
