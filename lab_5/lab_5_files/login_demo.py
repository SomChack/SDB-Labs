#!/usr/bin/env python3
import os

import psycopg2

HOST = os.environ.get("PGHOST", "localhost")
PORT = int(os.environ.get("PGPORT", 5432))
DB = os.environ.get("PGDATABASE", "ships")

ATTEMPTS = [
    ("ships", "my_super_secret"),       # успешный вход
    ("ship_editor", "editor_pass"),     # успешный вход
    ("ships", "wrong_password"),        # неверный пароль
    ("hacker", "123456"),               # несуществующий пользователь
]

for user, password in ATTEMPTS:
    try:
        conn = psycopg2.connect(host=HOST, port=PORT, dbname=DB, user=user,
                                password=password, connect_timeout=5,
                                application_name="login_demo")
        with conn.cursor() as cur:
            cur.execute("SELECT current_user, now()")
            print(f"OK    {user:12} -> {cur.fetchone()}")
        conn.close()
    except psycopg2.OperationalError as exc:
        print(f"FAIL  {user:12} -> {str(exc).strip().splitlines()[-1]}")
