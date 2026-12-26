# CLI Reference

## Top-Level Commands

| Command | Aliases | Description |
| :--- | :--- | :--- |
| `venesection init [--name NAME] [--template T] [--packages a,b] [PATH]` | — | Scaffold a pinned `system.conf` (default `./system.conf`), auto-pinning host `nixpkgs` from `/etc/nixos/flake.lock`. `-t`/`--template` supports `blood`, `rust`, `go`, `python`, `node`; `--list-templates` prints available templates |
| `venesection lock [-c FILE]` | — | Resolve `[nix]` and all `[[flake]]` `rev` + `nar_hash` via `nix flake metadata --json` and edit `system.conf` inline without stripping comments |
| `venesection build [-c FILE]` | — | Validate locked `system.conf` and build or reuse cached FHS rootfs (`env_id=...`, `rootfs=/nix/store/...`) |
| `venesection up [OPTIONS]` | — | Spawn a disposable session, run `[setup].on_create`, and print session ID + host `work/` path |
| `venesection enter [SESSION] [--user SPEC]` | `login`, `shell` | Open an interactive login shell (`<shell> -l`) in `workdir` (defaults to session user or `root`) |
| `venesection exec [SESSION] [--cwd DIR] [--user SPEC] [--] <CMD...>` | — | Execute `<CMD...>` inside the session and exit with its exact code (`128 + sig` on signal) |
| `venesection path [SESSION]` | — | Print the absolute host path to `<session>/work` |
| `venesection diff [SESSION] [--work \| --upper \| --all] [--json]` | — | Safely inspect files, directories, symlinks, and overlayfs whiteouts in `work/` (default), `upper/`, or both without following guest symlinks (works on live and stale sessions) |
| `venesection export [SESSION] <SRC_PATH> <DEST_PATH> [--upper] [--force]` | — | Safely copy a regular file or directory out of `work/` (default) or `upper/` (`--upper`) using `openat(..., O_NOFOLLOW)`. Rejects `..` traversal and symlinks in the source path; skips embedded symlinks/special files during directory export; requires `--force` to overwrite an existing destination |
| `venesection ls [--json]` | `status` | List active and stale sessions (ID, `mode`, `env_id`, status, PID, disk size, age, host `work/` path; JSON includes `mode` and `size_bytes`) |
| `venesection down [SESSION \| --all]` | `destroy`, `rm` | Stop session anchor, reap all guest PIDs, and wipe 100% of `<session>` (`work/`, `upper/`, `snapshots/`); configured caches survive |
| `venesection snapshot [create] [SESSION] <NAME>` | — | Create a symlink-safe CoW snapshot (`btrfs-cow`, `xfs-cow`, or `copy`) of `work/` and `upper/` and record overlayfs whiteouts in `meta.json` |
| `venesection snapshot ls [SESSION] [--json]` | `list` | List snapshots for a session (name, backend, `work/` & `upper/` byte sizes, whiteout count, timestamp) |
| `venesection snapshot rm [SESSION] <NAME>` | `remove` | Remove a snapshot safely without affecting the running session |
| `venesection reset [SESSION] <NAME>` | — | Roll back a session to a snapshot (stops anchor to release `overlayfs`, restores `work/` and `upper/` via CoW copy, wipes `ovl_work/`, restarts anchor with persisted config/limits, and replays whiteouts inside the guest) |
| `venesection run [OPTIONS] [-- <CMD...>]` | — | One-shot `up` → `enter` (or `exec <CMD...>`) → guaranteed `down` wipe on exit |
| `venesection cache ls [--json]` | — | List persistent caches and Nix build GC roots with disk size, `max_size` quota, TTL, age, and expiry status (JSON includes `size_bytes` and `max_size_bytes`) |
| `venesection cache prune [--dry-run]` | — | Delete expired caches/build GC roots and LRU-evict inactive caches exceeding `max_size`, sparing anything bound by a live session |
| `venesection cache rm <SCOPE/NAME>` | — | Delete one non-active cache (`shared/<name>` or `project/<proj>/<name>`) |
| `venesection cache clear --yes` | — | Delete all non-active persistent caches |
| `venesection mcp [--stdio]` | — | Run native Pure-Blood MCP server (JSON-RPC 2.0 NDJSON over stdio; 12 tools covering workspace lifecycle, exec, diff, export, snapshots, and caches) |
| `venesection --version` | `-V`, `version` | Print version (`venesection 0.1.0`) |
| `venesection --help` | `-h`, `help` | Print top-level usage |

## `up` and `run` Options

| Flag | Applies To | Behavior |
| :--- | :--- | :--- |
| `-c`, `--config <FILE>` | `up`, `run`, `lock`, `build` | Use an explicit `system.conf` path instead of `./system.conf` (or scratch mode) |
| `--name <SESSION>` | `up` | Assign an explicit session ID (`[a-zA-Z0-9._-]{1,64}`, cannot start with `.`) |
| `--with <pkg1,pkg2>` | `up`, `run` | Append extra `nixpkgs` attributes to the session's rootfs closure |
| `--clone <URL>` | `up`, `run` | `git clone <URL>` directly into disposable `<session>/work` before starting |
| `--copy <PATH>` | `up`, `run` | Copy local file or directory into disposable `<session>/work` (Btrfs `FICLONE` CoW reflink; host original untouched; preserves symlinks & executable bits) |
| `--mode <MODE>` | `up`, `run` | Select isolation backend: `ns` (default rootless namespaces), `nspawn` (`systemd-nspawn`, requires root), or `vm` (KVM microVM + `virtiofsd`); overrides `[system].mode` |
| `--no-net` | `up`, `run` | Isolate network namespace (`CLONE_NEWNET`, loopback-only; alias for `--network none`) |
| `--network <MODE>` | `up`, `run` | Set network mode: `host`, `none`, or `allowlist` (conflicts with `--no-net` unless `none`) |
| `--allow-host <HOST[:PORT]>` | `up`, `run` | Allow outbound host/port through the pure-Blood proxy (repeatable or comma-separated; implies `--network allowlist`) |
| `--gui` | `up`, `run` | Bind-mount host Wayland socket (`$XDG_RUNTIME_DIR/$WAYLAND_DISPLAY` → `/run/venesection-wayland`) and `/dev/dri` if present |
| `-u`, `--user <SPEC>` | `up`, `run`, `exec`, `enter` | Run as a non-root guest user via nested user namespace (`root`, `nobody`, `<name>`, `<uid>`, `<uid>:<gid>`, or `<name>:<uid>:<gid>`; rejects `65535`). On `up`/`run`, overrides `[system].user`; on `exec`/`enter`, overrides the session's default user for that invocation only |
| `--memory-max <SIZE>` | `up`, `run` | Cap session memory via rootless cgroups v2 (e.g. `256M`, `2G`, `512MB`, raw bytes) |
| `--pids-max <N>` | `up`, `run` | Cap session PID/task count via rootless cgroups v2 (positive integer `>= 1`) |
| `--cpu-quota <QUOTA>` | `up`, `run` | Cap session CPU bandwidth via rootless cgroups v2 (e.g. `50%`, `150%`, `25.5%`, or `"50000 100000"`) |
| `--keep-on-fail` | `up` | Keep session alive for debugging if a `[setup].on_create` command exits non-zero (default: atomic rollback + wipe) |
| `--print-path` | `up` | Print only the absolute host `work/` path on stdout (for `WORK=$(venesection up --print-path)`) |

## Session Auto-Selection Rules

When `[SESSION]` is omitted on `enter`, `exec`, `path`, `diff`, `export`, `snapshot`, `reset`, or `down`:
1. If an explicit `[SESSION]` ID is passed, Venesection uses an O(1) direct `session.json` lookup (zero directory scan).
2. If omitted and `./system.conf` exists, Venesection matches the sole live session whose project `name` matches `system.name`.
3. Otherwise, if exactly one live session exists (or one stale session on `diff`, `export`, or `down`), Venesection selects it automatically; if multiple exist, it exits non-zero listing the active IDs.

## Environment Variables

| Variable | Default | Purpose |
| :--- | :--- | :--- |
| `VENESECTION_STATE_DIR` | `${XDG_STATE_HOME:-~/.local/state}/venesection` | Root directory for active sessions (`sessions/<id>/`) |
| `VENESECTION_CACHE_DIR` | `${XDG_CACHE_HOME:-~/.cache}/venesection` | Root directory for `builds/`, `gc-roots/`, and `caches/` |
| `VENESECTION_CGROUP_ROOT` | *(unset)* | Optional delegated cgroup v2 directory for `[limits]` (uses `systemd-run --user --scope` when unset) |
| `VENESECTION_NSPAWN_BIN` | *(unset)* | Override `systemd-nspawn` binary path for `mode = "nspawn"` |
| `VENESECTION_QEMU_BIN` | *(unset)* | Override `qemu-system-<arch>` binary path for `mode = "vm"` (skips `/dev/kvm` check for shim testing) |
| `VENESECTION_VIRTIOFSD_BIN` | *(unset)* | Override `virtiofsd` binary path for `mode = "vm"` |
| `VENESECTION_VM_KERNEL` | *(unset)* | Fallback kernel image path for `mode = "vm"` when `[vm].kernel` is unset |
| `VENESECTION_BIN` | `target/venesection` | Binary path used by live E2E tests in `venesection/e2e_tests.blood` |
| `XDG_CONFIG_HOME` | `~/.config` | Checked for `<dir>/venesection/default.conf` in zero-config scratch mode |
