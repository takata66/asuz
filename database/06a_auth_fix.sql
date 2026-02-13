-- Fix: 3 missing auth functions (encoding-safe)
-- authenticate_user, change_password, reset_password

CREATE OR REPLACE FUNCTION authenticate_user(
    p_login      VARCHAR(50),
    p_password   TEXT,
    p_ip         VARCHAR(45),
    p_user_agent TEXT DEFAULT NULL
)
RETURNS auth_result AS $$
DECLARE
    v_result         auth_result;
    v_user           RECORD;
    v_active_count   INTEGER;
    v_token          TEXT;
    v_session_hours  INTEGER := 8;
    v_max_sessions   INTEGER := 3;
    v_max_attempts   INTEGER := 5;
    v_lockout_min    INTEGER := 15;
BEGIN
    v_result.success := FALSE;
    v_result.token := NULL;
    v_result.user_id := NULL;
    v_result.role_name := NULL;

    SELECT u.user_id, u.password_hash, u.is_active, u.failed_attempts, u.locked_until,
           r.role_name
    INTO v_user
    FROM users u
    LEFT JOIN user_roles ur ON ur.user_id = u.user_id
    LEFT JOIN roles r ON r.role_id = ur.role_id
    WHERE u.login = p_login;

    IF NOT FOUND THEN
        v_result.message := 'Invalid login or password';
        RETURN v_result;
    END IF;

    IF NOT v_user.is_active THEN
        v_result.message := 'Account deactivated';
        RETURN v_result;
    END IF;

    IF v_user.locked_until IS NOT NULL AND v_user.locked_until > CURRENT_TIMESTAMP THEN
        v_result.message := 'Account locked until ' || to_char(v_user.locked_until, 'HH24:MI:SS DD.MM.YYYY');
        RETURN v_result;
    END IF;

    IF v_user.locked_until IS NOT NULL AND v_user.locked_until <= CURRENT_TIMESTAMP THEN
        UPDATE users SET failed_attempts = 0, locked_until = NULL WHERE user_id = v_user.user_id;
    END IF;

    IF v_user.password_hash != crypt(p_password, v_user.password_hash) THEN
        UPDATE users
        SET failed_attempts = failed_attempts + 1,
            locked_until = CASE
                WHEN failed_attempts + 1 >= v_max_attempts
                THEN CURRENT_TIMESTAMP + (v_lockout_min || ' minutes')::INTERVAL
                ELSE locked_until
            END
        WHERE user_id = v_user.user_id;

        v_result.message := 'Invalid login or password';
        RETURN v_result;
    END IF;

    UPDATE users SET failed_attempts = 0, locked_until = NULL WHERE user_id = v_user.user_id;

    SELECT count(*) INTO v_active_count
    FROM sessions
    WHERE user_id = v_user.user_id AND is_active = TRUE AND expires_at > CURRENT_TIMESTAMP;

    IF v_active_count >= v_max_sessions THEN
        UPDATE sessions
        SET is_active = FALSE
        WHERE session_id = (
            SELECT session_id FROM sessions
            WHERE user_id = v_user.user_id AND is_active = TRUE
            ORDER BY created_at ASC
            LIMIT 1
        );
    END IF;

    v_token := encode(gen_random_bytes(64), 'hex');

    INSERT INTO sessions (user_id, token, ip_address, user_agent, expires_at)
    VALUES (
        v_user.user_id,
        v_token,
        p_ip,
        p_user_agent,
        CURRENT_TIMESTAMP + (v_session_hours || ' hours')::INTERVAL
    );

    v_result.success := TRUE;
    v_result.token := v_token;
    v_result.user_id := v_user.user_id;
    v_result.role_name := v_user.role_name;
    v_result.message := 'Authentication successful';

    RETURN v_result;
END;
$$ LANGUAGE plpgsql SECURITY DEFINER;

COMMENT ON FUNCTION authenticate_user(VARCHAR, TEXT, VARCHAR, TEXT)
    IS 'User authentication: password check, lockout after 5 failures, session creation (8h TTL, max 3)';

-- ============================================================

CREATE OR REPLACE FUNCTION change_password(
    p_user_id       INTEGER,
    p_old_password  TEXT,
    p_new_password  TEXT
)
RETURNS BOOLEAN AS $$
DECLARE
    v_current_hash TEXT;
    v_new_salt     TEXT;
    v_new_hash     TEXT;
BEGIN
    SELECT password_hash INTO v_current_hash
    FROM users WHERE user_id = p_user_id;

    IF NOT FOUND THEN
        RAISE EXCEPTION 'User not found';
    END IF;

    IF v_current_hash != crypt(p_old_password, v_current_hash) THEN
        RAISE EXCEPTION 'Current password is incorrect';
    END IF;

    v_new_salt := gen_salt('bf', 12);
    v_new_hash := crypt(p_new_password, v_new_salt);

    UPDATE users
    SET password_hash = v_new_hash,
        salt = v_new_salt
    WHERE user_id = p_user_id;

    UPDATE sessions SET is_active = FALSE
    WHERE user_id = p_user_id AND is_active = TRUE;

    RETURN TRUE;
END;
$$ LANGUAGE plpgsql SECURITY DEFINER;

COMMENT ON FUNCTION change_password(INTEGER, TEXT, TEXT)
    IS 'Change password: verify old, hash new (bcrypt 12 rounds), invalidate all sessions';

-- ============================================================

CREATE OR REPLACE FUNCTION reset_password(
    p_target_user_id  INTEGER,
    p_new_password    TEXT
)
RETURNS BOOLEAN AS $$
DECLARE
    v_caller_role TEXT;
    v_new_salt    TEXT;
    v_new_hash    TEXT;
BEGIN
    v_caller_role := current_user_role();
    IF v_caller_role IS NULL OR v_caller_role NOT IN ('it_head', 'enterprise_admin') THEN
        RAISE EXCEPTION 'Insufficient privileges for password reset';
    END IF;

    v_new_salt := gen_salt('bf', 12);
    v_new_hash := crypt(p_new_password, v_new_salt);

    UPDATE users
    SET password_hash = v_new_hash,
        salt = v_new_salt,
        failed_attempts = 0,
        locked_until = NULL
    WHERE user_id = p_target_user_id;

    IF NOT FOUND THEN
        RAISE EXCEPTION 'User not found';
    END IF;

    UPDATE sessions SET is_active = FALSE
    WHERE user_id = p_target_user_id AND is_active = TRUE;

    RETURN TRUE;
END;
$$ LANGUAGE plpgsql SECURITY DEFINER;

COMMENT ON FUNCTION reset_password(INTEGER, TEXT)
    IS 'Admin password reset (it_head/enterprise_admin): new hash, clear lockout, invalidate sessions';

-- GRANTS
REVOKE ALL ON FUNCTION authenticate_user(VARCHAR, TEXT, VARCHAR, TEXT) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION authenticate_user(VARCHAR, TEXT, VARCHAR, TEXT) TO role_app_service;

REVOKE ALL ON FUNCTION change_password(INTEGER, TEXT, TEXT) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION change_password(INTEGER, TEXT, TEXT) TO role_app_service;

REVOKE ALL ON FUNCTION reset_password(INTEGER, TEXT) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION reset_password(INTEGER, TEXT) TO role_app_service;
