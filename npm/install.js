#!/usr/bin/env node
// postinstall: fetch + verify the platform binary. Never breaks the
// surrounding npm install — failures print how to retry and exit 0.
// If npm's install-scripts policy blocked this script, the launcher
// downloads the binary on first run instead.
const { ensureBinary, installed, supported, VERSION } = require("./lib/binary");

if (process.env.EISENCODE_SKIP_DOWNLOAD === "1") {
  console.log("eisencode: EISENCODE_SKIP_DOWNLOAD=1 — skipping binary download");
  process.exit(0);
}
if (installed()) {
  console.log(`eisencode: binary already present (v${VERSION})`);
  process.exit(0);
}
if (!supported()) {
  console.error(`eisencode: no binary for ${process.platform}-${process.arch} — the CLI was not installed`);
  process.exit(0);
}

ensureBinary()
  .then((p) => console.log(`eisencode: checksum verified -> ${p}`))
  .catch((e) => {
    console.error(`eisencode: ${e.message}`);
    console.error("eisencode: binary not installed — the first `eisencode` run retries the download");
    process.exit(0);
  });
