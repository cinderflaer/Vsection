# Venesection

Reproducible, rootless, disposable Linux FHS workspaces written in pure Blood (`0.0.23`).

Venesection builds a pinned Nix FHS rootfs and launches an unprivileged Linux namespace session (`user`, `mnt`, `uts`, `pid`, and optional `net`) backed by kernel `overlayfs`. Inside the guest you run as `uid 0` (`root`); on the host, `<session>/work/` is a normal user-owned directory that host editors, agents, and tools can open directly. On `down` (or `run` exit), the anchor terminates, all guest processes are reaped, and the session directory is wiped via `lstat`-safe traversal while configured `[[cache]]` directories persist according to their TTLs.

## Architecture

Zero `.c` or `.h` files; all Linux syscalls live in `pkg/linux_ns` via Blood `extern service` against glibc (`c_sources: []`):

- `pkg/conf` (`caps: []`) — `system.conf` TOML parsing, strict path/identifier validation, BLAKE3 `env_id`, and comment-preserving lock updates via `pkg/toml`.
- `pkg/nixgen` (`caps: []`) — deterministic `flake.nix` + pinned `flake.lock` generator for the `linux-fhs` rootfs closure.
- `pkg/state` (`caps: []`) — XDG layout resolution, session/cache/GC-root JSON codecs, TTL merge/expiry math, and `/proc/<pid>/stat` start-tick parsing.
- `pkg/linux_ns` (`ffi`, `c_sources: []`) — namespace anchor (`unshare`, `uid_map`/`gid_map`, `overlayfs`, `pivot_root`, control socket), `setns` join/exec, PID-reuse verification, and `lstat`-based symlink-safe wipe.
- `venesection` — CLI binary (`venesection.main`).

## Requirements

- Linux (`x86_64-linux`) with unprivileged user namespaces and userns `overlayfs` support
- Nix with `flakes` and `nix-command` enabled
- Blood `0.0.23` (provided by `flake.nix`)

## Build & Test

```sh
nix develop -c sh -c '
  blood check &&
  blood lint &&
  blood build venesection.main --release -o target/venesection &&
  VENESECTION_BIN="$PWD/target/venesection" blood test
'
```

## Quick Start

### Project workspace (`system.conf`)

```sh
# Create a pinned system.conf (auto-detects host nixpkgs pin from /etc/nixos/flake.lock)
./target/venesection init --name demo --packages git,ripgrep,jq

# Re-lock [nix] and [[flake]] pins inline without stripping comments
./target/venesection lock

# Build and cache the reproducible FHS rootfs
./target/venesection build

# Start a disposable session and print its host work/ path
./target/venesection up
./target/venesection path

# Run commands or open an interactive root shell inside the session
./target/venesection exec -- sh -c 'id && ls -la /work'
./target/venesection enter

# Tear down session, reap all guest processes, and wipe work/ + overlay
./target/venesection down
```

### Zero-config throwaway run

When `-c` is omitted and no `./system.conf` exists, `up` and `run` load `~/.config/venesection/default.conf` if present or synthesize a scratch profile pinned to host `nixpkgs`:

```sh
./target/venesection run --with jq --no-net -- sh -c 'id -u && jq -n 1+1'
./target/venesection run --clone https://github.com/owner/repo -- bash
./target/venesection run --copy ./local-dir --gui -- bash
```

## CLI Reference

| Command | Description |
|---|---|
| `init [--name NAME] [--packages a,b] [PATH]` | Scaffold a pinned `system.conf` |
| `lock [-c FILE]` | Pin `[nix]` and `[[flake]]` `rev` + `nar_hash` inline |
| `build [-c FILE]` | Validate `system.conf` and build/cache the FHS rootfs |
| `up [-c FILE] [--name NAME] [--with P] [--clone URL] [--copy PATH] [--no-net] [--gui] [--keep-on-fail] [--print-path]` | Spawn a disposable session |
| `enter [SESSION]` *(aliases: `login`, `shell`)* | Interactive root login shell in the session |
| `exec [SESSION] [--cwd DIR] [--] <CMD...>` | Execute a command inside the session |
| `path [SESSION]` | Print the absolute host path to `<session>/work` |
| `ls [--json]` *(alias: `status`)* | List active and stale sessions |
| `down [SESSION \| --all]` *(aliases: `destroy`, `rm`)* | Stop session and wipe `work/` and overlay |
| `run [-c FILE] [--with P] [--clone URL] [--copy PATH] [--no-net] [--gui] [-- <CMD...>]` | One-shot `up` → `enter`/`exec` → guaranteed `down` |
| `cache ls [--json]` | List persistent caches and build GC roots |
| `cache prune [--dry-run]` | Delete expired caches and GC roots (skips active sessions) |
| `cache rm <SCOPE/NAME>` | Remove one persistent cache |
| `cache clear --yes` | Remove all non-active persistent caches |

## `system.conf` Format

```toml
[system]
name = "demo"
hostname = "demo"
shell = "/bin/bash"
workdir = "/work"
network = true
gui = false
base = "linux-fhs"

[nix]
nixpkgs = "github:NixOS/nixpkgs/nixos-unstable"
rev = "0123456789abcdef0123456789abcdef01234567"
nar_hash = "sha256-..."

[env]
LANG = "C.UTF-8"

[packages]
devtools = ["git", "ripgrep", "jq"]

[setup]
on_create = []

# Optional pinned external flake package
# [[flake]]
# name = "mytool"
# url = "github:owner/repo"
# attr = "packages.x86_64-linux.default"
# rev = "0123456789abcdef0123456789abcdef01234567"
# nar_hash = "sha256-..."
# follows_nixpkgs = true

# Optional persistent cache surviving `down`
# [[cache]]
# name = "cargo"
# target = "/root/.cargo"
# ttl = "14d"           # positive Ns/Nm/Nh/Nd/Nw or "forever"
# scope = "shared"      # "shared" or "project" (default: "project")

# Optional explicit host bind mount
# [[mount]]
# host = "~/.gitconfig"
# target = "/root/.gitconfig"
# mode = "ro"           # "ro" (default) or "rw"
# optional = false
```

## State & Cache Paths

- State directory: `$VENESECTION_STATE_DIR` or `${XDG_STATE_HOME:-~/.local/state}/venesection`
- Cache directory: `$VENESECTION_CACHE_DIR` or `${XDG_CACHE_HOME:-~/.cache}/venesection`

## Self-Hosting & Antigravity Plugin

- **`system.conf`:** This repository ships its own pinned `system.conf` (Blood `0.0.23` SHA-256-verified in a 30-day shared `blood` cache + Clang 21 + `lld` + `git`/`rg`/`fd`/`jq`). Run `venesection up --copy .` and `venesection exec --cwd /work/venesection -- blood test` to test changes inside a clean Venesection sandbox.
- **Antigravity plugin (`agy-plugin/`):** Ready-to-install Antigravity plugin bundle (`plugin.json`, `skills/venesection/SKILL.md`, `rules/AGENTS.md`, `assets/logo.svg`). Copy `agy-plugin/` to `~/.gemini/config/plugins/venesection/`.

## Roadmap & License

- See [ROADMAP.md](ROADMAP.md) for planned milestones.
- Licensed under the [MIT License](LICENSE).
