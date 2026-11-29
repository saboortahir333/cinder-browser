#ifndef RUNNER_WIN32_WINDOW_H_
#define RUNNER_WIN32_WINDOW_H_

#include <windows.h>

#include <array>
#include <functional>
#include <memory>
#include <string>
#include <vector>

// A class abstraction for a high DPI-aware Win32 Window. Intended to be
// inherited from by classes that wish to specialize with custom
// rendering and input handling
class Win32Window {
 public:
  struct Point {
    unsigned int x;
    unsigned int y;
    Point(unsigned int x, unsigned int y) : x(x), y(y) {}
  };

  struct Size {
    unsigned int width;
    unsigned int height;
    Size(unsigned int width, unsigned int height)
        : width(width), height(height) {}
  };

  Win32Window();
  virtual ~Win32Window();

  // Creates a win32 window with |title| that is positioned and sized using
  // |origin| and |size|. New windows are created on the default monitor. Window
  // sizes are specified to the OS in physical pixels, hence to ensure a
  // consistent size this function will scale the inputted width and height as
  // as appropriate for the default monitor. The window is invisible until
  // |Show| is called. Returns true if the window was created successfully.
  bool Create(const std::wstring& title, const Point& origin, const Size& size);

  // Show the current window. Returns true if the window was successfully shown.
  bool Show();

  // Release OS resources associated with window.
  void Destroy();

  // Inserts |content| into the window tree.
  void SetChildContent(HWND content);

  // Returns the backing Window handle to enable clients to set icon and other
  // window properties. Returns nullptr if the window has been destroyed.
  HWND GetHandle();

  // If true, closing this window will quit the application.
  void SetQuitOnClose(bool quit_on_close);

  // Return a RECT representing the bounds of the current client area.
  RECT GetClientArea();

  // ---- Themed title bar ---------------------------------------------------
  //
  // The window has no system title bar: the Flutter view covers it and draws
  // the tab strip and the minimize / maximize / close buttons in the browser's
  // theme. Windows still does the dragging, resizing, double-click maximize,
  // system menu and Windows 11 snap layouts, because the hit test below
  // reports the drawn regions as HTCAPTION / HTMAXBUTTON / ... (the Flutter
  // view answers HTTRANSPARENT there so the question reaches this window).

  enum class CaptionButton : int {
    kNone = 0,
    kMinimize = 1,
    kMaximize = 2,
    kClose = 3,
  };

  struct CaptionState {
    CaptionButton hover = CaptionButton::kNone;
    // Only reported while the pointer is still over the pressed button.
    CaptionButton pressed = CaptionButton::kNone;
    bool maximized = false;
    bool active = true;
    bool fullscreen = false;

    bool operator==(const CaptionState& other) const {
      return hover == other.hover && pressed == other.pressed &&
             maximized == other.maximized && active == other.active &&
             fullscreen == other.fullscreen;
    }
    bool operator!=(const CaptionState& other) const {
      return !(*this == other);
    }
  };

  // Where the Flutter side drew things, in logical pixels relative to the
  // client area. The three buttons are right-aligned and top-aligned in a
  // buttons_width x buttons_height box (minimize, maximize, close).
  struct CaptionLayout {
    double buttons_width = 0;
    double buttons_height = 0;
    // left, top, right, bottom of every empty strip area that drags the window.
    std::vector<std::array<double, 4>> drag_rects;
  };

  void SetCaptionLayout(CaptionLayout layout);
  CaptionState GetCaptionState() const;
  void SetCaptionStateListener(std::function<void(const CaptionState&)> listener);

  // What a point on the screen is: HTCLIENT (Flutter's), HTCAPTION, one of the
  // caption buttons, or a top resize edge.
  int CaptionHitTest(POINT screen_point);

  // Borderless fullscreen on the window's monitor (F11 and page fullscreen,
  // e.g. a video). Leaving restores the previous size, position and
  // maximized state.
  void SetFullscreen(bool fullscreen);

  // Same actions as the system menu.
  void MinimizeWindow();
  void ToggleMaximizeWindow();
  void CloseWindow();

 protected:
  // Processes and route salient window messages for mouse handling,
  // size change and DPI. Delegates handling of these to member overloads that
  // inheriting classes can handle.
  virtual LRESULT MessageHandler(HWND window,
                                 UINT const message,
                                 WPARAM const wparam,
                                 LPARAM const lparam) noexcept;

  // Called when CreateAndShow is called, allowing subclass window-related
  // setup. Subclasses should return false if setup fails.
  virtual bool OnCreate();

  // Called when Destroy is called.
  virtual void OnDestroy();

 private:
  friend class WindowClassRegistrar;

  // OS callback called by message pump. Handles the WM_NCCREATE message which
  // is passed when the non-client area is being created and enables automatic
  // non-client DPI scaling so that the non-client area automatically
  // responds to changes in DPI. All other messages are handled by
  // MessageHandler.
  static LRESULT CALLBACK WndProc(HWND const window,
                                  UINT const message,
                                  WPARAM const wparam,
                                  LPARAM const lparam) noexcept;

  // Retrieves a class instance pointer for |window|
  static Win32Window* GetThisFromHandle(HWND const window) noexcept;

  // Update the window frame's theme to match the system theme.
  static void UpdateTheme(HWND const window);

  // Reports the caption state to the listener when it changed.
  void NotifyCaptionState();
  CaptionButton ButtonFromHit(WPARAM hit) const;
  void SetHoverButton(CaptionButton button);
  void SetPressedButton(CaptionButton button);

  CaptionLayout caption_layout_;
  CaptionButton hover_button_ = CaptionButton::kNone;
  CaptionButton pressed_button_ = CaptionButton::kNone;
  bool active_ = true;
  bool tracking_nc_leave_ = false;
  bool fullscreen_ = false;
  WINDOWPLACEMENT saved_placement_ = {};
  LONG_PTR saved_style_ = 0;
  CaptionState last_notified_state_;
  std::function<void(const CaptionState&)> caption_listener_;

  bool quit_on_close_ = false;

  // window handle for top level window.
  HWND window_handle_ = nullptr;

  // window handle for hosted content.
  HWND child_content_ = nullptr;
};

#endif  // RUNNER_WIN32_WINDOW_H_
