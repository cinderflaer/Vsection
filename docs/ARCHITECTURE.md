# Architecture

<p align="center"><img src="/docs/assets/venesection-arch.svg" alt="Venesection Architecture" width="100%"></p>

Venesection is a single-workspace, **100% Pure Blood `v0.0.23`** repository rooted at [`/workspace.blood`](/workspace.blood).
The workspace contains **5 packages** (**30** source/test `.blood` files across `pkg/` and `venesection/`, **36** total `.blood` files including manifests, **22,028** lines) with **0** `.c`/`.h` source files and **0** `std.Unsafe` blocks. The workspace test suite comprises **91** unit and live rootless E2E tests (`blood test --show-output`), gated by [`/.github/workflows/ci.yml`](/.github/workflows/ci.yml).

## Workspace Layout

| Package | Path | Files | Capabilities / FFI | Responsibility |
| :--- | :--- | ---: | :--- | :--- |
| `conf` | [`/pkg/conf/`](/pkg/conf/package.blood) | 5 | `caps: []` (pure) | `system.conf` TOML parsing via `pkg/toml`, strict identifier/path/Nix-ident validation, duration TTL parsing, canonical BLAKE3 `env_id`, comment-preserving CST lock updates, scratch config synthesis |
| `nixgen` | [`/pkg/nixgen/`](/pkg/nixgen/package.blood) | 2 | `caps: []` (pure) | Deterministic `flake.nix` + pinned `flake.lock` v7 generation for generic `linux-fhs` rootfs closures, `[[flake]]` `follows = "nixpkgs"` wiring, `/etc/nixos/flake.lock` + `nix flake metadata` parser |
| `state` | [`/pkg/state/`](/pkg/state/package.blood) | 2 | `caps: []` (pure, `deps: []`) | XDG state/cache layout resolution, `@derive(std.Json)` codecs (`SessionRecord`, `CacheMeta`, `GcRootMeta`, `SnapshotMeta`), `fs_backend_name`, shared longest-TTL merge, expiry math, `/proc/<pid>/stat` last-`)` parser, session auto-selection |
| `linux_ns` | [`/pkg/linux_ns/`](/pkg/linux_ns/package.blood) | 13 | `ffi` (`c_sources: []`) | Direct glibc `extern service Linux` bindings: rootless `unshare`/`uid_map`/`gid_map`, `overlayfs` + `pivot_root`, `/proc/self/mountinfo`-preserving RO bind mounts, `anchor.sock` control loop, `spawn_anchor_direct`, rootless cgroups v2 (`cgroup.blood`: direct `cgroupfs` + `systemd-run --user --scope`), `setns` join/exec, `pidfd_open` teardown, `*at` + `d_type` symlink-safe wipe, Btrfs `FICLONE` CoW `--copy` & `copy_tree_snapshot`, `statfs` FS detection, `rename` atomic swaps |
| `venesection` | [`/venesection/`](/venesection/package.blood) | 8 | `Host` + `allow_ffi: true` | CLI parser, native Pure-Blood MCP stdio JSON-RPC 2.0 server (`mcp.blood`), Nix/lock/build orchestration, cache lifecycle & 60s auto-prune throttling, session orchestration (`up`/`enter`/`exec`/`down`/`run`), unit & live rootless E2E test suites |

## Runtime Lifecycle

```mermaid
sequenceDiagram
    participant Host as Host Agent / CLI
    participant Anchor as PID-1 Anchor (user+mnt+uts+pid)
    participant Kernel as Linux Kernel (overlayfs / pidfd)

    Host->>Host: Resolve system.conf -> env_id -> GC-root /nix/store hit (0.98ms)
    Host->>Anchor: spawn_anchor_direct() (in-memory fork, ready pipe)
    Anchor->>Kernel: bind anchor.sock (supports >107B via fchdir)
    Anchor->>Kernel: unshare(USER|PID[|NET]) + uid_map 0->host_uid
    Anchor->>Kernel: fork PID 1 -> unshare(NS|UTS) + seed_upper_dirs (/etc/{hosts,passwd,profile})
    Anchor->>Kernel: mount overlayfs(userxattr) + tmpfs(/tmp,/run) + /dev + /nix/store(RO) + /work + caches + mounts
    Anchor->>Kernel: mount /proc + pivot_root(".", ".") + umount2(".", MNT_DETACH)
    Anchor-->>Host: ready pipe "OK:<pid>:<start_ticks>"
    Host->>Anchor: exec/enter -> setns(user,mnt,uts,pid[,net]) + fork() + execve()
    Host->>Kernel: down -> pidfd_open(pid) + re-verify start_ticks
    Host->>Anchor: anchor.sock "SHUTDOWN" -> exit_raw(0)
    Kernel-->>Host: pidfd POLLIN wakeup (reaps all guest PIDs & destroys mount ns)
    Host->>Kernel: wipe_dir_safe() via openat + getdents64(d_type) + unlinkat
```

## Key Design Decisions

### 1. Shared Generic Rootfs Closure + Runtime `upper/etc/`
`conf.compute_env_id` hashes only `(base, nix.rev, nix.nar_hash, sorted devtools, sorted flakes)`. Per-session `hostname`, `shell`, and `workdir` are written into `<session>/upper/etc/{hosts,passwd,profile}` before mounting `overlayfs`, allowing projects with identical packages to share one `/nix/store` GC root (`0.98 ms` hit) without cross-project cache poisoning.

### 2. Zero-C Pure-Blood Linux FFI (`pkg/linux_ns`)
All Linux syscalls bind directly to standard glibc symbols via Blood's `extern service Linux` with `c_sources: []` and zero `std.Unsafe`. Architecture-dependent constants are detected at runtime via `uname(2)` (`utsname.machine` at byte offset `260`) in [`/pkg/linux_ns/arch.blood`](/pkg/linux_ns/arch.blood):

| Constant / Offset | `x86_64-linux` | `aarch64-linux` |
| :--- | ---: | ---: |
| `SYS_PIVOT_ROOT` | `155` | `41` |
| `SYS_GETDENTS64` | `217` | `61` |
| `SYS_PIDFD_OPEN` | `434` | `434` |
| `O_DIRECTORY` | `65536` (`0o200000`) | `16384` (`0o40000`) |
| `O_NOFOLLOW` | `131072` (`0o400000`) | `32768` (`0o100000`) |
| `struct stat` size | `144` bytes | `128` bytes |
| `st_mode` offset | `24` | `16` |
| `st_rdev` offset | `40` | `32` |
| `st_size` / `st_atime` / `st_mtime` | `48` / `72,80` / `88,96` | `48` / `72,80` / `88,96` |
| Dynamic linker (`nixgen`) | `/lib64/ld-linux-x86-64.so.2` | `/lib/ld-linux-aarch64.so.1` |

- `FICLONE` (`0x40049409`) via `ioctl` with automatic fallback to `copy_file_range` and 64 KB `read`/`write`.
- Relative `*at` family (`openat`, `unlinkat`, `fstatat`, `fchmod`, `fchmodat`, `mkdirat`, `symlinkat`, `readlinkat`) for TOCTOU-resistant symlink-safe teardown and fast CoW copying.

### 3. Security & Isolation Invariants

- **Strict read-only mounts (`mode = "ro"` and `/nix/store`):** `query_mount_flags` scans `/proc/self/mountinfo` in place to preserve every locked host mount flag (`nosuid`, `nodev`, `noexec`, `noatime`, `nodiratime`, `relatime`, `strictatime`), remounts with `MS_BIND | MS_REMOUNT | MS_RDONLY | existing_flags`, and fails closed on `Errno`.
- **Symlink-safe teardown (`wipe_dir_safe`):** Runs strictly after the PID-1 anchor has exited (`pidfd` `POLLIN` + `is_anchor_alive == false`), traverses via `O_DIRECTORY | O_NOFOLLOW`, unlinks non-directories via `unlinkat(dirfd, name, 0)`, and restores `0700` on `0555`/`0000` directories only after confirming `S_IFDIR` with `O_NOFOLLOW` / `AT_SYMLINK_NOFOLLOW`.
- **Parallel subtree fan-out (`wipe_dir_safe` and `copy_tree_cow`):** Small trees (`< 64` entries and `< 4` dirs) stay on the zero-overhead sequential fast path. Larger trees partition disjoint subtrees across a bounded `Linux.fork()` worker pool (up to 4 workers, with optional 1-level expansion when top-level has 1–8 dirs such as `<session>/{work,upper,ovl_work,merged}` or `project/{src,target}`). Because Blood v0.0.23's `std.sys.Thread.spawn` cannot hold `needs { Linux }` and `std.tasks.PoolTasks` retains persistent carrier threads across `fork()`, using `Linux.fork()` workers with error pipes and unconditional `waitpid` reaping guarantees pure-Blood `needs { Linux }` access and strictly single-threaded state before any subsequent `spawn_anchor_direct` / `join_and_exec` `fork()`.
- **PID-reuse protection:** Every `is_anchor_alive` and `stop_anchor` check compares `(anchor_pid, anchor_start_ticks)` parsed from field 22 after the last `)` in `/proc/<pid>/stat` (and re-verifies immediately after `pidfd_open` and before `SIGKILL`).
- **Reserved mount target protection:** `pkg/conf` rejects `..`, NUL bytes, relative paths, overlapping targets, and reserved roots (`/`, `/proc`, `/dev`, `/sys`, `/nix`, `/nix/store`, `/tmp`, `/run`, plus subpaths under `/proc/`, `/dev/`, `/sys/`, `/nix/store/`). Subpaths under `/tmp/*` and `/run/*` are mounted *after* their `tmpfs` parents.
- **Arbitrary socket path length:** `bind_unix_socket` and `connect_unix_socket` transparently switch to relative `anchor.sock` via `fchdir` save/restore whenever `sock_path.len() > 107` bytes.
- **Host environment sanitization:** Guest processes receive a clean env (`HOME=<user.home>`, `USER=<user.name>`, `LOGNAME=<user.name>`, clean `PATH`, `SSL_CERT_FILE`, `TERM`, `LANG`, optional `WAYLAND_DISPLAY`/`XDG_RUNTIME_DIR`, optional `HTTP_PROXY`/`HTTPS_PROXY`/`ALL_PROXY`/`NO_PROXY` in allowlist mode, plus `[env]`); host secrets and `BASH_ENV` are never leaked.
- **Outbound network allowlist proxy (`pkg/linux_ns/proxy.blood`):** When `network = "allowlist"`, the anchor always unshares `CLONE_NEWNET` (zero direct internet or raw TCP/UDP/DNS egress), brings up `lo`, bind-mounts the host-side `<session>/proxy.sock` into guest `/run/venesection-proxy.sock`, and bridges `127.0.0.1:3128` inside `anchor_control_loop` to the host proxy. The host-side pure-Blood proxy parses HTTP/1.x `CONNECT` and plain `http://` absolute-form requests (8 KiB header limit, CRLF/Host-smuggling rejection), resolves hostnames via pure-Blood `/etc/hosts` + RFC 1035 UDP DNS (zero `std.Unsafe`, zero `c_sources`), blocks private/loopback/link-local/metadata/ULA IPs unless explicitly named as a non-wildcard rule in `allow`, and relays bytes bidirectionally via `poll()`. Shutdown is PID-reuse-safe via `stop_proxy(proxy_pid, proxy_start_ticks)` (`pidfd_open` + `SIGTERM` + `SIGKILL` fallback) so guests cannot shut down the host proxy over `proxy.sock`.
- **Non-root execution via nested user namespace (`--user` / `[system].user`):** Root sessions (`uid == 0 && gid == 0`) keep the zero-overhead fast path untouched. For non-root specs, `join_and_exec` updates `/etc/passwd` and `/etc/group` with `O_NOFOLLOW | O_APPEND`, ensures `<home>` exists, then calls `unshare(CLONE_NEWUSER)` mapping `<uid> 0 1` and `<gid> 0 1` (with `setgroups = "deny"`) and verifies `getuid() == uid && getgid() == gid`. Because guest root (`0`) maps to the host user in the outer userns, host-owned files in `/work` stay writable with zero permission friction while the process lacks mount capabilities and sees genuine non-root UID/GID.

### 4. Optional Heavier Backends (`mode = "nspawn"` and `mode = "vm"`)

All three backends share the exact same pinned `/nix/store` FHS rootfs (`env_id` is invariant across `[system].mode` and `[vm]`). Pure argv builders live in [`/pkg/linux_ns/backends.blood`](/pkg/linux_ns/backends.blood) so they are unit-testable without root or KVM.

| Backend (`mode`) | Isolation Boundary | Root Required | Filesystem Sharing | Networking | Teardown |
| :--- | :--- | :--- | :--- | :--- | :--- |
| `"ns"` *(default)* | Rootless `user`+`mnt`+`uts`+`pid`[+`net`] namespaces | No | `overlayfs(userxattr)` + bind mounts | `host`, `none`, or `allowlist` proxy | `anchor.sock` `SHUTDOWN` + `pidfd_open` + `wipe_dir_safe` |
| `"nspawn"` | `systemd-nspawn` container | Yes (`sudo`) | `--overlay` + `--bind` / `--bind-ro` | `host` or `none` (`--private-network`) | PID-reuse-safe `SIGTERM` -> `pidfd_open` -> `SIGKILL` + `wipe_dir_safe` |
| `"vm"` | KVM microVM (`qemu-system-x86_64` `q35` / `qemu-system-aarch64` `virt`) | No (`/dev/kvm` RW) | `virtiofsd` (`vhost-user-fs-pci` + `memory-backend-memfd`) for `rootfs`, `work`, `nixstore`, `cache_<N>` | `host` (slirp `user`) or `none` (`-nic none`) | QMP `quit` + PID-reuse-safe stop of QEMU and every `virtiofsd` helper PID + `wipe_dir_safe` |
