-- ============================================================
-- ASUZ - Module 11: Backup Log Table
-- ============================================================
-- Stores records of all backup/restore operations.
-- Access: it_head (SELECT), app_service (INSERT, SELECT, UPDATE)
-- ============================================================

-- 1. Create backup_log table
CREATE TABLE IF NOT EXISTS backup_log (
    backup_id      SERIAL        PRIMARY KEY,
    backup_type    VARCHAR(20)   NOT NULL CHECK (backup_type IN ('full', 'incremental', 'restore')),
    file_path      TEXT          NOT NULL,
    file_size      BIGINT,
    started_at     TIMESTAMP     NOT NULL DEFAULT CURRENT_TIMESTAMP,
    finished_at    TIMESTAMP,
    status         VARCHAR(20)   NOT NULL DEFAULT 'in_progress' CHECK (status IN ('success', 'failed', 'in_progress')),
    performed_by   INTEGER       REFERENCES users(user_id),
    comment        TEXT
);

-- 2. Index for quick lookups
CREATE INDEX IF NOT EXISTS idx_backup_log_type    ON backup_log (backup_type);
CREATE INDEX IF NOT EXISTS idx_backup_log_status  ON backup_log (status);
CREATE INDEX IF NOT EXISTS idx_backup_log_date    ON backup_log (started_at DESC);

-- 3. Grants
GRANT SELECT, INSERT, UPDATE ON backup_log TO role_app_service;
GRANT SELECT, INSERT, UPDATE ON backup_log TO role_it_head;
GRANT SELECT, INSERT, UPDATE ON backup_log TO role_enterprise_admin;
GRANT USAGE, SELECT ON SEQUENCE backup_log_backup_id_seq TO role_app_service;
GRANT USAGE, SELECT ON SEQUENCE backup_log_backup_id_seq TO role_it_head;
GRANT USAGE, SELECT ON SEQUENCE backup_log_backup_id_seq TO role_enterprise_admin;

-- 4. RLS
ALTER TABLE backup_log ENABLE ROW LEVEL SECURITY;

-- IT head can view, insert, update backup logs
CREATE POLICY backup_log_head_select ON backup_log
    FOR SELECT TO role_it_head
    USING (true);

CREATE POLICY backup_log_head_insert ON backup_log
    FOR INSERT TO role_it_head
    WITH CHECK (true);

CREATE POLICY backup_log_head_update ON backup_log
    FOR UPDATE TO role_it_head
    USING (true)
    WITH CHECK (true);

CREATE POLICY backup_log_admin_select ON backup_log
    FOR SELECT TO role_enterprise_admin
    USING (true);

CREATE POLICY backup_log_admin_insert ON backup_log
    FOR INSERT TO role_enterprise_admin
    WITH CHECK (true);

CREATE POLICY backup_log_admin_update ON backup_log
    FOR UPDATE TO role_enterprise_admin
    USING (true)
    WITH CHECK (true);

-- App service can do everything (called from backend with SET ROLE)
CREATE POLICY backup_log_service_all ON backup_log
    FOR ALL TO role_app_service
    USING (true)
    WITH CHECK (true);

-- Done
SELECT 'backup_log table created successfully' AS result;
