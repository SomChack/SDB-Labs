-- ============================================================================
-- Лабораторная работа №4. Проблема 3: ФАНТОМНОЕ ЧТЕНИЕ (phantom read)
--
-- Два окна SQL-редактора с ОТДЕЛЬНЫМИ подключениями: СЕАНС 1 и СЕАНС 2.
-- Таблица: ship_position. Выборка по условию: позиции рейса 49 за сутки 09.11.2022 (UTC).
-- В выборке исходно 12 строк, средняя скорость 1.008.
-- ============================================================================

-- ШАГ 0 | любой сеанс: убрать строку, которую добавляет сеанс 2 (если осталась с прошлого раза)
DELETE FROM ship_position WHERE voyage_id = 49 AND received_at = TIMESTAMPTZ '2022-11-09 12:00:00+00';

-- ############################################################################
-- ЧАСТЬ А. Воспроизведение проблемы (уровень READ COMMITTED)
-- ############################################################################

-- ШАГ 1 | СЕАНС 1: первая выборка по условию
BEGIN ISOLATION LEVEL READ COMMITTED;
SELECT count(*) AS positions, round(avg(speed), 3) AS avg_speed FROM ship_position WHERE voyage_id = 49 AND received_at >= TIMESTAMPTZ '2022-11-09 00:00:00+00' AND received_at < TIMESTAMPTZ '2022-11-10 00:00:00+00';
-- результат: 12 | 1.008

-- ШАГ 2 | СЕАНС 2: добавляет новую позицию, попадающую в то же условие, и фиксирует
BEGIN;
INSERT INTO ship_position (voyage_id, received_at, info_source_id, latitude, longitude, speed) VALUES (49, TIMESTAMPTZ '2022-11-09 12:00:00+00', (SELECT min(id) FROM info_source), 70.977000, 73.560000, 30.000);
COMMIT;

-- ШАГ 3 | СЕАНС 1: та же выборка в той же транзакции
SELECT count(*) AS positions, round(avg(speed), 3) AS avg_speed FROM ship_position WHERE voyage_id = 49 AND received_at >= TIMESTAMPTZ '2022-11-09 00:00:00+00' AND received_at < TIMESTAMPTZ '2022-11-10 00:00:00+00';
-- результат: 13 | 3.238 -- появилась "фантомная" строка
COMMIT;

-- ############################################################################
-- ЧАСТЬ Б. Решение: уровень REPEATABLE READ
-- ############################################################################

-- ШАГ 4 | любой сеанс: убрать добавленную строку
DELETE FROM ship_position WHERE voyage_id = 49 AND received_at = TIMESTAMPTZ '2022-11-09 12:00:00+00';

-- ШАГ 5 | СЕАНС 1
BEGIN ISOLATION LEVEL REPEATABLE READ;
SELECT count(*) AS positions, round(avg(speed), 3) AS avg_speed FROM ship_position WHERE voyage_id = 49 AND received_at >= TIMESTAMPTZ '2022-11-09 00:00:00+00' AND received_at < TIMESTAMPTZ '2022-11-10 00:00:00+00';
-- результат: 12 | 1.008

-- ШАГ 6 | СЕАНС 2
BEGIN;
INSERT INTO ship_position (voyage_id, received_at, info_source_id, latitude, longitude, speed) VALUES (49, TIMESTAMPTZ '2022-11-09 12:00:00+00', (SELECT min(id) FROM info_source), 70.977000, 73.560000, 30.000);
COMMIT;

-- ШАГ 7 | СЕАНС 1
SELECT count(*) AS positions, round(avg(speed), 3) AS avg_speed FROM ship_position WHERE voyage_id = 49 AND received_at >= TIMESTAMPTZ '2022-11-09 00:00:00+00' AND received_at < TIMESTAMPTZ '2022-11-10 00:00:00+00';
-- результат: 12 | 1.008 -- фантом не появился (в PostgreSQL снимок данных исключает его уже на этом уровне)
COMMIT;

-- ШАГ 8 | СЕАНС 1: после завершения транзакции строка видна
SELECT count(*) AS positions, round(avg(speed), 3) AS avg_speed FROM ship_position WHERE voyage_id = 49 AND received_at >= TIMESTAMPTZ '2022-11-09 00:00:00+00' AND received_at < TIMESTAMPTZ '2022-11-10 00:00:00+00';
-- результат: 13 | 3.238

-- ############################################################################
-- ЧАСТЬ В. Решение: уровень SERIALIZABLE
-- ############################################################################

-- ШАГ 9 | любой сеанс: убрать добавленную строку
DELETE FROM ship_position WHERE voyage_id = 49 AND received_at = TIMESTAMPTZ '2022-11-09 12:00:00+00';

-- ШАГ 10 | СЕАНС 1
BEGIN ISOLATION LEVEL SERIALIZABLE;
SELECT count(*) AS positions, round(avg(speed), 3) AS avg_speed FROM ship_position WHERE voyage_id = 49 AND received_at >= TIMESTAMPTZ '2022-11-09 00:00:00+00' AND received_at < TIMESTAMPTZ '2022-11-10 00:00:00+00';
-- результат: 12 | 1.008

-- ШАГ 11 | СЕАНС 2
BEGIN;
INSERT INTO ship_position (voyage_id, received_at, info_source_id, latitude, longitude, speed) VALUES (49, TIMESTAMPTZ '2022-11-09 12:00:00+00', (SELECT min(id) FROM info_source), 70.977000, 73.560000, 30.000);
COMMIT;

-- ШАГ 12 | СЕАНС 1
SELECT count(*) AS positions, round(avg(speed), 3) AS avg_speed FROM ship_position WHERE voyage_id = 49 AND received_at >= TIMESTAMPTZ '2022-11-09 00:00:00+00' AND received_at < TIMESTAMPTZ '2022-11-10 00:00:00+00';
-- результат: 12 | 1.008
COMMIT;

-- ШАГ 13 | любой сеанс: очистка
DELETE FROM ship_position WHERE voyage_id = 49 AND received_at = TIMESTAMPTZ '2022-11-09 12:00:00+00';
