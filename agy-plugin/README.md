# Venesection Antigravity Plugin

Integrates [Venesection](https://github.com/cinderflaer/venesection) — a pure-Blood (`0.0.23`) tool for spawning 100% reproducible, rootless, disposable Linux FHS workspaces — directly into Antigravity.

## What This Plugin Provides

- **Skill (`venesection`):** Full command reference, `system.conf` authoring guide, zero-config throwaway app-testing workflows (`--with`, `--clone`, `--copy`, `--no-net`, `--gui`), host-working-directory + guest-root patterns, and persistent cache TTL recipes.
- **Rule (`rules/AGENTS.md`):** Guides agents to reach for `venesection` whenever a project defines `system.conf` or when testing untrusted/throwaway repos and experiments.

## Prerequisites

- `venesection` binary on `$PATH` (installed at `~/.local/bin/venesection`, built from [https://github.com/cinderflaer/venesection](https://github.com/cinderflaer/venesection)).
- Linux (`x86_64-linux` / `aarch64-linux`) with unprivileged user namespaces, userns `overlayfs`, and `curl` (zero Nix required).
