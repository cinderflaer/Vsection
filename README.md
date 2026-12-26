<p align="center"><img src="docs/assets/venesection-header.svg" alt="Venesection" width="100%"></p>

# Venesection

[![Pure Blood v0.0.23](https://img.shields.io/badge/Pure%20Blood-v0.0.23-b85c38)](/flake.nix)
[![License: MIT](https://img.shields.io/badge/License-MIT-3a7ca5)](/LICENSE)
[![Sandbox: Rootless Userns + OverlayFS](https://img.shields.io/badge/Sandbox-Rootless%20Userns%20%2B%20OverlayFS-2f855a)](#architecture)
[![Platform: Linux x86_64 | aarch64](https://img.shields.io/badge/Platform-Linux%20x86__64%20%7C%20aarch64-4a5568)](#requirements--verified-distributions)

Venesection is a reproducible, rootless, disposable Linux FHS workspace runner written in **100% Pure Blood (`v0.0.23`)** with **zero Nix requirement**. Instead of letting coding agents or ad-hoc experiments pile up caches, stray packages, and scratch folders on your host machine, Venesection resolves a simple app list in `system.conf`, fetches Ed25519-verified binary packages directly from `cache.nixos.org` via its own pure-Blood `pkg/store` client, exposes `<session>/work/` directly to host agents and MCP servers with zero UID friction, gives you `uid 0` (`root`) inside, and wipes 100% of the session on teardown while preserving configured persistent caches on their TTLs. The repository holds only `.blood` source files (`5` packages, `35` source/test `.blood` files, `41` total `.blood` files, `0` `.c`/`.h` files, `0` `std.Unsafe`).

> **Status:** Initial `v0.0.1` release (`93/93` unit & live rootless E2E tests, self-hosting inside its own zero-Nix [`/system.conf`](/system.conf), GitHub Actions CI matrix in [`/.github/workflows/ci.yml`](/.github/workflows/ci.yml) and release pipeline in [`/.github/workflows/release.yml`](/.github/workflows/release.yml)).

## Quick Start

### Zero-Nix `system.conf`

Venesection uses a clean flat app-list format — no Nix syntax, no flake URIs, no manual hashes:

```toml
name = "myapp"
channel = "26.05"

apps = [
    "git",
    "ripgrep",
    "node@22",
    "python@3.12",
]

[env]
LANG = "C.UTF-8"

[[cache]]
name = "pnpm-store"
target = "/root/.local/share/pnpm/store"
ttl = "14d"
scope = "shared"
```

Manage apps and locks right from the CLI:

```sh
venesection init --name myapp --apps git,node@22,python@3.12
venesection search rust
venesection add jq ripgrep
venesection remove ripgrep
venesection update                    # refresh system.lock from Hydra + cache.nixos.org
venesection build --frozen            # verify lockfile without network resolution
```

### Zero-Config Throwaway Testing ("Check Out This App & Test It")

Run from any folder with no `system.conf` — Venesection resolves `--with` packages directly from `cache.nixos.org` (with Ed25519 signature verification and in-process `.nar.zst` decompression via Pure Blood `std.compress.zstd`) and wipes 100% of the session on exit:

```sh
venesection run --with node,pnpm --clone https://github.com/owner/repo -- sh -c 'pnpm install && pnpm test'
venesection run --copy ./untrusted-dir --no-net --with python -- python3 main.py
venesection run --with jq -- sh -c 'id -u && jq -n 1+1'
venesection run --gui -- bash
```

### Git Worktree Isolation (`--worktree`)

Develop on an isolated git worktree mounted directly at `/work` inside the sandbox while keeping your host checkout clean:

```sh
venesection up --name feat-dev --worktree /path/to/repo --branch feat/my-change
venesection exec feat-dev -- cargo test
venesection down feat-dev
```

### Per-Project Reproducible Dev Workspace

```sh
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

### Build & Install

Prebuilt SHA-256-verified tarballs for `x86_64-linux` and `aarch64-linux` are published on [GitHub Releases](https://github.com/cinderflaer/venesection/releases) for `v0.0.1` (see [`/docs/GETTING_STARTED.md`](/docs/GETTING_STARTED.md#install-prebuilt-release-binary-v001) for the copy-paste install snippet).

```sh
# Or build from source on any Linux distro (requires Blood 0.0.23, clang, lld, curl)
git clone https://github.com/cinderflaer/venesection.git
cd venesection
blood check &&
blood lint &&
blood build venesection.main --release --opt 3 -o target/venesection &&
VENESECTION_BIN="$PWD/target/venesection" blood test --timeout 300 --show-output

# Install onto your PATH
mkdir -p "$HOME/.local/bin"
install -m 755 target/venesection "$HOME/.local/bin/venesection"
```

Optional NixOS and Home Manager packaging (`packages.default`, `nixosModules.default`, `homeManagerModules.default`) is also available in [`/flake.nix`](/flake.nix) — see [`/docs/GETTING_STARTED.md`](/docs/GETTING_STARTED.md).

### Self-Hosting, MCP Server & Antigravity Plugin

- **Self-hosting ([`/system.conf`](/system.conf), [`/system.lock`](/system.lock)):** Develop, test, and build Venesection itself inside a Venesection sandbox (SHA-256-verified Blood `0.0.23` persisted in a 30-day shared `blood` cache + `clang@21` + `lld@21`):
  ```sh
  venesection up --name venesection-dev --copy .
  venesection exec venesection-dev --cwd /work/venesection -- blood test pkg/conf pkg/store pkg/state
  ```
- **Native MCP server (`venesection mcp`):** Exposes **16 tools** (`venesection_up`, `venesection_exec`, `venesection_run`, `venesection_down`, `venesection_ls`, `venesection_path`, `venesection_diff`, `venesection_export`, `venesection_snapshot`, `venesection_reset`, `venesection_cache_ls`, `venesection_cache_prune`, `venesection_add`, `venesection_remove`, `venesection_search`, `venesection_update`) over newline-delimited JSON-RPC 2.0 stdio with zero external dependencies. Example MCP client config:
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

## Verified Benchmarks (`v0.0.1`)

Full breakdown and reproducible harness: [`/docs/BENCHMARKS.md`](/docs/BENCHMARKS.md).

Host: Linux `7.3.10` `x86_64` (AMD Ryzen 5 7600 6-Core Processor, Btrfs). Binary: `venesection 0.0.1` (`3,178,608 B` / `3.03 MiB`, `--release --opt 3`, **`15.72 MB`** peak child RSS), 10-iteration medians after 1 warmup iteration using isolated `VENESECTION_STATE_DIR` and `VENESECTION_CACHE_DIR` with [`/system.conf`](/system.conf) + [`/system.lock`](/system.lock) (`9` apps, `126` store items):

| Operation | Median | Min | Max |
| :--- | ---: | ---: | ---: |
| **Cold `build --frozen`** (first rootfs assembly) | **`780.31 ms`** | — | — |
| **Warm `build --frozen`** (cached rootfs hit) | **`1.42 ms`** | `1.22 ms` | `1.65 ms` |
| **Warm `up --frozen`** (userns + overlayfs + pivot_root) | **`14.13 ms`** | `13.39 ms` | `14.94 ms` |
| **Warm `exec`** (`setns` + `fork` + `/bin/true`) | **`2.27 ms`** | `2.02 ms` | `2.50 ms` |
| **Warm `down`** (`pidfd_open` stop + full wipe) | **`5.54 ms`** | `5.13 ms` | `6.05 ms` |
| **Warm `run --frozen`** (full spawn + exec + wipe) | **`20.44 ms`** | `19.47 ms` | `23.15 ms` |

## Architecture

One Pure Blood binary resolves packages from `cache.nixos.org` with Ed25519 signature verification, unpacks NAR closures into a local store cache, launches rootless Linux namespaces with kernel `overlayfs`, executes via `setns`, and manages TTL caches with zero `.c` files and zero Nix CLI calls:

```mermaid
flowchart LR
  CONF["system.conf + system.lock"] --> PKG_CONF["pkg/conf (caps: [])"]
  PKG_CONF --> PKG_STORE["pkg/store (caps: [])"]
  PKG_STORE --> STORE["cache.nixos.org (Ed25519 + NAR zst/xz)"]
  STORE --> LOCAL["<cache_dir>/store -> /nix/store (RO)"]
  LOCAL --> ANCHOR["pkg/linux_ns PID-1 Anchor (user+mnt+uts+pid[+net])"]
  HOST_WORK["Host session/work/ (direct or --worktree)"] <-->|"bind rw (/work)"| ANCHOR
  CACHES["Managed Persistent Caches (TTL / shared max)"] <-->|"bind rw"| ANCHOR
  ANCHOR --> OVL["Kernel overlayfs + pivot_root + /proc + /dev"]
  CLI["venesection enter / exec / run"] -->|"setns() + fork() + execve()"| OVL
  DOWN["venesection down"] -->|"anchor.sock SHUTDOWN + pidfd_open + unlinkat wipe"| ANCHOR
```

## Requirements & Verified Distributions

- Linux (`x86_64-linux` or `aarch64-linux`) with unprivileged user namespaces and userns `overlayfs` support
- `curl` (for fetching narinfos/NARs from `cache.nixos.org` and Hydra channel metadata)
- Optional `xz` (only for legacy `.nar.xz` archives; `.nar.zst` is decompressed in-process via Pure Blood `std.compress.zstd`)
- **Zero Nix installation required** on any Linux distro
- Blood `0.0.23` (only to build Venesection from source; provided automatically by [`/system.conf`](/system.conf))

Verified end-to-end across Linux distributions (`Ubuntu 24.04.5 LTS`, `Debian 13 Trixie`, `Fedora 43 Cloud` SELinux Enforcing, `Arch Linux`, `NixOS 26.05`).

## Documentation Index

- [`/docs/GETTING_STARTED.md`](/docs/GETTING_STARTED.md) - Zero-Nix prerequisites across Linux distros, app-list workflow, `--worktree` workflow, self-hosting, and optional NixOS/Home Manager packaging
- [`/docs/ARCHITECTURE.md`](/docs/ARCHITECTURE.md) - Pure-Blood workspace layout, `pkg/store` client, namespace anchor lifecycle, `--worktree` trust boundary, and security invariants
- [`/docs/CLI_REFERENCE.md`](/docs/CLI_REFERENCE.md) - Complete CLI subcommands (`add`, `remove`, `search`, `update`, `lock`, `build --frozen`, `--worktree`, `mcp`), aliases, flags, and environment variables
- [`/docs/SYSTEM_CONF.md`](/docs/SYSTEM_CONF.md) - Flat app-list `system.conf` schema, friendly aliases & `@version` tags, auto-managed `system.lock`, `allow_hosts`, `[limits]`, `[vm]`, `[[cache]]`, and `[[mount]]`
- [`/docs/BENCHMARKS.md`](/docs/BENCHMARKS.md) - Verified `v0.0.1` benchmarks, memory/binary footprint, and reproducible methodology
- [`/CHANGELOG.md`](/CHANGELOG.md) - Release notes for `v0.0.1`
- [`/ROADMAP.md`](/ROADMAP.md) - List of what is still missing
- [`/AGENTS.md`](/AGENTS.md) - Repository map and verification gates for coding agents
- [`/LICENSE`](/LICENSE) - MIT License
