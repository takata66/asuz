-- ============================================================
-- Migration: MEK stored in .env, passed to init_encryption_session()
-- Файл оставлен для совместимости. Функции get_master_key и
-- init_encryption_session_auto более не используются приложением.
-- MEK передаётся из переменной окружения ENCRYPTION_MEK
-- через вызов init_encryption_session($1) в pool.js.
-- ============================================================

-- Drop obsolete functions (if exist)
DROP FUNCTION IF EXISTS init_encryption_session_auto(VARCHAR);
DROP FUNCTION IF EXISTS get_master_key();

-- master_key_store table is no longer needed
DROP TABLE IF EXISTS master_key_store;
