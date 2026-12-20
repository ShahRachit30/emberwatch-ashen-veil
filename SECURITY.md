# Security Policy

## Supported Versions

Security fixes apply to the latest commit on `main` targeting **Godot 4.8**.

| Version / Branch | Supported |
| --- | --- |
| `main` (Godot 4.8) | Yes |
| Older snapshots | No |

## Reporting a Vulnerability

Please **do not** open a public GitHub issue for security vulnerabilities (such as dedicated-server DoS, RPC validation bypasses, path traversal in character storage, token-authentication bypasses, or remote crash bugs).

Instead, report vulnerabilities privately:
1. Open a **GitHub Security Advisory** via the repository's **Security -> Advisories -> New draft security advisory** page (`https://github.com/ShahRachit30/emberwatch-ashen-veil/security/advisories/new`).
2. Include:
   - Affected file(s), RPC handler(s), or deployment component
   - Minimal reproduction steps or malformed payload (for headless tests if applicable)
   - Impact assessment (server crash, state corruption, privilege escalation, secret exposure)

We aim to acknowledge reports within **72 hours** and provide a status update or fix timeline within **7 days**.

## Secrets & Repository Hygiene

- No private keys, release keystores, passwords, or `.env` files are stored in this repository.
- Automated CI uses ephemeral debug keystores generated at runtime and never persists signing credentials.
- Game telemetry is disabled unless explicitly toggled by the player/operator for local debugging.
