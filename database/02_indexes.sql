-- ============================================================
-- АСУЗ — Модуль 1: Индексы
-- Файл: 02_indexes.sql
-- Описание: Индексы для оптимизации производительности запросов
-- Выполнять после 01_schema.sql
-- ============================================================

-- ============================================================
-- ТАБЛИЦА users
-- ============================================================

-- Частичный индекс: поиск только среди активных пользователей
CREATE INDEX idx_users_active
    ON users (is_active)
    WHERE is_active = TRUE;

-- Индекс на login для быстрой аутентификации (уже UNIQUE, но явно)
-- UNIQUE constraint уже создаёт индекс, дополнительно не нужен

-- Индекс на email для быстрого поиска
-- UNIQUE constraint уже создаёт индекс

-- ============================================================
-- ТАБЛИЦА user_roles
-- ============================================================

-- Индекс для поиска ролей пользователя (PK покрывает user_id, role_id)
-- Обратный индекс для поиска пользователей по роли
CREATE INDEX idx_user_roles_role
    ON user_roles (role_id);

-- ============================================================
-- ТАБЛИЦА departments
-- ============================================================

-- Индекс для навигации по иерархии подразделений
CREATE INDEX idx_departments_parent
    ON departments (parent_department_id)
    WHERE parent_department_id IS NOT NULL;

-- ============================================================
-- ТАБЛИЦА locations
-- ============================================================

-- Индекс по подразделению (FK)
CREATE INDEX idx_locations_department
    ON locations (department_id);

-- ============================================================
-- ТАБЛИЦА employees
-- ============================================================


CREATE INDEX idx_employees_department
    ON employees (department_id);

-- ============================================================
-- ТАБЛИЦА task_categories
-- ============================================================

-- Индекс для навигации по иерархии категорий
CREATE INDEX idx_task_categories_parent
    ON task_categories (parent_category_id)
    WHERE parent_category_id IS NOT NULL;

-- ============================================================
-- ТАБЛИЦА employee_skills
-- ============================================================

-- Индекс по навыку (для подбора исполнителей по требуемым навыкам)
CREATE INDEX idx_employee_skills_skill
    ON employee_skills (skill_id);

-- Составной индекс: навык + уровень (для автоназначения)
CREATE INDEX idx_employee_skills_skill_level
    ON employee_skills (skill_id, proficiency_level);

-- ============================================================
-- ТАБЛИЦА category_required_skills
-- ============================================================

-- Индекс по навыку
CREATE INDEX idx_cat_req_skills_skill
    ON category_required_skills (skill_id);

-- ============================================================
-- ТАБЛИЦА sla_rules
-- ============================================================

-- Составной индекс: категория + приоритет (основной запрос приоритизации)
CREATE INDEX idx_sla_rules_category_priority
    ON sla_rules (category_id, priority_level);

-- Индекс для поиска актуальных SLA-правил
CREATE INDEX idx_sla_rules_effective
    ON sla_rules (effective_from, effective_to);

-- Индекс для поиска бессрочных SLA-правил
CREATE INDEX idx_sla_rules_no_expiry
    ON sla_rules (category_id, priority_level)
    WHERE effective_to IS NULL;

-- ============================================================
-- ТАБЛИЦА requests
-- ============================================================

-- Индекс по заказчику (для "мои заявки")
CREATE INDEX idx_requests_customer
    ON requests (customer_id);

-- Индекс по категории
CREATE INDEX idx_requests_category
    ON requests (category_id);

-- Индекс по местоположению
CREATE INDEX idx_requests_location
    ON requests (location_id);

-- Индекс по дате создания (для сортировки)
CREATE INDEX idx_requests_created_at
    ON requests (created_at DESC);

-- ============================================================
-- ТАБЛИЦА tasks
-- ============================================================

-- request_id уже UNIQUE — индекс создаётся автоматически

-- Индекс по SLA-правилу
CREATE INDEX idx_tasks_sla
    ON tasks (sla_id);

-- Индекс по приоритету (для сортировки задач)
CREATE INDEX idx_tasks_priority
    ON tasks (priority);

-- Индекс по дедлайну (для поиска просроченных)
CREATE INDEX idx_tasks_deadline
    ON tasks (deadline);

-- Составной: приоритет + дедлайн (для очереди задач)
CREATE INDEX idx_tasks_priority_deadline
    ON tasks (priority, deadline);

-- ============================================================
-- ТАБЛИЦА status_history
-- ============================================================

-- Индекс по задаче (для истории статусов задачи)
CREATE INDEX idx_status_history_task
    ON status_history (task_id);

-- Составной: задача + дата (для последнего статуса)
CREATE INDEX idx_status_history_task_date
    ON status_history (task_id, changed_at DESC);

-- Индекс по статусу (для поиска задач в определённом статусе)
CREATE INDEX idx_status_history_status
    ON status_history (status_id);

-- Индекс по пользователю, кто менял
CREATE INDEX idx_status_history_changed_by
    ON status_history (changed_by);

-- ============================================================
-- ТАБЛИЦА assignment_log
-- ============================================================

-- Индекс по задаче
CREATE INDEX idx_assignment_task
    ON assignment_log (task_id);

-- Индекс по исполнителю (для "мои задачи")
CREATE INDEX idx_assignment_executor
    ON assignment_log (executor_id);

-- Частичный индекс: только активные назначения
CREATE INDEX idx_assignment_active
    ON assignment_log (executor_id, task_id)
    WHERE unassigned_at IS NULL;

-- Индекс по типу назначения
CREATE INDEX idx_assignment_type
    ON assignment_log (assignment_type);

-- ============================================================
-- ТАБЛИЦА work_logs
-- ============================================================

-- Индекс по задаче
CREATE INDEX idx_work_logs_task
    ON work_logs (task_id);

-- Индекс по исполнителю
CREATE INDEX idx_work_logs_executor
    ON work_logs (executor_id);

-- Составной: задача + даты (для хронологии работ)
CREATE INDEX idx_work_logs_task_dates
    ON work_logs (task_id, started_at DESC);

-- ============================================================
-- ТАБЛИЦА quality_reviews
-- ============================================================

-- Индекс по задаче
CREATE INDEX idx_quality_reviews_task
    ON quality_reviews (task_id);

-- Индекс по проверяющему
CREATE INDEX idx_quality_reviews_reviewer
    ON quality_reviews (reviewer_id);

-- Индекс по результату (для статистики)
CREATE INDEX idx_quality_reviews_result
    ON quality_reviews (result);

-- ============================================================
-- ТАБЛИЦА clarification_requests
-- ============================================================

-- Индекс по заявке
CREATE INDEX idx_clarification_request
    ON clarification_requests (request_id);

-- Частичный индекс: неотвеченные запросы
CREATE INDEX idx_clarification_unanswered
    ON clarification_requests (request_id)
    WHERE answered_at IS NULL;

-- ============================================================
-- ТАБЛИЦА notifications
-- ============================================================

-- Индекс по пользователю (для "мои уведомления")
CREATE INDEX idx_notifications_user
    ON notifications (user_id);

-- Составной: пользователь + непрочитанные (для счётчика)
CREATE INDEX idx_notifications_user_unread
    ON notifications (user_id)
    WHERE is_read = FALSE;

-- Индекс по задаче
CREATE INDEX idx_notifications_task
    ON notifications (task_id)
    WHERE task_id IS NOT NULL;

-- Индекс по дате отправки (для сортировки)
CREATE INDEX idx_notifications_sent_at
    ON notifications (sent_at DESC);

-- ============================================================
-- ТАБЛИЦА task_attachments
-- ============================================================

-- Индекс по задаче
CREATE INDEX idx_attachments_task
    ON task_attachments (task_id);

-- Индекс по загрузившему
CREATE INDEX idx_attachments_uploaded_by
    ON task_attachments (uploaded_by);

-- ============================================================
-- ТАБЛИЦА security_log
-- ============================================================

-- Индекс по дате (для анализа инцидентов)
CREATE INDEX idx_security_log_timestamp
    ON security_log (timestamp DESC);

-- Индекс по IP (для блокировки/анализа)
CREATE INDEX idx_security_log_ip
    ON security_log (ip);

-- ============================================================
-- ТАБЛИЦА materials
-- ============================================================

-- Частичный индекс: материалы с нулевым остатком
CREATE INDEX idx_materials_zero_stock
    ON materials (material_id)
    WHERE material_quantity = 0;

-- ============================================================
-- ТАБЛИЦА materials_logs
-- ============================================================

-- Индекс по задаче
CREATE INDEX idx_materials_logs_task
    ON materials_logs (task_id);

-- Индекс по материалу
CREATE INDEX idx_materials_logs_material
    ON materials_logs (material_id);

-- Индекс по сотруднику
CREATE INDEX idx_materials_logs_employee
    ON materials_logs (employee_id);

-- Индекс по дате операции
CREATE INDEX idx_materials_logs_date
    ON materials_logs (operation_date DESC);

-- ============================================================
-- КОНЕЦ СОЗДАНИЯ ИНДЕКСОВ
-- ============================================================
