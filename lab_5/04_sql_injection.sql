-- ============================================================
-- Лабораторная работа №5. Часть 4. SQL-инъекции
-- Выполнять под пользователем ships.
-- ============================================================

-- 1. Таблицы-жертвы (отдельные таблицы, чтобы не удалять данные из схемы судов)
CREATE TABLE injection_victim  (id INTEGER PRIMARY KEY, note TEXT);
CREATE TABLE injection_victim2 (id INTEGER PRIMARY KEY, note TEXT);
INSERT INTO injection_victim  VALUES (1, 'важные данные 1'), (2, 'важные данные 2');
INSERT INTO injection_victim2 VALUES (1, 'важные данные 3');

-- 2. Уязвимая процедура из задания. Для вставки используем info_source (столбец name)
CREATE OR REPLACE PROCEDURE my_procedure(n_table text, n_column text, n_param TEXT)
AS $$
BEGIN
    execute format('INSERT INTO %s (%s) VALUES (''%s'');', n_table, n_column, n_param);
END;
$$ LANGUAGE plpgsql;

-- 3. Нормальная работа процедуры
SELECT count(*) AS before_call FROM info_source;
CALL my_procedure('info_source', 'name', 'TEST SOURCE');
SELECT id, name FROM info_source WHERE name = 'TEST SOURCE';
SELECT count(*) AS after_call FROM info_source;

-- 4. Атака через параметр n_param: закрываем строку и скобку, добавляем DROP TABLE,
--    остаток исходной команды закомментирован
SELECT to_regclass('public.injection_victim') AS exists_before;
CALL my_procedure('info_source', 'name', 'x''); DROP TABLE injection_victim; --');
SELECT to_regclass('public.injection_victim') AS exists_after;
-- вставленная при этом строка 'x'
SELECT id, name FROM info_source WHERE name = 'x';

-- 5. Атака через параметр n_table: имя таблицы содержит продолжение команды
SELECT to_regclass('public.injection_victim2') AS exists_before;
CALL my_procedure('info_source (name) VALUES (''y''); DROP TABLE injection_victim2; --', 'name', 'z');
SELECT to_regclass('public.injection_victim2') AS exists_after;

-- ============================================================
-- ЗАЩИТА
-- ============================================================

-- 6. Таблицы-жертвы создаём заново
CREATE TABLE injection_victim  (id INTEGER PRIMARY KEY, note TEXT);
CREATE TABLE injection_victim2 (id INTEGER PRIMARY KEY, note TEXT);
INSERT INTO injection_victim  VALUES (1, 'важные данные 1'), (2, 'важные данные 2');
INSERT INTO injection_victim2 VALUES (1, 'важные данные 3');

-- 7. Безопасная версия: идентификаторы через %I и проверку по каталогу, значение - параметром USING
CREATE OR REPLACE PROCEDURE my_procedure_safe(n_table text, n_column text, n_param TEXT)
AS $$
BEGIN
    IF to_regclass(format('public.%I', n_table)) IS NULL THEN
        RAISE EXCEPTION 'Таблица "%" не существует', n_table;
    END IF;
    IF NOT EXISTS (SELECT 1 FROM information_schema.columns
                    WHERE table_schema = 'public' AND table_name = n_table AND column_name = n_column) THEN
        RAISE EXCEPTION 'Столбец "%" в таблице "%" не существует', n_column, n_table;
    END IF;
    EXECUTE format('INSERT INTO %I (%I) VALUES ($1);', n_table, n_column) USING n_param;
END;
$$ LANGUAGE plpgsql;

-- 8. Те же атаки против безопасной процедуры
CALL my_procedure_safe('info_source', 'name', 'SAFE SOURCE');
CALL my_procedure_safe('info_source', 'name', 'x''); DROP TABLE injection_victim; --');
SELECT to_regclass('public.injection_victim') AS victim_exists;
-- атака через имя таблицы: ожидается ошибка
CALL my_procedure_safe('info_source (name) VALUES (''y''); DROP TABLE injection_victim2; --', 'name', 'z');
SELECT to_regclass('public.injection_victim2') AS victim2_exists;
-- строка с атакой сохранена как обычный текст
SELECT id, name FROM info_source WHERE name LIKE '%DROP TABLE%';

-- 9. Уборка
DELETE FROM info_source WHERE name IN ('TEST SOURCE', 'x', 'SAFE SOURCE') OR name LIKE '%DROP TABLE%';
DROP TABLE IF EXISTS injection_victim, injection_victim2;
DROP PROCEDURE IF EXISTS my_procedure_safe(text, text, text);
DROP PROCEDURE IF EXISTS my_procedure(text, text, text);
