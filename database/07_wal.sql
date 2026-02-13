-- ============================================================
-- ASUZ - Module 5: WAL Configuration and Archiving
-- File: 07_wal.sql
-- Description: WAL journal configuration check, archive directory,
--              verification queries, documentation
-- Execute after: 06_auth.sql
-- ============================================================

-- ============================================================
-- 1. VERIFICATION: Current WAL Settings
-- ============================================================

-- Display current settings
SELECT name, setting, unit, category
FROM pg_settings
WHERE name IN (
    'wal_level',
    'archive_mode',
    'archive_command',
    'archive_timeout',
    'max_wal_senders',
    'max_replication_slots',
    'wal_keep_size',
    'wal_segment_size',
    'min_wal_size',
    'max_wal_size',
    'checkpoint_timeout',
    'checkpoint_completion_target',
    'wal_compression',
    'wal_buffers',
    'full_page_writes',
    'wal_log_hints'
)
ORDER BY name;

-- Current WAL position
SELECT pg_current_wal_lsn() AS current_wal_lsn,
       pg_walfile_name(pg_current_wal_lsn()) AS current_wal_file,
       pg_wal_lsn_diff(pg_current_wal_lsn(), '0/0') AS total_wal_bytes;

-- WAL statistics
SELECT * FROM pg_stat_wal;

-- ============================================================
-- 2. FUNCTION: WAL Status Report
-- ============================================================

CREATE OR REPLACE FUNCTION get_wal_status()
RETURNS TABLE (
    parameter   TEXT,
    value       TEXT,
    description TEXT
) AS $$
BEGIN
    RETURN QUERY
    SELECT 'wal_level'::TEXT,
           current_setting('wal_level'),
           'WAL logging level (minimal/replica/logical)'::TEXT;

    RETURN QUERY
    SELECT 'archive_mode'::TEXT,
           current_setting('archive_mode'),
           'Whether WAL archiving is enabled'::TEXT;

    RETURN QUERY
    SELECT 'archive_command'::TEXT,
           current_setting('archive_command'),
           'Shell command for archiving WAL segments'::TEXT;

    RETURN QUERY
    SELECT 'max_wal_senders'::TEXT,
           current_setting('max_wal_senders'),
           'Maximum number of WAL sender processes'::TEXT;

    RETURN QUERY
    SELECT 'wal_keep_size'::TEXT,
           current_setting('wal_keep_size'),
           'Minimum WAL kept in pg_wal (MB)'::TEXT;

    RETURN QUERY
    SELECT 'wal_compression'::TEXT,
           current_setting('wal_compression'),
           'WAL compression algorithm'::TEXT;

    RETURN QUERY
    SELECT 'current_wal_lsn'::TEXT,
           pg_current_wal_lsn()::TEXT,
           'Current WAL write position'::TEXT;

    RETURN QUERY
    SELECT 'current_wal_file'::TEXT,
           pg_walfile_name(pg_current_wal_lsn()),
           'Current WAL segment filename'::TEXT;

    RETURN QUERY
    SELECT 'checkpoint_timeout'::TEXT,
           current_setting('checkpoint_timeout'),
           'Maximum time between automatic checkpoints'::TEXT;

    RETURN QUERY
    SELECT 'full_page_writes'::TEXT,
           current_setting('full_page_writes'),
           'Write full pages to WAL after checkpoint (crash safety)'::TEXT;
END;
$$ LANGUAGE plpgsql SECURITY DEFINER;

COMMENT ON FUNCTION get_wal_status()
    IS 'Returns current WAL configuration and status for monitoring';

REVOKE ALL ON FUNCTION get_wal_status() FROM PUBLIC;
GRANT EXECUTE ON FUNCTION get_wal_status() TO role_it_head;
GRANT EXECUTE ON FUNCTION get_wal_status() TO role_app_service;

-- ============================================================
-- 3. FUNCTION: WAL Archive Statistics
-- ============================================================

CREATE OR REPLACE FUNCTION get_archive_status()
RETURNS TABLE (
    parameter   TEXT,
    value       TEXT
) AS $$
BEGIN
    RETURN QUERY
    SELECT 'archived_count'::TEXT,
           archived_count::TEXT
    FROM pg_stat_archiver;

    RETURN QUERY
    SELECT 'last_archived_wal'::TEXT,
           COALESCE(last_archived_wal, 'none')
    FROM pg_stat_archiver;

    RETURN QUERY
    SELECT 'last_archived_time'::TEXT,
           COALESCE(last_archived_time::TEXT, 'never')
    FROM pg_stat_archiver;

    RETURN QUERY
    SELECT 'failed_count'::TEXT,
           failed_count::TEXT
    FROM pg_stat_archiver;

    RETURN QUERY
    SELECT 'last_failed_wal'::TEXT,
           COALESCE(last_failed_wal, 'none')
    FROM pg_stat_archiver;

    RETURN QUERY
    SELECT 'last_failed_time'::TEXT,
           COALESCE(last_failed_time::TEXT, 'never')
    FROM pg_stat_archiver;
END;
$$ LANGUAGE plpgsql SECURITY DEFINER;

COMMENT ON FUNCTION get_archive_status()
    IS 'Returns WAL archiver statistics for monitoring';

REVOKE ALL ON FUNCTION get_archive_status() FROM PUBLIC;
GRANT EXECUTE ON FUNCTION get_archive_status() TO role_it_head;
GRANT EXECUTE ON FUNCTION get_archive_status() TO role_app_service;

-- ============================================================
-- 4. VIEW: WAL Activity Monitoring
-- ============================================================

CREATE OR REPLACE VIEW v_wal_activity AS
SELECT
    pg_current_wal_lsn()                          AS current_lsn,
    pg_walfile_name(pg_current_wal_lsn())         AS current_file,
    pg_wal_lsn_diff(
        pg_current_wal_lsn(), '0/0'
    )                                             AS total_wal_bytes,
    (SELECT count(*) FROM pg_ls_waldir())         AS wal_files_count,
    (SELECT sum(size) FROM pg_ls_waldir())        AS wal_total_size_bytes,
    (SELECT setting FROM pg_settings
     WHERE name = 'archive_mode')                 AS archive_mode,
    (SELECT archived_count FROM pg_stat_archiver) AS archived_count,
    (SELECT failed_count FROM pg_stat_archiver)   AS archive_failed_count;

COMMENT ON VIEW v_wal_activity
    IS 'Real-time WAL activity: position, file count, archive status';

GRANT SELECT ON v_wal_activity TO role_it_head;
GRANT SELECT ON v_wal_activity TO role_app_service;

-- ============================================================
-- 5. SHOW RESULTS
-- ============================================================

-- Final check
SELECT * FROM get_wal_status();
