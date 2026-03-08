#!/bin/bash
# =============================================================
# LOCAL MCP INDEXER — START
# Starts Ollama, Qdrant, MCP server and tunnel (Cloudflare or ngrok)
# =============================================================

GREEN='\033[0;32m'
YELLOW='\033[1;33m'
RED='\033[0;31m'
CYAN='\033[0;36m'
NC='\033[0m'

CONFIG_FILE="$HOME/.local-mcp-indexer/config.env"
LOG_DIR="$HOME/.local-mcp-indexer/logs"
PID_FILE="$HOME/.local-mcp-indexer/pids"

mkdir -p "$LOG_DIR"

if [ ! -f "$CONFIG_FILE" ]; then
  echo -e "${RED}✗ Config not found. Run setup.sh first.${NC}"
  exit 1
fi

source "$CONFIG_FILE"

# Validate base config
if [ "$MCP_SECRET" = "CHANGE_THIS_SECRET" ]; then
  echo -e "${RED}✗ Please set MCP_SECRET in $CONFIG_FILE${NC}"
  exit 1
fi

# Validate tunnel config
TUNNEL_TYPE="${TUNNEL_TYPE:-cloudflare}"
if [ "$TUNNEL_TYPE" = "ngrok" ] && [ "$NGROK_AUTH_TOKEN" = "INSERT_YOUR_TOKEN_HERE" ]; then
  echo -e "${RED}✗ Please set NGROK_AUTH_TOKEN in $CONFIG_FILE${NC}"
  exit 1
fi

echo -e "${GREEN}=== Local MCP Indexer — Starting ===${NC}"
echo -e "Tunnel: ${CYAN}$TUNNEL_TYPE${NC}\n"

# --- Cleanup on exit ---
cleanup() {
  echo -e "\n${YELLOW}Stopping services...${NC}"
  if [ -f "$PID_FILE" ]; then
    while read pid; do
      kill "$pid" 2>/dev/null || true
    done < "$PID_FILE"
    rm "$PID_FILE"
  fi
  echo -e "${GREEN}✓ All services stopped${NC}"
  exit 0
}
trap cleanup SIGINT SIGTERM

> "$PID_FILE"

# --- 1. Ollama ---
if ! pgrep -x "ollama" > /dev/null; then
  echo -e "${YELLOW}Starting Ollama...${NC}"
  ollama serve >> "$LOG_DIR/ollama.log" 2>&1 &
  echo $! >> "$PID_FILE"
  sleep 3
fi
echo -e "${GREEN}✓ Ollama running${NC}"

# --- 2. Qdrant ---
if ! docker ps --filter "name=qdrant" --filter "status=running" | grep -q qdrant; then
  echo -e "${YELLOW}Starting Qdrant...${NC}"
  docker start qdrant >> "$LOG_DIR/qdrant.log" 2>&1
  sleep 2
fi
echo -e "${GREEN}✓ Qdrant running${NC}"

# --- 3. MCP Server ---
echo -e "${YELLOW}Starting MCP server on port $MCP_PORT...${NC}"

WORKSPACE_ENVS=""
[ -n "$WORKSPACE_ONE" ]   && WORKSPACE_ENVS="$WORKSPACE_ENVS WORKSPACE_ONE=$WORKSPACE_ONE"
[ -n "$WORKSPACE_TWO" ]   && WORKSPACE_ENVS="$WORKSPACE_ENVS WORKSPACE_TWO=$WORKSPACE_TWO"
[ -n "$WORKSPACE_THREE" ] && WORKSPACE_ENVS="$WORKSPACE_ENVS WORKSPACE_THREE=$WORKSPACE_THREE"

env $WORKSPACE_ENVS \
  QDRANT_ENDPOINT="$QDRANT_ENDPOINT" \
  OLLAMA_ENDPOINT="$OLLAMA_ENDPOINT" \
  MCP_SECRET="$MCP_SECRET" \
  npx directory-indexer@latest serve \
    --port "$MCP_PORT" \
    >> "$LOG_DIR/mcp-server.log" 2>&1 &

MCP_PID=$!
echo $MCP_PID >> "$PID_FILE"
sleep 3

if ! kill -0 $MCP_PID 2>/dev/null; then
  echo -e "${RED}✗ MCP server failed to start. Check: $LOG_DIR/mcp-server.log${NC}"
  exit 1
fi
echo -e "${GREEN}✓ MCP server listening on http://localhost:$MCP_PORT${NC}"

# --- 4. Tunnel ---
PUBLIC_URL=""

if [ "$TUNNEL_TYPE" = "cloudflare" ]; then
  echo -e "${YELLOW}Starting Cloudflare Tunnel...${NC}"

  if [ -n "$CLOUDFLARE_TUNNEL_NAME" ] && [ -n "$CLOUDFLARE_HOSTNAME" ]; then
    # Option B: permanent tunnel with custom domain
    cloudflared tunnel run \
      --url "http://localhost:$MCP_PORT" \
      "$CLOUDFLARE_TUNNEL_NAME" \
      >> "$LOG_DIR/cloudflare.log" 2>&1 &
    echo $! >> "$PID_FILE"
    sleep 4
    PUBLIC_URL="https://$CLOUDFLARE_HOSTNAME"
  else
    # Option A: trycloudflare.com (no account required)
    cloudflared tunnel --url "http://localhost:$MCP_PORT" \
      >> "$LOG_DIR/cloudflare.log" 2>&1 &
    echo $! >> "$PID_FILE"
    sleep 5
    PUBLIC_URL=$(grep -o 'https://[a-zA-Z0-9\-]*\.trycloudflare\.com' "$LOG_DIR/cloudflare.log" 2>/dev/null | head -1)
  fi

else
  # ngrok
  echo -e "${YELLOW}Starting ngrok tunnel...${NC}"
  ngrok config add-authtoken "$NGROK_AUTH_TOKEN" > /dev/null 2>&1
  ngrok http "$MCP_PORT" \
    --log "$LOG_DIR/ngrok.log" \
    --log-format json \
    > /dev/null 2>&1 &
  echo $! >> "$PID_FILE"
  sleep 4
  PUBLIC_URL=$(curl -s http://localhost:4040/api/tunnels 2>/dev/null \
    | python3 -c "import sys,json; t=json.load(sys.stdin).get('tunnels',[]); print(t[0]['public_url'] if t else '')" 2>/dev/null)
fi

# --- 5. Print endpoint ---
if [ -z "$PUBLIC_URL" ]; then
  echo -e "${RED}✗ Could not retrieve tunnel URL.${NC}"
  if [ "$TUNNEL_TYPE" = "cloudflare" ]; then
    echo -e "${YELLOW}  Check: $LOG_DIR/cloudflare.log${NC}"
  else
    echo -e "${YELLOW}  Check: $LOG_DIR/ngrok.log or visit http://localhost:4040${NC}"
  fi
else
  echo -e "${GREEN}✓ Tunnel active!${NC}\n"
  URL_DISPLAY="${PUBLIC_URL}/mcp"
  PAD=$((54 - ${#URL_DISPLAY}))
  [ $PAD -lt 0 ] && PAD=0
  echo -e "${CYAN}╔══════════════════════════════════════════════════════╗${NC}"
  echo -e "${CYAN}║  MCP Endpoint:                                      ║${NC}"
  echo -e "${CYAN}║  ${YELLOW}${URL_DISPLAY}${CYAN}$(printf '%*s' $PAD '')║${NC}"
  echo -e "${CYAN}╚══════════════════════════════════════════════════════╝${NC}"
  echo -e "\n  Secret header to add in your MCP client:"
  echo -e "  ${YELLOW}X-MCP-Secret: $MCP_SECRET${NC}\n"
  echo "$PUBLIC_URL" > "$HOME/.local-mcp-indexer/last-url.txt"
fi

echo -e "${YELLOW}Logs available in: $LOG_DIR/${NC}"
echo -e "${YELLOW}Press Ctrl+C to stop all services${NC}\n"

wait
