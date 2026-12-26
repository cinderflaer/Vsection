# Benchmarks

All numbers below are measured directly on hardware — never estimated.

## Test Environment

- **Host:** Linux `7.3.10` `x86_64-linux` (NixOS 26.05), AMD Ryzen 5 7600 (6 cores / 12 threads), 30 GiB RAM, Btrfs root and home volumes.
- **Binary:** Pure Blood `v0.0.23`, compiled with `blood build venesection.main --release --opt 3`:
  - **Binary size:** `1.7 MB` (`1,767,184 bytes`)
  - **Peak child RSS (`warm_run`):** `14.30 MB` (`14,640 KB`)
  - **Test suite (as of `v0.1.1`):** `35/35` passing (`blood test`), `0` lint warnings/errors (`blood lint`), `0` `.c`/`.h` files, `0` `std.Unsafe`.

## `v0.1.1` vs `v0.1.0` Latency Comparison

10-iteration medians (5-iteration medians for 2,000-file tree benchmarks) after 1 warmup iteration, using isolated `VENESECTION_STATE_DIR` and `VENESECTION_CACHE_DIR` on Btrfs with a minimal pinned `system.conf` (historical `v0.1.x` schema: `devtools = ["git", "jq"]`, now `apps = ["git", "jq"]`; 1 shared `[[cache]]`, `on_create = []`):

| Operation | `v0.1.0` (`a5744df`) | `v0.1.1` (Optimized) | Min (`v0.1.1`) | Max (`v0.1.1`) | Speedup |
| :--- | ---: | ---: | ---: | ---: | :--- |
| `warm_build` (GC-root cache hit) | `1.08 ms` | **`0.98 ms`** | `0.85 ms` | `1.15 ms` | **`1.10x`** |
| `warm_up` (spawn userns + overlayfs + pivot_root) | `8.25 ms` | **`4.28 ms`** | `4.09 ms` | `4.67 ms` | **`1.93x`** |
| `warm_exec` (`setns` + `fork` + `/bin/true`) | `2.18 ms` | **`2.10 ms`** | `1.97 ms` | `2.45 ms` | **`1.04x`** |
| `warm_down` (graceful shutdown + complete wipe) | `27.59 ms` | **`5.39 ms`** | `4.57 ms` | `5.67 ms` | **`5.12x`** |
| `warm_run` (full `up` + `exec /bin/true` + `down`) | `~38.0 ms`* | **`9.81 ms`** | `9.19 ms` | `10.51 ms` | **`3.87x`** |
| `up_copy_2000_files` (`--copy` 20 dirs × 100 files) | `145.03 ms` | **`66.91 ms`** | `64.48 ms` | `69.97 ms` | **`2.17x`** |
| `down_wipe_2000_files` (stop + wipe 2,000 files) | `77.61 ms` | **`50.64 ms`** | `49.74 ms` | `53.17 ms` | **`1.53x`** |

*\*Note: `v0.1.0` failed `warm_run` when `anchor.sock` exceeded Linux's 107-byte `sun_path` limit (fixed in `v0.1.1` via `fchdir` relative socket bind/connect); `~38 ms` reflects the `v0.1.0` E2E warm `run` measurement (`39 ms` in `f58c8df`).*

```text
v0.1.1 vs v0.1.0 Baseline  (█ = v0.1.1, ░ = v0.1.0 100%, min 1 block)

warm_build (GC-root hit)     ██████████████████████░░   1.10x faster   (0.98 ms vs 1.08 ms)
warm_up (rootless sandbox)   ████████████░░░░░░░░░░░░   1.93x faster   (4.28 ms vs 8.25 ms)
warm_down (pidfd + wipe)     █████░░░░░░░░░░░░░░░░░░░   5.12x faster   (5.39 ms vs 27.59 ms)
warm_run (spawn+exec+wipe)   ██████░░░░░░░░░░░░░░░░░░   3.87x faster   (9.81 ms vs ~38.0 ms)
up --copy (2,000 files)      ███████████░░░░░░░░░░░░░   2.17x faster   (66.91 ms vs 145.03 ms)
down wipe (2,000 files)      ████████████████░░░░░░░░   1.53x faster   (50.64 ms vs 77.61 ms)
```

## What Changed in `v0.1.1`

1. **Kernel-event `pidfd_open` teardown (`5.12x` faster `warm_down`):** Replaced the fixed `usleep(25000)` exit polling loop in `pkg/linux_ns/anchor.blood` with `SYS_pidfd_open` (`434`) + `poll(pidfd, POLLIN, 2000)` + socket ACK read, waking the exact microsecond the PID-1 anchor exits (with PID-reuse re-verification and adaptive microsecond backoff fallback).
2. **Direct in-memory anchor spawn (`1.93x` faster `warm_up`):** Added `spawn_anchor_direct` in `pkg/linux_ns/anchor.blood`, eliminating the `anchor.json` atomic disk write, self `execve("__anchor")`, Blood runtime re-init, and JSON decode on every `up`/`run`.
3. **Btrfs/XFS `FICLONE` CoW `--copy` (`2.17x` faster 2,000-file copy, zero extra disk blocks):** Added `copy_tree_cow` in `pkg/linux_ns/copy.blood` using `openat` + `getdents64` (`d_type`) + `mkdirat` + `ioctl(FICLONE)` with `copy_file_range` and 64 KB `read`/`write` fallbacks while preserving symlinks and executable permissions.
4. **Directory-FD `*at` + `d_type` symlink-safe wipe (`1.53x` faster 2,000-file wipe):** Rewrote `wipe_dir_safe` in `pkg/linux_ns/wipe.blood` to use 32 KB `getdents64` buffers, `d_type` fast paths (zero `lstat` on non-dirs), and relative `unlinkat`/`openat`/`fchmod` syscalls.
5. **Relative `mkdir_rel` + zero-alloc `/proc/self/mountinfo` scan:** Eliminated ~180 redundant prefix `mkdir` syscalls in `seed_upper_dirs` and all per-line `Vec<str>` allocations for non-matching lines in `query_mount_flags`.
6. **O(1) named-session lookup + 60s metadata/prune coalescing:** Named `exec`/`enter`/`path`/`down` read `session.json` directly without scanning `sessions/` or parsing `./system.conf`; `create_session` throttles auto-prune to once per 60s (`.last_prune`, while explicit `cache prune` remains immediate) and skips redundant `meta.json` atomic rewrites within 60s; eliminated duplicate `compute_env_id` hashing.
7. **Arbitrary-length `anchor.sock` paths:** `bind_unix_socket` and `connect_unix_socket` handle paths exceeding Linux's 107-byte `sun_path` limit cleanly via `fchdir` save/restore.

## Reproducing Locally

```sh
blood build venesection.main --release --opt 3 -o target/venesection
VENESECTION_BIN="$PWD/target/venesection" blood test venesection --show-output
```
