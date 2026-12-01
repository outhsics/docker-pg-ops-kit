# docker-pg-ops-kit

企业级业务系统（Java Spring Boot + React + PostgreSQL + Nginx + Docker / Kubernetes）日常运维巡检、数据库定时备份与恢复校验、零停机蓝绿发布与快速回滚工具集。

> 适用于接手存量企业内部管理系统（ERP / MES / 进销存 / 业务后台）的运维开发工程师，全部脚本遵循 **幂等执行、变更留痕、回滚兜底、校验闭环** 原则。

---

## 核心能力模块

| 模块 | 文件路径 | 解决的真实运维痛点 |
| :--- | :--- | :--- |
| **PostgreSQL 备份与恢复校验** | [scripts/pg-backup-verify.sh](scripts/pg-backup-verify.sh) | 定时逻辑备份（`pg_dump` 压缩 + SHA256 校验）+ 按保留天数自动轮转 + 临时库恢复演练，杜绝「有备份但恢复不了」 |
| **生产环境全链路健康巡检** | [scripts/health-check.sh](scripts/health-check.sh) | 一键巡检 CPU/内存/磁盘水位、关键端口、Docker 容器健康态、Nginx 配置语法、Spring Boot Actuator 与 PostgreSQL 连接数 |
| **零停机发布与一键回滚** | [scripts/blue-green-rollback.sh](scripts/blue-green-rollback.sh) | Nginx 上游蓝绿切换、健康检查通过后切流、异常秒级切回上一稳定版本并保留发布审计日志 |
| **PostgreSQL 慢查询与索引诊断** | [sql/pg-diagnostics.sql](sql/pg-diagnostics.sql) | 排查活跃长事务/锁等待、未使用索引、表膨胀与高频慢 SQL，辅助业务单据查询调优 |
| **Nginx 零停机与代理配置** | [nginx/upstream-zero-downtime.conf](nginx/upstream-zero-downtime.conf) | React SPA 路由回退 + Spring Boot API 反向代理 + 静态资源缓存 + 超时与 502/503 容错兜底 |
| **Kubernetes 部署与探针模板** | [k8s/deployment-probe.yaml](k8s/deployment-probe.yaml) | `startupProbe` / `readinessProbe` / `livenessProbe` + 优雅停机（`preStop`）+ 资源限额与滚动更新策略 |
| **本地/测试环境编排** | [docker-compose.yml](docker-compose.yml) | PostgreSQL 16 + Nginx + 业务应用标准容器编排模板（含 Healthcheck 与数据卷挂载） |

---

## 快速使用

### 1. 日常系统巡检
```bash
chmod +x scripts/*.sh
APP_HEALTH_URL="http://127.0.0.1:8080/actuator/health" ./scripts/health-check.sh
```

### 2. PostgreSQL 定时备份与 SHA256 校验（Crontab 示例：每日 03:00）
```bash
0 3 * * * PGHOST=127.0.0.1 PGUSER=postgres PGDATABASE=erp_prod BACKUP_DIR=/data/backups/pg RETENTION_DAYS=14 /opt/ops/scripts/pg-backup-verify.sh >> /var/log/pg-backup.log 2>&1
```

### 3. 蓝绿切流与异常回滚
```bash
# 切换至新版本端口 8082（自动先做健康检查，不通过绝不切流）
./scripts/blue-green-rollback.sh switch 8082

# 发现线上异常，1 秒切回上一稳定版本
./scripts/blue-green-rollback.sh rollback
```

---

## 生产变更安全清单（SOP）
1. **数据库变更前**：必须先执行 `pg-backup-verify.sh` 留存快照，索引变更优先使用 `CREATE INDEX CONCURRENTLY` 避免锁表。
2. **发布前核验**：检查磁盘剩余空间 ≥ 20%，确认回滚镜像 Tag / 上一端口状态就绪。
3. **发布后观察**：连续巡检 10 分钟（HTTP 5xx 率、应用 ERROR 日志、PostgreSQL 锁等待与连接数），确认无异常再归档变更记录。
