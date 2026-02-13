-- ============================================================
-- АСУЗ - Модуль 4: Безопасная аутентификация и управление сессиями
-- Файл: 06_auth.sql
-- Описание: Хеширование паролей (bcrypt), таблица сессий,
--           хранимые процедуры аутентификации, политика блокировок
-- Выполнять после 05_rls.sql / 05a_rls_helpers.sql
-- ============================================================

-- pgcrypto уже подключен в 01_schema.sql
-- CREATE EXTENSION IF NOT EXISTS pgcrypto;

-- ============================================================
-- 1. ТАБЛИЦА СЕССИЙ
-- ============================================================

CREATE TABLE sessions (
    session_id   UUID         PRIMARY KEY DEFAULT gen_random_uuid(),
    user_id      INTEGER      NOT NULL,
    token        VARCHAR(256) UNIQUE NOT NULL,
    ip_address   VARCHAR(45)  NOT NULL,
    user_agent   TEXT,
    created_at   TIMESTAMP    NOT NULL DEFAULT CURRENT_TIMESTAMP,
    expires_at   TIMESTAMP    NOT NULL,
    is_active    BOOLEAN      NOT NULL DEFAULT TRUE,

    CONSTRAINT fk_sessions_user
        FOREIGN KEY (user_id) REFERENCES users(user_id)
        ON DELETE CASCADE
);

CREATE INDEX idx_sessions_token ON sessions (token) WHERE is_active = TRUE;
CREATE INDEX idx_sessions_user ON sessions (user_id) WHERE is_active = TRUE;
CREATE INDEX idx_sessions_expires ON sessions (expires_at) WHERE is_active = TRUE;

COMMENT ON TABLE sessions IS 'Сессии пользователей системы';

-- RLS для сессий
ALTER TABLE sessions ENABLE ROW LEVEL SECURITY;
ALTER TABLE sessions FORCE ROW LEVEL SECURITY;

CREATE POLICY sessions_service_all ON sessions
    FOR ALL TO role_app_service
    USING (TRUE) WITH CHECK (TRUE);

-- GRANT для сервисной роли
GRANT SELECT, INSERT, UPDATE, DELETE ON sessions TO role_app_service;

-- ============================================================
-- 2. КОНСТАНТЫ ПОЛИТИКИ БЕЗОПАСНОСТИ
-- ============================================================

-- Время жизни сессии (часы)
-- Используется в функциях ниже: 8 часов (рабочий день)
-- Максимум активных сессий на пользователя: 3
-- Порог блокировки: 5 неудачных попыток
-- Время блокировки: 15 минут

-- ============================================================
-- 3. ФУНКЦИЯ: Регистрация нового пользователя (хеширование пароля)
-- ============================================================

CREATE OR REPLACE FUNCTION register_user(
    p_login      VARCHAR(50),
    p_password   TEXT,
    p_last_name  VARCHAR(100),
    p_first_name VARCHAR(100),
    p_email      VARCHAR(150),
    p_phone      VARCHAR(20) DEFAULT NULL
)
RETURNS INTEGER AS $$
DECLARE
    v_salt          TEXT;
    v_password_hash TEXT;
    v_user_id       INTEGER;
BEGIN
    -- Генерируем соль для bcrypt (12 раундов)
    v_salt := gen_salt('bf', 12);

    -- Хешируем пароль
    v_password_hash := crypt(p_password, v_salt);

    -- Вставляем пользователя
    INSERT INTO users (login, password_hash, salt, last_name, first_name, email, phone)
    VALUES (p_login, v_password_hash, v_salt, p_last_name, p_first_name, p_email, p_phone)
    RETURNING user_id INTO v_user_id;

    RETURN v_user_id;
END;
$$ LANGUAGE plpgsql SECURITY DEFINER;

COMMENT ON FUNCTION register_user IS 'Регистрация пользователя с хешированием пароля (bcrypt, 12 раундов)';

-- ============================================================
-- 4. ФУНКЦИЯ: Аутентификация пользователя
-- Возвращает запись: success, token, user_id, role_name, message
-- ============================================================

CREATE TYPE auth_result AS (
    success    BOOLEAN,
    token      VARCHAR(256),
    user_id    INTEGER,
    role_name  VARCHAR(50),
    message    TEXT
);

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
    -- Инициализация результата
    v_result.success := FALSE;
    v_result.token := NULL;
    v_result.user_id := NULL;
    v_result.role_name := NULL;

    -- 1. Поиск пользователя
    SELECT u.user_id, u.password_hash, u.is_active, u.failed_attempts, u.locked_until,
           r.role_name
    INTO v_user
    FROM users u
    LEFT JOIN user_roles ur ON ur.user_id = u.user_id
    LEFT JOIN roles r ON r.role_id = ur.role_id
    WHERE u.login = p_login;

    IF NOT FOUND THEN
        v_result.message := 'Неверный логин или пароль';
        RETURN v_result;
    END IF;

    -- 2. Проверка активности аккаунта
    IF NOT v_user.is_active THEN
        v_result.message := 'Аккаунт деактивирован';
        RETURN v_result;
    END IF;

    -- 3. Проверка блокировки
    IF v_user.locked_until IS NOT NULL AND v_user.locked_until > CURRENT_TIMESTAMP THEN
        v_result.message := 'Аккаунт заблокирован до ' || to_char(v_user.locked_until, 'HH24:MI:SS DD.MM.YYYY');
        RETURN v_result;
    END IF;

    -- Сброс блокировки если время истекло
    IF v_user.locked_until IS NOT NULL AND v_user.locked_until <= CURRENT_TIMESTAMP THEN
        UPDATE users SET failed_attempts = 0, locked_until = NULL WHERE user_id = v_user.user_id;
    END IF;

    -- 4. Проверка пароля
    IF v_user.password_hash != crypt(p_password, v_user.password_hash) THEN
        -- Увеличиваем счетчик неудачных попыток
        UPDATE users
        SET failed_attempts = failed_attempts + 1,
            locked_until = CASE
                WHEN failed_attempts + 1 >= v_max_attempts
                THEN CURRENT_TIMESTAMP + (v_lockout_min || ' minutes')::INTERVAL
                ELSE locked_until
            END
        WHERE user_id = v_user.user_id;

        v_result.message := 'Неверный логин или пароль';
        RETURN v_result;
    END IF;

    -- 5. Пароль верный - сброс счетчика
    UPDATE users SET failed_attempts = 0, locked_until = NULL WHERE user_id = v_user.user_id;

    -- 6. Проверка количества активных сессий
    SELECT count(*) INTO v_active_count
    FROM sessions
    WHERE user_id = v_user.user_id AND is_active = TRUE AND expires_at > CURRENT_TIMESTAMP;

    IF v_active_count >= v_max_sessions THEN
        -- Деактивируем самую старую сессию
        UPDATE sessions
        SET is_active = FALSE
        WHERE session_id = (
            SELECT session_id FROM sessions
            WHERE user_id = v_user.user_id AND is_active = TRUE
            ORDER BY created_at ASC
            LIMIT 1
        );
    END IF;

    -- 7. Генерация токена сессии
    v_token := encode(gen_random_bytes(64), 'hex');

    -- 8. Создание сессии
    INSERT INTO sessions (user_id, token, ip_address, user_agent, expires_at)
    VALUES (
        v_user.user_id,
        v_token,
        p_ip,
        p_user_agent,
        CURRENT_TIMESTAMP + (v_session_hours || ' hours')::INTERVAL
    );

    -- 9. Формирование успешного результата
    v_result.success := TRUE;
    v_result.token := v_token;
    v_result.user_id := v_user.user_id;
    v_result.role_name := v_user.role_name;
    v_result.message := 'Аутентификация успешна';

    RETURN v_result;
END;
$$ LANGUAGE plpgsql SECURITY DEFINER;

COMMENT ON FUNCTION authenticate_user IS 'Аутентификация: проверка пароля, блокировка при 5 неудачных попытках, создание сессии (8 часов, макс. 3)';

-- ============================================================
-- 5. ФУНКЦИЯ: Валидация сессии
-- Вызывается middleware при каждом HTTP-запросе
-- ============================================================

CREATE TYPE session_info AS (
    is_valid   BOOLEAN,
    user_id    INTEGER,
    role_name  VARCHAR(50),
    login      VARCHAR(50)
);

CREATE OR REPLACE FUNCTION validate_session(p_token VARCHAR(256))
RETURNS session_info AS $$
DECLARE
    v_result  session_info;
    v_session RECORD;
BEGIN
    v_result.is_valid := FALSE;
    v_result.user_id := NULL;
    v_result.role_name := NULL;
    v_result.login := NULL;

    -- Поиск активной непросроченной сессии
    SELECT s.user_id, s.expires_at, u.login, u.is_active, r.role_name
    INTO v_session
    FROM sessions s
    JOIN users u ON u.user_id = s.user_id
    LEFT JOIN user_roles ur ON ur.user_id = s.user_id
    LEFT JOIN roles r ON r.role_id = ur.role_id
    WHERE s.token = p_token
      AND s.is_active = TRUE;

    IF NOT FOUND THEN
        RETURN v_result;
    END IF;

    -- Проверка срока действия
    IF v_session.expires_at <= CURRENT_TIMESTAMP THEN
        UPDATE sessions SET is_active = FALSE WHERE token = p_token;
        RETURN v_result;
    END IF;

    -- Проверка активности пользователя
    IF NOT v_session.is_active THEN
        UPDATE sessions SET is_active = FALSE WHERE token = p_token;
        RETURN v_result;
    END IF;

    -- Сессия валидна
    v_result.is_valid := TRUE;
    v_result.user_id := v_session.user_id;
    v_result.role_name := v_session.role_name;
    v_result.login := v_session.login;

    RETURN v_result;
END;
$$ LANGUAGE plpgsql SECURITY DEFINER;

COMMENT ON FUNCTION validate_session IS 'Проверка токена сессии: валидность, срок действия, активность пользователя';

-- ============================================================
-- 6. ФУНКЦИЯ: Выход из системы (деактивация сессии)
-- ============================================================

CREATE OR REPLACE FUNCTION logout_session(p_token VARCHAR(256))
RETURNS BOOLEAN AS $$
DECLARE
    v_updated INTEGER;
BEGIN
    UPDATE sessions SET is_active = FALSE
    WHERE token = p_token AND is_active = TRUE;

    GET DIAGNOSTICS v_updated = ROW_COUNT;
    RETURN v_updated > 0;
END;
$$ LANGUAGE plpgsql SECURITY DEFINER;

COMMENT ON FUNCTION logout_session IS 'Деактивация сессии по токену (выход из системы)';

-- ============================================================
-- 7. ФУНКЦИЯ: Выход из всех сессий пользователя
-- ============================================================

CREATE OR REPLACE FUNCTION logout_all_sessions(p_user_id INTEGER)
RETURNS INTEGER AS $$
DECLARE
    v_count INTEGER;
BEGIN
    UPDATE sessions SET is_active = FALSE
    WHERE user_id = p_user_id AND is_active = TRUE;

    GET DIAGNOSTICS v_count = ROW_COUNT;
    RETURN v_count;
END;
$$ LANGUAGE plpgsql SECURITY DEFINER;

COMMENT ON FUNCTION logout_all_sessions IS 'Деактивация всех сессий пользователя';

-- ============================================================
-- 8. ФУНКЦИЯ: Очистка истекших сессий
-- ============================================================

CREATE OR REPLACE FUNCTION cleanup_expired_sessions()
RETURNS INTEGER AS $$
DECLARE
    v_count INTEGER;
BEGIN
    UPDATE sessions SET is_active = FALSE
    WHERE is_active = TRUE AND expires_at <= CURRENT_TIMESTAMP;

    GET DIAGNOSTICS v_count = ROW_COUNT;
    RETURN v_count;
END;
$$ LANGUAGE plpgsql SECURITY DEFINER;

COMMENT ON FUNCTION cleanup_expired_sessions IS 'Деактивация всех просроченных сессий (вызывать периодически)';

-- ============================================================
-- 9. ФУНКЦИЯ: Смена пароля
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
    -- Получаем текущий хеш
    SELECT password_hash INTO v_current_hash
    FROM users WHERE user_id = p_user_id;

    IF NOT FOUND THEN
        RAISE EXCEPTION 'Пользователь не найден';
    END IF;

    -- Проверяем старый пароль
    IF v_current_hash != crypt(p_old_password, v_current_hash) THEN
        RAISE EXCEPTION 'Текущий пароль неверен';
    END IF;

    -- Генерируем новые соль и хеш
    v_new_salt := gen_salt('bf', 12);
    v_new_hash := crypt(p_new_password, v_new_salt);

    -- Обновляем пароль
    UPDATE users
    SET password_hash = v_new_hash,
        salt = v_new_salt
    WHERE user_id = p_user_id;

    -- Инвалидируем все сессии кроме текущей (безопасность)
    UPDATE sessions SET is_active = FALSE
    WHERE user_id = p_user_id AND is_active = TRUE;

    RETURN TRUE;
END;
$$ LANGUAGE plpgsql SECURITY DEFINER;

COMMENT ON FUNCTION change_password IS 'Смена пароля: проверка старого, хеширование нового, инвалидация сессий';

-- ============================================================
-- 10. ФУНКЦИЯ: Сброс пароля (только для it_head / enterprise_admin)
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
    -- Проверяем роль вызывающего
    v_caller_role := current_user_role();
    IF v_caller_role IS NULL OR v_caller_role NOT IN ('it_head', 'enterprise_admin') THEN
        RAISE EXCEPTION 'Недостаточно прав для сброса пароля';
    END IF;

    -- Генерируем новые соль и хеш
    v_new_salt := gen_salt('bf', 12);
    v_new_hash := crypt(p_new_password, v_new_salt);

    -- Обновляем пароль
    UPDATE users
    SET password_hash = v_new_hash,
        salt = v_new_salt,
        failed_attempts = 0,
        locked_until = NULL
    WHERE user_id = p_target_user_id;

    IF NOT FOUND THEN
        RAISE EXCEPTION 'Пользователь не найден';
    END IF;

    -- Инвалидируем все сессии пользователя
    UPDATE sessions SET is_active = FALSE
    WHERE user_id = p_target_user_id AND is_active = TRUE;

    RETURN TRUE;
END;
$$ LANGUAGE plpgsql SECURITY DEFINER;

COMMENT ON FUNCTION reset_password IS 'Сброс пароля администратором (it_head/enterprise_admin): новый хеш, сброс блокировки, инвалидация сессий';

-- ============================================================
-- 11. ПРАВА НА ФУНКЦИИ
-- ============================================================

-- Только сервисная роль вызывает функции аутентификации
REVOKE ALL ON FUNCTION register_user(VARCHAR, TEXT, VARCHAR, VARCHAR, VARCHAR, VARCHAR) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION register_user(VARCHAR, TEXT, VARCHAR, VARCHAR, VARCHAR, VARCHAR) TO role_app_service;

REVOKE ALL ON FUNCTION authenticate_user(VARCHAR, TEXT, VARCHAR, TEXT) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION authenticate_user(VARCHAR, TEXT, VARCHAR, TEXT) TO role_app_service;

REVOKE ALL ON FUNCTION validate_session(VARCHAR) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION validate_session(VARCHAR) TO role_app_service;

REVOKE ALL ON FUNCTION logout_session(VARCHAR) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION logout_session(VARCHAR) TO role_app_service;
GRANT EXECUTE ON FUNCTION logout_session(VARCHAR) TO role_customer;
GRANT EXECUTE ON FUNCTION logout_session(VARCHAR) TO role_it_specialist;
GRANT EXECUTE ON FUNCTION logout_session(VARCHAR) TO role_it_head;
GRANT EXECUTE ON FUNCTION logout_session(VARCHAR) TO role_enterprise_admin;

REVOKE ALL ON FUNCTION logout_all_sessions(INTEGER) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION logout_all_sessions(INTEGER) TO role_app_service;
GRANT EXECUTE ON FUNCTION logout_all_sessions(INTEGER) TO role_it_head;

REVOKE ALL ON FUNCTION cleanup_expired_sessions() FROM PUBLIC;
GRANT EXECUTE ON FUNCTION cleanup_expired_sessions() TO role_app_service;

REVOKE ALL ON FUNCTION change_password(INTEGER, TEXT, TEXT) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION change_password(INTEGER, TEXT, TEXT) TO role_app_service;

REVOKE ALL ON FUNCTION reset_password(INTEGER, TEXT) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION reset_password(INTEGER, TEXT) TO role_app_service;

-- ============================================================
-- КОНЕЦ МОДУЛЯ 4: Аутентификация и сессии
-- ============================================================
