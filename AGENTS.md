# Venesection

Venesection is a **100% Pure Blood `v0.0.23`** repository (`5` packages, `30` source/test `.blood` files, `0` `.c`/`.h` files, `0` `std.Unsafe`).

## Where Everything Lives

| Area | Path |
|---|---|
| Workspace manifest | [`/workspace.blood`](/workspace.blood) |
| Config parser, validator, lock editor, BLAKE3 `env_id` (`caps: []`) | [`/pkg/conf/`](/pkg/conf/package.blood) |
| Deterministic Nix FHS rootfs flake generator (`caps: []`) | [`/pkg/nixgen/`](/pkg/nixgen/package.blood) |
| Session/cache JSON state, TTL math, `/proc/stat` parser (`caps: []`) | [`/pkg/state/`](/pkg/state/package.blood) |
| Pure-Blood glibc namespace, `overlayfs`, `pidfd`, `FICLONE`, `unlinkat` engine (`c_sources: []`) | [`/pkg/linux_ns/`](/pkg/linux_ns/package.blood) |
| CLI driver & live rootless E2E suite | [`/venesection/`](/venesection/package.blood) |
| Self-hosting workspace config | [`/system.conf`](/system.conf) |
| Nix Blood `v0.0.23` devShell | [`/flake.nix`](/flake.nix) |
| Antigravity plugin bundle | [`/agy-plugin/`](/agy-plugin/plugin.json) |
| Design spec & implementation plan | [`/docs/superpowers/`](/docs/superpowers/specs/2026-12-26-venesection-design.md) |

## Environment & Build

Develop inside either a self-hosted Venesection workspace (`venesection up --copy .`) or the pinned Blood `v0.0.23` Nix devShell (`nix develop`):

```sh
nix develop -c sh -c '
  blood check &&
  blood lint &&
  blood build venesection.main --release --opt 3 -o target/venesection &&
  VENESECTION_BIN="$PWD/target/venesection" blood test
'
```

## Checks & Invariants

- Zero `.c`, `.h`, `.py`, `.js`, or runtime helper scripts in the repository.
- Zero `std.Unsafe`; `pkg/conf`, `pkg/nixgen`, and `pkg/state` MUST keep `caps: []` and zero `ffi`.
- `pkg/linux_ns` MUST keep `c_sources: []` (direct glibc `extern service` only).
- Every `.blood` file declares `namespace <pkg>` on line 1; follow Blood `v0.0.23` syntax (`pub`/`priv`, `//`/`///` comments only, no `let mut`, `for ... else`).
- No wall-clock latency assertions in CI tests; assert exact functional outcomes and print timings informationally.
- No `..` segments in Markdown links; use repo-root paths (e.g. `/docs/BENCHMARKS.md`).

## CLI Subcommands

`init | lock | build | up | enter (login, shell) | exec | path | ls (status) | down (destroy, rm) | run | diff | export | snapshot | reset | mcp | cache (ls, prune, rm, clear) | --version | --help`
