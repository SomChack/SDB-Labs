-- ============================================================
-- Лабораторная работа №5. Часть 1. Аудит через триггеры
-- Таблица: ship. Выполнять под пользователем ships после load_data.py
-- ============================================================

-- 1. Таблица аудита: одна запись на одно изменение строки
CREATE TABLE audit_log (
    id              BIGINT GENERATED ALWAYS AS IDENTITY,        -- суррогатный идентификатор изменения
    table_name      TEXT        NOT NULL,                       -- изменённая таблица
    operation       TEXT        NOT NULL,                       -- INSERT / UPDATE / DELETE
    record_pk       TEXT        NOT NULL,                       -- первичный ключ изменённой строки
    changed_fields  TEXT[]      NOT NULL,                       -- изменившиеся поля
    old_values      JSONB,                                      -- предыдущие значения этих полей
    new_values      JSONB,                                      -- новые значения этих полей
    changed_by      TEXT        NOT NULL DEFAULT session_user,  -- пользователь, изменивший данные
    changed_at      TIMESTAMPTZ NOT NULL DEFAULT clock_timestamp(), -- время изменения
    CONSTRAINT pk_audit_log PRIMARY KEY (id),
    CONSTRAINT chk_audit_log_operation CHECK (operation IN ('INSERT', 'UPDATE', 'DELETE'))
);

-- 2. Обычные пользователи не должны читать и менять журнал
REVOKE ALL ON audit_log FROM PUBLIC;

-- 3. Триггерная функция аудита (универсальная: подходит для любой таблицы)
--    Имя столбца первичного ключа передаётся первым аргументом триггера.
--    SECURITY DEFINER: запись в audit_log выполняется от имени владельца функции,
--    поэтому пользователи без прав на audit_log тоже попадают в журнал.
--    Пользователь определяется через session_user, а не current_user.
CREATE OR REPLACE FUNCTION fn_audit_row()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
DECLARE
    v_pk     TEXT := TG_ARGV[0];
    v_fields TEXT[];
    v_old    JSONB;
    v_new    JSONB;
BEGIN
    IF TG_OP = 'INSERT' THEN
        INSERT INTO audit_log (table_name, operation, record_pk, changed_fields, old_values, new_values)
        SELECT TG_TABLE_NAME, TG_OP, to_jsonb(NEW) ->> v_pk,
               array_agg(key ORDER BY key), NULL, to_jsonb(NEW)
        FROM jsonb_object_keys(to_jsonb(NEW)) AS key;

    ELSIF TG_OP = 'DELETE' THEN
        INSERT INTO audit_log (table_name, operation, record_pk, changed_fields, old_values, new_values)
        SELECT TG_TABLE_NAME, TG_OP, to_jsonb(OLD) ->> v_pk,
               array_agg(key ORDER BY key), to_jsonb(OLD), NULL
        FROM jsonb_object_keys(to_jsonb(OLD)) AS key;

    ELSE -- UPDATE: сравниваем старую и новую строки по полям
        SELECT array_agg(o.key ORDER BY o.key),
               jsonb_object_agg(o.key, o.value),
               jsonb_object_agg(o.key, n.value)
          INTO v_fields, v_old, v_new
          FROM jsonb_each(to_jsonb(OLD)) AS o
          JOIN jsonb_each(to_jsonb(NEW)) AS n ON n.key = o.key
         WHERE o.value IS DISTINCT FROM n.value;

        IF v_fields IS NULL THEN
            RETURN NULL;   -- ни одно поле не изменилось, запись в журнал не нужна
        END IF;

        INSERT INTO audit_log (table_name, operation, record_pk, changed_fields, old_values, new_values)
        VALUES (TG_TABLE_NAME, TG_OP, to_jsonb(NEW) ->> v_pk, v_fields, v_old, v_new);
    END IF;

    RETURN NULL;   -- триггер AFTER, возвращаемое значение игнорируется
END;
$$;

-- 4. Триггер на таблице ship (первичный ключ - imo)
CREATE TRIGGER trg_audit_ship
    AFTER INSERT OR UPDATE OR DELETE ON ship
    FOR EACH ROW
    EXECUTE FUNCTION fn_audit_row('imo');

-- 5. Защита журнала от изменения: UPDATE, DELETE и TRUNCATE запрещены
CREATE OR REPLACE FUNCTION fn_audit_log_immutable()
RETURNS trigger
LANGUAGE plpgsql
AS $$
BEGIN
    RAISE EXCEPTION 'Журнал аудита нельзя изменять или удалять (операция %)', TG_OP
        USING ERRCODE = 'insufficient_privilege';
END;
$$;

CREATE TRIGGER trg_audit_log_no_change
    BEFORE UPDATE OR DELETE ON audit_log
    FOR EACH ROW EXECUTE FUNCTION fn_audit_log_immutable();

CREATE TRIGGER trg_audit_log_no_truncate
    BEFORE TRUNCATE ON audit_log
    FOR EACH STATEMENT EXECUTE FUNCTION fn_audit_log_immutable();

-- 6. Второй пользователь для проверки поля changed_by
CREATE ROLE ship_editor LOGIN PASSWORD 'editor_pass';
GRANT SELECT, UPDATE ON ship TO ship_editor;

-- 7. Проверка: триггер создан
SELECT tgname, tgenabled, pg_get_triggerdef(oid) AS definition
FROM pg_trigger
WHERE tgrelid IN ('ship'::regclass, 'audit_log'::regclass) AND NOT tgisinternal
ORDER BY tgname;

-- ============================================================
-- ИЗМЕНЕНИЯ ДАННЫХ
-- ============================================================

-- 8. Одно поле (пользователь ships)
UPDATE ship SET name = 'Tor (audit test)' WHERE imo = 5418197;

-- 9. Два поля сразу (пользователь ships)
UPDATE ship SET call_sign = 'UBWX9', name_lat = 'Tor-AUDIT' WHERE imo = 5418197;

-- 10. Изменение под другим пользователем: session_user становится ship_editor
SET SESSION AUTHORIZATION ship_editor;
SELECT session_user, current_user;
UPDATE ship SET name = 'Dudinka (editor)' WHERE imo = 6920094;
-- журнал недоступен обычному пользователю
SELECT count(*) FROM audit_log;                 -- ожидается ошибка: permission denied
RESET SESSION AUTHORIZATION;

-- 11. Обновление без фактического изменения значения: записи в журнале не появляется
SELECT count(*) AS before_noop FROM audit_log;
UPDATE ship SET name = name WHERE imo = 5418197;
SELECT count(*) AS after_noop FROM audit_log;

-- 12. Вставка и удаление
INSERT INTO ship (imo, mmsi, call_sign, name, name_lat, flag_country_id)
VALUES (1234567, '273000001', 'TEST1', 'Test ship', 'Test ship',
        (SELECT id FROM country WHERE code = 'RUS'));
DELETE FROM ship WHERE imo = 1234567;

-- 13. Возврат исходных значений
UPDATE ship SET name = 'Tor', call_sign = 'UBWX', name_lat = 'Tor' WHERE imo = 5418197;
SET SESSION AUTHORIZATION ship_editor;
UPDATE ship SET name = 'Dudinka' WHERE imo = 6920094;
RESET SESSION AUTHORIZATION;

-- 14. Попытка подправить журнал (даже владельцем): ожидается ошибка
UPDATE audit_log SET changed_by = 'nobody' WHERE id = 1;
DELETE FROM audit_log WHERE id = 1;
TRUNCATE audit_log;

-- ============================================================
-- ПРОСМОТР ЖУРНАЛА
-- ============================================================

-- 15. Журнал целиком (одна строка = одно изменение)
SELECT id, table_name, operation, record_pk, changed_fields, old_values, new_values,
       changed_by, changed_at
FROM audit_log
ORDER BY id;

-- 16. Те же данные в развёрнутом виде: одна строка = одно изменённое поле
SELECT a.id, a.changed_by, a.changed_at, a.operation, a.record_pk,
       k AS field, a.old_values ->> k AS old_value, a.new_values ->> k AS new_value
FROM audit_log a
CROSS JOIN LATERAL unnest(a.changed_fields) AS k
ORDER BY a.id, k;

-- 17. Сводка по пользователям и операциям
SELECT changed_by, operation, count(*) AS changes
FROM audit_log
GROUP BY changed_by, operation
ORDER BY changed_by, operation;

-- 18. История одного судна
SELECT id, operation, changed_fields, old_values, new_values, changed_by, changed_at
FROM audit_log
WHERE table_name = 'ship' AND record_pk = '5418197'
ORDER BY id;

-- Дамп таблицы аудита (выполняется в оболочке, не в SQL):
--   docker compose exec -T db pg_dump -U ships -d ships -t audit_log --inserts > audit_dump.sql
