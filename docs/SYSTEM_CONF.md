# `system.conf` Specification

`system.conf` is a single self-contained TOML file defining a 100% reproducible Venesection workspace.

## Full Schema

```toml
[system]
name = "myproj"                 # required: [a-zA-Z0-9._-]{1,64}, cannot start with '.'
hostname = "myproj"             # optional: defaults to system.name (written to upper/etc at runtime)
shell = "/bin/bash"             # optional: defaults to "/bin/bash"
workdir = "/work"               # optional: normalized absolute guest path, default "/work"
user = "root"                   # optional: default guest user ("root", "nobody", "<name>", "<uid>", "<uid>:<gid>", or "<name>:<uid>:<gid>")
mode = "ns"                     # optional: backend mode ("ns" default rootless, "nspawn", or "vm")
network = true                  # optional: true|"host" (host netns), false|"none" (CLONE_NEWNET), or "allowlist" (CLONE_NEWNET + Pure-Blood HTTP/CONNECT proxy)
gui = false                     # optional: true = Wayland socket + /dev/dri passthrough
base = "linux-fhs"              # optional: default "linux-fhs"

[nix]
nixpkgs = "github:NixOS/nixpkgs/nixos-unstable"
rev = "d2459b10f99a84d4807eb2be29a0bb2ff2330323" # required 40-lowercase-hex commit SHA
nar_hash = "sha256-..."                          # required SRI sha256 hash

[env]
LANG = "C.UTF-8"
RUST_BACKTRACE = "1"

[packages]
# Validated Nixpkgs attribute paths ([a-zA-Z0-9_+-] segments separated by '.')
devtools = ["git", "ripgrep", "fd", "jq", "curl"]

# Optional pinned external flake packages (name must match [a-zA-Z_][a-zA-Z0-9_-]{0,63}, non-keyword)
# [[flake]]
# name = "mytool"
# url = "github:owner/repo"
# attr = "packages.x86_64-linux.default"
# rev = "0123456789abcdef0123456789abcdef01234567"
# nar_hash = "sha256-..."
# follows_nixpkgs = true        # default true: binds external flake's nixpkgs input to [nix]

[setup]
# Run once inside the fresh guest during `venesection up`.
# Non-zero exit rolls back and wipes the session unless `--keep-on-fail` is passed.
on_create = [
    "git config --global init.defaultBranch main",
]

# Persistent caches that SURVIVE `down` / `run` exit
[[cache]]
name = "cargo"                  # [a-zA-Z0-9._-]{1,64}
target = "/root/.cargo"         # absolute guest path (not reserved system roots)
ttl = "14d"                     # positive Ns / Nm / Nh / Nd / Nw or "forever"
scope = "shared"                # "shared" (longest TTL wins across projects) or "project" (default)
max_size = "2G"                 # optional LRU quota (B, K/KiB, M/MiB, G/GiB, T/TiB, KB/MB/GB/TB, or raw bytes; omitted = unlimited)

# Optional outbound network allowlist (required & non-empty when system.network = "allowlist")
# [network]
# allow = ["github.com", "*.nixos.org", "registry.npmjs.org:443", "api.example.com:*"]

# Optional resource limits enforced via rootless cgroups v2
# (uses VENESECTION_CGROUP_ROOT if set, else systemd-run --user --scope)
# [limits]
# memory_max = "2G"             # B, K/KiB, M/MiB, G/GiB, T/TiB (base-1024), KB/MB/GB/TB (base-1000), or raw bytes
# pids_max = 256                # positive integer >= 1
# cpu_quota = "150%"            # positive percentage ("50%", "150%", "25.5%") or "<quota_us> <period_us>"

# Optional KVM microVM backend tuning (used only when system.mode = "vm")
# [vm]
# vcpus = 2                     # integer in 1..=256 (default: 2)
# memory = "2G"                 # size >= 128M and <= 1T (default: "2G")
# kernel = "/boot/bzImage"      # optional absolute path (falls back to VENESECTION_VM_KERNEL, /run/current-system/kernel, /boot/vmlinuz)
# initrd = "/boot/initrd"       # optional absolute path
# virtiofsd = "/usr/libexec/virtiofsd" # optional absolute path

# Optional explicit host bind mounts (NONE by default)
# [[mount]]
# host = "~/.gitconfig"         # directory, regular file, or Unix domain socket
# target = "/root/.gitconfig"
# mode = "ro"                   # "ro" (default, strictly enforced) or "rw"
# optional = false              # false (default) fails `up` fast if host path is missing
```

## Validation & Reproducibility Rules

- **No silent drift:** `build`, `up`, and `run` refuse any `system.conf` lacking a 40-lowercase-hex `[nix].rev`, a `sha256-` `[nix].nar_hash`, or pins on any `[[flake]]` entry. Run `venesection lock` to update pins inline while preserving comments and formatting.
- **Canonical `env_id`:** 16 lowercase hex chars from BLAKE3 over `(base, nix.rev, nix.nar_hash, sorted devtools, sorted flakes)`. Two projects with the same inputs share one `/nix/store` GC root (`0.98 ms` warm hit) while keeping isolated per-session `/etc/{hosts,passwd,group,profile}`. `[system].mode`, `[vm]`, `[system].user`, `[system].network`, `[network]`, and `[limits]` do **not** affect `env_id` — all 3 backends share the exact same pinned `/nix/store` FHS rootfs.
- **Isolation backend (`[system].mode` + `[vm]`):** Defaults to `"ns"` (rootless Linux namespaces + `overlayfs`, zero external daemons). `"nspawn"` shells out to `systemd-nspawn` (requires root privileges unless overridden with `VENESECTION_NSPAWN_BIN` for testing). `"vm"` launches a KVM microVM via `qemu-system-<arch>` (`q35,accel=kvm` on `x86_64`, `virt,accel=kvm` on `aarch64`) with `virtiofsd` (`vhost-user-fs-pci` + `memory-backend-memfd`) sharing `rootfs`, `work`, `nixstore`, and every configured cache, plus QMP socket (`vm-qmp.sock`) and serial log (`vm-console.log`). `network = "allowlist"` is currently supported only with `mode = "ns"`.
- **Outbound network modes (`[system].network` + `[network].allow`):** Accepts legacy booleans (`true` = `"host"`, `false` = `"none"`) or explicit strings (`"host"`, `"none"`, `"allowlist"`). In `"allowlist"` mode, `[network].allow` must be non-empty; entries support exact hosts (`github.com`, defaulting to ports `80`/`443`), wildcard subdomains (`*.nixos.org`, matching subdomains only, never bare `nixos.org` or `evilnixos.org`), explicit ports (`registry.npmjs.org:443`), wildcard ports (`api.example.com:*`), and bracketed IPv6 (`[::1]:8443`). The guest runs inside an isolated `CLONE_NEWNET` namespace with only `lo` and a `127.0.0.1:3128` loopback bridge to the host-side pure-Blood HTTP/CONNECT proxy; `HTTP_PROXY`/`HTTPS_PROXY`/`ALL_PROXY`/`http_proxy`/`https_proxy` are exported automatically and private/loopback/link-local/metadata IPs are blocked unless explicitly named in `allow` (preventing DNS-rebinding SSRF).
- **Non-root guest user (`[system].user` / `--user`):** Defaults to `"root"` (zero-overhead fast path). When a non-root user is selected (`uid != 0 || gid != 0`), Venesection ensures `/etc/passwd`, `/etc/group`, and `/home/<name>` exist in the session's ephemeral `overlayfs` `upper/` (using `O_NOFOLLOW`), then creates a nested `CLONE_NEWUSER` mapping `<uid> 0 1` and `<gid> 0 1` so tools that refuse UID 0 (Chromium, Playwright, `makepkg`) see a genuine non-root identity and cannot `mount()` on the rootfs while `/work` and host mounts remain seamlessly read/write. `[setup].on_create` hooks always run as `root` so setup commands retain full `/etc`/`/usr` privileges. `65535` (`overflowuid`) and IDs `> 2147483647` are rejected.
- **Resource limits (`[limits]`):** When omitted, session creation uses the zero-overhead in-memory `spawn_anchor_direct` path. When set, Venesection enforces limits via direct delegated cgroup v2 (`VENESECTION_CGROUP_ROOT`) or `systemd-run --user --scope` and fails explicitly if neither backend or a requested controller is available.
- **Reserved guest targets:** `workdir`, `cache.target`, and `mount.target` cannot equal `/`, `/proc`, `/dev`, `/sys`, `/nix`, `/nix/store`, `/tmp`, or `/run`, cannot sit under `/proc/`, `/dev/`, `/sys/`, or `/nix/store/`, and cannot overlap each other. Subpaths under `/tmp/*` and `/run/*` are allowed.
- **Cache TTL & `max_size` semantics:** `ttl` must be strictly positive (`> 0`) or `"forever"`. Ephemeral directories simply omit `[[cache]]`. When two projects declare the same `scope = "shared"` cache name with different TTLs, the **longest TTL wins** (`"forever"` beats any finite duration). Optional `max_size` enforces a soft byte quota via LRU eviction (oldest `max(atime, mtime)` first, tie-broken by path, pruning emptied subdirectories bottom-up) during `cache prune` and auto-prune without following symlinks or counting hardlinks twice; for `scope = "shared"` caches, if a cache was previously unlimited (`0`) it adopts the configured quota, and when both projects specify a quota the **largest `max_size` wins** so a smaller project does not wipe a larger project's shared cache. `max_size` does **not** affect `env_id`. Active sessions always protect their bound caches and GC roots from TTL expiry and LRU eviction.

## Starter Templates (`venesection init --template`)

Generate a ready-to-use pinned `system.conf` with curated `devtools`, `[env]`, and `[[cache]]` quotas:

```sh
venesection init --list-templates
venesection init --template rust --name my-crate
venesection init -t go --name my-svc --packages protobuf
```

| Template | Key `devtools` | Caches (`ttl`, `scope`, `max_size`) | Notes |
| :--- | :--- | :--- | :--- |
| `blood` | `clang_21`, `lld`, `pkg-config`, `gnutar`, `gzip`, `xz` | `blood` (`/root/.cache/blood`, `30d`, `shared`, `4G`) | SHA-256-verified Blood `0.0.23` `on_create` install hook (versioned `toolchain-0.0.23` + `/usr/local/bin/blood` symlink, matching root `/system.conf`) |
| `rust` | `rustc`, `cargo`, `clippy`, `rustfmt`, `pkg-config`, `gcc` | `cargo` (`/root/.cargo`, `14d`, `shared`, `8G`), `cargo-target` (`/root/.cache/cargo-target`, `7d`, `project`, `8G`) | Sets `CARGO_TARGET_DIR` outside `/work` to keep host checkout clean |
| `go` | `go`, `gopls`, `golangci-lint` | `gomod` (`/root/go/pkg/mod`, `14d`, `shared`, `4G`), `gobuild` (`/root/.cache/go-build`, `7d`, `project`, `4G`) | Sets `GOPATH`, `GOMODCACHE`, and `GOCACHE` |
| `python` | `python3`, `uv`, `ruff` | `uv` (`/root/.cache/uv`, `14d`, `shared`, `4G`), `pip` (`/root/.cache/pip`, `14d`, `shared`, `2G`) | Sets `UV_CACHE_DIR`, `PIP_CACHE_DIR`, `PYTHONDONTWRITEBYTECODE=1` |
| `node` | `nodejs_22`, `pnpm` | `pnpm-store` (`/root/.local/share/pnpm/store`, `14d`, `shared`, `4G`), `npm-cache` (`/root/.cache/npm`, `14d`, `shared`, `2G`) | Sets `PNPM_HOME`, `npm_config_cache`, `XDG_CACHE_HOME` |

## Ready-to-Use Language Cache Recipes

```toml
# Blood (used by Venesection's own /system.conf)
[[cache]]
name = "blood"
target = "/root/.cache/blood"
ttl = "30d"
scope = "shared"

# Rust / Cargo
[[cache]]
name = "cargo"
target = "/root/.cargo"
ttl = "14d"
scope = "shared"

# Go modules + build cache
[[cache]]
name = "gomod"
target = "/root/go/pkg/mod"
ttl = "14d"
scope = "shared"

[[cache]]
name = "gobuild"
target = "/root/.cache/go-build"
ttl = "7d"
scope = "shared"

# Python (pip / uv)
[[cache]]
name = "pip"
target = "/root/.cache/pip"
ttl = "7d"
scope = "shared"

# Node (pnpm store)
[[cache]]
name = "pnpm"
target = "/root/.local/share/pnpm/store"
ttl = "14d"
scope = "shared"
```
