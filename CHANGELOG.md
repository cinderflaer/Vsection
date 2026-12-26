# Changelog

All notable changes to Venesection are documented in this file.

The format follows [Keep a Changelog](https://keepachangelog.com/en/1.1.0/), and this project adheres to [Semantic Versioning](https://semver.org/spec/v2.0.0.html).

## [0.0.2] - 2026-12-26

Bugfix and release-tooling patch for Venesection.

### Fixed

- **Symlinked `HOME` / `VENESECTION_STATE_DIR` / mountpoint lookups (`pkg/linux_ns`):** Updated `query_mount_flags` (`/proc/self/mountinfo` scan) to resolve mount targets via kernel `open(O_PATH | O_CLOEXEC)` + `readlinkat("/proc/self/fd/<fd>")` (with `std.path.normalize` fallback). Fixes `mountpoint not found in /proc/self/mountinfo` when `HOME`, `~/.local/state`, `VENESECTION_STATE_DIR`, or any ancestor directory is a symlink (such as `/home -> /var/home` on Fedora Silverblue/Bazzite/OSTree).

### Changed

- **Automated GitHub Release notes (`.github/workflows/release.yml`):** Release publishing now checks out the repository, extracts the matching version section from `CHANGELOG.md`, and appends a copy-paste `## Install` snippet plus fenced `## SHA256SUMS` block (falling back to `--generate-notes` when no matching section exists).

## [0.0.1] - 2026-12-26

Initial Pure-Blood (`v0.0.24`), zero-Nix release of Venesection.

### Added

- **App-list `system.conf` & lockfile (`pkg/conf`):** Pure (`caps: []`) TOML parser and validator for flat `apps = [...]`, friendly aliases with `@version` tags, `[env]`, `[[cache]]`, `[[mount]]`, `[limits]`, `[vm]`, `network` / `allow_hosts`, starter templates (`blood`, `rust`, `go`, `python`, `node`), and deterministic `system.lock` encoding (`venesection-closure-v3`).
- **Pure-Blood store engine (`pkg/store`):** Pure (`caps: []`) `cache.nixos.org` client with Ed25519 narinfo signature verification, Hydra channel metadata resolution (`26.05`, `latest`), NAR parser, and in-process `.nar.zst` decompression via `std.compress.zstd` (optional `xz` fallback only for legacy `.nar.xz`).
- **Rootless FHS sandbox (`pkg/linux_ns`, `c_sources: []`):** Pure-Blood `extern service` Linux FFI supporting unprivileged `user`, `mnt`, `uts`, `pid`, and `net` namespaces, kernel `overlayfs`, `pivot_root`, `/proc` and `/dev` setup, `setns` PID-1 anchor with `pidfd_open` teardown, Btrfs/XFS `FICLONE` CoW `--copy`, `*at` + `d_type` symlink-safe teardown wipes, arbitrary-length `anchor.sock` paths via `fchdir`, and Wayland `--gui` passthrough.
- **Git worktree isolation (`--worktree`):** Create isolated git worktrees bound directly at `/work` with `<repo>/.git` bind-mounted so git operations work inside the guest without mutating the primary host checkout.
- **Resource limits & security controls:** Cgroups v2 `[limits]` (`cpu_quota`, `memory_max`, `pids_max`), outbound HTTP/CONNECT + DNS allowlist proxy (`network = "allowlist"`, `allow_hosts`), and non-root `--user` execution.
- **Snapshots, inspection & exports (`pkg/state`):** Pure (`caps: []`) session/cache metadata store with CoW `snapshot`/`reset`, `diff` (`--upper`, `--all`, `--json`), symlink-safe `export`, and TTL-based `cache ls` / `cache prune`.
- **CLI & optional backends:** Full command suite (`init`, `search`, `add`, `remove`, `update`, `lock`, `build [--frozen]`, `up`, `exec`, `enter`, `run`, `down`, `ls`, `path`, `diff`, `export`, `snapshot`, `reset`, `cache`, `mcp`) plus optional `nspawn` and `vm` backends.
- **Native MCP server & Antigravity plugin:** Built-in `venesection mcp` server exposing 16 tools over newline-delimited JSON-RPC 2.0 stdio, plus the installable `agy-plugin/`.
- **Multi-architecture support:** Full ABI support for `x86_64-linux` (live-tested end-to-end) and `aarch64-linux` (build/ABI support; dynamic linker symlinked at `/lib/ld-linux-aarch64.so.1`).
- **Release workflow:** Automated GitHub Actions release pipeline (`.github/workflows/release.yml`) publishing verified `x86_64-linux` and `aarch64-linux` tarballs with `SHA256SUMS.txt`.

### Fixed

- **Multi-output Hydra runtime selection & `/lib64/ld-linux-x86-64.so.2`:** Added `store.select_primary_output` so `glibc`, `tzdata`, and `cacert` select their `out` output (instead of `-bin`) while `bashInteractive` and `coreutils` select `bin`. Updated FHS rootfs assembly to fall back across `root_packages` when locating the dynamic linker and to propagate symlink errors for `/lib64/ld-linux-*`, `/bin/sh`, `/usr/bin/env`, and CA certificates instead of silently discarding them.
- **Rootfs cache invalidation:** Bumped `compute_env_id_from_closure` to `venesection-closure-v3` and included `bash_path`, `coreutils_path`, `glibc_path`, `cacert_path`, and `tzdata_path` so upgrades automatically rebuild stale cached rootfs directories.
- **Zero-warning `blood lint` cleanliness:** Replaced boolean flag parameters in `conf.scratch_config` with `@derive(Copy) pub struct ScratchOptions`, removed unused `std.sys.Process` from `resolve_config_for_session`, and eliminated all `silent_try_discard` diagnostics across the workspace.
- **Blood `v0.0.24` adoption:** Migrated workspace toolchain to Blood `0.0.24` (`blood pkg update`, `leading-dot` rewrites, strict borrowed-view cloning in `copy.blood` and `wipe.blood`), replaced the 16 hand-written MCP JSON schema builders with `@derive(std.Json, std.JsonSchema)` argument structs, adopted zero-copy `std.text.into_bytes(move ...)`, and replaced manual segment-split path normalization checks with `std.path.is_normalized`.
