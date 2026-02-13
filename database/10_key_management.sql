-- ============================================================
-- ASUZ - Module 8: Encryption Key Distribution
-- File: 10_key_management.sql
-- Description:
--   - Two-level key hierarchy: MEK (outside DB) -> DEK (inside DB)
--   - encryption_keys table for storing DEKs encrypted by MEK
--   - key_rotation_log for audit trail of rotations
--   - Functions: generate, retrieve, rotate DEKs
--   - Data re-encryption on key rotation
-- Execute after: 09_encryption.sql
-- ============================================================

-- ============================================================
-- 1. TABLE: Encryption Keys (DEK storage)
-- ============================================================

CREATE TABLE encryption_keys (
    key_id         SERIAL       PRIMARY KEY,
    key_name       VARCHAR(50)  NOT NULL,
    encrypted_key  BYTEA        NOT NULL,
    algorithm      VARCHAR(20)  NOT NULL DEFAULT 'aes256',
    created_at     TIMESTAMPTZ  NOT NULL DEFAULT CURRENT_TIMESTAMP,
    expires_at     TIMESTAMPTZ,
    is_active      BOOLEAN      NOT NULL DEFAULT TRUE,
    created_by     INTEGER      REFERENCES users(user_id),
    description    TEXT
);

COMMENT ON TABLE encryption_keys
    IS 'Data Encryption Keys (DEK) encrypted by Master Key (MEK). MEK is stored outside DB.';

CREATE INDEX idx_enc_keys_active ON encryption_keys (key_name) WHERE is_active = TRUE;
CREATE UNIQUE INDEX uq_enc_keys_active_name ON encryption_keys (key_name) WHERE is_active = TRUE;

-- RLS
ALTER TABLE encryption_keys ENABLE ROW LEVEL SECURITY;
ALTER TABLE encryption_keys FORCE ROW LEVEL SECURITY;

CREATE POLICY enc_keys_service ON encryption_keys
    FOR ALL TO role_app_service
    USING (TRUE) WITH CHECK (TRUE);

CREATE POLICY enc_keys_head_select ON encryption_keys
    FOR SELECT TO role_it_head
    USING (TRUE);

-- RBAC
GRANT SELECT, INSERT, UPDATE ON encryption_keys TO role_app_service;
GRANT USAGE, SELECT ON SEQUENCE encryption_keys_key_id_seq TO role_app_service;
GRANT SELECT ON encryption_keys TO role_it_head;

-- ============================================================
-- 2. TABLE: Key Rotation Log
-- ============================================================

CREATE TABLE key_rotation_log (
    rotation_id    SERIAL       PRIMARY KEY,
    key_name       VARCHAR(50)  NOT NULL,
    action         VARCHAR(30)  NOT NULL,
    performed_by   INTEGER      REFERENCES users(user_id),
    performed_at   TIMESTAMPTZ  NOT NULL DEFAULT CURRENT_TIMESTAMP,
    details        JSONB
);

COMMENT ON TABLE key_rotation_log
    IS 'Audit trail for key generation, rotation, and deactivation operations';

CREATE INDEX idx_rotation_log_key ON key_rotation_log (key_name);
CREATE INDEX idx_rotation_log_time ON key_rotation_log (performed_at);

-- RLS
ALTER TABLE key_rotation_log ENABLE ROW LEVEL SECURITY;
ALTER TABLE key_rotation_log FORCE ROW LEVEL SECURITY;

CREATE POLICY rotation_log_service ON key_rotation_log
    FOR ALL TO role_app_service
    USING (TRUE) WITH CHECK (TRUE);

CREATE POLICY rotation_log_head_select ON key_rotation_log
    FOR SELECT TO role_it_head
    USING (TRUE);

GRANT SELECT, INSERT ON key_rotation_log TO role_app_service;
GRANT USAGE, SELECT ON SEQUENCE key_rotation_log_rotation_id_seq TO role_app_service;
GRANT SELECT ON key_rotation_log TO role_it_head;

-- ============================================================
-- 3. FUNCTION: Generate a new Data Encryption Key (DEK)
-- ============================================================

CREATE OR REPLACE FUNCTION generate_data_key(
    p_key_name    VARCHAR(50),
    p_master_key  TEXT,
    p_description TEXT DEFAULT NULL
)
RETURNS TEXT AS $$
DECLARE
    v_raw_key       TEXT;
    v_encrypted_dek BYTEA;
    v_user_id       INTEGER;
BEGIN
    -- Check if key with this name already exists and is active
    IF EXISTS (SELECT 1 FROM encryption_keys WHERE key_name = p_key_name AND is_active = TRUE) THEN
        RAISE EXCEPTION 'Active key with name "%" already exists. Deactivate it first or use rotate.', p_key_name;
    END IF;

    -- Generate random 32-byte (256-bit) key, hex-encoded
    v_raw_key := encode(gen_random_bytes(32), 'hex');

    -- Encrypt DEK with MEK (master key)
    v_encrypted_dek := pgp_sym_encrypt(v_raw_key, p_master_key, 'cipher-algo=aes256, compress-algo=0');

    -- Get current user
    BEGIN
        v_user_id := current_setting('app.current_user_id', true)::INTEGER;
    EXCEPTION WHEN OTHERS THEN
        v_user_id := NULL;
    END;

    -- Store encrypted DEK
    INSERT INTO encryption_keys (key_name, encrypted_key, created_by, description)
    VALUES (p_key_name, v_encrypted_dek, v_user_id, p_description);

    -- Log the operation
    INSERT INTO key_rotation_log (key_name, action, performed_by, details)
    VALUES (p_key_name, 'GENERATE', v_user_id,
            jsonb_build_object('algorithm', 'aes256', 'key_length_bits', 256));

    RETURN 'Key "' || p_key_name || '" generated and stored (encrypted by MEK)';
END;
$$ LANGUAGE plpgsql SECURITY DEFINER;

COMMENT ON FUNCTION generate_data_key(VARCHAR, TEXT, TEXT)
    IS 'Generate a new 256-bit DEK, encrypt it with MEK, store in encryption_keys';

REVOKE ALL ON FUNCTION generate_data_key(VARCHAR, TEXT, TEXT) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION generate_data_key(VARCHAR, TEXT, TEXT) TO role_it_head;
GRANT EXECUTE ON FUNCTION generate_data_key(VARCHAR, TEXT, TEXT) TO role_app_service;

-- ============================================================
-- 4. FUNCTION: Retrieve (decrypt) a DEK using MEK
-- ============================================================

CREATE OR REPLACE FUNCTION get_data_key(
    p_key_name   VARCHAR(50),
    p_master_key TEXT
)
RETURNS TEXT AS $$
DECLARE
    v_encrypted_dek BYTEA;
    v_raw_key       TEXT;
BEGIN
    SELECT encrypted_key INTO v_encrypted_dek
    FROM encryption_keys
    WHERE key_name = p_key_name AND is_active = TRUE;

    IF NOT FOUND THEN
        RAISE EXCEPTION 'No active key found with name "%"', p_key_name;
    END IF;

    BEGIN
        v_raw_key := pgp_sym_decrypt(v_encrypted_dek, p_master_key);
    EXCEPTION
        WHEN external_routine_invocation_exception THEN
            RAISE EXCEPTION 'Invalid master key: cannot decrypt DEK "%"', p_key_name;
    END;

    RETURN v_raw_key;
END;
$$ LANGUAGE plpgsql SECURITY DEFINER;

COMMENT ON FUNCTION get_data_key(VARCHAR, TEXT)
    IS 'Decrypt and return the DEK using the MEK. For application use at session start.';

REVOKE ALL ON FUNCTION get_data_key(VARCHAR, TEXT) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION get_data_key(VARCHAR, TEXT) TO role_it_head;
GRANT EXECUTE ON FUNCTION get_data_key(VARCHAR, TEXT) TO role_app_service;

-- ============================================================
-- 5. FUNCTION: Rotate DEK (generate new, re-encrypt data)
-- ============================================================

CREATE OR REPLACE FUNCTION rotate_data_key(
    p_key_name       VARCHAR(50),
    p_master_key     TEXT
)
RETURNS TEXT AS $$
DECLARE
    v_old_dek        TEXT;
    v_new_dek        TEXT;
    v_new_encrypted  BYTEA;
    v_user_id        INTEGER;
    v_affected       INTEGER := 0;
    v_total          INTEGER := 0;
BEGIN
    -- 1. Decrypt old DEK
    v_old_dek := get_data_key(p_key_name, p_master_key);

    -- 2. Generate new DEK
    v_new_dek := encode(gen_random_bytes(32), 'hex');

    -- 3. Encrypt new DEK with MEK
    v_new_encrypted := pgp_sym_encrypt(v_new_dek, p_master_key, 'cipher-algo=aes256, compress-algo=0');

    -- Get current user
    BEGIN
        v_user_id := current_setting('app.current_user_id', true)::INTEGER;
    EXCEPTION WHEN OTHERS THEN
        v_user_id := NULL;
    END;

    -- 4. Re-encrypt data in all tables (only for 'data_key' - the main key)
    IF p_key_name = 'data_key' THEN
        -- users: last_name, first_name, email, phone
        UPDATE users
        SET last_name  = encrypt_data(decrypt_data(last_name,  v_old_dek), v_new_dek),
            first_name = encrypt_data(decrypt_data(first_name, v_old_dek), v_new_dek),
            email      = encrypt_data(decrypt_data(email,      v_old_dek), v_new_dek),
            phone      = encrypt_data(decrypt_data(phone,      v_old_dek), v_new_dek)
        WHERE last_name IS NOT NULL;
        GET DIAGNOSTICS v_affected = ROW_COUNT;
        v_total := v_total + v_affected;

        -- requests: description
        UPDATE requests
        SET description = encrypt_data(decrypt_data(description, v_old_dek), v_new_dek)
        WHERE description IS NOT NULL;
        GET DIAGNOSTICS v_affected = ROW_COUNT;
        v_total := v_total + v_affected;

        -- work_logs: description
        UPDATE work_logs
        SET description = encrypt_data(decrypt_data(description, v_old_dek), v_new_dek)
        WHERE description IS NOT NULL;
        GET DIAGNOSTICS v_affected = ROW_COUNT;
        v_total := v_total + v_affected;

        -- quality_reviews: comment
        UPDATE quality_reviews
        SET comment = encrypt_data(decrypt_data(comment, v_old_dek), v_new_dek)
        WHERE comment IS NOT NULL;
        GET DIAGNOSTICS v_affected = ROW_COUNT;
        v_total := v_total + v_affected;

        -- clarification_requests: question, answer
        UPDATE clarification_requests
        SET question = encrypt_data(decrypt_data(question, v_old_dek), v_new_dek),
            answer   = CASE
                         WHEN answer IS NOT NULL
                         THEN encrypt_data(decrypt_data(answer, v_old_dek), v_new_dek)
                         ELSE NULL
                       END
        WHERE question IS NOT NULL;
        GET DIAGNOSTICS v_affected = ROW_COUNT;
        v_total := v_total + v_affected;
    END IF;

    -- 5. Deactivate old key
    UPDATE encryption_keys
    SET is_active = FALSE
    WHERE key_name = p_key_name AND is_active = TRUE;

    -- 6. Insert new key
    INSERT INTO encryption_keys (key_name, encrypted_key, created_by, description)
    VALUES (p_key_name, v_new_encrypted, v_user_id, 'Rotated key');

    -- 7. Log rotation
    INSERT INTO key_rotation_log (key_name, action, performed_by, details)
    VALUES (p_key_name, 'ROTATE', v_user_id,
            jsonb_build_object('rows_re_encrypted', v_total));

    RETURN 'Key "' || p_key_name || '" rotated. Re-encrypted ' || v_total || ' rows.';
END;
$$ LANGUAGE plpgsql SECURITY DEFINER;

COMMENT ON FUNCTION rotate_data_key(VARCHAR, TEXT)
    IS 'Rotate DEK: generate new, re-encrypt all data, deactivate old key';

REVOKE ALL ON FUNCTION rotate_data_key(VARCHAR, TEXT) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION rotate_data_key(VARCHAR, TEXT) TO role_it_head;
GRANT EXECUTE ON FUNCTION rotate_data_key(VARCHAR, TEXT) TO role_app_service;

-- ============================================================
-- 6. FUNCTION: Rotate Master Key (re-encrypt all DEKs)
-- ============================================================

CREATE OR REPLACE FUNCTION rotate_master_key(
    p_old_master TEXT,
    p_new_master TEXT
)
RETURNS TEXT AS $$
DECLARE
    v_key       RECORD;
    v_raw_dek   TEXT;
    v_re_enc    BYTEA;
    v_count     INTEGER := 0;
    v_user_id   INTEGER;
BEGIN
    BEGIN
        v_user_id := current_setting('app.current_user_id', true)::INTEGER;
    EXCEPTION WHEN OTHERS THEN
        v_user_id := NULL;
    END;

    FOR v_key IN
        SELECT key_id, key_name, encrypted_key
        FROM encryption_keys
        WHERE is_active = TRUE
    LOOP
        -- Decrypt DEK with old MEK
        BEGIN
            v_raw_dek := pgp_sym_decrypt(v_key.encrypted_key, p_old_master);
        EXCEPTION
            WHEN external_routine_invocation_exception THEN
                RAISE EXCEPTION 'Invalid old master key: cannot decrypt DEK "%"', v_key.key_name;
        END;

        -- Re-encrypt DEK with new MEK
        v_re_enc := pgp_sym_encrypt(v_raw_dek, p_new_master, 'cipher-algo=aes256, compress-algo=0');

        -- Update
        UPDATE encryption_keys
        SET encrypted_key = v_re_enc
        WHERE key_id = v_key.key_id;

        v_count := v_count + 1;
    END LOOP;

    -- Log
    INSERT INTO key_rotation_log (key_name, action, performed_by, details)
    VALUES ('MASTER_KEY', 'ROTATE_MEK', v_user_id,
            jsonb_build_object('deks_re_encrypted', v_count));

    RETURN 'Master key rotated. Re-encrypted ' || v_count || ' DEK(s).';
END;
$$ LANGUAGE plpgsql SECURITY DEFINER;

COMMENT ON FUNCTION rotate_master_key(TEXT, TEXT)
    IS 'Rotate MEK: re-encrypt all active DEKs with new master key';

REVOKE ALL ON FUNCTION rotate_master_key(TEXT, TEXT) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION rotate_master_key(TEXT, TEXT) TO role_it_head;
GRANT EXECUTE ON FUNCTION rotate_master_key(TEXT, TEXT) TO role_app_service;

-- ============================================================
-- 7. FUNCTION: Deactivate a key
-- ============================================================

CREATE OR REPLACE FUNCTION deactivate_key(
    p_key_name   VARCHAR(50)
)
RETURNS TEXT AS $$
DECLARE
    v_user_id INTEGER;
BEGIN
    BEGIN
        v_user_id := current_setting('app.current_user_id', true)::INTEGER;
    EXCEPTION WHEN OTHERS THEN
        v_user_id := NULL;
    END;

    UPDATE encryption_keys
    SET is_active = FALSE
    WHERE key_name = p_key_name AND is_active = TRUE;

    IF NOT FOUND THEN
        RETURN 'No active key found with name "' || p_key_name || '"';
    END IF;

    INSERT INTO key_rotation_log (key_name, action, performed_by)
    VALUES (p_key_name, 'DEACTIVATE', v_user_id);

    RETURN 'Key "' || p_key_name || '" deactivated';
END;
$$ LANGUAGE plpgsql SECURITY DEFINER;

COMMENT ON FUNCTION deactivate_key(VARCHAR)
    IS 'Deactivate a DEK by name';

REVOKE ALL ON FUNCTION deactivate_key(VARCHAR) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION deactivate_key(VARCHAR) TO role_it_head;
GRANT EXECUTE ON FUNCTION deactivate_key(VARCHAR) TO role_app_service;

-- ============================================================
-- 8. VIEW: Key Inventory
-- ============================================================

CREATE OR REPLACE VIEW v_key_inventory AS
SELECT
    ek.key_id,
    ek.key_name,
    ek.algorithm,
    ek.is_active,
    ek.created_at,
    ek.expires_at,
    ek.created_by,
    u.login AS created_by_login,
    ek.description,
    octet_length(ek.encrypted_key) AS encrypted_key_size_bytes
FROM encryption_keys ek
LEFT JOIN users u ON u.user_id = ek.created_by
ORDER BY ek.key_name, ek.created_at DESC;

COMMENT ON VIEW v_key_inventory
    IS 'Overview of all encryption keys (active and inactive)';

GRANT SELECT ON v_key_inventory TO role_it_head;
GRANT SELECT ON v_key_inventory TO role_app_service;

-- ============================================================
-- 9. VIEW: Key Rotation History
-- ============================================================

CREATE OR REPLACE VIEW v_key_rotation_history AS
SELECT
    kr.rotation_id,
    kr.key_name,
    kr.action,
    kr.performed_at,
    kr.performed_by,
    u.login AS performed_by_login,
    kr.details
FROM key_rotation_log kr
LEFT JOIN users u ON u.user_id = kr.performed_by
ORDER BY kr.performed_at DESC;

COMMENT ON VIEW v_key_rotation_history
    IS 'Chronological log of all key management operations';

GRANT SELECT ON v_key_rotation_history TO role_it_head;
GRANT SELECT ON v_key_rotation_history TO role_app_service;

-- ============================================================
-- 10. HELPER: Initialize session with DEK from MEK
-- Application calls this at connection time to set app.encryption_key
-- ============================================================

CREATE OR REPLACE FUNCTION init_encryption_session(
    p_master_key TEXT,
    p_key_name   VARCHAR(50) DEFAULT 'data_key'
)
RETURNS VOID AS $$
DECLARE
    v_dek TEXT;
BEGIN
    v_dek := get_data_key(p_key_name, p_master_key);
    PERFORM set_config('app.encryption_key', v_dek, true);  -- true = local to current transaction
END;
$$ LANGUAGE plpgsql SECURITY DEFINER;

COMMENT ON FUNCTION init_encryption_session(TEXT, VARCHAR)
    IS 'Decrypt DEK with MEK and store in session variable app.encryption_key (per-transaction). MEK passed from application (.env).';

REVOKE ALL ON FUNCTION init_encryption_session(TEXT, VARCHAR) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION init_encryption_session(TEXT, VARCHAR) TO role_app_service;

-- ============================================================
-- END MODULE 8: Key Distribution
-- ============================================================
