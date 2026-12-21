# SSH MCP Docker

Versioned Docker images built from stable releases of [tufantunc/ssh-mcp](https://github.com/tufantunc/ssh-mcp), starting at v2.34.0.

- An hourly GitHub Actions workflow checks all stable releases, not just the newest one, and builds missing versions.
- Builds run on the Fergnet organization’s shared Linux x64 self-hosted runner.
- Images are tested for the expected version, non-root UID, HTTP health and unauthenticated bearer-token rejection before publishing.
- Images: `ghcr.io/fergnet-ca/ssh-mcp-docker:2.34.0` (example) and `ghcr.io/fergnet-ca/ssh-mcp-docker:latest`.
- Use **Actions → Build SSH MCP images → Run workflow** to trigger a check manually.

Deploy a reviewed version tag through Portainer. This workflow never deploys or restarts the live SSH MCP. The live container's existing bind mounts for host profiles, keys, bearer token and audit logs remain unchanged.

Keep the repository private and the organization runner restricted to private, trusted repositories. Never commit SSH keys, tokens, host configurations or runner credentials. Do not enable public pull request jobs on the local runner. The published package is private by default; configure an authorized registry credential in Portainer if necessary. Exclude the live MCP service from unattended image deployment.
