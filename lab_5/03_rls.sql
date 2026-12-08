-- ============================================================
-- Лабораторная работа №5. Часть 3. Row Level Security
-- Таблица ship, ограничение по флагу (flag_country_id). Выполнять под пользователем ships.
-- ============================================================

-- 1. Распределение судов по флагам в загруженных данных
SELECT c.code AS flag, count(*) AS ships
FROM ship s LEFT JOIN country c ON c.id = s.flag_country_id
GROUP BY c.code
ORDER BY ships DESC, flag;

-- 2. Три пользователя
CREATE ROLE user_rus LOGIN PASSWORD 'rus_pass';
CREATE ROLE user_pol LOGIN PASSWORD 'pol_pass';
CREATE ROLE user_nor LOGIN PASSWORD 'nor_pass';

GRANT SELECT, INSERT, UPDATE ON ship TO user_rus, user_pol, user_nor;
GRANT SELECT ON country TO user_rus, user_pol, user_nor;

-- 3. Почти все суда идут под флагом RUS, поэтому искусственно увеличиваем разнообразие флагов:
--    суда RUS с imo % 3 = 1 переводим под POL, с imo % 3 = 2 - под NOR
UPDATE ship
   SET flag_country_id = (SELECT id FROM country WHERE code = 'POL')
 WHERE flag_country_id = (SELECT id FROM country WHERE code = 'RUS') AND imo % 3 = 1;

UPDATE ship
   SET flag_country_id = (SELECT id FROM country WHERE code = 'NOR')
 WHERE flag_country_id = (SELECT id FROM country WHERE code = 'RUS') AND imo % 3 = 2;

SELECT c.code AS flag, count(*) AS ships
FROM ship s LEFT JOIN country c ON c.id = s.flag_country_id
GROUP BY c.code
ORDER BY ships DESC, flag;

-- 4. Включение RLS и политики (по одной на пользователя)
ALTER TABLE ship ENABLE ROW LEVEL SECURITY;

CREATE POLICY ship_flag_rus ON ship FOR ALL TO user_rus
    USING      (flag_country_id = (SELECT id FROM country WHERE code = 'RUS'))
    WITH CHECK (flag_country_id = (SELECT id FROM country WHERE code = 'RUS'));

CREATE POLICY ship_flag_pol ON ship FOR ALL TO user_pol
    USING      (flag_country_id = (SELECT id FROM country WHERE code = 'POL'))
    WITH CHECK (flag_country_id = (SELECT id FROM country WHERE code = 'POL'));

CREATE POLICY ship_flag_nor ON ship FOR ALL TO user_nor
    USING      (flag_country_id = (SELECT id FROM country WHERE code = 'NOR'))
    WITH CHECK (flag_country_id = (SELECT id FROM country WHERE code = 'NOR'));

SELECT relname, relrowsecurity, relforcerowsecurity FROM pg_class WHERE relname = 'ship';
SELECT policyname, roles, cmd, qual, with_check FROM pg_policies WHERE tablename = 'ship' ORDER BY policyname;

-- 5. Проверка: владелец (суперпользователь ships) видит все суда
SELECT count(*) AS all_ships FROM ship;

-- 6. Пользователь user_rus
SET SESSION AUTHORIZATION user_rus;
SELECT session_user, current_user;
SELECT count(*) AS visible_ships FROM ship;
SELECT c.code, count(*) FROM ship s JOIN country c ON c.id = s.flag_country_id GROUP BY c.code;
SELECT imo, name FROM ship ORDER BY imo LIMIT 5;
-- судно под флагом NOR (imo 9796896) недоступно, даже если обратиться к нему по ключу
SELECT imo, name FROM ship WHERE imo = 9796896;
-- чужое судно изменить нельзя: обновляется 0 строк
UPDATE ship SET name = 'HACKED' WHERE imo = 9796896;
-- своё судно изменить можно
UPDATE ship SET name = 'Dudinka (rus)' WHERE imo = 6920094;
-- перевести своё судно под чужой флаг нельзя (ошибка WITH CHECK)
UPDATE ship SET flag_country_id = (SELECT id FROM country WHERE code = 'NOR') WHERE imo = 6920094;
-- добавить судно с чужим флагом нельзя (ошибка WITH CHECK)
INSERT INTO ship (imo, mmsi, call_sign, name, name_lat, flag_country_id)
VALUES (1234568, '273000002', 'TEST2', 'Foreign flag', 'Foreign flag',
        (SELECT id FROM country WHERE code = 'NOR'));
-- в плане запроса виден фильтр политики
EXPLAIN SELECT * FROM ship;
RESET SESSION AUTHORIZATION;

-- 7. Пользователь user_pol
SET SESSION AUTHORIZATION user_pol;
SELECT session_user, current_user;
SELECT count(*) AS visible_ships FROM ship;
SELECT imo, name, mmsi FROM ship ORDER BY imo LIMIT 5;
SELECT imo, name FROM ship WHERE imo = 5418197;      -- судно NOR (бывшее RUS)
RESET SESSION AUTHORIZATION;

-- 8. Пользователь user_nor
SET SESSION AUTHORIZATION user_nor;
SELECT session_user, current_user;
SELECT count(*) AS visible_ships FROM ship;
SELECT imo, name, mmsi FROM ship ORDER BY imo LIMIT 5;
SELECT imo, name FROM ship WHERE imo = 6920094;      -- судно RUS
RESET SESSION AUTHORIZATION;

-- 9. Роль ship_editor из части 1: политик для неё нет, поэтому строк она не видит
SET SESSION AUTHORIZATION ship_editor;
SELECT count(*) AS visible_ships FROM ship;
RESET SESSION AUTHORIZATION;

-- 10. Возврат названия судна и проверка записи изменений в журнал аудита
UPDATE ship SET name = 'Dudinka' WHERE imo = 6920094;

SELECT id, changed_by, operation, record_pk, changed_fields, old_values, new_values, changed_at
FROM audit_log
WHERE changed_by IN ('user_rus', 'user_pol', 'user_nor')
ORDER BY id;

SELECT changed_by, operation, count(*) AS changes
FROM audit_log
GROUP BY changed_by, operation
ORDER BY changed_by, operation;
