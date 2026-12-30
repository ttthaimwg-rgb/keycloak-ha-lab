#!/usr/bin/env bash
# Lay token bang tai khoan mau qua dia chi chung va in claim groups (FR-02, FR-05). Chi dung trong lab.
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="$(cd "${SCRIPT_DIR}/.." && pwd)"
ENV_FILE="${REPO_ROOT}/.env"

if [ ! -f "$ENV_FILE" ]; then
  echo "[ERROR] Khong tim thay tep .env tai ${REPO_ROOT}" >&2
  exit 1
fi

while IFS= read -r line || [ -n "$line" ]; do
  line=$(printf '%s' "$line" | tr -d '\r')
  case "$line" in
    ""|\#*) continue ;;
  esac
  key="${line%%=*}"
  val="${line#*=}"
  if [[ "$val" == \"*\" && "$val" == *\" ]]; then
    val="${val:1:${#val}-2}"
  elif [[ "$val" == \'*\' && "$val" == *\' ]]; then
    val="${val:1:${#val}-2}"
  fi
  export "$key=$val"
done < "$ENV_FILE"

if [ -z "${CLIENT_MAU_SECRET:-}" ] || [ -z "${LAB_USER_PASSWORD:-}" ]; then
  echo "[ERROR] Thieu CLIENT_MAU_SECRET hoac LAB_USER_PASSWORD trong .env" >&2
  exit 1
fi

KC="${KC:-https://${LAB_DOMAIN:-sso.lab.local}}"
USER="${1:-sv001}"

RAW_RESP=$(curl -sk -w "\n%{http_code}" -X POST "${KC}/realms/truong-lab/protocol/openid-connect/token" \
  --data-urlencode "grant_type=password" \
  --data-urlencode "client_id=client-mau" \
  --data-urlencode "client_secret=${CLIENT_MAU_SECRET}" \
  --data-urlencode "username=${USER}" \
  --data-urlencode "password=${LAB_USER_PASSWORD}" || true)

HTTP_CODE=$(printf '%s\n' "$RAW_RESP" | tail -n 1 | tr -d '\r')
RESP_BODY=$(printf '%s\n' "$RAW_RESP" | sed '$d')

if [ "$HTTP_CODE" != "200" ]; then
  echo "[ERROR] Lay token that bai cho '${USER}' (HTTP ${HTTP_CODE})" >&2
  exit 1
fi

TOKEN=$(printf '%s' "$RESP_BODY" | tr -d '\r\n' | sed -n 's/.*"access_token"[[:space:]]*:[[:space:]]*"\([^"]*\)".*/\1/p')
if [ -z "$TOKEN" ]; then
  echo "[ERROR] Khong tim thay access_token trong phan hoi" >&2
  exit 1
fi

PAYLOAD=$(printf '%s' "$TOKEN" | cut -d. -f2 | tr '_-' '/+')
MOD=$(( ${#PAYLOAD} % 4 ))
if [ "$MOD" -eq 2 ]; then
  PAYLOAD="${PAYLOAD}=="
elif [ "$MOD" -eq 3 ]; then
  PAYLOAD="${PAYLOAD}="
fi

GROUPS_CLAIM=$(printf '%s' "$PAYLOAD" | base64 -d 2>/dev/null | tr -d '\r\n' | sed -n 's/.*"groups"[[:space:]]*:[[:space:]]*\(\[[^]]*\]\).*/"groups":\1/p')
printf '%s\n' "$GROUPS_CLAIM"
