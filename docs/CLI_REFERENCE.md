# CLI Reference

## Top-Level Commands

| Command | Aliases | Description |
| :--- | :--- | :--- |
| `vsection init [--name NAME] [--template T] [--apps a,b] [--channel C] [--no-lock] [PATH]` | - | Scaffold a zero-Nix `system.conf` (default `./system.conf`) and generate `system.lock` (unless `--no-lock`). `-t`/`--template` supports `blood`, `rust`, `go`, `python`, `node`; `--list-templates` prints available templates |
| `vsection add [-c FILE] <APP...>` | - | Add apps (friendly aliases, `@version` tags, or raw package names) to `system.conf` and update `system.lock` |
| `vsection remove [-c FILE] <APP...>` | `rm` | Remove apps from `system.conf` and update `system.lock` |
| `vsection search [--json] [QUERY]` | - | Search the curated app catalog (`pkg/conf/apps.blood`) |
| `vsection outdated [-c FILE] [--json]` | - | Check locked apps in `system.lock` against current Hydra channel builds without modifying the lockfile |
| `vsection update [-c FILE]` | - | Refresh `system.lock` from Hydra + `cache.nixos.org` (verifying `cache.nixos.org-1` Ed25519 signatures) |
| `vsection lock [-c FILE]` | - | Sync `system.lock` from `system.conf` |
| `vsection build [-c FILE] [--frozen]` | - | Build or reuse the cached FHS rootfs (`env_id=...`, `rootfs=...`). `--frozen` fails if `system.lock` is missing or out of sync |
| `vsection up [OPTIONS]` | - | Spawn a disposable session, run `[setup].on_create`, and print session ID + host `work/` path |
| `vsection enter [SESSION] [--user SPEC]` | `login`, `shell` | Open an interactive login shell (`<shell> -l`) in `workdir` (defaults to session user or `root`) |
| `vsection exec [SESSION] [--cwd DIR] [--user SPEC] [-e KEY[=VAL]] [--env-file FILE] [--timeout DUR] [--] <CMD...>` | - | Execute `<CMD...>` inside the session and exit with its exact code (`128 + sig` on signal, `124` on timeout) |
| `vsection path [SESSION]` | - | Print the absolute host path to `<session>/work` |
| `vsection diff [SESSION] [--work \| --upper \| --all] [--json]` | - | Inspect files, directories, symlinks, and overlayfs whiteouts in `work/` (default), `upper/`, or both without following guest symlinks (works on live and stale sessions) |
| `vsection export [SESSION] <SRC_PATH> <DEST_PATH> [--upper] [--force]` | - | Copy a regular file or directory out of `work/` (default) or `upper/` (`--upper`) using `openat(..., O_NOFOLLOW)`. Rejects `..` traversal and symlinks in the source path; skips embedded symlinks/special files during directory export; requires `--force` to overwrite an existing destination |
| `vsection ls [--json]` | `status` | List active and stale sessions (ID, `mode`, `env_id`, status, PID, disk size, age, host `work/` path; JSON includes `mode` and `size_bytes`) |
| `vsection down [SESSION \| --all]` | `destroy` | Stop session anchor, reap all guest PIDs, and wipe 100% of `<session>` (`work/`, `upper/`, `snapshots/`); configured caches survive |
| `vsection snapshot [create] [SESSION] <NAME>` | - | Create a symlink-safe CoW snapshot (`btrfs-cow`, `xfs-cow`, or `copy`) of `work/` and `upper/` and record overlayfs whiteouts in `meta.json` |
| `vsection snapshot ls [SESSION] [--json]` | `list` | List snapshots for a session (name, backend, `work/` & `upper/` byte sizes, whiteout count, timestamp) |
| `vsection snapshot rm [SESSION] <NAME>` | `remove` | Remove a snapshot without affecting the running session |
| `vsection reset [SESSION] <NAME>` | - | Roll back a session to a snapshot (stops anchor to release `overlayfs`, restores `work/` and `upper/` via CoW copy, wipes `ovl_work/`, restarts anchor with persisted config/limits, and replays whiteouts inside the guest) |
| `vsection fork [SRC_SESSION] <NEW_NAME>` | - | Clone a live session's `work/`, `upper/`, and overlayfs whiteouts via CoW into an independent new session leaving the source untouched |
| `vsection stats [SESSION] [--json]` | - | Show live session disk usage (`work/`, `upper/`, `snapshots/`), cgroup v2 memory/PIDs/CPU stats, anchor `VmRSS`, and remaining TTL |
| `vsection doctor [--json] [--offline]` | - | Run live preflight checks (`userns`, `overlayfs`, `curl`, `git`, `xz`, `systemd-run`, `systemd-nspawn`, KVM/`virtiofsd`, Wayland/DRI, `cache.nixos.org`) with fix hints |
| `vsection completions <bash\|zsh\|fish>` | - | Print shell completion script for subcommands, flags, curated apps, and live sessions |
| `vsection run [OPTIONS] [-- <CMD...>]` | - | One-shot `up` → `enter` (or `exec <CMD...>`) → guaranteed `down` wipe on exit |
| `vsection cache ls [--json]` | - | List persistent caches and cached rootfs GC roots with disk size, `max_size` quota, TTL, age, and expiry status (JSON includes `size_bytes` and `max_size_bytes`) |
| `vsection cache prune [--dry-run]` | - | Reap idle TTL-expired sessions, delete expired caches/rootfs entries, and LRU-evict inactive caches exceeding `max_size`, sparing anything bound by an active session |
| `vsection cache rm <SCOPE/NAME>` | - | Delete one non-active cache (`shared/<name>` or `project/<proj>/<name>`) |
| `vsection cache clear --yes` | - | Delete all non-active persistent caches |
| `vsection mcp [--stdio]` | - | Run native Pure-Blood MCP server (JSON-RPC 2.0 NDJSON over stdio; **20 tools**: `vsection_up`, `vsection_exec`, `vsection_run`, `vsection_down`, `vsection_ls`, `vsection_path`, `vsection_diff`, `vsection_export`, `vsection_snapshot`, `vsection_reset`, `vsection_fork`, `vsection_stats`, `vsection_doctor`, `vsection_outdated`, `vsection_cache_ls`, `vsection_cache_prune`, `vsection_add`, `vsection_remove`, `vsection_search`, `vsection_update`) |
| `vsection --version` | `-V`, `version` | Print version (`vsection 0.0.4`) |
| `vsection --help` | `-h`, `help` | Print top-level usage |

## `up` and `run` Options

| Flag | Applies To | Behavior |
| :--- | :--- | :--- |
| `-c`, `--config <FILE>` | `up`, `run`, `add`, `remove`, `update`, `lock`, `build` | Use an explicit `system.conf` path instead of `./system.conf` (or scratch mode) |
| `--frozen` | `build`, `up`, `run` | Refuse to resolve missing/stale entries over the network; require exact `system.lock` |
| `--name <SESSION>` | `up` | Assign an explicit session ID (`[a-zA-Z0-9._-]{1,64}`, cannot start with `.`) |
| `--with <pkg1,pkg2>` | `up`, `run` | Append extra apps or package attributes to the session's rootfs closure |
| `--clone <URL>` | `up`, `run` | `git clone <URL>` into disposable `<session>/work` before starting |
| `--copy <PATH>` | `up`, `run` | Copy local file or directory into disposable `<session>/work` (Btrfs `FICLONE` CoW reflink; host original untouched; preserves symlinks & executable bits) |
| `--worktree <REPO>` | `up`, `run` | Create a git worktree of `<REPO>` inside disposable `<session>/work` and bind-mount `<REPO>/.git` so git commits and diffs work inside the sandbox |
| `--branch <NAME>` | `up`, `run` | Branch name to create/checkout when using `--worktree` |
| `--mode <MODE>` | `up`, `run` | Select isolation backend: `ns` (default rootless namespaces), `nspawn` (`systemd-nspawn`, requires root), or `vm` (KVM microVM + `virtiofsd`); overrides `mode` in `system.conf` |
| `--no-net` | `up`, `run` | Isolate network namespace (`CLONE_NEWNET`, loopback-only; alias for `--network none`) |
| `--network <MODE>` | `up`, `run` | Set network mode: `host`, `none`, or `allowlist` (conflicts with `--no-net` unless `none`) |
| `--allow-host <HOST[:PORT]>` | `up`, `run` | Allow outbound host/port through the pure-Blood proxy (repeatable or comma-separated; implies `--network allowlist`) |
| `--gui` | `up`, `run` | Bind-mount host Wayland socket (`$XDG_RUNTIME_DIR/$WAYLAND_DISPLAY` → `/run/vsection-wayland`) and `/dev/dri` if present |
| `-u`, `--user <SPEC>` | `up`, `run`, `exec`, `enter` | Run as a non-root guest user via nested user namespace (`root`, `nobody`, `<name>`, `<uid>`, `<uid>:<gid>`, or `<name>:<uid>:<gid>`; rejects `65535`). On `up`/`run`, overrides `user`; on `exec`/`enter`, overrides the session's default user for that invocation only |
| `--memory-max <SIZE>` | `up`, `run` | Cap session memory via rootless cgroups v2 (e.g. `256M`, `2G`, `512MB`, raw bytes) |
| `--pids-max <N>` | `up`, `run` | Cap session PID/task count via rootless cgroups v2 (positive integer `>= 1`) |
| `--cpu-quota <QUOTA>` | `up`, `run` | Cap session CPU bandwidth via rootless cgroups v2 (e.g. `50%`, `150%`, `25.5%`, or `"50000 100000"`) |
| `-e`, `--env <KEY[=VAL]>` | `up`, `run`, `exec` | Inject an env var (`KEY=VAL`) or forward a host env var (`KEY` passthrough, never persisted in `session.json`); repeatable |
| `--env-file <PATH>` | `up`, `run`, `exec` | Load `KEY=VAL` entries from a dotenv file (comments, `export`, and quotes supported); repeatable |
| `-p`, `--publish <[IP:]HOST:GUEST>` | `up`, `run` | Forward host TCP port (default `127.0.0.1`) to guest localhost port across isolated `CLONE_NEWNET` (`mode = "ns"`); repeatable |
| `--timeout <DUR>` | `exec`, `run` | Kill guest command process group after `<DUR>` (`Nms`, `Ns`, `Nm`, `Nh`) and exit `124` |
| `--ttl <DUR>` | `up` | Set idle session expiry (`Ns`, `Nm`, `Nh`, `Nd`, `Nw`); reaped automatically by `cache prune` |
| `--keep-on-fail` | `up` | Keep session alive for debugging if a `[setup].on_create` command exits non-zero (default: atomic rollback + wipe) |
| `--print-path` | `up` | Print only the absolute host `work/` path on stdout (for `WORK=$(vsection up --print-path)`) |

## Session Auto-Selection Rules

When `[SESSION]` is omitted on `enter`, `exec`, `path`, `diff`, `export`, `snapshot`, `reset`, or `down`:
1. If an explicit `[SESSION]` ID is passed, Vsection uses an O(1) direct `session.json` lookup (zero directory scan).
2. If omitted and `./system.conf` exists, Vsection matches the sole live session whose project `name` matches `system.conf`'s `name`.
3. Otherwise, if one live session exists (or one stale session on `diff`, `export`, or `down`), Vsection selects it; if multiple exist, it exits non-zero listing the active IDs.

## Environment Variables

| Variable | Default | Purpose |
| :--- | :--- | :--- |
| `VSECTION_STATE_DIR` | `${XDG_STATE_HOME:-~/.local/state}/vsection` | Root directory for active sessions (`sessions/<id>/`) |
| `VSECTION_CACHE_DIR` | `${XDG_CACHE_HOME:-~/.cache}/vsection` | Root directory for `store/`, `rootfs/`, `gc-roots/`, and `caches/` |
| `VSECTION_NO_HOST_STORE` | *(unset)* | Set to `"1"` to disable the local host `/nix/store` CoW reflink fast-path and force remote fetching from `cache.nixos.org` |
| `VSECTION_CGROUP_ROOT` | *(unset)* | Optional delegated cgroup v2 directory for `[limits]` (uses `systemd-run --user --scope` when unset) |
| `VSECTION_NSPAWN_BIN` | *(unset)* | Override `systemd-nspawn` binary path for `mode = "nspawn"` |
| `VSECTION_QEMU_BIN` | *(unset)* | Override `qemu-system-<arch>` binary path for `mode = "vm"` (skips `/dev/kvm` check for shim testing) |
| `VSECTION_VIRTIOFSD_BIN` | *(unset)* | Override `virtiofsd` binary path for `mode = "vm"` |
| `VSECTION_VM_KERNEL` | *(unset)* | Fallback kernel image path for `mode = "vm"` when `[vm].kernel` is unset |
| `VSECTION_BIN` | `target/vsection` | Binary path used by live E2E tests in `vsection/e2e_tests.blood` |
| `XDG_CONFIG_HOME` | `~/.config` | Checked for `<dir>/vsection/default.conf` in zero-config scratch mode |
