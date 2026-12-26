# Security Policy

## Reporting a Vulnerability

Report suspected security vulnerabilities privately via GitHub Security Advisories:

https://github.com/cinderflaer/venesection/security/advisories/new

Please do not open public issues for security bugs (such as read-only mount bypasses, symlink-traversal bugs during teardown wipe, PID-reuse signaling bugs, NAR / narinfo signature or path-traversal bugs, or host environment leakage).

Include:

- A minimal reproduction case or `system.conf`.
- The `venesection --version` output or commit SHA, plus kernel version (`uname -r`).
- Expected vs. actual behavior.
