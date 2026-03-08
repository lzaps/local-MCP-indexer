#!/bin/bash
# =============================================================
# LOCAL MCP INDEXER — INDEXING
# Run the first time and whenever you add or update files
# =============================================================

set -e

GREEN='\033[0;32m'
YELLOW='\033[1;33m'
RED='\033[0;31m'
NC='\033[0m'

CONFIG_FILE="$HOME/.local-mcp-indexer/config.env"

if [ ! -f "$CONFIG_FILE" ]; then
  echo -e "${RED}✗ Config not found. Run setup.sh first.${NC}"
  exit 1
fi

source "$CONFIG_FILE"

if [ "$MCP_SECRET" = "CHANGE_THIS_SECRET" ]; then
  echo -e "${RED}✗ Please configure $CONFIG_FILE before running this script.${NC}"
  exit 1
fi

echo -e "${GREEN}=== Local MCP Indexer — Indexing ===${NC}\n"

# --- Check Ollama ---
if ! pgrep -x "ollama" > /dev/null; then
  echo -e "${YELLOW}Starting Ollama...${NC}"
  ollama serve &>/dev/null &
  sleep 3
fi
echo -e "${GREEN}✓ Ollama running${NC}"

# --- Check Qdrant ---
if ! docker ps --filter "name=qdrant" --filter "status=running" | grep -q qdrant; then
  echo -e "${YELLOW}Starting Qdrant...${NC}"
  docker start qdrant
  sleep 2
fi
echo -e "${GREEN}✓ Qdrant running${NC}"

# --- Index each workspace ---
echo -e "\n${YELLOW}Starting workspace indexing...${NC}\n"

index_workspace() {
  local name=$1
  local path=$2
  if [ -d "$path" ]; then
    echo -e "${YELLOW}Indexing: $name → $path${NC}"
    QDRANT_ENDPOINT="$QDRANT_ENDPOINT" \
    OLLAMA_ENDPOINT="$OLLAMA_ENDPOINT" \
    npx directory-indexer@latest index "$path" \
      --collection "$name" \
      2>&1 | tail -5
    echo -e "${GREEN}✓ $name indexed${NC}\n"
  else
    echo -e "${YELLOW}⚠️  Path not found, skipping: $path${NC}\n"
  fi
}

[ -n "$WORKSPACE_ONE" ]   && index_workspace "workspace-one" "$WORKSPACE_ONE"
[ -n "$WORKSPACE_TWO" ]   && index_workspace "workspace-two" "$WORKSPACE_TWO"
[ -n "$WORKSPACE_THREE" ] && index_workspace "workspace-three" "$WORKSPACE_THREE"

echo -e "${GREEN}=== Indexing complete! ===${NC}"
echo -e "Now run ${YELLOW}./start.sh${NC} to start the MCP server."
