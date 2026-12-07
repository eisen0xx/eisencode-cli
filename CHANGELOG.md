# Changelog
Release notes for the standalone eisencode CLI, newest first.

## v0.6.5 — direct cell base, ~1.3s faster
### Highlights
- **default base is now the direct cell endpoint**
  (`https://cell-deploy-production.up.railway.app/api/v1`): requests no
  longer ride the site's edge-proxy hop, saving ~1.3s per request (the
  gateway serves `/api/v1/*` natively now). Configs saved with the
  waivy.dev or eisencode.tech base migrate silently on first run; an
  `EISENCODE_BASE_URL` override always wins and is never rewritten.
- The gateway also routes model-less requests to the fastest engine
  (mimo) instead of the upstream default.

## v0.6.4 — doctor catalog match fix
### Highlights
- **`doctor` model row**: the catalog check was case-sensitive — the live
  gateway lists `e-1-flash` while the default model is `E-1-Flash`, so the
  row said "not in the catalog" even though requests worked. The check is
  now case-insensitive (`strings.EqualFold`).

## v0.6.3 — color follows stdout
### Highlights
- **color gating now checks stdout**: `isTTY()` looks at stdin, so
  `eisencode --help | head` still emitted ANSI codes. Piped output is
  plain again — `run | jq` and friends stay parseable.

## v0.6.2 — help header display fix
### Highlights
- **help header**: the same doubled-prefix the doctor row had — the
  banner printed `eisencodevv0.6.1` on release builds. Both sides are
  normalized now.

## v0.6.1 — doctor display fix
### Highlights
- **`doctor` update row**: release builds bake `v0.x.y` into the
  version string, so the row printed `vv0.6.0`; both sides are now
  normalized before display.

## v0.6.0 — canonical domain, doctor, accessibility
### Highlights
- **eisencode.tech is the canonical base**: the default base url is now
  `https://eisencode.tech/api/v1`. Configs saved with the legacy
  `eisencode.waivy.dev` base are migrated silently on first run (an
  `EISENCODE_BASE_URL` env override always wins and is never rewritten).
- **`eisencode doctor`**: one command that checks the api base,
  connectivity (with latency), the saved key, whether the default model
  is in the live catalog, and the update channel — exit 0 only when
  everything is healthy. Run it before reporting a bug.
- **Accessibility**: `NO_COLOR` (no-color.org), `EISENCODE_NO_COLOR`,
  `TERM=dumb`, `--no-color` and non-terminal output all blank every
  ANSI escape, wordmark included. `--no-color` is accepted after any
  command and never leaks into a prompt.
- **Installer is install-or-update**: re-running
  `curl -fsSL https://eisencode.tech/install.sh | bash` on a machine that
  already has eisencode runs the binary's own verified self-update
  (v0.5.0+) or performs a checksum-verified replace (pre-v0.5.0). Fresh
  installs now verify the sha256 against the release's `checksums.txt`
  too — the PowerShell installer gained the same verification.
- Completions include `doctor`; the help text no longer hardcodes the
  model count; the test suite survives hosts whose file watchers hold
  freshly-copied executables open (ETXTBSY) and no longer leaks its
  fixture http server.

## v0.5.3 — fallback fix
### Highlights
- **Redirect-parser fix**: the rate-limit fallback read the tag from a
  `/releases/download/` redirect, but GitHub's `releases/latest` actually
  redirects to `/releases/tag/<tag>` — so the fallback never fired in
  production. Both shapes are now accepted (verified live against GitHub).

## v0.5.2 — catalog refresh
### Highlights
- **Offline catalog updated to the live 12**: adds `seaglass-alpha`,
  `subq-savant-1.4` and `tinsel-alpha`; removes the retired `beam` and
  `longcat-2.5`. (`eisencode models` always showed the live list when
  logged in — this fixes the no-key/offline fallback and shell
  completions.)
- Shell completions (bash, zsh, fish, PowerShell) complete `update` and the
  current model ids.

## v0.5.1 — update survives GitHub rate limits
### Highlights
- **Rate-limit fallback**: `api.github.com` caps unauthenticated clients at
  60 requests/hour per IP, which a self-updater can exhaust exactly when it
  matters. On 403/429 the update flow now resolves the latest tag via the
  `releases/latest` redirect (CDN, not rate-limited) and downloads assets
  straight from the release CDN.
- **Release automation**: `scripts/cut-release.sh <tag>` builds and publishes
  a release with the full matrix + checksums.

## v0.5.0 — self-update
### Highlights
- **`eisencode update`**: downloads the latest GitHub release for your
  platform, verifies the sha256 against the release's `checksums.txt`, then
  atomically replaces the running binary (stage + rename — a crashed update
  can never leave a truncated binary).
- **Rollback**: the previous binary is kept as `eisencode.old-<version>`
  next to the new one; one `mv` undoes an update.
- **Safety rails**: refuses unverified installs (override with
  `EISENCODE_UPDATE_UNVERIFIED=1`), detects unwritable install dirs
  (`/usr/local/bin` without sudo) before touching anything.
- **Modes**: `update --check` reports without installing; `update --yes`
  skips the prompt; `update` alone asks.
- **Tests**: `scripts/test-update.sh` runs the whole flow against a local
  fixture feed — happy path, tampered-checksum rejection, up-to-date no-op,
  `--check` report-only.
- Bootstrap note: v0.4.0 and older don't have the command — run the
  installer one last time to reach v0.5.0+, then self-update takes over.

## v0.4.0 — Windows install fixed
### Highlights
- **Windows arm64**: the installer now ships an arm64 exe (and falls back to
  the amd64 build in emulation when a version has no arm64 asset).
- **Checksums**: every release carries `checksums.txt` (sha256 of each
  binary); both installers verify before installing.
- **Installer polish**: `EISENCODE_VERSION` pin, better error messages.

## v0.3.0 — provider hardening
### Highlights
- **Offline provider**: `EISENCODE_PROVIDER=offline` makes `models`, `run`
  and `chat` work with no network (echo provider) for demos and tests.
- **404 hint**: a failed completion now prints whether the model id exists in
  the catalog.
- **Live-tested**: login/models/run/usage verified against the live endpoint.

## v0.2.0 — sessions, search, keybinds
### Highlights
- **Isolated sessions** (`eis_<10 hex>`), importable into opencode.
- **Scoped search**: `--in eisen|opencode|all`, `--dir` for project scoping.
- **Keybinds + completion**: raw-mode line editor with configurable binds;
  shell completion for bash, zsh, fish, PowerShell.

## v0.1.0 — first release
### Highlights
- Standalone eisencode CLI: eisen provider, one OpenAI-style endpoint, own
  config/sessions, no opencode dependency.
- `login` / `key` / `models` / `run` / `chat` / `logo`.
