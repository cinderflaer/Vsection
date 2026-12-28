# `system.conf` Specification

`system.conf` is a single flat TOML file defining a reproducible, zero-Nix Vsection workspace. `vsection` stores exact resolved store paths, hashes, and `cache.nixos.org-1` Ed25519 signatures in the companion `system.lock` file.

## Full Schema

```toml
# Required identity & channel
name = "myproj"                 # required: [a-zA-Z0-9._-]{1,64}, cannot start with '.'
channel = "26.05"               # optional: default "26.05" (also accepts "25.11", "unstable", etc.)

# Flat list of friendly app names (with optional @version tags) or raw nixpkgs attribute names
apps = [
    "git",
    "ripgrep",
    "node@22",
    "python@3.12",
    "rust",
]

# Optional runtime settings (all optional with safe defaults)
hostname = "myproj"             # optional: defaults to name (written to upper/etc at runtime)
shell = "/bin/bash"             # optional: defaults to "/bin/bash"
workdir = "/work"               # optional: normalized absolute guest path, default "/work"
user = "root"                   # optional: default guest user ("root", "nobody", "<name>", "<uid>", "<uid>:<gid>", or "<name>:<uid>:<gid>")
mode = "ns"                     # optional: backend mode ("ns" default rootless, "nspawn", or "vm")
network = true                  # optional: true|"host" (host netns), false|"none" (CLONE_NEWNET), or "allowlist" (CLONE_NEWNET + Pure-Blood HTTP/CONNECT proxy)
allow_hosts = []                # optional: outbound host allowlist (implies network = "allowlist" when non-empty)
publish = []                    # optional: isolated port forwards (["8080:3000", "127.0.0.1:8080:3000"])
env_passthrough = []            # optional: host env keys resolved live at runtime (never written to session.json)
ttl = "2h"                      # optional: idle session expiry (reaped by cache prune)
gui = false                     # optional: true = Wayland socket + /dev/dri passthrough
base = "linux-fhs"              # optional: default "linux-fhs"

[env]
LANG = "C.UTF-8"
RUST_BACKTRACE = "1"

[setup]
# Run once inside the fresh guest during `vsection up`.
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

# Optional resource limits enforced via rootless cgroups v2
# (uses VSECTION_CGROUP_ROOT if set, else systemd-run --user --scope)
# [limits]
# memory_max = "2G"             # B, K/KiB, M/MiB, G/GiB, T/TiB (base-1024), KB/MB/GB/TB (base-1000), or raw bytes
# pids_max = 256                # positive integer >= 1
# cpu_quota = "150%"            # positive percentage ("50%", "150%", "25.5%") or "<quota_us> <period_us>"

# Optional KVM microVM backend tuning (used only when mode = "vm")
# [vm]
# vcpus = 2                     # integer in 1..=256 (default: 2)
# memory = "2G"                 # size >= 128M and <= 1T (default: "2G")
# kernel = "/boot/bzImage"      # optional absolute path (falls back to VSECTION_VM_KERNEL, /run/current-system/kernel, /boot/vmlinuz)
# initrd = "/boot/initrd"       # optional absolute path
# virtiofsd = "/usr/libexec/virtiofsd" # optional absolute path

# Optional explicit host bind mounts (NONE by default)
# [[mount]]
# host = "~/.gitconfig"         # directory, regular file, or Unix domain socket
# target = "/root/.gitconfig"
# mode = "ro"                   # "ro" (default, strictly enforced) or "rw"
# optional = false              # false (default) fails `up` fast if host path is missing
```

## Friendly App Aliases & `@version` Tags

Vsection ships a curated catalog in [`/pkg/conf/apps.blood`](/pkg/conf/apps.blood) (searchable via `vsection search [QUERY]`):

- **Languages & runtimes:** `python`, `python@3.11`, `python@3.12`, `python@3.13`, `node` (`nodejs`), `node@20`, `node@22`, `node@24`, `clang`, `clang@18`..`clang@21`, `lld`, `lld@18`..`lld@21`, `llvm`, `gcc`, `rust` (expands to `rustc`, `cargo`, `clippy`, `rustfmt`), `go`
- **Build & CLI tools:** any raw package attribute name (e.g. `git`, `ripgrep`, `fd`, `jq`, `curl`, `tar`, `gzip`, `pnpm`, `uv`, `ruff`) also works.
- Use `vsection add <app...>` and `vsection remove <app...>` to update `apps = [...]` and `system.lock` inline while preserving comments and formatting.

## Auto-Managed `system.lock`

`vsection init`, `vsection add`, `vsection remove`, `vsection lock`, and `vsection update` generate and update `system.lock`. It records:

- Pinned channel and resolved package store paths for every entry in `apps`
- Transitive closure references fetched from `cache.nixos.org`
- `narinfo` `NarHash`, `FileHash`, `FileSize`, compression (`zst`/`xz`), and `cache.nixos.org-1` Ed25519 signature

Pass `--frozen` to `build`, `up`, or `run` (e.g. in CI) to require an exact, up-to-date `system.lock` with zero network metadata resolution.

## Validation & Reproducibility Rules

- **Canonical `env_id`:** 16 lowercase hex chars from BLAKE3 over `(base, channel, resolved store closure)`. Two projects with the same inputs share one cached rootfs under `<cache_dir>/rootfs/<env_id>` while keeping isolated per-session `/etc/{hosts,passwd,group,profile}`. `mode`, `[vm]`, `user`, `network`, `allow_hosts`, `publish`, `env_passthrough`, `ttl`, and `[limits]` do **not** affect `env_id`. All 3 backends share the same FHS rootfs.
- **Isolation backend (`mode` + `[vm]`):** Defaults to `"ns"` (rootless Linux namespaces + `overlayfs`, zero external daemons). `"nspawn"` shells out to `systemd-nspawn` (requires root privileges unless overridden with `VSECTION_NSPAWN_BIN` for testing). `"vm"` launches a KVM microVM via `qemu-system-<arch>` (`q35,accel=kvm` on `x86_64`, `virt,accel=kvm` on `aarch64`) with `virtiofsd` (`vhost-user-fs-pci` + `memory-backend-memfd`) sharing `rootfs`, `work`, `nixstore`, and every configured cache, plus QMP socket (`vm-qmp.sock`) and serial log (`vm-console.log`). `network = "allowlist"` is currently supported only with `mode = "ns"`.
- **Outbound network modes (`network` + `allow_hosts`):** Accepts booleans (`true` = `"host"`, `false` = `"none"`) or explicit strings (`"host"`, `"none"`, `"allowlist"`). In `"allowlist"` mode, `allow_hosts` (or `[network].allow`) must be non-empty; entries support exact hosts (`github.com`, defaulting to ports `80`/`443`), wildcard subdomains (`*.nixos.org`, matching subdomains only), explicit ports (`registry.npmjs.org:443`), wildcard ports (`api.example.com:*`), and bracketed IPv6 (`[::1]:8443`). The guest runs inside an isolated `CLONE_NEWNET` namespace with only `lo` and a `127.0.0.1:3128` loopback bridge to the host-side pure-Blood HTTP/CONNECT proxy; private/loopback/link-local/metadata IPs are blocked unless explicitly named in `allow_hosts` (preventing DNS-rebinding SSRF).
- **Non-root guest user (`user` / `--user`):** Defaults to `"root"` (zero-overhead fast path). When a non-root user is selected (`uid != 0 || gid != 0`), Vsection ensures `/etc/passwd`, `/etc/group`, and `/home/<name>` exist in the session's ephemeral `overlayfs` `upper/` (using `O_NOFOLLOW`), then creates a nested `CLONE_NEWUSER` mapping `<uid> 0 1` and `<gid> 0 1`. `[setup].on_create` hooks always run as `root`. `65535` (`overflowuid`) and IDs `> 2147483647` are rejected.
- **Resource limits (`[limits]`):** When omitted, session creation uses the zero-overhead in-memory `spawn_anchor_direct` path. When set, Vsection enforces limits via direct delegated cgroup v2 (`VSECTION_CGROUP_ROOT`) or `systemd-run --user --scope` and fails explicitly if neither backend or a requested controller is available.
- **Reserved guest targets:** `workdir`, `cache.target`, and `mount.target` cannot equal `/`, `/proc`, `/dev`, `/sys`, `/nix`, `/nix/store`, `/tmp`, or `/run`, cannot sit under `/proc/`, `/dev/`, `/sys/`, or `/nix/store/`, and cannot overlap each other. Subpaths under `/tmp/*` and `/run/*` are allowed.
- **Cache TTL & `max_size` semantics:** `ttl` must be positive (`> 0`) or `"forever"`. Ephemeral directories omit `[[cache]]`. When two projects declare the same `scope = "shared"` cache name with different TTLs, the **longest TTL wins** (`"forever"` beats any finite duration). Optional `max_size` enforces a soft byte quota via LRU eviction (oldest `max(atime, mtime)` first, tie-broken by path) during `cache prune` and auto-prune without following symlinks or counting hardlinks twice. Active sessions protect their bound caches and rootfs from TTL expiry and LRU eviction.

## Starter Templates (`vsection init --template`)

Generate a ready-to-use zero-Nix `system.conf` (+ `system.lock`) with curated `apps`, `[env]`, and `[[cache]]` quotas:

```sh
vsection init --list-templates
vsection init --template rust --name my-crate
vsection init -t go --name my-svc --apps protobuf
```

| Template | Key `apps` | Caches (`ttl`, `scope`, `max_size`) | Notes |
| :--- | :--- | :--- | :--- |
| `blood` | `clang@21`, `lld@21`, `pkg-config`, `tar`, `gzip`, `xz` | `blood` (`/root/.cache/blood`, `30d`, `shared`, `4G`) | SHA-256-verified Blood `0.0.26` `on_create` install hook (versioned `toolchain-0.0.26` + `/usr/local/bin/blood` symlink, matching root `/system.conf`) |
| `rust` | `rust`, `pkg-config`, `gcc` | `cargo` (`/root/.cargo`, `14d`, `shared`, `8G`), `cargo-target` (`/root/.cache/cargo-target`, `7d`, `project`, `8G`) | Sets `CARGO_TARGET_DIR` outside `/work` to keep host checkout clean |
| `go` | `go`, `gopls`, `golangci-lint` | `gomod` (`/root/go/pkg/mod`, `14d`, `shared`, `4G`), `gobuild` (`/root/.cache/go-build`, `7d`, `project`, `4G`) | Sets `GOPATH`, `GOMODCACHE`, and `GOCACHE` |
| `python` | `python`, `uv`, `ruff` | `uv` (`/root/.cache/uv`, `14d`, `shared`, `4G`), `pip` (`/root/.cache/pip`, `14d`, `shared`, `2G`) | Sets `UV_CACHE_DIR`, `PIP_CACHE_DIR`, `PYTHONDONTWRITEBYTECODE=1` |
| `node` | `node@22`, `pnpm` | `pnpm-store` (`/root/.local/share/pnpm/store`, `14d`, `shared`, `4G`), `npm-cache` (`/root/.cache/npm`, `14d`, `shared`, `2G`) | Sets `PNPM_HOME`, `npm_config_cache`, `XDG_CACHE_HOME` |
