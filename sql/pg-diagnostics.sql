-- PostgreSQL 生产环境高频诊断 SQL（锁等待 / 长事务 / 慢查询 / 索引命中率 / 表膨胀）

-- 1. 查看当前活跃且执行超过 3 秒的慢查询与锁等待
SELECT
  pid,
  usename,
  state,
  wait_event_type,
  wait_event,
  now() - query_start AS duration,
  left(query, 200) AS query_snippet
FROM pg_stat_activity
WHERE state <> 'idle'
  AND now() - query_start > interval '3 seconds'
ORDER BY duration DESC;

-- 2. 查看阻塞链（谁锁住了谁）
SELECT
  blocked.pid AS blocked_pid,
  blocked.usename AS blocked_user,
  blocking.pid AS blocking_pid,
  blocking.usename AS blocking_user,
  left(blocked.query, 120) AS blocked_query,
  left(blocking.query, 120) AS blocking_query
FROM pg_stat_activity blocked
JOIN pg_stat_activity blocking
  ON blocking.pid = ANY(pg_blocking_pids(blocked.pid));

-- 3. 检查缓存命中率（正常生产环境应 > 99%）
SELECT
  sum(heap_blks_read) AS heap_read,
  sum(heap_blks_hit)  AS heap_hit,
  round(sum(heap_blks_hit) * 100.0 / NULLIF(sum(heap_blks_hit) + sum(heap_blks_read), 0), 2) AS hit_ratio_pct
FROM pg_statio_user_tables;

-- 4. 排查大表顺序扫描过多（疑似缺失索引）
SELECT
  schemaname,
  relname AS table_name,
  seq_scan,
  idx_scan,
  n_live_tup,
  pg_size_pretty(pg_total_relation_size(relid)) AS total_size
FROM pg_stat_user_tables
WHERE n_live_tup > 10000
ORDER BY seq_scan DESC
LIMIT 20;

-- 5. 查看表死元组比例（评估是否需要 VACUUM ANALYZE）
SELECT
  relname AS table_name,
  n_live_tup,
  n_dead_tup,
  round(n_dead_tup * 100.0 / NULLIF(n_live_tup + n_dead_tup, 0), 2) AS dead_pct,
  last_autovacuum
FROM pg_stat_user_tables
WHERE n_dead_tup > 1000
ORDER BY dead_pct DESC
LIMIT 20;
