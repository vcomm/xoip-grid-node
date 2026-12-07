#!/usr/bin/env bash
# =============================================================================
#  install.sh — Stage 2: Enthusiast Node Installer
#
#  Installs and starts an XOIP Media Grid SFU node on Linux / Raspberry Pi / VPS.
#  Pulls ghcr.io/vcomm/xoip-sfu:latest by default (or loads local .tar.gz if present).
#
#  Usage:
#    ./install.sh [OPTIONS]
#    curl -fsSL https://raw.githubusercontent.com/vcomm/xoip-grid-node/main/install.sh | bash
#
#  Options:
#    -p, --profile     PROFILE    edge | full  [prompted if omitted]
#    -n, --name        NAME       Grid node display name
#    -g, --geo         REGION     EU | NA | AS | SA | AF | OC  [default: EU]
#        --http-port   PORT       Host HTTP/HTTPS port  [default: 3010]
#        --no-https               Use HTTP instead of self-signed HTTPS
#        --public-ip   IP         Force public WAN IP (skip auto-detect)
#        --lan-ip      IP         Force LAN IP (skip auto-detect)
#        --nat-type    TYPE       cone | symmetric | public  [default: cone]
#        --relays      CSV        Comma-separated Nostr relay WSS URLs
#        --image       TAG        Docker image tag  [default: ghcr.io/vcomm/xoip-sfu:latest]
#        --raw-url     URL        Base raw URL for compose files when run via curl|bash
#        --base-url    URL        Download xoip-sfu-<arch>.tar.gz from URL (offline mode)
#        --dynamic-ip-cron        Install 5-min cron to refresh dynamic WAN IP
#    -y, --yes                    Non-interactive mode (use defaults/flags)
#    -h, --help                   Show this help
# =============================================================================
set -euo pipefail

RED='\033[0;31m'; GRN='\033[0;32m'; YLW='\033[1;33m'
BLU='\033[0;34m'; CYN='\033[0;36m'; RST='\033[0m'
info()    { echo -e "${BLU}[INFO]${RST}  $*"; }
success() { echo -e "${GRN}[OK]${RST}    $*"; }
warn()    { echo -e "${YLW}[WARN]${RST}  $*"; }
error()   { echo -e "${RED}[ERROR]${RST} $*" >&2; exit 1; }

if [[ -n "${BASH_SOURCE[0]:-}" && -f "${BASH_SOURCE[0]}" ]]; then
  SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
else
  SCRIPT_DIR="${HOME}/xoip-grid-node"
  mkdir -p "${SCRIPT_DIR}"
fi

PROFILE=""
NODE_NAME=""
GEO="EU"
HTTP_PORT="3010"
HTTPS_ENABLED="true"
PUBLIC_IP=""
LAN_IP=""
NAT_TYPE="cone"
RELAYS=""
BASE_URL=""
RAW_URL="https://raw.githubusercontent.com/vcomm/xoip-grid-node/main"
IMAGE_TAG="ghcr.io/vcomm/xoip-sfu:latest"
DYNAMIC_IP_CRON="false"
NON_INTERACTIVE="false"

usage() {
  sed -n '/^#  Usage:/,/^# ====/p' "$0" | sed 's/^# \{0,3\}//'
  exit 0
}

while [[ $# -gt 0 ]]; do
  case "$1" in
    -h|--help)         usage ;;
    -p|--profile)      PROFILE="$2";       shift 2 ;;
    -n|--name)         NODE_NAME="$2";     shift 2 ;;
    -g|--geo)          GEO="$2";           shift 2 ;;
    --http-port)       HTTP_PORT="$2";     shift 2 ;;
    --no-https)        HTTPS_ENABLED="false"; shift 1 ;;
    --public-ip)       PUBLIC_IP="$2";     shift 2 ;;
    --lan-ip)          LAN_IP="$2";        shift 2 ;;
    --nat-type)        NAT_TYPE="$2";      shift 2 ;;
    --relays)          RELAYS="$2";        shift 2 ;;
    --base-url)        BASE_URL="$2";      shift 2 ;;
    --raw-url)         RAW_URL="$2";       shift 2 ;;
    --image)           IMAGE_TAG="$2";     shift 2 ;;
    --dynamic-ip-cron) DYNAMIC_IP_CRON="true"; shift 1 ;;
    -y|--yes)          NON_INTERACTIVE="true"; shift 1 ;;
    *)                 error "Unknown option: $1" ;;
  esac
done

echo ""
echo -e "${CYN}╔══════════════════════════════════════════════════════════════╗${RST}"
echo -e "${CYN}║       XOIP Media Grid — Enthusiast Node Installer           ║${RST}"
echo -e "${CYN}╚══════════════════════════════════════════════════════════════╝${RST}"
echo ""

# 1. Check Docker & Compose
command -v docker >/dev/null 2>&1 || error "Docker is not installed. Install Docker first: https://docs.docker.com/engine/install/"
docker info >/dev/null 2>&1 || error "Docker daemon is not running (or current user lacks permission; try sudo or add user to docker group)."
docker compose version >/dev/null 2>&1 || error "Docker Compose v2 plugin is required."
success "Docker & Compose OK"

# 2. Detect host architecture
RAW_ARCH="$(uname -m)"
case "$RAW_ARCH" in
  x86_64|amd64)  ARCH="amd64" ;;
  aarch64|arm64) ARCH="arm64" ;;
  *) error "Unsupported architecture: ${RAW_ARCH} (supported: amd64, arm64)" ;;
esac
info "Detected architecture: ${ARCH} (${RAW_ARCH})"

# 3. Interactive prompts if not provided
if [[ -z "$PROFILE" ]]; then
  if [[ "$NON_INTERACTIVE" == "true" ]]; then
    PROFILE="edge"
  else
    echo "Select node profile:"
    echo "  1) edge — Lightweight (no MongoDB, 2 vCPU / 2 GB RAM, Raspberry Pi / small VPS)"
    echo "  2) full — Full Analytics (with MongoDB + QoS history)"
    read -r -p "Choice [1/2, default 1]: " choice
    case "${choice:-1}" in
      2|full) PROFILE="full" ;;
      *)      PROFILE="edge" ;;
    esac
  fi
fi

case "$PROFILE" in
  edge) COMPOSE_FILE="docker-compose.edge.yml"; SFU_SERVICE="sfu-edge"; TIER="free"; WORKERS="2"; MAX_PEERS="5" ;;
  full) COMPOSE_FILE="docker-compose.full.yml"; SFU_SERVICE="sfu-gateway"; TIER="paid"; WORKERS="4"; MAX_PEERS="20" ;;
  *)    error "Invalid profile '${PROFILE}'. Use: edge | full" ;;
esac
if [[ ! -f "${SCRIPT_DIR}/${COMPOSE_FILE}" ]]; then
  info "Downloading ${COMPOSE_FILE} from ${RAW_URL}..."
  curl -fsSL "${RAW_URL%/}/${COMPOSE_FILE}" -o "${SCRIPT_DIR}/${COMPOSE_FILE}" || \
    error "Failed to download ${COMPOSE_FILE}. Check --raw-url or run from repo directory."
fi

if [[ -z "$NODE_NAME" ]]; then
  DEFAULT_NAME="${PROFILE}-$(hostname -s 2>/dev/null || echo 'node')"
  if [[ "$NON_INTERACTIVE" == "true" ]]; then
    NODE_NAME="$DEFAULT_NAME"
  else
    read -r -p "Node display name [${DEFAULT_NAME}]: " input_name
    NODE_NAME="${input_name:-$DEFAULT_NAME}"
  fi
fi

if [[ "$NON_INTERACTIVE" != "true" ]]; then
  read -r -p "Region (EU | NA | AS | SA | AF | OC) [${GEO}]: " input_geo
  GEO="${input_geo:-$GEO}"
fi

# 4. Obtain Docker image (local tarball -> --base-url tarball -> docker pull from registry)
TARBALL="${SCRIPT_DIR}/images/xoip-sfu-${ARCH}.tar.gz"
if [[ -f "$TARBALL" ]]; then
  info "Loading Docker image from ${TARBALL}..."
  docker load -i "$TARBALL"
  success "Image loaded"
elif [[ -n "$BASE_URL" ]]; then
  mkdir -p "${SCRIPT_DIR}/images"
  DOWNLOAD_URL="${BASE_URL%/}/xoip-sfu-${ARCH}.tar.gz"
  info "Downloading ${DOWNLOAD_URL}..."
  curl -fL --progress-bar "$DOWNLOAD_URL" -o "$TARBALL" || error "Failed to download ${DOWNLOAD_URL}"
  docker load -i "$TARBALL"
  success "Image loaded"
else
  info "Pulling ${IMAGE_TAG} (${ARCH})..."
  docker pull "$IMAGE_TAG" || error "Failed to pull ${IMAGE_TAG}. Ensure package is public or run docker login."
  success "Image pulled"
fi

# 5. Auto-detect WAN & LAN IP
if [[ -z "$PUBLIC_IP" ]]; then
  info "Detecting public WAN IP..."
  PUBLIC_IP=$(
    curl -4sf --max-time 5 https://api.ipify.org || \
    curl -4sf --max-time 5 https://ifconfig.me || \
    curl -4sf --max-time 5 https://icanhazip.com || \
    dig -4 +short myip.opendns.com @resolver1.opendns.com 2>/dev/null || true
  )
  PUBLIC_IP="$(echo "${PUBLIC_IP}" | tr -d '[:space:]')"
  [[ -z "$PUBLIC_IP" ]] && error "Could not detect public IP. Pass --public-ip <IP>."
  success "Public IP: ${PUBLIC_IP}"
fi

if [[ -z "$LAN_IP" ]]; then
  LAN_IP=$(
    ip route get 1.1.1.1 2>/dev/null | awk '{for(i=1;i<=NF;i++) if($i=="src") print $(i+1)}' | head -n1 || \
    hostname -I 2>/dev/null | awk '{print $1}' || true
  )
  LAN_IP="$(echo "${LAN_IP}" | tr -d '[:space:]')"
  [[ -z "$LAN_IP" ]] && LAN_IP="127.0.0.1"
fi
info "LAN IP   : ${LAN_IP}"

# 6. Write .env
info "Writing ${SCRIPT_DIR}/.env..."
cat > "${SCRIPT_DIR}/.env" <<EOF
# Auto-generated by grid/deploy/install.sh on $(date -u +"%Y-%m-%dT%H:%M:%SZ")
XOIP_SFU_IMAGE=${IMAGE_TAG}

HTTP_HOST=0.0.0.0
HTTP_PORT=3000
SFU_HOST_HTTP_PORT=${HTTP_PORT}
HTTPS_ENABLED=${HTTPS_ENABLED}

LAN_IP=${LAN_IP}
MEDIASOUP_LISTEN_IP=0.0.0.0
MEDIASOUP_ANNOUNCED_IP=${PUBLIC_IP}
MEDIASOUP_WORKERS=${WORKERS}
MEDIASOUP_MIN_PORT=40000
MEDIASOUP_MAX_PORT=40100
MEDIASOUP_LOG_LEVEL=warn

GRID_ENABLED=true
GRID_NODE_NAME=${NODE_NAME}
GRID_GEO=${GEO}
GRID_NAT_TYPE=${NAT_TYPE}
GRID_TIER=${TIER}
GRID_MAX_PEERS=${MAX_PEERS}
GRID_ANNOUNCE_INTERVAL=30
GRID_RELAYS=${RELAYS}
EOF
success ".env written"

# 7. Start Compose stack
info "Starting ${PROFILE} node (${COMPOSE_FILE})..."
cd "${SCRIPT_DIR}"
docker compose -f "${COMPOSE_FILE}" up -d --remove-orphans
success "Container started"

# 8. Optional dynamic IP cron
if [[ "$DYNAMIC_IP_CRON" == "true" ]]; then
  cat > "${SCRIPT_DIR}/refresh-public-ip.sh" <<CRONEOF
#!/usr/bin/env bash
set -euo pipefail
ENV_FILE="${SCRIPT_DIR}/.env"
NEW_IP=\$(curl -4sf --max-time 5 https://api.ipify.org || curl -4sf --max-time 5 https://ifconfig.me || true)
NEW_IP=\$(echo "\${NEW_IP}" | tr -d '[:space:]')
[ -z "\${NEW_IP}" ] && exit 0
CUR_IP=\$(grep '^MEDIASOUP_ANNOUNCED_IP=' "\${ENV_FILE}" | cut -d= -f2-)
if [ "\${NEW_IP}" != "\${CUR_IP}" ]; then
  sed -i.bak "s/^MEDIASOUP_ANNOUNCED_IP=.*/MEDIASOUP_ANNOUNCED_IP=\${NEW_IP}/" "\${ENV_FILE}"
  cd "${SCRIPT_DIR}"
  docker compose -f "${COMPOSE_FILE}" up -d "${SFU_SERVICE}"
fi
CRONEOF
  chmod +x "${SCRIPT_DIR}/refresh-public-ip.sh"
  (crontab -l 2>/dev/null | grep -v 'refresh-public-ip.sh'; echo "*/5 * * * * ${SCRIPT_DIR}/refresh-public-ip.sh >/tmp/xoip-ip-refresh.log 2>&1") | crontab -
  success "Dynamic IP watcher cron installed"
fi

# 9. Healthcheck & Node Identity
info "Waiting for SFU /health on port ${HTTP_PORT}..."
for i in $(seq 1 18); do
  if curl -k -sf --max-time 4 "https://localhost:${HTTP_PORT}/health" >/dev/null 2>&1 || \
     curl -sf --max-time 4 "http://localhost:${HTTP_PORT}/health" >/dev/null 2>&1; then
    break
  fi
  sleep 5
  [[ $i -eq 18 ]] && error "SFU failed healthcheck in 90s. Check: docker compose -f ${SCRIPT_DIR}/${COMPOSE_FILE} logs ${SFU_SERVICE}"
done
success "SFU is healthy"

GRID_STATUS=$(curl -k -sf "https://localhost:${HTTP_PORT}/api/grid/status" || curl -sf "http://localhost:${HTTP_PORT}/api/grid/status" || echo "{}")
NPUB=$(echo "${GRID_STATUS}" | grep -o '"npub":"[^"]*"' | cut -d'"' -f4 || true)

echo ""
if [[ -n "$NPUB" ]]; then
  echo -e "${GRN}╔══════════════════════════════════════════════════════════════╗${RST}"
  echo -e "${GRN}║  NODE IDENTITY: ${NPUB}${RST}"
  echo -e "${GRN}╚══════════════════════════════════════════════════════════════╝${RST}"
fi

echo ""
warn "ROUTER / FIREWALL PORT FORWARDING"
warn "Forward these ports to ${LAN_IP} if behind NAT:"
warn "  • TCP ${HTTP_PORT}          → SFU API & Admin UI"
warn "  • UDP 40000-40100 → Mediasoup WebRTC media"
echo ""
success "Node '${NODE_NAME}' (${PROFILE}) is live and announcing to Nostr!"
