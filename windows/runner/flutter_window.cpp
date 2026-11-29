#include "flutter_window.h"

#include <flutter/standard_method_codec.h>

#include <array>
#include <optional>
#include <utility>

#include "flutter/generated_plugin_registrant.h"
#include "user_verifier.h"

namespace {

// Posted to the window by the Windows Hello completion (a thread-pool thread);
// lparam owns a VerifyDone.
constexpr UINT kAuthDoneMessage = WM_APP + 0x31;

struct VerifyDone {
  uint64_t id;
  std::string outcome;
};

std::wstring WideFromUtf8(const std::string& text) {
  if (text.empty()) return std::wstring();
  const int length = ::MultiByteToWideChar(
      CP_UTF8, 0, text.data(), static_cast<int>(text.size()), nullptr, 0);
  if (length <= 0) return std::wstring();
  std::wstring wide(static_cast<size_t>(length), L'\0');
  ::MultiByteToWideChar(CP_UTF8, 0, text.data(), static_cast<int>(text.size()),
                        wide.data(), length);
  return wide;
}

// Dart sends whole numbers as ints and the rest as doubles.
bool ReadNumber(const flutter::EncodableValue& value, double* out) {
  if (const auto* d = std::get_if<double>(&value)) {
    *out = *d;
    return true;
  }
  if (const auto* i = std::get_if<int32_t>(&value)) {
    *out = static_cast<double>(*i);
    return true;
  }
  if (const auto* l = std::get_if<int64_t>(&value)) {
    *out = static_cast<double>(*l);
    return true;
  }
  return false;
}

bool ReadMapNumber(const flutter::EncodableMap& map, const char* key,
                   double* out) {
  const auto it = map.find(flutter::EncodableValue(std::string(key)));
  return it != map.end() && ReadNumber(it->second, out);
}

}  // namespace

FlutterWindow::FlutterWindow(const flutter::DartProject& project)
    : project_(project) {}

FlutterWindow::~FlutterWindow() {}

bool FlutterWindow::OnCreate() {
  if (!Win32Window::OnCreate()) {
    return false;
  }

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
  SetChildContent(flutter_controller_->view()->GetNativeWindow());

  window_channel_ =
      std::make_unique<flutter::MethodChannel<flutter::EncodableValue>>(
          flutter_controller_->engine()->messenger(), "cinder/window",
          &flutter::StandardMethodCodec::GetInstance());
  window_channel_->SetMethodCallHandler(
      [this](const flutter::MethodCall<flutter::EncodableValue>& call,
             std::unique_ptr<flutter::MethodResult<flutter::EncodableValue>>
                 result) { HandleWindowCall(call, std::move(result)); });
  auth_channel_ =
      std::make_unique<flutter::MethodChannel<flutter::EncodableValue>>(
          flutter_controller_->engine()->messenger(), "cinder/auth",
          &flutter::StandardMethodCodec::GetInstance());
  auth_channel_->SetMethodCallHandler(
      [this](const flutter::MethodCall<flutter::EncodableValue>& call,
             std::unique_ptr<flutter::MethodResult<flutter::EncodableValue>>
                 result) { HandleAuthCall(call, std::move(result)); });
  SetCaptionStateListener([this](const CaptionState& state) {
    if (window_channel_) {
      window_channel_->InvokeMethod(
          "captionState", std::make_unique<flutter::EncodableValue>(
                              CaptionStateValue(state)));
    }
  });

  flutter_controller_->engine()->SetNextFrameCallback([&]() {
    this->Show();
  });

  // Flutter can complete the first frame before the "show window" callback is
  // registered. The following call ensures a frame is pending to ensure the
  // window is shown. It is a no-op if the first frame hasn't completed yet.
  flutter_controller_->ForceRedraw();

  return true;
}

flutter::EncodableValue FlutterWindow::CaptionStateValue(
    const CaptionState& state) const {
  return flutter::EncodableValue(flutter::EncodableMap{
      {flutter::EncodableValue("hover"),
       flutter::EncodableValue(static_cast<int>(state.hover))},
      {flutter::EncodableValue("pressed"),
       flutter::EncodableValue(static_cast<int>(state.pressed))},
      {flutter::EncodableValue("maximized"),
       flutter::EncodableValue(state.maximized)},
      {flutter::EncodableValue("active"),
       flutter::EncodableValue(state.active)},
      {flutter::EncodableValue("fullscreen"),
       flutter::EncodableValue(state.fullscreen)},
  });
}

void FlutterWindow::HandleWindowCall(
    const flutter::MethodCall<flutter::EncodableValue>& call,
    std::unique_ptr<flutter::MethodResult<flutter::EncodableValue>> result) {
  const std::string& method = call.method_name();
  if (method == "setLayout") {
    const auto* args = std::get_if<flutter::EncodableMap>(call.arguments());
    if (args == nullptr) {
      result->Error("bad-args", "setLayout expects a map");
      return;
    }
    CaptionLayout layout;
    ReadMapNumber(*args, "buttonsWidth", &layout.buttons_width);
    ReadMapNumber(*args, "buttonsHeight", &layout.buttons_height);
    const auto rects = args->find(flutter::EncodableValue("dragRects"));
    if (rects != args->end()) {
      if (const auto* list = std::get_if<flutter::EncodableList>(&rects->second)) {
        for (const auto& entry : *list) {
          const auto* values = std::get_if<flutter::EncodableList>(&entry);
          if (values == nullptr || values->size() != 4) continue;
          std::array<double, 4> rect{};
          bool ok = true;
          for (size_t i = 0; i < 4; ++i) {
            ok = ok && ReadNumber((*values)[i], &rect[i]);
          }
          if (ok) layout.drag_rects.push_back(rect);
        }
      }
    }
    SetCaptionLayout(std::move(layout));
    result->Success(CaptionStateValue(GetCaptionState()));
  } else if (method == "getState") {
    result->Success(CaptionStateValue(GetCaptionState()));
  } else if (method == "setFullscreen") {
    const auto* on = std::get_if<bool>(call.arguments());
    if (on == nullptr) {
      result->Error("bad-args", "setFullscreen expects a bool");
      return;
    }
    SetFullscreen(*on);
    result->Success(CaptionStateValue(GetCaptionState()));
  } else if (method == "minimize") {
    MinimizeWindow();
    result->Success();
  } else if (method == "toggleMaximize") {
    ToggleMaximizeWindow();
    result->Success();
  } else if (method == "close") {
    CloseWindow();
    result->Success();
  } else {
    result->NotImplemented();
  }
}

void FlutterWindow::HandleAuthCall(
    const flutter::MethodCall<flutter::EncodableValue>& call,
    std::unique_ptr<flutter::MethodResult<flutter::EncodableValue>> result) {
  if (call.method_name() != "verify") {
    result->NotImplemented();
    return;
  }
  // One prompt at a time: a second request while one is open is a no.
  if (auth_pending_) {
    result->Success(flutter::EncodableValue(std::string("busy")));
    return;
  }
  std::wstring reason = L"Confirm it is you";
  if (const auto* args = std::get_if<flutter::EncodableMap>(call.arguments())) {
    const auto it = args->find(flutter::EncodableValue("reason"));
    if (it != args->end()) {
      if (const auto* text = std::get_if<std::string>(&it->second)) {
        std::wstring wide = WideFromUtf8(*text);
        if (!wide.empty()) reason = std::move(wide);
      }
    }
  }
  const uint64_t id = ++auth_request_id_;
  auth_pending_ = std::move(result);
  const HWND window = GetHandle();
  RequestUserVerification(window, reason, [window, id](const std::string& outcome) {
    auto* done = new VerifyDone{id, outcome};
    if (!::PostMessageW(window, kAuthDoneMessage, 0,
                        reinterpret_cast<LPARAM>(done))) {
      delete done;  // the window is gone; nobody is waiting any more
    }
  });
}

void FlutterWindow::FinishAuthRequest(uint64_t id, const std::string& outcome) {
  if (!auth_pending_ || id != auth_request_id_) return;
  auto pending = std::move(auth_pending_);
  pending->Success(flutter::EncodableValue(outcome));
}

void FlutterWindow::OnDestroy() {
  SetCaptionStateListener(nullptr);
  auth_pending_ = nullptr;
  auth_channel_ = nullptr;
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
  if (message == kAuthDoneMessage) {
    std::unique_ptr<VerifyDone> done(reinterpret_cast<VerifyDone*>(lparam));
    if (done) FinishAuthRequest(done->id, done->outcome);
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
  }

  switch (message) {
    case WM_FONTCHANGE:
      flutter_controller_->engine()->ReloadSystemFonts();
      break;
  }

  return Win32Window::MessageHandler(hwnd, message, wparam, lparam);
}
