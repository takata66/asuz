-- ============================================================
-- АСУЗ - Модуль 2: Проектирование модели доступа к данным (RBAC)
-- Файл: 04_rbac.sql
-- Описание: Создание PostgreSQL-ролей, разграничение привилегий
--           на уровне таблиц, столбцов и последовательностей
-- Выполнять после 01_schema.sql, 02_indexes.sql, 03_seed_data.sql
-- от имени суперпользователя postgres, подключившись к asuz_db
-- ============================================================

-- ============================================================
-- 1. СОЗДАНИЕ ГРУППОВЫХ РОЛЕЙ (без права логина - шаблоны)
-- ============================================================

-- Удаляем если существуют (для идемпотентности)
DO $$
BEGIN
    -- Отзываем все привилегии перед удалением
    PERFORM 1 FROM pg_roles WHERE rolname = 'role_customer';
    IF FOUND THEN
        REVOKE ALL PRIVILEGES ON ALL TABLES IN SCHEMA public FROM role_customer;
        REVOKE ALL PRIVILEGES ON ALL SEQUENCES IN SCHEMA public FROM role_customer;
        REVOKE USAGE ON SCHEMA public FROM role_customer;
    END IF;

    PERFORM 1 FROM pg_roles WHERE rolname = 'role_it_specialist';
    IF FOUND THEN
        REVOKE ALL PRIVILEGES ON ALL TABLES IN SCHEMA public FROM role_it_specialist;
        REVOKE ALL PRIVILEGES ON ALL SEQUENCES IN SCHEMA public FROM role_it_specialist;
        REVOKE USAGE ON SCHEMA public FROM role_it_specialist;
    END IF;

    PERFORM 1 FROM pg_roles WHERE rolname = 'role_it_head';
    IF FOUND THEN
        REVOKE ALL PRIVILEGES ON ALL TABLES IN SCHEMA public FROM role_it_head;
        REVOKE ALL PRIVILEGES ON ALL SEQUENCES IN SCHEMA public FROM role_it_head;
        REVOKE USAGE ON SCHEMA public FROM role_it_head;
    END IF;

    PERFORM 1 FROM pg_roles WHERE rolname = 'role_enterprise_admin';
    IF FOUND THEN
        REVOKE ALL PRIVILEGES ON ALL TABLES IN SCHEMA public FROM role_enterprise_admin;
        REVOKE ALL PRIVILEGES ON ALL SEQUENCES IN SCHEMA public FROM role_enterprise_admin;
        REVOKE USAGE ON SCHEMA public FROM role_enterprise_admin;
    END IF;

    PERFORM 1 FROM pg_roles WHERE rolname = 'role_app_service';
    IF FOUND THEN
        REVOKE ALL PRIVILEGES ON ALL TABLES IN SCHEMA public FROM role_app_service;
        REVOKE ALL PRIVILEGES ON ALL SEQUENCES IN SCHEMA public FROM role_app_service;
        REVOKE USAGE ON SCHEMA public FROM role_app_service;
    END IF;
END
$$;

DROP ROLE IF EXISTS role_customer;
DROP ROLE IF EXISTS role_it_specialist;
DROP ROLE IF EXISTS role_it_head;
DROP ROLE IF EXISTS role_enterprise_admin;
DROP ROLE IF EXISTS role_app_service;

-- Заказчик: подает заявки, просматривает свои данные, отвечает на уточнения
CREATE ROLE role_customer NOLOGIN;
COMMENT ON ROLE role_customer IS 'Заказчик - внутренний пользователь предприятия';

-- IT-специалист: выполняет задачи, логирует работу, запрашивает уточнения
CREATE ROLE role_it_specialist NOLOGIN;
COMMENT ON ROLE role_it_specialist IS 'IT-специалист - исполнитель задач IT-отдела';

-- Руководитель IT-отдела: управление командой, контроль качества, отчеты, бэкапы
CREATE ROLE role_it_head NOLOGIN;
COMMENT ON ROLE role_it_head IS 'Руководитель IT-отдела - надзор и управление';

-- Администратор предприятия: настройка SLA, просмотр KPI
CREATE ROLE role_enterprise_admin NOLOGIN;
COMMENT ON ROLE role_enterprise_admin IS 'Администратор предприятия - SLA, KPI, отчеты';

-- Сервисная роль приложения: Node.js подключается под ней, затем SET ROLE
CREATE ROLE role_app_service NOLOGIN;
COMMENT ON ROLE role_app_service IS 'Сервисная роль приложения (Node.js backend)';

-- ============================================================
-- 2. СЕРВИСНАЯ РОЛЬ: ПРАВО ПЕРЕКЛЮЧАТЬСЯ НА ЛЮБУЮ БИЗНЕС-РОЛЬ
-- ============================================================

-- app_service может переключаться на любую бизнес-роль через SET ROLE
GRANT role_customer         TO role_app_service;
GRANT role_it_specialist    TO role_app_service;
GRANT role_it_head          TO role_app_service;
GRANT role_enterprise_admin TO role_app_service;

-- ============================================================
-- 3. СОЗДАНИЕ ПОЛЬЗОВАТЕЛЯ ДЛЯ ПОДКЛЮЧЕНИЯ ПРИЛОЖЕНИЯ
-- ============================================================

-- Удаляем если существует
DO $$
BEGIN
    PERFORM 1 FROM pg_roles WHERE rolname = 'asuz_app';
    IF FOUND THEN
        REVOKE ALL PRIVILEGES ON ALL TABLES IN SCHEMA public FROM asuz_app;
        REVOKE ALL PRIVILEGES ON ALL SEQUENCES IN SCHEMA public FROM asuz_app;
        REVOKE USAGE ON SCHEMA public FROM asuz_app;
    END IF;
END
$$;

DROP ROLE IF EXISTS asuz_app;

-- Логин-роль для приложения (наследует привилегии role_app_service)
CREATE ROLE asuz_app WITH LOGIN PASSWORD 'AsuzApp_2026!Secure' INHERIT;
GRANT role_app_service TO asuz_app;

COMMENT ON ROLE asuz_app IS 'Логин-пользователь для подключения Node.js приложения';

-- ============================================================
-- 4. ДОСТУП К СХЕМЕ
-- ============================================================

GRANT USAGE ON SCHEMA public TO role_customer;
GRANT USAGE ON SCHEMA public TO role_it_specialist;
GRANT USAGE ON SCHEMA public TO role_it_head;
GRANT USAGE ON SCHEMA public TO role_enterprise_admin;
GRANT USAGE ON SCHEMA public TO role_app_service;

-- ============================================================
-- 5. ОТЗЫВ ПРИВИЛЕГИЙ ПО УМОЛЧАНИЮ (принцип минимальных привилегий)
-- ============================================================

-- Отзываем все привилегии по умолчанию у PUBLIC
REVOKE ALL ON ALL TABLES IN SCHEMA public FROM PUBLIC;
REVOKE ALL ON ALL SEQUENCES IN SCHEMA public FROM PUBLIC;

-- ============================================================
-- 6. ПРИВИЛЕГИИ role_app_service (полный доступ для бэкенда)
-- Приложение подключается как asuz_app -> наследует role_app_service
-- Затем через SET ROLE переключается на бизнес-роль
-- ============================================================

GRANT SELECT, INSERT, UPDATE, DELETE ON ALL TABLES IN SCHEMA public TO role_app_service;
GRANT USAGE, SELECT ON ALL SEQUENCES IN SCHEMA public TO role_app_service;

-- ============================================================
-- 7. ПРИВИЛЕГИИ role_customer (Заказчик)
-- ============================================================

-- users: видит только свои данные (ограничение через RLS в Модуле 3)
GRANT SELECT ON users TO role_customer;

-- roles, user_roles: может видеть свои роли
GRANT SELECT ON roles TO role_customer;
GRANT SELECT ON user_roles TO role_customer;

-- departments: справочник подразделений (для формы заявки)
GRANT SELECT ON departments TO role_customer;

-- locations: справочник местоположений (для формы заявки)
GRANT SELECT ON locations TO role_customer;

-- employees: чтение для автоназначения
GRANT SELECT ON employees TO role_customer;

-- task_categories: справочник категорий (для формы заявки)
GRANT SELECT ON task_categories TO role_customer;

-- skills, employee_skills, category_required_skills: чтение для автоназначения
GRANT SELECT ON skills TO role_customer;
GRANT SELECT ON employee_skills TO role_customer;
GRANT SELECT ON category_required_skills TO role_customer;

-- sla_rules: чтение для определения SLA при создании заявки
GRANT SELECT ON sla_rules TO role_customer;

-- requests: создает заявки, видит свои (RLS ограничит)
GRANT SELECT, INSERT ON requests TO role_customer;

-- tasks: видит и создаёт задачи по своим заявкам (RLS ограничит)
GRANT SELECT, INSERT ON tasks TO role_customer;

-- statuses: справочник статусов
GRANT SELECT ON statuses TO role_customer;

-- status_history: просмотр и создание записей (RLS ограничит)
GRANT SELECT, INSERT ON status_history TO role_customer;

-- assignment_log: чтение и создание записей при автоназначении
GRANT SELECT, INSERT ON assignment_log TO role_customer;
GRANT SELECT ON status_history TO role_customer;

-- assignment_log: не нужен заказчику
-- (нет GRANT)

-- work_logs: не нужны заказчику
-- (нет GRANT)

-- quality_reviews: не нужны заказчику
-- (нет GRANT)

-- clarification_requests: просмотр и ответ на уточнения
GRANT SELECT ON clarification_requests TO role_customer;
GRANT UPDATE (answer, answered_at) ON clarification_requests TO role_customer;

-- notifications: видит свои, отмечает прочитанными, создаёт (через систему)
GRANT SELECT, INSERT ON notifications TO role_customer;
GRANT UPDATE (is_read) ON notifications TO role_customer;

-- task_attachments: загружает вложения к своим заявкам, просматривает
GRANT SELECT, INSERT ON task_attachments TO role_customer;

-- security_log: нет доступа
-- (нет GRANT)

-- materials, materials_logs: нет доступа
-- (нет GRANT)

-- Последовательности для INSERT
GRANT USAGE ON SEQUENCE requests_request_id_seq TO role_customer;
GRANT USAGE ON SEQUENCE tasks_task_id_seq TO role_customer;
GRANT USAGE ON SEQUENCE status_history_history_id_seq TO role_customer;
GRANT USAGE ON SEQUENCE assignment_log_assignment_id_seq TO role_customer;
GRANT USAGE ON SEQUENCE task_attachments_attachment_id_seq TO role_customer;
GRANT USAGE ON SEQUENCE notifications_notification_id_seq TO role_customer;

-- ============================================================
-- 8. ПРИВИЛЕГИИ role_it_specialist (IT-специалист)
-- ============================================================

-- users: видит свои данные (RLS)
GRANT SELECT ON users TO role_it_specialist;

-- roles, user_roles: свои роли
GRANT SELECT ON roles TO role_it_specialist;
GRANT SELECT ON user_roles TO role_it_specialist;

-- departments: справочник
GRANT SELECT ON departments TO role_it_specialist;

-- locations: справочник
GRANT SELECT ON locations TO role_it_specialist;

-- employees: видит данные (свои через RLS)
GRANT SELECT ON employees TO role_it_specialist;

-- task_categories: справочник
GRANT SELECT ON task_categories TO role_it_specialist;

-- skills: справочник
GRANT SELECT ON skills TO role_it_specialist;

-- employee_skills: свои навыки (RLS)
GRANT SELECT ON employee_skills TO role_it_specialist;

-- category_required_skills: справочник требований
GRANT SELECT ON category_required_skills TO role_it_specialist;

-- sla_rules: просмотр для понимания дедлайнов
GRANT SELECT ON sla_rules TO role_it_specialist;

-- requests: просмотр заявок по назначенным задачам (RLS)
GRANT SELECT ON requests TO role_it_specialist;

-- tasks: просмотр и обновление назначенных задач (RLS)
GRANT SELECT, UPDATE ON tasks TO role_it_specialist;

-- statuses: справочник
GRANT SELECT ON statuses TO role_it_specialist;

-- status_history: просмотр и добавление записей
GRANT SELECT, INSERT ON status_history TO role_it_specialist;

-- assignment_log: просмотр назначений (RLS)
GRANT SELECT ON assignment_log TO role_it_specialist;

-- work_logs: создание и обновление рабочих записей
GRANT SELECT, INSERT, UPDATE ON work_logs TO role_it_specialist;

-- quality_reviews: просмотр проверок своих задач
GRANT SELECT ON quality_reviews TO role_it_specialist;

-- clarification_requests: создание запросов уточнений
GRANT SELECT, INSERT ON clarification_requests TO role_it_specialist;

-- notifications: свои уведомления, создаёт (через систему)
GRANT SELECT, INSERT ON notifications TO role_it_specialist;
GRANT UPDATE (is_read) ON notifications TO role_it_specialist;

-- task_attachments: загрузка и просмотр вложений
GRANT SELECT, INSERT ON task_attachments TO role_it_specialist;

-- security_log: нет доступа
-- (нет GRANT)

-- materials: просмотр и списание (обновление количества)
GRANT SELECT, UPDATE ON materials TO role_it_specialist;

-- materials_logs: списание материалов
GRANT SELECT, INSERT ON materials_logs TO role_it_specialist;

-- Последовательности для INSERT
GRANT USAGE ON SEQUENCE status_history_history_id_seq TO role_it_specialist;
GRANT USAGE ON SEQUENCE work_logs_work_log_id_seq TO role_it_specialist;
GRANT USAGE ON SEQUENCE clarification_requests_clarification_id_seq TO role_it_specialist;
GRANT USAGE ON SEQUENCE task_attachments_attachment_id_seq TO role_it_specialist;
GRANT USAGE ON SEQUENCE materials_logs_materials_log_id_seq TO role_it_specialist;
GRANT USAGE ON SEQUENCE notifications_notification_id_seq TO role_it_specialist;

-- ============================================================
-- 9. ПРИВИЛЕГИИ role_it_head (Руководитель IT-отдела)
-- ============================================================

-- users: полный просмотр пользователей
GRANT SELECT ON users TO role_it_head;

-- roles, user_roles: управление ролями
GRANT SELECT ON roles TO role_it_head;
GRANT SELECT, INSERT, DELETE ON user_roles TO role_it_head;

-- departments: полное управление подразделениями
GRANT SELECT, INSERT, UPDATE, DELETE ON departments TO role_it_head;

-- locations: полное управление местоположениями
GRANT SELECT, INSERT, UPDATE, DELETE ON locations TO role_it_head;

-- employees: полное управление сотрудниками IT-отдела
GRANT SELECT, INSERT, UPDATE, DELETE ON employees TO role_it_head;

-- task_categories: управление категориями задач
GRANT SELECT, INSERT, UPDATE, DELETE ON task_categories TO role_it_head;

-- skills: управление навыками
GRANT SELECT, INSERT, UPDATE, DELETE ON skills TO role_it_head;

-- employee_skills: управление навыками сотрудников
GRANT SELECT, INSERT, UPDATE, DELETE ON employee_skills TO role_it_head;

-- category_required_skills: управление требованиями к навыкам
GRANT SELECT, INSERT, UPDATE, DELETE ON category_required_skills TO role_it_head;

-- sla_rules: просмотр SLA (создание - у enterprise_admin)
GRANT SELECT ON sla_rules TO role_it_head;

-- requests: полный просмотр всех заявок
GRANT SELECT ON requests TO role_it_head;

-- tasks: полное управление задачами
GRANT SELECT, INSERT, UPDATE ON tasks TO role_it_head;

-- statuses: справочник
GRANT SELECT ON statuses TO role_it_head;

-- status_history: полный доступ
GRANT SELECT, INSERT ON status_history TO role_it_head;

-- assignment_log: полное управление назначениями
GRANT SELECT, INSERT, UPDATE ON assignment_log TO role_it_head;

-- work_logs: просмотр журнала работ
GRANT SELECT ON work_logs TO role_it_head;

-- quality_reviews: проведение проверок качества
GRANT SELECT, INSERT ON quality_reviews TO role_it_head;

-- clarification_requests: просмотр
GRANT SELECT ON clarification_requests TO role_it_head;

-- notifications: свои уведомления, создаёт (через систему)
GRANT SELECT, INSERT ON notifications TO role_it_head;
GRANT UPDATE (is_read) ON notifications TO role_it_head;

-- task_attachments: просмотр вложений
GRANT SELECT ON task_attachments TO role_it_head;

-- security_log: просмотр журнала безопасности
GRANT SELECT ON security_log TO role_it_head;

-- materials: полное управление материалами
GRANT SELECT, INSERT, UPDATE, DELETE ON materials TO role_it_head;

-- materials_logs: просмотр журнала
GRANT SELECT ON materials_logs TO role_it_head;

-- Последовательности для INSERT
GRANT USAGE ON SEQUENCE departments_department_id_seq TO role_it_head;
GRANT USAGE ON SEQUENCE locations_location_id_seq TO role_it_head;
GRANT USAGE ON SEQUENCE employees_employee_id_seq TO role_it_head;
GRANT USAGE ON SEQUENCE task_categories_category_id_seq TO role_it_head;
GRANT USAGE ON SEQUENCE skills_skill_id_seq TO role_it_head;
GRANT USAGE ON SEQUENCE tasks_task_id_seq TO role_it_head;
GRANT USAGE ON SEQUENCE status_history_history_id_seq TO role_it_head;
GRANT USAGE ON SEQUENCE assignment_log_assignment_id_seq TO role_it_head;
GRANT USAGE ON SEQUENCE quality_reviews_review_id_seq TO role_it_head;
GRANT USAGE ON SEQUENCE materials_material_id_seq TO role_it_head;
GRANT USAGE ON SEQUENCE notifications_notification_id_seq TO role_it_head;

-- ============================================================
-- 10. ПРИВИЛЕГИИ role_enterprise_admin (Администратор предприятия)
-- ============================================================

-- users: ограниченный просмотр
GRANT SELECT ON users TO role_enterprise_admin;

-- roles: просмотр
GRANT SELECT ON roles TO role_enterprise_admin;

-- user_roles: просмотр
GRANT SELECT ON user_roles TO role_enterprise_admin;

-- departments: просмотр и управление структурой предприятия
GRANT SELECT, INSERT, UPDATE ON departments TO role_enterprise_admin;

-- locations: просмотр
GRANT SELECT ON locations TO role_enterprise_admin;

-- employees: просмотр
GRANT SELECT ON employees TO role_enterprise_admin;

-- task_categories: просмотр и управление категориями
GRANT SELECT, INSERT, UPDATE ON task_categories TO role_enterprise_admin;

-- skills: просмотр
GRANT SELECT ON skills TO role_enterprise_admin;

-- employee_skills: нет
-- category_required_skills: нет

-- sla_rules: полное управление SLA
GRANT SELECT, INSERT, UPDATE, DELETE ON sla_rules TO role_enterprise_admin;

-- requests: просмотр (для отчетов)
GRANT SELECT ON requests TO role_enterprise_admin;

-- tasks: просмотр (для отчетов)
GRANT SELECT ON tasks TO role_enterprise_admin;

-- statuses: справочник
GRANT SELECT ON statuses TO role_enterprise_admin;

-- status_history: просмотр (для отчетов)
GRANT SELECT ON status_history TO role_enterprise_admin;

-- assignment_log: просмотр (для отчетов)
GRANT SELECT ON assignment_log TO role_enterprise_admin;

-- work_logs: просмотр (для отчетов)
GRANT SELECT ON work_logs TO role_enterprise_admin;

-- quality_reviews: просмотр (для KPI)
GRANT SELECT ON quality_reviews TO role_enterprise_admin;

-- clarification_requests: нет доступа

-- notifications: свои уведомления, создаёт (через систему)
GRANT SELECT, INSERT ON notifications TO role_enterprise_admin;
GRANT UPDATE (is_read) ON notifications TO role_enterprise_admin;

-- task_attachments: нет доступа

-- security_log: нет доступа

-- materials: просмотр
GRANT SELECT ON materials TO role_enterprise_admin;

-- materials_logs: просмотр (для отчетов)
GRANT SELECT ON materials_logs TO role_enterprise_admin;

-- Последовательности для INSERT
GRANT USAGE ON SEQUENCE sla_rules_sla_id_seq TO role_enterprise_admin;
GRANT USAGE ON SEQUENCE departments_department_id_seq TO role_enterprise_admin;
GRANT USAGE ON SEQUENCE task_categories_category_id_seq TO role_enterprise_admin;
GRANT USAGE ON SEQUENCE notifications_notification_id_seq TO role_enterprise_admin;

-- ============================================================
-- 11. ПРИВИЛЕГИИ НА УРОВНЕ СТОЛБЦОВ (чувствительные данные)
-- ============================================================

-- password_hash и salt: доступ ТОЛЬКО через role_app_service
-- Все бизнес-роли НЕ имеют доступа к этим столбцам
-- Это достигается тем, что мы выдали SELECT на таблицу users,
-- но при шифровании (Модуль 7) эти поля будут экранированы через VIEW.
-- Дополнительно: явный запрет для бизнес-ролей на чтение хешей

-- Заменяем общий SELECT на users для бизнес-ролей
-- на SELECT к конкретным столбцам (без password_hash и salt)

REVOKE SELECT ON users FROM role_customer;
REVOKE SELECT ON users FROM role_it_specialist;
REVOKE SELECT ON users FROM role_it_head;
REVOKE SELECT ON users FROM role_enterprise_admin;

-- Заказчик: видит только базовые данные
GRANT SELECT (user_id, login, last_name, first_name, email, phone, is_active, created_at)
    ON users TO role_customer;

-- IT-специалист: видит базовые данные коллег
GRANT SELECT (user_id, login, last_name, first_name, email, phone, is_active, created_at)
    ON users TO role_it_specialist;

-- Руководитель IT: видит все кроме хешей
GRANT SELECT (user_id, login, last_name, first_name, email, phone, is_active,
              failed_attempts, locked_until, created_at)
    ON users TO role_it_head;

-- Администратор предприятия: видит базовые данные
GRANT SELECT (user_id, login, last_name, first_name, email, is_active, created_at)
    ON users TO role_enterprise_admin;

-- ============================================================
-- 12. ФУНКЦИЯ ДЛЯ УСТАНОВКИ КОНТЕКСТА СЕССИИ
-- Вызывается приложением при каждом запросе
-- ============================================================

CREATE OR REPLACE FUNCTION set_session_context(
    p_user_id   INTEGER,
    p_user_role VARCHAR(50)
)
RETURNS VOID AS $$
BEGIN
    -- Устанавливаем переменные сессии для RLS (Модуль 3) и аудита (Модуль 6)
    PERFORM set_config('app.current_user_id', p_user_id::TEXT, TRUE);
    PERFORM set_config('app.current_user_role', p_user_role, TRUE);
END;
$$ LANGUAGE plpgsql SECURITY DEFINER;

-- Доступ к функции для сервисной роли
REVOKE ALL ON FUNCTION set_session_context(INTEGER, VARCHAR) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION set_session_context(INTEGER, VARCHAR) TO role_app_service;

COMMENT ON FUNCTION set_session_context IS
    'Устанавливает контекст пользователя для текущей транзакции (user_id, role). '
    'Используется middleware для RLS и аудита.';

-- ============================================================
-- 13. ВСПОМОГАТЕЛЬНЫЕ ФУНКЦИИ ДЛЯ ПОЛУЧЕНИЯ КОНТЕКСТА
-- ============================================================

-- Получить ID текущего пользователя из контекста сессии
CREATE OR REPLACE FUNCTION current_user_id()
RETURNS INTEGER AS $$
BEGIN
    RETURN NULLIF(current_setting('app.current_user_id', TRUE), '')::INTEGER;
EXCEPTION
    WHEN OTHERS THEN RETURN NULL;
END;
$$ LANGUAGE plpgsql STABLE SECURITY DEFINER;

COMMENT ON FUNCTION current_user_id IS
    'Возвращает user_id текущего пользователя из переменной сессии app.current_user_id';

-- Получить роль текущего пользователя из контекста сессии
CREATE OR REPLACE FUNCTION current_user_role()
RETURNS VARCHAR AS $$
BEGIN
    RETURN NULLIF(current_setting('app.current_user_role', TRUE), '');
EXCEPTION
    WHEN OTHERS THEN RETURN NULL;
END;
$$ LANGUAGE plpgsql STABLE SECURITY DEFINER;

COMMENT ON FUNCTION current_user_role IS
    'Возвращает роль текущего пользователя из переменной сессии app.current_user_role';

-- Доступ к вспомогательным функциям для всех бизнес-ролей
GRANT EXECUTE ON FUNCTION current_user_id() TO role_customer;
GRANT EXECUTE ON FUNCTION current_user_id() TO role_it_specialist;
GRANT EXECUTE ON FUNCTION current_user_id() TO role_it_head;
GRANT EXECUTE ON FUNCTION current_user_id() TO role_enterprise_admin;
GRANT EXECUTE ON FUNCTION current_user_id() TO role_app_service;

GRANT EXECUTE ON FUNCTION current_user_role() TO role_customer;
GRANT EXECUTE ON FUNCTION current_user_role() TO role_it_specialist;
GRANT EXECUTE ON FUNCTION current_user_role() TO role_it_head;
GRANT EXECUTE ON FUNCTION current_user_role() TO role_enterprise_admin;
GRANT EXECUTE ON FUNCTION current_user_role() TO role_app_service;

-- ============================================================
-- 14. ПРЕДСТАВЛЕНИЕ МАТРИЦЫ ДОСТУПА (для документации и аудита)
-- ============================================================

CREATE OR REPLACE VIEW v_rbac_matrix AS
SELECT
    r.rolname                           AS role_name,
    t.schemaname || '.' || t.tablename  AS table_name,
    HAS_TABLE_PRIVILEGE(r.rolname, t.schemaname || '.' || t.tablename, 'SELECT')  AS can_select,
    HAS_TABLE_PRIVILEGE(r.rolname, t.schemaname || '.' || t.tablename, 'INSERT')  AS can_insert,
    HAS_TABLE_PRIVILEGE(r.rolname, t.schemaname || '.' || t.tablename, 'UPDATE')  AS can_update,
    HAS_TABLE_PRIVILEGE(r.rolname, t.schemaname || '.' || t.tablename, 'DELETE')  AS can_delete
FROM pg_roles r
CROSS JOIN pg_tables t
WHERE t.schemaname = 'public'
  AND r.rolname IN ('role_customer', 'role_it_specialist', 'role_it_head', 'role_enterprise_admin', 'role_app_service')
ORDER BY r.rolname, t.tablename;

GRANT SELECT ON v_rbac_matrix TO role_it_head;

COMMENT ON VIEW v_rbac_matrix IS 'Матрица доступа: какие роли имеют какие привилегии на таблицы';

-- ============================================================
-- КОНЕЦ МОДУЛЯ 2: RBAC
-- ============================================================
