-- ============================================================
-- АСУЗ - Модуль 1: Физическая модель базы данных
-- Файл: 01_schema.sql
-- Описание: Создание всех таблиц, ограничений целостности,
--           внешних ключей, CHECK-ограничений, DEFAULT-значений
-- Выполнять после подключения к базе asuz_db (\c asuz_db)
-- ============================================================

-- Подключаем расширение pgcrypto (понадобится в следующих модулях)
CREATE EXTENSION IF NOT EXISTS pgcrypto;

-- ============================================================
-- 1. ПОЛЬЗОВАТЕЛИ И РОЛИ
-- ============================================================

-- Таблица пользователей системы
CREATE TABLE users (
    user_id       SERIAL        PRIMARY KEY,
    login         VARCHAR(50)   UNIQUE NOT NULL,
    password_hash VARCHAR(256)  NOT NULL,
    salt          VARCHAR(64)   NOT NULL,
    last_name     VARCHAR(100)  NOT NULL,
    first_name    VARCHAR(100)  NOT NULL,
    email         VARCHAR(150)  UNIQUE NOT NULL,
    phone         VARCHAR(20),
    is_active     BOOLEAN       NOT NULL DEFAULT TRUE,
    failed_attempts INTEGER     NOT NULL DEFAULT 0,
    locked_until  TIMESTAMP,
    created_at    TIMESTAMP     NOT NULL DEFAULT CURRENT_TIMESTAMP
);

COMMENT ON TABLE  users IS 'Пользователи системы';
COMMENT ON COLUMN users.user_id       IS 'Уникальный идентификатор пользователя';
COMMENT ON COLUMN users.login         IS 'Логин для входа в систему (уникальный)';
COMMENT ON COLUMN users.password_hash IS 'Хеш пароля (bcrypt)';
COMMENT ON COLUMN users.salt          IS 'Соль для хеширования пароля';
COMMENT ON COLUMN users.last_name     IS 'Фамилия';
COMMENT ON COLUMN users.first_name    IS 'Имя';
COMMENT ON COLUMN users.email         IS 'Электронная почта (уникальная)';
COMMENT ON COLUMN users.phone         IS 'Телефон';
COMMENT ON COLUMN users.is_active     IS 'Активен ли пользователь (TRUE/FALSE)';
COMMENT ON COLUMN users.failed_attempts IS 'Количество неудачных попыток входа';
COMMENT ON COLUMN users.locked_until  IS 'Время, до которого аккаунт заблокирован';
COMMENT ON COLUMN users.created_at    IS 'Дата и время создания записи';

-- Таблица ролей
CREATE TABLE roles (
    role_id     SERIAL       PRIMARY KEY,
    role_name   VARCHAR(50)  UNIQUE NOT NULL,
    description TEXT
);

COMMENT ON TABLE  roles IS 'Справочник ролей системы';
COMMENT ON COLUMN roles.role_id     IS 'Уникальный идентификатор роли';
COMMENT ON COLUMN roles.role_name   IS 'Системное имя роли (уникальное)';
COMMENT ON COLUMN roles.description IS 'Описание роли';

-- Связь пользователь-роль (многие-ко-многим)
CREATE TABLE user_roles (
    user_id     INTEGER   NOT NULL,
    role_id     INTEGER   NOT NULL,
    assigned_at TIMESTAMP NOT NULL DEFAULT CURRENT_TIMESTAMP,

    PRIMARY KEY (user_id, role_id),

    CONSTRAINT fk_user_roles_user
        FOREIGN KEY (user_id) REFERENCES users(user_id)
        ON DELETE CASCADE,

    CONSTRAINT fk_user_roles_role
        FOREIGN KEY (role_id) REFERENCES roles(role_id)
        ON DELETE RESTRICT
);

COMMENT ON TABLE  user_roles IS 'Связь пользователей и ролей (многие-ко-многим)';
COMMENT ON COLUMN user_roles.user_id     IS 'FK → users(user_id)';
COMMENT ON COLUMN user_roles.role_id     IS 'FK → roles(role_id)';
COMMENT ON COLUMN user_roles.assigned_at IS 'Дата назначения роли';

-- ============================================================
-- 2. ОРГАНИЗАЦИОННАЯ СТРУКТУРА
-- ============================================================

-- Подразделения (иерархия через parent_department_id)
CREATE TABLE departments (
    department_id       SERIAL       PRIMARY KEY,
    name                VARCHAR(150) NOT NULL,
    description         TEXT,
    parent_department_id INTEGER,
    contact_phone       VARCHAR(20),

    CONSTRAINT fk_departments_parent
        FOREIGN KEY (parent_department_id) REFERENCES departments(department_id)
        ON DELETE SET NULL
);

COMMENT ON TABLE  departments IS 'Подразделения предприятия (иерархическая структура)';
COMMENT ON COLUMN departments.department_id       IS 'Уникальный идентификатор подразделения';
COMMENT ON COLUMN departments.name                IS 'Название подразделения';
COMMENT ON COLUMN departments.description         IS 'Описание подразделения';
COMMENT ON COLUMN departments.parent_department_id IS 'FK → departments(department_id), родительское подразделение';
COMMENT ON COLUMN departments.contact_phone       IS 'Контактный телефон подразделения';

-- Местоположения (кабинеты, рабочие места)
CREATE TABLE locations (
    location_id           SERIAL       PRIMARY KEY,
    department_id         INTEGER      NOT NULL,
    building              VARCHAR(50),
    floor                 VARCHAR(10),
    room                  VARCHAR(20),
    workplace_description TEXT,

    CONSTRAINT fk_locations_department
        FOREIGN KEY (department_id) REFERENCES departments(department_id)
        ON DELETE RESTRICT
);

COMMENT ON TABLE  locations IS 'Местоположения рабочих мест';
COMMENT ON COLUMN locations.location_id           IS 'Уникальный идентификатор местоположения';
COMMENT ON COLUMN locations.department_id         IS 'FK → departments(department_id)';
COMMENT ON COLUMN locations.building              IS 'Корпус/здание';
COMMENT ON COLUMN locations.floor                 IS 'Этаж';
COMMENT ON COLUMN locations.room                  IS 'Кабинет/комната';
COMMENT ON COLUMN locations.workplace_description IS 'Описание рабочего места';

-- Сотрудники (привязка к пользователю и подразделению)
CREATE TABLE employees (
    employee_id   SERIAL       PRIMARY KEY,
    user_id       INTEGER      UNIQUE NOT NULL,
    department_id INTEGER      NOT NULL,
    position      VARCHAR(100),

    CONSTRAINT fk_employees_user
        FOREIGN KEY (user_id) REFERENCES users(user_id)
        ON DELETE RESTRICT,

    CONSTRAINT fk_employees_department
        FOREIGN KEY (department_id) REFERENCES departments(department_id)
        ON DELETE RESTRICT
);

COMMENT ON TABLE  employees IS 'Сотрудники предприятия';
COMMENT ON COLUMN employees.employee_id   IS 'Уникальный идентификатор сотрудника';
COMMENT ON COLUMN employees.user_id       IS 'FK → users(user_id), один пользователь = один сотрудник';
COMMENT ON COLUMN employees.department_id IS 'FK → departments(department_id)';
COMMENT ON COLUMN employees.position      IS 'Должность сотрудника';

-- ============================================================
-- 3. КАТЕГОРИИ ЗАДАЧ И НАВЫКИ
-- ============================================================

-- Категории задач (иерархия через parent_category_id)
CREATE TABLE task_categories (
    category_id        SERIAL       PRIMARY KEY,
    name               VARCHAR(150) NOT NULL,
    description        TEXT,
    parent_category_id INTEGER,

    CONSTRAINT fk_task_categories_parent
        FOREIGN KEY (parent_category_id) REFERENCES task_categories(category_id)
        ON DELETE SET NULL
);

COMMENT ON TABLE  task_categories IS 'Категории задач (иерархическая структура)';
COMMENT ON COLUMN task_categories.category_id        IS 'Уникальный идентификатор категории';
COMMENT ON COLUMN task_categories.name               IS 'Название категории';
COMMENT ON COLUMN task_categories.description        IS 'Описание категории';
COMMENT ON COLUMN task_categories.parent_category_id IS 'FK → task_categories(category_id), родительская категория';

-- Навыки (справочник)
CREATE TABLE skills (
    skill_id    SERIAL       PRIMARY KEY,
    name        VARCHAR(100) UNIQUE NOT NULL,
    description TEXT
);

COMMENT ON TABLE  skills IS 'Справочник навыков IT-специалистов';
COMMENT ON COLUMN skills.skill_id    IS 'Уникальный идентификатор навыка';
COMMENT ON COLUMN skills.name        IS 'Название навыка (уникальное)';
COMMENT ON COLUMN skills.description IS 'Описание навыка';

-- Навыки сотрудников (многие-ко-многим + уровень)
CREATE TABLE employee_skills (
    employee_id       INTEGER NOT NULL,
    skill_id          INTEGER NOT NULL,
    proficiency_level INTEGER NOT NULL,

    PRIMARY KEY (employee_id, skill_id),

    CONSTRAINT fk_employee_skills_employee
        FOREIGN KEY (employee_id) REFERENCES employees(employee_id)
        ON DELETE CASCADE,

    CONSTRAINT fk_employee_skills_skill
        FOREIGN KEY (skill_id) REFERENCES skills(skill_id)
        ON DELETE RESTRICT,

    CONSTRAINT chk_employee_skills_level
        CHECK (proficiency_level BETWEEN 1 AND 5)
);

COMMENT ON TABLE  employee_skills IS 'Навыки сотрудников с уровнем владения';
COMMENT ON COLUMN employee_skills.employee_id       IS 'FK → employees(employee_id)';
COMMENT ON COLUMN employee_skills.skill_id          IS 'FK → skills(skill_id)';
COMMENT ON COLUMN employee_skills.proficiency_level IS 'Уровень владения навыком (1-5)';

-- Требуемые навыки по категориям задач
CREATE TABLE category_required_skills (
    category_id    INTEGER NOT NULL,
    skill_id       INTEGER NOT NULL,
    required_level INTEGER NOT NULL,

    PRIMARY KEY (category_id, skill_id),

    CONSTRAINT fk_cat_req_skills_category
        FOREIGN KEY (category_id) REFERENCES task_categories(category_id)
        ON DELETE CASCADE,

    CONSTRAINT fk_cat_req_skills_skill
        FOREIGN KEY (skill_id) REFERENCES skills(skill_id)
        ON DELETE RESTRICT,

    CONSTRAINT chk_cat_req_skills_level
        CHECK (required_level BETWEEN 1 AND 5)
);

COMMENT ON TABLE  category_required_skills IS 'Требуемые навыки для категорий задач';
COMMENT ON COLUMN category_required_skills.category_id    IS 'FK → task_categories(category_id)';
COMMENT ON COLUMN category_required_skills.skill_id       IS 'FK → skills(skill_id)';
COMMENT ON COLUMN category_required_skills.required_level IS 'Минимальный требуемый уровень навыка (1-5)';

-- ============================================================
-- 4. SLA-ПРАВИЛА
-- ============================================================

CREATE TABLE sla_rules (
    sla_id                   SERIAL    PRIMARY KEY,
    category_id              INTEGER   NOT NULL,
    priority_level           INTEGER   NOT NULL,
    max_response_time_hours  INTEGER   NOT NULL,
    max_resolution_time_hours INTEGER  NOT NULL,
    created_by               INTEGER   NOT NULL,
    effective_from           DATE      NOT NULL,
    effective_to             DATE,

    CONSTRAINT fk_sla_rules_category
        FOREIGN KEY (category_id) REFERENCES task_categories(category_id)
        ON DELETE RESTRICT,

    CONSTRAINT fk_sla_rules_created_by
        FOREIGN KEY (created_by) REFERENCES users(user_id)
        ON DELETE RESTRICT,

    CONSTRAINT chk_sla_priority
        CHECK (priority_level BETWEEN 1 AND 5),

    CONSTRAINT chk_sla_response_time
        CHECK (max_response_time_hours > 0),

    CONSTRAINT chk_sla_resolution_time
        CHECK (max_resolution_time_hours > 0),

    CONSTRAINT chk_sla_resolution_gte_response
        CHECK (max_resolution_time_hours >= max_response_time_hours),

    CONSTRAINT chk_sla_dates
        CHECK (effective_to IS NULL OR effective_to >= effective_from)
);

COMMENT ON TABLE  sla_rules IS 'Правила SLA (соглашения об уровне обслуживания)';
COMMENT ON COLUMN sla_rules.sla_id                    IS 'Уникальный идентификатор SLA-правила';
COMMENT ON COLUMN sla_rules.category_id               IS 'FK → task_categories(category_id)';
COMMENT ON COLUMN sla_rules.priority_level            IS 'Уровень приоритета (1-5, где 1 - критический)';
COMMENT ON COLUMN sla_rules.max_response_time_hours   IS 'Максимальное время реакции (часы)';
COMMENT ON COLUMN sla_rules.max_resolution_time_hours IS 'Максимальное время решения (часы)';
COMMENT ON COLUMN sla_rules.created_by                IS 'FK → users(user_id), кто создал правило';
COMMENT ON COLUMN sla_rules.effective_from            IS 'Дата начала действия';
COMMENT ON COLUMN sla_rules.effective_to              IS 'Дата окончания действия (NULL = бессрочно)';

-- ============================================================
-- 5. ЗАЯВКИ И ЗАДАЧИ
-- ============================================================

-- Заявки от заказчиков
CREATE TABLE requests (
    request_id  SERIAL       PRIMARY KEY,
    customer_id INTEGER      NOT NULL,
    category_id INTEGER      NOT NULL,
    location_id INTEGER      NOT NULL,
    subject     VARCHAR(255) NOT NULL,
    description TEXT,
    created_at  TIMESTAMP    NOT NULL DEFAULT CURRENT_TIMESTAMP,

    CONSTRAINT fk_requests_customer
        FOREIGN KEY (customer_id) REFERENCES users(user_id)
        ON DELETE RESTRICT,

    CONSTRAINT fk_requests_category
        FOREIGN KEY (category_id) REFERENCES task_categories(category_id)
        ON DELETE RESTRICT,

    CONSTRAINT fk_requests_location
        FOREIGN KEY (location_id) REFERENCES locations(location_id)
        ON DELETE RESTRICT
);

COMMENT ON TABLE  requests IS 'Заявки от заказчиков (внутренних пользователей)';
COMMENT ON COLUMN requests.request_id  IS 'Уникальный идентификатор заявки';
COMMENT ON COLUMN requests.customer_id IS 'FK → users(user_id), пользователь-заказчик';
COMMENT ON COLUMN requests.category_id IS 'FK → task_categories(category_id)';
COMMENT ON COLUMN requests.location_id IS 'FK → locations(location_id), местоположение проблемы';
COMMENT ON COLUMN requests.subject     IS 'Тема заявки';
COMMENT ON COLUMN requests.description IS 'Подробное описание проблемы/запроса';
COMMENT ON COLUMN requests.created_at  IS 'Дата и время создания заявки';

-- Задачи IT-отдела (создаётся автоматически из заявки)
CREATE TABLE tasks (
    task_id    SERIAL    PRIMARY KEY,
    request_id INTEGER   UNIQUE NOT NULL,
    sla_id     INTEGER   NOT NULL,
    priority   INTEGER   NOT NULL,
    deadline   TIMESTAMP NOT NULL,
    created_at TIMESTAMP NOT NULL DEFAULT CURRENT_TIMESTAMP,

    CONSTRAINT fk_tasks_request
        FOREIGN KEY (request_id) REFERENCES requests(request_id)
        ON DELETE RESTRICT,

    CONSTRAINT fk_tasks_sla
        FOREIGN KEY (sla_id) REFERENCES sla_rules(sla_id)
        ON DELETE RESTRICT,

    CONSTRAINT chk_tasks_priority
        CHECK (priority BETWEEN 1 AND 5),

    CONSTRAINT chk_tasks_deadline
        CHECK (deadline > created_at)
);

COMMENT ON TABLE  tasks IS 'Задачи IT-отдела (1 заявка = 1 задача)';
COMMENT ON COLUMN tasks.task_id    IS 'Уникальный идентификатор задачи';
COMMENT ON COLUMN tasks.request_id IS 'FK → requests(request_id), одна заявка = одна задача';
COMMENT ON COLUMN tasks.sla_id     IS 'FK → sla_rules(sla_id), применённое SLA-правило';
COMMENT ON COLUMN tasks.priority   IS 'Приоритет задачи (1-5, где 1 - критический)';
COMMENT ON COLUMN tasks.deadline   IS 'Крайний срок выполнения';
COMMENT ON COLUMN tasks.created_at IS 'Дата и время создания задачи';

-- ============================================================
-- 6. СТАТУСЫ И ИСТОРИЯ
-- ============================================================

-- Справочник статусов
CREATE TABLE statuses (
    status_id   SERIAL      PRIMARY KEY,
    status_name VARCHAR(50) UNIQUE NOT NULL,
    description TEXT
);

COMMENT ON TABLE  statuses IS 'Справочник статусов задач';
COMMENT ON COLUMN statuses.status_id   IS 'Уникальный идентификатор статуса';
COMMENT ON COLUMN statuses.status_name IS 'Название статуса (уникальное)';
COMMENT ON COLUMN statuses.description IS 'Описание статуса';

-- История изменения статусов задач
CREATE TABLE status_history (
    history_id SERIAL    PRIMARY KEY,
    task_id    INTEGER   NOT NULL,
    status_id  INTEGER   NOT NULL,
    changed_by INTEGER   NOT NULL,
    changed_at TIMESTAMP NOT NULL DEFAULT CURRENT_TIMESTAMP,
    comment    TEXT,

    CONSTRAINT fk_status_history_task
        FOREIGN KEY (task_id) REFERENCES tasks(task_id)
        ON DELETE CASCADE,

    CONSTRAINT fk_status_history_status
        FOREIGN KEY (status_id) REFERENCES statuses(status_id)
        ON DELETE RESTRICT,

    CONSTRAINT fk_status_history_user
        FOREIGN KEY (changed_by) REFERENCES users(user_id)
        ON DELETE RESTRICT
);

COMMENT ON TABLE  status_history IS 'История изменения статусов задач';
COMMENT ON COLUMN status_history.history_id IS 'Уникальный идентификатор записи';
COMMENT ON COLUMN status_history.task_id    IS 'FK → tasks(task_id)';
COMMENT ON COLUMN status_history.status_id  IS 'FK → statuses(status_id), новый статус';
COMMENT ON COLUMN status_history.changed_by IS 'FK → users(user_id), кто изменил статус';
COMMENT ON COLUMN status_history.changed_at IS 'Дата и время изменения';
COMMENT ON COLUMN status_history.comment    IS 'Комментарий к изменению статуса';

-- ============================================================
-- 7. НАЗНАЧЕНИЯ И РАБОЧИЕ ЖУРНАЛЫ
-- ============================================================

-- Журнал назначений исполнителей
CREATE TABLE assignment_log (
    assignment_id   SERIAL       PRIMARY KEY,
    task_id         INTEGER      NOT NULL,
    executor_id     INTEGER      NOT NULL,
    assigned_by     INTEGER,
    assignment_type VARCHAR(10)  NOT NULL,
    assigned_at     TIMESTAMP    NOT NULL DEFAULT CURRENT_TIMESTAMP,
    unassigned_at   TIMESTAMP,
    reason          VARCHAR(255),

    CONSTRAINT fk_assignment_task
        FOREIGN KEY (task_id) REFERENCES tasks(task_id)
        ON DELETE CASCADE,

    CONSTRAINT fk_assignment_executor
        FOREIGN KEY (executor_id) REFERENCES employees(employee_id)
        ON DELETE RESTRICT,

    CONSTRAINT fk_assignment_assigned_by
        FOREIGN KEY (assigned_by) REFERENCES users(user_id)
        ON DELETE SET NULL,

    CONSTRAINT chk_assignment_type
        CHECK (assignment_type IN ('auto', 'manual')),

    CONSTRAINT chk_assignment_dates
        CHECK (unassigned_at IS NULL OR unassigned_at >= assigned_at)
);

COMMENT ON TABLE  assignment_log IS 'Журнал назначений исполнителей на задачи';
COMMENT ON COLUMN assignment_log.assignment_id   IS 'Уникальный идентификатор назначения';
COMMENT ON COLUMN assignment_log.task_id         IS 'FK → tasks(task_id)';
COMMENT ON COLUMN assignment_log.executor_id     IS 'FK → employees(employee_id), исполнитель';
COMMENT ON COLUMN assignment_log.assigned_by     IS 'FK → users(user_id), кто назначил (NULL = система)';
COMMENT ON COLUMN assignment_log.assignment_type IS 'Тип назначения: auto - автоматическое, manual - ручное';
COMMENT ON COLUMN assignment_log.assigned_at     IS 'Дата и время назначения';
COMMENT ON COLUMN assignment_log.unassigned_at   IS 'Дата и время снятия назначения (NULL = активно)';
COMMENT ON COLUMN assignment_log.reason          IS 'Причина назначения/снятия';

-- Журнал работ
CREATE TABLE work_logs (
    work_log_id SERIAL    PRIMARY KEY,
    task_id     INTEGER   NOT NULL,
    executor_id INTEGER   NOT NULL,
    description TEXT,
    started_at  TIMESTAMP NOT NULL DEFAULT CURRENT_TIMESTAMP,
    finished_at TIMESTAMP,

    CONSTRAINT fk_work_logs_task
        FOREIGN KEY (task_id) REFERENCES tasks(task_id)
        ON DELETE CASCADE,

    CONSTRAINT fk_work_logs_executor
        FOREIGN KEY (executor_id) REFERENCES employees(employee_id)
        ON DELETE RESTRICT,

    CONSTRAINT chk_work_logs_dates
        CHECK (finished_at IS NULL OR finished_at >= started_at)
);

COMMENT ON TABLE  work_logs IS 'Журнал рабочих записей по задачам';
COMMENT ON COLUMN work_logs.work_log_id IS 'Уникальный идентификатор записи';
COMMENT ON COLUMN work_logs.task_id     IS 'FK → tasks(task_id)';
COMMENT ON COLUMN work_logs.executor_id IS 'FK → employees(employee_id), исполнитель';
COMMENT ON COLUMN work_logs.description IS 'Описание выполненных работ';
COMMENT ON COLUMN work_logs.started_at  IS 'Время начала работы';
COMMENT ON COLUMN work_logs.finished_at IS 'Время окончания работы (NULL = в процессе)';

-- Проверки качества
CREATE TABLE quality_reviews (
    review_id   SERIAL       PRIMARY KEY,
    task_id     INTEGER      NOT NULL,
    reviewer_id INTEGER      NOT NULL,
    result      VARCHAR(20)  NOT NULL,
    comment     TEXT,
    reviewed_at TIMESTAMP    NOT NULL DEFAULT CURRENT_TIMESTAMP,

    CONSTRAINT fk_quality_reviews_task
        FOREIGN KEY (task_id) REFERENCES tasks(task_id)
        ON DELETE CASCADE,

    CONSTRAINT fk_quality_reviews_reviewer
        FOREIGN KEY (reviewer_id) REFERENCES employees(employee_id)
        ON DELETE RESTRICT,

    CONSTRAINT chk_quality_review_result
        CHECK (result IN ('approved', 'rejected'))
);

COMMENT ON TABLE  quality_reviews IS 'Проверки качества выполнения задач (руководитель IT)';
COMMENT ON COLUMN quality_reviews.review_id   IS 'Уникальный идентификатор проверки';
COMMENT ON COLUMN quality_reviews.task_id     IS 'FK → tasks(task_id)';
COMMENT ON COLUMN quality_reviews.reviewer_id IS 'FK → employees(employee_id), проверяющий';
COMMENT ON COLUMN quality_reviews.result      IS 'Результат: approved - одобрено, rejected - отклонено';
COMMENT ON COLUMN quality_reviews.comment     IS 'Комментарий к проверке';
COMMENT ON COLUMN quality_reviews.reviewed_at IS 'Дата и время проверки';

-- ============================================================
-- 8. УТОЧНЕНИЯ И УВЕДОМЛЕНИЯ
-- ============================================================

-- Запросы на уточнение данных
CREATE TABLE clarification_requests (
    clarification_id SERIAL    PRIMARY KEY,
    request_id       INTEGER   NOT NULL,
    question         TEXT      NOT NULL,
    answer           TEXT,
    requested_at     TIMESTAMP NOT NULL DEFAULT CURRENT_TIMESTAMP,
    answered_at      TIMESTAMP,

    CONSTRAINT fk_clarification_request
        FOREIGN KEY (request_id) REFERENCES requests(request_id)
        ON DELETE CASCADE,

    CONSTRAINT chk_clarification_dates
        CHECK (answered_at IS NULL OR answered_at >= requested_at)
);

COMMENT ON TABLE  clarification_requests IS 'Запросы уточняющих данных от IT к заказчику';
COMMENT ON COLUMN clarification_requests.clarification_id IS 'Уникальный идентификатор запроса';
COMMENT ON COLUMN clarification_requests.request_id       IS 'FK → requests(request_id)';
COMMENT ON COLUMN clarification_requests.question         IS 'Текст вопроса от IT-специалиста';
COMMENT ON COLUMN clarification_requests.answer           IS 'Ответ заказчика';
COMMENT ON COLUMN clarification_requests.requested_at     IS 'Дата и время запроса';
COMMENT ON COLUMN clarification_requests.answered_at      IS 'Дата и время ответа';

-- Уведомления пользователям
CREATE TABLE notifications (
    notification_id   SERIAL      PRIMARY KEY,
    user_id           INTEGER     NOT NULL,
    task_id           INTEGER,
    notification_type VARCHAR(50) NOT NULL,
    message           TEXT        NOT NULL,
    sent_at           TIMESTAMP   NOT NULL DEFAULT CURRENT_TIMESTAMP,
    is_read           BOOLEAN     NOT NULL DEFAULT FALSE,

    CONSTRAINT fk_notifications_user
        FOREIGN KEY (user_id) REFERENCES users(user_id)
        ON DELETE CASCADE,

    CONSTRAINT fk_notifications_task
        FOREIGN KEY (task_id) REFERENCES tasks(task_id)
        ON DELETE SET NULL
);

COMMENT ON TABLE  notifications IS 'Уведомления пользователям системы';
COMMENT ON COLUMN notifications.notification_id   IS 'Уникальный идентификатор уведомления';
COMMENT ON COLUMN notifications.user_id           IS 'FK → users(user_id), получатель';
COMMENT ON COLUMN notifications.task_id           IS 'FK → tasks(task_id), связанная задача (может быть NULL)';
COMMENT ON COLUMN notifications.notification_type IS 'Тип уведомления (status_change, assignment, deadline, review и т.д.)';
COMMENT ON COLUMN notifications.message           IS 'Текст уведомления';
COMMENT ON COLUMN notifications.sent_at           IS 'Дата и время отправки';
COMMENT ON COLUMN notifications.is_read           IS 'Прочитано ли уведомление';

-- ============================================================
-- 9. ВЛОЖЕНИЯ К ЗАДАЧАМ
-- ============================================================

CREATE TABLE task_attachments (
    attachment_id SERIAL       PRIMARY KEY,
    task_id       INTEGER      NOT NULL,
    uploaded_by   INTEGER      NOT NULL,
    original_name VARCHAR(255) NOT NULL,
    stored_name   VARCHAR(255) NOT NULL,
    mime_type     VARCHAR(100),
    file_size     INTEGER,
    uploaded_at   TIMESTAMP    NOT NULL DEFAULT CURRENT_TIMESTAMP,

    CONSTRAINT fk_attachments_task
        FOREIGN KEY (task_id) REFERENCES tasks(task_id)
        ON DELETE CASCADE,

    CONSTRAINT fk_attachments_user
        FOREIGN KEY (uploaded_by) REFERENCES users(user_id)
        ON DELETE RESTRICT,

    CONSTRAINT chk_attachments_file_size
        CHECK (file_size IS NULL OR file_size > 0)
);

COMMENT ON TABLE  task_attachments IS 'Файлы-вложения к задачам';
COMMENT ON COLUMN task_attachments.attachment_id IS 'Уникальный идентификатор вложения';
COMMENT ON COLUMN task_attachments.task_id       IS 'FK → tasks(task_id)';
COMMENT ON COLUMN task_attachments.uploaded_by   IS 'FK → users(user_id), кто загрузил';
COMMENT ON COLUMN task_attachments.original_name IS 'Оригинальное имя файла';
COMMENT ON COLUMN task_attachments.stored_name   IS 'Имя файла в хранилище (UUID)';
COMMENT ON COLUMN task_attachments.mime_type     IS 'MIME-тип файла';
COMMENT ON COLUMN task_attachments.file_size     IS 'Размер файла в байтах';
COMMENT ON COLUMN task_attachments.uploaded_at   IS 'Дата и время загрузки';

-- ============================================================
-- 10. ЖУРНАЛ БЕЗОПАСНОСТИ (SQL-ИНЪЕКЦИИ)
-- ============================================================

CREATE TABLE security_log (
    log_id     SERIAL       PRIMARY KEY,
    timestamp  TIMESTAMP    NOT NULL DEFAULT CURRENT_TIMESTAMP,
    ip         VARCHAR(45)  NOT NULL,
    method     VARCHAR(10)  NOT NULL,
    url        TEXT         NOT NULL,
    field      VARCHAR(100),
    value      TEXT,
    pattern    TEXT,
    user_agent TEXT
);

COMMENT ON TABLE  security_log IS 'Журнал обнаруженных попыток SQL-инъекций и прочих атак';
COMMENT ON COLUMN security_log.log_id     IS 'Уникальный идентификатор записи';
COMMENT ON COLUMN security_log.timestamp  IS 'Дата и время события';
COMMENT ON COLUMN security_log.ip         IS 'IP-адрес источника';
COMMENT ON COLUMN security_log.method     IS 'HTTP-метод (GET, POST и т.д.)';
COMMENT ON COLUMN security_log.url        IS 'URL запроса';
COMMENT ON COLUMN security_log.field      IS 'Поле, в котором обнаружена инъекция';
COMMENT ON COLUMN security_log.value      IS 'Значение, содержащее подозрительный паттерн';
COMMENT ON COLUMN security_log.pattern    IS 'Обнаруженный паттерн инъекции';
COMMENT ON COLUMN security_log.user_agent IS 'User-Agent клиента';

-- ============================================================
-- 11. МАТЕРИАЛЫ И СКЛАДСКОЙ УЧЁТ
-- ============================================================

-- Справочник материалов
CREATE TABLE materials (
    material_id       SERIAL       PRIMARY KEY,
    material_name     VARCHAR(100) NOT NULL,
    description       TEXT,
    material_quantity INTEGER      NOT NULL,

    CONSTRAINT chk_materials_quantity
        CHECK (material_quantity >= 0)
);

COMMENT ON TABLE  materials IS 'Справочник материалов и оборудования';
COMMENT ON COLUMN materials.material_id       IS 'Уникальный идентификатор материала';
COMMENT ON COLUMN materials.material_name     IS 'Название материала';
COMMENT ON COLUMN materials.description       IS 'Описание материала';
COMMENT ON COLUMN materials.material_quantity IS 'Текущее количество на складе';

-- Журнал операций с материалами
CREATE TABLE materials_logs (
    materials_log_id SERIAL  PRIMARY KEY,
    task_id          INTEGER NOT NULL,
    material_id      INTEGER NOT NULL,
    employee_id      INTEGER NOT NULL,
    quantity         INTEGER NOT NULL,
    operation_date   DATE    NOT NULL DEFAULT CURRENT_DATE,

    CONSTRAINT fk_materials_logs_task
        FOREIGN KEY (task_id) REFERENCES tasks(task_id)
        ON DELETE RESTRICT,

    CONSTRAINT fk_materials_logs_material
        FOREIGN KEY (material_id) REFERENCES materials(material_id)
        ON DELETE RESTRICT,

    CONSTRAINT fk_materials_logs_employee
        FOREIGN KEY (employee_id) REFERENCES employees(employee_id)
        ON DELETE RESTRICT,

    CONSTRAINT chk_materials_logs_quantity
        CHECK (quantity > 0)
);

COMMENT ON TABLE  materials_logs IS 'Журнал списания/получения материалов при выполнении задач';
COMMENT ON COLUMN materials_logs.materials_log_id IS 'Уникальный идентификатор записи';
COMMENT ON COLUMN materials_logs.task_id          IS 'FK → tasks(task_id)';
COMMENT ON COLUMN materials_logs.material_id      IS 'FK → materials(material_id)';
COMMENT ON COLUMN materials_logs.employee_id      IS 'FK → employees(employee_id), кто получил';
COMMENT ON COLUMN materials_logs.quantity          IS 'Количество списанных единиц';
COMMENT ON COLUMN materials_logs.operation_date    IS 'Дата операции';

-- ============================================================
-- КОНЕЦ СОЗДАНИЯ ТАБЛИЦ
-- ============================================================
