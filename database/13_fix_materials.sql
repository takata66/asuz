-- ============================================================
-- Миграция: Исправление таблицы materials
-- 1. Добавить столбец description
-- 2. Предоставить UPDATE на materials для role_it_specialist
-- ============================================================

-- Добавляем столбец описания (если ещё не существует)
DO $$
BEGIN
    IF NOT EXISTS (
        SELECT 1 FROM information_schema.columns
        WHERE table_name = 'materials' AND column_name = 'description'
    ) THEN
        ALTER TABLE materials ADD COLUMN description TEXT;
        COMMENT ON COLUMN materials.description IS 'Описание материала';
        RAISE NOTICE 'Столбец description добавлен в таблицу materials';
    ELSE
        RAISE NOTICE 'Столбец description уже существует';
    END IF;
END $$;

-- Предоставляем UPDATE на materials для role_it_specialist (для списания)
GRANT SELECT, UPDATE ON materials TO role_it_specialist;

-- Проверка
SELECT column_name, data_type, is_nullable
FROM information_schema.columns
WHERE table_name = 'materials'
ORDER BY ordinal_position;
