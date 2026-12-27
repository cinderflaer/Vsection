# Vsection

Vsection is a **100% Pure Blood `v0.0.25`** repository (`5` packages, `39` source/test `.blood` files, `45` total `.blood` files, `0` `.c`/`.h` files, `0` `std.Unsafe`).

## Where Everything Lives

| Area | Path |
|---|---|
| Workspace manifest | [`/workspace.blood`](/workspace.blood) |
| Config parser, app catalog, lockfile codec, validator, BLAKE3 `env_id` (`caps: []`) | [`/pkg/conf/`](/pkg/conf/package.blood) |
| Pure-Blood `cache.nixos.org` store client (`nixbase32`, `narinfo` + Ed25519, `hydra`, `nar`, `rootfs`; `caps: []`) | [`/pkg/store/`](/pkg/store/package.blood) |
| Session/cache JSON state, TTL math, `/proc/stat` parser (`caps: []`) | [`/pkg/state/`](/pkg/state/package.blood) |
| Pure-Blood glibc namespace, `overlayfs`, `pidfd`, `FICLONE`, `unlinkat` engine (`c_sources: []`) | [`/pkg/linux_ns/`](/pkg/linux_ns/package.blood) |
| CLI driver, `store_ops.blood`, `mcp.blood` (20 tools), live rootless E2E suite | [`/vsection/`](/vsection/package.blood) |
| Self-hosting workspace config & lockfile | [`/system.conf`](/system.conf), [`/system.lock`](/system.lock) |
| Optional Nix Blood `v0.0.25` devShell / packaging flake | [`/flake.nix`](/flake.nix) |
| Antigravity plugin bundle | [`/agy-plugin/`](/agy-plugin/plugin.json) |

## Environment & Build

Develop inside a self-hosted Vsection workspace (`vsection up --name vsection-dev --copy .`) or with Blood `v0.0.25` + `clang` + `lld` on any Linux distro (optional `nix develop` also works):

```sh
vsection exec vsection-dev --cwd /work/Vsection -- sh -c '
  blood check &&
  blood lint &&
  blood build vsection.main --release --opt 3 -o target/vsection
'
VSECTION_BIN="$PWD/target/vsection" blood test --timeout 300 --show-output
```

## Checks & Invariants

- Zero `.c`, `.h`, `.py`, `.js`, or runtime helper scripts in the repository.
- Zero `std.Unsafe`; `pkg/conf`, `pkg/store`, and `pkg/state` MUST keep `caps: []` and zero `ffi`.
- Zero `nix build`, `nix flake`, or `run_nix_cmd` invocations in `pkg/` or `vsection/`.
- `pkg/linux_ns` MUST keep `c_sources: []` (glibc `extern service` only).
- Every `.blood` file declares `namespace <pkg>` on line 1; follow Blood `v0.0.25` syntax (`pub`/`priv`, `//`/`///` comments only, no `let mut`, `for ... else`).
- No wall-clock latency assertions in CI tests; assert exact functional outcomes and print timings as informational output.
- No `..` segments in Markdown links; use repo-root paths (e.g. `/docs/BENCHMARKS.md`).

## CLI Subcommands

`init | add | remove (rm) | search | outdated | update | lock | build | up | enter (login, shell) | exec | path | ls (status) | down (destroy) | run | diff | export | snapshot | reset | fork | stats | doctor | completions | mcp | cache (ls, prune, rm, clear) | --version | --help`
