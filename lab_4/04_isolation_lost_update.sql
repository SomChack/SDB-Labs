-- ============================================================================
-- Лабораторная работа №4. Проблема 4: ПОТЕРЯННОЕ ОБНОВЛЕНИЕ (lost update)
--
-- Три окна SQL-редактора с ОТДЕЛЬНЫМИ подключениями: СЕАНС 1, СЕАНС 2 и СЕАНС 3 (наблюдатель).
-- Таблица: ship_position. Строка: id = 75, исходная скорость 7.400.
-- Сценарий: приложение читает скорость, прибавляет к ней поправку и записывает результат.
-- СЕАНС 1 должен прибавить 1.0, СЕАНС 2 -- 2.0. Правильный итог: 7.400 + 1.0 + 2.0 = 10.400.
-- ============================================================================

-- ############################################################################
-- ЧАСТЬ А. Воспроизведение проблемы (READ COMMITTED, обновление по прочитанному значению)
-- ############################################################################

-- ШАГ 0 | любой сеанс: вернуть исходное значение
UPDATE ship_position SET speed = 7.400 WHERE id = 75;

-- ШАГ 1 | СЕАНС 1: читает значение
BEGIN;
SELECT id, speed FROM ship_position WHERE id = 75;
-- результат: 7.400 (приложение считает 7.400 + 1.0 = 8.400)

-- ШАГ 2 | СЕАНС 2: читает то же значение
BEGIN;
SELECT id, speed FROM ship_position WHERE id = 75;
-- результат: 7.400 (приложение считает 7.400 + 2.0 = 9.400)

-- ШАГ 3 | СЕАНС 1: записывает результат и фиксирует
UPDATE ship_position SET speed = 8.400 WHERE id = 75;
COMMIT;

-- ШАГ 4 | СЕАНС 2: записывает свой результат поверх и фиксирует
UPDATE ship_position SET speed = 9.400 WHERE id = 75;
COMMIT;

-- ШАГ 5 | СЕАНС 3: проверяем итог
SELECT id, speed FROM ship_position WHERE id = 75;
-- результат: 9.400 вместо 10.400 -- поправка +1.0 из сеанса 1 потеряна

-- ############################################################################
-- ЧАСТЬ Б. Решение 1: уровень REPEATABLE READ (ошибка сериализации и повтор транзакции)
-- ############################################################################

-- ШАГ 6 | любой сеанс: вернуть исходное значение
UPDATE ship_position SET speed = 7.400 WHERE id = 75;

-- ШАГ 7 | СЕАНС 1
BEGIN ISOLATION LEVEL REPEATABLE READ;
SELECT id, speed FROM ship_position WHERE id = 75;
-- результат: 7.400

-- ШАГ 8 | СЕАНС 2
BEGIN ISOLATION LEVEL REPEATABLE READ;
SELECT id, speed FROM ship_position WHERE id = 75;
-- результат: 7.400

-- ШАГ 9 | СЕАНС 1
UPDATE ship_position SET speed = 8.400 WHERE id = 75;
COMMIT;

-- ШАГ 10 | СЕАНС 2: строку уже изменила и зафиксировала другая транзакция
UPDATE ship_position SET speed = 9.400 WHERE id = 75;
-- результат: ERROR: could not serialize access due to concurrent update (SQLSTATE 40001)
ROLLBACK;

-- ШАГ 11 | СЕАНС 2: повторяет транзакцию целиком
BEGIN ISOLATION LEVEL REPEATABLE READ;
SELECT id, speed FROM ship_position WHERE id = 75;
-- результат: 8.400 (теперь видно значение сеанса 1)
UPDATE ship_position SET speed = 10.400 WHERE id = 75;
COMMIT;

-- ШАГ 12 | СЕАНС 3: проверяем итог
SELECT id, speed FROM ship_position WHERE id = 75;
-- результат: 10.400

-- ############################################################################
-- ЧАСТЬ В. Решение 2: явная блокировка строки SELECT ... FOR UPDATE (READ COMMITTED)
-- ############################################################################

-- ШАГ 13 | любой сеанс: вернуть исходное значение
UPDATE ship_position SET speed = 7.400 WHERE id = 75;

-- ШАГ 14 | СЕАНС 1: читает строку и блокирует её
BEGIN;
SELECT id, speed FROM ship_position WHERE id = 75 FOR UPDATE;
-- результат: 7.400

-- ШАГ 15 | СЕАНС 2: пытается прочитать ту же строку с блокировкой и ЖДЁТ (окно "зависает")
BEGIN;
SELECT id, speed FROM ship_position WHERE id = 75 FOR UPDATE;

-- ШАГ 16 | СЕАНС 3: смотрим, кто и чего ждёт
SELECT pid, state, wait_event_type, wait_event FROM pg_stat_activity WHERE wait_event_type = 'Lock' AND datname = current_database();
-- результат: одна строка, wait_event_type = Lock, wait_event = transactionid (это сеанс 2)
SELECT locktype, mode, granted FROM pg_locks WHERE NOT granted;
-- результат: transactionid | ShareLock | f

-- ШАГ 17 | СЕАНС 1: записывает результат и фиксирует
UPDATE ship_position SET speed = 8.400 WHERE id = 75;
COMMIT;
-- СЕАНС 2 после этого просыпается и получает свежее значение 8.400

-- ШАГ 18 | СЕАНС 2: прибавляет свою поправку к актуальному значению
UPDATE ship_position SET speed = 10.400 WHERE id = 75;
COMMIT;

-- ШАГ 19 | СЕАНС 3: проверяем итог
SELECT id, speed FROM ship_position WHERE id = 75;
-- результат: 10.400

-- ############################################################################
-- ЧАСТЬ Г. Решение 3: атомарное обновление без чтения значения в приложении
-- ############################################################################

-- ШАГ 20 | любой сеанс: вернуть исходное значение
UPDATE ship_position SET speed = 7.400 WHERE id = 75;

-- ШАГ 21 | СЕАНС 1
BEGIN;
UPDATE ship_position SET speed = speed + 1.0 WHERE id = 75;

-- ШАГ 22 | СЕАНС 2: ждёт, пока сеанс 1 завершит транзакцию
BEGIN;
UPDATE ship_position SET speed = speed + 2.0 WHERE id = 75;

-- ШАГ 23 | СЕАНС 1
COMMIT;
-- СЕАНС 2 после этого выполняет обновление над уже обновлённым значением

-- ШАГ 24 | СЕАНС 2
COMMIT;

-- ШАГ 25 | СЕАНС 3: проверяем итог
SELECT id, speed FROM ship_position WHERE id = 75;
-- результат: 10.400

-- ШАГ 26 | любой сеанс: вернуть исходное значение
UPDATE ship_position SET speed = 7.400 WHERE id = 75;
