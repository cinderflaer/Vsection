# Getting Started

## Prerequisites

- **OS & Architecture:** Linux `x86_64-linux` and `aarch64-linux` with unprivileged user namespaces (`CLONE_NEWUSER`) and userns `overlayfs` support. Native end-to-end runtime verification (`35/35`) was run on `x86_64-linux` across NixOS 26.05, Ubuntu 24.04.5 LTS, Debian 13 Trixie, Fedora 43 Cloud (SELinux Enforcing), and Arch Linux (`btrfs` and `ext4`); `aarch64-linux` ABI tables (`arch.blood`), `struct stat` decoding, `nixgen` (`ld-linux-aarch64.so.1`), and Nix flake derivation evaluation (`nix eval .#packages.aarch64-linux.default.drvPath`) are verified on `x86_64-linux`.
- **Nix:** NixOS or stock single-user/multi-user standalone Nix (Venesection passes `--extra-experimental-features "nix-command flakes"` automatically, so editing `nix.conf` is not required).
- **Blood `v0.0.23`:** Supplied automatically via [`/flake.nix`](/flake.nix) (`nix develop`) or [`/system.conf`](/system.conf), or installed with Clang 18+ and `lld` on non-NixOS distros.

> **Ubuntu 24.04+ AppArmor note:** Ubuntu restricts unprivileged user namespaces by default (`kernel.apparmor_restrict_unprivileged_userns=1`). Venesection detects this and reports an actionable message; either add an AppArmor profile permitting `userns` for `venesection` or run `sudo sysctl -w kernel.apparmor_restrict_unprivileged_userns=0`.

## Build & Install

### Nix Flake (`packages.default`)

Build and install directly from the flake (100% offline inside the Nix sandbox; reseals `std-store` for the sandbox compiler and resolves `pkg/toml` from the pinned Blood `v0.0.23` source):

```sh
nix build github:cinderflaer/venesection#default
./result/bin/venesection --version

# Or run directly
nix run github:cinderflaer/venesection -- --version
```

### NixOS Module (`nixosModules.default`)

```nix
# flake.nix
{
  inputs.venesection.url = "github:cinderflaer/venesection";
  # ...
  modules = [
    venesection.nixosModules.default
    {
      programs.venesection = {
        enable = true;
        autoPrune = {
          enable = true; # installs system-wide systemd user timer for `cache prune`
          interval = "daily";
        };
      };
    }
  ];
}
```

### Home Manager Module (`homeManagerModules.default`)

```nix
# home.nix (with venesection.homeManagerModules.default imported)
programs.venesection = {
  enable = true;
  defaultConfig = ''
    [sandbox]
    net = true
  '';
  autoPrune = {
    enable = true; # default true on Linux; runs `venesection cache prune`
    interval = "daily";
    randomizedDelaySec = "15m";
    persistent = true;
  };
  # Optional overrides exported via home.sessionVariables and systemd Environment=
  # environment.stateDir = "/path/to/state";
  # environment.cacheDir = "/path/to/cache";
};
```

### Build from Source (`nix develop`)

```sh
git clone https://github.com/cinderflaer/venesection.git
cd venesection

nix develop -c sh -c '
  blood check &&
  blood lint &&
  blood build venesection.main --release --opt 3 -o target/venesection &&
  VENESECTION_BIN="$PWD/target/venesection" blood test
'

mkdir -p "$HOME/.local/bin"
install -m 755 target/venesection "$HOME/.local/bin/venesection"
venesection --version
```

> **NixOS Blood binary integrity:** Never run `patchelf` or `strip` on the `blood` compiler binary — Blood verifies its `std-store` K2 manifest against `/proc/self/exe`. [`/flake.nix`](/flake.nix) keeps `blood` byte-identical with `dontFixup = true` and unpacks `std-store-0.0.23` into `${XDG_CACHE_HOME:-$HOME/.cache}/blood/std-store-0.0.23`.

## Workflow 1: Zero-Config Throwaway App Testing

Run `venesection run` from any folder without a `system.conf` to test an unfamiliar repo, package, or binary and wipe 100% of it on exit:

```sh
# Clone a remote repo into disposable /work with Node.js + pnpm
venesection run --with nodejs_22,pnpm --clone https://github.com/owner/repo -- sh -c 'pnpm install && pnpm test'

# Copy a local directory (Btrfs FICLONE CoW — original untouched) with networking disabled
venesection run --copy ./untrusted-app --no-net --with python3 -- python3 main.py

# Serve a local web app (shared host netns exposes localhost ports automatically)
venesection run --with python3 -- python3 -m http.server 8080

# Launch a Wayland GUI app on Hyprland / Wayland desktops
venesection run --with mesa-demos --gui -- bash
```

To customize your global scratch defaults, place a pinned TOML config at `~/.config/venesection/default.conf`.

## Workflow 2: Per-Project Reproducible `system.conf`

1. Initialize a pinned `system.conf` (reads `/etc/nixos/flake.lock` in `<1 ms` on NixOS, or resolves `github:NixOS/nixpkgs/nixos-unstable` and caches the pin for 24h in `<cache_dir>/host-nixpkgs-pin.json` on non-NixOS hosts):
   ```sh
   # From a starter template (blood | rust | go | python | node)
   venesection init --template rust --name myproj

   # Or custom packages
   venesection init --name myproj --packages git,ripgrep,fd,jq,cargo,rustc
   ```
2. Optional: add persistent `[[cache]]` blocks (e.g., `/root/.cargo` with `ttl = "14d"`, `scope = "shared"`) and `[setup].on_create` hooks — see [`/docs/SYSTEM_CONF.md`](/docs/SYSTEM_CONF.md).
3. Spawn a disposable session and capture its host-visible `work/` directory:
   ```sh
   WORK=$(venesection up --name myproj-dev --print-path)
   ```
4. Point your editor or host coding agent (Antigravity, Zed, Claude Code) at `$WORK` so all host MCP servers continue working natively, and run commands inside the sandbox as `root`:
   ```sh
   venesection exec myproj-dev -- cargo test
   venesection enter myproj-dev
   ```
5. Destroy the session when done (kills every guest PID atomically, wipes `work/` and `upper/` completely, keeps configured `[[cache]]` dirs):
   ```sh
   venesection down myproj-dev
   ```

## Workflow 3: Developing Venesection Inside Venesection

The repository ships its own pinned [`/system.conf`](/system.conf) with Clang 21, `lld`, `git`, `ripgrep`, `fd`, `jq`, and SHA-256-verified Blood `0.0.23` cached in a 30-day shared `blood` cache:

```sh
cd venesection
venesection up --name venesection-dev --copy .
venesection exec venesection-dev --cwd /work/venesection -- blood check
venesection exec venesection-dev --cwd /work/venesection -- blood test pkg/conf pkg/nixgen pkg/state
venesection down venesection-dev
```

## Installing the Antigravity Plugin

```sh
cp -r agy-plugin "$HOME/.gemini/config/plugins/venesection"
```

Once copied, Antigravity automatically loads the `venesection` skill and `rules/AGENTS.md`, routing throwaway repo tests and `system.conf` projects into Venesection sessions while keeping host MCP servers active.
