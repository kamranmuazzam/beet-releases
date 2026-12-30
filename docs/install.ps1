<#
.SYNOPSIS
  Beet Enterprise Meetings — Interactive Installer, Updater, Repair & Uninstaller for Windows.

.USAGE
  powershell -NoProfile -ExecutionPolicy Bypass -Command "irm https://kamranmuazzam.github.io/beet-releases/install.ps1 | iex"
  .\scripts\install.ps1 -Action auto|menu|install|update|repair|uninstall|status [-Yes] [-NoLaunch] [-PurgeData]
#>
param(
  [ValidateSet('auto', 'menu', 'install', 'update', 'repair', 'uninstall', 'status')]
  [string]$Action = $(if ($env:BEET_ACTION) { $env:BEET_ACTION } else { 'auto' }),
  [switch]$Yes,
  [switch]$NoLaunch,
  [switch]$PurgeData
)

$ErrorActionPreference = 'Stop'
try { [Console]::OutputEncoding = [System.Text.UTF8Encoding]::new($false) } catch {}
try { [Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12 } catch {}

$ManifestUrl = 'https://kamranmuazzam.github.io/beet-releases/latest.json'
$FallbackExeUrl = 'https://github.com/kamranmuazzam/beet-releases/releases/latest/download/Beet_x64-setup.exe'
$AppDisplayName = 'Beet'

function Write-Info([string]$Msg) { Write-Host "  [*] $Msg" -ForegroundColor Cyan }
function Write-Ok([string]$Msg)   { Write-Host "  [+] $Msg" -ForegroundColor Green }
function Write-Warn([string]$Msg) { Write-Host "  [!] $Msg" -ForegroundColor Yellow }
function Write-Err([string]$Msg)  { Write-Host "  [x] $Msg" -ForegroundColor Red }

function Show-Logo {
  Write-Host ''
  Write-Host '  ██████╗  ███████╗ ███████╗ ████████╗' -ForegroundColor Magenta
  Write-Host '  ██╔══██╗ ██╔════╝ ██╔════╝ ╚══██╔══╝' -ForegroundColor Magenta
  Write-Host '  ██████╔╝ █████╗   █████╗      ██║   ' -ForegroundColor Magenta
  Write-Host '  ██╔══██╗ ██╔══╝   ██╔══╝      ██║   ' -ForegroundColor Magenta
  Write-Host '  ██████╔╝ ███████╗ ███████╗    ██║   ' -ForegroundColor Magenta
  Write-Host '  ╚═════╝  ╚══════╝ ╚══════╝    ╚═╝   ' -ForegroundColor Magenta
  Write-Host '  Beet Enterprise Meetings — Windows Installer' -ForegroundColor DarkGray
  Write-Host ''
}

function Get-InstalledBeetPaths {
  $list = New-Object System.Collections.Generic.List[string]
  foreach ($base in @($env:LOCALAPPDATA, "$env:LOCALAPPDATA\Programs", $env:ProgramFiles, ${env:ProgramFiles(x86)})) {
    if ($base) {
      $exe = Join-Path $base 'Beet\beet.exe'
      if (Test-Path -LiteralPath $exe) { $list.Add($exe) }
    }
  }
  return $list | Select-Object -Unique
}

function Stop-BeetProcesses {
  Get-Process -ErrorAction SilentlyContinue |
    Where-Object { $_.ProcessName -match '^(beet|Beet.*setup)$' } |
    ForEach-Object { Stop-Process -Id $_.Id -Force -ErrorAction SilentlyContinue }
  Start-Sleep -Milliseconds 600
}

function Fetch-Manifest {
  try {
    $raw = Invoke-RestMethod -Uri $ManifestUrl -TimeoutSec 12 -UseBasicParsing
    return @{
      Version = [string]$raw.version
      Url     = [string]$raw.platforms.windowsX8664.url
      Sha256  = [string]$raw.platforms.windowsX8664.sha256
    }
  } catch {
    return @{ Version = ''; Url = $FallbackExeUrl; Sha256 = '' }
  }
}

function Uninstall-Beet([bool]$RemoveData) {
  Stop-BeetProcesses
  $removed = $false
  foreach ($exe in @(Get-InstalledBeetPaths)) {
    $dir = Split-Path -Parent $exe
    $uninst = Join-Path $dir 'uninstall.exe'
    if (Test-Path -LiteralPath $uninst) {
      Write-Info "Running uninstaller at $uninst..."
      Start-Process -FilePath $uninst -ArgumentList "/S _?=$dir" -Wait -ErrorAction SilentlyContinue
      $removed = $true
    }
    if (Test-Path -LiteralPath $dir) {
      Remove-Item -LiteralPath $dir -Recurse -Force -ErrorAction SilentlyContinue
      $removed = $true
    }
  }
  if ($RemoveData) {
    $appData = Join-Path $env:APPDATA 'com.kamranmuazzam.beet'
    if (Test-Path -LiteralPath $appData) {
      Remove-Item -LiteralPath $appData -Recurse -Force -ErrorAction SilentlyContinue
    }
  }
  if ($removed) { Write-Ok 'Beet removed cleanly.' } else { Write-Info 'No existing Beet installation found.' }
}

function Install-Beet([string]$Mode) {
  $m = Fetch-Manifest
  $url = if ($m.Url) { $m.Url } else { $FallbackExeUrl }
  $label = if ($m.Version) { "Beet v$($m.Version)" } else { 'Beet' }

  $tmpDir = Join-Path $env:TEMP ("beet-install-" + [Guid]::NewGuid().ToString('N').Substring(0, 8))
  New-Item -ItemType Directory -Path $tmpDir -Force | Out-Null
  $setupPath = Join-Path $tmpDir 'Beet_x64-setup.exe'

  try {
    Write-Info "Downloading $label..."
    Invoke-WebRequest -Uri $url -OutFile $setupPath -UseBasicParsing

    if ($m.Sha256) {
      $actual = (Get-FileHash -Path $setupPath -Algorithm SHA256).Hash.ToLowerInvariant()
      if ($actual -ne $m.Sha256.ToLowerInvariant()) {
        throw "SHA-256 checksum mismatch for $setupPath"
      }
      Write-Ok 'Verified SHA-256 checksum.'
    }

    Stop-BeetProcesses
    Write-Info "Installing $label..."
    $proc = Start-Process -FilePath $setupPath -ArgumentList '/S' -Wait -PassThru
    if ($proc.ExitCode -ne 0) {
      throw "Installer exited with code $($proc.ExitCode)"
    }
    Write-Ok "$label installed successfully."

    if (-not $NoLaunch) {
      $installed = @(Get-InstalledBeetPaths) | Select-Object -First 1
      if ($installed) {
        Write-Ok 'Launching Beet...'
        Start-Process -FilePath $installed
      }
    }
  } finally {
    Remove-Item -LiteralPath $tmpDir -Recurse -Force -ErrorAction SilentlyContinue
  }
}

Show-Logo

switch ($Action) {
  'status' {
    $paths = @(Get-InstalledBeetPaths)
    if ($paths.Count -eq 0) { Write-Info 'Beet is not installed.' }
    else { $paths | ForEach-Object { Write-Ok "Installed: $_" } }
  }
  'uninstall' {
    Uninstall-Beet -RemoveData ([bool]$PurgeData)
  }
  'repair' {
    Uninstall-Beet -RemoveData $false
    Install-Beet -Mode 'repair'
  }
  'install' { Install-Beet -Mode 'install' }
  'update'  { Install-Beet -Mode 'update' }
  'menu' {
    Write-Host '  1) Install / Update Beet'
    Write-Host '  2) Repair installation'
    Write-Host '  3) Uninstall Beet'
    Write-Host '  4) Quit'
    $c = Read-Host '  Select [1-4]'
    switch ($c) {
      '1' { Install-Beet -Mode 'install' }
      '2' { Uninstall-Beet -RemoveData $false; Install-Beet -Mode 'repair' }
      '3' { Uninstall-Beet -RemoveData ([bool]$PurgeData) }
      default { exit 0 }
    }
  }
  default {
    Install-Beet -Mode 'install'
  }
}
