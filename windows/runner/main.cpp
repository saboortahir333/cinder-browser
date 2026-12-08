// rand_s() needs this defined before <stdlib.h> is included.
#define _CRT_RAND_S
#include <flutter/dart_project.h>
#include <flutter/flutter_view_controller.h>
#include <stdlib.h>
#include <windows.h>

#include <string>
#include <vector>

#include "flutter_window.h"
#include "utils.h"

int APIENTRY wWinMain(_In_ HINSTANCE instance, _In_opt_ HINSTANCE prev,
                      _In_ wchar_t *command_line, _In_ int show_command) {
  // Attach to console when present (e.g., 'flutter run') or create a
  // new console when running with a debugger.
  if (!::AttachConsole(ATTACH_PARENT_PROCESS) && ::IsDebuggerPresent()) {
    CreateAndAttachConsole();
  }

  // Initialize COM, so that it is available for use in the library and/or
  // plugins.
  ::CoInitializeEx(nullptr, COINIT_APARTMENTTHREADED);

  std::vector<std::string> command_line_arguments =
      GetCommandLineArguments();

  // The engine's loopback DevTools port is OFF by default. The app talks to
  // each web view over an in-process DevTools connection (no network port at
  // all), so nothing else on the machine can reach the browser. The port is
  // only needed to dock the stock DevTools frontend inside the window, and is
  // opened only when the user asks for it:
  //   cinder.exe --cinder-devtools      (or set CINDER_DEVTOOLS=1)
  // The app then shows a permanent on-screen notice that it is open.
  //
  // A --cinder-devtools-port=<n> typed on the command line is never trusted
  // (it would make the app believe a port exists); only the runner adds it.
  bool devtools_enabled = false;
  {
    char* env_devtools = nullptr;
    size_t env_devtools_len = 0;
    if (_dupenv_s(&env_devtools, &env_devtools_len, "CINDER_DEVTOOLS") == 0 &&
        env_devtools != nullptr && env_devtools[0] == '1') {
      devtools_enabled = true;
    }
    free(env_devtools);
    std::vector<std::string> kept;
    for (auto& arg : command_line_arguments) {
      if (arg == "--cinder-devtools") {
        devtools_enabled = true;
      } else if (arg.rfind("--cinder-devtools-port=", 0) != 0) {
        kept.push_back(std::move(arg));
      }
    }
    command_line_arguments = std::move(kept);
  }

  // When enabled the port is random per launch (a fixed, well-known port
  // would let any local process or script probe for and attach to the
  // browser) and the websocket origin is limited to that same loopback
  // origin. It is handed to the Dart side as --cinder-devtools-port=<n> and
  // never written to disk.
  std::string devtools_port;
  if (devtools_enabled) {
    unsigned int random_value = 0;
    if (::rand_s(&random_value) != 0) {
      random_value = ::GetTickCount();
    }
    devtools_port = std::to_string(49152 + (random_value % 16000));
  }
  // Escape hatch for PCs where the GPU/driver leaves web pages blank:
  //   setx CINDER_DISABLE_GPU 1   (then restart Cinder)
  char* disable_gpu = nullptr;
  size_t disable_gpu_len = 0;
  const bool software_render =
      _dupenv_s(&disable_gpu, &disable_gpu_len, "CINDER_DISABLE_GPU") == 0 &&
      disable_gpu != nullptr && disable_gpu[0] == '1';
  free(disable_gpu);
  std::string browser_args;
  if (devtools_enabled) {
    browser_args =
        "--remote-debugging-port=" + devtools_port +
        " --remote-debugging-address=127.0.0.1"
        " --remote-allow-origins=http://127.0.0.1:" + devtools_port;
  }
  if (software_render) browser_args += " --disable-gpu --disable-gpu-compositing";
  // Always written (an empty value clears it) so an inherited value, such as
  // a debugging port from the launching shell, can never reach this engine.
  ::_putenv_s("WEBVIEW2_ADDITIONAL_BROWSER_ARGUMENTS", browser_args.c_str());

  flutter::DartProject project(L"data");

  if (devtools_enabled) {
    command_line_arguments.push_back("--cinder-devtools-port=" + devtools_port);
  }

  project.set_dart_entrypoint_arguments(std::move(command_line_arguments));

  FlutterWindow window(project);
  Win32Window::Point origin(10, 10);
  Win32Window::Size size(1280, 720);
  if (!window.Create(L"Cinder", origin, size)) {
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
