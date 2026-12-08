# Лабораторная работа №5: запуск

Аудит через триггеры, аудит через pgaudit, Row Level Security, SQL-инъекции.
Все файлы лежат в одной папке: схема, данные и скрипты загрузки взяты из лабораторной работы №4
(папки `../lab_*` не нужны).

## Что в папке

| Файл | Назначение |
|------|------------|
| `Dockerfile` | образ `postgres:17` с пакетом `postgresql-17-pgaudit` |
| `docker-compose.yml` | один контейнер `db` (порт 5432), монтирует `postgres.conf` и `init.sql` |
| `postgres.conf` | конфигурация: `shared_preload_libraries = 'pgaudit'`, `pgaudit.log = 'all'`, журнал подключений, журнал в файл |
| `init.sql` | схема БД из лабораторной работы №3/№4 |
| `load_data.py`, `requirements.txt` | загрузка данных (в сеансе загрузки pgaudit отключается) |
| `port_data.csv`, `ship_data.csv`, `sea_zones.json` | данные для загрузки |
| `01_audit_triggers.sql` | аудит триггерами для таблицы `ship` |
| `02_pgaudit.sql` | расширение и проверка pgaudit |
| `login_demo.py` | успешные и неудачные входы для журнала подключений |
| `03_rls.sql` | три пользователя и политики RLS для `ship` |
| `04_sql_injection.sql` | уязвимая процедура, атаки и защита |

## Запуск

```bash
docker compose up -d --build        # сборка образа с pgaudit, создание схемы из init.sql
pip install -r requirements.txt
python load_data.py                 # загрузка данных
```

Подключение: `localhost:5432`, БД `ships`, пользователь `ships`, пароль `my_super_secret`.
Схема создаётся только при первом запуске, когда папка `data` пуста. Чтобы начать заново:
`docker compose down`, удалить папку `data`, запустить снова.

## Порядок выполнения

Скрипты выполняются строго по номерам, под пользователем `ships`, в одном окне SQL-редактора DBeaver
(Alt+X, режим автокоммита). Часть команд завершается ошибкой намеренно (запрет доступа, нарушение политики RLS,
защита журнала): в DBeaver в этот момент выбирайте «Пропустить» (Skip).

1. `01_audit_triggers.sql`, затем дамп журнала:
   `docker compose exec -T db pg_dump -U ships -d ships -t audit_log --inserts > audit_dump.sql`
2. `02_pgaudit.sql`, затем `python login_demo.py`, затем выгрузка журнала:
   `docker compose exec db grep -E "AUDIT:|connection authorized|disconnection:|authentication failed" /var/lib/postgresql/data/log/postgresql.log > pgaudit.log`
3. `03_rls.sql`
4. `04_sql_injection.sql`; после него ещё раз выгрузите `pgaudit.log` (в нём будут команды `DROP TABLE`, выполненные внутри процедуры).

Файл журнала на хосте принадлежит пользователю контейнера и читается не всегда, поэтому журнал берём командой `docker compose exec ... grep`, а не копированием из `data/log`.

## Заметки

* Сам pgaudit журналирует SQL-инструкции. Вход и выход пользователей пишут параметры `log_connections` и `log_disconnections`;
  записи попадают в тот же файл журнала.
* Текст команды попадает в журнал как есть: команда `CREATE ROLE ... PASSWORD` оставит пароль в `pgaudit.log`. Журнал нужно защищать.
* Если `load_data.py` падает с `UnicodeEncodeError`, задайте `PGCLIENTENCODING=UTF8`.
* Скрипты написаны без запуска в этой среде (там нет Docker и PostgreSQL): прогоните их и сверьте результаты со скриншотами отчёта.
