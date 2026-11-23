-- ============================================================================
-- Лабораторная работа №4. Репликация пересылкой WAL (логическая репликация).
-- Шаг 1 из 3: ПУБЛИКАЦИЯ на МАСТЕРЕ (db-master, порт 5432, БД ships).
--
-- Реплицируются таблицы ship и ship_position. Таблицы-приёмники с теми же столбцами
-- уже созданы на db-slave скриптом init_slave.sql.
-- ============================================================================

-- 1. Уровень журнала WAL должен быть logical (задан в docker-compose.yml параметром -c wal_level=logical)
SHOW wal_level;

-- 2. Режим идентификации строк: для UPDATE/DELETE подписчик ищет строку по первичному ключу.
--    d = DEFAULT (первичный ключ)
SELECT c.relname, c.relreplident
  FROM pg_class c
 WHERE c.relname IN ('ship', 'ship_position') AND c.relkind = 'r'
 ORDER BY c.relname;

-- 3. Публикация: какие таблицы и какие операции отправляются подписчикам
CREATE PUBLICATION pub_ships FOR TABLE ship, ship_position;

SELECT pubname, puballtables, pubinsert, pubupdate, pubdelete, pubtruncate
  FROM pg_publication;

SELECT pubname, schemaname, tablename
  FROM pg_publication_tables
 ORDER BY tablename;
