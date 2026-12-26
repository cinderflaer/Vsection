---
name: venesection
description: Spawn 100% reproducible, zero-Nix, rootless, disposable Linux FHS workspaces with Venesection (`system.conf` app-list dev environments, `--worktree` git isolation, or zero-config throwaway app/repo testing) while keeping host MCP access intact.
---

# Venesection

`venesection` (pure Blood `0.0.24`, installed at `~/.local/bin/venesection`, zero Nix required) resolves simple app lists directly from `cache.nixos.org` with Ed25519 signature verification (`pkg/store`), unpacks NARs into `<cache_dir>/store`, and launches unprivileged Linux namespace sessions (`user`, `mnt`, `uts`, `pid`, optional `net`) backed by kernel `overlayfs`.

- **Host agent + host MCPs stay on the host:** Every active session exposes a normal user-owned directory `<session>/work` (`venesection path [SESSION]`). Open, read, and edit files there directly with host tools and MCPs — zero UID mismatch.
- **Root access inside a clean `/`:** Inside `venesection exec` / `enter`, you run as `uid 0` (`root`) over an ephemeral overlayfs. Writes to `/etc`, `/usr`, `/var`, `/tmp`, `/root`, and `/work` never touch the host.
- **Zero-Nix reproducible app lists:** `system.conf` lists `apps = [...]` with friendly aliases and `@version` tags (`node@22`, `python@3.12`, `clang@21`, `rust`); `system.lock` pins exact `cache.nixos.org-1` Ed25519-signed NARs.
- **Complete wipe + surviving caches:** `venesection down` (or `venesection run` exit) atomically kills all guest PIDs via the PID-1 anchor and wipes the entire session directory (`O_NOFOLLOW`-safe). Only declared `[[cache]]` directories persist until their TTL expires.

## Choose the Right Workflow

### 1. Zero-config throwaway app/repo testing ("check out this app and test it")

```sh
# One-shot test a GitHub repo (clones into disposable /work, wipes 100% on exit)
venesection run --with node,pnpm --clone https://github.com/owner/repo -- sh -c 'pnpm install && pnpm test'

# Test a local folder without modifying the original on host, offline
venesection run --copy ./untrusted-app --no-net --with python -- python3 main.py

# Test a Wayland GUI app on Hyprland (passes host Wayland socket + /dev/dri)
venesection run --with glxinfo --gui -- sh -c 'echo "$WAYLAND_DISPLAY"'
```

### 2. Per-project dev workspace (`system.conf` + `system.lock`)

```sh
# 1. Scaffold a zero-Nix system.conf (+ system.lock)
venesection init --name myproj --apps git,ripgrep,jq,node@22

# 2. Add/remove/search/update apps
venesection search rust
venesection add rust
venesection remove jq
venesection update

# 3. Start a session and capture its host-visible working directory
WORK=$(venesection up --name myproj-dev --print-path)

# 4. Edit files on the host in "$WORK" and run commands inside the sandbox:
venesection exec myproj-dev -- sh -c 'id -u && ls -la /work'
venesection exec myproj-dev --cwd /work -- cargo test

# 5. Tear down completely when finished (configured [[cache]] dirs survive!)
venesection down myproj-dev
```

### 3. Git worktree isolation (`--worktree`)

```sh
venesection up --name feat-dev --worktree /path/to/repo --branch feat/my-change
venesection exec feat-dev -- cargo test
venesection down feat-dev
```

(Use `--copy` instead of `--worktree` for untrusted code, since `--worktree` bind-mounts `<repo>/.git` read-write.)

## CLI Reference

| Command | Purpose |
|---|---|
| `venesection init [--name NAME] [--template T] [--apps a,b] [--channel C] [--no-lock] [PATH]` | Scaffold zero-Nix `system.conf` (+ `system.lock`) |
| `venesection add [-c FILE] <APP...>` | Add apps to `system.conf` and update `system.lock` |
| `venesection remove [-c FILE] <APP...>` *(alias: `rm`)* | Remove apps from `system.conf` and update `system.lock` |
| `venesection search [--json] [QUERY]` | Search curated app catalog |
| `venesection update [-c FILE]` | Refresh `system.lock` from Hydra + `cache.nixos.org` |
| `venesection lock [-c FILE]` | Sync `system.lock` from `system.conf` |
| `venesection build [-c FILE] [--frozen]` | Build/cache FHS rootfs (`--frozen` fails on stale/missing lock) |
| `venesection up [-c FILE] [--name NAME] [--with P] [--clone URL] [--copy PATH] [--worktree REPO [--branch BR]] [--frozen] [--no-net] [--network MODE] [--allow-host H] [--gui] [--user SPEC] [--mode ns\|nspawn\|vm] [--keep-on-fail] [--print-path]` | Spawn disposable session and print name + `work/` path |
| `venesection enter [SESSION] [--user SPEC]` *(aliases: `login`, `shell`)* | Interactive login shell inside session |
| `venesection exec [SESSION] [--cwd DIR] [--user SPEC] [--] <CMD...>` | Run command inside session and propagate exact exit code |
| `venesection path [SESSION]` | Print absolute host path to `<session>/work` |
| `venesection diff [SESSION] [--work\|--upper\|--all] [--json]` | Safely inspect `work/` / `upper/` without following symlinks |
| `venesection export [SESSION] <SRC> <DEST> [--upper] [--force]` | Safely copy file/dir out (`O_NOFOLLOW`) |
| `venesection ls [--json]` *(alias: `status`)* | List live and stale sessions |
| `venesection down [SESSION \| --all]` *(aliases: `destroy`)* | Stop anchor, kill all guest PIDs, wipe 100% of session dir |
| `venesection snapshot [create\|ls\|rm] [SESSION] <NAME>` | Create/list/remove CoW snapshots |
| `venesection reset [SESSION] <NAME>` | Roll back session to snapshot |
| `venesection run [-c FILE] [--with P] [--clone URL] [--copy PATH] [--worktree REPO [--branch BR]] [--frozen] [--no-net] [--gui] [-- <CMD...>]` | One-shot `up` → `enter`/`exec` → guaranteed `down` on exit |
| `venesection cache ls [--json] \| prune [--dry-run] \| rm <SCOPE/NAME> \| clear --yes` | Manage persistent caches and rootfs entries |
| `venesection mcp [--stdio]` | Native Pure-Blood MCP server (**16 tools**) |

## Authoring `system.conf`

```toml
name = "myproj"               # [a-zA-Z0-9._-]{1,64}, cannot start with '.'
channel = "26.05"             # default "26.05"

apps = [
    "git",
    "ripgrep",
    "node@22",
    "python@3.12",
]

[env]
LANG = "C.UTF-8"

[setup]
on_create = []

[[cache]]
name = "pnpm-store"
target = "/root/.local/share/pnpm/store"
ttl = "14d"
scope = "shared"
```
