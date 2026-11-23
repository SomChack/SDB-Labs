-- ============================================================================
-- Лабораторная работа №4. Репликация пересылкой WAL (логическая репликация).
-- Шаг 2 из 3: ПОДПИСКА на РЕПЛИКЕ (db-slave, с хоста порт 5433, БД ships).
--
-- ВАЖНО: CREATE SUBSCRIPTION нельзя выполнять внутри блока транзакции. В DBeaver
-- должен быть включён режим автокоммита (Auto), в psql -- просто выполнить команду.
-- ============================================================================

-- 1. Подписка. Адрес мастера db-master:5432 -- это адрес внутри сети docker compose.
--    По умолчанию copy_data = true: сначала копируются все существующие строки таблиц,
--    затем подписчик получает поток изменений из WAL мастера.
CREATE SUBSCRIPTION sub_ships
    CONNECTION 'host=db-master port=5432 dbname=ships user=ships password=my_super_secret'
    PUBLICATION pub_ships;

-- 2. Подождите несколько секунд (идёт первоначальное копирование ~100 тысяч строк) и проверьте.
SELECT subname, subenabled, subpublications, subslotname
  FROM pg_subscription;

-- Состояние синхронизации таблиц: i = инициализация, d = копирование данных,
-- s = синхронизировано, r = готово (идёт обычная репликация)
SELECT srrelid::regclass AS table_name, srsubstate
  FROM pg_subscription_rel
 ORDER BY srrelid::regclass::text;

-- Рабочие процессы подписки
SELECT subname, pid IS NOT NULL AS worker_running, received_lsn, latest_end_lsn
  FROM pg_stat_subscription;

-- 3. Данные доехали
SELECT (SELECT count(*) FROM ship)          AS ship,
       (SELECT count(*) FROM ship_position) AS ship_position;
