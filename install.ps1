# eisencode installer for Windows (PowerShell)
# usage: irm https://eisencode.waivy.dev/install.ps1 | iex
#
# Installs the standalone eisencode CLI. It does not need or modify opencode.
# Windows x64 and ARM64 are both supported (v0.4.0+ ships both exes).

$ErrorActionPreference = "Stop"
$repo = "eisen0xx/eisencode-cli"
$version = if ($env:EISENCODE_VERSION) { $env:EISENCODE_VERSION } else { "latest" }

# PROCESSOR_ARCHITECTURE is "AMD64" on x64 and "ARM64" on ARM; on x64-in-emulation
# it reports AMD64 even on ARM silicon, so keep the amd64 build as the fallback.
$arch = if ($env:PROCESSOR_ARCHITECTURE -eq "ARM64") { "arm64" } else { "amd64" }

function UrlExists([string]$u) {
  try {
    $r = [System.Net.WebRequest]::Create($u)
    $r.Method = "HEAD"
    $r.AllowAutoRedirect = $true
    $r.Timeout = 15000
    $resp = $r.GetResponse()
    $code = [int]$resp.StatusCode
    $resp.Close()
    return ($code -eq 200)
  } catch { return $false }
}

$bin = "eisencode-windows-$arch.exe"
if ($version -eq "latest") {
  $url = "https://github.com/$repo/releases/latest/download/$bin"
} else {
  $url = "https://github.com/$repo/releases/download/$version/$bin"
}

# The ARM64 exe exists from v0.4.0. If it is missing (older release, or an
# ARM machine in amd64 emulation), fall back to the amd64 build: Windows 11
# runs it under emulation.
if (-not (UrlExists $url)) {
  if ($arch -eq "arm64") {
    Write-Host "arm64 exe not found for this release - using amd64 (runs in emulation)" -ForegroundColor Yellow
    $bin = "eisencode-windows-amd64.exe"
    if ($version -eq "latest") {
      $url = "https://github.com/$repo/releases/latest/download/$bin"
    } else {
      $url = "https://github.com/$repo/releases/download/$version/$bin"
    }
  }
}
if (-not (UrlExists $url)) {
  throw "download not found: $url"
}

if ($env:EISENCODE_BIN_DIR) {
  $dest = $env:EISENCODE_BIN_DIR
} else {
  $dest = Join-Path $env:LOCALAPPDATA "eisencode"
}
New-Item -ItemType Directory -Force -Path $dest | Out-Null

Write-Host "eisencode - installing $bin" -ForegroundColor Cyan
$out = Join-Path $dest "eisencode.exe"
Invoke-WebRequest -Uri $url -OutFile $out -UseBasicParsing

$userPath = [Environment]::GetEnvironmentVariable("Path", "User")
if ($userPath -notlike "*$dest*") {
  [Environment]::SetEnvironmentVariable("Path", "$userPath;$dest", "User")
  Write-Host "added $dest to your user PATH (restart the terminal)" -ForegroundColor Yellow
}

& $out version
Write-Host ""
Write-Host "next:" -ForegroundColor Cyan
Write-Host "  eisencode login            # prompts for your key"
Write-Host "  eisencode run `"hello`""
Write-Host "  eisencode chat             # isolated sessions, /help inside"
Write-Host ""
Write-Host "shell completion:" -ForegroundColor Cyan
Write-Host "  eisencode completion powershell | Out-File -Append -Encoding utf8 `$PROFILE"
Write-Host ""
Write-Host "optional: hand a session to opencode (only if installed):" -ForegroundColor Cyan
Write-Host "  eisencode sessions export <id> --import"
