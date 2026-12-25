# SSH MCP Docker

Versioned Docker images of [tufantunc/ssh-mcp](https://github.com/tufantunc/ssh-mcp) (MIT) — a security-first Model Context Protocol server that gives MCP clients policy-gated, audited SSH access to remote hosts — built automatically from upstream stable releases starting at **v2.34.0**.

This repository contains only the build/release automation and examples. The server itself, its tools, configuration format and security model are upstream's; see the [upstream README](https://github.com/tufantunc/ssh-mcp#readme) and [SECURITY.md](https://github.com/tufantunc/ssh-mcp/blob/main/SECURITY.md) for the full details.

- An hourly GitHub Actions workflow (plus manual dispatch) checks **all** upstream stable releases and builds any version not yet published, on GitHub-hosted `ubuntu-latest` runners.
- Every image is built from the exact upstream release tag using the upstream `Dockerfile`, and labelled with OCI `source`, `revision`, `version` and `url` provenance.
- Before publishing, each image is smoke-tested in an isolated container: non-root UID 65532 check, package version check, HTTP transport `GET /health` (200) and bearer-token rejection on `GET /status` (401 without a token).
- The workflow never deploys or restarts anything: it only publishes images. Roll out a reviewed version tag with your own orchestrator.

## Images and tags

| Tag | Meaning |
| --- | --- |
| `ghcr.io/clsferguson/ssh-mcp-docker:<version>` (e.g. `2.35.0`) | Immutable build of one upstream release. **Pin these.** |
| `ghcr.io/clsferguson/ssh-mcp-docker:latest` | Tracks the newest stable release; re-published by the workflow when a newer one appears. Convenient, but mutable. |

The GHCR package is currently private — configure a registry credential for pulls until visibility is changed deliberately.

## Trust boundary

Read this before exposing the server to anything.

- **What it can do:** every tool call runs against SSH targets declared in the server's `config.toml` — nothing else is reachable. Upstream exposes 16 tools: session open/close/read, allowlisted read-only commands, arbitrary commands, sudo, SFTP transfers, signalling and config reload.
- **Privilege is policy, not default:** upstream classifies commands (read-only / safe / destructive / privileged), authorizes them against a role × host-group matrix, and gates destructive and sudo work behind approval modes (`auto`, `ask-destructive`, `ask-all`, `deny`, `client-tool`). What the server may do is exactly what your config and policies allow.
- **Never expose it unauthenticated.** The HTTP transport requires `--bearerToken` on every route except `GET /health`. Bind to loopback and terminate TLS at your reverse proxy; optionally set `--rateLimit` and keep the default `--authFailureLimit` (10 failed attempts per client per minute) on.
- **Least-privilege SSH accounts.** Point profiles at non-root users; sudo is a separate, approval-gated capability (`privileged-command`), not blanket root. Upstream's own guidance: never point a profile at a root account, and never set `auto` approval on a production profile.
- **Host keys:** trust-on-first-use is kept in memory for the life of the process and does not survive a restart. Pin `trustedHostKey` (SHA256 fingerprint) in a profile for verification that does.
- **Credentials never travel as CLI arguments:** resolve via SSH agent → keychain → environment variables → key files (upstream order). Pass `SSH_MCP_PASSWORD`, `SSH_AUTH_SOCK`, etc. as container environment.

## Transports (verified against upstream)

| Transport | How it works | Notes |
| --- | --- | --- |
| `stdio` (default) | The container is the MCP process; no listening port, no network exposure. | Best for local clients that can launch Docker. |
| `http` | `--transport=http --httpHost --httpPort --bearerToken`; serves MCP Streamable HTTP at `POST /`, plus `GET /status` (bearer-protected) and `GET /health`. | For remote clients behind a TLS-terminating proxy. |

`GET /health` returns `{"healthy": true, "configured": <bool>}` and stays 200 either way — `configured: false` means no profile config loaded, which is the signature of a config bind mount that silently failed. Treat it as a real health signal, not just liveness.

## Running the image

The image runs as non-root UID 65532 on `node:22-slim`. It reads its config from `/home/appuser/.config/ssh-mcp/config.toml`; when you bind-mount a config **directory** over that path it replaces the image's, so the host directory must be mode `0700` or the server refuses to start.

stdio example (all values fictional):

```bash
docker run -i --rm \
  -v ./config.toml:/home/appuser/.config/ssh-mcp/config.toml:ro \
  -e SSH_MCP_PASSWORD=*** \
  ghcr.io/clsferguson/ssh-mcp-docker:2.35.0
```

HTTP example, exposed only to your reverse proxy (all values fictional):

```bash
docker run -d --rm -p 127.0.0.1:3000:3000 \
  -v ./config.toml:/home/appuser/.config/ssh-mcp/config.toml:ro \
  -e SSH_MCP_PASSWORD=*** \
  ghcr.io/clsferguson/ssh-mcp-docker:2.35.0 \
  --transport=http --httpHost=0.0.0.0 --httpPort=3000 \
  --bearerToken=replace-with-a-long-random-token
```

A generic Docker Compose deployment lives in [`docker-compose.example.yml`](docker-compose.example.yml), with [`config.example.toml`](config.example.toml) (fictional profiles) and [`.env.example`](.env.example). Copy the examples, fill in real hosts/credentials locally, and keep the filled-in files out of git (see `.gitignore`).

## Build automation

- **Schedule:** hourly check of upstream releases (`17 * * * *`), GitHub-hosted `ubuntu-latest`, no self-hosted fallback.
- **Manual:** *Actions → Build SSH MCP images → Run workflow*. The optional `publish` input (default `true`) lets you run a test build that compiles and smoke-tests the newest release **without pushing** anything or touching `:latest`.
- **Scope:** the workflow uses a single `GITHUB_TOKEN` with `contents: read` and `packages: write`, and refuses to run outside `clsferguson/ssh-mcp-docker` on `main` (dispatch may target any branch for testing). The only third-party action is `actions/checkout`, pinned to a full commit SHA.
- Upstream detection skips drafts and pre-releases, enforces a `vX.Y.Z` tag shape, and verifies each clone's `package.json` version matches its tag before building.

## License

- This repository's automation scripts and workflow: MIT — see [`LICENSE`](LICENSE).
- Upstream `ssh-mcp`: MIT, © tufantunc. Images are built from upstream source with the upstream `Dockerfile`, so upstream's license and provenance apply to the shipped server; the OCI labels record the exact source revision.