<p align="center"><img src="docs/assets/venesection-header.svg" alt="Venesection" width="100%"></p>

# Venesection

[![Pure Blood v0.0.23](https://img.shields.io/badge/Pure%20Blood-v0.0.23-b85c38)](/flake.nix)
[![License: MIT](https://img.shields.io/badge/License-MIT-3a7ca5)](/LICENSE)
[![Sandbox: Rootless Userns + OverlayFS](https://img.shields.io/badge/Sandbox-Rootless%20Userns%20%2B%20OverlayFS-2f855a)](#architecture)
[![Platform: Linux x86_64 | aarch64](https://img.shields.io/badge/Platform-Linux%20x86__64%20%7C%20aarch64-4a5568)](#requirements--verified-distributions)

Venesection is a reproducible, rootless, disposable Linux FHS workspace runner written in **100% Pure Blood (`v0.0.23`)**. Instead of letting coding agents or ad-hoc experiments pile up caches, stray packages, and scratch folders on your host machine, Venesection spawns a clean isolated Linux filesystem from one pinned `system.conf` (or zero-config scratch mode), exposes its `work/` directory directly to host agents and MCP servers with zero UID friction, gives you `uid 0` (`root`) inside, and wipes 100% of the session on teardown while preserving configured persistent caches on their TTLs. The repository holds only `.blood` source files (`5` packages, `30` source/test `.blood` files, `0` `.c`/`.h` files, `0` `std.Unsafe`).

> **Status:** Active `v0.1.1` release build (`91/91` unit & live rootless E2E tests, self-hosting inside its own [`/system.conf`](/system.conf), GitHub Actions CI matrix in [`/.github/workflows/ci.yml`](/.github/workflows/ci.yml)).

## Verified Benchmarks (`v0.1.1`)

Full breakdown and reproducible harness: [`/docs/BENCHMARKS.md`](/docs/BENCHMARKS.md).

Host: Linux `7.3.10` x86-64 (AMD Ryzen 5 7600, 12 logical CPUs, Btrfs). Binary: `venesection 0.1.0` (`1.7 MB` / `1,767,184 B`, `--release --opt 3`, **`35/35`** tests, **`0`** lint warnings/errors, **`14.30 MB`** peak child RSS), 10-iteration medians comparing `v0.1.0` (`a5744df`) against `v0.1.1` optimizations (`pidfd_open` teardown, in-memory `spawn_anchor_direct`, Btrfs `FICLONE` CoW `--copy`, `*at` + `d_type` wipe, zero-alloc `mountinfo`, O(1) named-session lookup):

| Operation | `v0.1.1` (Optimized) | `v0.1.0` (Baseline) | Result |
| :--- | :--- | :--- | :--- |
| **Warm `build`** (GC-root hit, 0 Nix eval) | **`0.98 ms`** (`min 0.85 ms`) | `1.08 ms` | **`1.10x faster`** (sub-ms) |
| **Warm `up`** (userns + overlayfs + pivot_root) | **`4.28 ms`** (`min 4.09 ms`) | `8.25 ms` | **`1.93x faster`** |
| **Warm `exec`** (`setns` + `fork` + `/bin/true`) | **`2.10 ms`** (`min 1.97 ms`) | `2.18 ms` | **`1.04x faster`** (O(1) lookup) |
| **Warm `down`** (`pidfd_open` stop + full wipe) | **`5.39 ms`** (`min 4.57 ms`) | `27.59 ms` | **`5.12x faster`** |
| **Warm `run`** (full spawn + exec + wipe) | **`9.81 ms`** (`min 9.19 ms`) | `~38.0 ms` | **`3.87x faster`** (sub-10 ms) |
| **`up --copy`** (`2,000` files, Btrfs `FICLONE`) | **`66.91 ms`** (`min 64.48 ms`) | `145.03 ms` | **`2.17x faster`** (0 extra blocks) |
| **`down` wipe** (`2,000` files, `d_type` + `unlinkat`) | **`50.64 ms`** (`min 49.74 ms`) | `77.61 ms` | **`1.53x faster`** |

```text
v0.1.1 vs v0.1.0 Baseline  (█ = v0.1.1, ░ = v0.1.0 100%, min 1 block)

warm_build (GC-root hit)     ██████████████████████░░   1.10x faster   (0.98 ms vs 1.08 ms)
warm_up (rootless sandbox)   ████████████░░░░░░░░░░░░   1.93x faster   (4.28 ms vs 8.25 ms)
warm_down (pidfd + wipe)     █████░░░░░░░░░░░░░░░░░░░   5.12x faster   (5.39 ms vs 27.59 ms)
warm_run (spawn+exec+wipe)   ██████░░░░░░░░░░░░░░░░░░   3.87x faster   (9.81 ms vs ~38.0 ms)
up --copy (2,000 files)      ███████████░░░░░░░░░░░░░   2.17x faster   (66.91 ms vs 145.03 ms)
down wipe (2,000 files)      ████████████████░░░░░░░░   1.53x faster   (50.64 ms vs 77.61 ms)
```

## Quick Start

### Build & Install

```sh
# Install / build via Nix flake (offline sandbox build, packages.default + apps.default)
nix build github:cinderflaer/venesection#default
./result/bin/venesection --version

# Or build from source in nix develop
git clone https://github.com/cinderflaer/venesection.git
cd venesection
nix develop -c sh -c '
  blood check &&
  blood lint &&
  blood build venesection.main --release --opt 3 -o target/venesection &&
  VENESECTION_BIN="$PWD/target/venesection" blood test
'

# Install onto your PATH
mkdir -p "$HOME/.local/bin"
install -m 755 target/venesection "$HOME/.local/bin/venesection"
```

NixOS and Home Manager users can import `nixosModules.default` or `homeManagerModules.default` (with optional `programs.venesection.autoPrune` systemd user timer for `venesection cache prune`) — see [`/docs/GETTING_STARTED.md`](/docs/GETTING_STARTED.md).

### Zero-Config Throwaway Testing ("Check Out This App & Test It")

Run from any folder with no `system.conf` — Venesection synthesizes a scratch profile pinned to host `nixpkgs` (`/etc/nixos/flake.lock`, `<1 ms` lookup) and wipes 100% of the session on exit:

```sh
venesection run --with nodejs_22,pnpm --clone https://github.com/owner/repo -- sh -c 'pnpm install && pnpm test'
venesection run --copy ./untrusted-dir --no-net --with python3 -- python3 main.py
venesection run --with jq -- sh -c 'id -u && jq -n 1+1'
venesection run --gui -- bash
```

### Per-Project Reproducible Dev Workspace (`system.conf`)

```sh
# Create a pinned system.conf (auto-detects host nixpkgs rev + nar_hash)
venesection init --name demo --packages git,ripgrep,jq

# Start a disposable session and print its host work/ path for host agents/editors
WORK=$(venesection up --name demo-dev --print-path)

# Edit files directly on the host in "$WORK" (all host MCPs work untouched),
# while running builds, tests, or root operations inside the clean Linux rootfs:
venesection exec demo-dev -- sh -c 'id && uname -n && ls -la /work'
venesection enter demo-dev

# Stop anchor, reap every guest PID, and wipe work/ + overlayfs (configured [[cache]] stays)
venesection down demo-dev
venesection cache ls
```

### Self-Hosting, MCP Server & Antigravity Plugin

- **Self-hosting ([`/system.conf`](/system.conf)):** Develop, test, and build Venesection itself inside a Venesection sandbox (SHA-256-verified Blood `0.0.23` persisted in a 30-day shared `blood` cache + Clang 21 + `lld`):
  ```sh
  venesection up --name venesection-dev --copy .
  venesection exec venesection-dev --cwd /work/venesection -- blood test pkg/conf pkg/nixgen pkg/state
  ```
- **Native MCP server (`venesection mcp`):** Exposes 12 tools (`venesection_up`, `venesection_exec`, `venesection_run`, `venesection_down`, `venesection_ls`, `venesection_path`, `venesection_diff`, `venesection_export`, `venesection_snapshot`, `venesection_reset`, `venesection_cache_ls`, `venesection_cache_prune`) over newline-delimited JSON-RPC 2.0 stdio with zero external dependencies. Example MCP client config (Antigravity / Claude / Cursor):
  ```json
  {
    "mcpServers": {
      "venesection": {
        "command": "venesection",
        "args": ["mcp"]
      }
    }
  }
  ```
- **Antigravity plugin ([`/agy-plugin/`](/agy-plugin/plugin.json)):** Install into Antigravity so coding agents automatically route throwaway tests and `system.conf` projects through `venesection`:
  ```sh
  cp -r agy-plugin "$HOME/.gemini/config/plugins/venesection"
  ```

## Architecture

One Pure Blood binary drives reproducible Nix FHS rootfs generation, rootless Linux namespaces, kernel `overlayfs`, `setns` execution, and TTL-managed caches with zero `.c` files:

```mermaid
flowchart LR
  CONF["system.conf (TOML)"] --> PKG_CONF["pkg/conf (caps: [])"]
  PKG_CONF --> PKG_NIX["pkg/nixgen (caps: [])"]
  PKG_NIX --> NIX["Pinned /nix/store FHS Rootfs (GC-rooted)"]
  NIX --> ANCHOR["pkg/linux_ns PID-1 Anchor (user+mnt+uts+pid[+net])"]
  HOST_WORK["Host session/work/ (owned by user, MCP-accessible)"] <-->|"bind rw (/work)"| ANCHOR
  CACHES["Managed Persistent Caches (TTL / shared max)"] <-->|"bind rw"| ANCHOR
  ANCHOR --> OVL["Kernel overlayfs + pivot_root + /proc + /dev"]
  CLI["venesection enter / exec / run"] -->|"setns() + fork() + execve()"| OVL
  DOWN["venesection down"] -->|"anchor.sock SHUTDOWN + pidfd_open + unlinkat wipe"| ANCHOR
```

## Requirements & Verified Distributions

- Linux (`x86_64-linux`) with unprivileged user namespaces and userns `overlayfs` support
- Nix (Venesection passes `--extra-experimental-features "nix-command flakes"` automatically — works with stock standalone Nix without editing `nix.conf`)
- Blood `0.0.23` (provided automatically by [`/flake.nix`](/flake.nix) and [`/system.conf`](/system.conf))

Verified end-to-end (native Pure-Blood `--release --opt 3` build, `35/35` unit + live namespace + live CLI E2E tests, plus zero-config `venesection run --with jq` smoke test):

| Distribution | Kernel | glibc | Clang | Root FS | LSM / Notes | Tests |
| :--- | :--- | :--- | :--- | :--- | :--- | :--- |
| **NixOS 26.05** (`xenoo`) | `7.3.10` | `2.42` | `21` | `btrfs` | Native host, `<1 ms` `/etc/nixos/flake.lock` | `35/35` |
| **Ubuntu 24.04.5 LTS** | `6.8.0-155` | `2.39` | `18.1.3` | `ext4` | AppArmor `userns=1` detected with hint; passes with profile or `sysctl=0` | `35/35` |
| **Debian 13 (Trixie)** | `6.12.122` | `2.41` | `19.1.7` | `ext4` | Stock standalone Nix, out of the box | `35/35` |
| **Fedora 43 (Cloud)** | `6.17.1` | `2.42` | `21.1.8` | `btrfs` | **SELinux Enforcing**, out of the box | `35/35` |
| **Arch Linux** | `7.3.8` | `2.44` | `23.1.7` | `btrfs` | Stock standalone Nix, out of the box | `35/35` |

## Documentation Index

- [`/docs/GETTING_STARTED.md`](/docs/GETTING_STARTED.md) - Prerequisites, Nix / Blood `v0.0.23` build, self-hosting setup, and Antigravity plugin installation
- [`/docs/ARCHITECTURE.md`](/docs/ARCHITECTURE.md) - Pure-Blood workspace layout, capability isolation, namespace anchor lifecycle, and security invariants
- [`/docs/CLI_REFERENCE.md`](/docs/CLI_REFERENCE.md) - Complete CLI subcommands, aliases, flags, exit codes, and environment variables
- [`/docs/SYSTEM_CONF.md`](/docs/SYSTEM_CONF.md) - `system.conf` TOML schema, inline flake locking, persistent cache TTLs, mounts, and language recipes
- [`/docs/BENCHMARKS.md`](/docs/BENCHMARKS.md) - Verified `v0.1.1` vs `v0.1.0` benchmarks, memory/binary footprint, and optimization methodology
- [`/ROADMAP.md`](/ROADMAP.md) - List of what is still missing
- [`/AGENTS.md`](/AGENTS.md) - Repository map and verification gates for coding agents
- [`/LICENSE`](/LICENSE) - MIT License
