# Getting Started

## Prerequisites (Zero Nix Required)

- **OS & Architecture:** Linux `x86_64-linux` or `aarch64-linux` with unprivileged user namespaces (`CLONE_NEWUSER`) and userns `overlayfs` support. Works on any Linux distribution — **Ubuntu, Debian, Fedora, Arch Linux, or NixOS** — with **zero Nix installation required**.
- **Runtime tools:** `curl` (used by `pkg/store` to fetch Hydra channel metadata and `cache.nixos.org` narinfos/NARs). `xz` is optional and only needed if a legacy `.nar.xz` archive is encountered; `.nar.zst` archives are decompressed in-process via Pure Blood `std.compress.zstd`.
- **Build-from-source tools:** Blood `v0.0.24`, `clang` (18+), and `lld`.

> **Ubuntu 24.04+ AppArmor note:** Ubuntu restricts unprivileged user namespaces by default (`kernel.apparmor_restrict_unprivileged_userns=1`). Venesection detects this and reports an actionable message; either add an AppArmor profile permitting `userns` for `venesection` or run `sudo sysctl -w kernel.apparmor_restrict_unprivileged_userns=0`.

## Install Prebuilt Release Binary (`v0.0.2`)

Download a SHA-256-verified tarball for `x86_64-linux` or `aarch64-linux` from [GitHub Releases](https://github.com/cinderflaer/venesection/releases):

```sh
ver=v0.0.2
arch=$(uname -m)   # x86_64 or aarch64
archive="venesection-${ver}-linux-${arch}.tar.gz"
base="https://github.com/cinderflaer/venesection/releases/download/${ver}"

tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
curl -fsSL "${base}/${archive}" -o "${tmp}/${archive}"
curl -fsSL "${base}/SHA256SUMS.txt" -o "${tmp}/SHA256SUMS.txt"
(cd "$tmp" && grep "  ${archive}\$" SHA256SUMS.txt | sha256sum -c -)
tar -xzf "${tmp}/${archive}" -C "$tmp"
mkdir -p "$HOME/.local/bin"
install -m 755 "${tmp}/venesection" "$HOME/.local/bin/venesection"
venesection --version
```

## Build from Source

```sh
git clone https://github.com/cinderflaer/venesection.git
cd venesection

blood check &&
blood lint &&
blood build venesection.main --release --opt 3 -o target/venesection &&
VENESECTION_BIN="$PWD/target/venesection" blood test --timeout 300 --show-output

mkdir -p "$HOME/.local/bin"
install -m 755 target/venesection "$HOME/.local/bin/venesection"
venesection --version
```

## Workflow 1: Zero-Config Throwaway App Testing

Run `venesection run` from any folder without a `system.conf` to test an unfamiliar repo, package, or binary and wipe 100% of it on exit:

```sh
# Clone a remote repo into disposable /work with Node.js + pnpm
venesection run --with node,pnpm --clone https://github.com/owner/repo -- sh -c 'pnpm install && pnpm test'

# Copy a local directory (Btrfs FICLONE CoW — original untouched) with networking disabled
venesection run --copy ./untrusted-app --no-net --with python -- python3 main.py

# Serve a local web app (shared host netns exposes localhost ports automatically)
venesection run --with python -- python3 -m http.server 8080

# Launch a Wayland GUI app on Hyprland / Wayland desktops
venesection run --with mesa-demos --gui -- bash
```

To customize your global scratch defaults, place a TOML config at `~/.config/venesection/default.conf`.

## Workflow 2: App-List `system.conf` + `system.lock`

1. Initialize a zero-Nix `system.conf` (and auto-generate `system.lock` from Hydra + `cache.nixos.org`):
   ```sh
   # From a starter template (blood | rust | go | python | node)
   venesection init --template rust --name myproj

   # Or custom apps (friendly aliases, @version tags, or raw package names)
   venesection init --name myproj --apps git,ripgrep,fd,jq,node@22
   ```
2. Add, remove, search, or refresh apps at any time:
   ```sh
   venesection search python
   venesection add python@3.12
   venesection remove fd
   venesection update
   ```
3. Verify reproducible CI builds without network resolution:
   ```sh
   venesection build --frozen
   ```
4. Spawn a disposable session and capture its host-visible `work/` directory:
   ```sh
   WORK=$(venesection up --name myproj-dev --print-path)
   ```
5. Edit files directly on the host in `$WORK` (all host MCP servers keep working natively), and execute commands inside the sandbox as `root`:
   ```sh
   venesection exec myproj-dev -- cargo test
   venesection enter myproj-dev
   ```
6. Destroy the session when done (kills every guest PID atomically, wipes `work/` and `upper/` completely, keeps configured `[[cache]]` dirs):
   ```sh
   venesection down myproj-dev
   ```

## Workflow 3: Git Worktree Isolation (`--worktree`)

Develop on a dedicated git branch in an isolated worktree mounted directly at `/work` inside the sandbox:

```sh
venesection up --name feat-dev --worktree /path/to/repo --branch feat/my-change
venesection exec feat-dev -- cargo test
venesection down feat-dev
```

Venesection bind-mounts `<repo>/.git` so `git status`, `git diff`, and `git commit` work inside the guest while leaving your primary host checkout untouched.

## Workflow 4: Developing Venesection Inside Venesection

The repository ships its own zero-Nix [`/system.conf`](/system.conf) and [`/system.lock`](/system.lock) with `clang@21`, `lld@21`, `git`, `ripgrep`, `fd`, `jq`, and SHA-256-verified Blood `0.0.24` cached in a 30-day shared `blood` cache:

```sh
cd venesection
venesection up --name venesection-dev --copy .
venesection exec venesection-dev --cwd /work/venesection -- blood check
venesection exec venesection-dev --cwd /work/venesection -- blood test pkg/conf pkg/store pkg/state
venesection down venesection-dev
```

## Installing the Antigravity Plugin

```sh
cp -r agy-plugin "$HOME/.gemini/config/plugins/venesection"
```

Once copied, Antigravity automatically loads the `venesection` skill and `rules/AGENTS.md`, routing throwaway repo tests and `system.conf` projects into Venesection sessions while keeping host MCP servers active.

---

## Optional: NixOS & Home Manager Packaging

Nix is **never** required to run Venesection. For NixOS and Home Manager users who prefer declarative system-level installation, [`/flake.nix`](/flake.nix) also exposes `packages.default`, `apps.default`, `nixosModules.default`, and `homeManagerModules.default`:

```sh
nix build github:cinderflaer/venesection#default
./result/bin/venesection --version
```

```nix
# NixOS module (programs.venesection)
modules = [
  venesection.nixosModules.default
  {
    programs.venesection = {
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
# Home Manager module (programs.venesection)
programs.venesection = {
  enable = true;
  autoPrune = {
    enable = true;
    interval = "daily";
    randomizedDelaySec = "15m";
    persistent = true;
  };
};
```
