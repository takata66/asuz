-- ============================================================
-- ASUZ - Module 7: Symmetric Encryption (AES-256 via pgcrypto)
-- File: 09_encryption.sql
-- Description:
--   - Wrapper functions encrypt_data / decrypt_data
--   - ALTER columns to BYTEA for encrypted storage
--   - Decryption views for authorized roles
--   - RBAC on views and functions
-- Execute after: 08_audit.sql
-- Requires: pgcrypto extension (created in 01_schema.sql)
-- ============================================================

-- ============================================================
-- 1. ENCRYPTION / DECRYPTION WRAPPER FUNCTIONS
-- ============================================================

-- Encrypt plaintext with AES-256 (PGP symmetric)
CREATE OR REPLACE FUNCTION encrypt_data(p_plaintext TEXT, p_key TEXT)
RETURNS BYTEA AS $$
BEGIN
    IF p_plaintext IS NULL THEN
        RETURN NULL;
    END IF;
    RETURN pgp_sym_encrypt(p_plaintext, p_key, 'cipher-algo=aes256, compress-algo=0');
END;
$$ LANGUAGE plpgsql IMMUTABLE STRICT SECURITY DEFINER;

COMMENT ON FUNCTION encrypt_data(TEXT, TEXT)
    IS 'Encrypt plaintext using AES-256 (PGP symmetric). Returns BYTEA.';

-- Decrypt ciphertext with AES-256 (PGP symmetric)
CREATE OR REPLACE FUNCTION decrypt_data(p_ciphertext BYTEA, p_key TEXT)
RETURNS TEXT AS $$
BEGIN
    IF p_ciphertext IS NULL THEN
        RETURN NULL;
    END IF;
    RETURN pgp_sym_decrypt(p_ciphertext, p_key);
EXCEPTION
    WHEN external_routine_invocation_exception THEN
        RETURN '[DECRYPTION ERROR: invalid key]';
    WHEN OTHERS THEN
        RETURN '[DECRYPTION ERROR]';
END;
$$ LANGUAGE plpgsql IMMUTABLE SECURITY DEFINER;

COMMENT ON FUNCTION decrypt_data(BYTEA, TEXT)
    IS 'Decrypt BYTEA ciphertext using AES-256 (PGP symmetric). Returns TEXT or error message.';

-- Grant only to service role and it_head
REVOKE ALL ON FUNCTION encrypt_data(TEXT, TEXT) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION encrypt_data(TEXT, TEXT) TO role_app_service;

REVOKE ALL ON FUNCTION decrypt_data(BYTEA, TEXT) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION decrypt_data(BYTEA, TEXT) TO role_app_service;
GRANT EXECUTE ON FUNCTION decrypt_data(BYTEA, TEXT) TO role_it_head;

-- ============================================================
-- 2. ALTER COLUMNS: TEXT/VARCHAR -> BYTEA
-- ============================================================

-- 2.1 users: email, phone, last_name, first_name
-- Drop UNIQUE constraint on email first (can't UNIQUE on encrypted BYTEA)
ALTER TABLE users DROP CONSTRAINT IF EXISTS users_email_key;

-- Drop views that depend on users.last_name / first_name
DROP VIEW IF EXISTS v_audit_report CASCADE;

ALTER TABLE users
    ALTER COLUMN email      TYPE BYTEA USING NULL,
    ALTER COLUMN phone      TYPE BYTEA USING NULL,
    ALTER COLUMN last_name  TYPE BYTEA USING NULL,
    ALTER COLUMN first_name TYPE BYTEA USING NULL;

-- Recreate v_audit_report (now referencing BYTEA columns - no decryption in audit)
CREATE OR REPLACE VIEW v_audit_report AS
SELECT
    a.audit_id,
    a.table_name,
    a.operation,
    a.row_id,
    a.changed_at,
    a.changed_by AS user_id,
    COALESCE(u.login, 'SYSTEM') AS user_name,
    u.login,
    a.ip_address,
    a.session_id,
    a.old_data,
    a.new_data
FROM audit_log a
LEFT JOIN users u ON u.user_id = a.changed_by
ORDER BY a.changed_at DESC;

COMMENT ON VIEW v_audit_report
    IS 'Audit report with user login, ordered by date desc';

GRANT SELECT ON v_audit_report TO role_it_head;
GRANT SELECT ON v_audit_report TO role_enterprise_admin;
GRANT SELECT ON v_audit_report TO role_app_service;

-- 2.2 requests: description
ALTER TABLE requests
    ALTER COLUMN description TYPE BYTEA USING NULL;

-- 2.3 work_logs: description
ALTER TABLE work_logs
    ALTER COLUMN description TYPE BYTEA USING NULL;

-- 2.4 quality_reviews: comment
ALTER TABLE quality_reviews
    ALTER COLUMN comment TYPE BYTEA USING NULL;

-- 2.5 clarification_requests: question, answer
ALTER TABLE clarification_requests
    ALTER COLUMN question TYPE BYTEA USING NULL,
    ALTER COLUMN answer   TYPE BYTEA USING NULL;

-- ============================================================
-- 3. HELPER: Get encryption key from session variable
-- ============================================================

CREATE OR REPLACE FUNCTION get_encryption_key()
RETURNS TEXT AS $$
BEGIN
    RETURN current_setting('app.encryption_key', true);
EXCEPTION
    WHEN OTHERS THEN
        RETURN NULL;
END;
$$ LANGUAGE plpgsql STABLE SECURITY DEFINER;

COMMENT ON FUNCTION get_encryption_key()
    IS 'Read the data encryption key from session variable app.encryption_key';

REVOKE ALL ON FUNCTION get_encryption_key() FROM PUBLIC;
GRANT EXECUTE ON FUNCTION get_encryption_key() TO role_app_service;
GRANT EXECUTE ON FUNCTION get_encryption_key() TO role_it_head;
GRANT EXECUTE ON FUNCTION get_encryption_key() TO role_enterprise_admin;

-- ============================================================
-- 4. VIEWS WITH DECRYPTION (for authorized roles)
-- ============================================================

-- 4.1 Users decrypted view
CREATE OR REPLACE VIEW v_users_decrypted AS
SELECT
    u.user_id,
    u.login,
    decrypt_data(u.last_name,  get_encryption_key()) AS last_name,
    decrypt_data(u.first_name, get_encryption_key()) AS first_name,
    decrypt_data(u.email,      get_encryption_key()) AS email,
    decrypt_data(u.phone,      get_encryption_key()) AS phone,
    u.is_active,
    u.created_at
FROM users u;

COMMENT ON VIEW v_users_decrypted
    IS 'Users with decrypted personal data (requires app.encryption_key in session)';

GRANT SELECT ON v_users_decrypted TO role_it_head;
GRANT SELECT ON v_users_decrypted TO role_enterprise_admin;
GRANT SELECT ON v_users_decrypted TO role_app_service;

-- 4.2 Requests decrypted view
CREATE OR REPLACE VIEW v_requests_decrypted AS
SELECT
    r.request_id,
    r.customer_id,
    r.category_id,
    r.location_id,
    r.subject,
    decrypt_data(r.description, get_encryption_key()) AS description,
    r.created_at
FROM requests r;

COMMENT ON VIEW v_requests_decrypted
    IS 'Requests with decrypted descriptions (requires app.encryption_key in session)';

GRANT SELECT ON v_requests_decrypted TO role_customer;
GRANT SELECT ON v_requests_decrypted TO role_it_specialist;
GRANT SELECT ON v_requests_decrypted TO role_it_head;
GRANT SELECT ON v_requests_decrypted TO role_enterprise_admin;
GRANT SELECT ON v_requests_decrypted TO role_app_service;

-- 4.3 Work logs decrypted view
CREATE OR REPLACE VIEW v_work_logs_decrypted AS
SELECT
    w.work_log_id,
    w.task_id,
    w.executor_id,
    decrypt_data(w.description, get_encryption_key()) AS description,
    w.started_at,
    w.finished_at
FROM work_logs w;

COMMENT ON VIEW v_work_logs_decrypted
    IS 'Work logs with decrypted descriptions (requires app.encryption_key in session)';

GRANT SELECT ON v_work_logs_decrypted TO role_it_specialist;
GRANT SELECT ON v_work_logs_decrypted TO role_it_head;
GRANT SELECT ON v_work_logs_decrypted TO role_app_service;

-- 4.4 Quality reviews decrypted view
CREATE OR REPLACE VIEW v_quality_reviews_decrypted AS
SELECT
    qr.review_id,
    qr.task_id,
    qr.reviewer_id,
    qr.result,
    decrypt_data(qr.comment, get_encryption_key()) AS comment,
    qr.reviewed_at
FROM quality_reviews qr;

COMMENT ON VIEW v_quality_reviews_decrypted
    IS 'Quality reviews with decrypted comments (requires app.encryption_key in session)';

GRANT SELECT ON v_quality_reviews_decrypted TO role_it_specialist;
GRANT SELECT ON v_quality_reviews_decrypted TO role_it_head;
GRANT SELECT ON v_quality_reviews_decrypted TO role_app_service;

-- 4.5 Clarification requests decrypted view
CREATE OR REPLACE VIEW v_clarification_requests_decrypted AS
SELECT
    cr.clarification_id,
    cr.request_id,
    decrypt_data(cr.question, get_encryption_key()) AS question,
    decrypt_data(cr.answer,   get_encryption_key()) AS answer,
    cr.requested_at,
    cr.answered_at
FROM clarification_requests cr;

COMMENT ON VIEW v_clarification_requests_decrypted
    IS 'Clarification requests with decrypted question/answer (requires app.encryption_key in session)';

GRANT SELECT ON v_clarification_requests_decrypted TO role_customer;
GRANT SELECT ON v_clarification_requests_decrypted TO role_it_specialist;
GRANT SELECT ON v_clarification_requests_decrypted TO role_it_head;
GRANT SELECT ON v_clarification_requests_decrypted TO role_app_service;

-- ============================================================
-- 5. CONVENIENCE FUNCTIONS FOR APPLICATION
-- ============================================================

-- Insert user with encrypted personal data
CREATE OR REPLACE FUNCTION insert_user_encrypted(
    p_login      VARCHAR(50),
    p_password   TEXT,
    p_last_name  TEXT,
    p_first_name TEXT,
    p_email      TEXT,
    p_phone      TEXT DEFAULT NULL
)
RETURNS INTEGER AS $$
DECLARE
    v_key   TEXT;
    v_salt  TEXT;
    v_hash  TEXT;
    v_uid   INTEGER;
BEGIN
    v_key := get_encryption_key();
    IF v_key IS NULL OR v_key = '' THEN
        RAISE EXCEPTION 'Encryption key not set. Use SET app.encryption_key = ...';
    END IF;

    v_salt := gen_salt('bf', 12);
    v_hash := crypt(p_password, v_salt);

    INSERT INTO users (login, password_hash, salt, last_name, first_name, email, phone)
    VALUES (
        p_login,
        v_hash,
        v_salt,
        encrypt_data(p_last_name,  v_key),
        encrypt_data(p_first_name, v_key),
        encrypt_data(p_email,      v_key),
        encrypt_data(p_phone,      v_key)
    )
    RETURNING user_id INTO v_uid;

    RETURN v_uid;
END;
$$ LANGUAGE plpgsql SECURITY DEFINER;

COMMENT ON FUNCTION insert_user_encrypted(VARCHAR, TEXT, TEXT, TEXT, TEXT, TEXT)
    IS 'Register user with bcrypt password and AES-256 encrypted personal data';

REVOKE ALL ON FUNCTION insert_user_encrypted(VARCHAR, TEXT, TEXT, TEXT, TEXT, TEXT) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION insert_user_encrypted(VARCHAR, TEXT, TEXT, TEXT, TEXT, TEXT) TO role_app_service;

-- Insert request with encrypted description
CREATE OR REPLACE FUNCTION insert_request_encrypted(
    p_customer_id   INTEGER,
    p_category_id   INTEGER,
    p_location_id   INTEGER,
    p_subject       VARCHAR(200),
    p_description   TEXT
)
RETURNS INTEGER AS $$
DECLARE
    v_key TEXT;
    v_rid INTEGER;
BEGIN
    v_key := get_encryption_key();
    IF v_key IS NULL OR v_key = '' THEN
        RAISE EXCEPTION 'Encryption key not set. Use SET app.encryption_key = ...';
    END IF;

    INSERT INTO requests (customer_id, category_id, location_id, subject, description)
    VALUES (
        p_customer_id,
        p_category_id,
        p_location_id,
        p_subject,
        encrypt_data(p_description, v_key)
    )
    RETURNING request_id INTO v_rid;

    RETURN v_rid;
END;
$$ LANGUAGE plpgsql SECURITY DEFINER;

COMMENT ON FUNCTION insert_request_encrypted(INTEGER, INTEGER, INTEGER, VARCHAR, TEXT)
    IS 'Create request with AES-256 encrypted description';

REVOKE ALL ON FUNCTION insert_request_encrypted(INTEGER, INTEGER, INTEGER, VARCHAR, TEXT) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION insert_request_encrypted(INTEGER, INTEGER, INTEGER, VARCHAR, TEXT) TO role_app_service;

-- ============================================================
-- 6. FUNCTION: Verify encryption is working
-- ============================================================

CREATE OR REPLACE FUNCTION test_encryption(p_key TEXT)
RETURNS TABLE (
    test_name   TEXT,
    result      TEXT,
    passed      BOOLEAN
) AS $$
DECLARE
    v_encrypted BYTEA;
    v_decrypted TEXT;
    v_test_text TEXT := 'Hello ASUZ encryption test 12345';
BEGIN
    -- Test 1: Encrypt
    test_name := 'encrypt_data';
    BEGIN
        v_encrypted := encrypt_data(v_test_text, p_key);
        IF v_encrypted IS NOT NULL AND length(v_encrypted) > 0 THEN
            result := 'Encrypted ' || length(v_encrypted) || ' bytes';
            passed := TRUE;
        ELSE
            result := 'Encryption returned NULL/empty';
            passed := FALSE;
        END IF;
    EXCEPTION WHEN OTHERS THEN
        result := SQLERRM;
        passed := FALSE;
    END;
    RETURN NEXT;

    -- Test 2: Decrypt with correct key
    test_name := 'decrypt_correct_key';
    BEGIN
        v_decrypted := decrypt_data(v_encrypted, p_key);
        IF v_decrypted = v_test_text THEN
            result := 'Decrypted correctly';
            passed := TRUE;
        ELSE
            result := 'Mismatch: got ' || v_decrypted;
            passed := FALSE;
        END IF;
    EXCEPTION WHEN OTHERS THEN
        result := SQLERRM;
        passed := FALSE;
    END;
    RETURN NEXT;

    -- Test 3: Decrypt with wrong key
    test_name := 'decrypt_wrong_key';
    BEGIN
        v_decrypted := decrypt_data(v_encrypted, 'WRONG_KEY_12345');
        IF v_decrypted LIKE '%ERROR%' OR v_decrypted IS NULL OR v_decrypted != v_test_text THEN
            result := 'Wrong key rejected: ' || COALESCE(v_decrypted, 'NULL');
            passed := TRUE;
        ELSE
            result := 'SECURITY ISSUE: wrong key decrypted data!';
            passed := FALSE;
        END IF;
    EXCEPTION WHEN OTHERS THEN
        result := 'Exception (expected): ' || SQLERRM;
        passed := TRUE;
    END;
    RETURN NEXT;

    -- Test 4: NULL handling
    test_name := 'null_handling';
    BEGIN
        v_encrypted := encrypt_data(NULL, p_key);
        v_decrypted := decrypt_data(NULL, p_key);
        IF v_encrypted IS NULL AND v_decrypted IS NULL THEN
            result := 'NULL in = NULL out';
            passed := TRUE;
        ELSE
            result := 'NULL not handled correctly';
            passed := FALSE;
        END IF;
    EXCEPTION WHEN OTHERS THEN
        result := SQLERRM;
        passed := FALSE;
    END;
    RETURN NEXT;
END;
$$ LANGUAGE plpgsql SECURITY DEFINER;

COMMENT ON FUNCTION test_encryption(TEXT)
    IS 'Self-test for encryption: encrypt/decrypt cycle, wrong key, NULL handling';

REVOKE ALL ON FUNCTION test_encryption(TEXT) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION test_encryption(TEXT) TO role_it_head;
GRANT EXECUTE ON FUNCTION test_encryption(TEXT) TO role_app_service;

-- ============================================================
-- END MODULE 7: Symmetric Encryption
-- ============================================================
