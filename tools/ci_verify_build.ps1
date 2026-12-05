<#
.SYNOPSIS
  Sanity-checks a finished `flutter build windows --release` folder and that the
  version numbers agree. Used by CI; also runnable locally. Read-only.

.DESCRIPTION
  A build can "succeed" and still ship something that cannot start (a missing
  runtime file, a Rust library that was silently skipped, an installer that
  still says the old version). This turns each of those into a failed check.

  .\tools\ci_verify_build.ps1                 # checks build\windows\x64\runner\Release
  .\tools\ci_verify_build.ps1 -Release <dir>  # another folder
#>
[CmdletBinding()]
param([string]$Release = 'build\windows\x64\runner\Release')

$ErrorActionPreference = 'Stop'
Set-Location (Split-Path $PSScriptRoot -Parent)

$problems = New-Object System.Collections.Generic.List[string]
function Require([bool]$ok, [string]$what) {
  if ($ok) { '  ok    {0}' -f $what } else { '  FAIL  {0}' -f $what; $problems.Add($what) }
}

if (-not (Test-Path $Release)) { throw "No build output at '$Release'. Run: flutter build windows --release" }
$rel = (Resolve-Path $Release).Path
"Checking $rel"

# ---- files a Flutter Windows release cannot start without --------------------
$exe = Join-Path $rel 'saboor_browser.exe'
Require (Test-Path $exe) 'saboor_browser.exe exists'
if (Test-Path $exe) { Require ((Get-Item $exe).Length -gt 50KB) 'saboor_browser.exe is not empty' }
Require (Test-Path (Join-Path $rel 'flutter_windows.dll')) 'flutter_windows.dll (Flutter engine)'
Require (Test-Path (Join-Path $rel 'data\app.so')) 'data\app.so (compiled Dart code; a debug build would not have it)'
Require (Test-Path (Join-Path $rel 'data\icudtl.dat')) 'data\icudtl.dat (text/locale data)'
Require (Test-Path (Join-Path $rel 'data\flutter_assets')) 'data\flutter_assets'

# ---- native pieces Cinder's own features depend on ----------------------------
# The Rust ad blocker is built by cargokit as rust_lib_saboor_browser.dll. If the
# Rust step were skipped, the build would still pass but shields would be dead.
Require ($null -ne (Get-ChildItem $rel -Filter 'rust_lib_saboor_browser.dll' -File -ErrorAction SilentlyContinue)) 'rust_lib_saboor_browser.dll (ad-block engine)'
Require ($null -ne (Get-ChildItem $rel -Filter 'webview_flutter_windows*.dll' -File -ErrorAction SilentlyContinue)) 'webview_flutter_windows plugin dll'

# ---- nothing that must never ship ---------------------------------------------
$pdb = @(Get-ChildItem $rel -Filter '*.pdb' -File -Recurse -ErrorAction SilentlyContinue)
'  info  {0} .pdb file(s) present (the installer excludes them)' -f $pdb.Count
$secret = @(Get-ChildItem $rel -Recurse -File -Include '*.pfx', '*.p12', '.env', '*.key' -ErrorAction SilentlyContinue)
Require ($secret.Count -eq 0) 'no key or .env files inside the build'

# ---- versions agree ------------------------------------------------------------
$pub = (Select-String -Path 'pubspec.yaml' -Pattern '^version:\s*(\d+\.\d+\.\d+)' | Select-Object -First 1)
$iss = (Select-String -Path 'installer.iss' -Pattern '^#define AppVersion "(\d+\.\d+\.\d+)"' | Select-Object -First 1)
if ($pub -and $iss) {
  $pv = $pub.Matches[0].Groups[1].Value
  $iv = $iss.Matches[0].Groups[1].Value
  Require ($pv -eq $iv) "pubspec.yaml version ($pv) equals installer.iss AppVersion ($iv)"
} else {
  Require $false 'could not read the version from pubspec.yaml and installer.iss'
}

'  info  largest files in the build:'
Get-ChildItem $rel -File | Sort-Object Length -Descending | Select-Object -First 12 |
  ForEach-Object { '          {0,8:N1} MB  {1}' -f ($_.Length / 1MB), $_.Name }

if ($problems.Count -gt 0) {
  ''
  throw ("{0} check(s) failed:`n  - {1}" -f $problems.Count, ($problems -join "`n  - "))
}
''
'All build checks passed.'
