#include "win32_window.h"

#include <dwmapi.h>
#include <flutter_windows.h>
#include <commctrl.h>
#include <windowsx.h>

#include <algorithm>
#include <cmath>

#include "resource.h"

namespace {

/// Window attribute that enables dark mode window decorations.
///
/// Redefined in case the developer's machine has a Windows SDK older than
/// version 10.0.22000.0.
/// See: https://docs.microsoft.com/windows/win32/api/dwmapi/ne-dwmapi-dwmwindowattribute
#ifndef DWMWA_USE_IMMERSIVE_DARK_MODE
#define DWMWA_USE_IMMERSIVE_DARK_MODE 20
#endif

constexpr const wchar_t kWindowClassName[] = L"FLUTTER_RUNNER_WIN32_WINDOW";

/// Registry key for app theme preference.
///
/// A value of 0 indicates apps should use dark mode. A non-zero or missing
/// value indicates apps should use light mode.
constexpr const wchar_t kGetPreferredBrightnessRegKey[] =
  L"Software\\Microsoft\\Windows\\CurrentVersion\\Themes\\Personalize";
constexpr const wchar_t kGetPreferredBrightnessRegValue[] = L"AppsUseLightTheme";

// The number of Win32Window objects that currently exist.
static int g_active_window_count = 0;

using EnableNonClientDpiScaling = BOOL __stdcall(HWND hwnd);

// Scale helper to convert logical scaler values to physical using passed in
// scale factor
int Scale(int source, double scale_factor) {
  return static_cast<int>(source * scale_factor);
}

// Height of the strip along the top edge that resizes the window, and the
// width of the corner zones, in logical pixels.
constexpr double kTopResizeHeight = 5.0;
constexpr double kTopCornerWidth = 12.0;

constexpr UINT_PTR kContentSubclassId = 1;

double ScaleFactorFor(HWND window) {
  const UINT dpi = GetDpiForWindow(window);
  return dpi == 0 ? 1.0 : dpi / 96.0;
}

// The Flutter view covers the whole client area, so Windows asks it (not the
// top-level window) what is under the pointer. Over the title bar regions it
// answers HTTRANSPARENT, which hands the question to the top-level window.
LRESULT CALLBACK ContentSubclassProc(HWND hwnd, UINT message, WPARAM wparam,
                                     LPARAM lparam, UINT_PTR subclass_id,
                                     DWORD_PTR ref_data) {
  if (message == WM_NCHITTEST) {
    auto* window = reinterpret_cast<Win32Window*>(ref_data);
    const POINT point = {GET_X_LPARAM(lparam), GET_Y_LPARAM(lparam)};
    if (window != nullptr && window->CaptionHitTest(point) != HTCLIENT) {
      return HTTRANSPARENT;
    }
  } else if (message == WM_NCDESTROY) {
    RemoveWindowSubclass(hwnd, ContentSubclassProc, subclass_id);
  }
  return DefSubclassProc(hwnd, message, wparam, lparam);
}

// Dynamically loads the |EnableNonClientDpiScaling| from the User32 module.
// This API is only needed for PerMonitor V1 awareness mode.
void EnableFullDpiSupportIfAvailable(HWND hwnd) {
  HMODULE user32_module = LoadLibraryA("User32.dll");
  if (!user32_module) {
    return;
  }
  auto enable_non_client_dpi_scaling =
      reinterpret_cast<EnableNonClientDpiScaling*>(
          GetProcAddress(user32_module, "EnableNonClientDpiScaling"));
  if (enable_non_client_dpi_scaling != nullptr) {
    enable_non_client_dpi_scaling(hwnd);
  }
  FreeLibrary(user32_module);
}

}  // namespace

// Manages the Win32Window's window class registration.
class WindowClassRegistrar {
 public:
  ~WindowClassRegistrar() = default;

  // Returns the singleton registrar instance.
  static WindowClassRegistrar* GetInstance() {
    if (!instance_) {
      instance_ = new WindowClassRegistrar();
    }
    return instance_;
  }

  // Returns the name of the window class, registering the class if it hasn't
  // previously been registered.
  const wchar_t* GetWindowClass();

  // Unregisters the window class. Should only be called if there are no
  // instances of the window.
  void UnregisterWindowClass();

 private:
  WindowClassRegistrar() = default;

  static WindowClassRegistrar* instance_;

  bool class_registered_ = false;
};

WindowClassRegistrar* WindowClassRegistrar::instance_ = nullptr;

const wchar_t* WindowClassRegistrar::GetWindowClass() {
  if (!class_registered_) {
    WNDCLASS window_class{};
    window_class.hCursor = LoadCursor(nullptr, IDC_ARROW);
    window_class.lpszClassName = kWindowClassName;
    window_class.style = CS_HREDRAW | CS_VREDRAW;
    window_class.cbClsExtra = 0;
    window_class.cbWndExtra = 0;
    window_class.hInstance = GetModuleHandle(nullptr);
    window_class.hIcon =
        LoadIcon(window_class.hInstance, MAKEINTRESOURCE(IDI_APP_ICON));
    window_class.hbrBackground = 0;
    window_class.lpszMenuName = nullptr;
    window_class.lpfnWndProc = Win32Window::WndProc;
    RegisterClass(&window_class);
    class_registered_ = true;
  }
  return kWindowClassName;
}

void WindowClassRegistrar::UnregisterWindowClass() {
  UnregisterClass(kWindowClassName, nullptr);
  class_registered_ = false;
}

Win32Window::Win32Window() {
  ++g_active_window_count;
}

Win32Window::~Win32Window() {
  --g_active_window_count;
  Destroy();
}

bool Win32Window::Create(const std::wstring& title,
                         const Point& origin,
                         const Size& size) {
  Destroy();

  const wchar_t* window_class =
      WindowClassRegistrar::GetInstance()->GetWindowClass();

  const POINT target_point = {static_cast<LONG>(origin.x),
                              static_cast<LONG>(origin.y)};
  HMONITOR monitor = MonitorFromPoint(target_point, MONITOR_DEFAULTTONEAREST);
  UINT dpi = FlutterDesktopGetDpiForMonitor(monitor);
  double scale_factor = dpi / 96.0;

  HWND window = CreateWindow(
      window_class, title.c_str(), WS_OVERLAPPEDWINDOW,
      Scale(origin.x, scale_factor), Scale(origin.y, scale_factor),
      Scale(size.width, scale_factor), Scale(size.height, scale_factor),
      nullptr, nullptr, GetModuleHandle(nullptr), this);

  if (!window) {
    return false;
  }

  // Have the frame computed once now (without the system title bar) so the
  // Flutter view is created at the right size.
  SetWindowPos(window, nullptr, 0, 0, 0, 0,
               SWP_FRAMECHANGED | SWP_NOMOVE | SWP_NOSIZE | SWP_NOZORDER |
                   SWP_NOACTIVATE);

  UpdateTheme(window);

  return OnCreate();
}

bool Win32Window::Show() {
  return ShowWindow(window_handle_, SW_SHOWNORMAL);
}

// static
LRESULT CALLBACK Win32Window::WndProc(HWND const window,
                                      UINT const message,
                                      WPARAM const wparam,
                                      LPARAM const lparam) noexcept {
  if (message == WM_NCCREATE) {
    auto window_struct = reinterpret_cast<CREATESTRUCT*>(lparam);
    SetWindowLongPtr(window, GWLP_USERDATA,
                     reinterpret_cast<LONG_PTR>(window_struct->lpCreateParams));

    auto that = static_cast<Win32Window*>(window_struct->lpCreateParams);
    EnableFullDpiSupportIfAvailable(window);
    that->window_handle_ = window;
  } else if (Win32Window* that = GetThisFromHandle(window)) {
    return that->MessageHandler(window, message, wparam, lparam);
  }

  return DefWindowProc(window, message, wparam, lparam);
}

LRESULT
Win32Window::MessageHandler(HWND hwnd,
                            UINT const message,
                            WPARAM const wparam,
                            LPARAM const lparam) noexcept {
  switch (message) {
    case WM_DESTROY:
      window_handle_ = nullptr;
      Destroy();
      if (quit_on_close_) {
        PostQuitMessage(0);
      }
      return 0;

    case WM_DPICHANGED: {
      auto newRectSize = reinterpret_cast<RECT*>(lparam);
      LONG newWidth = newRectSize->right - newRectSize->left;
      LONG newHeight = newRectSize->bottom - newRectSize->top;

      SetWindowPos(hwnd, nullptr, newRectSize->left, newRectSize->top, newWidth,
                   newHeight, SWP_NOZORDER | SWP_NOACTIVATE);

      return 0;
    }
    case WM_NCCALCSIZE: {
      // Remove the system title bar: the client area starts at the top of the
      // window and Flutter draws the tab strip and caption buttons there. The
      // side and bottom frame stay (they are the resize borders).
      // Windows asks in two forms: wparam TRUE with an NCCALCSIZE_PARAMS
      // (resizing, maximizing, SetWindowPos) and wparam FALSE with a bare
      // RECT (some paths such as showing the window). Both must be answered
      // the same way, or the system title bar's space comes back until the
      // next resize.
      // Fullscreen: the whole window is client area.
      if (fullscreen_) return 0;
      RECT* rect = wparam != FALSE
                       ? &reinterpret_cast<NCCALCSIZE_PARAMS*>(lparam)->rgrc[0]
                       : reinterpret_cast<RECT*>(lparam);
      const LONG original_top = rect->top;
      // Let the system compute the side and bottom frame. Its result flags
      // (redraw / valid rects) described the system's own rectangle, so they
      // are dropped: returning 0 redraws the whole client area.
      DefWindowProc(hwnd, message, wparam, lparam);
      if (IsZoomed(hwnd)) {
        // A maximized window extends past the screen by the frame thickness;
        // start the content at the top of the screen.
        const UINT dpi = GetDpiForWindow(hwnd);
        rect->top = original_top +
                    GetSystemMetricsForDpi(SM_CYSIZEFRAME, dpi) +
                    GetSystemMetricsForDpi(SM_CXPADDEDBORDER, dpi);
      } else {
        // Keep the 1px top border Windows draws around the window.
        rect->top = original_top + 1;
      }
      return 0;
    }

    case WM_NCHITTEST: {
      const LRESULT system_hit = DefWindowProc(hwnd, message, wparam, lparam);
      if (system_hit != HTCLIENT) return system_hit;
      const POINT point = {GET_X_LPARAM(lparam), GET_Y_LPARAM(lparam)};
      return CaptionHitTest(point);
    }

    case WM_NCMOUSEMOVE: {
      if (!tracking_nc_leave_) {
        TRACKMOUSEEVENT track = {sizeof(track), TME_LEAVE | TME_NONCLIENT,
                                 hwnd, 0};
        tracking_nc_leave_ = TrackMouseEvent(&track) != FALSE;
      }
      const CaptionButton button = ButtonFromHit(wparam);
      SetHoverButton(button);
      // Moving off the pressed button cancels the press.
      if (pressed_button_ != CaptionButton::kNone && pressed_button_ != button) {
        SetPressedButton(CaptionButton::kNone);
      }
      break;
    }

    case WM_NCMOUSELEAVE:
      tracking_nc_leave_ = false;
      hover_button_ = CaptionButton::kNone;
      pressed_button_ = CaptionButton::kNone;
      NotifyCaptionState();
      return 0;

    case WM_NCLBUTTONDOWN:
    case WM_NCLBUTTONDBLCLK: {
      const CaptionButton button = ButtonFromHit(wparam);
      if (button == CaptionButton::kNone) break;
      // Not passed on: the default handler would run its own tracking loop
      // and paint a system button. The click is completed on button-up.
      hover_button_ = button;
      SetPressedButton(button);
      return 0;
    }

    case WM_NCLBUTTONUP: {
      const CaptionButton button = ButtonFromHit(wparam);
      const CaptionButton pressed = pressed_button_;
      if (pressed != CaptionButton::kNone) {
        SetPressedButton(CaptionButton::kNone);
      }
      if (button != CaptionButton::kNone) {
        if (button == pressed) {
          switch (button) {
            case CaptionButton::kMinimize:
              MinimizeWindow();
              break;
            case CaptionButton::kMaximize:
              ToggleMaximizeWindow();
              break;
            case CaptionButton::kClose:
              CloseWindow();
              break;
            case CaptionButton::kNone:
              break;
          }
        }
        return 0;
      }
      break;
    }

    case WM_SIZE: {
      RECT rect = GetClientArea();
      if (child_content_ != nullptr) {
        // Size and position the child window.
        MoveWindow(child_content_, rect.left, rect.top, rect.right - rect.left,
                   rect.bottom - rect.top, TRUE);
      }
      NotifyCaptionState();
      return 0;
    }

    case WM_ACTIVATE:
      active_ = LOWORD(wparam) != WA_INACTIVE;
      if (child_content_ != nullptr) {
        SetFocus(child_content_);
      }
      NotifyCaptionState();
      return 0;

    case WM_DWMCOLORIZATIONCOLORCHANGED:
      UpdateTheme(hwnd);
      return 0;
  }

  return DefWindowProc(window_handle_, message, wparam, lparam);
}

void Win32Window::Destroy() {
  OnDestroy();

  if (window_handle_) {
    DestroyWindow(window_handle_);
    window_handle_ = nullptr;
  }
  if (g_active_window_count == 0) {
    WindowClassRegistrar::GetInstance()->UnregisterWindowClass();
  }
}

Win32Window* Win32Window::GetThisFromHandle(HWND const window) noexcept {
  return reinterpret_cast<Win32Window*>(
      GetWindowLongPtr(window, GWLP_USERDATA));
}

void Win32Window::SetChildContent(HWND content) {
  child_content_ = content;
  SetParent(content, window_handle_);
  SetWindowSubclass(content, ContentSubclassProc, kContentSubclassId,
                    reinterpret_cast<DWORD_PTR>(this));
  RECT frame = GetClientArea();

  MoveWindow(content, frame.left, frame.top, frame.right - frame.left,
             frame.bottom - frame.top, true);

  SetFocus(child_content_);
}

RECT Win32Window::GetClientArea() {
  RECT frame;
  GetClientRect(window_handle_, &frame);
  return frame;
}

HWND Win32Window::GetHandle() {
  return window_handle_;
}

void Win32Window::SetQuitOnClose(bool quit_on_close) {
  quit_on_close_ = quit_on_close;
}

bool Win32Window::OnCreate() {
  // No-op; provided for subclasses.
  return true;
}

void Win32Window::OnDestroy() {
  // No-op; provided for subclasses.
}

void Win32Window::UpdateTheme(HWND const window) {
  DWORD light_mode;
  DWORD light_mode_size = sizeof(light_mode);
  LSTATUS result = RegGetValue(HKEY_CURRENT_USER, kGetPreferredBrightnessRegKey,
                               kGetPreferredBrightnessRegValue,
                               RRF_RT_REG_DWORD, nullptr, &light_mode,
                               &light_mode_size);

  if (result == ERROR_SUCCESS) {
    BOOL enable_dark_mode = light_mode == 0;
    DwmSetWindowAttribute(window, DWMWA_USE_IMMERSIVE_DARK_MODE,
                          &enable_dark_mode, sizeof(enable_dark_mode));
  }
}

// ---- Themed title bar -------------------------------------------------------

void Win32Window::SetCaptionLayout(CaptionLayout layout) {
  caption_layout_ = std::move(layout);
  NotifyCaptionState();
}

Win32Window::CaptionState Win32Window::GetCaptionState() const {
  CaptionState state;
  state.hover = hover_button_;
  state.pressed =
      pressed_button_ == hover_button_ ? pressed_button_ : CaptionButton::kNone;
  state.maximized = window_handle_ != nullptr && IsZoomed(window_handle_);
  state.active = active_;
  state.fullscreen = fullscreen_;
  return state;
}

void Win32Window::SetCaptionStateListener(
    std::function<void(const CaptionState&)> listener) {
  caption_listener_ = std::move(listener);
}

void Win32Window::NotifyCaptionState() {
  const CaptionState state = GetCaptionState();
  if (state == last_notified_state_) return;
  last_notified_state_ = state;
  if (caption_listener_) caption_listener_(state);
}

Win32Window::CaptionButton Win32Window::ButtonFromHit(WPARAM hit) const {
  switch (hit) {
    case HTMINBUTTON:
      return CaptionButton::kMinimize;
    case HTMAXBUTTON:
      return CaptionButton::kMaximize;
    case HTCLOSE:
      return CaptionButton::kClose;
    default:
      return CaptionButton::kNone;
  }
}

void Win32Window::SetHoverButton(CaptionButton button) {
  if (hover_button_ == button) return;
  hover_button_ = button;
  NotifyCaptionState();
}

void Win32Window::SetPressedButton(CaptionButton button) {
  if (pressed_button_ == button) return;
  pressed_button_ = button;
  NotifyCaptionState();
}

int Win32Window::CaptionHitTest(POINT screen_point) {
  if (window_handle_ == nullptr || IsIconic(window_handle_) || fullscreen_) {
    return HTCLIENT;
  }
  POINT point = screen_point;
  if (!ScreenToClient(window_handle_, &point)) return HTCLIENT;
  const RECT client = GetClientArea();
  if (point.x < client.left || point.x >= client.right ||
      point.y < client.top || point.y >= client.bottom) {
    return HTCLIENT;
  }
  const double scale = ScaleFactorFor(window_handle_);

  // The three buttons, right-aligned in the top-right corner.
  const int buttons_width =
      static_cast<int>(std::lround(caption_layout_.buttons_width * scale));
  const int buttons_height =
      static_cast<int>(std::lround(caption_layout_.buttons_height * scale));
  if (buttons_width > 0 && buttons_height > 0) {
    const int x = point.x - (client.right - buttons_width);
    const int y = point.y - client.top;
    if (x >= 0 && x < buttons_width && y >= 0 && y < buttons_height) {
      const int index = std::min(2, x * 3 / buttons_width);
      return index == 0 ? HTMINBUTTON : (index == 1 ? HTMAXBUTTON : HTCLOSE);
    }
  }

  // The window's top resize edge (the side and bottom edges are the frame).
  if (!IsZoomed(window_handle_)) {
    const int edge =
        std::max(1, static_cast<int>(std::lround(kTopResizeHeight * scale)));
    if (point.y - client.top < edge) {
      const int corner = static_cast<int>(std::lround(kTopCornerWidth * scale));
      if (point.x - client.left < corner) return HTTOPLEFT;
      if (client.right - point.x <= corner) return HTTOPRIGHT;
      return HTTOP;
    }
  }

  // Empty strip areas drag the window.
  for (const auto& rect : caption_layout_.drag_rects) {
    const int left = client.left + static_cast<int>(std::floor(rect[0] * scale));
    const int top = client.top + static_cast<int>(std::floor(rect[1] * scale));
    const int right = client.left + static_cast<int>(std::ceil(rect[2] * scale));
    const int bottom = client.top + static_cast<int>(std::ceil(rect[3] * scale));
    if (point.x >= left && point.x < right && point.y >= top &&
        point.y < bottom) {
      return HTCAPTION;
    }
  }
  return HTCLIENT;
}

void Win32Window::SetFullscreen(bool fullscreen) {
  if (window_handle_ == nullptr || fullscreen == fullscreen_) return;
  if (fullscreen) {
    if (IsIconic(window_handle_)) return;
    MONITORINFO monitor = {sizeof(monitor)};
    if (!GetMonitorInfo(
            MonitorFromWindow(window_handle_, MONITOR_DEFAULTTONEAREST),
            &monitor)) {
      return;
    }
    saved_placement_ = {};
    saved_placement_.length = sizeof(saved_placement_);
    GetWindowPlacement(window_handle_, &saved_placement_);
    saved_style_ = GetWindowLongPtr(window_handle_, GWL_STYLE);
    fullscreen_ = true;
    // Without the frame styles (and without the maximized flag, which would
    // clamp the size to the work area) the window can cover the whole
    // monitor, taskbar included.
    SetWindowLongPtr(window_handle_, GWL_STYLE,
                     saved_style_ & ~static_cast<LONG_PTR>(
                                        WS_CAPTION | WS_THICKFRAME | WS_MAXIMIZE));
    SetWindowPos(window_handle_, HWND_TOP, monitor.rcMonitor.left,
                 monitor.rcMonitor.top,
                 monitor.rcMonitor.right - monitor.rcMonitor.left,
                 monitor.rcMonitor.bottom - monitor.rcMonitor.top,
                 SWP_NOOWNERZORDER | SWP_FRAMECHANGED);
  } else {
    fullscreen_ = false;
    SetWindowLongPtr(window_handle_, GWL_STYLE, saved_style_);
    SetWindowPlacement(window_handle_, &saved_placement_);
    SetWindowPos(window_handle_, nullptr, 0, 0, 0, 0,
                 SWP_NOMOVE | SWP_NOSIZE | SWP_NOZORDER | SWP_NOOWNERZORDER |
                     SWP_NOACTIVATE | SWP_FRAMECHANGED);
  }
  NotifyCaptionState();
}

void Win32Window::MinimizeWindow() {
  if (window_handle_) PostMessage(window_handle_, WM_SYSCOMMAND, SC_MINIMIZE, 0);
}

void Win32Window::ToggleMaximizeWindow() {
  if (!window_handle_) return;
  PostMessage(window_handle_, WM_SYSCOMMAND,
              IsZoomed(window_handle_) ? SC_RESTORE : SC_MAXIMIZE, 0);
}

void Win32Window::CloseWindow() {
  if (window_handle_) PostMessage(window_handle_, WM_SYSCOMMAND, SC_CLOSE, 0);
}
