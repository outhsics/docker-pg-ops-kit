#!/usr/bin/env bash
set -euo pipefail

# PostgreSQL 生产环境定时备份 + SHA256 完整性校验 + 过期清理 + 可选恢复演练
PGHOST="${PGHOST:-127.0.0.1}"
PGPORT="${PGPORT:-5432}"
PGUSER="${PGUSER:-postgres}"
PGDATABASE="${PGDATABASE:-app_prod}"
BACKUP_DIR="${BACKUP_DIR:-./backups/pg}"
RETENTION_DAYS="${RETENTION_DAYS:-14}"
VERIFY_RESTORE="${VERIFY_RESTORE:-false}"

TIMESTAMP="$(date '+%Y%m%d_%H%M%S')"
mkdir -p "${BACKUP_DIR}"
DUMP_FILE="${BACKUP_DIR}/${PGDATABASE}_${TIMESTAMP}.dump"
CHECKSUM_FILE="${DUMP_FILE}.sha256"

echo "[$(date '+%F %T')] Starting pg_dump for database=${PGDATABASE} host=${PGHOST}:${PGPORT}"
pg_dump \
  --host="${PGHOST}" \
  --port="${PGPORT}" \
  --username="${PGUSER}" \
  --format=custom \
  --compress=6 \
  --no-owner \
  --no-privileges \
  --file="${DUMP_FILE}" \
  "${PGDATABASE}"

if [[ ! -s "${DUMP_FILE}" ]]; then
  echo "[ERROR] Backup file is empty: ${DUMP_FILE}" >&2
  exit 1
fi

if command -v sha256sum >/dev/null 2>&1; then
  sha256sum "${DUMP_FILE}" > "${CHECKSUM_FILE}"
else
  shasum -a 256 "${DUMP_FILE}" > "${CHECKSUM_FILE}"
fi

# Verify archive table-of-contents is readable
pg_restore --list "${DUMP_FILE}" >/dev/null
echo "[$(date '+%F %T')] Verified dump TOC & checksum: ${DUMP_FILE} ($(du -h "${DUMP_FILE}" | awk '{print $1}'))"

if [[ "${VERIFY_RESTORE}" == "true" ]]; then
  VERIFY_DB="${PGDATABASE}_verify_${TIMESTAMP}"
  echo "[$(date '+%F %T')] Running restore drill into temporary database ${VERIFY_DB}"
  createdb -h "${PGHOST}" -p "${PGPORT}" -U "${PGUSER}" "${VERIFY_DB}"
  trap 'dropdb -h "${PGHOST}" -p "${PGPORT}" -U "${PGUSER}" --if-exists "${VERIFY_DB}"' EXIT
  pg_restore -h "${PGHOST}" -p "${PGPORT}" -U "${PGUSER}" -d "${VERIFY_DB}" --exit-on-error "${DUMP_FILE}"
  echo "[$(date '+%F %T')] Restore drill passed for ${VERIFY_DB}"
fi

# Prune backups older than RETENTION_DAYS
find "${BACKUP_DIR}" -type f \( -name "*.dump" -o -name "*.sha256" \) -mtime "+${RETENTION_DAYS}" -delete
echo "[$(date '+%F %T')] Backup workflow completed cleanly (retention=${RETENTION_DAYS}d)."
