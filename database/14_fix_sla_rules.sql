-- ============================================================
-- Миграция: Полное заполнение SLA-правил
-- Добавляет недостающие приоритеты для родительских категорий
-- и все приоритеты для подкатегорий (наследуют от родительских)
-- ============================================================

-- ============================
-- Родительские категории: недостающие приоритеты
-- ============================

-- Категория 4: Учётные записи и доступ — добавить приоритет 3
INSERT INTO sla_rules (category_id, priority_level, max_response_time_hours, max_resolution_time_hours, created_by, effective_from)
SELECT 4, 3, 8, 48,
  (SELECT user_id FROM users WHERE login='fedorov.i'), '2026-01-01'
WHERE NOT EXISTS (SELECT 1 FROM sla_rules WHERE category_id=4 AND priority_level=3
  AND effective_from <= CURRENT_DATE AND (effective_to IS NULL OR effective_to >= CURRENT_DATE));

-- Категория 5: Электронная почта и коммуникации — добавить приоритет 3
INSERT INTO sla_rules (category_id, priority_level, max_response_time_hours, max_resolution_time_hours, created_by, effective_from)
SELECT 5, 3, 8, 48,
  (SELECT user_id FROM users WHERE login='fedorov.i'), '2026-01-01'
WHERE NOT EXISTS (SELECT 1 FROM sla_rules WHERE category_id=5 AND priority_level=3
  AND effective_from <= CURRENT_DATE AND (effective_to IS NULL OR effective_to >= CURRENT_DATE));

-- Категория 7: Телефония — добавить приоритет 3
INSERT INTO sla_rules (category_id, priority_level, max_response_time_hours, max_resolution_time_hours, created_by, effective_from)
SELECT 7, 3, 8, 48,
  (SELECT user_id FROM users WHERE login='fedorov.i'), '2026-01-01'
WHERE NOT EXISTS (SELECT 1 FROM sla_rules WHERE category_id=7 AND priority_level=3
  AND effective_from <= CURRENT_DATE AND (effective_to IS NULL OR effective_to >= CURRENT_DATE));

-- Категория 8: Информационная безопасность — добавить приоритет 3
INSERT INTO sla_rules (category_id, priority_level, max_response_time_hours, max_resolution_time_hours, created_by, effective_from)
SELECT 8, 3, 4, 16,
  (SELECT user_id FROM users WHERE login='fedorov.i'), '2026-01-01'
WHERE NOT EXISTS (SELECT 1 FROM sla_rules WHERE category_id=8 AND priority_level=3
  AND effective_from <= CURRENT_DATE AND (effective_to IS NULL OR effective_to >= CURRENT_DATE));

-- Категория 9: Серверы и хранилища — добавить приоритет 3
INSERT INTO sla_rules (category_id, priority_level, max_response_time_hours, max_resolution_time_hours, created_by, effective_from)
SELECT 9, 3, 8, 48,
  (SELECT user_id FROM users WHERE login='fedorov.i'), '2026-01-01'
WHERE NOT EXISTS (SELECT 1 FROM sla_rules WHERE category_id=9 AND priority_level=3
  AND effective_from <= CURRENT_DATE AND (effective_to IS NULL OR effective_to >= CURRENT_DATE));

-- Категория 10: Прочие запросы — добавить приоритет 1
INSERT INTO sla_rules (category_id, priority_level, max_response_time_hours, max_resolution_time_hours, created_by, effective_from)
SELECT 10, 1, 2, 24,
  (SELECT user_id FROM users WHERE login='fedorov.i'), '2026-01-01'
WHERE NOT EXISTS (SELECT 1 FROM sla_rules WHERE category_id=10 AND priority_level=1
  AND effective_from <= CURRENT_DATE AND (effective_to IS NULL OR effective_to >= CURRENT_DATE));

-- ============================
-- Подкатегории: наследуют SLA от родительских
-- ============================

-- Категория 11: Замена комплектующих (родитель: 1 - Аппаратное обеспечение)
INSERT INTO sla_rules (category_id, priority_level, max_response_time_hours, max_resolution_time_hours, created_by, effective_from)
SELECT 11, priority_level, max_response_time_hours, max_resolution_time_hours,
  created_by, effective_from
FROM sla_rules WHERE category_id = 1
  AND effective_from <= CURRENT_DATE AND (effective_to IS NULL OR effective_to >= CURRENT_DATE)
  AND NOT EXISTS (SELECT 1 FROM sla_rules sr2 WHERE sr2.category_id=11 AND sr2.priority_level=sla_rules.priority_level
    AND sr2.effective_from <= CURRENT_DATE AND (sr2.effective_to IS NULL OR sr2.effective_to >= CURRENT_DATE));

-- Категория 12: Подключение периферии (родитель: 1 - Аппаратное обеспечение)
INSERT INTO sla_rules (category_id, priority_level, max_response_time_hours, max_resolution_time_hours, created_by, effective_from)
SELECT 12, priority_level, max_response_time_hours, max_resolution_time_hours,
  created_by, effective_from
FROM sla_rules WHERE category_id = 1
  AND effective_from <= CURRENT_DATE AND (effective_to IS NULL OR effective_to >= CURRENT_DATE)
  AND NOT EXISTS (SELECT 1 FROM sla_rules sr2 WHERE sr2.category_id=12 AND sr2.priority_level=sla_rules.priority_level
    AND sr2.effective_from <= CURRENT_DATE AND (sr2.effective_to IS NULL OR sr2.effective_to >= CURRENT_DATE));

-- Категория 13: Установка ОС (родитель: 2 - Программное обеспечение)
INSERT INTO sla_rules (category_id, priority_level, max_response_time_hours, max_resolution_time_hours, created_by, effective_from)
SELECT 13, priority_level, max_response_time_hours, max_resolution_time_hours,
  created_by, effective_from
FROM sla_rules WHERE category_id = 2
  AND effective_from <= CURRENT_DATE AND (effective_to IS NULL OR effective_to >= CURRENT_DATE)
  AND NOT EXISTS (SELECT 1 FROM sla_rules sr2 WHERE sr2.category_id=13 AND sr2.priority_level=sla_rules.priority_level
    AND sr2.effective_from <= CURRENT_DATE AND (sr2.effective_to IS NULL OR sr2.effective_to >= CURRENT_DATE));

-- Категория 14: Установка офисного ПО (родитель: 2 - Программное обеспечение)
INSERT INTO sla_rules (category_id, priority_level, max_response_time_hours, max_resolution_time_hours, created_by, effective_from)
SELECT 14, priority_level, max_response_time_hours, max_resolution_time_hours,
  created_by, effective_from
FROM sla_rules WHERE category_id = 2
  AND effective_from <= CURRENT_DATE AND (effective_to IS NULL OR effective_to >= CURRENT_DATE)
  AND NOT EXISTS (SELECT 1 FROM sla_rules sr2 WHERE sr2.category_id=14 AND sr2.priority_level=sla_rules.priority_level
    AND sr2.effective_from <= CURRENT_DATE AND (sr2.effective_to IS NULL OR sr2.effective_to >= CURRENT_DATE));

-- Категория 15: Настройка VPN (родитель: 3 - Сетевая инфраструктура)
INSERT INTO sla_rules (category_id, priority_level, max_response_time_hours, max_resolution_time_hours, created_by, effective_from)
SELECT 15, priority_level, max_response_time_hours, max_resolution_time_hours,
  created_by, effective_from
FROM sla_rules WHERE category_id = 3
  AND effective_from <= CURRENT_DATE AND (effective_to IS NULL OR effective_to >= CURRENT_DATE)
  AND NOT EXISTS (SELECT 1 FROM sla_rules sr2 WHERE sr2.category_id=15 AND sr2.priority_level=sla_rules.priority_level
    AND sr2.effective_from <= CURRENT_DATE AND (sr2.effective_to IS NULL OR sr2.effective_to >= CURRENT_DATE));

-- Категория 16: Проблемы с Wi-Fi (родитель: 3 - Сетевая инфраструктура)
INSERT INTO sla_rules (category_id, priority_level, max_response_time_hours, max_resolution_time_hours, created_by, effective_from)
SELECT 16, priority_level, max_response_time_hours, max_resolution_time_hours,
  created_by, effective_from
FROM sla_rules WHERE category_id = 3
  AND effective_from <= CURRENT_DATE AND (effective_to IS NULL OR effective_to >= CURRENT_DATE)
  AND NOT EXISTS (SELECT 1 FROM sla_rules sr2 WHERE sr2.category_id=16 AND sr2.priority_level=sla_rules.priority_level
    AND sr2.effective_from <= CURRENT_DATE AND (sr2.effective_to IS NULL OR sr2.effective_to >= CURRENT_DATE));

-- ============================
-- Проверка: все категории должны иметь хотя бы 1 SLA-правило
-- ============================
SELECT tc.category_id, tc.name, COUNT(sr.sla_id) AS rules_count
FROM task_categories tc
LEFT JOIN sla_rules sr ON sr.category_id = tc.category_id
  AND sr.effective_from <= CURRENT_DATE
  AND (sr.effective_to IS NULL OR sr.effective_to >= CURRENT_DATE)
GROUP BY tc.category_id, tc.name
ORDER BY tc.category_id;
