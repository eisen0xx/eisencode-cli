# eisencode (npm)

The official CLI for **eisencode** — the API wall. One OpenAI-style
endpoint, your key. https://eisencode.tech

```bash
npm i -g eisencode
eisencode login          # prompts for your key
eisencode run "hello"
eisencode chat
eisencode doctor         # one-command setup check
```

This package installs the prebuilt platform binary (linux / macOS / windows,
x64 / arm64) from the matching GitHub release and verifies its sha256 against
the release's `checksums.txt` before putting it on your PATH. Set
`EISENCODE_SKIP_DOWNLOAD=1` to skip the download (offline CI).

Updating: `npm update -g eisencode` installs the new release, and
`eisencode update` self-updates in place (checksum-verified, atomic, with a
rollback copy).

Full docs: https://eisencode.tech/cli and
https://github.com/eisen0xx/eisencode-cli
