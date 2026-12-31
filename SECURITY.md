# Security Policy

## Core Security Commitments
- **Zero Telemetry:** McFiles collects zero usage metrics, file names, or device serials.
- **No Kernel Extensions:** McFiles never asks users to lower Apple Silicon boot security or disable SIP.
- **Keychain Only:** Passwords, SSH keys, and Companion TLS tokens are stored solely in the Apple Keychain.
- **Read-Only Diagnostics:** Drive Doctor opens disks strictly read-only (`O_RDONLY`) unless the user explicitly approves a guided repair or format operation.
- **Safe Process Execution:** External OS commands (`diskutil`, `fsck_exfat -n`) use strict argument arrays—never shell string interpolation.

## Reporting a Vulnerability
Please report security vulnerabilities (path traversal, symlink escape, command injection, Companion TLS bypass, data-loss bug) via **GitHub Private Vulnerability Reporting** once the repository is public — **do not open a public issue with exploit details**.
