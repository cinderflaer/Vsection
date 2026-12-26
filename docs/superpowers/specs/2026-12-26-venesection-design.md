# Venesection — Design Document

**Date:** 2026-12-26
**Target Repository:** `/mnt/bigdrive/Projects/venesection` (local Git + private GitHub remote `cinderflaer/venesection`)
**Language & Toolchain:** Pure Blood (`v0.0.23`), Nix `flake.nix` devShell on NixOS (`x86_64-linux`, kernel 7.3+)

---

## 1. Intent & Why

AI coding agents and quick "let me try this repo/app" experiments pile up thousands of stray files, caches, packages, dotfiles, and build artifacts on the host machine (`xenoo`). Traditional KVM VMs fight the day-to-day workflow where the agent runs on the main PC (keeping host MCP servers and host tooling working natively) and needs fast, direct working-directory access.

**Venesection** gives you a **clean, closed-off, 100% reproducible Linux filesystem** for two first-class workflows:

1. **Per-project reproducible dev environments (`system.conf`):** One `system.conf` file generates the exact same Nix-backed clean Linux environment every time. The agent stays on `xenoo` (so all host MCPs work untouched), opens the session's `work/` folder like a normal working directory, and you/the agent enter or exec commands inside with full `root` access (`uid 0`).
2. **Zero-config throwaway app testing ("check out this app and test it"):** Run `venesection run` or `venesection up` from *anywhere* with no `system.conf` — optionally passing `--with pkg1,pkg2`, `--clone <url>`, `--copy <path>`, `--no-net`, or `--gui` — poke at any CLI, web, or Wayland app inside a clean rootfs, and nuke 100% of it on exit.

When any session ends, **everything in the session (`work/` + guest OS overlay) is wiped completely** — **except** caches you explicitly configure to survive longer according to your own TTL/retention rules.

---

## 2. Goals, Non-Goals & Anti-Goals

### Goals
1. **100% pure Blood codebase** — zero `.c` source files; all Linux namespace/mount syscalls are bound directly from Blood via `extern service` against standard glibc symbols in one isolated FFI package.
2. **Single-file reproducibility** — a single `system.conf` (TOML, with inline pinned Nix revision and hash) produces the exact same rootfs closure every time; unpinned configs are refused until locked (`venesection lock`).
3. **Zero-config throwaway testing** — instant scratch sessions without a `system.conf`, with `--with`, `--clone`, `--copy`, `--no-net`, and optional `--gui` (Wayland) so trying random repos or untrusted tools leaves zero clutter on `xenoo`.
4. **Zero-`sudo` rootless operation** — runs completely unprivileged via user + mount + PID + UTS (+ optional net) namespaces and native kernel `overlayfs`, giving `uid 0` (`root`) inside and normal `cinder` ownership on `work/` outside.
5. **Host-agent working directory ergonomics** — every active session exposes a normal host directory (`work/`) that host agents (Antigravity, Zed, host MCPs, scripts) open and edit directly with zero UID mismatch.
6. **Complete teardown with configurable persistent caches** — closing a session atomically kills all guest processes, detaches the overlayfs mount, and wipes 100% of the session directory. Configured caches live in a separate managed store with per-cache TTL (`30m`, `24h`, `14d`, `forever`) and full CLI control (`venesection cache ls|prune|rm|clear`).
7. **Fast repeatable startup** — once a pinned rootfs closure is built in `/nix/store`, spawning a fresh disposable session takes sub-second (<200ms namespace anchor startup).

### Non-Goals (v1)
- Full hardware-virtualized KVM/QEMU VMs or a separate guest kernel.
- Running full `systemd` as PID 1 inside the sandbox (`systemd-nspawn` mode).
- macOS or Windows support (Linux `x86_64` first, specifically NixOS with Nix flakes and unprivileged userns + overlayfs).
- Interactive `apt`/`apk` distro package management against drifting upstream mirrors (devtools are declared reproducibly via Nix packages; ad-hoc binaries/scripts can still be written anywhere in `/` during a session).
- Built-in host-to-guest MCP protocol proxying (unnecessary because the agent runs on the host).

### Anti-Goals (Failure even if technically working)
- Leaving stray session files, leaked background processes, or stale mounts behind after `down`, `run` exit, or setup failure.
- Silent reproducibility drift (evaluating unpinned `nixos-unstable` silently when `rev`/`nar_hash` is missing).
- Requiring `sudo` or a privileged daemon (`dockerd`/`libvirtd`) for normal use.
- Mixing C files, Python scripts, or shell-wrapper hacks into the tool.
- Polluting the host project folder or `$HOME` outside XDG state/cache dirs (`~/.local/state/venesection`, `~/.cache/venesection`, optional `~/.config/venesection/default.conf`).

---

## 3. Constraints & Verified Host Environment

Verified live on `xenoo` (NixOS 26.05, `x86_64-linux`, kernel `7.3.10`):
- **Blood toolchain:** `blood 0.0.23` (`/run/current-system/sw/bin/blood`); Nix `flake.nix` devShell follows Blood's NixOS packaging rules (`dontFixup = true`, unpatched ELF, `BLOOD_TOOLCHAIN=local`, Clang 21 `blood-cc`, atomic `std-store-0.0.23` cache).
- **Kernel capabilities verified live:**
  - Unprivileged user namespaces (`CLONE_NEWUSER`) work with zero `sudo`.
  - Native kernel `overlayfs` works inside an unprivileged user namespace with `lowerdir` in `/nix/store` and `upperdir`/`workdir` on Btrfs (`~/.cache` / `~/.local/state`).
  - Joining a live unprivileged session anchor via `setns()` (`user`, `mnt`, `uts`, `pid`) works with zero `sudo`, preserving `uid 0` and guest hostname.
  - **PID-1 signal rule verified live:** PID 1 inside a PID namespace ignores uncaught `SIGTERM`/`SIGINT`; the anchor process handles explicit shutdown over its host-visible control Unix socket (and falls back to external `SIGKILL`) so the kernel atomically reaps every descendant process and tears down the overlayfs mount.
- **Nix config verified live:** `experimental-features = fetch-tree flakes nix-command` and `sandbox = true`.
- **Disk vs RAM storage:** `/tmp` on `xenoo` is bounded/wiped on boot; sessions default to disk under `${XDG_STATE_HOME:-$HOME/.local/state}/venesection/sessions/` (overridable via `VENESECTION_STATE_DIR`) so large builds never OOM 30 GiB RAM.
- **Shell wrappers on `xenoo`:** `BASH_ENV` aliases standard CLI tools in non-interactive bash; Venesection spawns `nix` and `git` directly via `std.sys.Process` (no shell) and sanitizes guest env vars.

---

## 4. Approaches Considered

### Approach A: Pinned Nix FHS Rootfs + Rootless Userns/Overlayfs *(Selected)*
- `system.conf` pins `nixpkgs` (`rev` + `nar_hash`) and declares devtools, env vars, shell, caches, and optional mounts.
- Venesection generates a deterministic pure Nix flake building a clean Linux FHS symlink forest (`/bin`, `/usr/bin`, `/lib64`, `/etc`, `/tmp`, `/var`, `/root`, `/work`) backed by read-only `/nix/store`.
- Each session runs a tiny pure-Blood **namespace anchor process** holding `user + mnt + uts + pid` (+ optional `net`) namespaces and kernel `overlayfs` alive, while `enter`/`exec` join via `setns()`.
- **Tradeoffs:** True 100% bit-for-bit reproducibility, <200ms spawns after first build, zero `sudo`, zero UID mismatch on `work/`, clean atomic teardown. Trades away live `apt`/`apk` against drifting mirrors in favor of declarative Nix packages.

### Approach B: Pinned Distro Rootfs Tarball (Alpine/Debian) + Rootless Userns/Overlayfs *(Rejected)*
- Starts from a SHA-256-pinned distro tarball and layers `apk`/`apt` installs into a cached base layer.
- **Why rejected:** Distro package mirrors drift over time, breaking 100% reproducibility from `system.conf` alone; ignores `xenoo`'s existing `/nix/store`.

### Approach C: Approach A + Multi-Backend (`systemd-nspawn` / KVM) in v1 *(Rejected for v1)*
- Adds `nspawn` (`sudo`) and QEMU/KVM backends alongside rootless namespaces from day one.
- **Why rejected:** Heavy upfront complexity for capabilities not needed in v1. Keeping the runtime isolated in `pkg/linux_ns` preserves a clean seam if another backend is ever wanted later.

---

## 5. System Design

### 5.1 Workspace & Package Architecture (Pure Blood)

```text
venesection/
├── flake.nix                  # Nix devShell (blood 0.0.23 + clang 21 + nix)
├── workspace.blood            # Workspace members + toolchain: "0.0.23"
├── docs/superpowers/specs/    # This design doc
├── pkg/
│   ├── conf/                  # caps: [] (pure) — system.conf TOML parse/validate/lock-edit/hash
│   ├── nixgen/                # caps: [] (pure) — deterministic Nix FHS rootfs flake.nix + flake.lock generator
│   ├── state/                 # caps: [] (pure) — session JSON, cache ledger JSON, TTL math, path safety
│   └── linux_ns/              # ffi (glibc symbols only, c_sources: []) — namespaces, overlayfs, pivot_root, setns, anchor
└── venesection/               # CLI binary (entry: venesection.main) — subcommands & Host orchestration
```

- **`pkg/conf`, `pkg/nixgen`, `pkg/state`** declare `caps: []` and zero FFI — `blood check` enforces zero accidental host I/O, making all core logic fast and deterministic to test under `blood test`.
- **`pkg/conf`** uses Blood's first-party `pkg/toml` (`caps: []`, pure Blood) for TOML parsing with line/column errors and comment-preserving CST edits in `venesection lock`.
- **`pkg/linux_ns`** is the sole FFI package, declaring `ffi: Ffi { symbols: [...] }` with **`c_sources: []`** (zero `.c` files), binding directly to standard Linux glibc symbols (`unshare`, `setns`, `mount`, `umount2`, `syscall`, `sethostname`, `chdir`, `getuid`, `getgid`, `getpid`, `fork`, `waitpid`, `execve`, `kill`, `prctl`, `setsid`, `_exit`, `open`, `close`, `read`, `write`, `pipe`, `socket`, `bind`, `listen`, `accept`, `connect`, `lstat`, `chmod`, `mkdir`, `symlink`, `unlink`, `rmdir`).

### 5.2 `system.conf` Specification (Single-File Reproducible Config)

`system.conf` is valid TOML:

```toml
[system]
name = "demo"                   # required: [a-zA-Z0-9._-]{1,64}, cannot start with '.'
hostname = "demo"               # optional: defaults to system.name
shell = "/bin/bash"             # optional: defaults to "/bin/bash"
workdir = "/work"               # optional: absolute guest path, default "/work"
network = true                  # optional: true = host netns + /etc/resolv.conf; false = CLONE_NEWNET
gui = false                     # optional: true = pass host Wayland socket (+ /dev/dri if present)
base = "linux-fhs"              # optional: default "linux-fhs"

[nix]
nixpkgs = "github:NixOS/nixpkgs/nixos-unstable"  # upstream flake ref used by `venesection lock`
rev = "0123456789abcdef0123456789abcdef01234567" # required 40-hex commit SHA for build/up/run
nar_hash = "sha256-..."                          # required SRI hash for pure offline-verifiable builds

[env]
LANG = "C.UTF-8"

[packages]
# Nixpkgs attribute paths installed into the FHS rootfs (/bin, /usr/bin, /lib, /lib64)
devtools = ["git", "ripgrep", "fd", "curl", "jq"]

# Optional pinned external flake packages (locked inline by `venesection lock`)
# [[flake]]
# name = "mytool"
# url = "github:owner/repo"
# attr = "packages.x86_64-linux.default"
# rev = "0123456789abcdef0123456789abcdef01234567"
# nar_hash = "sha256-..."
# follows_nixpkgs = true        # default true: binds external flake's nixpkgs input to [nix]

[setup]
# Commands run once inside the fresh guest when `venesection up` creates a session
on_create = []

# Persistent caches that SURVIVE session teardown, each with its own retention TTL
[[cache]]
name = "cargo"                  # [a-zA-Z0-9._-]{1,64}
target = "/root/.cargo"         # absolute guest path (not reserved system roots)
ttl = "14d"                     # positive duration (Ns, Nm, Nh, Nd, Nw) or "forever"
scope = "shared"                # "shared" (across projects) or "project" (under system.name)

# Optional explicit host mounts (NONE by default — pure disposable workspace)
# [[mount]]
# host = "~/.gitconfig"         # directory, regular file, or Unix domain socket
# target = "/root/.gitconfig"
# mode = "ro"                   # "ro" (default) or "rw"
# optional = false              # if false (default), missing host path fails `up` fast
```

**Reproducibility rules:**
- `build`, `up`, and `run` **refuse** to build if `[nix].rev` (40 lowercase hex chars) or `[nix].nar_hash` (`sha256-...`) is missing, or if any `[[flake]]` entry lacks `rev` or `nar_hash` — printing an actionable error pointing to `venesection lock`.
- `venesection init` auto-detects `xenoo`'s currently pinned `nixpkgs` `rev` + `nar_hash` (reading `/etc/nixos/flake.lock` first, falling back to `nix flake metadata nixpkgs --json`) so fresh configs are immediately locked and reuse existing `/nix/store` packages.
- `venesection lock` resolves `[nix].nixpkgs` and every `[[flake]].url` via `nix flake metadata --json` and writes `rev` + `nar_hash` inline in `system.conf` (comment-preserving via `pkg/toml` CST).
- Canonical `env_id`: deterministic 16-hex BLAKE3 digest of canonicalized `(base, nix.rev, nix.nar_hash, sorted packages.devtools, sorted [[flake]] specs)` — identical inputs always map to the exact same `env_id` and cached rootfs build.

### 5.3 Zero-Config Throwaway Mode ("Check Out This App & Test It")

When `venesection run` or `venesection up` is invoked **without** `-c FILE` and no `system.conf` exists in the current directory:
- Venesection loads `~/.config/venesection/default.conf` if present, or synthesizes an in-memory **scratch profile** (`name = "scratch"`, `base = "linux-fhs"`, `devtools = ["git", "curl", "jq"]`, pinned to the host's current `nixpkgs` rev + `nar_hash` from `/etc/nixos/flake.lock` or `nix flake metadata`).
- Both `run` and `up` accept ad-hoc flags (usable in scratch mode *or* on top of a `system.conf`):
  - `--with pkg1,pkg2` — append extra nixpkgs attributes to the session's rootfs closure.
  - `--clone <git-url>` — clone a repo directly into the disposable `<session>/work` before starting.
  - `--copy <host-path>` — copy a local file or directory into disposable `<session>/work` (host original untouched).
  - `--no-net` — override `network = false` (`CLONE_NEWNET`, zero external network access) for testing untrusted code.
  - `--gui` — override `gui = true`, passing through the host Wayland socket (`$XDG_RUNTIME_DIR/$WAYLAND_DISPLAY` → `/run/venesection-wayland`) and `/dev/dri` (if present) so GUI apps can render on Hyprland while keeping their filesystem completely disposable.
- Because `network = true` shares the host network namespace by default, any web server started inside a throwaway session (`localhost:3000`, etc.) is immediately reachable from the host browser without extra port-forwarding flags.

### 5.4 Deterministic Nix FHS Rootfs Closure

For each `env_id`, `pkg/nixgen` emits a pure deterministic `flake.nix` + pinned `flake.lock` under `${CACHE_DIR}/builds/<env_id>/` and builds it via `nix build --no-write-lock-file --out-link ${CACHE_DIR}/gc-roots/<env_id>`:

1. Base packages for `"linux-fhs"`: `bashInteractive`, `coreutils`, `findutils`, `gnugrep`, `gnused`, `gawk`, `diffutils`, `which`, `less`, `cacert`, `tzdata`, `glibc`, plus user `devtools` and `[[flake]]` outputs.
2. Rootfs layout inside `/nix/store/<hash>-venesection-rootfs-<env_id>/`:
   - `/bin`, `/usr/bin`, `/sbin`, `/usr/sbin` via `symlinkJoin` (`sh` → `bash`, `/usr/bin/env` → `coreutils`).
   - `/lib`, `/lib64`, `/usr/lib`, `/usr/lib64` linking `glibc`'s dynamic loader (`ld-linux-x86-64.so.2`) and runtime shared libraries (`stdenv.cc.cc.lib`, libs from selected packages).
   - `/etc/passwd` (`root:x:0:0:root:/root:<shell>`), `/etc/group`, `/etc/os-release`, `/etc/nsswitch.conf`, `/etc/ssl/certs/ca-certificates.crt`, `/etc/hosts` (`127.0.0.1 localhost <hostname>`), `/etc/profile` (clean `PATH`, `SSL_CERT_FILE`, `HOME=/root`, prompt `root@<hostname>:\w# `).
   - Empty mount-target stubs: `/proc`, `/dev`, `/sys`, `/tmp`, `/var`, `/run`, `/root`, `/nix/store`, and `<system.workdir>`.
3. Build GC roots live in `${CACHE_DIR}/gc-roots/<env_id>` with `<env_id>.meta.json` (default build-cache TTL `30d`, pruned by `venesection cache prune` so `nixgc` on `xenoo` can reclaim old rootfs closures cleanly).

### 5.5 Runtime Sandbox, Session Anchor & Host Working Directory

#### Host Directory Layout
- **State dir** (`VENESECTION_STATE_DIR` or `${XDG_STATE_HOME:-~/.local/state}/venesection`):
  ```text
  sessions/<session_id>/
  ├── session.json        # id, name, env_id, conf_path, rootfs_path, workdir, anchor_pid, anchor_start_ticks, created_at, network, caches[]
  ├── anchor.sock         # Unix domain control socket for graceful anchor shutdown / health ping
  ├── work/               # HOST-VISIBLE WORKING DIRECTORY (owned by cinder; mounted at workdir inside guest)
  ├── upper/              # overlayfs writable upperdir (all guest OS changes land here)
  ├── ovl_work/           # overlayfs internal workdir
  └── merged/             # overlayfs mountpoint inside anchor's mount namespace
  ```
- **Cache dir** (`VENESECTION_CACHE_DIR` or `${XDG_CACHE_HOME:-~/.cache}/venesection`):
  ```text
  builds/<env_id>/
  gc-roots/<env_id> + <env_id>.meta.json
  caches/
  ├── shared/<name>/ + <name>.meta.json
  └── project/<proj>/<name>/ + <name>.meta.json
  ```

#### Namespace Anchor Lifecycle (`venesection up`)
1. Prune expired persistent caches (`now - last_used_at > ttl`), skipping any cache currently bound by a live session.
2. Resolve/build the reproducible rootfs store path for `env_id`.
3. Create `sessions/<session_id>/{work,upper,ovl_work,merged}` and ensure each configured `[[cache]]` host dir exists (updating `last_used_at`; for `scope = "shared"`, effective TTL is `max(existing_ttl, config_ttl)` so a short-TTL config never shrinks or wipes a longer-lived shared cache).
4. Validate every `[[mount]].host` path (`stat` on host; fail fast if missing unless `optional = true`).
5. Populate `work/` if `--clone` or `--copy` was requested.
6. Spawn the lightweight **session anchor** (`venesection __anchor <session_dir>`) with a readiness pipe:
   - Opens and binds the host-visible Unix control socket `<session_dir>/anchor.sock` **before** `pivot_root` so host `down` can connect to it.
   - Calls `unshare(CLONE_NEWUSER | CLONE_NEWNS | CLONE_NEWUTS | CLONE_NEWPID | (if !network then CLONE_NEWNET else 0))`.
   - Writes `/proc/self/setgroups = "deny"`, `/proc/self/uid_map = "0 <host_uid> 1"`, `/proc/self/gid_map = "0 <host_gid> 1"`.
   - Calls `fork()`: parent records child (`PID 1` in new PID ns) host PID + `/proc/<pid>/stat` start ticks, waits for readiness byte, and returns them to `venesection up`.
   - Inside PID-1 anchor child:
     1. `sethostname(hostname)` and remount `/` recursively `MS_REC | MS_PRIVATE`.
     2. Mount `overlayfs` (`lowerdir=<rootfs>,upperdir=upper,workdir=ovl_work`) onto `merged`.
     3. Mount `tmpfs` onto `merged/tmp` and `merged/run` **before** applying work/cache/user mounts (so subpaths under `/tmp/*` or `/run/*`, including Wayland sockets, are never shadowed).
     4. Create minimal `/dev` (`tmpfs` on `merged/dev`, bind-mount `/dev/{null,zero,full,random,urandom,tty}` from host, mount `devpts` on `merged/dev/pts` with `newinstance,ptmxmode=0666`, symlink `ptmx`, `fd`, `stdin`, `stdout`, `stderr`, mount `tmpfs` on `merged/dev/shm`; if `gui = true` and `/dev/dri` exists, bind-mount `/dev/dri` `ro`/`rw` as needed for rendering).
     5. Bind-mount `/nix/store` → `merged/nix/store` **read-only** (`MS_BIND | MS_REC`, then remount `MS_RDONLY`).
     6. Bind-mount `<session>/work` → `merged/<workdir>` (`rw`).
     7. Bind-mount each configured `[[cache]]` host dir → `merged/<cache.target>` (`rw`).
     8. Bind-mount each explicit `[[mount]]` host path → `merged/<mount.target>` (`ro` or `rw`; `stat` determines whether mountpoint is created as a directory or empty regular file so files and Unix sockets mount cleanly).
     9. If `gui = true`, bind-mount `$XDG_RUNTIME_DIR/$WAYLAND_DISPLAY` → `merged/run/venesection-wayland` (`rw`).
     10. If `network = true` and `/etc/resolv.conf` exists, bind-mount resolved `/etc/resolv.conf` → `merged/etc/resolv.conf` (`ro`).
     11. `chdir(merged)` → `syscall(SYS_pivot_root, ".", ".")` → `umount2(".", MNT_DETACH)` → `chdir("/")`.
     12. Mount `proc` onto `/proc` (`MS_NOSUID | MS_NOEXEC | MS_NODEV`).
     13. Signal readiness to parent, then loop accepting control socket commands (`PING` / `SHUTDOWN`) while reaping zombies (`waitpid(-1, WNOHANG)`). On `SHUTDOWN`, exit immediately with status `0` → Linux kernel atomically kills every remaining process in the PID namespace and destroys the mount namespace.
7. Write `session.json` immediately after anchor readiness (so even interruption mid-setup is cleanly recoverable via `ls`/`down`).
8. Run `[setup].on_create` commands sequentially inside the live session via `setns` exec. **On failure:** atomically roll back (tear down anchor + wipe session completely) and exit non-zero, unless `--keep-on-fail` was passed.
9. Print session name and host `work/` path.

#### Entering, Executing & Teardown
- **`enter` / `exec`:** Verify `anchor_pid` + `anchor_start_ticks` → open `/proc/<anchor_pid>/ns/{user,mnt,uts,pid[,net]}` → `setns()` in order (`user` first) → `fork()` into target PID ns → set sanitized guest env (`HOME=/root`, `USER=root`, `PATH=...`, `SSL_CERT_FILE`, `TERM`, optional `WAYLAND_DISPLAY`/`XDG_RUNTIME_DIR`, plus `[env]`) → `chdir(workdir)` → `execve()` → wait and return exact exit status (`128 + sig` on signal).
- **`down`:** Send `SHUTDOWN` over `anchor.sock` (2s grace, fallback `SIGKILL` after verifying `anchor_start_ticks`) → wait until anchor process has fully exited → recursively delete `<session_dir>` using `lstat` (never following symlinks into host paths!). Configured `[[cache]]` dirs remain untouched and expire on their own TTL.

### 5.6 CLI Surface

| Command | Behavior |
|---|---|
| `venesection init [--name NAME] [--packages a,b] [PATH]` | Scaffold a pinned `system.conf` (auto-pinning host `nixpkgs`) |
| `venesection lock [-c FILE]` | Resolve/update `[nix]` and `[[flake]]` `rev` + `nar_hash` inline in `system.conf` |
| `venesection build [-c FILE]` | Validate `system.conf` and build/cache the reproducible FHS rootfs |
| `venesection up [-c FILE] [--name NAME] [--with P] [--clone URL] [--copy PATH] [--no-net] [--gui] [--keep-on-fail] [--print-path]` | Spawn disposable session (works with `system.conf` or zero-config scratch mode) |
| `venesection enter [SESSION]` *(aliases: `login`, `shell`)* | Interactive `root@<hostname>` login shell in session (`/work`) |
| `venesection exec [SESSION] [--cwd DIR] [--] <CMD...>` | Run command inside session and propagate exact exit code |
| `venesection path [SESSION]` | Print absolute host path to `<session>/work` |
| `venesection ls` *(alias: `status`)* | List active and stale sessions (name, env_id, work path, PID status, uptime) |
| `venesection down [SESSION \| --all]` *(aliases: `destroy`, `rm`)* | Terminate session and wipe 100% of workspace & overlay (caches survive) |
| `venesection run [-c FILE] [--with P] [--clone URL] [--copy PATH] [--no-net] [--gui] [-- <CMD...>]` | One-shot: `up` → `enter`/`exec` → guaranteed `down` wipe on exit |
| `venesection cache ls` | List persistent caches & build GC roots (name, scope, TTL, age, expiry, size) |
| `venesection cache prune [--dry-run]` | Delete expired caches & GC roots (skipping caches in use by live sessions) |
| `venesection cache rm <SCOPE/NAME>` / `clear [--yes]` | Manually delete one or all caches |

Session selection convenience: if `[SESSION]` is omitted and exactly one live session exists (or one matches the current directory's `system.conf`), Venesection picks it automatically; otherwise it errors clearly listing active sessions.

### 5.7 Security & Safety Invariants
- **Strict path validation (`pkg/conf`, `pkg/state`):** Reject `..`, NUL bytes, relative guest targets, and reserved mount targets (`/`, `/proc`, `/dev`, `/sys`, `/nix`, `/nix/store`, `/tmp`, `/run` itself; subpaths like `/tmp/foo` or `/run/user/0/sock` are permitted).
- **PID-reuse guard:** Always verify `(anchor_pid, anchor_start_ticks)` from `/proc/<pid>/stat` before sending signals.
- **Symlink-safe wipe:** Delete `<session_dir>` strictly after anchor exit and via `lstat`-based traversal so a guest-created symlink pointing to `/home/cinder` only unlinks the symlink and never touches host files.
- **Persistent cache TTL invariant:** `ttl` must be a strictly positive duration or `"forever"` (anything ephemeral simply omits `[[cache]]`); `down` never mutates persistent caches; shared caches preserve the longest configured TTL across projects.

---

## 6. Design Calls Made (for Quick Review)

These were resolved during the builder check and are open to override if you'd prefer a different behavior:
1. **External flakes locked inline as `[[flake]]` tables** (with `rev`, `nar_hash`, and `follows_nixpkgs = true` by default) so a single `system.conf` stays 100% offline-reproducible without a second lockfile.
2. **Persistent caches require positive TTL or `"forever"`** (no `ttl = "0"` special case — anything meant to vanish on teardown simply isn't declared as a cache), and for **`scope = "shared"`**, when two projects set different TTLs for the same cache name, the **longest TTL wins** so a throwaway project can't accidentally wipe another project's shared cache.
3. **`[[mount]]` supports directories, regular files, and Unix sockets** (failing fast if missing unless `optional = true`), and `/tmp` + `/run` `tmpfs` mounts happen *before* user/cache/GUI bind mounts so subpaths under `/tmp/*` or `/run/*` work cleanly.
4. **Failed `[setup].on_create` rolls back atomically** (wipes the session so failed setups leave zero clutter), with `--keep-on-fail` available when debugging a broken `system.conf`.

---

## 7. What's Left to the Builder

- Internal `.blood` file layout inside `pkg/conf`, `pkg/nixgen`, `pkg/state`, `pkg/linux_ns`, and `venesection/`.
- Choice between `std.os` vs `extern service` wrappers for POSIX calls already in `std.os` (maintaining zero `.c` files and keeping all FFI strictly inside `pkg/linux_ns`).
- Exact `flake.nix` devShell wiring (Blood `v0.0.23` `dontFixup` + Clang 21 `blood-cc` + `std-store-0.0.23` cache) and release build/install script.
- Auto-generated session ID format when `--name` is omitted (e.g. `<name>-<6-hex>`).
- Table formatting and optional `--json` output for `ls` and `cache ls`.
- Full test suite: pure `blood test` suites for `pkg/conf`, `pkg/nixgen`, `pkg/state` + live `xenoo` integration tests verifying host `work/` visibility, guest `root` isolation, persistent cache survival across `down`, symlink-safe wipe, zero-config `run`, and `cache prune`.
- Initializing `/mnt/bigdrive/Projects/venesection` and creating private GitHub repo `cinderflaer/venesection` once approved.
