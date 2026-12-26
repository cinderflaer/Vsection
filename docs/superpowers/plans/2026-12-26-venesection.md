# Venesection Implementation Plan

> **For agentic workers:** Swarm execution by persistent domain ICs (`infra-eng`, `conf-eng`, `ns-eng`, `cli-eng`) + milestone adversarial review (`professor`). Each IC works in its own isolated git worktree under `/mnt/bigdrive/Projects/.venesection-worktrees/<worker-name>` on a feature branch, runs `blood test && blood check && blood lint` in its worktree, and rebases/pushes to `origin/main` cleanly.

**Goal:** Build **Venesection**, a 100% pure-Blood (`v0.0.23`) CLI tool that spawns bit-for-bit reproducible, rootless, disposable Linux FHS dev-environment and app-testing workspaces (`work/` directly usable by host agents + `root` inside via Linux namespaces and `overlayfs`) that wipe 100% completely on teardown while retaining user-configured persistent caches on TTL schedules.

**Architecture:** Multi-package pure-Blood workspace (`workspace.blood`) with strict capability separation: three zero-capability (`caps: []`) pure libraries (`pkg/conf`, `pkg/nixgen`, `pkg/state`), one isolated glibc-FFI-only Linux sandbox package (`pkg/linux_ns`, `c_sources: []`, zero `.c` files), and a thin CLI orchestrator binary (`venesection`). Each active session runs a lightweight pure-Blood namespace anchor process (`__anchor`) holding `user + mnt + uts + pid` (+ optional `net`) namespaces and kernel `overlayfs` open while `enter`/`exec` join via `setns()`.

**Tech Stack:** Blood `v0.0.23`, first-party `pkg/toml` (`caps: []`), Nix flakes (`flake.nix` devShell + deterministic FHS rootfs generation), Linux kernel `7.3+` rootless namespaces + `overlayfs` + `pivot_root` + `setns` via glibc `extern service`.

**Spec:** `/home/cinder/.gemini/antigravity/brain/7b5fbb9b-630c-4cde-8167-c0790e4040ea/venesection-design.md` (committed to `docs/superpowers/specs/2026-12-26-venesection-design.md` in Task 1).

---

## Global Constraints

- **100% pure Blood:** Zero `.c`, `.h`, `.py`, or runtime `.sh` helper scripts in the repository (only `.blood`, `workspace.blood`, `package.blood`, `flake.nix`, `README.md`, `docs/`).
- **Blood `v0.0.23` hygiene:** `pub`/`priv` on all items/fields, `//`/`///` comments only (no `/* */`), no `let mut`, `namespace <pkg>` in all workspace package files, `for ... else` where appropriate, no `unwired_export`.
- **Capability separation:** `pkg/conf`, `pkg/nixgen`, and `pkg/state` MUST declare `caps: []` and zero `ffi`. Only `pkg/linux_ns` declares `ffi: Ffi { symbols: [...] }` with `c_sources: []`.
- **Single-file reproducibility:** `build`, `up`, and `run` MUST reject configs missing pinned 40-lowercase-hex `[nix].rev` or `sha256-` `[nix].nar_hash`, or any `[[flake]]` missing `rev`/`nar_hash`.
- **Zero-`sudo` rootless operation:** All normal operations (`init`, `lock`, `build`, `up`, `enter`, `exec`, `down`, `run`, `cache`) run unprivileged as `cinder` (`uid 1000`).
- **Symlink-safe teardown & PID-reuse protection:** Recursive session wipe uses `lstat` (never follows symlinks into host paths) strictly *after* verifying the anchor process has exited; signaling always checks `(anchor_pid, anchor_start_ticks)` from `/proc/<pid>/stat`.
- **Repository & remote:** Local git repo at `/mnt/bigdrive/Projects/venesection`, branch `main`, private GitHub remote `cinderflaer/venesection`.
- **No wall-clock assertions in CI tests:** Assert exact functional outcomes, not brittle `< 200ms` latency bounds.
- **Finish gate per task:** `blood test && blood check && blood lint` (plus `blood build --release` for CLI tasks) must pass with zero errors/warnings before committing.

---

## Review Focus

Five implied edge cases / failure modes that MUST be covered by dedicated tests in their owning tasks:

1. **Symlink-to-host escape on wipe (`pkg/linux_ns` — Task 4):** A guest process creates a symlink inside `/work/escape -> /tmp/host_sentinel_dir` (containing a live host file); `venesection down` / `wipe_dir_safe` MUST unlink the symlink and leave `/tmp/host_sentinel_dir` and its contents 100% intact.
2. **Guest mount target shadowing or reserved-root clobbering (`pkg/conf` — Task 2, `pkg/linux_ns` — Task 4):** `system.conf` attempts `cache.target = "/nix/store"`, `"/tmp"`, `"/proc"`, `"/work/../etc"`, or duplicate overlapping targets; `pkg/conf` MUST reject them, while allowing valid subpaths like `"/run/venesection-wayland"` and `"/tmp/custom"` mounted *after* `/tmp` and `/run` `tmpfs`.
3. **Shared cache TTL shrink protection & active-session protection (`pkg/state` — Task 3):** Project B configures `scope = "shared"` cache `cargo` with `ttl = "1h"` after Project A configured `ttl = "14d"`; effective TTL MUST remain `14d` (`max`), and `cache prune` MUST skip any cache currently referenced by an active live session even if past TTL.
4. **Stale / dead anchor & PID-reuse safety (`pkg/state` — Task 3, `pkg/linux_ns` — Task 4):** A session's `session.json` records an `anchor_pid` whose `/proc/<pid>/stat` start ticks no longer match (recycled PID) or does not exist; `is_anchor_alive` MUST return `false`, `down` MUST NOT signal the unrelated process, and `down` MUST still wipe the stale session dir cleanly.
5. **Comment-preserving `venesection lock` & unpinned rejection (`pkg/conf` — Task 2):** `system.conf` has user comments, custom formatting, missing `[nix].rev`, and an unpinned `[[flake]]`; `parse_and_validate` MUST reject it for build/up, while `apply_locks` MUST insert/update `rev` and `nar_hash` via `pkg/toml` CST without destroying comments or other sections, producing a valid config that passes validation.

---

## Frozen Cross-Package Contract (`[Contract]`)

All ICs MUST adhere strictly to these exact package names, types, and function signatures:

### `pkg/conf` (`namespace conf`, `caps: []`)
- `pub enum MountMode { Ro, Rw }`
- `pub enum CacheScope { Shared, Project }`
- `pub enum CacheTtl { Seconds(u64), Forever }`
- `pub struct NixPin { pub nixpkgs: str, pub rev: str, pub nar_hash: str }`
- `pub struct FlakePkg { pub name: str, pub url: str, pub attr: str, pub rev: str, pub nar_hash: str, pub follows_nixpkgs: bool }`
- `pub struct CacheSpec { pub name: str, pub target: str, pub ttl: CacheTtl, pub scope: CacheScope }`
- `pub struct MountSpec { pub host: str, pub target: str, pub mode: MountMode, pub optional: bool }`
- `pub struct SystemConf { pub name: str, pub hostname: str, pub shell: str, pub workdir: str, pub network: bool, pub gui: bool, pub base: str, pub nix: NixPin, pub env: Vec<EnvEntry>, pub devtools: Vec<str>, pub flakes: Vec<FlakePkg>, pub on_create: Vec<str>, pub caches: Vec<CacheSpec>, pub mounts: Vec<MountSpec> }`
- `pub struct EnvEntry { pub key: str, pub value: str }`
- `pub struct ConfError { pub line: u64, pub col: u64, pub msg: str }`
- `pub struct LockUpdate { pub nixpkgs_rev: str, pub nixpkgs_nar_hash: str, pub flake_pins: Vec<FlakePinUpdate> }`
- `pub struct FlakePinUpdate { pub index: u64, pub rev: str, pub nar_hash: str }`
- Functions:
  - `pub fn parse(text: str) -> SystemConf fails { ConfError }` (parses TOML + validates schema, identifiers, paths, TTLs; allows empty `rev`/`nar_hash` so `lock` can inspect it)
  - `pub fn require_locked(cfg: SystemConf) fails { ConfError }` (enforces 40-lowercase-hex `rev` and `sha256-` `nar_hash` on `[nix]` and every `[[flake]]`)
  - `pub fn parse_duration_ttl(s: str) -> CacheTtl fails { ConfError }` (positive `Ns`/`Nm`/`Nh`/`Nd`/`Nw` or `"forever"`; rejects `"0"`, `"0s"`, negatives, garbage)
  - `pub fn format_ttl(ttl: CacheTtl) -> str`
  - `pub fn validate_ident(s: str) -> bool` (`[a-zA-Z0-9._-]{1,64}`, not starting with `.`)
  - `pub fn validate_guest_target(path: str, allow_workdir: bool) fails { ConfError }` (absolute, normalized, no `..`, no NUL, rejects reserved exact targets `/`, `/proc`, `/dev`, `/sys`, `/nix`, `/nix/store`, `/tmp`, `/run` and subpaths under `/proc/`, `/dev/`, `/sys/`, `/nix/store/`)
  - `pub fn compute_env_id(cfg: SystemConf) -> str` (16 lowercase hex chars from canonical BLAKE3 of `base`, `nix.rev`, `nix.nar_hash`, sorted `devtools`, sorted `flakes`)
  - `pub fn scratch_config(rev: str, nar_hash: str, extra_devtools: Vec<str>, network: bool, gui: bool) -> SystemConf`
  - `pub fn render_default_toml(name: str, rev: str, nar_hash: str, devtools: Vec<str>) -> str`
  - `pub fn apply_locks(text: str, upd: LockUpdate) -> str fails { ConfError }` (comment-preserving TOML edit via `pkg/toml`)

### `pkg/nixgen` (`namespace nixgen`, `caps: []`)
- `pub struct GeneratedFlake { pub env_id: str, pub flake_nix: str, pub flake_lock: str }`
- `pub struct GenError { pub msg: str }`
- `pub struct FlakeRef { pub owner: str, pub repo: str, pub ref_name: Option<str> }`
- Functions:
  - `pub fn parse_github_ref(url: str) -> FlakeRef fails { GenError }` (parses `github:owner/repo` and `github:owner/repo/branch`)
  - `pub fn generate(cfg: conf.SystemConf) -> GeneratedFlake fails { GenError }` (emits pure deterministic `flake.nix` + pinned `flake.lock` building the `linux-fhs` rootfs derivation with `base` packages + `cfg.devtools` + `cfg.flakes`, `/bin`, `/usr/bin`, `/lib`, `/lib64`, `/etc/{passwd,group,os-release,nsswitch.conf,hosts,profile,ssl/certs/ca-certificates.crt}`, and empty mount stubs `/proc`, `/dev`, `/sys`, `/tmp`, `/var`, `/run`, `/root`, `/nix/store`, and `cfg.workdir`)
  - `pub fn flake_meta_args(url: str) -> Vec<str>` (exact args for `nix flake metadata --json --no-write-lock-file <url>`)
  - `pub fn parse_host_nixpkgs_lock(flake_lock_json: str) -> conf.NixPin fails { GenError }` (extracts `nodes.nixpkgs.locked.{owner,repo,rev,narHash}` from `/etc/nixos/flake.lock` or `nix flake metadata --json`)

### `pkg/state` (`namespace state`, `caps: []`)
- `@derive(std.Json) pub struct SessionRecord { pub id: str, pub name: str, pub env_id: str, pub conf_path: str, pub rootfs_path: str, pub workdir_guest: str, pub workdir_host: str, pub hostname: str, pub shell: str, pub network: bool, pub gui: bool, pub anchor_pid: u64, pub anchor_start_ticks: u64, pub created_at: u64, pub env_keys: Vec<str>, pub env_vals: Vec<str>, pub cache_keys: Vec<str> }`
- `@derive(std.Json) pub struct CacheMeta { pub key: str, pub name: str, pub scope: str, pub project: str, pub target: str, pub ttl_secs: i64, pub created_at: u64, pub last_used_at: u64 }` (`ttl_secs == -1` represents `"forever"`, `> 0` represents finite seconds)
- `@derive(std.Json) pub struct GcRootMeta { pub env_id: str, pub store_path: str, pub ttl_secs: i64, pub created_at: u64, pub last_used_at: u64 }`
- `pub struct Layout { pub state_dir: str, pub cache_dir: str }`
- `pub struct StateError { pub msg: str }`
- Functions:
  - `pub fn resolve_layout(env_state: Option<str>, env_cache: Option<str>, xdg_state: Option<str>, xdg_cache: Option<str>, home: str) -> Layout`
  - `pub fn session_dir(layout: Layout, session_id: str) -> str`
  - `pub fn session_work_dir(layout: Layout, session_id: str) -> str`
  - `pub fn session_json_path(layout: Layout, session_id: str) -> str`
  - `pub fn session_sock_path(layout: Layout, session_id: str) -> str`
  - `pub fn build_dir(layout: Layout, env_id: str) -> str`
  - `pub fn gc_root_path(layout: Layout, env_id: str) -> str`
  - `pub fn cache_key(project: str, spec: conf.CacheSpec) -> str` (`"shared/<name>"` or `"project/<project>/<name>"`)
  - `pub fn cache_data_dir(layout: Layout, key: str) -> str`
  - `pub fn cache_meta_path(layout: Layout, key: str) -> str`
  - `pub fn merge_shared_ttl(existing_secs: i64, incoming: conf.CacheTtl) -> i64` (`-1` forever beats any finite; otherwise `max`)
  - `pub fn is_expired(ttl_secs: i64, last_used_at: u64, now: u64) -> bool` (`false` if `ttl_secs < 0`; otherwise `now >= last_used_at && (now - last_used_at) > ttl_secs.to_u64()`)
  - `pub fn parse_proc_stat_start_ticks(stat_line: str) -> u64 fails { StateError }` (safely parses field 22 after the LAST `)` in `/proc/<pid>/stat` so comm names containing spaces or parens cannot fool the parser!)
  - `pub fn select_session(sessions: Vec<SessionRecord>, alive_flags: Vec<bool>, requested: Option<str>, local_project: Option<str>) -> SessionRecord fails { StateError }`
  - `pub fn encode_session(rec: SessionRecord) -> str` / `pub fn decode_session(text: str) -> SessionRecord fails { StateError }`
  - `pub fn encode_cache_meta(m: CacheMeta) -> str` / `pub fn decode_cache_meta(text: str) -> CacheMeta fails { StateError }`
  - `pub fn encode_gc_meta(m: GcRootMeta) -> str` / `pub fn decode_gc_meta(text: str) -> GcRootMeta fails { StateError }`

### `pkg/linux_ns` (`namespace linux_ns`, isolated FFI package, `c_sources: []`)
- `pub struct BindMount { pub host_path: str, pub guest_path: str, pub read_only: bool }`
- `pub struct AnchorConfig { pub session_dir: str, pub rootfs_path: str, pub workdir_host: str, pub workdir_guest: str, pub hostname: str, pub network: bool, pub gui: bool, pub wayland_host_sock: Option<str>, pub caches: Vec<BindMount>, pub mounts: Vec<BindMount> }`
- `pub struct AnchorHandle { pub pid: u64, pub start_ticks: u64 }`
- `pub struct ExecRequest { pub anchor_pid: u64, pub anchor_start_ticks: u64, pub network: bool, pub workdir: str, pub program: str, pub args: Vec<str>, pub env: Vec<str> }`
- `pub struct NsError { pub code: i32, pub msg: str }`
- Functions:
  - `pub fn spawn_anchor(exe_path: str, session_dir: str, cfg_path: str) -> AnchorHandle fails { NsError }` (spawns `exe_path __anchor <session_dir> <cfg_path>` with readiness pipe, returns PID-1 anchor's host PID + `/proc/<pid>/stat` start ticks)
  - `pub fn run_anchor_main(session_dir: str, cfg: AnchorConfig, ready_fd: i32) -> u8 fails { NsError }` (creates control socket `<session_dir>/anchor.sock` BEFORE pivot_root, unshares `USER|NS|UTS|PID[|NET]`, writes `setgroups`/`uid_map`/`gid_map`, forks PID 1, sets hostname, mounts private `/`, `overlayfs`, `tmpfs` on `/tmp` & `/run`, `/dev` + `devpts` + `/dev/shm` [+ `/dev/dri`], read-only `/nix/store`, `/work`, caches, mounts [dir/file/socket via `stat`], Wayland socket, `/etc/resolv.conf`, `pivot_root(".", ".")` + `umount2(".", MNT_DETACH)`, mounts `/proc`, signals parent with PID + ticks, loops on `anchor.sock` (`PING` → `PONG`, `SHUTDOWN` → exit 0) while reaping zombies)
  - `pub fn join_and_exec(req: ExecRequest) -> u8 fails { NsError }` (verifies PID + start ticks, `setns` in order `user` → `mnt` → `uts` → `pid` [→ `net`], `fork()`, `chdir(req.workdir)`, `execve`, waits and returns exact exit code / `128 + sig`)
  - `pub fn is_anchor_alive(pid: u64, start_ticks: u64) -> bool`
  - `pub fn stop_anchor(sock_path: str, pid: u64, start_ticks: u64) fails { NsError }` (sends `SHUTDOWN` over `anchor.sock`, waits up to 2s, falls back to `SIGKILL` after re-checking `start_ticks`, waits until exited)
  - `pub fn wipe_dir_safe(path: str) fails { NsError }` (`lstat`-based recursive unlink/rmdir that NEVER follows symlinks into host paths)
  - `pub fn stat_path_kind(path: str) -> u8 fails { NsError }` (`0` = missing, `1` = dir, `2` = file/socket/fifo/symlink)
  - `pub fn read_proc_start_ticks(pid: u64) -> u64 fails { NsError }`

---

## Tasks

### Task 1: Repository Bootstrap, Private GitHub Repo, Nix DevShell & Workspace Skeleton (`infra-eng`)

**Files:**
- Create: `/mnt/bigdrive/Projects/venesection/.gitignore`
- Create: `/mnt/bigdrive/Projects/venesection/flake.nix`
- Create: `/mnt/bigdrive/Projects/venesection/workspace.blood`
- Create: `/mnt/bigdrive/Projects/venesection/docs/superpowers/specs/2026-12-26-venesection-design.md` (copy from artifact)
- Create: `/mnt/bigdrive/Projects/venesection/docs/superpowers/plans/2026-12-26-venesection.md` (copy from scratch plan)
- Create: `pkg/conf/package.blood`, `pkg/conf/conf.blood` (stub)
- Create: `pkg/nixgen/package.blood`, `pkg/nixgen/nixgen.blood` (stub)
- Create: `pkg/state/package.blood`, `pkg/state/state.blood` (stub)
- Create: `pkg/linux_ns/package.blood`, `pkg/linux_ns/linux_ns.blood` (stub)
- Create: `venesection/package.blood`, `venesection/main.blood` (stub)

**Steps:**
- [ ] **Step 1:** Create `/mnt/bigdrive/Projects/venesection`, run `git init -b main`, create private GitHub repo `cinderflaer/venesection` (`gh repo create venesection --private --source=. --remote=origin`).
- [ ] **Step 2:** Copy design doc and plan into `docs/superpowers/specs/` and `docs/superpowers/plans/`.
- [ ] **Step 3:** Write `flake.nix` devShell following Blood NixOS `v0.0.23` rules (`dontFixup = true`, `dontStrip = true`, unpatched ELF, `llvmPackages_21.clangUseLLVM` + `blood-cc`, atomic `std-store-0.0.23` unpack, `BLOOD_TOOLCHAIN=local`, `nix`, `git`).
- [ ] **Step 4:** Write `workspace.blood` (`members: ["pkg/conf", "pkg/nixgen", "pkg/state", "pkg/linux_ns", "venesection"]`, `toolchain: "0.0.23"`), member `package.blood` manifests matching `[Contract]` capabilities, run `blood pkg add toml` in `pkg/conf` + `blood pkg lock`, and stub `.blood` entry files.
- [ ] **Step 5:** Verify `blood check && blood lint` passes on the skeleton workspace and `nix flake check` (or `nix develop -c blood --version`) works cleanly.
- [ ] **Step 6:** Commit to `main` and push `origin/main`. Create worktree parent `/mnt/bigdrive/Projects/.venesection-worktrees/`.

---

### Task 2: Pure Config & Nix Generator (`pkg/conf` + `pkg/nixgen`) (`conf-eng`)

**Worktree:** `/mnt/bigdrive/Projects/.venesection-worktrees/conf-eng` (branch `feat/conf-nixgen`)

**Files:**
- Modify/Create: `pkg/conf/conf.blood`, `pkg/conf/validate.blood`, `pkg/conf/lock.blood`, `pkg/conf/conf_tests.blood`
- Modify/Create: `pkg/nixgen/nixgen.blood`, `pkg/nixgen/nixgen_tests.blood`

**Interfaces:** Exact `[Contract]` types & functions for `pkg/conf` and `pkg/nixgen`.

**TDD Steps:**
- [ ] **Step 1:** Write failing tests in `pkg/conf/conf_tests.blood` covering:
  - Full valid `system.conf` parsing (`[system]`, `[nix]`, `[env]`, `[packages]`, `[[flake]]`, `[setup]`, `[[cache]]`, `[[mount]]`).
  - Defaults (`hostname = name`, `shell = "/bin/bash"`, `workdir = "/work"`, `network = true`, `gui = false`, `base = "linux-fhs"`, `mount.mode = .Ro`, `mount.optional = false`, `flake.follows_nixpkgs = true`).
  - Duration parsing (`"30s"`, `"15m"`, `"24h"`, `"14d"`, `"2w"`, `"forever"`) and rejection of `"0"`, `"0s"`, `"-5d"`, `""`, `"abc"`.
  - **Review Focus #2:** Guest target validation rejecting `/`, `/proc`, `/dev`, `/sys`, `/nix`, `/nix/store`, `/tmp`, `/run`, `/proc/self`, `/nix/store/foo`, `/work/../etc`, relative `"work"`, duplicate targets across `workdir`/`cache`/`mount`; accepting `"/root/.cargo"`, `"/run/venesection-wayland"`, `"/tmp/custom"`.
  - **Review Focus #5:** `require_locked` rejecting missing/short/uppercase `rev` or bad `nar_hash` on `[nix]` or `[[flake]]`, and `apply_locks` updating `[nix]` and `[[flake]]` pins while preserving user comments and passing `parse` + `require_locked`.
  - `compute_env_id` determinism: identical inputs in different `devtools` order produce identical 16-hex `env_id`; changing `rev`, `nar_hash`, or any package changes `env_id`.
  - `scratch_config` and `render_default_toml` round-trip cleanly through `parse` + `require_locked`.
- [ ] **Step 2:** Run `blood test pkg/conf` to confirm tests fail.
- [ ] **Step 3:** Implement `pkg/conf` (`caps: []`, zero FFI) using `pkg/toml` and `std.hash` BLAKE3.
- [ ] **Step 4:** Run `blood test pkg/conf` to confirm PASS.
- [ ] **Step 5:** Write failing tests in `pkg/nixgen/nixgen_tests.blood` covering:
  - `parse_github_ref` (`"github:NixOS/nixpkgs/nixos-unstable"`, `"github:owner/repo"`, error on invalid refs).
  - `generate` producing deterministic `flake.nix` + `flake.lock` containing pinned `rev`, `narHash`, FHS dirs (`/bin`, `/usr/bin`, `/lib64`, `/etc/passwd`, `/etc/os-release`, `/etc/ssl/certs/ca-certificates.crt`, `/etc/profile`, custom `workdir`), all `devtools`, and `[[flake]]` inputs with `follows = "nixpkgs"` when `follows_nixpkgs == true`.
  - Nix string escaping safety (package names validated against strict `[a-zA-Z0-9._+-]` attr path characters so no Nix injection is possible).
  - `parse_host_nixpkgs_lock` parsing real `/etc/nixos/flake.lock` JSON structure and `nix flake metadata --json` output.
- [ ] **Step 6:** Implement `pkg/nixgen` (`caps: []`, zero FFI).
- [ ] **Step 7:** Run `blood test && blood check && blood lint` in worktree, commit, rebase onto `origin/main`, push `origin/main`.

---

### Task 3: Pure Session/Cache State (`pkg/state`) + Pure-Blood Linux Namespace Engine (`pkg/linux_ns`) (`ns-eng`)

**Worktree:** `/mnt/bigdrive/Projects/.venesection-worktrees/ns-eng` (branch `feat/state-linux-ns`)

**Files:**
- Modify/Create: `pkg/state/state.blood`, `pkg/state/state_tests.blood`
- Modify/Create: `pkg/linux_ns/ffi.blood`, `pkg/linux_ns/anchor.blood`, `pkg/linux_ns/join.blood`, `pkg/linux_ns/wipe.blood`, `pkg/linux_ns/linux_ns_tests.blood`

**Interfaces:** Exact `[Contract]` types & functions for `pkg/state` and `pkg/linux_ns`.

**TDD Steps (`pkg/state`):**
- [ ] **Step 1:** Write failing tests in `pkg/state/state_tests.blood` covering:
  - `resolve_layout` priority (`VENESECTION_*` > `XDG_*` > `$HOME/.local/state` & `$HOME/.cache`).
  - `cache_key` (`shared/<name>` vs `project/<proj>/<name>`).
  - **Review Focus #3:** `merge_shared_ttl` (`14d` + `1h` → `14d`; `7d` + `forever` → `forever`; `forever` + `1h` → `forever`), `is_expired` boundary conditions (`now == last_used`, `elapsed == ttl` false, `elapsed == ttl + 1` true, `forever` always false).
  - **Review Focus #4:** `parse_proc_stat_start_ticks` handling normal comm `(venesection)`, comm with spaces `(my proc)`, and comm with nested parens `(foo (bar) )` accurately extracting field 22.
  - `select_session` auto-select (explicit match, single live session, local project match, error listing options on ambiguity, ignoring dead sessions unless requested).
  - JSON round-trips for `SessionRecord`, `CacheMeta`, `GcRootMeta`.
- [ ] **Step 2:** Implement `pkg/state` (`caps: []`, zero FFI) and verify `blood test pkg/state` PASS.

**TDD Steps (`pkg/linux_ns` — 100% pure Blood, `c_sources: []`):**
- [ ] **Step 3:** Inspect `std.os` via `blood map --sig 'std.os.*'` and define minimal `extern service` in `pkg/linux_ns/ffi.blood` binding standard glibc Linux symbols (`unshare`, `setns`, `mount`, `umount2`, `syscall` for `SYS_pivot_root = 155` on x86_64, `sethostname`, `chdir`, `getuid`, `getgid`, `getpid`, `fork`, `waitpid`, `execve`, `kill`, `prctl`, `setsid`, `_exit`, `open`, `close`, `read`, `write`, `pipe`, `socket`, `bind`, `listen`, `accept`, `connect`, `lstat`, `stat`, `chmod`, `mkdir`, `symlink`, `unlink`, `rmdir`, `opendir`, `readdir`, `closedir`, `dup2`, `fcntl`). Zero `.c` files!
- [ ] **Step 4:** Implement `wipe_dir_safe` (`lstat`-based recursive unlink/rmdir that NEVER follows symlinks), `read_proc_start_ticks`, `is_anchor_alive`, `stat_path_kind`, `run_anchor_main`, `spawn_anchor`, `join_and_exec`, `stop_anchor`.
  - Pay special attention to mount order: `overlayfs` → `tmpfs` on `/tmp` & `/run` → `/dev` + `devpts` + `/dev/shm` [+ `/dev/dri`] → `/nix/store` `ro` → `work/` → `caches` → `mounts` (stat host: dir vs file/socket) → Wayland socket → `/etc/resolv.conf` `ro` → `pivot_root(".", ".")` + `umount2(".", MNT_DETACH)` → `chdir("/")` → `proc` on `/proc`.
  - Keep `anchor.sock` bound *before* `pivot_root` so host `stop_anchor` reaches it even after pivot.
  - Ensure `defer keep(...)` for any CStr/buffer slices passed to FFI!
- [ ] **Step 5:** Write live tests in `pkg/linux_ns/linux_ns_tests.blood`:
  - **Review Focus #1 (symlink-safe wipe):** Create `temp_session/work/escape -> temp_host_sentinel/dir` containing `keep.txt`; run `wipe_dir_safe(temp_session)`; assert `temp_session` is completely gone AND `temp_host_sentinel/dir/keep.txt` still exists untouched!
  - **Review Focus #4 (PID-reuse guard):** Assert `is_anchor_alive(my_pid, my_real_ticks) == true` and `is_anchor_alive(my_pid, my_real_ticks + 9999) == false` and `is_anchor_alive(999999999, 1) == false`.
  - `stat_path_kind` on missing path, directory, and regular file.
  - Live rootless namespace smoke test (if running inside a full CLI test or direct fork test: verifying `unshare`, `uid_map`, `overlayfs`, `pivot_root`!).
- [ ] **Step 6:** Run `blood test && blood check && blood lint` in worktree, commit, rebase onto `origin/main`, push `origin/main`.

---

### Task 4: CLI Binary, Subcommands, Zero-Config Scratch Mode & Live E2E Tests (`venesection/`) (`cli-eng`)

**Worktree:** `/mnt/bigdrive/Projects/.venesection-worktrees/cli-eng` (branch `feat/cli`)

**Files:**
- Modify/Create: `venesection/main.blood`, `venesection/cli.blood`, `venesection/nix_ops.blood`, `venesection/session_ops.blood`, `venesection/cache_ops.blood`, `venesection/e2e_tests.blood`

**Interfaces:** Consumes `pkg/conf`, `pkg/nixgen`, `pkg/state`, `pkg/linux_ns`.

**Steps:**
- [ ] **Step 1:** Implement CLI argument parser (`venesection/cli.blood`) with unit tests for all subcommands and aliases (`init`, `lock`, `build`, `up`, `enter`/`login`/`shell`, `exec`, `path`, `ls`/`status`, `down`/`destroy`/`rm`, `run`, `cache ls|prune|rm|clear`, internal `__anchor`, `--help`, `--version`).
- [ ] **Step 2:** Implement `nix_ops.blood`:
  - Host `nixpkgs` pin auto-discovery (`/etc/nixos/flake.lock` first, fallback `nix flake metadata nixpkgs --json`).
  - `venesection lock`: runs `nix flake metadata --json` for `[nix].nixpkgs` and each `[[flake]].url`, calls `conf.apply_locks`, writes updated `system.conf` atomically (temp file + rename).
  - `venesection build`: verifies `conf.require_locked`, computes `env_id`, checks cached GC root `${CACHE_DIR}/gc-roots/<env_id>`, generates `flake.nix` + `flake.lock` via `nixgen.generate`, runs `nix build --no-write-lock-file --out-link <gc_root> path:<build_dir>#rootfs`, updates `<env_id>.meta.json`.
- [ ] **Step 3:** Implement `cache_ops.blood`:
  - Ensure cache dir + update `CacheMeta` with `state.merge_shared_ttl` and `now`.
  - Auto-prune expired caches & GC roots (skipping any `cache_key` or `env_id` referenced by a live session).
  - `cache ls` (formatted table + `--json`), `cache prune [--dry-run]`, `cache rm <key>`, `cache clear [--yes]`.
- [ ] **Step 4:** Implement `session_ops.blood`:
  - Zero-config scratch mode when `-c` omitted and no `./system.conf` exists (loads `~/.config/venesection/default.conf` or `conf.scratch_config`), plus `--with`, `--clone`, `--copy`, `--no-net`, `--gui`, `--keep-on-fail`.
  - `up`: auto-prune caches → build rootfs → create session dirs → ensure caches → validate mounts (`stat_path_kind`, fail fast unless `optional`) → `--clone` (`git clone`) / `--copy` into `work/` → write anchor config JSON → `linux_ns.spawn_anchor` → write `session.json` → execute `[setup].on_create` sequentially via `join_and_exec` (atomic rollback via `down` on non-zero exit unless `--keep-on-fail`) → print session name & `work/` path (or raw path only with `--print-path`).
  - `enter` / `exec`: select session → verify anchor alive → construct clean sanitized guest env (`HOME=/root`, `USER=root`, `PATH=...`, `SSL_CERT_FILE=/etc/ssl/certs/ca-certificates.crt`, `TERM`, optional Wayland vars, plus `[env]`) → `linux_ns.join_and_exec`.
  - `down`: stop anchor (`linux_ns.stop_anchor`) → `linux_ns.wipe_dir_safe(session_dir)`.
  - `run`: `up` → `enter` (or `exec <CMD...>`) → guaranteed `down` in `defer` even on non-zero exit!
- [ ] **Step 5:** Write and run full live E2E integration tests on `xenoo` (against an isolated temp `VENESECTION_STATE_DIR` + `VENESECTION_CACHE_DIR` so host state stays untouched!):
  1. `init` → `build` → `up` → verify host `work/` file edit is immediately visible inside guest `/work` via `exec`!
  2. Verify guest runs as `uid=0(root)`, custom `hostname`, and writes to `/etc/venesection-test` & `/tmp/junk` succeed inside guest without touching `xenoo`!
  3. Verify `[[cache]]` writes survive `down` and reappear inside a second session, while `/work` and `/etc/venesection-test` are 100% wiped on `down`!
  4. Verify guest symlink `/work/escape -> <host_sentinel>` is NOT followed during `down` (`host_sentinel` intact)!
  5. Verify failed `on_create` rolls back and wipes session completely!
  6. Verify zero-config `run --with jq -- sh -c 'id -u && jq -n 1+1'` works without a `system.conf` and leaves zero session directories afterward!
  7. Verify `--no-net` isolates network namespace!
  8. Verify `cache ls` and `cache prune` cleanly remove expired caches while sparing active-session caches!
- [ ] **Step 6:** Run `blood test && blood check && blood lint && blood build venesection.main --release -o target/venesection`, commit, rebase onto `origin/main`, push `origin/main`.

---

### Task 5: Docs, Release Build Verification & Adversarial Gate (`infra-eng` + `professor`)

- [ ] **Step 1 (`infra-eng`):** Write concise, literal `README.md` (verified against actual CLI flags and live output), verify clean `nix develop -c ...` build and `blood build --release`, ensure `.gitignore` ignores build artifacts, push `origin/main`.
- [ ] **Step 2 (`professor` — read-only adversarial audit):** Audit full `main` diff against the 6-point Pre-PR Adversarial Review & Defect Gate (FFI lifetimes/bounds/errno/`defer keep`, PID-reuse, symlink-safe wipe, mount ordering, path traversal, Nix injection, cache TTL merge/prune safety, literal README claim verification).
- [ ] **Step 3:** Fix any Blocker/Major findings via owning ICs → re-verify → clean up all `.venesection-worktrees/*` and merged local/remote feature branches → verify `git status` clean and `origin/main` up-to-date.
