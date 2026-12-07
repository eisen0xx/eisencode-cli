#!/usr/bin/env bash
# Local end-to-end test of `eisencode update`:
#   1. serve a FAKE release feed (latest JSON + binary + checksums.txt) on :8931
#   2. build an "old" v0.4.0 binary and a "new" v0.5.0 release binary
#   3. run `update --yes` from a bin dir; verify:
#      - happy path: binary replaced, old kept, version now 0.5.0
#      - checksum reject: tampered checksums.txt -> refuses, binary untouched
#      - already up-to-date: running 0.5.0 against 0.5.0 feed -> no-op
#      - --check: only reports, does not touch the binary
set -u
cd "$(dirname "$0")/.."   # repo root
export PATH=/home/z/my-project/.toolchain/go/bin:$PATH
PORT=${PORT:-8931}
WORK=$(mktemp -d)
FAIL=0
ok()   { echo "PASS: $1"; }
bad()  { echo "FAIL: $1"; FAIL=1; }
# setbin SRC: place a fixture binary. unlink-then-copy, never a bare
# cp: some hosts run a file watcher that briefly holds every freshly
# copied executable open, making a second cp over it fail with
# "Text file busy". A fresh inode sidesteps it entirely.
setbin() { rm -f "$BIN/eisencode"; cp "$1" "$BIN/eisencode"; }
cleanup() { [ -n "${SRV:-}" ] && kill "$SRV" 2>/dev/null; rm -rf "$WORK"; }
trap cleanup EXIT

# ── build old (running) and new (release) binaries ──
go build -ldflags "-X main.version=0.4.0" -o "$WORK/old-bin" . || { bad "old build"; exit 1; }
go build -ldflags "-X main.version=0.5.0" -o "$WORK/new-bin" . || { bad "new build"; exit 1; }

# ── fake release feed dir ──
FEED="$WORK/feed"; BIN="$WORK/bin"; mkdir -p "$FEED" "$BIN"
cp "$WORK/new-bin" "$FEED/eisencode-linux-amd64"
( cd "$FEED" && sha256sum eisencode-linux-amd64 > checksums.txt )
cat > "$FEED/latest" <<'EOF'
{"tag_name":"v0.5.0","assets":[
 {"name":"eisencode-linux-amd64","browser_download_url":"http://127.0.0.1:8931/eisencode-linux-amd64"},
 {"name":"checksums.txt","browser_download_url":"http://127.0.0.1:8931/checksums.txt"}
]}
EOF

# ── serve it ──
(cd "$FEED" && exec python3 -m http.server $PORT --bind 127.0.0.1 >/dev/null 2>&1) &
SRV=$!
for i in 1 2 3 4 5; do ss -tln 2>/dev/null | grep -q "127.0.0.1:$PORT " && break; sleep 0.4; done
sleep 1

# ── 1. happy path ──
setbin "$WORK/old-bin"
OUT=$(EISENCODE_UPDATE_BASE="http://127.0.0.1:$PORT" "$BIN/eisencode" update --yes 2>&1)
V=$("$BIN/eisencode" version)
[ "$V" = "eisencode 0.5.0 (linux/amd64)" ] && ok "happy path: replaced -> $V" || bad "happy path: got '$V'"
echo "$OUT" | grep -q "checksum verified" && ok "checksum verified line" || bad "no checksum-verified line"
[ -f "$BIN/eisencode.old-0.4.0" ] && ok "rollback copy kept" || bad "rollback copy missing"

# ── 2. tampered checksum -> refuse ──
setbin "$WORK/old-bin"
echo "0000000000000000000000000000000000000000000000000000000000000000  eisencode-linux-amd64" > "$FEED/checksums.txt"
OUT=$(EISENCODE_UPDATE_BASE="http://127.0.0.1:$PORT" "$BIN/eisencode" update --yes 2>&1)
RC=$?
V=$("$BIN/eisencode" version)
[ "$RC" -ne 0 ] && ok "tampered: nonzero exit" || bad "tampered: exit 0"
[ "$V" = "eisencode 0.4.0 (linux/amd64)" ] && ok "tampered: binary untouched" || bad "tampered: binary changed!"
echo "$OUT" | grep -q "checksum mismatch" && ok "tampered: mismatch message" || bad "tampered: no mismatch message"

# restore good checksums
( cd "$FEED" && sha256sum eisencode-linux-amd64 > checksums.txt )

# ── 3. already up to date ──
setbin "$WORK/new-bin"
OUT=$(EISENCODE_UPDATE_BASE="http://127.0.0.1:$PORT" "$BIN/eisencode" update --yes 2>&1)
echo "$OUT" | grep -q "already up to date" && ok "up-to-date no-op" || bad "up-to-date path"

# ── 4. --check only reports ──
setbin "$WORK/old-bin"
OUT=$(EISENCODE_UPDATE_BASE="http://127.0.0.1:$PORT" "$BIN/eisencode" update --check 2>&1)
V=$("$BIN/eisencode" version)
echo "$OUT" | grep -q "update available" && ok "--check reports" || bad "--check silent"
[ "$V" = "eisencode 0.4.0 (linux/amd64)" ] && ok "--check did not touch binary" || bad "--check replaced binary!"

echo "────────────────"
[ "$FAIL" -eq 0 ] && echo "ALL TESTS PASSED" || echo "SOME TESTS FAILED"
exit $FAIL
