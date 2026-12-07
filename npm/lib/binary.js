// shared binary resolver + verified downloader for the eisencode npm
// package. Used by postinstall (install.js) and the lazy first-run
// download in bin/eisencode.js.
const { createHash } = require("crypto");
const { chmodSync, existsSync, mkdirSync, writeFileSync } = require("fs");
const { join } = require("path");

const VERSION = require("../package.json").version;
const REPO = "eisen0xx/eisencode-cli";

const osName = process.platform === "win32" ? "windows" : process.platform;
// node reports x64; the release assets use Go's amd64
const archName = process.arch === "x64" ? "amd64" : process.arch;
const BIN =
  `eisencode-${osName}-${archName}` + (process.platform === "win32" ? ".exe" : "");
const VENDOR_DIR = join(__dirname, "..", "vendor");
const DEST = join(VENDOR_DIR, BIN);

function supported() {
  return (
    ["linux", "darwin", "win32"].includes(process.platform) &&
    ["x64", "arm64"].includes(process.arch)
  );
}

function installed() {
  return existsSync(DEST);
}

async function get(url) {
  const r = await fetch(url);
  if (!r.ok) throw new Error(`${url} -> HTTP ${r.status}`);
  return Buffer.from(await r.arrayBuffer());
}

// ensureBinary downloads the platform binary from the matching GitHub
// release and verifies its sha256 against the release's checksums.txt.
// Throws on any failure; never writes an unverified binary.
async function ensureBinary() {
  if (installed()) return DEST;
  if (!supported()) {
    throw new Error(`no binary for ${process.platform}-${process.arch}`);
  }
  mkdirSync(VENDOR_DIR, { recursive: true });
  const base = `https://github.com/${REPO}/releases/download/v${VERSION}`;
  const bin = await get(`${base}/${BIN}`);
  // every release ships checksums.txt; skipping verification is a
  // downgrade, so fail instead.
  const sums = (await get(`${base}/checksums.txt`)).toString("utf8");
  const line = sums.split("\n").find((l) => l.includes(BIN)) || "";
  const want = line.trim().split(/\s+/)[0];
  if (!want) throw new Error(`checksums.txt has no entry for ${BIN}`);
  const got = createHash("sha256").update(bin).digest("hex");
  if (got !== want) {
    throw new Error(`checksum mismatch for ${BIN}: want ${want} got ${got}`);
  }
  writeFileSync(DEST, bin);
  chmodSync(DEST, 0o755);
  return DEST;
}

module.exports = { BIN, DEST, VERSION, supported, installed, ensureBinary };
