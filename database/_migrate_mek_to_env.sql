-- Update init_encryption_session to use per-transaction scope (true)
CREATE OR REPLACE FUNCTION init_encryption_session(
    p_master_key TEXT,
    p_key_name   VARCHAR(50) DEFAULT 'data_key'
)
RETURNS VOID AS $$
DECLARE
    v_dek TEXT;
BEGIN
    v_dek := get_data_key(p_key_name, p_master_key);
    PERFORM set_config('app.encryption_key', v_dek, true);
END;
$$ LANGUAGE plpgsql SECURITY DEFINER;

REVOKE ALL ON FUNCTION init_encryption_session(TEXT, VARCHAR) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION init_encryption_session(TEXT, VARCHAR) TO role_app_service;

-- Drop obsolete functions and table
DROP FUNCTION IF EXISTS init_encryption_session_auto(VARCHAR);
DROP FUNCTION IF EXISTS get_master_key();
DROP TABLE IF EXISTS master_key_store;
