#!/usr/bin/env bash
set -euo pipefail

# ===== 變數區：可用環境變數覆寫 =====
MODE="${MODE:-lan}"                  # lan | tailscale | custom
REMOTE_LAN_IP="${REMOTE_LAN_IP:-192.168.0.168}"
REMOTE_TS_IP="${REMOTE_TS_IP:-100.122.107.66}"
REMOTE_HOST="${REMOTE_HOST:-}"       # custom 模式請直接給
OLLAMA_PORT="${OLLAMA_PORT:-11434}"

MODEL_ID="${MODEL_ID:-glm-4.7-flash:q4_K_M}"
MODEL_NAME="${MODEL_NAME:-GLM-4.7 Fash}"
MODEL_REASONING="${MODEL_REASONING:-false}"
CONTEXT_LEN="${CONTEXT_LEN:-32768}"
MAX_TOKENS="${MAX_TOKENS:-81920}"

OPENCLAW_CONFIG_DIR="${OPENCLAW_CONFIG_DIR:-$HOME/.openclaw}"
OPENCLAW_CONFIG_FILE="${OPENCLAW_CONFIG_FILE:-$OPENCLAW_CONFIG_DIR/openclaw.json}"
OPENCLAW_API_KEY="${OPENCLAW_API_KEY:-ollama-local}"
INSTALL_OPENCLAW="${INSTALL_OPENCLAW:-1}"
BACKUP_CONFIG="${BACKUP_CONFIG:-1}"

case "${MODE}" in
  lan)
    EFFECTIVE_HOST="${REMOTE_HOST:-$REMOTE_LAN_IP}"
    ;;
  tailscale)
    EFFECTIVE_HOST="${REMOTE_HOST:-$REMOTE_TS_IP}"
    ;;
  custom)
    if [[ -z "${REMOTE_HOST}" ]]; then
      echo "ERROR: MODE=custom 時必須提供 REMOTE_HOST"
      exit 1
    fi
    EFFECTIVE_HOST="${REMOTE_HOST}"
    ;;
  *)
    echo "ERROR: MODE must be lan | tailscale | custom"
    exit 1
    ;;
esac

BASE_URL="http://${EFFECTIVE_HOST}:${OLLAMA_PORT}"

ensure_openclaw_in_path() {
  for p in "$HOME/.local/bin" "$HOME/bin" "$HOME/.npm-global/bin" "/usr/local/bin" "/usr/bin"; do
    [[ -d "$p" ]] && export PATH="$p:$PATH"
  done
}

echo "===> Variables"
echo "MODE=${MODE}"
echo "BASE_URL=${BASE_URL}"
echo "MODEL_ID=${MODEL_ID}"
echo "MODEL_NAME=${MODEL_NAME}"
echo "OPENCLAW_CONFIG_FILE=${OPENCLAW_CONFIG_FILE}"

sudo apt-get update
sudo apt-get install -y curl ca-certificates

ensure_openclaw_in_path

if [[ "${INSTALL_OPENCLAW}" == "1" ]] && ! command -v openclaw >/dev/null 2>&1; then
  echo "===> Installing OpenClaw"
  curl -fsSL https://openclaw.ai/install.sh | bash -s -- --no-onboard
  ensure_openclaw_in_path
fi

if ! command -v openclaw >/dev/null 2>&1; then
  echo "ERROR: openclaw CLI not found in PATH after installation"
  echo "Try re-login, or manually add your npm/global bin path to PATH"
  exit 1
fi

mkdir -p "${OPENCLAW_CONFIG_DIR}"

if [[ -f "${OPENCLAW_CONFIG_FILE}" && "${BACKUP_CONFIG}" == "1" ]]; then
  cp -a "${OPENCLAW_CONFIG_FILE}" "${OPENCLAW_CONFIG_FILE}.bak.$(date +%Y%m%d-%H%M%S)"
fi

echo "===> Writing OpenClaw config"
cat > "${OPENCLAW_CONFIG_FILE}" <<JSON
{
  "models": {
    "providers": {
      "ollama": {
        "baseUrl": "${BASE_URL}",
        "apiKey": "${OPENCLAW_API_KEY}",
        "api": "ollama",
        "models": [
          {
            "id": "${MODEL_ID}",
            "name": "${MODEL_NAME}",
            "reasoning": ${MODEL_REASONING},
            "input": ["text"],
            "cost": {
              "input": 0,
              "output": 0,
              "cacheRead": 0,
              "cacheWrite": 0
            },
            "contextWindow": ${CONTEXT_LEN},
            "maxTokens": ${MAX_TOKENS}
          }
        ]
      }
    }
  },
  "agents": {
    "defaults": {
      "model": {
        "primary": "ollama/${MODEL_ID}"
      }
    }
  }
}
JSON

echo "===> Validation: remote Ollama API"
curl -fsS "${BASE_URL}/api/tags" >/dev/null
echo "OK: ${BASE_URL}/api/tags"

echo "===> Validation: OpenClaw CLI"
openclaw --version

echo "===> Validation: OpenClaw models list"
openclaw models list || {
  echo "ERROR: openclaw models list failed"
  exit 1
}

echo "===> Setting default model"
openclaw models set "ollama/${MODEL_ID}" || {
  echo "ERROR: openclaw models set failed"
  exit 1
}

echo
echo "Done."
echo "Config file : ${OPENCLAW_CONFIG_FILE}"
echo "Remote URL  : ${BASE_URL}"
echo "Primary     : ollama/${MODEL_ID}"
