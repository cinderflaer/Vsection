# Roadmap

What is still missing:

- [ ] `venesection diff` / `venesection export` — inspect changes in `work/` or `upper/` and copy files out safely without following guest symlinks
- [ ] Parallel directory wipe and CoW copy (`std.sys.Threads`) for 10k+ file trees (`node_modules`, Rust `target/`)
- [ ] Rootless cgroups v2 resource limits (`[limits]` in `system.conf`: `memory_max`, `pids_max`, `cpu_quota`)
- [ ] Non-root `--user` execution option for tools that refuse UID 0 (Chromium, Playwright, `makepkg`)
- [ ] Per-cache `max_size` quotas with LRU eviction and byte disk-usage reporting in `ls` / `cache ls`
- [ ] Starter `system.conf` templates (`init --template blood|rust|go|python|node`)
- [ ] Instant Btrfs CoW session snapshots and rollback (`venesection snapshot` / `reset`)
- [ ] Outbound network allowlist / proxy mode (`network = "host" | "none" | "allowlist"`)
- [ ] NixOS & Home Manager flake outputs (`packages.default`, `homeManagerModules.default`, periodic `cache prune` timer)
- [ ] `aarch64-linux` support (syscall numbers, `struct stat` layout, `ld-linux-aarch64.so.1`, Nix system)
- [ ] Optional heavier backends (`mode = "nspawn"` and `mode = "vm"` KVM microVM + `virtiofs`)
- [ ] Native Pure-Blood MCP server mode (`venesection mcp`)
- [ ] GitHub Actions CI matrix (unit tests, adversarial FFI/isolation probes, flake checks)
