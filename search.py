#!/usr/bin/env python3
"""
Local semantic search over your indexed files.
Queries Ollama for embeddings and Qdrant for vector search.

Usage:
  python3 search.py "your query here"
  python3 search.py "your query here" --collection workspace-one
  python3 search.py "your query here" --limit 10
  python3 search.py --ui   (starts a local web UI on http://localhost:5050)
"""

import argparse
import json
import os
import sys
import urllib.request
import urllib.error

# ── Configuration (override via environment variables) ──────────────────────
QDRANT_ENDPOINT  = os.getenv("QDRANT_ENDPOINT",  "http://localhost:6333")
OLLAMA_ENDPOINT  = os.getenv("OLLAMA_ENDPOINT",   "http://localhost:11434")
EMBED_MODEL      = os.getenv("EMBED_MODEL",        "nomic-embed-text")
DEFAULT_LIMIT    = int(os.getenv("SEARCH_LIMIT",   "5"))
# ────────────────────────────────────────────────────────────────────────────


def http_post(url: str, payload: dict) -> dict:
    data = json.dumps(payload).encode()
    req  = urllib.request.Request(url, data=data, headers={"Content-Type": "application/json"})
    with urllib.request.urlopen(req) as resp:
        return json.loads(resp.read())


def get_embedding(text: str) -> list[float]:
    """Generate an embedding vector for the given text using Ollama."""
    try:
        result = http_post(f"{OLLAMA_ENDPOINT}/api/embeddings", {
            "model": EMBED_MODEL,
            "prompt": text
        })
        return result["embedding"]
    except urllib.error.URLError:
        print(f"✗ Cannot reach Ollama at {OLLAMA_ENDPOINT}. Is it running?", file=sys.stderr)
        sys.exit(1)


def list_collections() -> list[str]:
    """Return all collection names available in Qdrant."""
    try:
        req = urllib.request.Request(f"{QDRANT_ENDPOINT}/collections")
        with urllib.request.urlopen(req) as resp:
            data = json.loads(resp.read())
        return [c["name"] for c in data.get("result", {}).get("collections", [])]
    except urllib.error.URLError:
        print(f"✗ Cannot reach Qdrant at {QDRANT_ENDPOINT}. Is it running?", file=sys.stderr)
        sys.exit(1)


def search(query: str, collection: str, limit: int = DEFAULT_LIMIT) -> list[dict]:
    """Search a Qdrant collection and return the top results."""
    vector = get_embedding(query)
    result = http_post(
        f"{QDRANT_ENDPOINT}/collections/{collection}/points/search",
        {"vector": vector, "limit": limit, "with_payload": True}
    )
    return result.get("result", [])


def format_results(results: list[dict], collection: str, query: str) -> str:
    lines = [f"\n🔍  Query  : {query}",
             f"📁  Collection: {collection}",
             f"📊  Results : {len(results)}\n",
             "─" * 60]
    for i, hit in enumerate(results, 1):
        payload = hit.get("payload", {})
        score   = hit.get("score", 0)
        content = payload.get("content", payload.get("text", "")).strip()
        source  = payload.get("source", payload.get("filePath", payload.get("file", "unknown")))
        lines += [
            f"\n[{i}] Score: {score:.4f}",
            f"    File : {source}",
            f"    {content[:300]}{'...' if len(content) > 300 else ''}",
        ]
    lines.append("\n" + "─" * 60)
    return "\n".join(lines)


# ── CLI mode ─────────────────────────────────────────────────────────────────

def cli_search(query: str, collection: str | None, limit: int):
    collections = list_collections()
    if not collections:
        print("✗ No collections found. Run index.sh first.")
        sys.exit(1)

    targets = [collection] if collection else collections

    for col in targets:
        results = search(query, col, limit)
        if results:
            print(format_results(results, col, query))
        else:
            print(f"\n  No results found in collection: {col}")


# ── Web UI mode ───────────────────────────────────────────────────────────────

HTML_TEMPLATE = """<!DOCTYPE html>
<html lang="en">
<head>
  <meta charset="UTF-8">
  <meta name="viewport" content="width=device-width, initial-scale=1.0">
  <title>Local MCP Indexer — Search</title>
  <style>
    * { box-sizing: border-box; margin: 0; padding: 0; }
    body { font-family: -apple-system, BlinkMacSystemFont, "Segoe UI", sans-serif;
           background: #0f0f0f; color: #e0e0e0; min-height: 100vh; padding: 40px 20px; }
    h1   { font-size: 1.4rem; font-weight: 600; color: #fff; margin-bottom: 28px;
           letter-spacing: -0.3px; }
    .search-bar { display: flex; gap: 10px; margin-bottom: 16px; }
    input[type=text] { flex: 1; padding: 12px 16px; border-radius: 8px;
                       border: 1px solid #333; background: #1a1a1a; color: #fff;
                       font-size: 0.95rem; outline: none; }
    input[type=text]:focus { border-color: #555; }
    select { padding: 12px 14px; border-radius: 8px; border: 1px solid #333;
             background: #1a1a1a; color: #fff; font-size: 0.9rem; cursor: pointer; }
    button { padding: 12px 24px; border-radius: 8px; border: none;
             background: #2a2a2a; color: #fff; font-size: 0.9rem;
             cursor: pointer; transition: background 0.15s; }
    button:hover { background: #3a3a3a; }
    .options { display: flex; align-items: center; gap: 16px; margin-bottom: 28px;
               font-size: 0.85rem; color: #888; }
    .options label { display: flex; align-items: center; gap: 6px; }
    .options input[type=number] { width: 56px; padding: 6px 10px; border-radius: 6px;
                                   border: 1px solid #333; background: #1a1a1a;
                                   color: #fff; font-size: 0.85rem; }
    .result  { background: #1a1a1a; border: 1px solid #2a2a2a; border-radius: 10px;
               padding: 18px 20px; margin-bottom: 12px; }
    .result-header { display: flex; justify-content: space-between;
                     align-items: center; margin-bottom: 10px; }
    .score   { font-size: 0.78rem; color: #888;
               background: #252525; padding: 3px 10px; border-radius: 20px; }
    .source  { font-size: 0.8rem; color: #666; margin-bottom: 8px;
               word-break: break-all; }
    .content { font-size: 0.88rem; line-height: 1.6; color: #ccc;
               white-space: pre-wrap; }
    .collection-label { font-size: 0.75rem; font-weight: 600; color: #555;
                        text-transform: uppercase; letter-spacing: 0.5px;
                        margin: 24px 0 10px; }
    .empty   { color: #555; font-size: 0.9rem; padding: 20px 0; }
    #status  { font-size: 0.85rem; color: #666; margin-bottom: 16px; min-height: 20px; }
  </style>
</head>
<body>
  <h1>🔍 Local MCP Indexer — Search</h1>
  <div class="search-bar">
    <input type="text" id="query" placeholder="Search your indexed files..." autofocus
           onkeydown="if(event.key==='Enter') doSearch()">
    <select id="collection">
      <option value="">All collections</option>
      __COLLECTION_OPTIONS__
    </select>
    <button onclick="doSearch()">Search</button>
  </div>
  <div class="options">
    <label>Results <input type="number" id="limit" value="__DEFAULT_LIMIT__" min="1" max="50"></label>
  </div>
  <div id="status"></div>
  <div id="results"></div>

  <script>
    async function doSearch() {
      const query = document.getElementById('query').value.trim();
      if (!query) return;
      const collection = document.getElementById('collection').value;
      const limit = document.getElementById('limit').value;
      document.getElementById('status').textContent = 'Searching...';
      document.getElementById('results').innerHTML = '';
      try {
        const resp = await fetch('/search', {
          method: 'POST',
          headers: {'Content-Type': 'application/json'},
          body: JSON.stringify({query, collection, limit: parseInt(limit)})
        });
        const data = await resp.json();
        renderResults(data, query);
      } catch(e) {
        document.getElementById('status').textContent = 'Error: ' + e.message;
      }
    }

    function renderResults(data, query) {
      const container = document.getElementById('results');
      let total = 0;
      let html = '';
      for (const [col, hits] of Object.entries(data)) {
        html += `<div class="collection-label">📁 ${col}</div>`;
        if (!hits.length) {
          html += `<div class="empty">No results in this collection.</div>`;
        } else {
          total += hits.length;
          hits.forEach((h, i) => {
            const content = (h.payload.content || h.payload.text || '').trim();
            const source  = h.payload.source || h.payload.filePath || h.payload.file || 'unknown';
            html += `
              <div class="result">
                <div class="result-header">
                  <span style="font-size:0.85rem;color:#aaa">#${i+1}</span>
                  <span class="score">score ${h.score.toFixed(4)}</span>
                </div>
                <div class="source">📄 ${source}</div>
                <div class="content">${content.slice(0, 500)}${content.length > 500 ? '...' : ''}</div>
              </div>`;
          });
        }
      }
      document.getElementById('status').textContent =
        total ? `${total} result${total !== 1 ? 's' : ''} found` : 'No results found.';
      container.innerHTML = html;
    }
  </script>
</body>
</html>"""


def run_ui(port: int = 5050):
    """Start a minimal local web server for the search UI."""
    import http.server

    collections = list_collections()
    options = "\n".join(f'<option value="{c}">{c}</option>' for c in collections)
    html = HTML_TEMPLATE.replace("__COLLECTION_OPTIONS__", options) \
                        .replace("__DEFAULT_LIMIT__", str(DEFAULT_LIMIT))

    class Handler(http.server.BaseHTTPRequestHandler):
        def log_message(self, *args): pass  # suppress request logs

        def do_GET(self):
            self.send_response(200)
            self.send_header("Content-Type", "text/html; charset=utf-8")
            self.end_headers()
            self.wfile.write(html.encode())

        def do_POST(self):
            if self.path != "/search":
                self.send_response(404); self.end_headers(); return
            length  = int(self.headers.get("Content-Length", 0))
            body    = json.loads(self.rfile.read(length))
            query   = body.get("query", "")
            col     = body.get("collection", "")
            limit   = body.get("limit", DEFAULT_LIMIT)
            targets = [col] if col else collections
            output  = {}
            for c in targets:
                output[c] = search(query, c, limit)
            self.send_response(200)
            self.send_header("Content-Type", "application/json")
            self.end_headers()
            self.wfile.write(json.dumps(output).encode())

    print(f"🔍  Local MCP Indexer — Search UI")
    print(f"    http://localhost:{port}")
    print(f"    Collections: {', '.join(collections) or 'none'}")
    print(f"    Press Ctrl+C to stop\n")
    with http.server.HTTPServer(("localhost", port), Handler) as srv:
        srv.serve_forever()


# ── Entry point ───────────────────────────────────────────────────────────────

if __name__ == "__main__":
    parser = argparse.ArgumentParser(description="Local semantic search over indexed files.")
    parser.add_argument("query",       nargs="?",       help="Search query")
    parser.add_argument("--collection", "-c", default=None, help="Target collection (default: all)")
    parser.add_argument("--limit",      "-l", type=int, default=DEFAULT_LIMIT, help="Number of results")
    parser.add_argument("--ui",         action="store_true", help="Start local web UI")
    parser.add_argument("--port",       type=int, default=5050, help="Web UI port (default: 5050)")
    args = parser.parse_args()

    if args.ui:
        run_ui(args.port)
    elif args.query:
        cli_search(args.query, args.collection, args.limit)
    else:
        parser.print_help()
