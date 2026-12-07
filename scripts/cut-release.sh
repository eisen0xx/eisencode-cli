#!/usr/bin/env bash
# cut-release.sh — create a GitHub release with tag $1 and upload every
# dist/eisencode-* artifact + checksums.txt.
set -euo pipefail
cd "$(dirname "$0")/.."   # repo root
TAG="${1:?usage: cut-release.sh <tag>}"

# the npm wrapper downloads the release matching its package version —
# refuse to cut a tag the wrapper has not been bumped for
NPMV="$(python3 -c "import json;print(json.load(open('npm/package.json'))['version'])" 2>/dev/null || echo "")"
[ "$NPMV" = "${TAG#v}" ] || { echo "error: npm/package.json is \"${NPMV:-missing}\" but tag is $TAG — bump npm/package.json first"; exit 1; }
# the token, from wherever it lives — never echoed to the terminal:
# 1. a token file, 2. the gh cli, 3. the git credential store
GH="$(cat /home/z/my-project/.secrets/github.token 2>/dev/null || gh auth token 2>/dev/null || printf "protocol=https\nhost=github.com\n" | git credential fill | sed -n "s/^password=//p")"
[ -n "$GH" ] || { echo "error: no github token found"; exit 1; }
REPO="eisen0xx/eisencode-cli"
API="https://api.github.com/repos/$REPO"

NOTES="## eisencode $TAG

### eisencode.tech is the canonical base

The default base url is now **https://eisencode.tech/api/v1**. Configs saved
with the legacy eisencode.waivy.dev base are migrated silently on first run
(an EISENCODE_BASE_URL override always wins and is never rewritten).

### eisencode doctor — one-command setup check

\`\`\`bash
eisencode doctor
\`\`\`

Checks the api base, connectivity (with latency), the saved key, whether
the default model is in the live catalog, and the update channel. Exit 0
only when everything is healthy — run it before reporting a bug.

### Accessibility

NO_COLOR (no-color.org), EISENCODE_NO_COLOR, TERM=dumb, --no-color and
non-terminal output all blank every ANSI escape, wordmark included.

### Installer is install-or-update

\`\`\`bash
curl -fsSL https://eisencode.tech/install.sh | bash
\`\`\`

Already installed? It runs the binary's own verified self-update (v0.5.0+)
or performs a checksum-verified replace (pre-v0.5.0). Fresh installs verify
the sha256 against the release's checksums.txt — the PowerShell installer
gained the same verification."

# 1. create the release (target commitish = current main)
curl -sf -X POST "$API/releases" \
  -H "Authorization: Bearer $GH" \
  -H "Content-Type: application/json" \
  -d "$(python3 -c "
import json, sys
print(json.dumps({'tag_name': '$TAG', 'target_commitish': 'main', 'name': '$TAG', 'body': sys.stdin.read()}))
" <<<"$NOTES")" > /tmp/release.json || { cat /tmp/release.json; exit 1; }
ID=$(python3 -c "import json; print(json.load(open('/tmp/release.json'))['id'])")
echo "release $TAG created (id $ID)"

# 2. upload every artifact
for f in dist/eisencode-darwin-amd64 dist/eisencode-darwin-arm64 \
         dist/eisencode-linux-amd64 dist/eisencode-linux-arm64 \
         dist/eisencode-windows-amd64.exe dist/eisencode-windows-arm64.exe \
         dist/checksums.txt; do
  name=$(basename "$f")
  echo "  uploading $name"
  curl -sf -X POST "https://uploads.github.com/repos/$REPO/releases/$ID/assets?name=$name" \
    -H "Authorization: Bearer $GH" \
    -H "Content-Type: application/octet-stream" \
    --data-binary "@$f" > /dev/null
done
echo "done → https://github.com/$REPO/releases/tag/$TAG"
