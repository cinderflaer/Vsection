# Venesection

Venesection is a **100% Pure Blood `v0.0.23`** repository (`5` packages, `35` source/test `.blood` files, `41` total `.blood` files, `0` `.c`/`.h` files, `0` `std.Unsafe`).

## Where Everything Lives

| Area | Path |
|---|---|
| Workspace manifest | [`/workspace.blood`](/workspace.blood) |
| Config parser, app catalog, lockfile codec, validator, BLAKE3 `env_id` (`caps: []`) | [`/pkg/conf/`](/pkg/conf/package.blood) |
| Pure-Blood `cache.nixos.org` store client (`nixbase32`, `narinfo` + Ed25519, `hydra`, `nar`, `rootfs`; `caps: []`) | [`/pkg/store/`](/pkg/store/package.blood) |
| Session/cache JSON state, TTL math, `/proc/stat` parser (`caps: []`) | [`/pkg/state/`](/pkg/state/package.blood) |
| Pure-Blood glibc namespace, `overlayfs`, `pidfd`, `FICLONE`, `unlinkat` engine (`c_sources: []`) | [`/pkg/linux_ns/`](/pkg/linux_ns/package.blood) |
| CLI driver, `store_ops.blood`, `mcp.blood` (16 tools), live rootless E2E suite | [`/venesection/`](/venesection/package.blood) |
| Self-hosting workspace config & lockfile | [`/system.conf`](/system.conf), [`/system.lock`](/system.lock) |
| Optional Nix Blood `v0.0.23` devShell / packaging flake | [`/flake.nix`](/flake.nix) |
| Antigravity plugin bundle | [`/agy-plugin/`](/agy-plugin/plugin.json) |
| Design spec & implementation plan | [`/docs/superpowers/`](/docs/superpowers/specs/2026-12-26-venesection-design.md) |

## Environment & Build

Develop inside a self-hosted Venesection workspace (`venesection up --name venesection-dev --copy .`) or with Blood `v0.0.23` + `clang` + `lld` on any Linux distro (optional `nix develop` also works):

```sh
venesection exec venesection-dev --cwd /work/venesection -- sh -c '
  blood check &&
  blood lint &&
  blood build venesection.main --release --opt 3 -o target/venesection
'
VENESECTION_BIN="$PWD/target/venesection" blood test --timeout 300 --show-output
```

## Checks & Invariants

- Zero `.c`, `.h`, `.py`, `.js`, or runtime helper scripts in the repository.
- Zero `std.Unsafe`; `pkg/conf`, `pkg/store`, and `pkg/state` MUST keep `caps: []` and zero `ffi`.
- Zero `nix build`, `nix flake`, or `run_nix_cmd` invocations in `pkg/` or `venesection/`.
- `pkg/linux_ns` MUST keep `c_sources: []` (direct glibc `extern service` only).
- Every `.blood` file declares `namespace <pkg>` on line 1; follow Blood `v0.0.23` syntax (`pub`/`priv`, `//`/`///` comments only, no `let mut`, `for ... else`).
- No wall-clock latency assertions in CI tests; assert exact functional outcomes and print timings informationally.
- No `..` segments in Markdown links; use repo-root paths (e.g. `/docs/BENCHMARKS.md`).

## CLI Subcommands

`init | add | remove (rm) | search | update | lock | build | up | enter (login, shell) | exec | path | ls (status) | down (destroy) | run | diff | export | snapshot | reset | mcp | cache (ls, prune, rm, clear) | --version | --help`
