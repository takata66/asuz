-- ============================================================
-- АСУЗ - Модуль 3: Разграничение доступа на уровне данных (RLS)
-- Файл: 05_rls.sql
-- Описание: Row-Level Security - политики изоляции строк
--           по ролям и идентичности пользователя
-- Выполнять после 04_rbac.sql от суперпользователя postgres
-- ВАЖНО: также выполнить 05a_rls_helpers.sql для вспомогательных
--         SECURITY DEFINER функций (предотвращают рекурсию RLS)
-- ============================================================

-- ============================================================
-- 0. ВСПОМОГАТЕЛЬНЫЕ ФУНКЦИИ (SECURITY DEFINER)
-- Выносим чтение employees/assignment_log в отдельные функции,
-- чтобы избежать рекурсии при применении RLS-политик.
-- ============================================================
-- (см. файл 05a_rls_helpers.sql)

-- ============================================================
-- 1. ТАБЛИЦА requests (Заявки)
-- ============================================================

ALTER TABLE requests ENABLE ROW LEVEL SECURITY;
ALTER TABLE requests FORCE ROW LEVEL SECURITY;

-- Заказчик: видит и создает только свои заявки
CREATE POLICY requests_customer_select ON requests
    FOR SELECT TO role_customer
    USING (customer_id = current_user_id());

CREATE POLICY requests_customer_insert ON requests
    FOR INSERT TO role_customer
    WITH CHECK (customer_id = current_user_id());

-- IT-специалист: видит заявки только по назначенным ему задачам
CREATE POLICY requests_specialist_select ON requests
    FOR SELECT TO role_it_specialist
    USING (
        request_id IN (
            SELECT t.request_id
            FROM tasks t
            JOIN assignment_log al ON al.task_id = t.task_id
            JOIN employees e ON e.employee_id = al.executor_id
            WHERE e.user_id = current_user_id()
              AND al.unassigned_at IS NULL
        )
    );

-- Руководитель IT: видит все заявки
CREATE POLICY requests_head_select ON requests
    FOR SELECT TO role_it_head
    USING (TRUE);

-- Администратор предприятия: видит все заявки (для отчетов)
CREATE POLICY requests_admin_select ON requests
    FOR SELECT TO role_enterprise_admin
    USING (TRUE);

-- Сервисная роль: полный доступ (для автоматических процессов)
CREATE POLICY requests_service_all ON requests
    FOR ALL TO role_app_service
    USING (TRUE)
    WITH CHECK (TRUE);

-- ============================================================
-- 2. ТАБЛИЦА tasks (Задачи)
-- ============================================================

ALTER TABLE tasks ENABLE ROW LEVEL SECURITY;
ALTER TABLE tasks FORCE ROW LEVEL SECURITY;

-- Заказчик: видит задачи по своим заявкам
CREATE POLICY tasks_customer_select ON tasks
    FOR SELECT TO role_customer
    USING (
        request_id IN (
            SELECT r.request_id FROM requests r
            WHERE r.customer_id = current_user_id()
        )
    );

-- Заказчик: создаёт задачу по своей заявке
CREATE POLICY tasks_customer_insert ON tasks
    FOR INSERT TO role_customer
    WITH CHECK (
        request_id IN (
            SELECT r.request_id FROM requests r
            WHERE r.customer_id = current_user_id()
        )
    );

-- IT-специалист: видит и обновляет только назначенные ему задачи
CREATE POLICY tasks_specialist_select ON tasks
    FOR SELECT TO role_it_specialist
    USING (
        task_id IN (
            SELECT al.task_id
            FROM assignment_log al
            JOIN employees e ON e.employee_id = al.executor_id
            WHERE e.user_id = current_user_id()
              AND al.unassigned_at IS NULL
        )
    );

CREATE POLICY tasks_specialist_update ON tasks
    FOR UPDATE TO role_it_specialist
    USING (
        task_id IN (
            SELECT al.task_id
            FROM assignment_log al
            JOIN employees e ON e.employee_id = al.executor_id
            WHERE e.user_id = current_user_id()
              AND al.unassigned_at IS NULL
        )
    );

-- Руководитель IT: полный доступ ко всем задачам
CREATE POLICY tasks_head_select ON tasks
    FOR SELECT TO role_it_head
    USING (TRUE);

CREATE POLICY tasks_head_insert ON tasks
    FOR INSERT TO role_it_head
    WITH CHECK (TRUE);

CREATE POLICY tasks_head_update ON tasks
    FOR UPDATE TO role_it_head
    USING (TRUE);

-- Администратор предприятия: просмотр (для отчетов)
CREATE POLICY tasks_admin_select ON tasks
    FOR SELECT TO role_enterprise_admin
    USING (TRUE);

-- Сервисная роль: полный доступ
CREATE POLICY tasks_service_all ON tasks
    FOR ALL TO role_app_service
    USING (TRUE)
    WITH CHECK (TRUE);

-- ============================================================
-- 3. ТАБЛИЦА notifications (Уведомления)
-- ============================================================

ALTER TABLE notifications ENABLE ROW LEVEL SECURITY;
ALTER TABLE notifications FORCE ROW LEVEL SECURITY;

-- Все бизнес-роли: видят только свои уведомления
CREATE POLICY notifications_own_select ON notifications
    FOR SELECT TO role_customer, role_it_specialist, role_it_head, role_enterprise_admin
    USING (user_id = current_user_id());

CREATE POLICY notifications_own_update ON notifications
    FOR UPDATE TO role_customer, role_it_specialist, role_it_head, role_enterprise_admin
    USING (user_id = current_user_id());

-- Все бизнес-роли: могут создавать уведомления (через систему)
CREATE POLICY notifications_insert_all ON notifications
    FOR INSERT TO role_customer, role_it_specialist, role_it_head, role_enterprise_admin
    WITH CHECK (TRUE);

-- Сервисная роль: полный доступ (для создания уведомлений)
CREATE POLICY notifications_service_all ON notifications
    FOR ALL TO role_app_service
    USING (TRUE)
    WITH CHECK (TRUE);

-- ============================================================
-- 4. ТАБЛИЦА status_history (История статусов)
-- ============================================================

ALTER TABLE status_history ENABLE ROW LEVEL SECURITY;
ALTER TABLE status_history FORCE ROW LEVEL SECURITY;

-- Заказчик: видит историю своих задач
CREATE POLICY status_history_customer_select ON status_history
    FOR SELECT TO role_customer
    USING (
        task_id IN (
            SELECT t.task_id FROM tasks t
            JOIN requests r ON r.request_id = t.request_id
            WHERE r.customer_id = current_user_id()
        )
    );

-- Заказчик: добавляет запись при создании заявки
CREATE POLICY status_history_customer_insert ON status_history
    FOR INSERT TO role_customer
    WITH CHECK (TRUE);

-- IT-специалист: видит и добавляет записи для назначенных задач
CREATE POLICY status_history_specialist_select ON status_history
    FOR SELECT TO role_it_specialist
    USING (
        task_id IN (
            SELECT al.task_id
            FROM assignment_log al
            JOIN employees e ON e.employee_id = al.executor_id
            WHERE e.user_id = current_user_id()
              AND al.unassigned_at IS NULL
        )
    );

CREATE POLICY status_history_specialist_insert ON status_history
    FOR INSERT TO role_it_specialist
    WITH CHECK (
        task_id IN (
            SELECT al.task_id
            FROM assignment_log al
            JOIN employees e ON e.employee_id = al.executor_id
            WHERE e.user_id = current_user_id()
              AND al.unassigned_at IS NULL
        )
        AND changed_by = current_user_id()
    );

-- Руководитель IT: полный доступ
CREATE POLICY status_history_head_select ON status_history
    FOR SELECT TO role_it_head
    USING (TRUE);

CREATE POLICY status_history_head_insert ON status_history
    FOR INSERT TO role_it_head
    WITH CHECK (TRUE);

-- Администратор предприятия: просмотр (для отчетов)
CREATE POLICY status_history_admin_select ON status_history
    FOR SELECT TO role_enterprise_admin
    USING (TRUE);

-- Сервисная роль: полный доступ
CREATE POLICY status_history_service_all ON status_history
    FOR ALL TO role_app_service
    USING (TRUE)
    WITH CHECK (TRUE);

-- ============================================================
-- 5. ТАБЛИЦА assignment_log (Журнал назначений)
-- ============================================================

ALTER TABLE assignment_log ENABLE ROW LEVEL SECURITY;
ALTER TABLE assignment_log FORCE ROW LEVEL SECURITY;

-- IT-специалист: видит только свои назначения
CREATE POLICY assignment_specialist_select ON assignment_log
    FOR SELECT TO role_it_specialist
    USING (
        executor_id IN (
            SELECT e.employee_id FROM employees e
            WHERE e.user_id = current_user_id()
        )
    );

-- Руководитель IT: полный доступ
CREATE POLICY assignment_head_all ON assignment_log
    FOR ALL TO role_it_head
    USING (TRUE)
    WITH CHECK (TRUE);

-- Администратор предприятия: просмотр (для отчетов)
CREATE POLICY assignment_admin_select ON assignment_log
    FOR SELECT TO role_enterprise_admin
    USING (TRUE);

-- Сервисная роль: полный доступ
CREATE POLICY assignment_service_all ON assignment_log
    FOR ALL TO role_app_service
    USING (TRUE)
    WITH CHECK (TRUE);

-- Заказчик: создание записи при авто-назначении
CREATE POLICY assignment_customer_insert ON assignment_log
    FOR INSERT TO role_customer
    WITH CHECK (TRUE);

-- Заказчик: чтение для авто-назначения (проверка загрузки)
CREATE POLICY assignment_customer_select ON assignment_log
    FOR SELECT TO role_customer
    USING (TRUE);

-- ============================================================
-- 6. ТАБЛИЦА work_logs (Журнал работ)
-- ============================================================

ALTER TABLE work_logs ENABLE ROW LEVEL SECURITY;
ALTER TABLE work_logs FORCE ROW LEVEL SECURITY;

-- IT-специалист: видит и создает только свои записи
CREATE POLICY work_logs_specialist_select ON work_logs
    FOR SELECT TO role_it_specialist
    USING (
        executor_id IN (
            SELECT e.employee_id FROM employees e
            WHERE e.user_id = current_user_id()
        )
    );

CREATE POLICY work_logs_specialist_insert ON work_logs
    FOR INSERT TO role_it_specialist
    WITH CHECK (
        executor_id IN (
            SELECT e.employee_id FROM employees e
            WHERE e.user_id = current_user_id()
        )
    );

CREATE POLICY work_logs_specialist_update ON work_logs
    FOR UPDATE TO role_it_specialist
    USING (
        executor_id IN (
            SELECT e.employee_id FROM employees e
            WHERE e.user_id = current_user_id()
        )
    );

-- Руководитель IT: просмотр всех записей
CREATE POLICY work_logs_head_select ON work_logs
    FOR SELECT TO role_it_head
    USING (TRUE);

-- Администратор предприятия: просмотр (для отчетов)
CREATE POLICY work_logs_admin_select ON work_logs
    FOR SELECT TO role_enterprise_admin
    USING (TRUE);

-- Сервисная роль: полный доступ
CREATE POLICY work_logs_service_all ON work_logs
    FOR ALL TO role_app_service
    USING (TRUE)
    WITH CHECK (TRUE);

-- ============================================================
-- 7. ТАБЛИЦА quality_reviews (Проверки качества)
-- ============================================================

ALTER TABLE quality_reviews ENABLE ROW LEVEL SECURITY;
ALTER TABLE quality_reviews FORCE ROW LEVEL SECURITY;

-- IT-специалист: видит проверки своих задач
CREATE POLICY quality_reviews_specialist_select ON quality_reviews
    FOR SELECT TO role_it_specialist
    USING (
        task_id IN (
            SELECT al.task_id
            FROM assignment_log al
            JOIN employees e ON e.employee_id = al.executor_id
            WHERE e.user_id = current_user_id()
        )
    );

-- Руководитель IT: полный доступ (проводит проверки)
CREATE POLICY quality_reviews_head_select ON quality_reviews
    FOR SELECT TO role_it_head
    USING (TRUE);

CREATE POLICY quality_reviews_head_insert ON quality_reviews
    FOR INSERT TO role_it_head
    WITH CHECK (TRUE);

-- Администратор предприятия: просмотр (для KPI)
CREATE POLICY quality_reviews_admin_select ON quality_reviews
    FOR SELECT TO role_enterprise_admin
    USING (TRUE);

-- Сервисная роль: полный доступ
CREATE POLICY quality_reviews_service_all ON quality_reviews
    FOR ALL TO role_app_service
    USING (TRUE)
    WITH CHECK (TRUE);

-- ============================================================
-- 8. ТАБЛИЦА clarification_requests (Запросы уточнений)
-- ============================================================

ALTER TABLE clarification_requests ENABLE ROW LEVEL SECURITY;
ALTER TABLE clarification_requests FORCE ROW LEVEL SECURITY;

-- Заказчик: видит и отвечает на уточнения по своим заявкам
CREATE POLICY clarification_customer_select ON clarification_requests
    FOR SELECT TO role_customer
    USING (
        request_id IN (
            SELECT r.request_id FROM requests r
            WHERE r.customer_id = current_user_id()
        )
    );

CREATE POLICY clarification_customer_update ON clarification_requests
    FOR UPDATE TO role_customer
    USING (
        request_id IN (
            SELECT r.request_id FROM requests r
            WHERE r.customer_id = current_user_id()
        )
    );

-- IT-специалист: создает и просматривает уточнения по назначенным задачам
CREATE POLICY clarification_specialist_select ON clarification_requests
    FOR SELECT TO role_it_specialist
    USING (
        request_id IN (
            SELECT t.request_id
            FROM tasks t
            JOIN assignment_log al ON al.task_id = t.task_id
            JOIN employees e ON e.employee_id = al.executor_id
            WHERE e.user_id = current_user_id()
              AND al.unassigned_at IS NULL
        )
    );

CREATE POLICY clarification_specialist_insert ON clarification_requests
    FOR INSERT TO role_it_specialist
    WITH CHECK (
        request_id IN (
            SELECT t.request_id
            FROM tasks t
            JOIN assignment_log al ON al.task_id = t.task_id
            JOIN employees e ON e.employee_id = al.executor_id
            WHERE e.user_id = current_user_id()
              AND al.unassigned_at IS NULL
        )
    );

-- Руководитель IT: просмотр
CREATE POLICY clarification_head_select ON clarification_requests
    FOR SELECT TO role_it_head
    USING (TRUE);

-- Сервисная роль: полный доступ
CREATE POLICY clarification_service_all ON clarification_requests
    FOR ALL TO role_app_service
    USING (TRUE)
    WITH CHECK (TRUE);

-- ============================================================
-- 9. ТАБЛИЦА task_attachments (Вложения)
-- ============================================================

ALTER TABLE task_attachments ENABLE ROW LEVEL SECURITY;
ALTER TABLE task_attachments FORCE ROW LEVEL SECURITY;

-- Заказчик: видит и загружает вложения к своим задачам
CREATE POLICY attachments_customer_select ON task_attachments
    FOR SELECT TO role_customer
    USING (
        task_id IN (
            SELECT t.task_id FROM tasks t
            JOIN requests r ON r.request_id = t.request_id
            WHERE r.customer_id = current_user_id()
        )
    );

CREATE POLICY attachments_customer_insert ON task_attachments
    FOR INSERT TO role_customer
    WITH CHECK (
        task_id IN (
            SELECT t.task_id FROM tasks t
            JOIN requests r ON r.request_id = t.request_id
            WHERE r.customer_id = current_user_id()
        )
        AND uploaded_by = current_user_id()
    );

-- IT-специалист: видит и загружает вложения к назначенным задачам
CREATE POLICY attachments_specialist_select ON task_attachments
    FOR SELECT TO role_it_specialist
    USING (
        task_id IN (
            SELECT al.task_id
            FROM assignment_log al
            JOIN employees e ON e.employee_id = al.executor_id
            WHERE e.user_id = current_user_id()
              AND al.unassigned_at IS NULL
        )
    );

CREATE POLICY attachments_specialist_insert ON task_attachments
    FOR INSERT TO role_it_specialist
    WITH CHECK (
        task_id IN (
            SELECT al.task_id
            FROM assignment_log al
            JOIN employees e ON e.employee_id = al.executor_id
            WHERE e.user_id = current_user_id()
              AND al.unassigned_at IS NULL
        )
        AND uploaded_by = current_user_id()
    );

-- Руководитель IT: просмотр всех вложений
CREATE POLICY attachments_head_select ON task_attachments
    FOR SELECT TO role_it_head
    USING (TRUE);

-- Сервисная роль: полный доступ
CREATE POLICY attachments_service_all ON task_attachments
    FOR ALL TO role_app_service
    USING (TRUE)
    WITH CHECK (TRUE);

-- ============================================================
-- 10. ТАБЛИЦА materials_logs (Журнал материалов)
-- ============================================================

ALTER TABLE materials_logs ENABLE ROW LEVEL SECURITY;
ALTER TABLE materials_logs FORCE ROW LEVEL SECURITY;

-- IT-специалист: видит и создает только свои записи
CREATE POLICY materials_logs_specialist_select ON materials_logs
    FOR SELECT TO role_it_specialist
    USING (
        employee_id IN (
            SELECT e.employee_id FROM employees e
            WHERE e.user_id = current_user_id()
        )
    );

CREATE POLICY materials_logs_specialist_insert ON materials_logs
    FOR INSERT TO role_it_specialist
    WITH CHECK (
        employee_id IN (
            SELECT e.employee_id FROM employees e
            WHERE e.user_id = current_user_id()
        )
    );

-- Руководитель IT: просмотр всех записей
CREATE POLICY materials_logs_head_select ON materials_logs
    FOR SELECT TO role_it_head
    USING (TRUE);

-- Администратор предприятия: просмотр (для отчетов)
CREATE POLICY materials_logs_admin_select ON materials_logs
    FOR SELECT TO role_enterprise_admin
    USING (TRUE);

-- Сервисная роль: полный доступ
CREATE POLICY materials_logs_service_all ON materials_logs
    FOR ALL TO role_app_service
    USING (TRUE)
    WITH CHECK (TRUE);

-- ============================================================
-- 11. ТАБЛИЦА users (Пользователи)
-- ============================================================
-- Примечание: привилегии на уровне столбцов уже настроены в Модуле 2
-- RLS ограничивает КАКИЕ СТРОКИ видит пользователь

ALTER TABLE users ENABLE ROW LEVEL SECURITY;
ALTER TABLE users FORCE ROW LEVEL SECURITY;

-- Заказчик: видит только себя
CREATE POLICY users_customer_select ON users
    FOR SELECT TO role_customer
    USING (user_id = current_user_id());

-- IT-специалист: видит себя и коллег из IT-отдела
CREATE POLICY users_specialist_select ON users
    FOR SELECT TO role_it_specialist
    USING (
        user_id = current_user_id()
        OR user_id IN (
            SELECT e.user_id FROM employees e
            WHERE e.department_id IN (
                SELECT e2.department_id FROM employees e2
                WHERE e2.user_id = current_user_id()
            )
        )
    );

-- Руководитель IT: видит всех пользователей
CREATE POLICY users_head_select ON users
    FOR SELECT TO role_it_head
    USING (TRUE);

-- Администратор предприятия: видит всех пользователей
CREATE POLICY users_admin_select ON users
    FOR SELECT TO role_enterprise_admin
    USING (TRUE);

-- Сервисная роль: полный доступ (для аутентификации и управления)
CREATE POLICY users_service_all ON users
    FOR ALL TO role_app_service
    USING (TRUE)
    WITH CHECK (TRUE);

-- ============================================================
-- 12. ТАБЛИЦА employees (Сотрудники)
-- ============================================================

ALTER TABLE employees ENABLE ROW LEVEL SECURITY;
ALTER TABLE employees FORCE ROW LEVEL SECURITY;

-- IT-специалист: видит себя и коллег из своего отдела
CREATE POLICY employees_specialist_select ON employees
    FOR SELECT TO role_it_specialist
    USING (
        user_id = current_user_id()
        OR department_id IN (
            SELECT e.department_id FROM employees e
            WHERE e.user_id = current_user_id()
        )
    );

-- Руководитель IT: полный доступ
CREATE POLICY employees_head_all ON employees
    FOR ALL TO role_it_head
    USING (TRUE)
    WITH CHECK (TRUE);

-- Администратор предприятия: просмотр
CREATE POLICY employees_admin_select ON employees
    FOR SELECT TO role_enterprise_admin
    USING (TRUE);

-- Сервисная роль: полный доступ
CREATE POLICY employees_service_all ON employees
    FOR ALL TO role_app_service
    USING (TRUE)
    WITH CHECK (TRUE);

-- ============================================================
-- 13. ТАБЛИЦА employee_skills (Навыки сотрудников)
-- ============================================================

ALTER TABLE employee_skills ENABLE ROW LEVEL SECURITY;
ALTER TABLE employee_skills FORCE ROW LEVEL SECURITY;

-- IT-специалист: видит только свои навыки
CREATE POLICY employee_skills_specialist_select ON employee_skills
    FOR SELECT TO role_it_specialist
    USING (
        employee_id IN (
            SELECT e.employee_id FROM employees e
            WHERE e.user_id = current_user_id()
        )
    );

-- Руководитель IT: полный доступ
CREATE POLICY employee_skills_head_all ON employee_skills
    FOR ALL TO role_it_head
    USING (TRUE)
    WITH CHECK (TRUE);

-- Сервисная роль: полный доступ (для автоназначения)
CREATE POLICY employee_skills_service_all ON employee_skills
    FOR ALL TO role_app_service
    USING (TRUE)
    WITH CHECK (TRUE);

-- ============================================================
-- 14. ТАБЛИЦА user_roles (Связь пользователь-роль)
-- ============================================================

ALTER TABLE user_roles ENABLE ROW LEVEL SECURITY;
ALTER TABLE user_roles FORCE ROW LEVEL SECURITY;

-- Заказчик: видит только свои роли
CREATE POLICY user_roles_customer_select ON user_roles
    FOR SELECT TO role_customer
    USING (user_id = current_user_id());

-- IT-специалист: видит только свои роли
CREATE POLICY user_roles_specialist_select ON user_roles
    FOR SELECT TO role_it_specialist
    USING (user_id = current_user_id());

-- Руководитель IT: полный доступ
CREATE POLICY user_roles_head_all ON user_roles
    FOR ALL TO role_it_head
    USING (TRUE)
    WITH CHECK (TRUE);

-- Администратор предприятия: просмотр
CREATE POLICY user_roles_admin_select ON user_roles
    FOR SELECT TO role_enterprise_admin
    USING (TRUE);

-- Сервисная роль: полный доступ
CREATE POLICY user_roles_service_all ON user_roles
    FOR ALL TO role_app_service
    USING (TRUE)
    WITH CHECK (TRUE);

-- ============================================================
-- 15. ТАБЛИЦА security_log (Журнал безопасности)
-- ============================================================

ALTER TABLE security_log ENABLE ROW LEVEL SECURITY;
ALTER TABLE security_log FORCE ROW LEVEL SECURITY;

-- Руководитель IT: только просмотр
CREATE POLICY security_log_head_select ON security_log
    FOR SELECT TO role_it_head
    USING (TRUE);

-- Сервисная роль: полный доступ (для записи из middleware)
CREATE POLICY security_log_service_all ON security_log
    FOR ALL TO role_app_service
    USING (TRUE)
    WITH CHECK (TRUE);

-- ============================================================
-- 16. ТАБЛИЦА sla_rules (SLA-правила)
-- ============================================================

ALTER TABLE sla_rules ENABLE ROW LEVEL SECURITY;
ALTER TABLE sla_rules FORCE ROW LEVEL SECURITY;

-- IT-специалист: просмотр актуальных правил
CREATE POLICY sla_specialist_select ON sla_rules
    FOR SELECT TO role_it_specialist
    USING (TRUE);

-- Заказчик: просмотр для определения SLA при создании заявки
CREATE POLICY sla_customer_select ON sla_rules
    FOR SELECT TO role_customer
    USING (TRUE);

-- Руководитель IT: просмотр
CREATE POLICY sla_head_select ON sla_rules
    FOR SELECT TO role_it_head
    USING (TRUE);

-- Администратор предприятия: полное управление SLA
CREATE POLICY sla_admin_all ON sla_rules
    FOR ALL TO role_enterprise_admin
    USING (TRUE)
    WITH CHECK (TRUE);

-- Сервисная роль: полный доступ (для автоприоритизации)
CREATE POLICY sla_service_all ON sla_rules
    FOR ALL TO role_app_service
    USING (TRUE)
    WITH CHECK (TRUE);

-- ============================================================
-- СПРАВОЧНЫЕ ТАБЛИЦЫ: RLS не включаем
-- departments, locations, task_categories, skills,
-- category_required_skills, statuses, materials
-- Доступ ограничивается через GRANT (Модуль 2)
-- ============================================================

-- ============================================================
-- КОНЕЦ МОДУЛЯ 3: Row-Level Security
-- ============================================================
