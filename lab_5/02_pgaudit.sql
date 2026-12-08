-- ============================================================
-- Лабораторная работа №5. Часть 2. Аудит через pgaudit
-- Выполнять под пользователем ships. Настройки pgaudit заданы в postgres.conf.
-- ============================================================

-- 1. Подключение расширения
CREATE EXTENSION IF NOT EXISTS pgaudit;

SELECT extname, extversion FROM pg_extension WHERE extname = 'pgaudit';

-- 2. Проверка настроек: библиотека загружена, аудит всех классов включён
SHOW shared_preload_libraries;
SHOW pgaudit.log;
SHOW pgaudit.log_parameter;
SHOW log_connections;
SHOW log_disconnections;
SELECT name, setting FROM pg_settings
WHERE name IN ('logging_collector', 'log_destination', 'log_directory', 'log_filename')
ORDER BY name;

-- 3. Изменения, которые должны попасть в журнал

-- DDL
CREATE TABLE audit_demo (
    id    INTEGER GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    note  TEXT NOT NULL
);

-- WRITE
INSERT INTO audit_demo (note) VALUES ('первая запись'), ('вторая запись'), ('третья запись');
UPDATE audit_demo SET note = 'вторая запись (изменена)' WHERE id = 2;
DELETE FROM audit_demo WHERE id = 3;

-- READ
SELECT * FROM audit_demo ORDER BY id;
SELECT s.imo, s.name, c.code
FROM ship s JOIN country c ON c.id = s.flag_country_id
WHERE s.imo = 5418197;
SELECT count(*) FROM ship_position;

-- MISC_SET
SET work_mem = '8MB';
RESET work_mem;

-- FUNCTION
SELECT now(), version();
DO $$ BEGIN PERFORM count(*) FROM port; END $$;

-- ROLE
CREATE ROLE audit_guest LOGIN PASSWORD 'guest_pass';
GRANT SELECT ON country TO audit_guest;
ALTER ROLE audit_guest PASSWORD 'guest_pass_2';
REVOKE SELECT ON country FROM audit_guest;

-- команды под другим пользователем
SET SESSION AUTHORIZATION audit_guest;
SELECT current_user, session_user;
RESET SESSION AUTHORIZATION;

-- DDL: удаление
DROP TABLE audit_demo;
DROP ROLE audit_guest;

-- ============================================================
-- АУДИТ ВХОДА В БД
-- Запускается из оболочки (обычные подключения и неудачные попытки входа):
--   python login_demo.py
-- ============================================================

-- ============================================================
-- ВЫГРУЗКА ЖУРНАЛА (выполняется в оболочке, не в SQL):
--   docker compose exec db grep -E "AUDIT:|connection authorized|disconnection:|authentication failed" \
--       /var/lib/postgresql/data/log/postgresql.log > pgaudit.log
-- ============================================================
