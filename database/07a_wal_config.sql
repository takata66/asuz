-- ============================================================
-- ASUZ - Module 5: WAL Configuration Changes
-- File: 07a_wal_config.sql
-- Description: ALTER SYSTEM commands to configure WAL archiving
-- IMPORTANT: Requires PostgreSQL restart after execution!
-- ============================================================

-- ============================================================
-- 1. WAL Level (already 'replica' by default in PG18)
-- ============================================================
-- wal_level = replica enables:
--   - Physical replication (streaming)
--   - WAL archiving for PITR (Point-In-Time Recovery)
--   - pg_basebackup support
-- No change needed (already set).

-- ============================================================
-- 2. Enable Archive Mode
-- ============================================================
ALTER SYSTEM SET archive_mode = 'on';

-- ============================================================
-- 3. Archive Command (Windows)
-- Copies completed WAL segments to archive directory.
-- %p = full path to WAL file, %f = filename only
-- ============================================================
ALTER SYSTEM SET archive_command = 'copy "%p" "C:\\pg_wal_archive\\%f"';

-- ============================================================
-- 4. Archive Timeout (force archive every 5 min even if not full)
-- Ensures WAL data is archived within 5 minutes in low-activity periods.
-- ============================================================
ALTER SYSTEM SET archive_timeout = '300';

-- ============================================================
-- 5. WAL Retention
-- Keep at least 1GB of WAL in pg_wal for safety
-- ============================================================
ALTER SYSTEM SET wal_keep_size = '1024';

-- ============================================================
-- 6. WAL Compression (save disk space)
-- ============================================================
ALTER SYSTEM SET wal_compression = 'lz4';

-- ============================================================
-- 7. Checkpoint tuning for better write performance
-- ============================================================
-- Spread checkpoint writes over 90% of checkpoint interval
ALTER SYSTEM SET checkpoint_completion_target = '0.9';

-- ============================================================
-- 8. Verify changes in postgresql.auto.conf
-- ============================================================
SELECT name, setting, pending_restart
FROM pg_settings
WHERE name IN ('archive_mode', 'archive_command', 'archive_timeout',
               'wal_keep_size', 'wal_compression', 'checkpoint_completion_target')
ORDER BY name;

-- ============================================================
-- NOTE: After running this script, you MUST:
-- 1. Create archive directory: mkdir C:\pg_wal_archive
-- 2. Restart PostgreSQL: pg_ctl restart -D "C:/Program Files/PostgreSQL/18/data"
-- 3. Verify: SELECT * FROM get_wal_status();
-- ============================================================
