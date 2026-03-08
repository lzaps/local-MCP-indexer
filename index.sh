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

# --- Collect workspace paths ---
PATHS=()
[ -n "$WORKSPACE_ONE" ]   && [ -d "$WORKSPACE_ONE" ]   && PATHS+=("$WORKSPACE_ONE")
[ -n "$WORKSPACE_TWO" ]   && [ -d "$WORKSPACE_TWO" ]   && PATHS+=("$WORKSPACE_TWO")
[ -n "$WORKSPACE_THREE" ] && [ -d "$WORKSPACE_THREE" ] && PATHS+=("$WORKSPACE_THREE")

if [ ${#PATHS[@]} -eq 0 ]; then
  echo -e "${RED}✗ No valid workspace paths found. Check $CONFIG_FILE${NC}"
  exit 1
fi

# --- Extract text from PDF/PPTX/DOCX/XLSX ---
VENV_PYTHON="$HOME/.local-mcp-indexer/venv/bin/python3"
EXTRACT_DIR="$HOME/.local-mcp-indexer/extracted"
SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"

if [ -x "$VENV_PYTHON" ]; then
  echo -e "\n${YELLOW}Extracting text from PDF/PPTX/DOCX/XLSX...${NC}"
  "$VENV_PYTHON" "$SCRIPT_DIR/extract.py" "${PATHS[@]}" --output-dir "$EXTRACT_DIR" --clean
  if [ -d "$EXTRACT_DIR" ] && [ "$(ls -A "$EXTRACT_DIR" 2>/dev/null)" ]; then
    PATHS+=("$EXTRACT_DIR")
    echo -e "${GREEN}✓ Extracted documents added to indexing queue${NC}"
  fi
else
  echo -e "\n${YELLOW}⚠ Extraction venv not found. Run setup.sh to enable PDF/DOCX/PPTX/XLSX extraction.${NC}"
fi

echo -e "\n${YELLOW}Indexing ${#PATHS[@]} path(s)...${NC}\n"
for p in "${PATHS[@]}"; do
  echo -e "  • $p"
done
echo ""

QDRANT_ENDPOINT="$QDRANT_ENDPOINT" \
OLLAMA_ENDPOINT="$OLLAMA_ENDPOINT" \
npx directory-indexer@latest index "${PATHS[@]}" \
  2>&1 | tail -10

echo -e "${GREEN}=== Indexing complete! ===${NC}"
echo -e "Now run ${YELLOW}./start.sh${NC} to start the MCP server."
