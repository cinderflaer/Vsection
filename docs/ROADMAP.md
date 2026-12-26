# Venesection Roadmap

Venesection is a 100% Pure Blood (`v0.0.23`) tool for spawning reproducible, rootless, disposable Linux FHS workspaces with host-visible `work/` directories and configurable persistent caches.

---

## v0.1.0 — Core Pure-Blood Engine *(Shipped)*

- **Pure Blood workspace (`5` packages, `21` files, `0` `.c`/`.h`, `0` `std.Unsafe`):** `pkg/conf`, `pkg/nixgen`, `pkg/state` (`caps: []`), `pkg/linux_ns` (`c_sources: []`), and `venesection` CLI.
- **Single-file reproducibility (`system.conf`):** TOML schema with inline pinned `[nix]` (`rev` + `nar_hash`) and `[[flake]]`, comment-preserving `venesection lock`, and canonical BLAKE3 `env_id`.
- **Rootless Linux sandbox:** unprivileged `user`/`mnt`/`uts`/`pid`/`net` namespaces, kernel `overlayfs` + `pivot_root`, `/proc/self/mountinfo`-preserving strict `ro` bind mounts, PID-1 control-socket anchor with `setns` join, PID-reuse guard, and `lstat`-safe wipe.
- **Persistent TTL caches & zero-config throwaway mode:** `shared` (longest-TTL-wins) and `project` caches (`cache ls|prune|rm|clear`), zero-config `run`/`up` with `--with`, `--clone`, `--copy`, `--no-net`, and `--gui` (Wayland + `/dev/dri`).
- **Self-hosting & Antigravity plugin:** repository [`/system.conf`](/system.conf) and bundled [`/agy-plugin/`](/agy-plugin/plugin.json).

---

## v0.1.1 — Sub-10ms Runtime Performance & Docs Parity *(Shipped)*

- **Zero-sleep kernel `pidfd_open` teardown:** `warm_down` reduced from `27.59 ms` → **`5.39 ms`** (`5.12x` faster); `warm_run` reduced from `~38.0 ms` → **`9.81 ms`** (`3.87x` faster).
- **Direct in-memory anchor spawn (`spawn_anchor_direct`):** `warm_up` reduced from `8.25 ms` → **`4.28 ms`** (`1.93x` faster), eliminating `anchor.json` write + self `execve`.
- **Btrfs/XFS `FICLONE` CoW `--copy` + `*at`/`d_type` wipe:** 2,000-file `--copy` reduced from `145.03 ms` → **`66.91 ms`** (`2.17x` faster, zero duplicate disk blocks); 2,000-file `down` wipe reduced from `77.61 ms` → **`50.64 ms`** (`1.53x` faster).
- **O(1) named-session lookup, zero-alloc `mountinfo` scan, 60s prune/meta coalescing, and arbitrary `>107 B` `anchor.sock` path support:** `warm_build` **`0.98 ms`**, `warm_exec` **`2.10 ms`**, `35/35` tests passing.
- **Full documentation & vector graphics suite:** [`/docs/BENCHMARKS.md`](/docs/BENCHMARKS.md), [`/docs/ARCHITECTURE.md`](/docs/ARCHITECTURE.md), [`/docs/CLI_REFERENCE.md`](/docs/CLI_REFERENCE.md), [`/docs/SYSTEM_CONF.md`](/docs/SYSTEM_CONF.md), [`/docs/GETTING_STARTED.md`](/docs/GETTING_STARTED.md), [`/AGENTS.md`](/AGENTS.md), and pure-vector SVG header + architecture diagrams.

---

## v0.2 — Daily-Driver Ergonomics, Parallel Wipe & Resource Limits

- **Session inspection & export (`venesection diff`, `venesection export`):**
  - **Goal:** Show files added/modified in `<session>/work` and `<session>/upper` and copy selected paths out safely before `down`.
  - **Exit criteria:** Live E2E verifies exporting regular files and trees without following guest symlinks outside `work/`.
- **Parallel directory wipe & copy (`std.sys.Threads` worker pool for >10k-file trees):**
  - **Goal:** Fan out independent top-level subtrees inside `wipe_dir_safe` and `copy_tree_cow` across worker threads when a session holds huge trees (`node_modules`, Rust `target/`).
  - **Exit criteria:** Differential correctness tests on 20k-file trees with symlinks and `0555`/`0000` dirs; measurable speedup over single-threaded `v0.1.1`.
- **Rootless cgroups v2 resource limits (`[limits]` in `system.conf`):**
  - **Goal:** Support `memory_max`, `pids_max`, and `cpu_quota` via user-delegated cgroups v2 (`systemd-run --user --scope` or direct delegated cgroup writes) so runaway builds cannot starve the host.
  - **Exit criteria:** Live E2E confirms an allocating guest hits `memory_max` without triggering host OOM.
- **Non-root `--user` execution & PTY signal polish:**
  - **Goal:** Add optional unprivileged non-zero UID mapping or `setpriv` drop for tools refusing UID 0 (Chromium, Playwright, `makepkg`), plus explicit `SIGWINCH` / `SIGINT` PTY forwarding tests.
- **Cache size quotas & disk accounting (`max_size`):**
  - **Goal:** Report exact disk bytes in `venesection ls` and `venesection cache ls`, and enforce per-cache `max_size` with LRU eviction during `cache prune`.
- **Starter templates (`venesection init --template blood|rust|go|python|node`):**
  - **Goal:** Generate pre-tuned `devtools`, `[env]`, and `[[cache]]` stanzas in one command.

---

## v0.3 — Snapshots, Network Controls & Multi-Arch Packaging

- **Instant Btrfs CoW session snapshots (`venesection snapshot`, `venesection reset`):**
  - **Goal:** Checkpoint `<session>/work` + `<session>/upper` via `FICLONE` / Btrfs subvolume snapshots so agents can roll back failed experiments in milliseconds.
- **Outbound network proxy / allowlist mode (`network = "host" | "none" | "allowlist"`):**
  - **Goal:** Allow semi-trusted repo tests to reach only allowlisted registries (e.g. `crates.io`, `registry.npmjs.org`, `pypi.org`) while blocking arbitrary LAN/internet egress.
- **NixOS & Home Manager flake outputs (`packages.default`, `homeManagerModules.default`):**
  - **Goal:** Declarative installation of `venesection`, global `default.conf`, and an automatic user `systemd` timer for periodic `venesection cache prune`.
- **ARM64 Linux (`aarch64-linux`) support:**
  - **Goal:** Architecture-conditional syscall tables (`SYS_pivot_root = 41`, `SYS_getdents64 = 61`, `SYS_pidfd_open = 434`), `struct stat` layout (`128 B`, `st_mode` at `16`), `ld-linux-aarch64.so.1`, and `system = "aarch64-linux"` in `pkg/nixgen`.

---

## v0.4 — Pluggable Heavy Isolation & Native MCP Server

- **Pluggable runtime backend behind `pkg/linux_ns`:**
  - `mode = "sandbox"` *(default)* — zero-`sudo` rootless userns + `overlayfs` (`<5 ms` warm startup).
  - `mode = "nspawn"` — opt-in `systemd-nspawn` backend for testing real `systemd` PID 1 services.
  - `mode = "vm"` — opt-in KVM microVM + `virtiofs` backend for kernel-level isolation against hostile binaries, reusing the exact same `system.conf`, `work/`, and `[[cache]]` layout.
- **First-party MCP server (`venesection mcp`):**
  - Built directly in Pure Blood on `pkg/mcp` + `pkg/jsonrpc`, exposing `up`, `path`, `exec`, `down`, `run`, and `cache` as native MCP tools for any MCP-compatible agent.

---

## v1.0 — Spec Freeze & Conformance Suite

- Frozen `system.conf` v1 schema with clear migration diagnostics.
- Cross-host reproducibility conformance suite verifying bit-for-bit identical `env_id` and Nix rootfs closures.
- Automated GitHub Actions CI matrix running unit tests, adversarial FFI/isolation probes, and Nix flake checks.

## Related Documents

- [`/docs/BENCHMARKS.md`](/docs/BENCHMARKS.md) - Verified `v0.1.1` vs `v0.1.0` benchmark tables and optimization log
- [`/docs/ARCHITECTURE.md`](/docs/ARCHITECTURE.md) - Pure-Blood workspace layout and security invariants
- [`/docs/CLI_REFERENCE.md`](/docs/CLI_REFERENCE.md) - Full CLI reference
- [`/docs/SYSTEM_CONF.md`](/docs/SYSTEM_CONF.md) - `system.conf` schema and cache recipes
