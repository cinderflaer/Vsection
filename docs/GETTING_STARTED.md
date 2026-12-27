# Getting Started

## Prerequisites (Zero Nix Required)

- **OS & Architecture:** Linux `x86_64-linux` or `aarch64-linux` with unprivileged user namespaces (`CLONE_NEWUSER`) and userns `overlayfs` support. Works on **Ubuntu, Debian, Fedora, Arch Linux, and NixOS** with **zero Nix installation required**.
- **Runtime tools:** `curl` (used by `pkg/store` to fetch Hydra channel metadata and `cache.nixos.org` narinfos/NARs). `xz` is optional and only needed if a legacy `.nar.xz` archive is encountered; `.nar.zst` archives are decompressed in-process via Pure Blood `std.compress.zstd`.
- **Build-from-source tools:** Blood `v0.0.25`, `clang` (18+), and `lld`.

> **Ubuntu 24.04+ AppArmor note:** Ubuntu restricts unprivileged user namespaces by default (`kernel.apparmor_restrict_unprivileged_userns=1`). Vsection detects this and reports an actionable message; either add an AppArmor profile permitting `userns` for `vsection` or run `sudo sysctl -w kernel.apparmor_restrict_unprivileged_userns=0`.

## Install from AUR (Arch Linux)

Install [`vsection-bin`](https://aur.archlinux.org/packages/vsection-bin) (prebuilt `x86_64` and `aarch64` release binaries, packaged in [`/packaging/aur/PKGBUILD`](/packaging/aur/PKGBUILD)):

```sh
yay -S vsection-bin
# or: paru -S vsection-bin
```

## Install Prebuilt Release Binary (`v0.0.4`)

Download a SHA-256-verified tarball for `x86_64-linux` or `aarch64-linux` from [GitHub Releases](https://github.com/cinderflaer/Vsection/releases):

```sh
ver=v0.0.4
arch=$(uname -m)   # x86_64 or aarch64
archive="vsection-${ver}-linux-${arch}.tar.gz"
base="https://github.com/cinderflaer/Vsection/releases/download/${ver}"

tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
curl -fsSL "${base}/${archive}" -o "${tmp}/${archive}"
curl -fsSL "${base}/SHA256SUMS.txt" -o "${tmp}/SHA256SUMS.txt"
(cd "$tmp" && grep "  ${archive}\$" SHA256SUMS.txt | sha256sum -c -)
tar -xzf "${tmp}/${archive}" -C "$tmp"
mkdir -p "$HOME/.local/bin"
install -m 755 "${tmp}/vsection" "$HOME/.local/bin/vsection"
vsection --version
```

## Build from Source

```sh
git clone https://github.com/cinderflaer/Vsection.git
cd Vsection

blood check &&
blood lint &&
blood build vsection.main --release --opt 3 -o target/vsection &&
VSECTION_BIN="$PWD/target/vsection" blood test --timeout 300 --show-output

mkdir -p "$HOME/.local/bin"
install -m 755 target/vsection "$HOME/.local/bin/vsection"
vsection --version
vsection doctor
```

Enable shell completions (`bash`, `zsh`, or `fish`):

```sh
# Bash
vsection completions bash > "$HOME/.local/share/bash-completion/completions/vsection"
# Zsh
vsection completions zsh > "${fpath[1]}/_vsection"
# Fish
vsection completions fish > "$HOME/.config/fish/completions/vsection.fish"
```

## Workflow 1: Zero-Config Throwaway App Testing

Run `vsection run` from any folder without a `system.conf` to test an unfamiliar repo, package, or binary and wipe 100% of it on exit:

```sh
# Clone a remote repo into disposable /work with Node.js + pnpm
vsection run --with node,pnpm --clone https://github.com/owner/repo -- sh -c 'pnpm install && pnpm test'

# Copy a local directory (Btrfs FICLONE CoW; original untouched) with networking disabled
vsection run --copy ./untrusted-app --no-net --with python -- python3 main.py

# Serve a local web app (shared host netns exposes localhost ports)
vsection run --with python -- python3 -m http.server 8080

# Launch a Wayland GUI app on Hyprland / Wayland desktops
vsection run --with mesa-demos --gui -- bash
```

To customize your global scratch defaults, place a TOML config at `~/.config/vsection/default.conf`.

## Workflow 2: App-List `system.conf` + `system.lock`

1. Initialize a zero-Nix `system.conf` (and auto-generate `system.lock` from Hydra + `cache.nixos.org`):
   ```sh
   # From a starter template (blood | rust | go | python | node)
   vsection init --template rust --name myproj

   # Or custom apps (friendly aliases, @version tags, or raw package names)
   vsection init --name myproj --apps git,ripgrep,fd,jq,node@22
   ```
2. Add, remove, search, or refresh apps at any time:
   ```sh
   vsection search python
   vsection add python@3.12
   vsection remove fd
   vsection update
   ```
3. Verify reproducible CI builds without network resolution:
   ```sh
   vsection build --frozen
   ```
4. Spawn a disposable session and capture its host-visible `work/` directory:
   ```sh
   WORK=$(vsection up --name myproj-dev --print-path)
   ```
5. Edit files on the host in `$WORK` (host MCP servers stay active), and execute commands inside the sandbox as `root`:
   ```sh
   vsection exec myproj-dev -- cargo test
   vsection enter myproj-dev
   ```
6. Destroy the session when done (kills all guest PIDs, wipes `work/` and `upper/`, keeps configured `[[cache]]` dirs):
   ```sh
   vsection down myproj-dev
   ```

## Workflow 3: Git Worktree Isolation (`--worktree`)

Develop on a dedicated git branch in an isolated worktree mounted at `/work` inside the sandbox:

```sh
vsection up --name feat-dev --worktree /path/to/repo --branch feat/my-change
vsection exec feat-dev -- cargo test
vsection down feat-dev
```

Vsection bind-mounts `<repo>/.git` so `git status`, `git diff`, and `git commit` work inside the guest while leaving your primary host checkout untouched.

## Workflow 4: Developing Vsection Inside Vsection

The repository ships its own zero-Nix [`/system.conf`](/system.conf) and [`/system.lock`](/system.lock) with `clang@21`, `lld@21`, `git`, `ripgrep`, `fd`, `jq`, and SHA-256-verified Blood `0.0.25` cached in a 30-day shared `blood` cache:

```sh
cd Vsection
vsection up --name vsection-dev --copy .
vsection exec vsection-dev --cwd /work/Vsection -- blood check
vsection exec vsection-dev --cwd /work/Vsection -- blood test pkg/conf pkg/store pkg/state
vsection down vsection-dev
```

## Installing the Antigravity Plugin

```sh
cp -r agy-plugin "$HOME/.gemini/config/plugins/vsection"
```

Once copied, Antigravity loads the `vsection` skill and `rules/AGENTS.md`, routing throwaway repo tests and `system.conf` projects into Vsection sessions while keeping host MCP servers active.

---

## Optional: NixOS & Home Manager Packaging

Nix is not required to run Vsection. For NixOS and Home Manager users who prefer declarative system-level installation, [`/flake.nix`](/flake.nix) also exposes `packages.default`, `apps.default`, `nixosModules.default`, and `homeManagerModules.default`:

```sh
nix build github:cinderflaer/Vsection#default
./result/bin/vsection --version
```

```nix
# NixOS module (programs.vsection)
modules = [
  vsection.nixosModules.default
  {
    programs.vsection = {
      enable = true;
      autoPrune = {
        enable = true;
        interval = "daily";
      };
    };
  }
];
```

```nix
# Home Manager module (programs.vsection)
programs.vsection = {
  enable = true;
  autoPrune = {
    enable = true;
    interval = "daily";
    randomizedDelaySec = "15m";
    persistent = true;
  };
};
```
