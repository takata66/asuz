-- ============================================================
-- АСУЗ - Модуль 3: Исправление RLS (вспомогательные функции)
-- Файл: 05a_rls_helpers.sql
-- Описание: SECURITY DEFINER функции для предотвращения рекурсии
-- ============================================================

-- Получить employee_id текущего пользователя
CREATE OR REPLACE FUNCTION get_my_employee_id()
RETURNS INTEGER AS $$
BEGIN
    RETURN (SELECT employee_id FROM employees WHERE user_id = current_user_id());
END;
$$ LANGUAGE plpgsql STABLE SECURITY DEFINER;

-- Получить department_id текущего пользователя
CREATE OR REPLACE FUNCTION get_my_department_id()
RETURNS INTEGER AS $$
BEGIN
    RETURN (SELECT department_id FROM employees WHERE user_id = current_user_id());
END;
$$ LANGUAGE plpgsql STABLE SECURITY DEFINER;

-- Получить task_ids назначенные текущему специалисту
CREATE OR REPLACE FUNCTION get_my_assigned_task_ids()
RETURNS SETOF INTEGER AS $$
BEGIN
    RETURN QUERY
        SELECT al.task_id
        FROM assignment_log al
        WHERE al.executor_id = get_my_employee_id()
          AND al.unassigned_at IS NULL;
END;
$$ LANGUAGE plpgsql STABLE SECURITY DEFINER;

-- Получить request_ids по назначенным задачам текущего специалиста
CREATE OR REPLACE FUNCTION get_my_assigned_request_ids()
RETURNS SETOF INTEGER AS $$
BEGIN
    RETURN QUERY
        SELECT t.request_id
        FROM tasks t
        WHERE t.task_id IN (SELECT get_my_assigned_task_ids());
END;
$$ LANGUAGE plpgsql STABLE SECURITY DEFINER;

-- Права на функции
GRANT EXECUTE ON FUNCTION get_my_employee_id() TO role_customer, role_it_specialist, role_it_head, role_enterprise_admin, role_app_service;
GRANT EXECUTE ON FUNCTION get_my_department_id() TO role_customer, role_it_specialist, role_it_head, role_enterprise_admin, role_app_service;
GRANT EXECUTE ON FUNCTION get_my_assigned_task_ids() TO role_customer, role_it_specialist, role_it_head, role_enterprise_admin, role_app_service;
GRANT EXECUTE ON FUNCTION get_my_assigned_request_ids() TO role_customer, role_it_specialist, role_it_head, role_enterprise_admin, role_app_service;

-- ============================================================
-- Пересоздание политик IT-специалиста (без рекурсии)
-- ============================================================

-- employees: видит себя и коллег из отдела
CREATE POLICY employees_specialist_select ON employees
    FOR SELECT TO role_it_specialist
    USING (
        user_id = current_user_id()
        OR department_id = get_my_department_id()
    );

-- users: видит себя и коллег из IT-отдела
CREATE POLICY users_specialist_select ON users
    FOR SELECT TO role_it_specialist
    USING (
        user_id = current_user_id()
        OR user_id IN (
            SELECT e.user_id FROM employees e
            WHERE e.department_id = get_my_department_id()
        )
    );

-- requests: видит заявки по назначенным задачам
CREATE POLICY requests_specialist_select ON requests
    FOR SELECT TO role_it_specialist
    USING (request_id IN (SELECT get_my_assigned_request_ids()));

-- tasks: видит и обновляет назначенные задачи
CREATE POLICY tasks_specialist_select ON tasks
    FOR SELECT TO role_it_specialist
    USING (task_id IN (SELECT get_my_assigned_task_ids()));

CREATE POLICY tasks_specialist_update ON tasks
    FOR UPDATE TO role_it_specialist
    USING (task_id IN (SELECT get_my_assigned_task_ids()));

-- status_history: видит и добавляет для назначенных задач
CREATE POLICY status_history_specialist_select ON status_history
    FOR SELECT TO role_it_specialist
    USING (task_id IN (SELECT get_my_assigned_task_ids()));

CREATE POLICY status_history_specialist_insert ON status_history
    FOR INSERT TO role_it_specialist
    WITH CHECK (
        task_id IN (SELECT get_my_assigned_task_ids())
        AND changed_by = current_user_id()
    );

-- assignment_log: видит свои назначения
CREATE POLICY assignment_specialist_select ON assignment_log
    FOR SELECT TO role_it_specialist
    USING (executor_id = get_my_employee_id());

-- work_logs: свои записи
CREATE POLICY work_logs_specialist_select ON work_logs
    FOR SELECT TO role_it_specialist
    USING (executor_id = get_my_employee_id());

CREATE POLICY work_logs_specialist_insert ON work_logs
    FOR INSERT TO role_it_specialist
    WITH CHECK (executor_id = get_my_employee_id());

CREATE POLICY work_logs_specialist_update ON work_logs
    FOR UPDATE TO role_it_specialist
    USING (executor_id = get_my_employee_id());

-- quality_reviews: видит проверки своих задач
CREATE POLICY quality_reviews_specialist_select ON quality_reviews
    FOR SELECT TO role_it_specialist
    USING (task_id IN (SELECT get_my_assigned_task_ids()));

-- clarification_requests: по назначенным задачам
CREATE POLICY clarification_specialist_select ON clarification_requests
    FOR SELECT TO role_it_specialist
    USING (request_id IN (SELECT get_my_assigned_request_ids()));

CREATE POLICY clarification_specialist_insert ON clarification_requests
    FOR INSERT TO role_it_specialist
    WITH CHECK (request_id IN (SELECT get_my_assigned_request_ids()));

-- task_attachments: по назначенным задачам
CREATE POLICY attachments_specialist_select ON task_attachments
    FOR SELECT TO role_it_specialist
    USING (task_id IN (SELECT get_my_assigned_task_ids()));

CREATE POLICY attachments_specialist_insert ON task_attachments
    FOR INSERT TO role_it_specialist
    WITH CHECK (
        task_id IN (SELECT get_my_assigned_task_ids())
        AND uploaded_by = current_user_id()
    );

-- materials_logs: свои записи
CREATE POLICY materials_logs_specialist_select ON materials_logs
    FOR SELECT TO role_it_specialist
    USING (employee_id = get_my_employee_id());

CREATE POLICY materials_logs_specialist_insert ON materials_logs
    FOR INSERT TO role_it_specialist
    WITH CHECK (employee_id = get_my_employee_id());

-- employee_skills: свои навыки
CREATE POLICY employee_skills_specialist_select ON employee_skills
    FOR SELECT TO role_it_specialist
    USING (employee_id = get_my_employee_id());
