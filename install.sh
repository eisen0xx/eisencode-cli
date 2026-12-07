#!/usr/bin/env bash
# eisencode installer — https://eisencode.tech
#
# ONE command, two behaviors:
#   - eisencode not on PATH → install the latest release (checksum-verified)
#   - eisencode on PATH     → update it: its own verified self-update when
#                             possible (atomic replace + rollback copy),
#                             otherwise a checksum-verified manual replace
#
#   curl -fsSL https://eisencode.tech/install.sh | bash
#   irm https://eisencode.tech/install.ps1 | iex     (Windows)
#
# Pin a version: EISENCODE_VERSION=v0.6.0 curl -fsSL ... | bash
# Custom dir:    EISENCODE_BIN_DIR="$HOME/bin" curl -fsSL ... | bash
set -euo pipefail

REPO="eisen0xx/eisencode-cli"
VERSION="${EISENCODE_VERSION:-latest}"

# colors only on a terminal; NO_COLOR / TERM=dumb / pipes stay plain
if [ -n "${NO_COLOR:-}" ] || [ "${TERM:-}" = "dumb" ] || [ ! -t 1 ]; then
  C_OK=""; C_ERR=""; C_END=""
else
  C_OK="\033[38;5;33m"; C_ERR="\033[38;5;160m"; C_END="\033[0m"
fi
say() { printf "${C_OK}%s${C_END}\n" "$*"; }
die() { printf "${C_ERR}error: %s${C_END}\n" "$*" >&2; exit 1; }

# ---------- already installed? update instead of reinstalling ----------

EXISTING="$(command -v eisencode 2>/dev/null || true)"

if [ -n "$EXISTING" ] && [ "$VERSION" = "latest" ]; then
  # v0.5.0+ ships a verified, atomic self-update; use it when present.
  # (`update --check` exits 0 for both "current" and "available"; binaries
  # without the command exit 2 on the unknown subcommand.)
  if "$EXISTING" update --check >/dev/null 2>&1; then
    say "eisencode found — running its verified self-update"
    exec "$EXISTING" update --yes
  fi
  say "eisencode found (older than v0.5.0) — replacing with the latest release"
  # an explicit EISENCODE_BIN_DIR always wins over the existing location
  if [ -n "${EISENCODE_BIN_DIR:-}" ]; then
    DEST="$EISENCODE_BIN_DIR"
  else
    DEST="$(cd "$(dirname "$EXISTING")" && pwd)"
  fi
  SKIP_HINTS=1
fi

# ---------- platform ----------

OS="$(uname -s | tr '[:upper:]' '[:lower:]')"
case "$OS" in
  linux|darwin) ;;
  *) die "unsupported OS: $OS (use install.ps1 on Windows)" ;;
esac

ARCH="$(uname -m)"
case "$ARCH" in
  x86_64|amd64) ARCH=amd64 ;;
  aarch64|arm64) ARCH=arm64 ;;
  *) die "unsupported arch: $ARCH" ;;
esac

BIN="eisencode-${OS}-${ARCH}"
if [ "$VERSION" = "latest" ]; then
  URL="https://github.com/${REPO}/releases/latest/download/${BIN}"
  SUMURL="https://github.com/${REPO}/releases/latest/download/checksums.txt"
else
  URL="https://github.com/${REPO}/releases/download/${VERSION}/${BIN}"
  SUMURL="https://github.com/${REPO}/releases/download/${VERSION}/checksums.txt"
fi

say "eisencode — installing ${BIN} (${VERSION})"

# ---------- destination ----------

if [ -z "${DEST:-}" ]; then
  if [ -n "${EISENCODE_BIN_DIR:-}" ]; then
    DEST="$EISENCODE_BIN_DIR"
  elif [ -w /usr/local/bin ]; then
    DEST=/usr/local/bin
  else
    DEST="$HOME/.local/bin"
  fi
fi
mkdir -p "$DEST"

# ---------- download + verify ----------

fetch() {
  if command -v curl >/dev/null 2>&1; then curl -fsSL "$1" -o "$2"
  else wget -qO "$2" "$1"; fi
}

TMP="$(mktemp)"
SUMS="$(mktemp)"
trap 'rm -f "$TMP" "$SUMS"' EXIT

say "downloading ${VERSION} (${BIN})"
fetch "$URL" "$TMP" || die "download failed: $URL"

# every release ships checksums.txt; an install that skips verification
# is a downgrade, so fail instead.
fetch "$SUMURL" "$SUMS" || die "checksums.txt unavailable for ${VERSION} — refusing unverified install"
WANT="$(awk -v b="$BIN" '$2==b {print $1}' "$SUMS")"
[ -n "$WANT" ] || die "checksums.txt has no entry for ${BIN}"
if command -v sha256sum >/dev/null 2>&1; then
  GOT="$(sha256sum "$TMP" | awk '{print $1}')"
else
  GOT="$(shasum -a 256 "$TMP" | awk '{print $1}')"
fi
[ "$GOT" = "$WANT" ] || die "checksum mismatch for ${BIN}: want $WANT got $GOT"
say "checksum verified"

# ---------- install ----------

# unlink first: never cp over a name a watcher may still hold (ETXTBSY)
rm -f "$DEST/eisencode"
chmod +x "$TMP"
mv "$TMP" "$DEST/eisencode"

say "installed → $DEST/eisencode"
"$DEST/eisencode" version || true

if [ -n "${SKIP_HINTS:-}" ]; then exit 0; fi

case ":$PATH:" in
  *":$DEST:"*) ;;
  *) say "note: add $DEST to your PATH:"
     say "  export PATH=\"$DEST:\$PATH\"" ;;
esac

# Shell completion — printed only, never edits your dotfiles silently.
SHELL_NAME="$(basename "${SHELL:-}")"
case "$SHELL_NAME" in
  bash) COMPLETION="eisencode completion bash >> ~/.bashrc" ;;
  zsh)  COMPLETION="eisencode completion zsh > \"\${fpath[1]}/_eisencode\"" ;;
  fish) COMPLETION="mkdir -p ~/.config/fish/completions && eisencode completion fish > ~/.config/fish/completions/eisencode.fish" ;;
  *)    COMPLETION="eisencode completion bash   # or zsh | fish | powershell" ;;
esac

echo
say "next:"
echo "  eisencode login                    # prompts for your key"
echo "  eisencode run \"hello\""
echo "  eisencode chat                     # isolated sessions, /help inside"
echo "  eisencode doctor                   # one-command setup check"
echo
say "shell completion ($SHELL_NAME):"
echo "  $COMPLETION"
echo
say "updates:"
echo "  eisencode update                   # or re-run this installer — it updates"
