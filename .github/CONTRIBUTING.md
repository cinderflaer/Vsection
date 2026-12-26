# Contributing to Vsection

Vsection is a reproducible, rootless, disposable Linux FHS workspace runner written 100% in Pure Blood (`v0.0.24`).

## Development Setup

Vsection builds and runs on any Linux distribution with **zero Nix required** — you only need Blood `v0.0.24`, `clang`, and `lld`:

```sh
git clone https://github.com/cinderflaer/Vsection.git
cd vsection
```

Develop inside Vsection itself using [`/system.conf`](/system.conf):

```sh
vsection up --name vsection-dev --copy .
vsection enter vsection-dev
```

*(Optional for NixOS users: `nix develop` is also provided by [`/flake.nix`](/flake.nix).)*

## Verification Before Opening a PR

All changes must keep the repository 100% Pure Blood (`0` `.c`/`.h` files, `0` `std.Unsafe`, `caps: []` on `pkg/conf`, `pkg/store`, `pkg/state`, `c_sources: []` on `pkg/linux_ns`, and zero `nix build`/`nix flake` calls in `pkg/` or `vsection/`) and pass:

```sh
blood check
blood lint
blood build vsection.main --release --opt 3 -o target/vsection
VSECTION_BIN="$PWD/target/vsection" blood test
```

## License

You submit contributions under the MIT License (see [`/LICENSE`](/LICENSE)).
