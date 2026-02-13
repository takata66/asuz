-- ============================================================
-- ASUZ - Module 6: Audit System (SUBD-level)
-- File: 08_audit.sql
-- Description:
--   - Partitioned audit_log table (by month, RANGE)
--   - Universal trigger function fn_audit_trigger()
--   - Triggers on 14 critical tables
--   - View v_audit_report with user names
--   - Partition management functions (create/drop)
--   - RBAC: it_head reads audit, app_service writes
-- Execute after: 07_wal.sql
-- ============================================================

-- ============================================================
-- 1. PARTITIONED AUDIT TABLE
-- ============================================================

CREATE TABLE audit_log (
    audit_id     BIGSERIAL,
    table_name   VARCHAR(100)  NOT NULL,
    operation    VARCHAR(10)   NOT NULL,   -- INSERT, UPDATE, DELETE
    row_id       INTEGER,
    old_data     JSONB,
    new_data     JSONB,
    changed_by   INTEGER,
    changed_at   TIMESTAMPTZ   NOT NULL DEFAULT CURRENT_TIMESTAMP,
    ip_address   VARCHAR(45),
    session_id   UUID,

    CONSTRAINT chk_audit_operation CHECK (operation IN ('INSERT','UPDATE','DELETE'))
) PARTITION BY RANGE (changed_at);

COMMENT ON TABLE audit_log IS 'Partitioned audit log: tracks INSERT/UPDATE/DELETE on critical tables';

-- ============================================================
-- 2. CREATE INITIAL PARTITIONS (current + next 2 months)
-- ============================================================

CREATE TABLE audit_log_2026_01 PARTITION OF audit_log
    FOR VALUES FROM ('2026-01-01') TO ('2026-02-01');

CREATE TABLE audit_log_2026_02 PARTITION OF audit_log
    FOR VALUES FROM ('2026-02-01') TO ('2026-03-01');

CREATE TABLE audit_log_2026_03 PARTITION OF audit_log
    FOR VALUES FROM ('2026-03-01') TO ('2026-04-01');

CREATE TABLE audit_log_2026_04 PARTITION OF audit_log
    FOR VALUES FROM ('2026-04-01') TO ('2026-05-01');

CREATE TABLE audit_log_2026_05 PARTITION OF audit_log
    FOR VALUES FROM ('2026-05-01') TO ('2026-06-01');

CREATE TABLE audit_log_2026_06 PARTITION OF audit_log
    FOR VALUES FROM ('2026-06-01') TO ('2026-07-01');

CREATE TABLE audit_log_default PARTITION OF audit_log DEFAULT;

-- ============================================================
-- 3. INDEXES ON AUDIT TABLE
-- ============================================================

CREATE INDEX idx_audit_table_name ON audit_log (table_name);
CREATE INDEX idx_audit_operation ON audit_log (operation);
CREATE INDEX idx_audit_changed_at ON audit_log (changed_at);
CREATE INDEX idx_audit_changed_by ON audit_log (changed_by);
CREATE INDEX idx_audit_row_id ON audit_log (row_id);
CREATE INDEX idx_audit_session_id ON audit_log (session_id);
CREATE INDEX idx_audit_table_op ON audit_log (table_name, operation);

-- ============================================================
-- 4. RBAC FOR AUDIT TABLE
-- ============================================================

-- Service role: full access (triggers write under this context)
GRANT SELECT, INSERT ON audit_log TO role_app_service;
GRANT USAGE, SELECT ON SEQUENCE audit_log_audit_id_seq TO role_app_service;

-- IT head: read-only for audit review
GRANT SELECT ON audit_log TO role_it_head;

-- Enterprise admin: read-only for reports
GRANT SELECT ON audit_log TO role_enterprise_admin;

-- No access for customer / it_specialist
REVOKE ALL ON audit_log FROM role_customer;
REVOKE ALL ON audit_log FROM role_it_specialist;

-- ============================================================
-- 5. UNIVERSAL TRIGGER FUNCTION
-- ============================================================

CREATE OR REPLACE FUNCTION fn_audit_trigger()
RETURNS TRIGGER AS $$
DECLARE
    v_user_id    INTEGER;
    v_ip         VARCHAR(45);
    v_session    UUID;
    v_row_id     INTEGER;
    v_old_data   JSONB := NULL;
    v_new_data   JSONB := NULL;
BEGIN
    -- Read session context (set by application middleware)
    BEGIN
        v_user_id := current_setting('app.current_user_id', true)::INTEGER;
    EXCEPTION WHEN OTHERS THEN
        v_user_id := NULL;
    END;

    BEGIN
        v_ip := current_setting('app.client_ip', true);
    EXCEPTION WHEN OTHERS THEN
        v_ip := NULL;
    END;

    BEGIN
        v_session := current_setting('app.session_id', true)::UUID;
    EXCEPTION WHEN OTHERS THEN
        v_session := NULL;
    END;

    -- Determine row_id and data based on operation
    IF TG_OP = 'DELETE' THEN
        v_old_data := to_jsonb(OLD);
        v_new_data := NULL;
        -- Try to extract primary key
        BEGIN
            v_row_id := (to_jsonb(OLD) ->> TG_ARGV[0])::INTEGER;
        EXCEPTION WHEN OTHERS THEN
            v_row_id := NULL;
        END;
    ELSIF TG_OP = 'INSERT' THEN
        v_old_data := NULL;
        v_new_data := to_jsonb(NEW);
        BEGIN
            v_row_id := (to_jsonb(NEW) ->> TG_ARGV[0])::INTEGER;
        EXCEPTION WHEN OTHERS THEN
            v_row_id := NULL;
        END;
    ELSIF TG_OP = 'UPDATE' THEN
        v_old_data := to_jsonb(OLD);
        v_new_data := to_jsonb(NEW);
        BEGIN
            v_row_id := (to_jsonb(NEW) ->> TG_ARGV[0])::INTEGER;
        EXCEPTION WHEN OTHERS THEN
            v_row_id := NULL;
        END;
    END IF;

    -- Exclude password_hash and salt from audit data (security)
    IF TG_TABLE_NAME = 'users' THEN
        v_old_data := v_old_data - 'password_hash' - 'salt';
        v_new_data := v_new_data - 'password_hash' - 'salt';
    END IF;

    -- Insert audit record
    INSERT INTO audit_log (table_name, operation, row_id, old_data, new_data,
                           changed_by, ip_address, session_id)
    VALUES (TG_TABLE_NAME, TG_OP, v_row_id, v_old_data, v_new_data,
            v_user_id, v_ip, v_session);

    -- Return appropriate value
    IF TG_OP = 'DELETE' THEN
        RETURN OLD;
    ELSE
        RETURN NEW;
    END IF;
END;
$$ LANGUAGE plpgsql SECURITY DEFINER;

COMMENT ON FUNCTION fn_audit_trigger()
    IS 'Universal audit trigger: logs INSERT/UPDATE/DELETE with old/new JSONB data, user context, excludes password fields';

-- ============================================================
-- 6. CREATE TRIGGERS ON CRITICAL TABLES
-- ============================================================

-- Users (excluding password changes from data, handled above)
CREATE TRIGGER trg_audit_users
    AFTER INSERT OR UPDATE OR DELETE ON users
    FOR EACH ROW EXECUTE FUNCTION fn_audit_trigger('user_id');

-- Requests
CREATE TRIGGER trg_audit_requests
    AFTER INSERT OR UPDATE OR DELETE ON requests
    FOR EACH ROW EXECUTE FUNCTION fn_audit_trigger('request_id');

-- Tasks
CREATE TRIGGER trg_audit_tasks
    AFTER INSERT OR UPDATE OR DELETE ON tasks
    FOR EACH ROW EXECUTE FUNCTION fn_audit_trigger('task_id');

-- Status history
CREATE TRIGGER trg_audit_status_history
    AFTER INSERT OR UPDATE OR DELETE ON status_history
    FOR EACH ROW EXECUTE FUNCTION fn_audit_trigger('history_id');

-- Assignment log
CREATE TRIGGER trg_audit_assignment_log
    AFTER INSERT OR UPDATE OR DELETE ON assignment_log
    FOR EACH ROW EXECUTE FUNCTION fn_audit_trigger('assignment_id');

-- Work logs
CREATE TRIGGER trg_audit_work_logs
    AFTER INSERT OR UPDATE OR DELETE ON work_logs
    FOR EACH ROW EXECUTE FUNCTION fn_audit_trigger('work_log_id');

-- Quality reviews
CREATE TRIGGER trg_audit_quality_reviews
    AFTER INSERT OR UPDATE OR DELETE ON quality_reviews
    FOR EACH ROW EXECUTE FUNCTION fn_audit_trigger('review_id');

-- SLA rules
CREATE TRIGGER trg_audit_sla_rules
    AFTER INSERT OR UPDATE OR DELETE ON sla_rules
    FOR EACH ROW EXECUTE FUNCTION fn_audit_trigger('sla_id');

-- Materials
CREATE TRIGGER trg_audit_materials
    AFTER INSERT OR UPDATE OR DELETE ON materials
    FOR EACH ROW EXECUTE FUNCTION fn_audit_trigger('material_id');

-- Materials logs
CREATE TRIGGER trg_audit_materials_logs
    AFTER INSERT OR UPDATE OR DELETE ON materials_logs
    FOR EACH ROW EXECUTE FUNCTION fn_audit_trigger('materials_log_id');

-- User roles
CREATE TRIGGER trg_audit_user_roles
    AFTER INSERT OR UPDATE OR DELETE ON user_roles
    FOR EACH ROW EXECUTE FUNCTION fn_audit_trigger('user_id');

-- Clarification requests
CREATE TRIGGER trg_audit_clarification_requests
    AFTER INSERT OR UPDATE OR DELETE ON clarification_requests
    FOR EACH ROW EXECUTE FUNCTION fn_audit_trigger('clarification_id');

-- Employees
CREATE TRIGGER trg_audit_employees
    AFTER INSERT OR UPDATE OR DELETE ON employees
    FOR EACH ROW EXECUTE FUNCTION fn_audit_trigger('employee_id');

-- Sessions (login/logout tracking)
CREATE TRIGGER trg_audit_sessions
    AFTER INSERT OR UPDATE OR DELETE ON sessions
    FOR EACH ROW EXECUTE FUNCTION fn_audit_trigger('session_id');

-- ============================================================
-- 7. VIEW: Audit Report with User Names
-- ============================================================

CREATE OR REPLACE VIEW v_audit_report AS
SELECT
    a.audit_id,
    a.table_name,
    a.operation,
    a.row_id,
    a.changed_at,
    a.changed_by AS user_id,
    COALESCE(u.last_name || ' ' || u.first_name, 'SYSTEM') AS user_name,
    u.login,
    a.ip_address,
    a.session_id,
    a.old_data,
    a.new_data
FROM audit_log a
LEFT JOIN users u ON u.user_id = a.changed_by
ORDER BY a.changed_at DESC;

COMMENT ON VIEW v_audit_report
    IS 'Audit report with user names, ordered by date desc';

GRANT SELECT ON v_audit_report TO role_it_head;
GRANT SELECT ON v_audit_report TO role_enterprise_admin;
GRANT SELECT ON v_audit_report TO role_app_service;

-- ============================================================
-- 8. VIEW: Audit Summary (aggregated stats)
-- ============================================================

CREATE OR REPLACE VIEW v_audit_summary AS
SELECT
    table_name,
    operation,
    COUNT(*)                          AS total_operations,
    COUNT(DISTINCT changed_by)        AS unique_users,
    MIN(changed_at)                   AS first_at,
    MAX(changed_at)                   AS last_at
FROM audit_log
GROUP BY table_name, operation
ORDER BY table_name, operation;

COMMENT ON VIEW v_audit_summary
    IS 'Aggregated audit statistics by table and operation';

GRANT SELECT ON v_audit_summary TO role_it_head;
GRANT SELECT ON v_audit_summary TO role_enterprise_admin;
GRANT SELECT ON v_audit_summary TO role_app_service;

-- ============================================================
-- 9. FUNCTION: Create Next Month Partition
-- ============================================================

CREATE OR REPLACE FUNCTION create_audit_partition(p_year INTEGER, p_month INTEGER)
RETURNS TEXT AS $$
DECLARE
    v_partition_name TEXT;
    v_start_date     DATE;
    v_end_date       DATE;
    v_sql            TEXT;
BEGIN
    v_partition_name := format('audit_log_%s_%s',
                               p_year::TEXT,
                               lpad(p_month::TEXT, 2, '0'));

    v_start_date := make_date(p_year, p_month, 1);
    v_end_date := v_start_date + INTERVAL '1 month';

    -- Check if partition already exists
    IF EXISTS (SELECT 1 FROM pg_class WHERE relname = v_partition_name) THEN
        RETURN 'Partition ' || v_partition_name || ' already exists';
    END IF;

    v_sql := format(
        'CREATE TABLE %I PARTITION OF audit_log FOR VALUES FROM (%L) TO (%L)',
        v_partition_name,
        v_start_date::TEXT,
        v_end_date::TEXT
    );

    EXECUTE v_sql;

    RETURN 'Created partition: ' || v_partition_name;
END;
$$ LANGUAGE plpgsql SECURITY DEFINER;

COMMENT ON FUNCTION create_audit_partition(INTEGER, INTEGER)
    IS 'Create a monthly partition for audit_log (year, month)';

REVOKE ALL ON FUNCTION create_audit_partition(INTEGER, INTEGER) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION create_audit_partition(INTEGER, INTEGER) TO role_it_head;
GRANT EXECUTE ON FUNCTION create_audit_partition(INTEGER, INTEGER) TO role_app_service;

-- ============================================================
-- 10. FUNCTION: Drop Old Partitions (> 12 months)
-- ============================================================

CREATE OR REPLACE FUNCTION cleanup_old_audit_partitions(p_months_to_keep INTEGER DEFAULT 12)
RETURNS TEXT AS $$
DECLARE
    v_cutoff       DATE;
    v_partition     RECORD;
    v_dropped       INTEGER := 0;
    v_result        TEXT := '';
BEGIN
    v_cutoff := (date_trunc('month', CURRENT_DATE) - (p_months_to_keep || ' months')::INTERVAL)::DATE;

    FOR v_partition IN
        SELECT inhrelid::regclass::TEXT AS partition_name,
               pg_get_expr(c.relpartbound, c.oid) AS bound_expr
        FROM pg_inherits i
        JOIN pg_class c ON c.oid = i.inhrelid
        WHERE i.inhparent = 'audit_log'::regclass
          AND c.relname <> 'audit_log_default'
        ORDER BY c.relname
    LOOP
        -- Extract start date from partition name (audit_log_YYYY_MM)
        DECLARE
            v_year  INTEGER;
            v_month INTEGER;
            v_part_date DATE;
        BEGIN
            v_year  := substring(v_partition.partition_name from 'audit_log_(\d{4})')::INTEGER;
            v_month := substring(v_partition.partition_name from 'audit_log_\d{4}_(\d{2})')::INTEGER;

            IF v_year IS NOT NULL AND v_month IS NOT NULL THEN
                v_part_date := make_date(v_year, v_month, 1);

                IF v_part_date < v_cutoff THEN
                    EXECUTE format('DROP TABLE %I', v_partition.partition_name);
                    v_dropped := v_dropped + 1;
                    v_result := v_result || 'Dropped: ' || v_partition.partition_name || '; ';
                END IF;
            END IF;
        EXCEPTION WHEN OTHERS THEN
            -- Skip partitions with non-standard names
            CONTINUE;
        END;
    END LOOP;

    IF v_dropped = 0 THEN
        RETURN 'No partitions older than ' || p_months_to_keep || ' months found';
    END IF;

    RETURN v_result || 'Total dropped: ' || v_dropped;
END;
$$ LANGUAGE plpgsql SECURITY DEFINER;

COMMENT ON FUNCTION cleanup_old_audit_partitions(INTEGER)
    IS 'Drop audit partitions older than N months (default 12)';

REVOKE ALL ON FUNCTION cleanup_old_audit_partitions(INTEGER) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION cleanup_old_audit_partitions(INTEGER) TO role_it_head;
GRANT EXECUTE ON FUNCTION cleanup_old_audit_partitions(INTEGER) TO role_app_service;

-- ============================================================
-- 11. FUNCTION: Auto-create partitions for next N months
-- ============================================================

CREATE OR REPLACE FUNCTION ensure_audit_partitions(p_months_ahead INTEGER DEFAULT 3)
RETURNS TEXT AS $$
DECLARE
    v_current DATE := date_trunc('month', CURRENT_DATE)::DATE;
    v_target  DATE;
    v_result  TEXT := '';
    v_msg     TEXT;
    i         INTEGER;
BEGIN
    FOR i IN 0..p_months_ahead LOOP
        v_target := v_current + (i || ' months')::INTERVAL;

        SELECT create_audit_partition(
            EXTRACT(YEAR FROM v_target)::INTEGER,
            EXTRACT(MONTH FROM v_target)::INTEGER
        ) INTO v_msg;

        v_result := v_result || v_msg || '; ';
    END LOOP;

    RETURN v_result;
END;
$$ LANGUAGE plpgsql SECURITY DEFINER;

COMMENT ON FUNCTION ensure_audit_partitions(INTEGER)
    IS 'Ensure audit partitions exist for current + N months ahead';

REVOKE ALL ON FUNCTION ensure_audit_partitions(INTEGER) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION ensure_audit_partitions(INTEGER) TO role_it_head;
GRANT EXECUTE ON FUNCTION ensure_audit_partitions(INTEGER) TO role_app_service;

-- ============================================================
-- 12. FUNCTION: Query Audit by Filters
-- ============================================================

CREATE OR REPLACE FUNCTION query_audit(
    p_table_name  VARCHAR DEFAULT NULL,
    p_operation   VARCHAR DEFAULT NULL,
    p_user_id     INTEGER DEFAULT NULL,
    p_date_from   TIMESTAMPTZ DEFAULT NULL,
    p_date_to     TIMESTAMPTZ DEFAULT NULL,
    p_limit       INTEGER DEFAULT 100
)
RETURNS TABLE (
    audit_id     BIGINT,
    table_name   VARCHAR,
    operation    VARCHAR,
    row_id       INTEGER,
    changed_at   TIMESTAMPTZ,
    user_id      INTEGER,
    user_name    TEXT,
    ip_address   VARCHAR,
    old_data     JSONB,
    new_data     JSONB
) AS $$
BEGIN
    RETURN QUERY
    SELECT
        a.audit_id,
        a.table_name,
        a.operation,
        a.row_id,
        a.changed_at,
        a.changed_by,
        COALESCE(u.last_name || ' ' || u.first_name, 'SYSTEM'),
        a.ip_address,
        a.old_data,
        a.new_data
    FROM audit_log a
    LEFT JOIN users u ON u.user_id = a.changed_by
    WHERE (p_table_name IS NULL OR a.table_name = p_table_name)
      AND (p_operation  IS NULL OR a.operation  = p_operation)
      AND (p_user_id    IS NULL OR a.changed_by = p_user_id)
      AND (p_date_from  IS NULL OR a.changed_at >= p_date_from)
      AND (p_date_to    IS NULL OR a.changed_at <= p_date_to)
    ORDER BY a.changed_at DESC
    LIMIT p_limit;
END;
$$ LANGUAGE plpgsql SECURITY DEFINER;

COMMENT ON FUNCTION query_audit(VARCHAR, VARCHAR, INTEGER, TIMESTAMPTZ, TIMESTAMPTZ, INTEGER)
    IS 'Query audit log with optional filters: table, operation, user, date range, limit';

REVOKE ALL ON FUNCTION query_audit(VARCHAR, VARCHAR, INTEGER, TIMESTAMPTZ, TIMESTAMPTZ, INTEGER) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION query_audit(VARCHAR, VARCHAR, INTEGER, TIMESTAMPTZ, TIMESTAMPTZ, INTEGER) TO role_it_head;
GRANT EXECUTE ON FUNCTION query_audit(VARCHAR, VARCHAR, INTEGER, TIMESTAMPTZ, TIMESTAMPTZ, INTEGER) TO role_enterprise_admin;
GRANT EXECUTE ON FUNCTION query_audit(VARCHAR, VARCHAR, INTEGER, TIMESTAMPTZ, TIMESTAMPTZ, INTEGER) TO role_app_service;

-- ============================================================
-- END MODULE 6: Audit
-- ============================================================
