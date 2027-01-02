# Vsection Antigravity Plugin

Integrates [Vsection](https://github.com/cinderflaer/Vsection), a pure-Blood (`0.0.30`) tool for spawning reproducible, rootless, disposable Linux FHS workspaces, into Antigravity.

## What This Plugin Provides

- **MCP Server (`mcp_config.json`):** Auto-registers the native Pure-Blood `vsection mcp` stdio server (**20 tools**: `vsection_up`, `vsection_exec`, `vsection_run`, `vsection_down`, `vsection_ls`, `vsection_path`, `vsection_diff`, `vsection_export`, `vsection_snapshot`, `vsection_reset`, `vsection_fork`, `vsection_stats`, `vsection_doctor`, `vsection_outdated`, `vsection_cache_ls`, `vsection_cache_prune`, `vsection_add`, `vsection_remove`, `vsection_search`, `vsection_update`).
- **Skill (`vsection`):** Full command reference, zero-Nix `system.conf` app-list guide, `--worktree` git isolation, zero-config throwaway app-testing workflows (`--with`, `--clone`, `--copy`, `--no-net`, `--gui`), host-working-directory + guest-root patterns, and persistent cache TTL recipes.
- **Rule (`rules/AGENTS.md`):** Guides agents to reach for `vsection` whenever a project defines `system.conf` or when testing untrusted/throwaway repos and experiments.

## Prerequisites

- `vsection` binary on `$PATH` (installed at `~/.local/bin/vsection`, built from [https://github.com/cinderflaer/Vsection](https://github.com/cinderflaer/Vsection)).
- Linux (`x86_64-linux` / `aarch64-linux`) with unprivileged user namespaces, userns `overlayfs`, and `curl` (zero Nix required).
