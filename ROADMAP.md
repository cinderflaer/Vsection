# Venesection Roadmap

Venesection is a pure-Blood (`0.0.23`) tool for spawning 100% reproducible, rootless, disposable Linux FHS workspaces with host-visible `work/` directories and configurable persistent caches.

---

## v0.1 — Core Pure-Blood Engine *(Shipped)*

- **100% pure Blood workspace** (`pkg/conf`, `pkg/nixgen`, `pkg/state`, `pkg/linux_ns`, `venesection`) with zero `.c`/`.h` files and zero `std.Unsafe`.
- **Single-file reproducibility (`system.conf`):** TOML config with inline pinned `[nix]` (`rev` + `nar_hash`) and `[[flake]]` locks, comment-preserving `venesection lock`, and deterministic BLAKE3 `env_id` caching.
- **Fast rootless Linux sandbox:** unprivileged `user`/`mnt`/`uts`/`pid`/`net` namespaces, kernel `overlayfs` + `pivot_root`, PID-1 control-socket anchor with `setns` join (`warm_up ~6ms`, `warm_exec ~3ms`, `warm_down ~28ms`).
- **Host-agent working directory + complete teardown:** host-owned `<session>/work/` mounted as `/work` inside guest (`uid 0`), `lstat`-based symlink-safe wipe on `down`, PID-reuse guard, `/proc/self/mountinfo`-preserving strict `ro` bind mounts.
- **Persistent TTL caches:** `[[cache]]` (`shared` longest-TTL-wins and `project`-scoped) with `cache ls`, active-session-sparing `cache prune`, `cache rm`, and `cache clear`.
- **Zero-config throwaway testing:** `run` / `up` without `system.conf` using `--with`, `--clone`, `--copy`, `--no-net`, and `--gui` (Wayland + `/dev/dri`).
- **Self-hosting & Antigravity integration:** repository `system.conf` (SHA-256-verified Blood `0.0.23` in a 30-day shared cache) and bundled Antigravity plugin (`agy-plugin/`).

---

## v0.2 — Daily-Driver Ergonomics & Safety Hardening

- **Session export / diff helpers (`venesection diff`, `venesection export`):** inspect what changed inside `<session>/work` or `<session>/upper` and copy selected artifacts out cleanly before `down`.
- **Resource limits (cgroups v2 rootless delegation):** optional `[limits]` in `system.conf` (`memory_max`, `pids_max`, `cpu_quota`) via `systemd-run --user --scope` or delegated cgroup v2 controllers so runaway agent builds cannot starve the host.
- **Interactive PTY signal & job-control polish:** explicit `SIGWINCH` / `SIGINT` forwarding checks and `--user` non-root option alongside default `root` for tools that refuse to run as UID 0 (e.g., Chromium/Playwright/makepkg).
- **Cache quotas & disk accounting:** optional `max_size` per `[[cache]]` entry with LRU eviction in `venesection cache prune`, plus exact byte usage reported in `venesection ls` and `venesection cache ls`.
- **Config inheritance & templates (`venesection init --template rust|go|python|node|blood`):** starter `system.conf` templates with tuned `devtools` and `[[cache]]` stanzas out of the box.

---

## v0.3 — Snapshots, Network Controls & Packaging

- **Session snapshots & reset (`venesection snapshot`, `venesection reset`):** copy-on-write Btrfs reflinks (with directory copy fallback) on `upper/` + `work/` so an agent can checkpoint before a risky refactor and roll back in milliseconds.
- **Outbound network allowlist / proxy mode:** optional `network = "loopback" | "host" | "proxy"` with local HTTP/SOCKS allowlist proxy for testing semi-trusted repos without full LAN/internet access.
- **NixOS / Home Manager flake module (`flake.nix` `packages` + `homeManagerModules.default`):** declarative installation of `venesection`, default `~/.config/venesection/default.conf`, and a user `systemd` timer for periodic `venesection cache prune`.
- **ARM64 Linux (`aarch64-linux`) support:** architecture-conditional syscall numbers (`SYS_pivot_root`, `SYS_getdents64`), `struct stat` offsets, dynamic linker path (`ld-linux-aarch64.so.1`), and Nix `system` detection in `pkg/linux_ns` and `pkg/nixgen`.

---

## v0.4 — Optional Heavy Isolation Backends

- **Pluggable runtime trait behind `pkg/linux_ns`:** keep zero-`sudo` rootless namespaces as the default while adding opt-in backends in `[system]`:
  - `mode = "nspawn"` for projects requiring real `systemd` PID 1 and unit testing.
  - `mode = "vm"` (KVM microVM + `virtiofs`) for kernel-level isolation when auditing hostile binaries, reusing the exact same `system.conf`, `work/` contract, and `[[cache]]` store.
- **First-party MCP server mode (`venesection mcp`):** optional stdio MCP server built on Blood's `pkg/mcp` exposing `up`, `path`, `exec`, `down`, and `run` directly to any MCP-compatible coding agent.

---

## v1.0 — Stability & Spec Freeze

- Frozen `system.conf` v1 schema with strict forward-compatibility diagnostics.
- Reproducibility conformance suite verifying bit-for-bit identical `env_id` and rootfs builds across hosts.
- Automated CI matrix covering unit tests, adversarial FFI/isolation probes, and Nix flake checks.
