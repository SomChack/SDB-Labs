-- ============================================================================
-- Лабораторная работа №4. Репликация через триггеры и postgres_fdw (способ PUSH).
--
-- ГДЕ ВЫПОЛНЯТЬ: на МАСТЕРЕ (db-master, порт 5432, БД ships), если не указано иное.
-- Реплицируются таблицы country и port. Таблицы-приёмники уже созданы на db-slave
-- скриптом init_slave.sql. Мастер сам записывает каждое изменение на db-slave:
-- триггер AFTER INSERT/UPDATE/DELETE вставляет, обновляет или удаляет строку во внешней
-- таблице, которая через postgres_fdw указывает на таблицу реплики.
-- ============================================================================

-- ----------------------------------------------------------------------------
-- 1. Расширение и подключение к удалённому серверу
-- ----------------------------------------------------------------------------
CREATE EXTENSION IF NOT EXISTS postgres_fdw;

-- Адрес db-slave и порт 5432 -- это адрес внутри сети docker compose
-- (порт 5433 наружу проброшен только для подключения с хоста).
CREATE SERVER slave_srv
    FOREIGN DATA WRAPPER postgres_fdw
    OPTIONS (host 'db-slave', port '5432', dbname 'ships');

CREATE USER MAPPING FOR ships
    SERVER slave_srv
    OPTIONS (user 'ships', password 'my_super_secret');

-- ----------------------------------------------------------------------------
-- 2. Внешние таблицы (в отдельной схеме replica, чтобы не пересекаться с основными)
-- ----------------------------------------------------------------------------
CREATE SCHEMA IF NOT EXISTS replica;

IMPORT FOREIGN SCHEMA public LIMIT TO (country, port)
    FROM SERVER slave_srv INTO replica;

SELECT foreign_table_schema, foreign_table_name, foreign_server_name
  FROM information_schema.foreign_tables
 ORDER BY foreign_table_name;

-- Проверка связи: на реплике пока пусто
SELECT (SELECT count(*) FROM replica.country) AS replica_country,
       (SELECT count(*) FROM replica.port)    AS replica_port;

-- ----------------------------------------------------------------------------
-- 3. Первоначальная синхронизация (выполняется один раз, сначала родитель, потом потомок)
-- ----------------------------------------------------------------------------
INSERT INTO replica.country (id, code) SELECT id, code FROM public.country ORDER BY id;
INSERT INTO replica.port (id, name, country_id) SELECT id, name, country_id FROM public.port ORDER BY id;

SELECT (SELECT count(*) FROM public.country)  AS master_country,
       (SELECT count(*) FROM replica.country) AS replica_country,
       (SELECT count(*) FROM public.port)     AS master_port,
       (SELECT count(*) FROM replica.port)    AS replica_port;

-- ----------------------------------------------------------------------------
-- 4. Триггерные функции и триггеры
-- ----------------------------------------------------------------------------
-- Триггеры AFTER ... FOR EACH ROW: срабатывают после успешной проверки ограничений
-- на мастере, поэтому на реплику попадают только допустимые строки.

CREATE OR REPLACE FUNCTION fn_replicate_country()
RETURNS trigger
LANGUAGE plpgsql
AS $$
BEGIN
    IF TG_OP = 'INSERT' THEN
        INSERT INTO replica.country (id, code) VALUES (NEW.id, NEW.code);
    ELSIF TG_OP = 'UPDATE' THEN
        UPDATE replica.country SET id = NEW.id, code = NEW.code WHERE id = OLD.id;
    ELSIF TG_OP = 'DELETE' THEN
        DELETE FROM replica.country WHERE id = OLD.id;
    END IF;
    RETURN NULL;   -- для AFTER-триггера возвращаемое значение не используется
END;
$$;

CREATE OR REPLACE FUNCTION fn_replicate_port()
RETURNS trigger
LANGUAGE plpgsql
AS $$
BEGIN
    IF TG_OP = 'INSERT' THEN
        INSERT INTO replica.port (id, name, country_id) VALUES (NEW.id, NEW.name, NEW.country_id);
    ELSIF TG_OP = 'UPDATE' THEN
        UPDATE replica.port SET id = NEW.id, name = NEW.name, country_id = NEW.country_id WHERE id = OLD.id;
    ELSIF TG_OP = 'DELETE' THEN
        DELETE FROM replica.port WHERE id = OLD.id;
    END IF;
    RETURN NULL;
END;
$$;

CREATE TRIGGER trg_replicate_country
    AFTER INSERT OR UPDATE OR DELETE ON public.country
    FOR EACH ROW EXECUTE FUNCTION fn_replicate_country();

CREATE TRIGGER trg_replicate_port
    AFTER INSERT OR UPDATE OR DELETE ON public.port
    FOR EACH ROW EXECUTE FUNCTION fn_replicate_port();

SELECT tgname, tgrelid::regclass AS table_name, tgenabled
  FROM pg_trigger
 WHERE tgname IN ('trg_replicate_country', 'trg_replicate_port')
 ORDER BY tgname;

-- Какая команда уходит на реплику (EXPLAIN без ANALYZE ничего не выполняет)
EXPLAIN (VERBOSE, COSTS OFF)
INSERT INTO replica.country (id, code) VALUES (100, 'EST');

-- ----------------------------------------------------------------------------
-- 5. Проверка работы
-- ----------------------------------------------------------------------------
-- 5.1 INSERT: новая страна и новый порт
INSERT INTO country (code) VALUES ('EST');
INSERT INTO port (name, country_id) SELECT 'EETLL', id FROM country WHERE code = 'EST';

-- результат на мастере
SELECT c.id AS country_id, c.code, p.id AS port_id, p.name
  FROM country c JOIN port p ON p.country_id = c.id WHERE c.code = 'EST';
-- результат на реплике (через внешние таблицы)
SELECT c.id AS country_id, c.code, p.id AS port_id, p.name
  FROM replica.country c JOIN replica.port p ON p.country_id = c.id WHERE c.code = 'EST';

-- >>> ТО ЖЕ САМОЕ НА РЕПЛИКЕ: откройте подключение к db-slave (порт 5433) и выполните:
-- SELECT c.id AS country_id, c.code, p.id AS port_id, p.name
--   FROM country c JOIN port p ON p.country_id = c.id WHERE c.code = 'EST';

-- 5.2 UPDATE
UPDATE port SET name = 'EETAL' WHERE name = 'EETLL';
SELECT id, name FROM port WHERE name LIKE 'EET%';
SELECT id, name FROM replica.port WHERE name LIKE 'EET%';

-- 5.3 DELETE (сначала потомок, затем родитель -- этого требует внешний ключ)
DELETE FROM port WHERE name = 'EETAL';
DELETE FROM country WHERE code = 'EST';
SELECT (SELECT count(*) FROM country WHERE code = 'EST')         AS master_country,
       (SELECT count(*) FROM replica.country WHERE code = 'EST') AS replica_country,
       (SELECT count(*) FROM port WHERE name LIKE 'EET%')        AS master_port,
       (SELECT count(*) FROM replica.port WHERE name LIKE 'EET%') AS replica_port;

-- 5.4 Откат транзакции на мастере откатывает и запись на реплике
BEGIN;
INSERT INTO country (code) VALUES ('FIN');
SELECT code FROM replica.country WHERE code = 'FIN';   -- внутри транзакции запись на реплике уже есть
ROLLBACK;
SELECT (SELECT count(*) FROM country WHERE code = 'FIN')         AS master_country,
       (SELECT count(*) FROM replica.country WHERE code = 'FIN') AS replica_country;

-- 5.5 Нарушение ограничения: ошибка на мастере, на реплику ничего не попадает
INSERT INTO country (code) VALUES ('rus');
SELECT (SELECT count(*) FROM country)         AS master_country,
       (SELECT count(*) FROM replica.country) AS replica_country;

-- ----------------------------------------------------------------------------
-- 6. Что будет, если реплика недоступна
-- ----------------------------------------------------------------------------
-- Выполните в терминале, в папке lab_4:   docker compose stop db-slave
-- Затем на мастере:
-- INSERT INTO country (code) VALUES ('EST');
-- Ожидаемый результат: ошибка подключения к серверу slave_srv, вставка на мастере отменена:
-- SELECT count(*) FROM country WHERE code = 'EST';   -- 0
-- Вернуть реплику:                         docker compose start db-slave
