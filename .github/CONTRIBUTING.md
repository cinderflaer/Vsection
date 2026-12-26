# Contributing to Venesection

Venesection is a reproducible, rootless, disposable Linux FHS workspace runner written 100% in Pure Blood (`v0.0.23`).

## Development Setup

Venesection builds and runs on any Linux distribution with **zero Nix required** — you only need Blood `v0.0.23`, `clang`, and `lld`:

```sh
git clone https://github.com/cinderflaer/venesection.git
cd venesection
```

Develop inside Venesection itself using [`/system.conf`](/system.conf):

```sh
venesection up --name venesection-dev --copy .
venesection enter venesection-dev
```

*(Optional for NixOS users: `nix develop` is also provided by [`/flake.nix`](/flake.nix).)*

## Verification Before Opening a PR

All changes must keep the repository 100% Pure Blood (`0` `.c`/`.h` files, `0` `std.Unsafe`, `caps: []` on `pkg/conf`, `pkg/store`, `pkg/state`, `c_sources: []` on `pkg/linux_ns`, and zero `nix build`/`nix flake` calls in `pkg/` or `venesection/`) and pass:

```sh
blood check
blood lint
blood build venesection.main --release --opt 3 -o target/venesection
VENESECTION_BIN="$PWD/target/venesection" blood test
```

## License

You submit contributions under the MIT License (see [`/LICENSE`](/LICENSE)).
