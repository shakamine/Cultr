# Security

## Report a vulnerability

On the [security advisories page](https://github.com/shakamine/Cultr/security/advisories), select **Report a vulnerability** if available. If you don't see that option, open an issue asking only how to reach the maintainer privately. Keep vulnerability details out of public issues and pull requests.

Include the Cultr version or commit, how you run it, what happened and the expected behavior. Use fictional records to describe how to reproduce the issue. Omit credentials, real lab data, private addresses, database files and chat logs.

## Access to a logbook

Cultr is designed for a single computer or a trusted private network. It has no built-in login. The operator name identifies entries and grants no permissions.

- The [R launcher](docs/reference/setup.md#starting-r-directly) listens on loopback by default. The [Docker example](docs/reference/container.md#local-start) publishes the container port on the host's loopback address. If you share an instance, restrict access to trusted users and devices at the hosting or network layer.
- Shiny and [MCP](docs/reference/mcp.md) share a port. Both can change records. A tool allowlist in one client applies only to that client. Backup and restore controls are available in Shiny.
- [Ask Cultr](docs/reference/openai-compatible-api.md) is optional and read-only. The selected model and its fallback can receive questions and records. Mark any route that can send data off site as external, including a local gateway that forwards requests.
- Keep databases, backups, credentials and optional server logs outside public directories and version control. Use fictional data when sharing an example.
