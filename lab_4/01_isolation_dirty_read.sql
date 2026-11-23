-- ============================================================================
-- Лабораторная работа №4. Проблема 1: ГРЯЗНОЕ ЧТЕНИЕ (dirty read)
--
-- Нужны два окна SQL-редактора с ОТДЕЛЬНЫМИ подключениями к БД ships:
-- СЕАНС 1 и СЕАНС 2. Шаги выполняются строго по номерам, в указанных окнах.
-- Таблица: ship_position (позиции судов). Строка: id = 75, исходная скорость 7.400.
-- ============================================================================

-- ШАГ 0 | любой сеанс: вернуть исходное значение
UPDATE ship_position SET speed = 7.400 WHERE id = 75;

-- ШАГ 1 | СЕАНС 1: меняем скорость и НЕ завершаем транзакцию
BEGIN;
UPDATE ship_position SET speed = 99.999 WHERE id = 75;
SELECT id, speed FROM ship_position WHERE id = 75;
-- результат: 99.999 (свои незафиксированные изменения транзакция видит)

-- ШАГ 2 | СЕАНС 2: пробуем прочитать чужое незафиксированное значение
-- на самом слабом уровне изоляции READ UNCOMMITTED
BEGIN ISOLATION LEVEL READ UNCOMMITTED;
SHOW transaction_isolation;
-- результат: read uncommitted
SELECT id, speed FROM ship_position WHERE id = 75;
-- результат: 7.400 (а НЕ 99.999 -- грязного чтения нет)
COMMIT;

-- ШАГ 3 | СЕАНС 2: то же самое на остальных уровнях изоляции
BEGIN ISOLATION LEVEL READ COMMITTED;
SHOW transaction_isolation;
SELECT id, speed FROM ship_position WHERE id = 75;
COMMIT;

BEGIN ISOLATION LEVEL REPEATABLE READ;
SHOW transaction_isolation;
SELECT id, speed FROM ship_position WHERE id = 75;
COMMIT;

BEGIN ISOLATION LEVEL SERIALIZABLE;
SHOW transaction_isolation;
SELECT id, speed FROM ship_position WHERE id = 75;
COMMIT;
-- результат на всех уровнях: 7.400

-- ШАГ 4 | СЕАНС 1: откатываем изменение
ROLLBACK;

-- ШАГ 5 | СЕАНС 2: читаем ещё раз
SELECT id, speed FROM ship_position WHERE id = 75;
-- результат: 7.400

-- Вывод: PostgreSQL принимает команду READ UNCOMMITTED, но фактически работает
-- на уровне READ COMMITTED, поэтому грязное чтение в нём невозможно на любом уровне.
-- Из-за MVCC читающая транзакция видит только зафиксированную версию строки.
