# Runs the ALREADY BUILT release Cinder (build\windows\x64\runner\Release) with
# every piece of its data on D: instead of C:.
#
#   .\run_release_on_d.ps1                 normal window, default profile
#   .\run_release_on_d.ps1 -Profile work   named profile (own cookies/logins)
#   .\run_release_on_d.ps1 -Url https://example.com
#
# Why env vars: Cinder reads %LOCALAPPDATA% (extensions, password vault, secret
# store, filter lists, engine profiles) and the temp folder (private windows)
# from the environment, so pointing them at D: moves all of that. The default
# profile's engine folder is
#   <DataDir>\Local\flutter_webview_windows\saboor_browser
# (Cinder passes it to WebView2 explicitly; needs a build that includes that).
# WEBVIEW2_USER_DATA_FOLDER is deliberately NOT used: it overrides the folder of
# private windows too, so they would share the normal profile.
param(
  [string]$Profile = 'default',
  [string]$Url,
  [string]$DataDir = 'D:\saboor_browser_data'
)
$ErrorActionPreference = 'Stop'

$exe = Join-Path $PSScriptRoot 'build\windows\x64\runner\Release\saboor_browser.exe'
if (-not (Test-Path $exe)) { throw "Release build not found: $exe  (run: flutter build windows --release)" }
if ($Profile -notmatch '^[a-z0-9_-]{1,32}$') { throw "Profile must match [a-z0-9_-]{1,32}" }
if ($DataDir -notmatch '^[dD]:\\') { throw "DataDir must be on D: (got $DataDir)" }

foreach ($sub in 'Local', 'Roaming', 'Temp') {
  New-Item -ItemType Directory -Force -Path (Join-Path $DataDir $sub) | Out-Null
}

$env:LOCALAPPDATA = Join-Path $DataDir 'Local'
$env:APPDATA      = Join-Path $DataDir 'Roaming'
$env:TEMP         = Join-Path $DataDir 'Temp'
$env:TMP          = Join-Path $DataDir 'Temp'
# Never let an inherited value override the per-window engine folders.
Remove-Item Env:\WEBVIEW2_USER_DATA_FOLDER -ErrorAction SilentlyContinue

$args = @()
if ($Profile -ne 'default') { $args += "--profile=$Profile" }
if ($Url) { $args += $Url }

Write-Host "Cinder (release) -> data on $DataDir" -ForegroundColor Green
$p = Start-Process -FilePath $exe -ArgumentList $args -WorkingDirectory (Split-Path $exe) -PassThru
Write-Host "Started saboor_browser.exe, PID $($p.Id)"
