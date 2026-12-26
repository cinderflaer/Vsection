# Benchmarks

All numbers below are measured directly on hardware — never estimated or extrapolated. The `v0.0.1` baseline below was measured prior to the `v0.0.3` rename to Vsection.

## Test Environment (`v0.0.1`)

- **Host:** Linux `7.3.10` `x86_64` (AMD Ryzen 5 7600 6-Core Processor), Btrfs.
- **Binary:** Pure Blood `v0.0.24`, compiled with `blood build vsection.main --release --opt 3 -o target/vsection`:
  - **Version:** `vsection 0.0.1`
  - **Binary size:** `3.01 MiB` (`3,153,208 bytes`)
  - **Peak child RSS:** `15.90 MB` (`16,284 KB`, measured via `resource.getrusage(RUSAGE_CHILDREN).ru_maxrss` across `build --frozen` + `run --frozen`)
  - **Test suite:** `93/93` passing (`VSECTION_BIN="$PWD/target/vsection" blood test --timeout 300 --show-output`), `0` lint findings (`blood lint`), `0` `.c`/`.h`/`.py`/`.js` files, `0` `std.Unsafe`.

## `v0.0.1` Latency Measurements

10-iteration medians after 1 warmup iteration, using isolated `VSECTION_STATE_DIR` and `VSECTION_CACHE_DIR` on Btrfs with the repository's own [`/system.conf`](/system.conf) and [`/system.lock`](/system.lock) (`channel = "26.05"`, `9` apps, `126` store items, `on_create = []`):

| Operation | Median | Min | Max |
| :--- | ---: | ---: | ---: |
| `cold_build` (`build --frozen`, first rootfs assembly) | **`761.41 ms`** | — | — |
| `warm_build` (`build --frozen`, cached rootfs hit) | **`1.34 ms`** | `1.11 ms` | `1.64 ms` |
| `warm_up` (`up --frozen`, userns + overlayfs + pivot_root) | **`4.31 ms`** | `3.98 ms` | `5.07 ms` |
| `warm_exec` (`setns` + `fork` + `/bin/true`) | **`2.15 ms`** | `1.92 ms` | `2.27 ms` |
| `warm_down` (`pidfd_open` stop + complete wipe) | **`4.75 ms`** | `4.55 ms` | `6.36 ms` |
| `warm_run` (`run --frozen`, full `up` + `exec /bin/true` + `down`) | **`9.85 ms`** | `9.17 ms` | `10.17 ms` |

## Key Engineering Choices

1. **Kernel-event `pidfd_open` teardown:** `pkg/linux_ns/anchor.blood` uses `SYS_pidfd_open` (`434`) + `poll(pidfd, POLLIN, 2000)` + socket ACK read, waking immediately when the PID-1 anchor exits (with PID-reuse re-verification and adaptive microsecond backoff fallback).
2. **Direct in-memory anchor spawn:** `spawn_anchor_direct` eliminates writing `anchor.json`, self-`execve("__anchor")`, and Blood runtime re-init on every `up`/`run`.
3. **Btrfs/XFS `FICLONE` CoW `--copy`:** `copy_tree_cow` in `pkg/linux_ns/copy.blood` uses `openat` + `getdents64` (`d_type`) + `mkdirat` + `ioctl(FICLONE)` with `copy_file_range` and 64 KB `read`/`write` fallbacks while preserving symlinks and executable permissions.
4. **Directory-FD `*at` + `d_type` symlink-safe wipe:** `wipe_dir_safe` in `pkg/linux_ns/wipe.blood` uses 32 KB `getdents64` buffers, `d_type` fast paths, and relative `unlinkat`/`openat`/`fchmod` syscalls.
5. **O(1) named-session lookup & 60s metadata coalescing:** Named `exec`/`enter`/`path`/`down` read `session.json` directly without scanning `sessions/` or parsing `./system.conf`; auto-prune and `meta.json` rewrites coalesce within 60s (explicit `cache prune` remains immediate).
6. **Arbitrary-length `anchor.sock` paths:** `bind_unix_socket` and `connect_unix_socket` handle paths exceeding Linux's 107-byte `sun_path` limit cleanly via `fchdir` save/restore.

## Reproducing Locally

```sh
blood build vsection.main --release --opt 3 -o target/vsection
VSECTION_BIN="$PWD/target/vsection" blood test --timeout 300 --show-output
```
