<#
.SYNOPSIS
  Installs CinderBrowser_Setup.exe silently on a throw-away CI machine, checks
  that it really installed, optionally starts the app, then uninstalls it.

.DESCRIPTION
  This is what proves the installer works (not just that it compiled).

  SAFETY: the installer has a fixed AppId, so running this on a PC that already
  has Cinder installed would REPLACE and then UNINSTALL that copy. It therefore
  refuses to run unless the CI environment variable is "true" (GitHub Actions
  sets it). To run it in a disposable VM on purpose: $env:CI = 'true'.

  -LaunchAdvisory  a failed app start is reported as a warning, not a failure.
                   Hosted runners have no real GPU or user session, so start-up
                   can differ from a real PC; install and uninstall always count.
#>
[CmdletBinding()]
param(
  [string]$Installer = 'CinderBrowser_Setup.exe',
  [int]$LaunchSeconds = 12,
  [switch]$SkipLaunch,
  [switch]$LaunchAdvisory
)

$ErrorActionPreference = 'Stop'
Set-Location (Split-Path $PSScriptRoot -Parent)

if ($env:CI -ne 'true') {
  throw 'Refusing to run: this installs and then uninstalls Cinder system-wide. It is for CI machines only (set CI=true in a disposable VM to override).'
}
if (-not (Test-Path $Installer)) { throw "Installer not found: $Installer" }

$work = if ($env:RUNNER_TEMP) { $env:RUNNER_TEMP } else { $env:TEMP }
$dir = Join-Path $work 'CinderInstallTest'
$log = Join-Path $work 'cinder-setup.log'
$unlog = Join-Path $work 'cinder-uninstall.log'
$failures = New-Object System.Collections.Generic.List[string]

function Check([bool]$ok, [string]$what) {
  if ($ok) { '  ok    {0}' -f $what } else { '  FAIL  {0}' -f $what; $failures.Add($what) }
}
function Show-Log([string]$path) {
  if (Test-Path $path) { "---- tail of $path ----"; Get-Content $path -Tail 40 }
}

# ---- install ------------------------------------------------------------------
"Installing $Installer to $dir ..."
$p = Start-Process -FilePath (Resolve-Path $Installer).Path -Wait -PassThru -ArgumentList @(
  '/VERYSILENT', '/SUPPRESSMSGBOXES', '/NORESTART', '/SP-', "/DIR=`"$dir`"", "/LOG=`"$log`"")
Check ($p.ExitCode -eq 0) "installer exited with code 0 (got $($p.ExitCode))"
if ($p.ExitCode -ne 0) { Show-Log $log; throw 'Installer failed.' }

$exe = Join-Path $dir 'saboor_browser.exe'
Check (Test-Path $exe) 'saboor_browser.exe was installed'
Check (Test-Path (Join-Path $dir 'flutter_windows.dll')) 'flutter_windows.dll was installed'
Check (Test-Path (Join-Path $dir 'data\app.so')) 'data\app.so was installed'
Check (Test-Path (Join-Path $dir 'rust_lib_saboor_browser.dll')) 'ad-block engine dll was installed'
Check (Test-Path (Join-Path $dir 'unins000.exe')) 'uninstaller was written'
Check (-not (Test-Path (Join-Path $dir '*.pdb'))) 'no .pdb files were installed'
Check (Test-Path 'HKLM:\Software\Clients\StartMenuInternet\Cinder Browser') 'registered as a web browser (Default apps)'
Check (Test-Path 'HKLM:\Software\Classes\CinderBrowserURL\shell\open\command') 'http/https handler registered'
$lnk = Join-Path $env:ProgramData 'Microsoft\Windows\Start Menu\Programs\Cinder Browser.lnk'
Check (Test-Path $lnk) 'Start menu shortcut exists'

if (Test-Path $exe) {
  $want = (Select-String -Path 'installer.iss' -Pattern '^#define AppVersion "(\d+\.\d+\.\d+)"').Matches[0].Groups[1].Value
  $have = (Get-Item $exe).VersionInfo.ProductVersion
  '  info  installer says {0}; exe reports {1}' -f $want, $have
}

# ---- start the app ------------------------------------------------------------
if (-not $SkipLaunch -and (Test-Path $exe)) {
  "Starting the app for $LaunchSeconds s ..."
  $app = Start-Process -FilePath $exe -PassThru
  Start-Sleep -Seconds $LaunchSeconds
  $app.Refresh()
  if (-not $app.HasExited) {
    '  ok    app is still running after {0} s' -f $LaunchSeconds
  } elseif ($LaunchAdvisory) {
    '  warn  app exited within {0} s with code {1} (advisory: hosted runner, no real GPU or session)' -f $LaunchSeconds, $app.ExitCode
    Write-Host "::warning title=Cinder did not stay running on the CI machine::Exit code $($app.ExitCode). Check on a real PC before releasing."
  } else {
    $failures.Add("app exited within $LaunchSeconds s with code $($app.ExitCode)")
    '  FAIL  app exited within {0} s with code {1}' -f $LaunchSeconds, $app.ExitCode
  }
  Get-Process saboor_browser -ErrorAction SilentlyContinue | Stop-Process -Force -ErrorAction SilentlyContinue
  Start-Sleep -Seconds 2
}

# ---- uninstall ----------------------------------------------------------------
$un = Join-Path $dir 'unins000.exe'
if (Test-Path $un) {
  'Uninstalling ...'
  $u = Start-Process -FilePath $un -Wait -PassThru -ArgumentList @(
    '/VERYSILENT', '/SUPPRESSMSGBOXES', '/NORESTART', "/LOG=`"$unlog`"")
  Check ($u.ExitCode -eq 0) "uninstaller exited with code 0 (got $($u.ExitCode))"
  Start-Sleep -Seconds 2
  Check (-not (Test-Path $exe)) 'saboor_browser.exe was removed'
  Check (-not (Test-Path 'HKLM:\Software\Clients\StartMenuInternet\Cinder Browser')) 'browser registration was removed'
  Check (-not (Test-Path $lnk)) 'Start menu shortcut was removed'
  if ($u.ExitCode -ne 0) { Show-Log $unlog }
}

if ($failures.Count -gt 0) {
  Show-Log $log
  throw ("{0} check(s) failed:`n  - {1}" -f $failures.Count, ($failures -join "`n  - "))
}
''
'Install, start and uninstall all behaved.'
