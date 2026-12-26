# Venesection Roadmap

The full milestone roadmap with shipped `v0.1.x` benchmarks and `v0.2`–`v1.0` exit criteria lives at [`/docs/ROADMAP.md`](/docs/ROADMAP.md).

## Milestone Overview

| Release | Status | Highlights |
| :--- | :--- | :--- |
| **`v0.1.0`** | **Shipped** | 100% Pure Blood `v0.0.23` engine (`0` `.c`/`.h`, `0` `std.Unsafe`), pinned `system.conf`, rootless userns + `overlayfs` + `pivot_root`, host `work/`, TTL caches, zero-config `run`, self-hosting + Antigravity plugin |
| **`v0.1.1`** | **Shipped** | Sub-10 ms `warm_run` (`9.81 ms`), `5.12x` faster `warm_down` (`pidfd_open`), `1.93x` faster `warm_up` (`spawn_anchor_direct`), `2.17x` faster Btrfs `FICLONE` `--copy`, `*at` + `d_type` wipe, `>107 B` `anchor.sock` fix, full Quarz-style docs & vector SVG graphics |
| **`v0.2`** | Planned | `diff`/`export`, parallel wipe/copy (`std.sys.Threads`), rootless cgroups v2 `[limits]`, `--user` non-root mode, cache `max_size` quotas, `init --template` |
| **`v0.3`** | Planned | Btrfs CoW `snapshot`/`reset`, allowlist network proxy, NixOS/Home Manager flake module, `aarch64-linux` support |
| **`v0.4`** | Planned | Pluggable `nspawn` and KVM microVM backends, native Pure-Blood `venesection mcp` server |
| **`v1.0`** | Planned | Frozen `system.conf` v1 spec, cross-host reproducibility conformance suite, full CI matrix |

See [`/docs/ROADMAP.md`](/docs/ROADMAP.md) for full goals and exit criteria, and [`/docs/BENCHMARKS.md`](/docs/BENCHMARKS.md) for measured performance data.
