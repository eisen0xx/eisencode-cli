#!/usr/bin/env bash
# cut-release.sh — create a GitHub release with tag $1 and upload every
# dist/eisencode-* artifact + checksums.txt.
set -euo pipefail
cd "$(dirname "$0")/.."   # repo root
TAG="${1:?usage: cut-release.sh <tag>}"
GH=$(cat /home/z/my-project/.secrets/github.token)
REPO="eisen0xx/eisencode-cli"
API="https://api.github.com/repos/$REPO"

NOTES="## eisencode $TAG

### \`eisencode update\` — self-update is here

The CLI can now update itself:

\`\`\`bash
eisencode update --check   # only report if a newer release exists
eisencode update           # ask, then install
eisencode update --yes     # install without asking
\`\`\`

- downloads the latest release from GitHub for your platform
- verifies the sha256 against the release's \`checksums.txt\` — refuses to
  install unverified downloads (override: \`EISENCODE_UPDATE_UNVERIFIED=1\`)
- replaces the running binary **atomically** (stage + rename); the previous
  one is kept as \`eisencode.old-<version>\` for a one-step rollback
- detects unwritable install dirs (e.g. \`/usr/local/bin\` without sudo)
  before touching anything

Also: \`update\` added to shell completions, README command table, and a full
end-to-end test suite (\`scripts/test-update.sh\`)."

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
