# Changelog
Release notes for the standalone eisencode CLI, newest first.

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
