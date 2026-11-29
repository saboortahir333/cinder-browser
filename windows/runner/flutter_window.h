#ifndef RUNNER_FLUTTER_WINDOW_H_
#define RUNNER_FLUTTER_WINDOW_H_

#include <flutter/dart_project.h>
#include <flutter/encodable_value.h>
#include <flutter/flutter_view_controller.h>
#include <flutter/method_channel.h>

#include <cstdint>
#include <memory>
#include <string>

#include "win32_window.h"

// A window that does nothing but host a Flutter view.
class FlutterWindow : public Win32Window {
 public:
  // Creates a new FlutterWindow hosting a Flutter view running |project|.
  explicit FlutterWindow(const flutter::DartProject& project);
  virtual ~FlutterWindow();

 protected:
  // Win32Window:
  bool OnCreate() override;
  void OnDestroy() override;
  LRESULT MessageHandler(HWND window, UINT const message, WPARAM const wparam,
                         LPARAM const lparam) noexcept override;

 private:
  // The project to run.
  flutter::DartProject project_;

  // Handles the "cinder/window" calls of the themed title bar.
  void HandleWindowCall(
      const flutter::MethodCall<flutter::EncodableValue>& call,
      std::unique_ptr<flutter::MethodResult<flutter::EncodableValue>> result);
  flutter::EncodableValue CaptionStateValue(const CaptionState& state) const;

  // Handles "cinder/auth": the Windows Hello check that gates showing,
  // copying and exporting saved passwords.
  void HandleAuthCall(
      const flutter::MethodCall<flutter::EncodableValue>& call,
      std::unique_ptr<flutter::MethodResult<flutter::EncodableValue>> result);
  void FinishAuthRequest(uint64_t id, const std::string& outcome);

  // The Flutter instance hosted by this window.
  std::unique_ptr<flutter::FlutterViewController> flutter_controller_;

  // Carries the title bar layout in and the button state out.
  std::unique_ptr<flutter::MethodChannel<flutter::EncodableValue>>
      window_channel_;

  // The one Windows Hello prompt that may be open, and its answer channel.
  std::unique_ptr<flutter::MethodChannel<flutter::EncodableValue>>
      auth_channel_;
  std::unique_ptr<flutter::MethodResult<flutter::EncodableValue>>
      auth_pending_;
  uint64_t auth_request_id_ = 0;
};

#endif  // RUNNER_FLUTTER_WINDOW_H_
