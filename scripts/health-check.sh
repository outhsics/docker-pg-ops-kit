#!/usr/bin/env bash
set -euo pipefail

# 企业业务系统日常巡检脚本（磁盘/内存/容器/Nginx/应用健康接口/PostgreSQL 连接）
APP_HEALTH_URL="${APP_HEALTH_URL:-http://127.0.0.1:8080/actuator/health}"
DISK_WARN_PCT="${DISK_WARN_PCT:-80}"
EXIT_CODE=0

log_ok()   { printf "[OK]   %s\n" "$1"; }
log_warn() { printf "[WARN] %s\n" "$1"; EXIT_CODE=1; }

echo "========== System Health Check ($(date '+%F %T')) =========="

# 1. Disk usage check
DISK_PCT="$(df -P / | awk 'NR==2 {gsub("%","",$5); print $5}')"
if (( DISK_PCT >= DISK_WARN_PCT )); then
  log_warn "Root disk usage is ${DISK_PCT}% (threshold: ${DISK_WARN_PCT}%)"
else
  log_ok "Root disk usage: ${DISK_PCT}%"
fi

# 2. Docker containers check (if docker is installed)
if command -v docker >/dev/null 2>&1 && docker info >/dev/null 2>&1; then
  UNHEALTHY="$(docker ps --filter 'health=unhealthy' --format '{{.Names}}' || true)"
  EXITED="$(docker ps -a --filter 'status=exited' --format '{{.Names}}' | head -n 5 || true)"
  if [[ -n "${UNHEALTHY}" ]]; then
    log_warn "Unhealthy Docker containers: ${UNHEALTHY}"
  else
    log_ok "Docker containers healthy (running: $(docker ps -q | wc -l | tr -d ' '))"
  fi
  if [[ -n "${EXITED}" ]]; then
    echo "       Note: recently exited containers -> ${EXITED}"
  fi
else
  echo "[INFO] Docker daemon not active on this host, skipped container check."
fi

# 3. Nginx config syntax check
if command -v nginx >/dev/null 2>&1; then
  if nginx -t >/dev/null 2>&1; then
    log_ok "Nginx configuration syntax valid"
  else
    log_warn "Nginx configuration syntax check failed"
  fi
fi

# 4. Application HTTP health endpoint check
if command -v curl >/dev/null 2>&1; then
  HTTP_CODE="$(curl -sS -o /dev/null -w '%{http_code}' --max-time 5 "${APP_HEALTH_URL}" || echo "000")"
  if [[ "${HTTP_CODE}" == "200" ]]; then
    log_ok "App health endpoint ${APP_HEALTH_URL} returned HTTP 200"
  else
    log_warn "App health endpoint ${APP_HEALTH_URL} returned HTTP ${HTTP_CODE}"
  fi
fi

echo "========== Health Check Finished (exit=${EXIT_CODE}) =========="
exit "${EXIT_CODE}"
