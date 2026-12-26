---
name: venesection
description: Spawn 100% reproducible, rootless, disposable Linux FHS workspaces with Venesection (`system.conf` dev environments or zero-config throwaway app/repo testing) so agents keep the host clean while retaining host MCP access and configurable persistent caches.
---

# Venesection

`venesection` (pure Blood `0.0.23`, installed at `~/.local/bin/venesection`, repo `/mnt/bigdrive/Projects/venesection`) builds pinned Nix Linux FHS rootfs closures and launches unprivileged Linux namespace sessions (`user`, `mnt`, `uts`, `pid`, optional `net`) backed by kernel `overlayfs`.

- **Host agent + host MCPs stay on the host:** Every active session exposes a normal user-owned directory `<session>/work` (`venesection path [SESSION]`). Open, read, and edit files there directly with host tools and MCPs — zero UID mismatch.
- **Root access inside a clean `/`:** Inside `venesection exec` / `enter`, you run as `uid 0` (`root`) over an ephemeral overlayfs. Writes to `/etc`, `/usr`, `/var`, `/tmp`, `/root`, and `/work` never touch the host.
- **100% reproducible:** One pinned `system.conf` yields the exact same `env_id` and `/nix/store` rootfs closure every time; warm reuse hits the GC root in ~1ms with zero Nix evaluation.
- **Complete wipe + surviving caches:** `venesection down` (or `venesection run` exit) atomically kills all guest PIDs via the PID-1 anchor and wipes the entire session directory (`lstat`-safe, never follows symlinks into host paths). Only explicitly declared `[[cache]]` directories persist in Venesection's managed cache store until their TTL expires.

## Choose the Right Workflow

### 1. Zero-config throwaway app/repo testing ("check out this app and test it")

No `system.conf` required. Outside a directory containing `system.conf`, `run` and `up` load `~/.config/venesection/default.conf` if present or synthesize a minimal scratch profile pinned to the host's `nixpkgs` (`/etc/nixos/flake.lock`, `<1ms` lookup).

```sh
# One-shot test a GitHub repo (clones into disposable /work, nukes 100% on exit)
venesection run --with nodejs_22,pnpm --clone https://github.com/owner/repo -- sh -c 'pnpm install && pnpm test'

# Test a local folder without modifying the original on host, offline
venesection run --copy ./untrusted-app --no-net --with python3 -- python3 main.py

# Test a web server (network = true shares host localhost automatically)
venesection run --with python3 -- python3 -m http.server 8080

# Test a Wayland GUI app on Hyprland (passes host Wayland socket + /dev/dri)
venesection run --with glxinfo --gui -- sh -c 'echo "$WAYLAND_DISPLAY"'
```

### 2. Per-project reproducible dev workspace (`system.conf`)

Use `up` → edit in `work/` + `exec` → `down` whenever an agent needs a live workspace across multiple edits and commands:

```sh
# 1. Scaffold a pinned system.conf (auto-pins host nixpkgs rev + nar_hash)
venesection init --name myproj --packages git,ripgrep,jq

# 2. Start a session and capture its host-visible working directory
WORK=$(venesection up --name myproj-dev --print-path)

# 3. Edit files directly on the host in "$WORK" (all host MCPs work natively)
#    and execute builds/tests/root ops inside the sandbox:
venesection exec myproj-dev -- sh -c 'id -u && ls -la /work'
venesection exec myproj-dev --cwd /work -- cargo test

# 4. Optional interactive root login shell for the user
venesection enter myproj-dev

# 5. Tear down completely when finished (configured [[cache]] dirs survive!)
venesection down myproj-dev
```

## CLI Reference

| Command | Purpose |
|---|---|
| `venesection init [--name NAME] [--packages a,b] [PATH]` | Scaffold a pinned `system.conf` from host `nixpkgs` |
| `venesection lock [-c FILE]` | Resolve/update `[nix]` and `[[flake]]` `rev` + `nar_hash` inline (preserves comments) |
| `venesection build [-c FILE]` | Validate `system.conf` and build/cache the FHS rootfs (`env_id` + store path) |
| `venesection up [-c FILE] [--name NAME] [--with P] [--clone URL] [--copy PATH] [--no-net] [--gui] [--keep-on-fail] [--print-path]` | Spawn disposable session and print name + `work/` path |
| `venesection enter [SESSION]` *(aliases: `login`, `shell`)* | Interactive `root@<hostname>` shell inside session |
| `venesection exec [SESSION] [--cwd DIR] [--] <CMD...>` | Run command inside session and propagate exact exit code (`128 + sig` on signal) |
| `venesection path [SESSION]` | Print absolute host path to `<session>/work` |
| `venesection ls [--json]` *(alias: `status`)* | List live and stale sessions |
| `venesection down [SESSION \| --all]` *(aliases: `destroy`, `rm`)* | Stop anchor, kill all guest PIDs, wipe 100% of session dir |
| `venesection run [-c FILE] [--with P] [--clone URL] [--copy PATH] [--no-net] [--gui] [-- <CMD...>]` | One-shot `up` → `enter`/`exec` → guaranteed `down` on exit |
| `venesection cache ls [--json]` | List persistent caches and Nix build GC roots with TTL/expiry |
| `venesection cache prune [--dry-run]` | Delete expired caches & GC roots (spares caches of active sessions) |
| `venesection cache rm <SCOPE/NAME>` | Delete a single cache (`shared/<name>` or `project/<proj>/<name>`) |
| `venesection cache clear --yes` | Delete all non-active persistent caches |

Session auto-selection: omitting `[SESSION]` automatically selects the sole live session (or the one matching `./system.conf`'s `system.name`).

## Authoring `system.conf`

`system.conf` is valid TOML. `build`, `up`, and `run` refuse unpinned configs until `[nix].rev` (40 lowercase hex) and `[nix].nar_hash` (`sha256-...`) are present (run `venesection lock` to populate them).

```toml
[system]
name = "myproj"               # [a-zA-Z0-9._-]{1,64}, cannot start with '.'
hostname = "myproj"           # defaults to name (written to upper/etc at runtime)
shell = "/bin/bash"           # defaults to "/bin/bash"
workdir = "/work"             # absolute guest path, default "/work"
network = true                # true = shared host netns + /etc/resolv.conf; false = CLONE_NEWNET
gui = false                   # true = pass host Wayland socket + /dev/dri
base = "linux-fhs"            # default clean Linux FHS base

[nix]
nixpkgs = "github:NixOS/nixpkgs/nixos-unstable"
rev = "<40-lowercase-hex>"
nar_hash = "sha256-..."

[env]
LANG = "C.UTF-8"

[packages]
devtools = ["git", "ripgrep", "fd", "jq", "curl"]

# Optional pinned external flake packages (name must match [a-zA-Z_][a-zA-Z0-9_-]{0,63}, non-keyword)
# [[flake]]
# name = "mytool"
# url = "github:owner/repo"
# attr = "packages.x86_64-linux.default"
# rev = "<40-lowercase-hex>"
# nar_hash = "sha256-..."
# follows_nixpkgs = true

[setup]
# Commands run once inside the fresh guest on `up` (non-zero rolls back & wipes unless --keep-on-fail)
on_create = []

# Persistent caches that survive `down` (ttl must be positive Ns/Nm/Nh/Nd/Nw or "forever")
[[cache]]
name = "cargo"
target = "/root/.cargo"
ttl = "14d"
scope = "shared"              # "shared" (longest TTL wins across projects) or "project"

# Optional explicit host bind mounts (dirs, regular files, or Unix sockets)
# [[mount]]
# host = "~/.gitconfig"
# target = "/root/.gitconfig"
# mode = "ro"                 # "ro" (strictly enforced via mountinfo flags) or "rw"
# optional = false            # false fails `up` fast if host path is missing
```

### Common Persistent Cache Recipes

- **Blood:** `name = "blood"`, `target = "/root/.cache/blood"`, `ttl = "30d"`, `scope = "shared"`
- **Cargo/Rust:** `name = "cargo"`, `target = "/root/.cargo"`, `ttl = "14d"`, `scope = "shared"`
- **Go modules:** `name = "gomod"`, `target = "/root/go/pkg/mod"`, `ttl = "14d"`, `scope = "shared"`
- **Python (`uv`/`pip`):** `name = "pip"`, `target = "/root/.cache/pip"`, `ttl = "7d"`, `scope = "shared"`
- **Node (`pnpm`/`npm`):** `name = "pnpm"`, `target = "/root/.local/share/pnpm/store"`, `ttl = "14d"`, `scope = "shared"`

## Fast-Path & Safety Notes

- **Shared rootfs speed:** `env_id` hashes only `(base, nix.rev, nix.nar_hash, sorted devtools, sorted flakes)`. Projects sharing those inputs reuse the exact same `/nix/store` GC root in ~1ms while still getting isolated per-session `/etc/{hosts,passwd,profile}` in `upper/etc/`.
- **Reserved mount targets:** `workdir`, `cache.target`, and `mount.target` cannot target `/`, `/proc`, `/dev`, `/sys`, `/nix`, `/nix/store`, `/tmp`, `/run` (or subpaths under `/proc/`, `/dev/`, `/sys/`, `/nix/store/`). Subpaths under `/tmp/*` and `/run/*` are allowed and mounted after `tmpfs`.
- **Host isolation:** Host secrets in environment variables are stripped (`HOME=/root`, `USER=root`, sanitized `PATH`, `TERM`, plus `[env]`). If a guest process is killed or host reboots, `venesection ls` marks stale sessions and `venesection down` cleans them up safely without touching unrelated PIDs.
- **State & cache env overrides:** `VENESECTION_STATE_DIR` (default `~/.local/state/venesection`) and `VENESECTION_CACHE_DIR` (default `~/.cache/venesection`) isolate test runs completely from your real sessions and caches.
