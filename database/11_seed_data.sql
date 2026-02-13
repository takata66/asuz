-- ============================================================
-- АСУЗ — Начальные данные для производственной среды
-- Файл: 11_seed_data.sql
-- Описание: Реалистичные данные — подразделения, пользователи,
--           категории задач, навыки, местоположения, материалы,
--           SLA-правила. Без тестовых заявок и задач.
-- Выполнять после всех модулей (00–10)
-- ============================================================

SET client_encoding TO 'UTF8';

-- Инициализация сессии шифрования на уровне SESSION (не LOCAL).
-- init_encryption_session_auto() использует SET LOCAL, что не работает в autocommit.
-- Поэтому вручную расшифровываем DEK и устанавливаем через set_config на уровень сессии.
DO $$
DECLARE
    v_mek TEXT;
    v_dek TEXT;
BEGIN
    v_mek := 'ASUZ_MEK_2026_NewMaster_v2!';
    v_dek := get_data_key('data_key', v_mek);
    PERFORM set_config('app.encryption_key', v_dek, false);  -- false = session level
END;
$$;

-- ============================================================
-- 1. ПОДРАЗДЕЛЕНИЯ
-- ============================================================
INSERT INTO departments (name, description) VALUES
  ('IT-отдел',              'Отдел информационных технологий и технической поддержки'),
  ('Бухгалтерия',           'Финансово-бухгалтерский отдел'),
  ('Отдел кадров',          'Управление персоналом и кадровое делопроизводство'),
  ('Отдел продаж',          'Работа с клиентами, ведение сделок'),
  ('Юридический отдел',     'Правовое сопровождение деятельности'),
  ('Отдел маркетинга',      'Маркетинг, реклама и аналитика рынка'),
  ('Отдел логистики',       'Организация логистических процессов'),
  ('Канцелярия',            'Документооборот и приём корреспонденции'),
  ('Руководство',           'Дирекция предприятия');

-- ============================================================
-- 2. ПОЛЬЗОВАТЕЛИ
-- Пароли: для всех пользователей — Test1234!
-- ============================================================

-- Заказчики (сотрудники различных подразделений)
SELECT insert_user_encrypted('ivanov.p',    'Test1234!', 'Иванов',      'Пётр',      'ivanov.p@company.ru',    '+79001112233');
SELECT insert_user_encrypted('petrova.a',   'Test1234!', 'Петрова',     'Анна',       'petrova.a@company.ru',   '+79002223344');
SELECT insert_user_encrypted('kozlov.d',    'Test1234!', 'Козлов',      'Дмитрий',    'kozlov.d@company.ru',    '+79003334455');
SELECT insert_user_encrypted('morozova.e',  'Test1234!', 'Морозова',    'Елена',      'morozova.e@company.ru',  '+79004445566');
SELECT insert_user_encrypted('volkov.s',    'Test1234!', 'Волков',      'Сергей',     'volkov.s@company.ru',    '+79005556677');
SELECT insert_user_encrypted('sokolova.n',  'Test1234!', 'Соколова',    'Наталья',    'sokolova.n@company.ru',  '+79006667788');

-- IT-специалисты
SELECT insert_user_encrypted('sidorov.a',   'Test1234!', 'Сидоров',     'Алексей',    'sidorov.a@company.ru',   '+79011112233');
SELECT insert_user_encrypted('kuznetsov.d', 'Test1234!', 'Кузнецов',    'Дмитрий',    'kuznetsov.d@company.ru', '+79012223344');
SELECT insert_user_encrypted('novikov.i',   'Test1234!', 'Новиков',     'Илья',       'novikov.i@company.ru',   '+79013334455');

-- Руководитель IT-отдела
SELECT insert_user_encrypted('smirnov.m',   'Test1234!', 'Смирнов',     'Михаил',     'smirnov.m@company.ru',   '+79021112233');

-- Администратор предприятия
SELECT insert_user_encrypted('fedorov.i',   'Test1234!', 'Фёдоров',     'Игорь',      'fedorov.i@company.ru',   '+79031112233');

-- ============================================================
-- 3. НАЗНАЧЕНИЕ РОЛЕЙ
-- ============================================================
INSERT INTO user_roles (user_id, role_id) VALUES
  ((SELECT user_id FROM users WHERE login='ivanov.p'),    (SELECT role_id FROM roles WHERE role_name='customer')),
  ((SELECT user_id FROM users WHERE login='petrova.a'),   (SELECT role_id FROM roles WHERE role_name='customer')),
  ((SELECT user_id FROM users WHERE login='kozlov.d'),    (SELECT role_id FROM roles WHERE role_name='customer')),
  ((SELECT user_id FROM users WHERE login='morozova.e'),  (SELECT role_id FROM roles WHERE role_name='customer')),
  ((SELECT user_id FROM users WHERE login='volkov.s'),    (SELECT role_id FROM roles WHERE role_name='customer')),
  ((SELECT user_id FROM users WHERE login='sokolova.n'),  (SELECT role_id FROM roles WHERE role_name='customer')),
  ((SELECT user_id FROM users WHERE login='sidorov.a'),   (SELECT role_id FROM roles WHERE role_name='it_specialist')),
  ((SELECT user_id FROM users WHERE login='kuznetsov.d'), (SELECT role_id FROM roles WHERE role_name='it_specialist')),
  ((SELECT user_id FROM users WHERE login='novikov.i'),   (SELECT role_id FROM roles WHERE role_name='it_specialist')),
  ((SELECT user_id FROM users WHERE login='smirnov.m'),   (SELECT role_id FROM roles WHERE role_name='it_head')),
  ((SELECT user_id FROM users WHERE login='fedorov.i'),   (SELECT role_id FROM roles WHERE role_name='enterprise_admin'));

-- ============================================================
-- 4. СОТРУДНИКИ (привязка к подразделениям)
-- ============================================================
INSERT INTO employees (user_id, department_id, position) VALUES
  ((SELECT user_id FROM users WHERE login='sidorov.a'),   (SELECT department_id FROM departments WHERE name='IT-отдел'), 'Системный администратор'),
  ((SELECT user_id FROM users WHERE login='kuznetsov.d'), (SELECT department_id FROM departments WHERE name='IT-отдел'), 'Сетевой инженер'),
  ((SELECT user_id FROM users WHERE login='novikov.i'),   (SELECT department_id FROM departments WHERE name='IT-отдел'), 'Инженер технической поддержки'),
  ((SELECT user_id FROM users WHERE login='smirnov.m'),   (SELECT department_id FROM departments WHERE name='IT-отдел'), 'Начальник IT-отдела');

-- ============================================================
-- 5. МЕСТОПОЛОЖЕНИЯ (в рамках одного офисного здания)
-- ============================================================
INSERT INTO locations (department_id, building, floor, room, workplace_description) VALUES
  -- IT-отдел (1 этаж)
  ((SELECT department_id FROM departments WHERE name='IT-отдел'),          'Главный корпус', '1', '101', 'Серверная'),
  ((SELECT department_id FROM departments WHERE name='IT-отдел'),          'Главный корпус', '1', '102', 'Кабинет IT-специалистов'),
  ((SELECT department_id FROM departments WHERE name='IT-отдел'),          'Главный корпус', '1', '103', 'Кабинет начальника IT-отдела'),
  -- Бухгалтерия (2 этаж)
  ((SELECT department_id FROM departments WHERE name='Бухгалтерия'),       'Главный корпус', '2', '201', 'Кабинет главного бухгалтера'),
  ((SELECT department_id FROM departments WHERE name='Бухгалтерия'),       'Главный корпус', '2', '202', 'Бухгалтерия — рабочая зона'),
  ((SELECT department_id FROM departments WHERE name='Бухгалтерия'),       'Главный корпус', '2', '203', 'Бухгалтерия — касса'),
  -- Отдел кадров (2 этаж)
  ((SELECT department_id FROM departments WHERE name='Отдел кадров'),      'Главный корпус', '2', '205', 'Отдел кадров'),
  ((SELECT department_id FROM departments WHERE name='Отдел кадров'),      'Главный корпус', '2', '206', 'Кабинет начальника отдела кадров'),
  -- Отдел продаж (3 этаж)
  ((SELECT department_id FROM departments WHERE name='Отдел продаж'),      'Главный корпус', '3', '301', 'Отдел продаж — open space'),
  ((SELECT department_id FROM departments WHERE name='Отдел продаж'),      'Главный корпус', '3', '302', 'Кабинет руководителя отдела продаж'),
  ((SELECT department_id FROM departments WHERE name='Отдел продаж'),      'Главный корпус', '3', '303', 'Переговорная комната №1'),
  -- Юридический отдел (3 этаж)
  ((SELECT department_id FROM departments WHERE name='Юридический отдел'), 'Главный корпус', '3', '305', 'Юридический отдел'),
  ((SELECT department_id FROM departments WHERE name='Юридический отдел'), 'Главный корпус', '3', '306', 'Кабинет ведущего юриста'),
  -- Отдел маркетинга (4 этаж)
  ((SELECT department_id FROM departments WHERE name='Отдел маркетинга'), 'Главный корпус', '4', '401', 'Отдел маркетинга — рабочая зона'),
  ((SELECT department_id FROM departments WHERE name='Отдел маркетинга'), 'Главный корпус', '4', '402', 'Кабинет руководителя маркетинга'),
  -- Отдел логистики (4 этаж)
  ((SELECT department_id FROM departments WHERE name='Отдел логистики'),  'Главный корпус', '4', '405', 'Отдел логистики'),
  -- Канцелярия (1 этаж)
  ((SELECT department_id FROM departments WHERE name='Канцелярия'),       'Главный корпус', '1', '105', 'Канцелярия — приёмная'),
  -- Руководство (5 этаж)
  ((SELECT department_id FROM departments WHERE name='Руководство'),      'Главный корпус', '5', '501', 'Приёмная директора'),
  ((SELECT department_id FROM departments WHERE name='Руководство'),      'Главный корпус', '5', '502', 'Кабинет генерального директора'),
  ((SELECT department_id FROM departments WHERE name='Руководство'),      'Главный корпус', '5', '503', 'Конференц-зал'),
  -- Общие помещения
  ((SELECT department_id FROM departments WHERE name='Канцелярия'),       'Главный корпус', '1', '110', 'Переговорная комната №2'),
  ((SELECT department_id FROM departments WHERE name='Канцелярия'),       'Главный корпус', '1', '111', 'Ресепшн — входная зона');

-- ============================================================
-- 6. КАТЕГОРИИ ЗАДАЧ
-- ============================================================

-- Корневые категории
INSERT INTO task_categories (name, description) VALUES
  ('Аппаратное обеспечение',          'Проблемы с оборудованием: ПК, мониторы, принтеры, МФУ, периферия'),
  ('Программное обеспечение',         'Установка, настройка и обновление программного обеспечения'),
  ('Сетевая инфраструктура',          'Сеть, Интернет, VPN, Wi-Fi, маршрутизация'),
  ('Учётные записи и доступ',         'Управление учётными записями, паролями и правами доступа'),
  ('Электронная почта и коммуникации', 'Почтовые ящики, мессенджеры, видеоконференцсвязь'),
  ('Оргтехника',                      'Принтеры, сканеры, копировальные аппараты, МФУ'),
  ('Телефония',                       'Стационарные телефоны, IP-телефония, АТС'),
  ('Информационная безопасность',     'Антивирус, фишинг, подозрительная активность, утечки данных'),
  ('Серверы и хранилища',             'Серверное оборудование, системы хранения данных, виртуализация'),
  ('Прочие запросы',                  'Иные IT-запросы, не попадающие в другие категории');

-- Подкатегории (привязка к родительским)
INSERT INTO task_categories (name, description, parent_category_id) VALUES
  ('Замена комплектующих',            'Замена оперативной памяти, жёстких дисков, блоков питания',
   (SELECT category_id FROM task_categories WHERE name='Аппаратное обеспечение' AND parent_category_id IS NULL)),
  ('Подключение периферии',           'Подключение мышей, клавиатур, веб-камер, гарнитур',
   (SELECT category_id FROM task_categories WHERE name='Аппаратное обеспечение' AND parent_category_id IS NULL)),
  ('Установка ОС',                   'Установка и переустановка операционной системы',
   (SELECT category_id FROM task_categories WHERE name='Программное обеспечение' AND parent_category_id IS NULL)),
  ('Установка офисного ПО',          'Microsoft Office, 1С, браузеры, PDF-редакторы',
   (SELECT category_id FROM task_categories WHERE name='Программное обеспечение' AND parent_category_id IS NULL)),
  ('Настройка VPN',                  'Подключение и настройка VPN для удалённого доступа',
   (SELECT category_id FROM task_categories WHERE name='Сетевая инфраструктура' AND parent_category_id IS NULL)),
  ('Проблемы с Wi-Fi',               'Отсутствие или нестабильная работа беспроводной сети',
   (SELECT category_id FROM task_categories WHERE name='Сетевая инфраструктура' AND parent_category_id IS NULL));

-- ============================================================
-- 7. НАВЫКИ
-- ============================================================
INSERT INTO skills (name, description) VALUES
  ('Ремонт ПК',                     'Диагностика и ремонт настольных ПК и ноутбуков'),
  ('Установка ПО',                  'Установка и настройка операционных систем и прикладного ПО'),
  ('Сетевое администрирование',     'Настройка сетевого оборудования, маршрутизация, VLAN'),
  ('Active Directory',              'Управление доменными учётными записями и групповыми политиками'),
  ('Администрирование БД',          'Администрирование PostgreSQL и других СУБД'),
  ('Обслуживание оргтехники',       'Ремонт и обслуживание принтеров, сканеров, МФУ'),
  ('IP-телефония',                  'Настройка и обслуживание IP-телефонии и АТС'),
  ('Информационная безопасность',   'Настройка антивирусов, мониторинг угроз, расследование инцидентов'),
  ('Виртуализация',                 'VMware, Hyper-V, контейнеризация'),
  ('Почтовые системы',             'Настройка и администрирование почтовых серверов');

-- ============================================================
-- 8. НАВЫКИ СОТРУДНИКОВ
-- ============================================================
-- Сидоров А. (Системный администратор): ПК, ПО, БД, виртуализация
INSERT INTO employee_skills (employee_id, skill_id, proficiency_level) VALUES
  ((SELECT employee_id FROM employees e JOIN users u ON u.user_id=e.user_id WHERE u.login='sidorov.a'),
   (SELECT skill_id FROM skills WHERE name='Ремонт ПК'), 4),
  ((SELECT employee_id FROM employees e JOIN users u ON u.user_id=e.user_id WHERE u.login='sidorov.a'),
   (SELECT skill_id FROM skills WHERE name='Установка ПО'), 5),
  ((SELECT employee_id FROM employees e JOIN users u ON u.user_id=e.user_id WHERE u.login='sidorov.a'),
   (SELECT skill_id FROM skills WHERE name='Администрирование БД'), 4),
  ((SELECT employee_id FROM employees e JOIN users u ON u.user_id=e.user_id WHERE u.login='sidorov.a'),
   (SELECT skill_id FROM skills WHERE name='Виртуализация'), 3);

-- Кузнецов Д. (Сетевой инженер): сеть, AD, IP-телефония, безопасность
INSERT INTO employee_skills (employee_id, skill_id, proficiency_level) VALUES
  ((SELECT employee_id FROM employees e JOIN users u ON u.user_id=e.user_id WHERE u.login='kuznetsov.d'),
   (SELECT skill_id FROM skills WHERE name='Сетевое администрирование'), 5),
  ((SELECT employee_id FROM employees e JOIN users u ON u.user_id=e.user_id WHERE u.login='kuznetsov.d'),
   (SELECT skill_id FROM skills WHERE name='Active Directory'), 4),
  ((SELECT employee_id FROM employees e JOIN users u ON u.user_id=e.user_id WHERE u.login='kuznetsov.d'),
   (SELECT skill_id FROM skills WHERE name='IP-телефония'), 3),
  ((SELECT employee_id FROM employees e JOIN users u ON u.user_id=e.user_id WHERE u.login='kuznetsov.d'),
   (SELECT skill_id FROM skills WHERE name='Информационная безопасность'), 4);

-- Новиков И. (Инженер тех. поддержки): ПК, оргтехника, ПО, почта
INSERT INTO employee_skills (employee_id, skill_id, proficiency_level) VALUES
  ((SELECT employee_id FROM employees e JOIN users u ON u.user_id=e.user_id WHERE u.login='novikov.i'),
   (SELECT skill_id FROM skills WHERE name='Ремонт ПК'), 5),
  ((SELECT employee_id FROM employees e JOIN users u ON u.user_id=e.user_id WHERE u.login='novikov.i'),
   (SELECT skill_id FROM skills WHERE name='Обслуживание оргтехники'), 5),
  ((SELECT employee_id FROM employees e JOIN users u ON u.user_id=e.user_id WHERE u.login='novikov.i'),
   (SELECT skill_id FROM skills WHERE name='Установка ПО'), 4),
  ((SELECT employee_id FROM employees e JOIN users u ON u.user_id=e.user_id WHERE u.login='novikov.i'),
   (SELECT skill_id FROM skills WHERE name='Почтовые системы'), 3);

-- ============================================================
-- 9. ТРЕБУЕМЫЕ НАВЫКИ ПО КАТЕГОРИЯМ
-- ============================================================
INSERT INTO category_required_skills (category_id, skill_id, required_level) VALUES
  -- Аппаратное обеспечение → Ремонт ПК
  ((SELECT category_id FROM task_categories WHERE name='Аппаратное обеспечение' AND parent_category_id IS NULL),
   (SELECT skill_id FROM skills WHERE name='Ремонт ПК'), 3),
  -- Программное обеспечение → Установка ПО
  ((SELECT category_id FROM task_categories WHERE name='Программное обеспечение' AND parent_category_id IS NULL),
   (SELECT skill_id FROM skills WHERE name='Установка ПО'), 3),
  -- Сетевая инфраструктура → Сетевое администрирование
  ((SELECT category_id FROM task_categories WHERE name='Сетевая инфраструктура' AND parent_category_id IS NULL),
   (SELECT skill_id FROM skills WHERE name='Сетевое администрирование'), 3),
  -- Учётные записи и доступ → Active Directory
  ((SELECT category_id FROM task_categories WHERE name='Учётные записи и доступ' AND parent_category_id IS NULL),
   (SELECT skill_id FROM skills WHERE name='Active Directory'), 3),
  -- Электронная почта → Почтовые системы
  ((SELECT category_id FROM task_categories WHERE name='Электронная почта и коммуникации' AND parent_category_id IS NULL),
   (SELECT skill_id FROM skills WHERE name='Почтовые системы'), 2),
  -- Оргтехника → Обслуживание оргтехники
  ((SELECT category_id FROM task_categories WHERE name='Оргтехника' AND parent_category_id IS NULL),
   (SELECT skill_id FROM skills WHERE name='Обслуживание оргтехники'), 3),
  -- Телефония → IP-телефония
  ((SELECT category_id FROM task_categories WHERE name='Телефония' AND parent_category_id IS NULL),
   (SELECT skill_id FROM skills WHERE name='IP-телефония'), 2),
  -- Информационная безопасность → Информационная безопасность
  ((SELECT category_id FROM task_categories WHERE name='Информационная безопасность' AND parent_category_id IS NULL),
   (SELECT skill_id FROM skills WHERE name='Информационная безопасность'), 3),
  -- Серверы и хранилища → Виртуализация
  ((SELECT category_id FROM task_categories WHERE name='Серверы и хранилища' AND parent_category_id IS NULL),
   (SELECT skill_id FROM skills WHERE name='Виртуализация'), 3);

-- ============================================================
-- 10. SLA-ПРАВИЛА
-- ============================================================
INSERT INTO sla_rules (category_id, priority_level, max_response_time_hours, max_resolution_time_hours, created_by, effective_from) VALUES
  -- ==================== РОДИТЕЛЬСКИЕ КАТЕГОРИИ ====================
  -- Аппаратное обеспечение (приоритеты 1-3)
  ((SELECT category_id FROM task_categories WHERE name='Аппаратное обеспечение' AND parent_category_id IS NULL),
   1, 1, 4,  (SELECT user_id FROM users WHERE login='fedorov.i'), '2026-01-01'),
  ((SELECT category_id FROM task_categories WHERE name='Аппаратное обеспечение' AND parent_category_id IS NULL),
   2, 2, 8,  (SELECT user_id FROM users WHERE login='fedorov.i'), '2026-01-01'),
  ((SELECT category_id FROM task_categories WHERE name='Аппаратное обеспечение' AND parent_category_id IS NULL),
   3, 4, 24, (SELECT user_id FROM users WHERE login='fedorov.i'), '2026-01-01'),
  -- Программное обеспечение (приоритеты 1-3)
  ((SELECT category_id FROM task_categories WHERE name='Программное обеспечение' AND parent_category_id IS NULL),
   1, 1, 4,  (SELECT user_id FROM users WHERE login='fedorov.i'), '2026-01-01'),
  ((SELECT category_id FROM task_categories WHERE name='Программное обеспечение' AND parent_category_id IS NULL),
   2, 4, 24, (SELECT user_id FROM users WHERE login='fedorov.i'), '2026-01-01'),
  ((SELECT category_id FROM task_categories WHERE name='Программное обеспечение' AND parent_category_id IS NULL),
   3, 8, 48, (SELECT user_id FROM users WHERE login='fedorov.i'), '2026-01-01'),
  -- Сетевая инфраструктура (приоритеты 1-3)
  ((SELECT category_id FROM task_categories WHERE name='Сетевая инфраструктура' AND parent_category_id IS NULL),
   1, 1, 2,  (SELECT user_id FROM users WHERE login='fedorov.i'), '2026-01-01'),
  ((SELECT category_id FROM task_categories WHERE name='Сетевая инфраструктура' AND parent_category_id IS NULL),
   2, 2, 8,  (SELECT user_id FROM users WHERE login='fedorov.i'), '2026-01-01'),
  ((SELECT category_id FROM task_categories WHERE name='Сетевая инфраструктура' AND parent_category_id IS NULL),
   3, 4, 16, (SELECT user_id FROM users WHERE login='fedorov.i'), '2026-01-01'),
  -- Учётные записи и доступ (приоритеты 1-3)
  ((SELECT category_id FROM task_categories WHERE name='Учётные записи и доступ' AND parent_category_id IS NULL),
   1, 1, 4,  (SELECT user_id FROM users WHERE login='fedorov.i'), '2026-01-01'),
  ((SELECT category_id FROM task_categories WHERE name='Учётные записи и доступ' AND parent_category_id IS NULL),
   2, 4, 24, (SELECT user_id FROM users WHERE login='fedorov.i'), '2026-01-01'),
  ((SELECT category_id FROM task_categories WHERE name='Учётные записи и доступ' AND parent_category_id IS NULL),
   3, 8, 48, (SELECT user_id FROM users WHERE login='fedorov.i'), '2026-01-01'),
  -- Электронная почта и коммуникации (приоритеты 1-3)
  ((SELECT category_id FROM task_categories WHERE name='Электронная почта и коммуникации' AND parent_category_id IS NULL),
   1, 1, 4,  (SELECT user_id FROM users WHERE login='fedorov.i'), '2026-01-01'),
  ((SELECT category_id FROM task_categories WHERE name='Электронная почта и коммуникации' AND parent_category_id IS NULL),
   2, 4, 24, (SELECT user_id FROM users WHERE login='fedorov.i'), '2026-01-01'),
  ((SELECT category_id FROM task_categories WHERE name='Электронная почта и коммуникации' AND parent_category_id IS NULL),
   3, 8, 48, (SELECT user_id FROM users WHERE login='fedorov.i'), '2026-01-01'),
  -- Оргтехника (приоритеты 1-3)
  ((SELECT category_id FROM task_categories WHERE name='Оргтехника' AND parent_category_id IS NULL),
   1, 2, 8,  (SELECT user_id FROM users WHERE login='fedorov.i'), '2026-01-01'),
  ((SELECT category_id FROM task_categories WHERE name='Оргтехника' AND parent_category_id IS NULL),
   2, 4, 24, (SELECT user_id FROM users WHERE login='fedorov.i'), '2026-01-01'),
  ((SELECT category_id FROM task_categories WHERE name='Оргтехника' AND parent_category_id IS NULL),
   3, 8, 48, (SELECT user_id FROM users WHERE login='fedorov.i'), '2026-01-01'),
  -- Телефония (приоритеты 1-3)
  ((SELECT category_id FROM task_categories WHERE name='Телефония' AND parent_category_id IS NULL),
   1, 1, 4,  (SELECT user_id FROM users WHERE login='fedorov.i'), '2026-01-01'),
  ((SELECT category_id FROM task_categories WHERE name='Телефония' AND parent_category_id IS NULL),
   2, 4, 24, (SELECT user_id FROM users WHERE login='fedorov.i'), '2026-01-01'),
  ((SELECT category_id FROM task_categories WHERE name='Телефония' AND parent_category_id IS NULL),
   3, 8, 48, (SELECT user_id FROM users WHERE login='fedorov.i'), '2026-01-01'),
  -- Информационная безопасность (приоритеты 1-3)
  ((SELECT category_id FROM task_categories WHERE name='Информационная безопасность' AND parent_category_id IS NULL),
   1, 1, 2,  (SELECT user_id FROM users WHERE login='fedorov.i'), '2026-01-01'),
  ((SELECT category_id FROM task_categories WHERE name='Информационная безопасность' AND parent_category_id IS NULL),
   2, 2, 8,  (SELECT user_id FROM users WHERE login='fedorov.i'), '2026-01-01'),
  ((SELECT category_id FROM task_categories WHERE name='Информационная безопасность' AND parent_category_id IS NULL),
   3, 4, 16, (SELECT user_id FROM users WHERE login='fedorov.i'), '2026-01-01'),
  -- Серверы и хранилища (приоритеты 1-3)
  ((SELECT category_id FROM task_categories WHERE name='Серверы и хранилища' AND parent_category_id IS NULL),
   1, 1, 4,  (SELECT user_id FROM users WHERE login='fedorov.i'), '2026-01-01'),
  ((SELECT category_id FROM task_categories WHERE name='Серверы и хранилища' AND parent_category_id IS NULL),
   2, 4, 24, (SELECT user_id FROM users WHERE login='fedorov.i'), '2026-01-01'),
  ((SELECT category_id FROM task_categories WHERE name='Серверы и хранилища' AND parent_category_id IS NULL),
   3, 8, 48, (SELECT user_id FROM users WHERE login='fedorov.i'), '2026-01-01'),
  -- Прочие запросы (приоритеты 1-3)
  ((SELECT category_id FROM task_categories WHERE name='Прочие запросы' AND parent_category_id IS NULL),
   1, 2, 24, (SELECT user_id FROM users WHERE login='fedorov.i'), '2026-01-01'),
  ((SELECT category_id FROM task_categories WHERE name='Прочие запросы' AND parent_category_id IS NULL),
   2, 4, 48, (SELECT user_id FROM users WHERE login='fedorov.i'), '2026-01-01'),
  ((SELECT category_id FROM task_categories WHERE name='Прочие запросы' AND parent_category_id IS NULL),
   3, 8, 72, (SELECT user_id FROM users WHERE login='fedorov.i'), '2026-01-01'),

  -- ==================== ПОДКАТЕГОРИИ ====================
  -- Замена комплектующих (родитель: Аппаратное обеспечение)
  ((SELECT category_id FROM task_categories WHERE name='Замена комплектующих'),
   1, 1, 4,  (SELECT user_id FROM users WHERE login='fedorov.i'), '2026-01-01'),
  ((SELECT category_id FROM task_categories WHERE name='Замена комплектующих'),
   2, 2, 8,  (SELECT user_id FROM users WHERE login='fedorov.i'), '2026-01-01'),
  ((SELECT category_id FROM task_categories WHERE name='Замена комплектующих'),
   3, 4, 24, (SELECT user_id FROM users WHERE login='fedorov.i'), '2026-01-01'),
  -- Подключение периферии (родитель: Аппаратное обеспечение)
  ((SELECT category_id FROM task_categories WHERE name='Подключение периферии'),
   1, 1, 4,  (SELECT user_id FROM users WHERE login='fedorov.i'), '2026-01-01'),
  ((SELECT category_id FROM task_categories WHERE name='Подключение периферии'),
   2, 2, 8,  (SELECT user_id FROM users WHERE login='fedorov.i'), '2026-01-01'),
  ((SELECT category_id FROM task_categories WHERE name='Подключение периферии'),
   3, 4, 24, (SELECT user_id FROM users WHERE login='fedorov.i'), '2026-01-01'),
  -- Установка ОС (родитель: Программное обеспечение)
  ((SELECT category_id FROM task_categories WHERE name='Установка ОС'),
   1, 1, 4,  (SELECT user_id FROM users WHERE login='fedorov.i'), '2026-01-01'),
  ((SELECT category_id FROM task_categories WHERE name='Установка ОС'),
   2, 4, 24, (SELECT user_id FROM users WHERE login='fedorov.i'), '2026-01-01'),
  ((SELECT category_id FROM task_categories WHERE name='Установка ОС'),
   3, 8, 48, (SELECT user_id FROM users WHERE login='fedorov.i'), '2026-01-01'),
  -- Установка офисного ПО (родитель: Программное обеспечение)
  ((SELECT category_id FROM task_categories WHERE name='Установка офисного ПО'),
   1, 1, 4,  (SELECT user_id FROM users WHERE login='fedorov.i'), '2026-01-01'),
  ((SELECT category_id FROM task_categories WHERE name='Установка офисного ПО'),
   2, 4, 24, (SELECT user_id FROM users WHERE login='fedorov.i'), '2026-01-01'),
  ((SELECT category_id FROM task_categories WHERE name='Установка офисного ПО'),
   3, 8, 48, (SELECT user_id FROM users WHERE login='fedorov.i'), '2026-01-01'),
  -- Настройка VPN (родитель: Сетевая инфраструктура)
  ((SELECT category_id FROM task_categories WHERE name='Настройка VPN'),
   1, 1, 2,  (SELECT user_id FROM users WHERE login='fedorov.i'), '2026-01-01'),
  ((SELECT category_id FROM task_categories WHERE name='Настройка VPN'),
   2, 2, 8,  (SELECT user_id FROM users WHERE login='fedorov.i'), '2026-01-01'),
  ((SELECT category_id FROM task_categories WHERE name='Настройка VPN'),
   3, 4, 16, (SELECT user_id FROM users WHERE login='fedorov.i'), '2026-01-01'),
  -- Проблемы с Wi-Fi (родитель: Сетевая инфраструктура)
  ((SELECT category_id FROM task_categories WHERE name='Проблемы с Wi-Fi'),
   1, 1, 2,  (SELECT user_id FROM users WHERE login='fedorov.i'), '2026-01-01'),
  ((SELECT category_id FROM task_categories WHERE name='Проблемы с Wi-Fi'),
   2, 2, 8,  (SELECT user_id FROM users WHERE login='fedorov.i'), '2026-01-01'),
  ((SELECT category_id FROM task_categories WHERE name='Проблемы с Wi-Fi'),
   3, 4, 16, (SELECT user_id FROM users WHERE login='fedorov.i'), '2026-01-01');

-- ============================================================
-- 11. МАТЕРИАЛЫ
-- ============================================================
INSERT INTO materials (material_name, material_quantity) VALUES
  ('Клавиатура проводная USB',          50),
  ('Мышь оптическая USB',               80),
  ('Мышь беспроводная',                  30),
  ('Монитор 24" FullHD',                15),
  ('Монитор 27" FullHD',                 8),
  ('Кабель патч-корд Cat5e 2м',        200),
  ('Кабель патч-корд Cat5e 5м',        100),
  ('Кабель патч-корд Cat6 3м',          50),
  ('Кабель HDMI 1.5м',                  40),
  ('USB-флешка 32 ГБ',                  30),
  ('USB-флешка 64 ГБ',                  20),
  ('Жёсткий диск SSD 256 ГБ',           10),
  ('Жёсткий диск SSD 512 ГБ',            5),
  ('Оперативная память DDR4 8 ГБ',       12),
  ('Оперативная память DDR4 16 ГБ',       8),
  ('Блок питания 500W',                   6),
  ('Картридж для принтера HP LaserJet',  25),
  ('Картридж для принтера Canon',        20),
  ('Тонер-картридж для МФУ Kyocera',     15),
  ('Веб-камера HD',                      20),
  ('Гарнитура с микрофоном',             35),
  ('Сетевой коммутатор 8 портов',         5),
  ('Wi-Fi роутер',                        4),
  ('Удлинитель сетевой 5м',             30),
  ('Термопаста тюбик',                  40),
  ('Салфетки для чистки экрана',         60),
  ('Коврик для мыши',                   100),
  ('IP-телефон настольный',              10),
  ('Батарейки AA (упаковка 4 шт.)',      50),
  ('Кабель USB Type-C 1м',              25);

-- ============================================================
-- ПРОВЕРКА
-- ============================================================
SELECT 'Пользователи:' AS данные, COUNT(*) AS количество FROM users
UNION ALL
SELECT 'Роли пользователей:', COUNT(*) FROM user_roles
UNION ALL
SELECT 'Сотрудники:', COUNT(*) FROM employees
UNION ALL
SELECT 'Подразделения:', COUNT(*) FROM departments
UNION ALL
SELECT 'Местоположения:', COUNT(*) FROM locations
UNION ALL
SELECT 'Категории задач:', COUNT(*) FROM task_categories
UNION ALL
SELECT 'Навыки:', COUNT(*) FROM skills
UNION ALL
SELECT 'SLA-правила:', COUNT(*) FROM sla_rules
UNION ALL
SELECT 'Материалы:', COUNT(*) FROM materials;
