#!/usr/bin/env bash
set -euo pipefail

# Nginx 蓝绿切流与秒级回滚脚本（切流前强制健康检查，失败绝不切流）
ACTION="${1:-}"
TARGET_PORT="${2:-}"
UPSTREAM_CONF="${UPSTREAM_CONF:-/etc/nginx/conf.d/app-upstream.inc}"
STATE_FILE="${STATE_FILE:-/var/tmp/app-upstream.last_port}"
HEALTH_PATH="${HEALTH_PATH:-/actuator/health}"

usage() {
  echo "Usage: $0 switch <port> | rollback"
  exit 1
}

check_port_health() {
  local port="$1"
  local code
  code="$(curl -sS -o /dev/null -w '%{http_code}' --max-time 5 "http://127.0.0.1:${port}${HEALTH_PATH}" || echo "000")"
  if [[ "${code}" != "200" ]]; then
    echo "[ABORT] Target port ${port} health check failed (HTTP ${code}). Upstream untouched." >&2
    exit 1
  fi
}

apply_upstream() {
  local new_port="$1"
  local current_port=""
  if [[ -f "${UPSTREAM_CONF}" ]]; then
    current_port="$(grep -Eo '127\.0\.0\.1:[0-9]+' "${UPSTREAM_CONF}" | head -n 1 | cut -d: -f2 || true)"
  fi

  check_port_health "${new_port}"

  if [[ -n "${current_port}" && "${current_port}" != "${new_port}" ]]; then
    echo "${current_port}" > "${STATE_FILE}"
  fi

  cat > "${UPSTREAM_CONF}" <<EOF
# Managed by blue-green-rollback.sh at $(date '+%F %T')
upstream app_backend {
    server 127.0.0.1:${new_port} max_fails=3 fail_timeout=15s;
    keepalive 32;
}
EOF

  nginx -t
  nginx -s reload
  echo "[OK] Switched Nginx upstream -> 127.0.0.1:${new_port} (previous=${current_port:-none})"
}

case "${ACTION}" in
  switch)
    [[ -n "${TARGET_PORT}" ]] || usage
    apply_upstream "${TARGET_PORT}"
    ;;
  rollback)
    if [[ ! -f "${STATE_FILE}" ]]; then
      echo "[ERROR] No previous port recorded in ${STATE_FILE}" >&2
      exit 1
    fi
    PREV_PORT="$(cat "${STATE_FILE}")"
    echo "[ROLLBACK] Restoring upstream to previous stable port ${PREV_PORT}"
    apply_upstream "${PREV_PORT}"
    ;;
  *)
    usage
    ;;
esac
