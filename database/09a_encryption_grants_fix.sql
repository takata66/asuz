-- ============================================================
-- ASUZ - Encryption grants fix
-- Required for backend: all roles need encrypt/decrypt access
-- ============================================================
GRANT EXECUTE ON FUNCTION encrypt_data(text, text) TO role_customer, role_it_specialist, role_it_head, role_enterprise_admin;
GRANT EXECUTE ON FUNCTION decrypt_data(bytea, text) TO role_customer, role_it_specialist, role_it_head, role_enterprise_admin;
