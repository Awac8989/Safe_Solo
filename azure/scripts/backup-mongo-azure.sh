#!/usr/bin/env bash
set -euo pipefail

# ==============================================================================
# SafeSolo Daily MongoDB Backup -> Azure Blob Storage (container: backups)
# Them vao crontab tren Azure VM de backup luc 02:00 sang moi ngay:
#   0 2 * * * /opt/safesolo/azure/scripts/backup-mongo-azure.sh >> /var/log/safesolo-backup.log 2>&1
# ==============================================================================

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT_DIR="$(cd "${SCRIPT_DIR}/../.." && pwd)"
ENV_FILE="${ROOT_DIR}/azure/.env.azure"

if [[ -f "${ENV_FILE}" ]]; then
  while IFS= read -r line || [[ -n "$line" ]]; do
    line="${line%$'\r'}"
    [[ -z "$line" || "$line" == \#* || "$line" != *=* ]] && continue
    key="${line%%=*}"
    val="${line#*=}"
    export "${key}=${val}"
  done < "${ENV_FILE}"
fi

if [[ -z "${AZURE_STORAGE_CONNECTION_STRING:-}" && ( -z "${AZURE_STORAGE_ACCOUNT_NAME:-}" || -z "${AZURE_STORAGE_ACCOUNT_KEY:-}" ) ]]; then
  echo "[BO QUA] Chua cau hinh AZURE_STORAGE_CONNECTION_STRING trong azure/.env.azure"
  exit 0
fi

TIMESTAMP="$(date +%Y%m%d_%H%M%S)"
ARCHIVE_NAME="safesolo-mongo-${TIMESTAMP}.archive.gz"
TMP_EXPORT="/tmp/safesolo-export-${TIMESTAMP}"
BACKUP_FILE="/tmp/${ARCHIVE_NAME}"

echo "[$(date -Iseconds)] Bat dau backup MongoDB..."
if docker ps --format '{{.Names}}' | grep -qx 'safesolo-mongo'; then
  docker exec safesolo-mongo mongodump --db "${MONGODB_DB_NAME:-Safesolo}" --archive --gzip > "${BACKUP_FILE}"
elif [[ -n "${MONGODB_URI:-}" ]]; then
  ARCHIVE_NAME="safesolo-mongo-${TIMESTAMP}.tar.gz"
  BACKUP_FILE="/tmp/${ARCHIVE_NAME}"
  docker exec safesolo-backend node /app/scripts/migrateMongoToCloud.js --export --source "${MONGODB_URI}" --out "/tmp/export-${TIMESTAMP}"
  docker cp "safesolo-backend:/tmp/export-${TIMESTAMP}" "${TMP_EXPORT}"
  docker exec safesolo-backend rm -rf "/tmp/export-${TIMESTAMP}"
  tar -czf "${BACKUP_FILE}" -C /tmp "safesolo-export-${TIMESTAMP}"
  rm -rf "${TMP_EXPORT}"
else
  echo "[LOI] Khong tim thay nguon MongoDB de backup."
  exit 1
fi

docker cp "${BACKUP_FILE}" "safesolo-backend:/tmp/${ARCHIVE_NAME}"
docker exec safesolo-backend node -e "
  const s = require('/app/src/services/storageService');
  s.uploadBackupToBlob('/tmp/${ARCHIVE_NAME}', '${ARCHIVE_NAME}', 'backups')
    .then(url => { console.log('[OK] Backup uploaded:', url); })
    .catch(e => { console.error(e); process.exit(1); });
"
docker exec safesolo-backend rm -f "/tmp/${ARCHIVE_NAME}"
rm -f "${BACKUP_FILE}"
echo "[$(date -Iseconds)] Backup len Azure Blob Storage thanh cong!"
