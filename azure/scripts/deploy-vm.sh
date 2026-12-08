#!/usr/bin/env bash
set -euo pipefail

# ==============================================================================
# SafeSolo Azure VM Build & Start Script (Hardened Nhom 55 P0-11)
# ==============================================================================

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT_DIR="$(cd "${SCRIPT_DIR}/../.." && pwd)"
COMPOSE_FILE="${ROOT_DIR}/azure/docker-compose.azure.yml"
ENV_FILE="${ROOT_DIR}/azure/.env.azure"

if [[ ! -f "${ENV_FILE}" ]]; then
  echo "[LOI] Khong tim thay ${ENV_FILE}"
  echo "Hay chay: cp ${ROOT_DIR}/azure/.env.azure.example ${ENV_FILE} roi dien cau hinh."
  exit 1
fi

cd "${ROOT_DIR}"

echo "[0/4] Kiem tra pre-flight cac bien bao mat production trong ${ENV_FILE}..."
python3 - "${ENV_FILE}" <<'PY'
import sys

env_path = sys.argv[1]
kv = {}
with open(env_path, "r", encoding="utf-8") as fh:
    for raw in fh:
        line = raw.strip()
        if not line or line.startswith("#") or "=" not in line:
            continue
        k, v = line.split("=", 1)
        kv[k.strip()] = v.strip().strip('"').strip("'")

errors = []
jwt_secret = kv.get("JWT_SECRET", "")
if len(jwt_secret) < 32:
    errors.append("JWT_SECRET phai co it nhat 32 ky tu")

dek_primary = ""
raw_keys = kv.get("DATA_ENCRYPTION_KEYS", "")
if raw_keys:
    first = [seg.strip() for seg in raw_keys.split(";") if seg.strip()]
    if first and "=" in first[0]:
        dek_primary = first[0].split("=", 1)[1].strip()
if not dek_primary:
    dek_primary = kv.get("DATA_ENCRYPTION_KEY", "")

if len(dek_primary) < 32:
    errors.append("DATA_ENCRYPTION_KEY / DATA_ENCRYPTION_KEYS (primary) phai co it nhat 32 ky tu")
if jwt_secret and dek_primary and jwt_secret == dek_primary:
    errors.append("DATA_ENCRYPTION_KEY phai khac JWT_SECRET")

pub_url = kv.get("PUBLIC_WEB_URL", "") or kv.get("WEB_ADMIN_PUBLIC_URL", "")
site_addr = kv.get("SAFESOLO_SITE_ADDRESS", "")
if not pub_url and (not site_addr or site_addr.startswith(":")):
    errors.append("Can cau hinh PUBLIC_WEB_URL hoac SAFESOLO_SITE_ADDRESS (domain)")

cors_origins = kv.get("CORS_ORIGINS", "")
if cors_origins == "*":
    errors.append("CORS_ORIGINS khong duoc de wildcard '*' trong production")

if errors:
    for err in errors:
        print(f"[PREFLIGHT LOI] {err}", file=sys.stderr)
    sys.exit(1)

print("[PREFLIGHT OK] Cac bien bao mat production hop le.")
PY

export BUILD_SHA="${BUILD_SHA:-$(git rev-parse --short HEAD 2>/dev/null || echo unknown)}"
echo "[*] BUILD_SHA=${BUILD_SHA}"

PROFILE_ARGS=()
ENV_PROFILES="$(grep -E '^COMPOSE_PROFILES=' "${ENV_FILE}" | tail -n1 | cut -d= -f2- | tr -d "\"'\r " || true)"
if [[ "${USE_LOCAL_MONGO:-false}" == "true" || "${ENV_PROFILES}" == *"local-mongo"* ]]; then
  PROFILE_ARGS=(--profile local-mongo)
  echo "[*] Che do: MongoDB container cuc bo (--profile local-mongo)"
else
  echo "[*] Che do: MongoDB Atlas / Remote (khuyen nghi cho Standard_B1s 1GB RAM)"
fi

echo "[1/4] Build Docker images (backend, web-admin)..."
docker compose -f "${COMPOSE_FILE}" --env-file "${ENV_FILE}" "${PROFILE_ARGS[@]}" build

echo "[2/4] Dam bao quyen ghi /app/uploads cho non-root USER node..."
docker compose -f "${COMPOSE_FILE}" --env-file "${ENV_FILE}" "${PROFILE_ARGS[@]}" run --rm --no-deps --user root --entrypoint sh backend -c "mkdir -p /app/uploads && chown -R node:node /app/uploads" || true

echo "[3/4] Khoi dong toan bo stack 24/7..."
docker compose -f "${COMPOSE_FILE}" --env-file "${ENV_FILE}" "${PROFILE_ARGS[@]}" up -d --remove-orphans

echo "[4/4] Kiem tra trang thai health (toi da 24 lan x 5s = 120s)..."
HEALTHY=0
for attempt in $(seq 1 24); do
  if docker exec safesolo-backend curl -fsS "http://127.0.0.1:4000/api/health?strict=true" >/dev/null 2>&1; then
    HEALTHY=1
    echo "[OK] safesolo-backend healthy sau lan kiem tra thu ${attempt}!"
    break
  fi
  echo "  ... cho safesolo-backend khoi dong (${attempt}/24)"
  sleep 5
done

docker compose -f "${COMPOSE_FILE}" --env-file "${ENV_FILE}" "${PROFILE_ARGS[@]}" ps

if [[ "${HEALTHY}" -ne 1 ]]; then
  echo "[LOI] safesolo-backend khong healthy sau 120s! Log gan nhat:" >&2
  docker logs safesolo-backend --tail 50 >&2 || true
  exit 1
fi

SITE_ADDR="$(grep -E '^SAFESOLO_SITE_ADDRESS=' "${ENV_FILE}" | tail -n1 | cut -d= -f2- | tr -d "\"'\r " || true)"
if [[ -n "${SITE_ADDR}" && "${SITE_ADDR}" != :* ]]; then
  if curl -fsS --max-time 10 "https://${SITE_ADDR}/api/health" >/dev/null 2>&1; then
    echo "[OK] Public HTTPS endpoint https://${SITE_ADDR}/api/health phan hoi 200!"
  else
    echo "[CANH BAO] Chua truy cap duoc https://${SITE_ADDR}/api/health tu ben trong VM (co the firewall hairpin hoac SSL dang gia han)."
  fi
else
  if curl -fsS --max-time 10 "http://127.0.0.1/api/health" >/dev/null 2>&1; then
    echo "[OK] SafeSolo API dang hoat dong qua Caddy (HTTP)!"
  else
    echo "[CANH BAO] Chua truy cap duoc http://127.0.0.1/api/health qua Caddy."
  fi
fi
