-- ============================================================
-- АСУЗ — Автоматизированная система управления задачами
-- Скрипт 00: Создание базы данных
-- Выполнять от имени суперпользователя PostgreSQL (postgres)
-- ============================================================

-- Удалить БД если существует (ВНИМАНИЕ: уничтожит все данные!)
-- DROP DATABASE IF EXISTS asuz_db;

CREATE DATABASE asuz_db
    WITH
    ENCODING = 'UTF8'
    LC_COLLATE = 'Russian_Russia.1251'
    LC_CTYPE = 'Russian_Russia.1251'
    TEMPLATE = template0
    CONNECTION LIMIT = -1;

-- После создания БД подключитесь к ней:
-- \c asuz_db

COMMENT ON DATABASE asuz_db IS 'Автоматизированная система управления задачами (АСУЗ)';
