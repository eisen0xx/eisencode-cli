#!/usr/bin/env bash
# Render the installed CLI/TUI to PNGs with termshot + tmux, against a local mock API.
set -u
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$ROOT"
OUT="screenshots/cli"
mkdir -p "$OUT"

export PATH="$HOME/.local/bin:$PATH"
TS="${TERMSHOT_BIN:-$(command -v termshot || true)}"
if [ -z "$TS" ] || [ ! -x "$TS" ]; then
  TS="$(go env GOPATH 2>/dev/null || echo "$HOME/go")/bin/termshot"
fi
if [ ! -x "$TS" ]; then
  echo "termshot not found" >&2
  exit 1
fi

export EISENCODE_BASE_URL="http://127.0.0.1:9099"
export EISENCODE_API_KEY="sk_eis_mock_0123456789"
export EISENCODE_HOME="$ROOT/.eisenhome-mock"
mkdir -p "$EISENCODE_HOME"

python3 scripts/mock-api.py > "$OUT/mock.log" 2>&1 &
MOCK=$!
trap 'kill "$MOCK" 2>/dev/null || true' EXIT
sleep 1
curl -fsS "$EISENCODE_BASE_URL/health" > /dev/null || { echo "mock API did not start" >&2; cat "$OUT/mock.log"; exit 1; }

# termshot asks the controlling terminal for its size; CI has no TTY, so give it
# one with `script`. The command string is shell-quoted with printf %q.
shot() {
  local name="$1"; shift
  local cmd
  printf -v cmd '%q ' "$TS" --show-cmd --columns 120 --filename "$OUT/$name.png" -- "$@"
  script -qec "$cmd" /dev/null > /dev/null 2>&1 || true
}

shot 01-version eisencode version
shot 02-help eisencode --help
shot 03-logo eisencode logo
shot 04-login eisencode login sk_eis_mock_0123456789
shot 05-provider eisencode provider
shot 06-models eisencode models
shot 07-key eisencode key
shot 08-usage eisencode usage
shot 09-run-stream eisencode run "hello from CI"
shot 10-run-nostream eisencode run --no-stream "2+2?"

# Genuine 401 from the live API (fake key, no real secret).
printf -v reject_cmd '%q ' env -u EISENCODE_API_KEY -u EISENCODE_BASE_URL \
  EISENCODE_HOME="$ROOT/.eisenhome-real" \
  "$TS" --show-cmd --columns 120 --filename "$OUT/11-login-rejected.png" \
  -- eisencode login sk_eis_invalid
# merge stderr before termshot sees it; otherwise the pty leaves a NUL glyph
reject_cmd="$reject_cmd 2>&1"
script -qec "$reject_cmd" /dev/null > /dev/null 2>&1 || true

# Interactive chat: tmux gives the CLI a real TTY, capture-pane keeps the ANSI.
tmux kill-session -t eisen 2>/dev/null || true
tmux new-session -d -s eisen -x 120 -y 16 \
  "EISENCODE_HOME=$EISENCODE_HOME EISENCODE_BASE_URL=$EISENCODE_BASE_URL EISENCODE_API_KEY=$EISENCODE_API_KEY eisencode chat --model e-1-flash"
sleep 3
tmux capture-pane -t eisen -e -p > "$OUT/12-chat-banner.ansi"
"$TS" --raw-read "$OUT/12-chat-banner.ansi" --columns 120 --filename "$OUT/12-chat-banner.png" || true
tmux send-keys -t eisen "hello" Enter
sleep 4
tmux capture-pane -t eisen -e -p > "$OUT/13-chat-reply.ansi"
"$TS" --raw-read "$OUT/13-chat-reply.ansi" --columns 120 --filename "$OUT/13-chat-reply.png" || true
tmux send-keys -t eisen "/exit" Enter
sleep 1
tmux kill-session -t eisen 2>/dev/null || true

shot 14-sessions eisencode sessions list

echo "cli screenshots:"
ls -la "$OUT"
