#!/usr/bin/env bash
# Kiem thu tu dong cuoi ky Keycloak HA Lab (FR-03, NFR-04, FR-05, FR-07)
# Khong phu thuoc python3 hay jq; chi dung curl, sed, cut, tr, awk, base64, grep.
set -uo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="$(cd "${SCRIPT_DIR}/.." && pwd)"
cd "$REPO_ROOT"

mkdir -p evidence
REPORT_FILE="evidence/ket_qua_test_cuoi_ky.txt"
: > "$REPORT_FILE"

PASS_COUNT=0
FAIL_COUNT=0
RESTORE_CONTAINER="keycloak-restore-test"
RESTORE_DB="keycloak_restore"
DOCKER_NET="keycloak-ha-lab_keycloak-net"
PROM_URL="http://localhost:9090"
RESTORE_URL="http://localhost:18080"

log() {
  printf '%s\n' "$*" | tee -a "$REPORT_FILE"
}

pass() {
  PASS_COUNT=$((PASS_COUNT + 1))
  log "[PASS] $1"
}

fail() {
  FAIL_COUNT=$((FAIL_COUNT + 1))
  log "[FAIL] $1"
}

load_env() {
  if [ ! -f .env ]; then
    log "[FATAL] Khong tim thay tep .env tai ${REPO_ROOT}"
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
  done < .env

  for req_var in POSTGRES_DB POSTGRES_USER POSTGRES_PASSWORD LAB_DOMAIN CLIENT_MAU_SECRET LAB_USER_PASSWORD; do
    if [ -z "${!req_var:-}" ]; then
      log "[FATAL] Thieu bien moi truong bat buoc trong .env: ${req_var}"
      exit 1
    fi
  done
}

cleanup() {
  # Luon dam bao bat lai keycloak-1 va xoa container/DB tam khi thoat
  docker start keycloak-1 >/dev/null 2>&1 || true
  docker rm -f "$RESTORE_CONTAINER" >/dev/null 2>&1 || true
  if [ -n "${POSTGRES_USER:-}" ]; then
    docker exec kc-postgres psql -U "$POSTGRES_USER" -d postgres \
      -c "DROP DATABASE IF EXISTS ${RESTORE_DB} WITH (FORCE);" >/dev/null 2>&1 || true
  fi
}
trap cleanup EXIT INT TERM

# Gui yeu cau lay token, luu HTTP code vao TOKEN_HTTP_CODE va JSON body vao TOKEN_BODY
request_token() {
  local base_url="$1"
  local username="$2"
  local password="$3"
  local client_id="$4"
  local client_secret="$5"

  local raw
  raw=$(curl -sk -w "\n%{http_code}" -X POST "${base_url}/realms/truong-lab/protocol/openid-connect/token" \
    --data-urlencode "grant_type=password" \
    --data-urlencode "client_id=${client_id}" \
    --data-urlencode "client_secret=${client_secret}" \
    --data-urlencode "username=${username}" \
    --data-urlencode "password=${password}" || true)

  TOKEN_HTTP_CODE=$(printf '%s\n' "$raw" | tail -n 1 | tr -d '\r')
  TOKEN_BODY=$(printf '%s\n' "$raw" | sed '$d')
}

extract_access_token() {
  printf '%s' "$1" | tr -d '\r\n' | sed -n 's/.*"access_token"[[:space:]]*:[[:space:]]*"\([^"]*\)".*/\1/p'
}

decode_jwt_payload() {
  local token="$1"
  local payload
  payload=$(printf '%s' "$token" | cut -d. -f2 | tr '_-' '/+')
  local mod=$(( ${#payload} % 4 ))
  if [ "$mod" -eq 2 ]; then
    payload="${payload}=="
  elif [ "$mod" -eq 3 ]; then
    payload="${payload}="
  elif [ "$mod" -eq 1 ]; then
    return 1
  fi
  printf '%s' "$payload" | base64 -d 2>/dev/null
}

extract_groups_claim() {
  printf '%s' "$1" | tr -d '\r\n' | sed -n 's/.*"groups"[[:space:]]*:[[:space:]]*\(\[[^]]*\]\).*/\1/p' | tr -d ' '
}

verify_user_token() {
  local label="$1"
  local base_url="$2"
  local user="$3"
  local expected_group="$4"

  request_token "$base_url" "$user" "$LAB_USER_PASSWORD" "client-mau" "$CLIENT_MAU_SECRET"
  if [ "$TOKEN_HTTP_CODE" != "200" ]; then
    fail "${label}: ${user} mong doi HTTP 200 nhung nhan HTTP ${TOKEN_HTTP_CODE}"
    return 1
  fi

  local access_token
  access_token=$(extract_access_token "$TOKEN_BODY")
  if [ -z "$access_token" ]; then
    fail "${label}: ${user} HTTP 200 nhung khong tim thay access_token"
    return 1
  fi

  local payload
  payload=$(decode_jwt_payload "$access_token" || true)
  local groups_claim
  groups_claim=$(extract_groups_claim "$payload")
  if [ "$groups_claim" = "[\"${expected_group}\"]" ]; then
    pass "${label}: ${user} HTTP 200, groups=${groups_claim}"
    return 0
  else
    fail "${label}: ${user} claim groups='${groups_claim}' khong khop [\"${expected_group}\"]"
    return 1
  fi
}

verify_token_error_401() {
  local label="$1"
  local base_url="$2"
  local user="$3"
  local pass_val="$4"
  local secret_val="$5"

  request_token "$base_url" "$user" "$pass_val" "client-mau" "$secret_val"
  local has_token
  has_token=$(extract_access_token "$TOKEN_BODY")
  if [ "$TOKEN_HTTP_CODE" = "401" ] && [ -z "$has_token" ]; then
    pass "${label}: HTTP 401 va khong co access_token"
  else
    fail "${label}: mong doi HTTP 401 + khong co access_token, thuc te HTTP ${TOKEN_HTTP_CODE}, has_token=$([ -n "$has_token" ] && echo yes || echo no)"
  fi
}

query_prom_keycloak_up() {
  local resp
  resp=$(curl -s "${PROM_URL}/api/v1/query?query=sum(up%7Bjob%3D%22keycloak%22%7D)" || true)
  printf '%s' "$resp" | tr -d '\r\n' | sed -n 's/.*"value"[[:space:]]*:[[:space:]]*\[[^,]*,[[:space:]]*"\([^"]*\)".*/\1/p'
}

wait_http_200() {
  local url="$1"
  local timeout_sec="$2"
  local start_ts
  start_ts=$(date +%s)
  while true; do
    local code
    code=$(curl -sk -o /dev/null -w "%{http_code}" "$url" || true)
    if [ "$code" = "200" ]; then
      return 0
    fi
    local now_ts
    now_ts=$(date +%s)
    if [ $((now_ts - start_ts)) -ge "$timeout_sec" ]; then
      return 1
    fi
    sleep 2
  done
}

# --- BAT DAU KIEM THU ---
load_env
BASE_HTTPS="https://${LAB_DOMAIN}"

log "============================================================"
log "BAO CAO KIEM THU TU DONG CUOI KY - KEYCLOAK HA LAB"
log "Thoi gian bat dau: $(date +"%Y-%m-%d %H:%M:%S")"
log "Dich vu chinh    : ${BASE_HTTPS}"
log "Docker network   : ${DOCKER_NET}"
log "============================================================"

# ------------------------------------------------------------
# PHAN 1: FR-05 (Xac thuc & Phan nhom qua JWT)
# ------------------------------------------------------------
log ""
log "--- [1] KIEM THU FR-05: XAC THUC OIDC & CLAIM GROUPS ---"
if wait_http_200 "${BASE_HTTPS}/realms/truong-lab/.well-known/openid-configuration" 30; then
  pass "FR-05.0: Discovery endpoint ${BASE_HTTPS} san sang (HTTP 200)"
else
  fail "FR-05.0: Discovery endpoint ${BASE_HTTPS} khong san sang"
fi

verify_user_token "FR-05.1" "$BASE_HTTPS" "sv001" "/sinh_vien"
verify_user_token "FR-05.2" "$BASE_HTTPS" "cb001" "/can_bo"
verify_user_token "FR-05.3" "$BASE_HTTPS" "hv001" "/hoc_vien"
verify_token_error_401 "FR-05.4 (sai mat khau)" "$BASE_HTTPS" "sv001" "SaiMatKhauLab#999" "$CLIENT_MAU_SECRET"
verify_token_error_401 "FR-05.5 (sai client_secret)" "$BASE_HTTPS" "sv001" "$LAB_USER_PASSWORD" "sai-client-secret-999"

# ------------------------------------------------------------
# PHAN 2: FR-03 & NFR-04 (Failover khi tat keycloak-1 & Prometheus)
# ------------------------------------------------------------
log ""
log "--- [2] KIEM THU FR-03 & NFR-04: FAILOVER & PROMETHEUS <= 60S ---"

# Dam bao Prometheus thay 2 node truoc khi test tat node
PROM_INIT=""
for _ in $(seq 1 30); do
  PROM_INIT=$(query_prom_keycloak_up)
  if [ "$PROM_INIT" = "2" ]; then
    break
  fi
  sleep 2
done

if [ "$PROM_INIT" = "2" ]; then
  pass "FR-03.0: Prometheus truoc failover bao sum(up{job=\"keycloak\"}) = 2"
else
  fail "FR-03.0: Prometheus truoc failover khong dat 2 (thuc te: '${PROM_INIT}')"
fi

T0_EPOCH=$(date +%s)
T0_HUMAN=$(date +"%Y-%m-%d %H:%M:%S")
log "[INFO] Moc T0 = ${T0_HUMAN} (epoch=${T0_EPOCH}) - Dang dung keycloak-1..."

if docker stop keycloak-1 >/dev/null; then
  pass "FR-03.1: Da dung container keycloak-1 tai ${T0_HUMAN}"
else
  fail "FR-03.1: Khong the dung container keycloak-1"
fi

verify_user_token "FR-03.2 (node2 failover)" "$BASE_HTTPS" "sv001" "/sinh_vien"
verify_user_token "FR-03.3 (node2 failover)" "$BASE_HTTPS" "cb001" "/can_bo"
verify_user_token "FR-03.4 (node2 failover)" "$BASE_HTTPS" "hv001" "/hoc_vien"

PROM_DROP_VAL=""
PROM_ELAPSED=999
while true; do
  PROM_DROP_VAL=$(query_prom_keycloak_up)
  NOW_EPOCH=$(date +%s)
  PROM_ELAPSED=$((NOW_EPOCH - T0_EPOCH))
  if [ "$PROM_DROP_VAL" = "1" ]; then
    break
  fi
  if [ "$PROM_ELAPSED" -ge 60 ]; then
    break
  fi
  sleep 2
done

if [ "$PROM_DROP_VAL" = "1" ] && [ "$PROM_ELAPSED" -le 60 ]; then
  pass "NFR-04: Prometheus giam xuong sum(up{job=\"keycloak\"})=1 sau ${PROM_ELAPSED}s (<= 60s)"
else
  fail "NFR-04: Prometheus khong giam xuong 1 trong <= 60s (gia tri='${PROM_DROP_VAL}', thoi gian=${PROM_ELAPSED}s)"
fi

log "[INFO] Dang bat lai keycloak-1..."
if docker start keycloak-1 >/dev/null; then
  pass "FR-03.5: Da khoi dong lai keycloak-1"
else
  fail "FR-03.5: Khong the khoi dong lai keycloak-1"
fi

PROM_RECOVER=""
for _ in $(seq 1 45); do
  PROM_RECOVER=$(query_prom_keycloak_up)
  if [ "$PROM_RECOVER" = "2" ]; then
    break
  fi
  sleep 2
done

if [ "$PROM_RECOVER" = "2" ]; then
  pass "FR-03.6: Prometheus phuc hoi sum(up{job=\"keycloak\"}) = 2"
else
  fail "FR-03.6: Prometheus chua phuc hoi ve 2 sau khi bat lai keycloak-1 (thuc te: '${PROM_RECOVER}')"
fi

# ------------------------------------------------------------
# PHAN 3: FR-07 (Sao luu & Phuc hoi DB tren DB trong + node tam 18080)
# ------------------------------------------------------------
log ""
log "--- [3] KIEM THU FR-07: BACKUP & RESTORE DOC LAP ---"

PREV_DUMP=$(ls -1t backups/keycloak_*.dump 2>/dev/null | head -n 1 || true)
sleep 1

if bash scripts/backup.sh >> "$REPORT_FILE" 2>&1; then
  pass "FR-07.1: Chay scripts/backup.sh thanh cong"
else
  fail "FR-07.1: scripts/backup.sh tra ve ma loi"
fi

NEW_DUMP=$(ls -1t backups/keycloak_*.dump 2>/dev/null | head -n 1 || true)
if [ -n "$NEW_DUMP" ] && [ -s "$NEW_DUMP" ] && [ "$NEW_DUMP" != "$PREV_DUMP" ]; then
  DUMP_BYTES=$(wc -c < "$NEW_DUMP" | tr -d ' ')
  pass "FR-07.2: Tep backup moi ${NEW_DUMP} co dung luong ${DUMP_BYTES} bytes (> 0)"
else
  fail "FR-07.2: Khong tao duoc tep .dump moi hoac tep rong (${NEW_DUMP:-none})"
fi

# Don sach truoc khi tao DB tam
docker rm -f "$RESTORE_CONTAINER" >/dev/null 2>&1 || true
docker exec kc-postgres psql -U "$POSTGRES_USER" -d postgres \
  -c "DROP DATABASE IF EXISTS ${RESTORE_DB} WITH (FORCE);" >/dev/null 2>&1 || true

if docker exec kc-postgres psql -U "$POSTGRES_USER" -d postgres -v ON_ERROR_STOP=1 \
  -c "CREATE DATABASE ${RESTORE_DB};" >/dev/null; then
  pass "FR-07.3: Tao DB trong '${RESTORE_DB}' thanh cong"
else
  fail "FR-07.3: Khong tao duoc DB '${RESTORE_DB}'"
fi

TBL_BEFORE=$(docker exec kc-postgres psql -U "$POSTGRES_USER" -d "$RESTORE_DB" -tAc \
  "SELECT count(*) FROM information_schema.tables WHERE table_schema='public';" | tr -d '\r[:space:]')
if [ "$TBL_BEFORE" = "0" ]; then
  pass "FR-07.4: Xac nhan DB '${RESTORE_DB}' co ${TBL_BEFORE} bang ban dau"
else
  fail "FR-07.4: DB '${RESTORE_DB}' khong trong ban dau (so bang=${TBL_BEFORE})"
fi

if [ -n "$NEW_DUMP" ] && [ -s "$NEW_DUMP" ] && \
  docker exec -i kc-postgres pg_restore -U "$POSTGRES_USER" -d "$RESTORE_DB" --no-owner --role="$POSTGRES_USER" < "$NEW_DUMP" >/dev/null 2>&1; then
  pass "FR-07.5: Nap tep ${NEW_DUMP} vao '${RESTORE_DB}' bang pg_restore --no-owner thanh cong"
else
  fail "FR-07.5: pg_restore vao '${RESTORE_DB}' that bai"
fi

TBL_AFTER=$(docker exec kc-postgres psql -U "$POSTGRES_USER" -d "$RESTORE_DB" -tAc \
  "SELECT count(*) FROM information_schema.tables WHERE table_schema='public';" | tr -d '\r[:space:]')
if [ -n "$TBL_AFTER" ] && [ "$TBL_AFTER" -ge 80 ] 2>/dev/null; then
  pass "FR-07.6: So bang sau khi restore = ${TBL_AFTER} (>= 80)"
else
  fail "FR-07.6: So bang sau khi restore khong dat >= 80 (thuc te: '${TBL_AFTER}')"
fi

USER_COUNT=$(docker exec kc-postgres psql -U "$POSTGRES_USER" -d "$RESTORE_DB" -tAc \
  "SELECT count(*) FROM user_entity u JOIN realm r ON u.realm_id = r.id WHERE r.name = 'truong-lab' AND u.username IN ('sv001','sv002','cb001','cb002','hv001','hv002');" | tr -d '\r[:space:]')
if [ "$USER_COUNT" = "6" ]; then
  pass "FR-07.7: Xac nhan du ${USER_COUNT}/6 tai khoan mau trong '${RESTORE_DB}'"
else
  fail "FR-07.7: Thieu tai khoan mau trong '${RESTORE_DB}' (thuc te: '${USER_COUNT}/6')"
fi

if docker exec kc-postgres psql -U "$POSTGRES_USER" -d "$RESTORE_DB" -v ON_ERROR_STOP=1 \
  -c "UPDATE realm SET ssl_required = 'NONE' WHERE name = 'truong-lab';" >/dev/null; then
  pass "FR-07.8: Dat ssl_required='NONE' chi tren DB tam '${RESTORE_DB}'"
else
  fail "FR-07.8: Khong the cap nhat ssl_required='NONE' tren '${RESTORE_DB}'"
fi

export MSYS_NO_PATHCONV=1
export KC_DB=postgres
export KC_DB_URL="jdbc:postgresql://kc-postgres:5432/${RESTORE_DB}"
export KC_DB_USERNAME="$POSTGRES_USER"
export KC_DB_PASSWORD="$POSTGRES_PASSWORD"
export KC_HTTP_ENABLED=true
export KC_HOSTNAME_STRICT=false
export KC_CACHE=local

if docker run -d --name "$RESTORE_CONTAINER" \
  --network "$DOCKER_NET" \
  -p 18080:8080 \
  -e KC_DB \
  -e KC_DB_URL \
  -e KC_DB_USERNAME \
  -e KC_DB_PASSWORD \
  -e KC_HTTP_ENABLED \
  -e KC_HOSTNAME_STRICT \
  -e KC_CACHE \
  quay.io/keycloak/keycloak:26.0 start >/dev/null; then
  pass "FR-07.9: Khoi tao container tam '${RESTORE_CONTAINER}' cong 18080"
else
  fail "FR-07.9: Khong the khoi tao container '${RESTORE_CONTAINER}'"
fi

if wait_http_200 "${RESTORE_URL}/realms/truong-lab/.well-known/openid-configuration" 120; then
  pass "FR-07.10: Container '${RESTORE_CONTAINER}' san sang tren cong 18080 (<= 120s)"
  verify_user_token "FR-07.11 (restore hv001)" "$RESTORE_URL" "hv001" "/hoc_vien"
  verify_token_error_401 "FR-07.12 (restore sai mat khau)" "$RESTORE_URL" "hv001" "SaiMatKhauLab#999" "$CLIENT_MAU_SECRET"
else
  fail "FR-07.10: Container '${RESTORE_CONTAINER}' khong san sang sau 120s"
  fail "FR-07.11 (restore hv001): bo qua do node tam chua san sang"
  fail "FR-07.12 (restore sai mat khau): bo qua do node tam chua san sang"
fi

# Don dep container tam va DB tam
docker rm -f "$RESTORE_CONTAINER" >/dev/null 2>&1 || true
docker exec kc-postgres psql -U "$POSTGRES_USER" -d postgres \
  -c "DROP DATABASE IF EXISTS ${RESTORE_DB} WITH (FORCE);" >/dev/null 2>&1 || true

LEFT_CONTAINER=$(docker ps -a --filter "name=^/${RESTORE_CONTAINER}$" --format "{{.Names}}" || true)
LEFT_DB=$(docker exec kc-postgres psql -U "$POSTGRES_USER" -d postgres -tAc \
  "SELECT 1 FROM pg_database WHERE datname='${RESTORE_DB}';" | tr -d '\r[:space:]' || true)

if [ -z "$LEFT_CONTAINER" ] && [ -z "$LEFT_DB" ]; then
  pass "FR-07.13: Da don dep sach container '${RESTORE_CONTAINER}' va DB '${RESTORE_DB}'"
else
  fail "FR-07.13: Don dep chua sach (container='${LEFT_CONTAINER}', db='${LEFT_DB}')"
fi

log ""
log "============================================================"
log "TONG KET: PASS=${PASS_COUNT} | FAIL=${FAIL_COUNT}"
log "Thoi gian ket thuc: $(date +"%Y-%m-%d %H:%M:%S")"
log "============================================================"

if [ "$FAIL_COUNT" -gt 0 ]; then
  exit 1
fi
exit 0
