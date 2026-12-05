# CI: build, installer and release checks

Workflows live in `.github/workflows/`.

| Workflow | When | What it proves |
|---|---|---|
| `ci.yml` job **dart** | every push to `main`, every pull request, weekly | `flutter analyze` is clean and `flutter test` passes |
| `ci.yml` job **rust**, **fuzz** | same | the ad-block crate's tests, supply-chain audit and a short fuzz run |
| `ci.yml` job **windows-build** | same | the real **release build** and the real **installer** work |
| `release.yml` | a `v*` tag, or by hand | the same build, signed through SignPath and attached to the GitHub release (needs the SignPath secrets) |

## What `windows-build` does

1. Builds `flutter build windows --release` with the pinned Flutter version
   (`FLUTTER_VERSION` at the top of `ci.yml`) and the Rust toolchain.
2. `tools/ci_verify_build.ps1` checks the output folder: the exe, the Flutter
   engine, the compiled Dart code (`data\app.so`), the ad-block DLL
   (`rust_lib_saboor_browser.dll`) and the WebView2 plugin DLL are all there; no
   key or `.env` file got in; and the version in `pubspec.yaml` equals
   `AppVersion` in `installer.iss`.
3. `tools/fetch_installer_deps.ps1` downloads Microsoft's Visual C++ runtime and
   WebView2 bootstrapper, refusing anything not validly signed by Microsoft.
4. Builds `CinderBrowser_Setup.exe` with Inno Setup (`installer.iss`).
5. `tools/ci_smoke_install.ps1` installs it silently, checks the files, the
   "web browser" registration and the Start menu shortcut, starts the app for
   12 seconds, then uninstalls and checks everything was removed.
6. Uploads the installer as the artifact `CinderBrowser_Setup-unsigned-<commit>`
   (kept 14 days). It is **unsigned**: Windows SmartScreen will warn. Signed
   installers come only from `release.yml`.

## Things to know

* **The app start is advisory.** A hosted runner has no real GPU or desktop
  session, so "the app exited within 12 s" is reported as a warning, not a
  failure; install, uninstall and the file/registry checks always fail the
  build. Once a few runs show the start-up is reliable, remove `-LaunchAdvisory`
  from the step in `ci.yml` to make it a hard check.
* **The smoke script refuses to run on a normal PC.** The installer has a fixed
  AppId, so running it where Cinder is installed would replace and then
  uninstall that copy. It only runs when the `CI` environment variable is `true`.
* **Run the build check yourself:**
  `flutter build windows --release` then `.\tools\ci_verify_build.ps1`.
* **Bumping the version:** change both `version:` in `pubspec.yaml` and
  `#define AppVersion` in `installer.iss`; the check fails if they differ.
* **Not covered yet:** no UI or browsing test runs in CI (the integration tests
  need a real desktop), and the pull-request build does not run the signed path.
