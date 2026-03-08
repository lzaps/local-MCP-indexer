# Local MCP Indexer

Local stack to index files on your machine and expose them to any MCP-compatible client via HTTPS.
Includes a standalone search script that works independently — no MCP client required.

## Architecture

```
Your files
    ↓
directory-indexer (chunking + embedding)
    ↓
Ollama nomic-embed-text (vectors)
    ↓
Qdrant (local vector DB)
    ↑                    ↑
MCP server           search.py
(port 3100)      (CLI or web UI)
    ↑
Cloudflare Tunnel or ngrok (public HTTPS)
    ↑
Any MCP client
```

## Initial setup

```bash
chmod +x setup.sh index.sh start.sh
./setup.sh
```

During setup you will be asked which tunnel to use:

| | Cloudflare Tunnel | ngrok |
|---|---|---|
| Cost | Free | Free (unstable URL) / $8/mo (fixed URL) |
| Stable URL | ✅ trycloudflare.com | ⚠️ Changes on every restart |
| Permanent URL | ✅ With custom domain | ✅ Paid plan |
| Account required | ❌ No (trycloudflare.com) | ✅ Yes |
| Best for | Continuous use | Quick tests |

Then edit `~/.local-mcp-indexer/config.env` with your paths and credentials.

## Indexing

```bash
./index.sh
```

Re-run whenever you add or update files in your watched folders.

## Option A — Local search (no MCP client needed)

Search directly from the terminal or a local web UI. No tunnel, no MCP client required —
just Ollama and Qdrant running locally.

### CLI

```bash
# Search across all collections
python3 search.py "your query here"

# Search a specific collection
python3 search.py "your query here" --collection workspace-one

# Control number of results
python3 search.py "your query here" --limit 10
```

### Web UI

```bash
python3 search.py --ui
# Open http://localhost:5000
```

The web UI lets you pick the collection, set the number of results and browse matches
with score and source file — no dependencies beyond the Python standard library.

## Option B — MCP server (for MCP-compatible clients)

```bash
./start.sh
```

The script prints the public MCP endpoint, e.g.:
```
https://abc123.trycloudflare.com/mcp
```

Add the server in your MCP client with:
- **URL**: `https://abc123.trycloudflare.com/mcp`
- **Header**: `X-MCP-Secret: <your secret>`

Both options share the same Qdrant index — you can use them simultaneously.

## Cloudflare Tunnel options

**Option A — trycloudflare.com** (default, no account needed)
Leave `CLOUDFLARE_TUNNEL_NAME` and `CLOUDFLARE_HOSTNAME` empty in config.
URL is stable for the whole session, changes only on restart.

**Option B — custom domain** (permanent URL, never changes)
1. Register or transfer your domain to Cloudflare
2. `cloudflared tunnel create local-mcp-indexer`
3. In config: set `CLOUDFLARE_TUNNEL_NAME=local-mcp-indexer` and `CLOUDFLARE_HOSTNAME=mcp.yourdomain.com`

## Adding workspaces

Add `WORKSPACE_NAME="/path/to/folder"` in config, then add the corresponding line
in `index.sh` and `start.sh`.

## Logs

- Logs: `~/.local-mcp-indexer/logs/`
- Last tunnel URL: `~/.local-mcp-indexer/last-url.txt`
