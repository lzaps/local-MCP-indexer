# CLAUDE.md

This file provides guidance to Claude Code (claude.ai/code) when working with code in this repository.

## Project Overview

Local MCP Indexer is a self-hosted stack that indexes local files into vector embeddings and exposes them via an MCP-compatible HTTPS endpoint. It also provides a standalone search interface (CLI and web UI) that works without an MCP client.

**Key components:**
- `setup.sh` — One-time installation of all dependencies (Homebrew, Node.js, Docker, Ollama, tunnel, Qdrant container, config file)
- `index.sh` — Indexes configured workspace directories into Qdrant collections using `directory-indexer` (via npx) and Ollama `nomic-embed-text` embeddings
- `start.sh` — Starts Ollama, Qdrant, the MCP server (`directory-indexer serve`), and a tunnel (Cloudflare or ngrok), then prints the public endpoint
- `search.py` — Standalone Python search tool (CLI + web UI) that queries Qdrant directly; zero external dependencies (stdlib only)

## Architecture

```
Files → directory-indexer (npx) → Ollama nomic-embed-text → Qdrant (Docker, port 6333)
                                                                ↑               ↑
                                                        MCP server        search.py
                                                       (port 3100)     (CLI / web :5000)
                                                            ↑
                                                    Cloudflare/ngrok tunnel
```

- **Qdrant** runs as a Docker container (`qdrant`) with persistent volume `qdrant_storage`, bound to `127.0.0.1:6333`
- **Ollama** serves the `nomic-embed-text` embedding model locally on port 11434
- **MCP server** uses `npx directory-indexer@latest serve` — this is a third-party npm package, not local code
- **Config** lives at `~/.local-mcp-indexer/config.env`; logs at `~/.local-mcp-indexer/logs/`

## Common Commands

```bash
# First-time setup (interactive — asks for tunnel choice)
./setup.sh

# Index all configured workspaces
./index.sh

# Start MCP server + tunnel
./start.sh

# Search from CLI
python3 search.py "query"
python3 search.py "query" --collection workspace-one --limit 10

# Start web search UI
python3 search.py --ui              # http://localhost:5000
python3 search.py --ui --port 8080  # custom port
```

## Key Conventions

- Workspaces are configured as env vars in `config.env` (`WORKSPACE_ONE`, `WORKSPACE_TWO`, etc.) and must be mirrored in both `index.sh` and `start.sh` when adding new ones
- Collection names follow the pattern `workspace-one`, `workspace-two`, etc.
- `search.py` configuration is via environment variables: `QDRANT_ENDPOINT`, `OLLAMA_ENDPOINT`, `EMBED_MODEL`, `SEARCH_LIMIT`
- The MCP endpoint is protected by an `X-MCP-Secret` header
- All shell scripts use `set -e` (except `start.sh` which manages its own process lifecycle with trap/cleanup)
- `search.py` uses only Python stdlib (`urllib`, `http.server`, `json`, `argparse`) — no pip dependencies
