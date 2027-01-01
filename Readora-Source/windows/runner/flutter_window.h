#ifndef RUNNER_FLUTTER_WINDOW_H_
#define RUNNER_FLUTTER_WINDOW_H_

#include <flutter/dart_project.h>
#include <flutter/flutter_view_controller.h>
#include <flutter/method_channel.h>
#include <flutter/standard_method_codec.h>

#include <memory>
#include <string>
#include <vector>

#include "win32_window.h"

// Magic WM_COPYDATA identifier ('READ') used to forward PDF file paths from
// secondary launches into the primary Readora window.
constexpr ULONG_PTR kReadoraCopyDataMagic = 0x52454144;
constexpr wchar_t kReadoraPrimaryWindowProp[] = L"ReadoraPrimaryInstance";

// A window that hosts a Flutter view and handles warm-start document activation.
class FlutterWindow : public Win32Window {
 public:
  // Creates a new FlutterWindow hosting a Flutter view running |project|.
  // When |is_primary| is true, this window registers itself as the primary
  // single-instance activation target for external PDF launches.
  explicit FlutterWindow(const flutter::DartProject& project,
                         bool is_primary = true);
  virtual ~FlutterWindow();

 protected:
  // Win32Window:
  bool OnCreate() override;
  void OnDestroy() override;
  LRESULT MessageHandler(HWND window, UINT const message, WPARAM const wparam,
                         LPARAM const lparam) noexcept override;

 private:
  void SetupActivationChannel();
  void DeliverActivatedPaths(const std::vector<std::string>& paths);

  // Lets Dart save before Windows shuts down. Waits a few seconds at most.
  void SaveBeforeShutdown();

  // The project to run.
  flutter::DartProject project_;
  bool is_primary_;

  // The Flutter instance hosted by this window.
  std::unique_ptr<flutter::FlutterViewController> flutter_controller_;

  // Method channel delivering warm-start document activations to Dart.
  std::unique_ptr<flutter::MethodChannel<flutter::EncodableValue>>
      activation_channel_;
  std::unique_ptr<flutter::MethodChannel<flutter::EncodableValue>>
      window_channel_;
  bool dart_ready_ = false;
  std::vector<std::string> pending_paths_;
};

#endif  // RUNNER_FLUTTER_WINDOW_H_
