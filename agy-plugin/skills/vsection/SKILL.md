---
name: vsection
description: Spawn 100% reproducible, zero-Nix, rootless, disposable Linux FHS workspaces with Vsection (`system.conf` app-list dev environments, `--worktree` git isolation, or zero-config throwaway app/repo testing) while keeping host MCP access intact.
---

# Vsection

`vsection` (pure Blood `0.0.24`, installed at `~/.local/bin/vsection`, zero Nix required) resolves simple app lists directly from `cache.nixos.org` with Ed25519 signature verification (`pkg/store`), unpacks NARs into `<cache_dir>/store`, and launches unprivileged Linux namespace sessions (`user`, `mnt`, `uts`, `pid`, optional `net`) backed by kernel `overlayfs`.

- **Host agent + host MCPs stay on the host:** Every active session exposes a normal user-owned directory `<session>/work` (`vsection path [SESSION]`). Open, read, and edit files there directly with host tools and MCPs — zero UID mismatch.
- **Root access inside a clean `/`:** Inside `vsection exec` / `enter`, you run as `uid 0` (`root`) over an ephemeral overlayfs. Writes to `/etc`, `/usr`, `/var`, `/tmp`, `/root`, and `/work` never touch the host.
- **Zero-Nix reproducible app lists:** `system.conf` lists `apps = [...]` with friendly aliases and `@version` tags (`node@22`, `python@3.12`, `clang@21`, `rust`); `system.lock` pins exact `cache.nixos.org-1` Ed25519-signed NARs.
- **Complete wipe + surviving caches:** `vsection down` (or `vsection run` exit) atomically kills all guest PIDs via the PID-1 anchor and wipes the entire session directory (`O_NOFOLLOW`-safe). Only declared `[[cache]]` directories persist until their TTL expires.

## Choose the Right Workflow

### 1. Zero-config throwaway app/repo testing ("check out this app and test it")

```sh
# One-shot test a GitHub repo (clones into disposable /work, wipes 100% on exit)
vsection run --with node,pnpm --clone https://github.com/owner/repo -- sh -c 'pnpm install && pnpm test'

# Test a local folder without modifying the original on host, offline
vsection run --copy ./untrusted-app --no-net --with python -- python3 main.py

# Test a Wayland GUI app on Hyprland (passes host Wayland socket + /dev/dri)
vsection run --with glxinfo --gui -- sh -c 'echo "$WAYLAND_DISPLAY"'
```

### 2. Per-project dev workspace (`system.conf` + `system.lock`)

```sh
# 1. Scaffold a zero-Nix system.conf (+ system.lock)
vsection init --name myproj --apps git,ripgrep,jq,node@22

# 2. Add/remove/search/update apps
vsection search rust
vsection add rust
vsection remove jq
vsection update

# 3. Start a session and capture its host-visible working directory
WORK=$(vsection up --name myproj-dev --print-path)

# 4. Edit files on the host in "$WORK" and run commands inside the sandbox:
vsection exec myproj-dev -- sh -c 'id -u && ls -la /work'
vsection exec myproj-dev --cwd /work -- cargo test

# 5. Tear down completely when finished (configured [[cache]] dirs survive!)
vsection down myproj-dev
```

### 3. Git worktree isolation (`--worktree`)

```sh
vsection up --name feat-dev --worktree /path/to/repo --branch feat/my-change
vsection exec feat-dev -- cargo test
vsection down feat-dev
```

(Use `--copy` instead of `--worktree` for untrusted code, since `--worktree` bind-mounts `<repo>/.git` read-write.)

## CLI Reference

| Command | Purpose |
|---|---|
| `vsection init [--name NAME] [--template T] [--apps a,b] [--channel C] [--no-lock] [PATH]` | Scaffold zero-Nix `system.conf` (+ `system.lock`) |
| `vsection add [-c FILE] <APP...>` | Add apps to `system.conf` and update `system.lock` |
| `vsection remove [-c FILE] <APP...>` *(alias: `rm`)* | Remove apps from `system.conf` and update `system.lock` |
| `vsection search [--json] [QUERY]` | Search curated app catalog |
| `vsection update [-c FILE]` | Refresh `system.lock` from Hydra + `cache.nixos.org` |
| `vsection lock [-c FILE]` | Sync `system.lock` from `system.conf` |
| `vsection build [-c FILE] [--frozen]` | Build/cache FHS rootfs (`--frozen` fails on stale/missing lock) |
| `vsection up [-c FILE] [--name NAME] [--with P] [--clone URL] [--copy PATH] [--worktree REPO [--branch BR]] [--frozen] [--no-net] [--network MODE] [--allow-host H] [--gui] [--user SPEC] [--mode ns\|nspawn\|vm] [--keep-on-fail] [--print-path]` | Spawn disposable session and print name + `work/` path |
| `vsection enter [SESSION] [--user SPEC]` *(aliases: `login`, `shell`)* | Interactive login shell inside session |
| `vsection exec [SESSION] [--cwd DIR] [--user SPEC] [--] <CMD...>` | Run command inside session and propagate exact exit code |
| `vsection path [SESSION]` | Print absolute host path to `<session>/work` |
| `vsection diff [SESSION] [--work\|--upper\|--all] [--json]` | Safely inspect `work/` / `upper/` without following symlinks |
| `vsection export [SESSION] <SRC> <DEST> [--upper] [--force]` | Safely copy file/dir out (`O_NOFOLLOW`) |
| `vsection ls [--json]` *(alias: `status`)* | List live and stale sessions |
| `vsection down [SESSION \| --all]` *(aliases: `destroy`)* | Stop anchor, kill all guest PIDs, wipe 100% of session dir |
| `vsection snapshot [create\|ls\|rm] [SESSION] <NAME>` | Create/list/remove CoW snapshots |
| `vsection reset [SESSION] <NAME>` | Roll back session to snapshot |
| `vsection run [-c FILE] [--with P] [--clone URL] [--copy PATH] [--worktree REPO [--branch BR]] [--frozen] [--no-net] [--gui] [-- <CMD...>]` | One-shot `up` → `enter`/`exec` → guaranteed `down` on exit |
| `vsection cache ls [--json] \| prune [--dry-run] \| rm <SCOPE/NAME> \| clear --yes` | Manage persistent caches and rootfs entries |
| `vsection mcp [--stdio]` | Native Pure-Blood MCP server (**16 tools**) |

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
