# Changelog

This file tracks notable changes to Vsection.

The format follows [Keep a Changelog](https://keepachangelog.com/en/1.1.0/), and this project adheres to [Semantic Versioning](https://semver.org/spec/v2.0.0.html).

## [0.0.5] - 2027-01-02

Maintenance release built on **Blood `v0.0.30`**.

### Changed

- **Blood `v0.0.30` toolchain upgrade:** Upgraded workspace toolchain pin (`workspace.blood`), `package.lock` (`toml` pinned to `refs/tags/v0.0.30` / `c28f09053cb2`), `system.conf`, built-in `blood` starter template (`pkg/conf/templates.blood`), `flake.nix`, GitHub Actions CI/release workflows, and documentation to Blood `v0.0.30` with verified SHA-256 checksums for `x86_64-linux` and `aarch64-linux`.
- **Version bump:** Updated CLI (`vsection --version` -> `vsection 0.0.5`), MCP `serverInfo.version`, guest `/etc/os-release` `VERSION_ID`, `flake.nix`, `packaging/aur/PKGBUILD`, and `agy-plugin/plugin.json` to `0.0.5`.

## [0.0.4] - 2026-12-27

Feature and reliability release built on **Blood `v0.0.25`** (`121/121` unit & live rootless E2E tests, `20` native MCP tools).

### Added

- **Hydra/cache HTTP retry with backoff + parallel NAR downloads (`pkg/store/retry.blood`, `vsection/store_ops.blood`):** Retries transient HTTP `408`/`429`/`5xx` and curl network errors with bounded exponential backoff, per-PID jitter, and `Retry-After` support; downloads missing NAR closures in parallel batches of up to 6 concurrent `curl` workers via `std.sys.spawn_io` while preserving Ed25519 signature and SHA-256 verification.
- **Exec & run timeouts (`--timeout <dur>`):** Enforces process-group timeouts on `vsection exec` and `vsection run` (plus `vsection_exec` and `vsection_run` MCP tools) via `pidfd_open` + `poll` (`SIGTERM` -> 250ms grace -> `SIGKILL`), exiting `124` cleanly with guaranteed teardown on `run`.
- **Runtime environment & secret injection (`-e`/`--env`, `--env-file`, `env_passthrough`):** Injects per-run env vars, dotenv files, and host passthrough keys (`env_passthrough = [...]` in `system.conf` or `-e KEY`). Passthrough keys and `exec`/`run` overrides stay strictly in-memory without writing secret values to `session.json` (which is written with `0600` permissions).
- **Isolated port forwarding (`-p`/`--publish`, `publish = [...]`):** Exposes guest localhost TCP ports (`[HOST_IP:]HOST_PORT:GUEST_PORT`, defaulting to `127.0.0.1`) over a Unix-socket bridge across `CLONE_NEWNET`, allowing host preview of services inside `--no-net` or `--network allowlist` sandboxes with automatic teardown on `down` and restart on `reset`.
- **Preflight diagnostics (`vsection doctor [--json] [--offline]`):** Runs live rootless `CLONE_NEWUSER` and `userxattr` `overlayfs` probes (`pkg/linux_ns/doctor.blood`), checks `curl`, `git`, `xz`, `systemd-run`, `systemd-nspawn`, KVM/`virtiofsd`, Wayland/`/dev/dri`, and `cache.nixos.org`, and prints actionable distro-specific fix hints (including Ubuntu AppArmor userns).
- **Shell completions (`vsection completions bash|zsh|fish`):** Generates tab completions for all subcommands, flags, curated app catalog aliases, and live session IDs (`pkg/conf/completions.blood`).
- **Session idle TTL & instant CoW fork (`--ttl`, `ttl`, `vsection fork`):** Tracks session idle expiry (`ttl_secs` / `last_used_at`) and automatically reaps expired idle sessions during `vsection cache prune [--dry-run]` and auto-prune; `vsection fork [SRC] <NEW>` clones a live session's `work/`, `upper/`, and overlayfs whiteouts via CoW into a new independent session.
- **Live resource telemetry & package drift (`vsection stats`, `vsection outdated`):** `vsection stats [SESSION] [--json]` reports disk usage (`work/`, `upper/`, `snapshots/`), cgroup v2 memory/PIDs/CPU stats, and anchor `VmRSS`; `vsection outdated [-c FILE] [--json]` checks locked apps against current Hydra channel builds without modifying `system.lock`.
- **Expanded MCP server (`20` tools):** Added `vsection_doctor`, `vsection_fork`, `vsection_stats`, and `vsection_outdated`, plus `env`, `publish`, `ttl`, and `timeout` fields on `vsection_up`, `vsection_exec`, and `vsection_run`.

### Changed

- **Blood `v0.0.25` upgrade:** Bumped workspace toolchain, `package.lock`, `flake.nix`, CI/release workflows, root `system.conf` (now multi-arch `x86_64` + `aarch64`), and built-in `blood` starter template to Blood `v0.0.25`.
- **AUR packaging (`packaging/aur/`):** Added `vsection-bin` `PKGBUILD` + `.SRCINFO` and automated `publish-aur` release job.

## [0.0.3] - 2026-12-26

Complete rename of the project from Venesection to **Vsection** (`cinderflaer/Vsection`).

### Changed

- **Project, CLI & repository rename:** Renamed repository references to `cinderflaer/Vsection`, workspace member directory `venesection/` -> `vsection/`, CLI binary `venesection` -> `vsection` (`vsection 0.0.3`), release tarballs `vsection-<tag>-linux-<arch>.tar.gz`, and SVG branding assets (`vsection-header.svg`, `vsection-arch.svg`).
- **Environment variables & host paths:** Renamed all `VENESECTION_*` environment variables to `VSECTION_*` (`VSECTION_BIN`, `VSECTION_STATE_DIR`, `VSECTION_CACHE_DIR`, `VSECTION_CGROUP_ROOT`, `VSECTION_CGROUP_BRIDGED`, `VSECTION_NO_HOST_STORE`, `VSECTION_SESSION`) and default XDG paths to `~/.local/state/vsection`, `~/.cache/vsection`, and `~/.config/vsection/default.conf`.
- **Runtime & closure identifiers:** Updated systemd scope prefix to `vsection-` (fallback `vsection-session`), `/etc/os-release` metadata to `ID=vsection` / `VERSION_ID="0.0.3"`, and closure hash domain to `vsection-closure-v3`.
- **MCP server & Antigravity plugin:** Updated `serverInfo` to `name: "vsection"`, `version: "0.0.3"`, renamed all 16 MCP tools from `venesection_*` to `vsection_*`, and renamed the plugin (`agy-plugin/`) and skill (`agy-plugin/skills/vsection/`).
- **Nix flake modules:** Renamed Nix outputs and module options to `packages.vsection`, `nixosModules.vsection` (`programs.vsection`), `homeManagerModules.vsection` (`programs.vsection`), and `checks.vsection-build`.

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
- **Rootfs cache invalidation:** Bumped `compute_env_id_from_closure` to `venesection-closure-v3` and included `bash_path`, `coreutils_path`, `glibc_path`, `cacert_path`, and `tzdata_path` so upgrades rebuild stale cached rootfs directories.
- **Zero-warning `blood lint` cleanliness:** Replaced boolean flag parameters in `conf.scratch_config` with `@derive(Copy) pub struct ScratchOptions`, removed unused `std.sys.Process` from `resolve_config_for_session`, and eliminated all `silent_try_discard` diagnostics across the workspace.
- **Blood `v0.0.24` adoption:** Migrated workspace toolchain to Blood `0.0.24` (`blood pkg update`, `leading-dot` rewrites, strict borrowed-view cloning in `copy.blood` and `wipe.blood`), replaced the 16 hand-written MCP JSON schema builders with `@derive(std.Json, std.JsonSchema)` argument structs, adopted zero-copy `std.text.into_bytes(move ...)`, and replaced manual segment-split path normalization checks with `std.path.is_normalized`.
