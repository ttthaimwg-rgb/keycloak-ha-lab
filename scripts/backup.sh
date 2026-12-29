#!/usr/bin/env bash
# Script sao luu co so du lieu PostgreSQL cua cum Keycloak (FR-06, IF-04)
set -euo pipefail

# Nap bien moi truong tu file .env (neu ton tai)
if [ -f .env ]; then
  export $(grep -v '^#' .env | tr -d '\r' | xargs)
fi

DB_CONTAINER="kc-postgres"
DB_NAME="${POSTGRES_DB:-keycloak}"
DB_USER="${POSTGRES_USER:-keycloak}"
BACKUP_DIR="backups"
TIMESTAMP=$(date +"%Y%m%d_%H%M%S")
BACKUP_FILE="${BACKUP_DIR}/keycloak_${TIMESTAMP}.dump"

mkdir -p "$BACKUP_DIR"

echo "[INFO] Bat dau sao luu database '${DB_NAME}' luc ${TIMESTAMP}..."
docker exec "$DB_CONTAINER" pg_dump -U "$DB_USER" -d "$DB_NAME" -Fc > "$BACKUP_FILE"

if [ -s "$BACKUP_FILE" ]; then
  FILE_SIZE=$(ls -lh "$BACKUP_FILE" | awk '{print $5}')
  echo "[OK] Sao luu thanh cong!"
  echo "     - Thoi diem  : ${TIMESTAMP}"
  echo "     - Duong dan  : ${BACKUP_FILE}"
  echo "     - Dung luong : ${FILE_SIZE}"
  echo "     - Keycloak   : 26.0.8"
else
  echo "[ERROR] Tep sao luu bi rong! Kiem tra lai container ${DB_CONTAINER}."
  exit 1
fi
