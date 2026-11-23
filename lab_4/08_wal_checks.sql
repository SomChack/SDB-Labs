-- ============================================================================
-- Лабораторная работа №4. Репликация пересылкой WAL (логическая репликация).
-- Шаг 3 из 3: проверка работы. Нужны два подключения:
--   МАСТЕР  -- db-master, порт 5432, БД ships
--   РЕПЛИКА -- db-slave,  порт 5433, БД ships
-- Каждый блок помечен, где его выполнять. Реплика отстаёт на доли секунды,
-- поэтому запросы к реплике выполняйте после изменений на мастере с небольшой паузой.
-- ============================================================================

-- ############################################################################
-- ЧАСТЬ А. Состояние репликации
-- ############################################################################

-- [МАСТЕР] слот репликации (создан подпиской) и подключённый подписчик
SELECT slot_name, plugin, slot_type, active, confirmed_flush_lsn
  FROM pg_replication_slots;

SELECT application_name, state, sent_lsn, replay_lsn,
       pg_wal_lsn_diff(sent_lsn, replay_lsn) AS lag_bytes
  FROM pg_stat_replication;

-- [МАСТЕР] и [РЕПЛИКА] содержимое совпадает: сравниваем число строк и контрольные суммы
SELECT count(*) AS positions, sum(id) AS sum_id, round(sum(speed), 3) AS sum_speed FROM ship_position;
SELECT count(*) AS ships, sum(imo) AS sum_imo FROM ship;

-- ############################################################################
-- ЧАСТЬ Б. Репликация изменений: INSERT, UPDATE, DELETE
-- ############################################################################

-- Б.1 INSERT [МАСТЕР]
INSERT INTO ship_position (voyage_id, received_at, info_source_id, latitude, longitude, speed) VALUES (49, TIMESTAMPTZ '2022-11-09 12:00:00+00', (SELECT min(id) FROM info_source), 70.977000, 73.560000, 30.000);
-- проверка [МАСТЕР] и [РЕПЛИКА]
SELECT id, voyage_id, received_at, speed FROM ship_position WHERE voyage_id = 49 AND received_at = TIMESTAMPTZ '2022-11-09 12:00:00+00';

-- Б.2 UPDATE [МАСТЕР]
UPDATE ship_position SET speed = 12.500 WHERE id = 75;
UPDATE ship SET name = 'Tor (WAL test)' WHERE imo = 5418197;
-- проверка [МАСТЕР] и [РЕПЛИКА]
SELECT id, speed FROM ship_position WHERE id = 75;
SELECT imo, name FROM ship WHERE imo = 5418197;

-- Б.3 DELETE [МАСТЕР]
DELETE FROM ship_position WHERE voyage_id = 49 AND received_at = TIMESTAMPTZ '2022-11-09 12:00:00+00';
-- проверка [МАСТЕР] и [РЕПЛИКА]
SELECT count(*) AS rows_left FROM ship_position WHERE voyage_id = 49 AND received_at = TIMESTAMPTZ '2022-11-09 12:00:00+00';

-- Б.4 возвращаем исходные значения [МАСТЕР]
UPDATE ship_position SET speed = 7.400 WHERE id = 75;
UPDATE ship SET name = 'Tor' WHERE imo = 5418197;

-- Б.5 массовое изменение: одним запросом добавляем 5000 строк [МАСТЕР]
INSERT INTO ship_position (voyage_id, received_at, info_source_id, latitude, longitude, speed) SELECT voyage_id, received_at + INTERVAL '10 years', info_source_id, latitude, longitude, speed FROM ship_position WHERE id <= 5000;
-- проверка [МАСТЕР] и [РЕПЛИКА]
SELECT count(*) AS positions FROM ship_position;
-- удаляем добавленные строки [МАСТЕР]
DELETE FROM ship_position WHERE received_at >= TIMESTAMPTZ '2030-01-01 00:00:00+00';
-- проверка [МАСТЕР] и [РЕПЛИКА]
SELECT count(*) AS positions FROM ship_position;

-- ############################################################################
-- ЧАСТЬ В. Реплика временно недоступна
-- ############################################################################
-- Выполните в терминале, в папке lab_4:   docker compose stop db-slave

-- [МАСТЕР] запись продолжает работать, ошибок нет (в отличие от репликации триггерами)
INSERT INTO ship_position (voyage_id, received_at, info_source_id, latitude, longitude, speed) SELECT voyage_id, received_at + INTERVAL '10 years', info_source_id, latitude, longitude, speed FROM ship_position WHERE id <= 5000;

-- [МАСТЕР] слот неактивен, мастер хранит для него WAL: смотрим накопившийся объём
SELECT slot_name, active, pg_size_pretty(pg_wal_lsn_diff(pg_current_wal_lsn(), confirmed_flush_lsn)) AS wal_backlog
  FROM pg_replication_slots;

-- Вернуть реплику в терминале:   docker compose start db-slave
-- Через несколько секунд [РЕПЛИКА] догоняет мастер:
SELECT count(*) AS positions FROM ship_position;

-- [МАСТЕР] очистка и проверка [РЕПЛИКА]
DELETE FROM ship_position WHERE received_at >= TIMESTAMPTZ '2030-01-01 00:00:00+00';
SELECT count(*) AS positions FROM ship_position;

-- ############################################################################
-- Удаление репликации (если нужно начать заново)
-- ############################################################################
-- [РЕПЛИКА] DROP SUBSCRIPTION sub_ships;       -- вместе с подпиской удалится слот на мастере
-- [МАСТЕР]  DROP PUBLICATION pub_ships;
