# eisencode installer for Windows (PowerShell)
# usage: irm https://eisencode.tech/install.ps1 | iex
#
# ONE command, two behaviors:
#   - eisencode not on PATH -> install the latest release (checksum-verified)
#   - eisencode on PATH     -> update it: its own verified self-update when
#                              possible, otherwise a checksum-verified replace
#
# Pin a version:  $env:EISENCODE_VERSION = "v0.6.0"; irm https://eisencode.tech/install.ps1 | iex
# Custom dir:     $env:EISENCODE_BIN_DIR = "C:\bin"; irm https://eisencode.tech/install.ps1 | iex

$ErrorActionPreference = "Stop"
$repo = "eisen0xx/eisencode-cli"
$version = if ($env:EISENCODE_VERSION) { $env:EISENCODE_VERSION } else { "latest" }

# ---------- already installed? update instead of reinstalling ----------

$existing = Get-Command eisencode -ErrorAction SilentlyContinue
$dest = $null
$skipHints = $false

if ($existing -and $version -eq "latest") {
  # v0.5.0+ ships a verified self-update; `update --check` exits 0 whether or
  # not a newer release exists. Binaries without the command exit non-zero.
  & eisencode update --check 2>&1 | Out-Null
  if ($LASTEXITCODE -eq 0) {
    Write-Host "eisencode found - running its verified self-update" -ForegroundColor Cyan
    & eisencode update --yes
    exit $LASTEXITCODE
  }
  Write-Host "eisencode found (older than v0.5.0) - replacing with the latest release" -ForegroundColor Cyan
  # an explicit EISENCODE_BIN_DIR always wins over the existing location
  if ($env:EISENCODE_BIN_DIR) { $dest = $env:EISENCODE_BIN_DIR }
  else { $dest = Split-Path -Parent $existing.Source }
  $skipHints = $true
}

# ---------- platform ----------

# PROCESSOR_ARCHITECTURE is "AMD64" on x64 and "ARM64" on ARM; on x64-in-emulation
# it reports AMD64 even on ARM silicon, so keep the amd64 build as the fallback.
$arch = if ($env:PROCESSOR_ARCHITECTURE -eq "ARM64") { "arm64" } else { "amd64" }

$bin = "eisencode-windows-$arch.exe"
if ($version -eq "latest") {
  $url = "https://github.com/$repo/releases/latest/download/$bin"
  $sumUrl = "https://github.com/$repo/releases/latest/download/checksums.txt"
} else {
  $url = "https://github.com/$repo/releases/download/$version/$bin"
  $sumUrl = "https://github.com/$repo/releases/download/$version/checksums.txt"
}

# ---------- destination ----------

if (-not $dest) {
  if ($env:EISENCODE_BIN_DIR) { $dest = $env:EISENCODE_BIN_DIR }
  else { $dest = Join-Path $env:LOCALAPPDATA "eisencode" }
}
New-Item -ItemType Directory -Force -Path $dest | Out-Null

# ---------- download + verify ----------

# The ARM64 exe exists from v0.4.0. If it is missing (older release, or an
# ARM machine in amd64 emulation), fall back to the amd64 build: Windows 11
# runs it under emulation.
function Download([string]$u, [string]$out) {
  Invoke-WebRequest -Uri $u -OutFile $out -UseBasicParsing
}

$tmp = [System.IO.Path]::GetTempFileName()
try {
  Write-Host "eisencode - downloading $bin ($version)" -ForegroundColor Cyan
  Download $url $tmp
} catch {
  if ($arch -eq "arm64") {
    Write-Host "arm64 exe not found for this release - using amd64 (runs in emulation)" -ForegroundColor Yellow
    $bin = "eisencode-windows-amd64.exe"
    if ($version -eq "latest") { $url = "https://github.com/$repo/releases/latest/download/$bin" }
    else { $url = "https://github.com/$repo/releases/download/$version/$bin" }
    Download $url $tmp
  } else { throw "download not found: $url" }
}

# every release ships checksums.txt; an install that skips verification is a
# downgrade, so fail instead.
$sums = [System.IO.Path]::GetTempFileName()
try {
  Download $sumUrl $sums
  $want = $null
  foreach ($line in (Get-Content $sums)) {
    if ($line -match "\s$([regex]::Escape($bin))\s*$") { $want = ($line -split '\s+')[0]; break }
  }
  if (-not $want) { throw "checksums.txt has no entry for $bin" }
  $got = (Get-FileHash -Path $tmp -Algorithm SHA256).Hash.ToLower()
  if ($want -ne $got) { throw "checksum mismatch for ${bin}: want $want got $got" }
  Write-Host "checksum verified" -ForegroundColor Cyan
} finally {
  Remove-Item $sums -ErrorAction SilentlyContinue
}

# ---------- install ----------

$out = Join-Path $dest "eisencode.exe"
Move-Item -Force $tmp $out

Write-Host "installed -> $out" -ForegroundColor Cyan
& $out version

$userPath = [Environment]::GetEnvironmentVariable("Path", "User")
if ($userPath -notlike "*$dest*") {
  [Environment]::SetEnvironmentVariable("Path", "$userPath;$dest", "User")
  Write-Host "added $dest to your user PATH (restart the terminal)" -ForegroundColor Yellow
}

if ($skipHints) { exit 0 }

Write-Host ""
Write-Host "next:" -ForegroundColor Cyan
Write-Host "  eisencode login            # prompts for your key"
Write-Host "  eisencode run `"hello`""
Write-Host "  eisencode chat             # isolated sessions, /help inside"
Write-Host "  eisencode doctor           # one-command setup check"
Write-Host ""
Write-Host "shell completion:" -ForegroundColor Cyan
Write-Host "  eisencode completion powershell | Out-File -Append -Encoding utf8 `$PROFILE"
Write-Host ""
Write-Host "updates:" -ForegroundColor Cyan
Write-Host "  eisencode update           # or re-run this installer - it updates"
