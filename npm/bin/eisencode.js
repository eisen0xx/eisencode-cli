#!/usr/bin/env node
// launch the platform binary; if it is missing (e.g. npm blocked the
// postinstall script), download + verify it on first run.
const { spawn } = require("child_process");
const { existsSync } = require("fs");
const { DEST, ensureBinary, supported } = require("../lib/binary");

(async () => {
  if (!existsSync(DEST)) {
    if (!supported()) {
      console.error(`eisencode: no binary for ${process.platform}-${process.arch}`);
      process.exit(1);
    }
    try {
      console.error("eisencode: platform binary missing — downloading (postinstall was skipped)...");
      await ensureBinary();
    } catch (e) {
      console.error(`eisencode: ${e.message}`);
      process.exit(1);
    }
  }
  const child = spawn(DEST, process.argv.slice(2), {
    stdio: "inherit",
    env: process.env,
  });
  child.on("error", (e) => {
    console.error("eisencode:", e.message);
    process.exit(1);
  });
  child.on("exit", (code, sig) => {
    if (sig) process.kill(process.pid, sig);
    else process.exit(code ?? 0);
  });
})();
