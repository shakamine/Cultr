# ADR 0001 • One Shiny worker for the UI and MCP

Accepted for local M0 on December 11, 2026. The deployment checks are recorded in [the verification report](../verification.md).

A browser and Codex need the same durable operation service. Shiny can dispatch an app-relative HTTP request before rendering the UI. The M0 probe wraps the app object's HTTP handler and passes other trusted requests to Shiny. A browser session, second listener and additional application server are unnecessary. The hook is tested against pinned Shiny releases because it is part of the app object's implementation.

The transport implements the tools subset of MCP Streamable HTTP revision 2025-11-25 with JSON responses, a version-negotiating initialize handshake, no protocol sessions and HTTP 405 for the optional GET stream. The installed Codex client negotiated this revision. The server registers tools explicitly. The probe catalog is separate from the application catalog. No experimental R library is required. [MCP transport reference](https://modelcontextprotocol.io/specification/2025-11-25/basic/transports) · [Alternative development package](https://jameshwade.github.io/shinymcp/reference/mcp_endpoint.html)

The local probe connects to an unopened UI with a real Codex app-server thread, requests its discovered tools, previews a synthetic record, commits it twice, then checks SQLite, the Shiny page and a fresh worker. A direct app-server tool call uses Codex's MCP client without sending a prompt to a model. [Codex MCP configuration](https://developers.openai.com/codex/mcp/)

The server deployment uses a separate loopback Shiny Server listener and an SSH forward. The host's existing listener is bound to all interfaces and its upstream network policy is unknown. The Cultr listener can be operated as one user service. A separate same-host MCP adapter would be warranted if a deployment cannot pass ordinary POSTs to the app subpath.
