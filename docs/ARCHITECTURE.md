# Architecture

<p align="center"><img src="/docs/assets/vsection-arch.svg" alt="Vsection Architecture" width="100%"></p>

Vsection is a single-workspace, **100% Pure Blood `v0.0.30`** repository rooted at [`/workspace.blood`](/workspace.blood) with **zero Nix CLI dependency**.
The workspace contains **5 packages** (**39** source/test `.blood` files across `pkg/` and `vsection/`, **45** total `.blood` files including manifests) with **0** `.c`/`.h` source files and **0** `std.Unsafe` blocks. The workspace test suite comprises **121** unit and live rootless E2E tests (`blood test --show-output`), gated by [`/.github/workflows/ci.yml`](/.github/workflows/ci.yml).

## Workspace Layout

| Package | Path | Files | Capabilities / FFI | Responsibility |
| :--- | :--- | ---: | :--- | :--- |
| `conf` | [`/pkg/conf/`](/pkg/conf/package.blood) | 8 | `caps: []` (pure) | Flat app-list `system.conf` TOML parsing, friendly app catalog & `@version` alias expansion (`apps.blood`), `system.lock` codec (`lockfile.blood`), starter templates (`templates.blood`), shell completions (`completions.blood`), strict validation (`validate.blood`), canonical BLAKE3 `env_id` |
| `store` | [`/pkg/store/`](/pkg/store/package.blood) | 8 | `caps: []` (pure) | Pure-Blood `cache.nixos.org` binary cache client: `nixbase32` encoding/decoding, `narinfo` parser & `cache.nixos.org-1` Ed25519 signature verification, Hydra channel metadata (`hydra.blood`), HTTP retry & `Retry-After` backoff (`retry.blood`), zero-copy NAR archive reader/writer (`nar.blood`), FHS rootfs layout builder (`rootfs.blood`) |
| `state` | [`/pkg/state/`](/pkg/state/package.blood) | 3 | `caps: []` (pure, `deps: []`) | XDG state/cache layout resolution, `@derive(std.Json)` codecs (`SessionRecord`, `SessionStats`, `DoctorReport`, `OutdatedReport`, `CacheMeta`, `GcRootMeta`, `SnapshotMeta`), `fs_backend_name`, shared longest-TTL merge, session/cache expiry math, `/proc/<pid>/stat` last-`)` parser, session auto-selection |
| `linux_ns` | [`/pkg/linux_ns/`](/pkg/linux_ns/package.blood) | 16 | `ffi` (`c_sources: []`) | Direct glibc `extern service Linux` bindings: rootless `unshare`/`uid_map`/`gid_map`, `overlayfs` + `pivot_root`, `/proc/self/mountinfo`-preserving RO bind mounts, `anchor.sock` control loop, `spawn_anchor_direct`, rootless cgroups v2 (`cgroup.blood`), `setns` join/exec with `pidfd_open` `--timeout`, isolated TCP port forwarding (`portfwd.blood`), live preflight probes & cgroup/proc stats (`doctor.blood`), `pidfd_open` teardown, `*at` + `d_type` symlink-safe wipe, Btrfs `FICLONE` CoW `--copy` & `copy_tree_snapshot`, HTTP/CONNECT allowlist proxy (`proxy.blood`) |
| `vsection` | [`/vsection/`](/vsection/package.blood) | 9 | `Host` + `allow_ffi: true` | CLI parser (`cli.blood`), store/lock/parallel-fetch/outdated orchestration (`store_ops.blood`), native Pure-Blood MCP stdio JSON-RPC 2.0 server (`mcp.blood`, **20 tools** with `@derive(std.Json, std.JsonSchema)` schemas), cache & idle-session TTL reaping (`cache_ops.blood`), session/fork/stats/doctor orchestration (`session_ops.blood`), unit & live rootless E2E test suites (`e2e_tests.blood`, `mcp_tests.blood`) |

## Runtime Lifecycle

```mermaid
sequenceDiagram
    participant Host as Host Agent / CLI
    participant Store as pkg/store (cache.nixos.org)
    participant Anchor as PID-1 Anchor (user+mnt+uts+pid)
    participant Kernel as Linux Kernel (overlayfs / pidfd)

    Host->>Host: Parse system.conf -> check system.lock / env_id
    Host->>Store: Fetch missing narinfos (verify Ed25519) + NARs (zstd/xz)
    Store-->>Host: Unpacked <cache_dir>/store + <cache_dir>/rootfs/<env_id>
    Host->>Anchor: spawn_anchor_direct() (in-memory fork, ready pipe)
    Anchor->>Kernel: bind anchor.sock (supports >107B via fchdir)
    Anchor->>Kernel: unshare(USER|PID[|NET]) + uid_map 0->host_uid
    Anchor->>Kernel: fork PID 1 -> unshare(NS|UTS) + seed_upper_dirs (/etc/{hosts,passwd,profile})
    Anchor->>Kernel: mount overlayfs(userxattr) + tmpfs(/tmp,/run) + /dev + <cache_dir>/store -> /nix/store(RO) + /work + caches + mounts
    Anchor->>Kernel: mount /proc + pivot_root(".", ".") + umount2(".", MNT_DETACH)
    Anchor-->>Host: ready pipe "OK:<pid>:<start_ticks>"
    Host->>Anchor: exec/enter -> setns(user,mnt,uts,pid[,net]) + fork() + execve()
    Host->>Kernel: down -> pidfd_open(pid) + re-verify start_ticks
    Host->>Anchor: anchor.sock "SHUTDOWN" -> exit_raw(0)
    Kernel-->>Host: pidfd POLLIN wakeup (reaps all guest PIDs & destroys mount ns)
    Host->>Kernel: wipe_dir_safe() via openat + getdents64(d_type) + unlinkat
```

## Key Design Decisions

### 1. Zero-Nix Store Client (`pkg/store`) + Read-Only `/nix/store` Bind Mount
`pkg/store` implements the full binary cache protocol in pure Blood (`caps: []`, zero `std.Unsafe`, zero Nix CLI calls):
- `nixbase32.blood`: Nix's custom base32 alphabet for store path hashes and NAR digests.
- `narinfo.blood`: Strict `narinfo` parsing and Ed25519 signature verification against `cache.nixos.org-1`.
- `hydra.blood`: Resolves channel revisions and package store paths from Hydra metadata without running `nix`.
- `nar.blood`: Zero-copy NAR archive reader and tree unpacker (`.nar.zst` decompressed in-process via Pure Blood `std.compress.zstd`; optional `xz` binary fallback only for legacy `.nar.xz` archives).
- `rootfs.blood`: Generates deterministic FHS rootfs symlink trees referencing `<cache_dir>/store`.

At runtime, Vsection bind-mounts `<cache_dir>/store` read-only at `/nix/store` inside the guest sandbox (`MS_BIND | MS_REMOUNT | MS_RDONLY | existing_flags`). On hosts that already have a matching `/nix/store` entry, `store_ops.blood` uses a local CoW reflink fast-path unless `VSECTION_NO_HOST_STORE=1` is set (as exercised in CI and remote-fetch E2E tests).

### 2. Shared Generic Rootfs Closure + Runtime `upper/etc/`
`conf.compute_env_id` hashes `(base, channel, resolved closure)`. Per-session `hostname`, `shell`, and `workdir` are written into `<session>/upper/etc/{hosts,passwd,profile}` before mounting `overlayfs`, allowing projects with identical packages to share one cached rootfs under `<cache_dir>/rootfs/<env_id>` without cross-project cache poisoning.

### 3. Zero-C Pure-Blood Linux FFI (`pkg/linux_ns`)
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
| Dynamic linker (`rootfs.blood`) | `/lib64/ld-linux-x86-64.so.2` | `/lib/ld-linux-aarch64.so.1` |

### 4. Security & Isolation Invariants

- **`--worktree` `.git` bind mount & trust boundary:** When `--worktree <REPO>` is passed, Vsection creates a git worktree at `<session>/work` and bind-mounts `<REPO>/.git` read-write so `git status`/`diff`/`commit` work inside the sandbox. This grants the guest write access to that repository's `.git` metadata (branches, index, objects). Use `--copy` instead of `--worktree` for untrusted code.
- **Strict read-only mounts (`mode = "ro"` and `/nix/store`):** `query_mount_flags` scans `/proc/self/mountinfo` in place to preserve every locked host mount flag (`nosuid`, `nodev`, `noexec`, `noatime`, `nodiratime`, `relatime`, `strictatime`), remounts with `MS_BIND | MS_REMOUNT | MS_RDONLY | existing_flags`, and fails closed on `Errno`.
- **Symlink-safe teardown (`wipe_dir_safe`):** Runs after the PID-1 anchor exits (`pidfd` `POLLIN` + `is_anchor_alive == false`), traverses via `O_DIRECTORY | O_NOFOLLOW`, unlinks non-directories via `unlinkat(dirfd, name, 0)`, and restores `0700` on `0555`/`0000` directories only after confirming `S_IFDIR` with `O_NOFOLLOW` / `AT_SYMLINK_NOFOLLOW`.
- **PID-reuse protection:** Every `is_anchor_alive` and `stop_anchor` check compares `(anchor_pid, anchor_start_ticks)` parsed from field 22 after the last `)` in `/proc/<pid>/stat` (and re-verifies right after `pidfd_open` and before `SIGKILL`).
- **Reserved mount target protection:** `pkg/conf` rejects `..`, NUL bytes, relative paths, overlapping targets, and reserved roots (`/`, `/proc`, `/dev`, `/sys`, `/nix`, `/nix/store`, `/tmp`, `/run`, plus subpaths under `/proc/`, `/dev/`, `/sys/`, `/nix/store/`). Subpaths under `/tmp/*` and `/run/*` are mounted *after* their `tmpfs` parents.
- **Outbound network allowlist proxy (`pkg/linux_ns/proxy.blood`):** When `network = "allowlist"`, the anchor unshares `CLONE_NEWNET`, brings up `lo`, bind-mounts `<session>/proxy.sock` into guest `/run/vsection-proxy.sock`, and bridges `127.0.0.1:3128` to the host-side pure-Blood HTTP/CONNECT proxy. Private, loopback, link-local, metadata, and ULA IPs are blocked unless named as a non-wildcard rule in `allow_hosts`.
- **Non-root execution via nested user namespace (`--user` / `user`):** Root sessions (`uid == 0 && gid == 0`) keep the zero-overhead fast path untouched. For non-root specs, `join_and_exec` updates `/etc/passwd` and `/etc/group` with `O_NOFOLLOW | O_APPEND`, ensures `<home>` exists, then calls `unshare(CLONE_NEWUSER)` mapping `<uid> 0 1` and `<gid> 0 1` (`setgroups = "deny"`).
- **Zero Nix CLI invariant:** `.github/workflows/ci.yml` enforces zero `nix build`, `nix flake`, or `run_nix_cmd` calls anywhere in `pkg/` or `vsection/`.

### 5. Optional Heavier Backends (`mode = "nspawn"` and `mode = "vm"`)

All three backends share the exact same cached FHS rootfs (`env_id` is invariant across `mode` and `[vm]`). Pure argv builders live in [`/pkg/linux_ns/backends.blood`](/pkg/linux_ns/backends.blood) so they are unit-testable without root or KVM.

| Backend (`mode`) | Isolation Boundary | Root Required | Filesystem Sharing | Networking | Teardown |
| :--- | :--- | :--- | :--- | :--- | :--- |
| `"ns"` *(default)* | Rootless `user`+`mnt`+`uts`+`pid`[+`net`] namespaces | No | `overlayfs(userxattr)` + bind mounts | `host`, `none`, or `allowlist` proxy | `anchor.sock` `SHUTDOWN` + `pidfd_open` + `wipe_dir_safe` |
| `"nspawn"` | `systemd-nspawn` container | Yes (`sudo`) | `--overlay` + `--bind` / `--bind-ro` | `host` or `none` (`--private-network`) | PID-reuse-safe `SIGTERM` -> `pidfd_open` -> `SIGKILL` + `wipe_dir_safe` |
| `"vm"` | KVM microVM (`qemu-system-x86_64` `q35` / `qemu-system-aarch64` `virt`) | No (`/dev/kvm` RW) | `virtiofsd` (`vhost-user-fs-pci` + `memory-backend-memfd`) for `rootfs`, `work`, `nixstore`, `cache_<N>` | `host` (slirp `user`) or `none` (`-nic none`) | QMP `quit` + PID-reuse-safe stop of QEMU and every `virtiofsd` helper PID + `wipe_dir_safe` |
