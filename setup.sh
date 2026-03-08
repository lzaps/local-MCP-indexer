#!/bin/bash
# =============================================================
# LOCAL MCP INDEXER — SETUP
# Run once to install all dependencies
# =============================================================

set -e

GREEN='\033[0;32m'
YELLOW='\033[1;33m'
RED='\033[0;31m'
CYAN='\033[0;36m'
NC='\033[0m'

echo -e "${GREEN}=== Local MCP Indexer — Setup ===${NC}\n"

# --- 1. Homebrew ---
if ! command -v brew &>/dev/null; then
  echo -e "${YELLOW}Installing Homebrew...${NC}"
  /bin/bash -c "$(curl -fsSL https://raw.githubusercontent.com/Homebrew/install/HEAD/install.sh)"
else
  echo -e "${GREEN}✓ Homebrew already installed${NC}"
fi

# --- 2. Node.js ---
if ! command -v node &>/dev/null; then
  echo -e "${YELLOW}Installing Node.js...${NC}"
  brew install node
else
  echo -e "${GREEN}✓ Node.js already installed ($(node -v))${NC}"
fi

# --- 3. Docker Desktop ---
if ! command -v docker &>/dev/null; then
  echo -e "${YELLOW}Installing Docker Desktop...${NC}"
  brew install --cask docker
  echo -e "${YELLOW}⚠️  Open Docker Desktop manually to complete setup, then re-run this script.${NC}"
  open -a Docker
  exit 0
else
  echo -e "${GREEN}✓ Docker already installed${NC}"
fi

# --- 4. Ollama ---
if ! command -v ollama &>/dev/null; then
  echo -e "${YELLOW}Installing Ollama...${NC}"
  brew install ollama
else
  echo -e "${GREEN}✓ Ollama already installed${NC}"
fi

# --- 5. Tunnel: Cloudflare or ngrok ---
echo -e "\n${CYAN}Which tunnel do you want to use?${NC}"
echo -e "  ${CYAN}1)${NC} Cloudflare Tunnel ${GREEN}(recommended — free, stable URL)${NC}"
echo -e "  ${CYAN}2)${NC} ngrok ${YELLOW}(simpler, URL changes on every restart on free plan)${NC}"
echo -n "Choice [1/2, default 1]: "
read TUNNEL_CHOICE

case "$TUNNEL_CHOICE" in
  2)
    TUNNEL_TYPE="ngrok"
    if ! command -v ngrok &>/dev/null; then
      echo -e "${YELLOW}Installing ngrok...${NC}"
      brew install ngrok
    else
      echo -e "${GREEN}✓ ngrok already installed${NC}"
    fi
    ;;
  *)
    TUNNEL_TYPE="cloudflare"
    if ! command -v cloudflared &>/dev/null; then
      echo -e "${YELLOW}Installing cloudflared...${NC}"
      brew install cloudflared
    else
      echo -e "${GREEN}✓ cloudflared already installed${NC}"
    fi
    ;;
esac

# --- 6. Ollama embedding model ---
echo -e "${YELLOW}Pulling nomic-embed-text model...${NC}"
ollama pull nomic-embed-text
echo -e "${GREEN}✓ Embedding model ready${NC}"

# --- 7. Qdrant container ---
if [ "$(docker ps -aq -f name=qdrant)" ]; then
  echo -e "${GREEN}✓ Qdrant container already exists${NC}"
else
  echo -e "${YELLOW}Creating Qdrant container...${NC}"
  docker run -d --name qdrant \
    --restart unless-stopped \
    -p 127.0.0.1:6333:6333 \
    -v qdrant_storage:/qdrant/storage \
    qdrant/qdrant
  echo -e "${GREEN}✓ Qdrant started${NC}"
fi

# --- 8. Config directory ---
CONFIG_DIR="$HOME/.local-mcp-indexer"
mkdir -p "$CONFIG_DIR"

# --- 9. Config file ---
CONFIG_FILE="$CONFIG_DIR/config.env"
if [ ! -f "$CONFIG_FILE" ]; then
  echo -e "${YELLOW}Creating config file at $CONFIG_FILE${NC}"
  cat > "$CONFIG_FILE" <<ENVEOF
# =============================================================
# LOCAL MCP INDEXER — CONFIGURATION
# Edit paths and credentials before running start.sh
# =============================================================

# Workspaces to index (add as many as you need)
WORKSPACE_ONE="$HOME/Documents/WorkspaceOne"
WORKSPACE_TWO="$HOME/Documents/WorkspaceTwo"
# WORKSPACE_THREE="/path/to/other/folder"

# Local MCP server port
MCP_PORT=3100

# Qdrant
QDRANT_ENDPOINT=http://localhost:6333

# Ollama
OLLAMA_ENDPOINT=http://localhost:11434

# Secret header to protect the endpoint (choose any random string)
MCP_SECRET=CHANGE_THIS_SECRET

# =============================================================
# TUNNEL — fill in only the section for your chosen tunnel
# =============================================================

# Tunnel type: "cloudflare" or "ngrok"
TUNNEL_TYPE=$TUNNEL_TYPE

# --- Cloudflare Tunnel ---
# Option A - trycloudflare.com (simplest, no account required):
#   Leave CLOUDFLARE_TUNNEL_NAME and CLOUDFLARE_HOSTNAME empty.
#   URL is stable for the whole session, changes only on restart.
#
# Option B - custom domain (permanent URL, never changes):
#   1. Register or transfer your domain to Cloudflare
#   2. Create the tunnel: cloudflared tunnel create local-mcp-indexer
#   3. Fill in both fields below
CLOUDFLARE_TUNNEL_NAME=
CLOUDFLARE_HOSTNAME=

# --- ngrok ---
# Token from https://dashboard.ngrok.com/authtokens
NGROK_AUTH_TOKEN=INSERT_YOUR_TOKEN_HERE
ENVEOF
  echo -e "${RED}⚠️  IMPORTANT: edit $CONFIG_FILE with your paths and credentials before running start.sh${NC}"
else
  echo -e "${GREEN}✓ Config file already exists at $CONFIG_FILE${NC}"
  if ! grep -q "TUNNEL_TYPE" "$CONFIG_FILE"; then
    echo -e "\nTUNNEL_TYPE=$TUNNEL_TYPE" >> "$CONFIG_FILE"
    echo -e "${GREEN}✓ TUNNEL_TYPE added to existing config${NC}"
  fi
fi

# --- 10. directory-indexer ---
echo -e "${YELLOW}Checking directory-indexer...${NC}"
npx directory-indexer@latest --version 2>/dev/null || true
echo -e "${GREEN}✓ directory-indexer available via npx${NC}"

# --- 11. Python venv for document extraction ---
VENV_DIR="$HOME/.local-mcp-indexer/venv"
if [ ! -d "$VENV_DIR" ]; then
  echo -e "${YELLOW}Creating Python venv for document extraction...${NC}"
  python3 -m venv "$VENV_DIR"
fi
echo -e "${YELLOW}Installing Python extraction dependencies...${NC}"
"$VENV_DIR/bin/pip" install -q -r "$(cd "$(dirname "$0")" && pwd)/requirements.txt"
echo -e "${GREEN}✓ Python extraction dependencies installed${NC}"

echo -e "\n${GREEN}=== Setup complete! ===${NC}"
echo -e "Selected tunnel: ${CYAN}$TUNNEL_TYPE${NC}"
echo -e "\nNext steps:"
echo -e "  1. Edit ${YELLOW}$CONFIG_FILE${NC} with your paths and credentials"
echo -e "  2. Run ${YELLOW}./index.sh${NC} to index your files for the first time"
echo -e "  3. Run ${YELLOW}./start.sh${NC} to start the MCP server and tunnel"

if [ "$TUNNEL_TYPE" = "cloudflare" ]; then
  echo -e "\n${CYAN}Cloudflare Tunnel notes:${NC}"
  echo -e "  • No domain: leave CLOUDFLARE_TUNNEL_NAME empty → uses trycloudflare.com"
  echo -e "  • Custom domain: fill in CLOUDFLARE_TUNNEL_NAME and CLOUDFLARE_HOSTNAME"
fi
