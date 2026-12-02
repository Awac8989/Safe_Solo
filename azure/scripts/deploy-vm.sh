#!/usr/bin/env bash
set -euo pipefail

# ==============================================================================
# SafeSolo Azure VM Build & Start Script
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

PROFILE_ARGS=()
if [[ "${USE_LOCAL_MONGO:-false}" == "true" ]]; then
  PROFILE_ARGS=(--profile local-mongo)
  echo "[*] Che do: MongoDB container cuc bo (--profile local-mongo)"
else
  echo "[*] Che do: MongoDB Atlas / Remote (khuyen nghi cho Standard_B1s 1GB RAM)"
fi

echo "[1/3] Build Docker images (backend, web-admin)..."
docker compose -f "${COMPOSE_FILE}" --env-file "${ENV_FILE}" "${PROFILE_ARGS[@]}" build

echo "[2/3] Khoi dong toan bo stack 24/7..."
docker compose -f "${COMPOSE_FILE}" --env-file "${ENV_FILE}" "${PROFILE_ARGS[@]}" up -d --remove-orphans

echo "[3/3] Kiem tra trang thai health..."
sleep 5
docker compose -f "${COMPOSE_FILE}" --env-file "${ENV_FILE}" "${PROFILE_ARGS[@]}" ps

if curl -fsS http://127.0.0.1/api/health >/dev/null 2>&1; then
  echo "[OK] SafeSolo API dang hoat dong qua Caddy!"
else
  echo "[CANH BAO] Chua truy cap duoc http://127.0.0.1/api/health (co the Caddy dang xin SSL hoac container dang khoi dong)."
  echo "Xem log bang lenh: docker compose -f azure/docker-compose.azure.yml logs -f --tail=50"
fi
