#!/usr/bin/env python3
"""
Лабораторная работа №4. Демонстрация проблем изоляции транзакций в PostgreSQL.

Скрипт открывает два независимых сеанса (S1 и S2) к одной БД и по шагам воспроизводит
на таблице ship_position (позиции судов, ~100 тыс. строк) четыре проблемы параллелизма:

    1. грязное чтение            (dirty read)
    2. неповторяемое чтение      (non-repeatable read)
    3. фантомное чтение          (phantom read)
    4. потерянное обновление     (lost update)

для каждой проблемы показывается уровень изоляции, на котором она воспроизводится,
и способы её устранения. Каждая команда выводится в том виде, в котором она отправляется
в СУБД, вместе с результатом. Те же команды лежат в файлах 01_..04_*.sql для ручного
выполнения в двух окнах DBeaver/psql.

Примеры запуска:
    python isolation_demo.py                     # все сценарии
    python isolation_demo.py --only phantom      # один сценарий: dirty | nonrepeatable | phantom | lost
    python isolation_demo.py --host localhost --port 5432 --user ships --password my_super_secret
"""
from __future__ import annotations

import argparse
import os
import sys
import threading
import time

import psycopg2

# Строка ship_position, на которой воспроизводятся первые три проблемы (рейс 49, скорость 7.400)
TARGET_ID = 75
START_SPEED = "7.400"
# Время новой позиции для демонстрации фантомного чтения (рейс 49, сутки 2022-11-09 UTC)
PHANTOM_TS = "2022-11-09 12:00:00+00"

WINDOW = ("voyage_id = 49 AND received_at >= TIMESTAMPTZ '2022-11-09 00:00:00+00' "
          "AND received_at < TIMESTAMPTZ '2022-11-10 00:00:00+00'")


def fmt_table(cols, rows) -> str:
    data = [["" if v is None else str(v) for v in row] for row in rows]
    widths = [len(c) for c in cols]
    for row in data:
        for i, v in enumerate(row):
            widths[i] = max(widths[i], len(v))
    head = " | ".join(c.center(widths[i]) for i, c in enumerate(cols))
    sep = "-+-".join("-" * w for w in widths)
    body = [" | ".join(v.ljust(widths[i]) for i, v in enumerate(row)) for row in data]
    tail = f"(строк: {len(data)})"
    return "\n".join([head, sep, *body, tail])


class Pending:
    """Команда, которая выполняется в отдельном потоке, так как ждёт блокировку."""

    def __init__(self, session: "Session", sql: str):
        self.session, self.sql = session, sql
        self.rows, self.cols, self.error, self.rowcount = None, None, None, None
        self.thread = threading.Thread(target=self._run, daemon=True)
        self.thread.start()

    def _run(self):
        try:
            cur = self.session.conn.cursor()
            cur.execute(self.sql)
            if cur.description:
                self.cols = [d[0] for d in cur.description]
                self.rows = cur.fetchall()
            else:
                self.rowcount = cur.rowcount
        except psycopg2.Error as exc:
            self.error = exc

    def finish(self, timeout: float = 10.0):
        self.thread.join(timeout)
        self.session.report(self.sql, self.cols, self.rows, self.error, self.rowcount, after_wait=True)
        return self.rows


class Session:
    def __init__(self, name: str, dsn: dict):
        self.name = name
        self.conn = psycopg2.connect(**dsn)
        self.conn.autocommit = True          # BEGIN/COMMIT отправляем явно, как в DBeaver/psql
        cur = self.conn.cursor()
        cur.execute("SELECT pg_backend_pid()")
        self.pid = cur.fetchone()[0]

    def report(self, sql, cols, rows, error, rowcount=None, after_wait=False):
        prefix = f"[{self.name}]"
        if after_wait:
            print(f"{prefix} ... блокировка снята, команда завершилась:")
        if error is not None:
            msg = (error.diag.message_primary or str(error)).strip()
            print(f"    ERROR:  {msg}")
            print(f"    SQLSTATE: {error.pgcode}")
        elif cols:
            print("    " + fmt_table(cols, rows).replace("\n", "\n    "))
        elif rowcount is not None and rowcount >= 0 and sql.split()[0].upper() in ("INSERT", "UPDATE", "DELETE"):
            print(f"    (изменено строк: {rowcount})")
        print()

    def run(self, sql: str):
        print(f"[{self.name}] {sql}")
        cols = rows = error = rowcount = None
        try:
            cur = self.conn.cursor()
            cur.execute(sql)
            if cur.description:
                cols = [d[0] for d in cur.description]
                rows = cur.fetchall()
            else:
                rowcount = cur.rowcount
        except psycopg2.Error as exc:
            error = exc
        self.report(sql, cols, rows, error, rowcount)
        return rows

    def start(self, sql: str) -> Pending:
        print(f"[{self.name}] {sql}")
        print("    ... команда ожидает блокировку, сеанс не возвращает управление")
        print()
        return Pending(self, sql)

    def close(self):
        self.conn.close()


def wait_for_lock(monitor: Session, pid: int, timeout: float = 5.0) -> None:
    deadline = time.time() + timeout
    while time.time() < deadline:
        cur = monitor.conn.cursor()
        cur.execute("SELECT wait_event_type FROM pg_stat_activity WHERE pid = %s", (pid,))
        row = cur.fetchone()
        if row and row[0] == "Lock":
            return
        time.sleep(0.05)


def banner(title: str) -> None:
    print("=" * 78)
    print(title)
    print("=" * 78)
    print()


def step(text: str) -> None:
    print(f"--- {text}")
    print()


def reset(admin: Session) -> None:
    """Возвращает данные в исходное состояние перед каждым сценарием."""
    admin.conn.cursor().execute(
        f"UPDATE ship_position SET speed = {START_SPEED} WHERE id = {TARGET_ID}")
    admin.conn.cursor().execute(
        f"DELETE FROM ship_position WHERE voyage_id = 49 AND received_at = TIMESTAMPTZ '{PHANTOM_TS}'")


def read_speed() -> str:
    return f"SELECT id, speed FROM ship_position WHERE id = {TARGET_ID}"


# ----------------------------------------------------------------------------------------
# 1. Грязное чтение
# ----------------------------------------------------------------------------------------
def scenario_dirty(s1: Session, s2: Session, admin: Session) -> None:
    banner("1. ГРЯЗНОЕ ЧТЕНИЕ (dirty read)")
    reset(admin)
    step("S1 изменяет скорость, но не фиксирует транзакцию")
    s1.run("BEGIN")
    s1.run(f"UPDATE ship_position SET speed = 99.999 WHERE id = {TARGET_ID}")
    s1.run(read_speed())

    step("S2 пробует прочитать незафиксированное значение на каждом из четырёх уровней изоляции")
    for level in ("READ UNCOMMITTED", "READ COMMITTED", "REPEATABLE READ", "SERIALIZABLE"):
        s2.run(f"BEGIN ISOLATION LEVEL {level}")
        s2.run("SHOW transaction_isolation")
        s2.run(read_speed())
        s2.run("COMMIT")

    step("S1 откатывает изменение, S2 читает ещё раз")
    s1.run("ROLLBACK")
    s2.run(read_speed())


# ----------------------------------------------------------------------------------------
# 2. Неповторяемое чтение
# ----------------------------------------------------------------------------------------
def scenario_nonrepeatable(s1: Session, s2: Session, admin: Session) -> None:
    banner("2. НЕПОВТОРЯЕМОЕ ЧТЕНИЕ (non-repeatable read)")

    reset(admin)
    step("Проблема: уровень READ COMMITTED (по умолчанию)")
    s1.run("BEGIN ISOLATION LEVEL READ COMMITTED")
    s1.run(read_speed())
    s2.run("BEGIN")
    s2.run(f"UPDATE ship_position SET speed = 12.500 WHERE id = {TARGET_ID}")
    s2.run("COMMIT")
    s1.run(read_speed())
    s1.run("COMMIT")

    reset(admin)
    step("Решение: уровень REPEATABLE READ")
    s1.run("BEGIN ISOLATION LEVEL REPEATABLE READ")
    s1.run(read_speed())
    s2.run("BEGIN")
    s2.run(f"UPDATE ship_position SET speed = 12.500 WHERE id = {TARGET_ID}")
    s2.run("COMMIT")
    s1.run(read_speed())
    s1.run("COMMIT")
    s1.run(read_speed())


# ----------------------------------------------------------------------------------------
# 3. Фантомное чтение
# ----------------------------------------------------------------------------------------
def scenario_phantom(s1: Session, s2: Session, admin: Session) -> None:
    banner("3. ФАНТОМНОЕ ЧТЕНИЕ (phantom read)")
    count_sql = f"SELECT count(*) AS positions, round(avg(speed), 3) AS avg_speed FROM ship_position WHERE {WINDOW}"
    insert_sql = ("INSERT INTO ship_position (voyage_id, received_at, info_source_id, latitude, longitude, speed) "
                  f"VALUES (49, TIMESTAMPTZ '{PHANTOM_TS}', (SELECT min(id) FROM info_source), 70.977000, 73.560000, 30.000)")

    reset(admin)
    step("Проблема: уровень READ COMMITTED")
    s1.run("BEGIN ISOLATION LEVEL READ COMMITTED")
    s1.run(count_sql)
    s2.run("BEGIN")
    s2.run(insert_sql)
    s2.run("COMMIT")
    s1.run(count_sql)
    s1.run("COMMIT")

    reset(admin)
    step("Решение: уровень REPEATABLE READ")
    s1.run("BEGIN ISOLATION LEVEL REPEATABLE READ")
    s1.run(count_sql)
    s2.run("BEGIN")
    s2.run(insert_sql)
    s2.run("COMMIT")
    s1.run(count_sql)
    s1.run("COMMIT")
    s1.run(count_sql)

    reset(admin)
    step("Решение: уровень SERIALIZABLE")
    s1.run("BEGIN ISOLATION LEVEL SERIALIZABLE")
    s1.run(count_sql)
    s2.run("BEGIN")
    s2.run(insert_sql)
    s2.run("COMMIT")
    s1.run(count_sql)
    s1.run("COMMIT")
    reset(admin)


# ----------------------------------------------------------------------------------------
# 4. Потерянное обновление
# ----------------------------------------------------------------------------------------
def scenario_lost(s1: Session, s2: Session, admin: Session) -> None:
    banner("4. ПОТЕРЯННОЕ ОБНОВЛЕНИЕ (lost update)")
    print("Приложение читает скорость, прибавляет к ней поправку и записывает результат.")
    print("S1 должен прибавить 1.0, S2 -- 2.0. Правильный итог: 7.400 + 1.0 + 2.0 = 10.400.")
    print()

    reset(admin)
    step("Проблема: READ COMMITTED, обновление по прочитанному значению")
    s1.run("BEGIN")
    s1.run(read_speed())
    s2.run("BEGIN")
    s2.run(read_speed())
    s1.run(f"UPDATE ship_position SET speed = 8.400 WHERE id = {TARGET_ID}")
    s1.run("COMMIT")
    s2.run(f"UPDATE ship_position SET speed = 9.400 WHERE id = {TARGET_ID}")
    s2.run("COMMIT")
    admin.run(read_speed())

    reset(admin)
    step("Решение 1: REPEATABLE READ -- вторая транзакция получает ошибку сериализации")
    s1.run("BEGIN ISOLATION LEVEL REPEATABLE READ")
    s1.run(read_speed())
    s2.run("BEGIN ISOLATION LEVEL REPEATABLE READ")
    s2.run(read_speed())
    s1.run(f"UPDATE ship_position SET speed = 8.400 WHERE id = {TARGET_ID}")
    s1.run("COMMIT")
    s2.run(f"UPDATE ship_position SET speed = 9.400 WHERE id = {TARGET_ID}")
    s2.run("ROLLBACK")
    print("S2 повторяет транзакцию целиком (так и нужно обрабатывать ошибку 40001):")
    print()
    s2.run("BEGIN ISOLATION LEVEL REPEATABLE READ")
    s2.run(read_speed())
    s2.run(f"UPDATE ship_position SET speed = 10.400 WHERE id = {TARGET_ID}")
    s2.run("COMMIT")
    admin.run(read_speed())

    reset(admin)
    step("Решение 2: явная блокировка строки SELECT ... FOR UPDATE (READ COMMITTED)")
    for_update = f"SELECT id, speed FROM ship_position WHERE id = {TARGET_ID} FOR UPDATE"
    s1.run("BEGIN")
    s1.run(for_update)
    s2.run("BEGIN")
    pending = s2.start(for_update)
    wait_for_lock(admin, s2.pid)
    print("Состояние ожидания, наблюдаемое из третьего сеанса:")
    print()
    admin.run("SELECT pid, state, wait_event_type, wait_event FROM pg_stat_activity "
              "WHERE wait_event_type = 'Lock' AND datname = current_database()")
    admin.run("SELECT locktype, mode, granted FROM pg_locks WHERE NOT granted")
    s1.run(f"UPDATE ship_position SET speed = 8.400 WHERE id = {TARGET_ID}")
    s1.run("COMMIT")
    pending.finish()
    s2.run(f"UPDATE ship_position SET speed = 10.400 WHERE id = {TARGET_ID}")
    s2.run("COMMIT")
    admin.run(read_speed())

    reset(admin)
    step("Решение 3: атомарное обновление без чтения в приложении")
    s1.run("BEGIN")
    s1.run(f"UPDATE ship_position SET speed = speed + 1.0 WHERE id = {TARGET_ID}")
    s2.run("BEGIN")
    pending = s2.start(f"UPDATE ship_position SET speed = speed + 2.0 WHERE id = {TARGET_ID}")
    wait_for_lock(admin, s2.pid)
    s1.run("COMMIT")
    pending.finish()
    s2.run("COMMIT")
    admin.run(read_speed())
    reset(admin)


SCENARIOS = {
    "dirty": scenario_dirty,
    "nonrepeatable": scenario_nonrepeatable,
    "phantom": scenario_phantom,
    "lost": scenario_lost,
}


def parse_args(argv=None) -> argparse.Namespace:
    p = argparse.ArgumentParser(description="Демонстрация проблем изоляции транзакций (лабораторная №4).")
    p.add_argument("--host", default=os.environ.get("PGHOST", "localhost"))
    p.add_argument("--port", type=int, default=int(os.environ.get("PGPORT", 5432)))
    p.add_argument("--user", default=os.environ.get("PGUSER", "ships"))
    p.add_argument("--password", default=os.environ.get("PGPASSWORD", "my_super_secret"))
    p.add_argument("--dbname", default=os.environ.get("PGDATABASE", "ships"))
    p.add_argument("--only", choices=sorted(SCENARIOS), action="append",
                   help="выполнить только указанный сценарий (можно несколько раз)")
    return p.parse_args(argv)


def main(argv=None) -> int:
    args = parse_args(argv)
    dsn = dict(host=args.host, port=args.port, user=args.user, password=args.password,
               dbname=args.dbname, connect_timeout=5, client_encoding="UTF8")
    try:
        s1, s2, admin = Session("S1", dsn), Session("S2", dsn), Session("S3", dsn)
    except psycopg2.OperationalError as exc:
        print(f"Не удалось подключиться к БД: {str(exc).strip()}", file=sys.stderr)
        return 2

    try:
        rows = admin.conn.cursor()
        # наблюдатель не должен зависать навсегда, если сценарий оборвался с открытой транзакцией
        rows.execute("SET lock_timeout = '10s'")
        rows.execute(f"SELECT count(*) FROM ship_position WHERE id = {TARGET_ID}")
        if rows.fetchone()[0] != 1:
            print("В ship_position нет строки id=75: сначала загрузите данные (load_data.py).", file=sys.stderr)
            return 2
        print(f"Сеансы: S1 pid={s1.pid}, S2 pid={s2.pid}, S3 (наблюдатель) pid={admin.pid}")
        print()
        for name in (args.only or list(SCENARIOS)):
            SCENARIOS[name](s1, s2, admin)
    finally:
        # сначала снимаем возможные незавершённые транзакции S1 и S2, иначе их блокировки
        # не дадут вернуть данные в исходное состояние
        for s in (s1, s2):
            try:
                s.conn.cursor().execute("ROLLBACK")
            except psycopg2.Error:
                pass
        try:
            reset(admin)
        except psycopg2.Error as exc:
            print(f"Не удалось вернуть данные в исходное состояние: {exc}", file=sys.stderr)
        for s in (s1, s2, admin):
            s.close()
    return 0


if __name__ == "__main__":
    sys.exit(main())
