# Лабораторная работа №4: запуск скриптов

Изоляция транзакций и блокировки (4 проблемы параллелизма), репликация через триггеры и `postgres_fdw`,
репликация пересылкой WAL (publication/subscription). Отчёт: `Отчёт Лабораторная №4.docx`.

## Что в папке

| Файл | Назначение |
|------|------------|
| `docker-compose.yml` | два контейнера: `db-master` (порт 5432, `wal_level=logical`) и `db-slave` (порт 5433) |
| `init.sql` | схема мастера (из лабораторной работы №3) |
| `init_slave.sql` | схема реплики: `country`, `port`, `ship`, `ship_position` |
| `load_data.py`, `requirements.txt` | загрузка данных из `lab_2/module_2` в мастер (тот же скрипт, что в лабораторной №3) |
| `01_isolation_dirty_read.sql` | грязное чтение |
| `02_isolation_non_repeatable_read.sql` | неповторяемое чтение |
| `03_isolation_phantom_read.sql` | фантомное чтение |
| `04_isolation_lost_update.sql` | потерянное обновление |
| `isolation_demo.py` | те же четыре сценария, выполняемые автоматически двумя сеансами |
| `05_replication_fdw.sql` | репликация `country` и `port` триггерами и `postgres_fdw` (PUSH), выполняется на мастере |
| `06_wal_publication.sql` | публикация, выполняется на мастере |
| `07_wal_subscription.sql` | подписка, выполняется на реплике |
| `08_wal_checks.sql` | проверка и мониторинг логической репликации |

## Запуск

```bash
docker compose up -d                      # создаются мастер и реплика, схемы создаются из init.sql и init_slave.sql
pip install -r requirements.txt
python load_data.py                       # данные из lab_2/module_2 попадают в мастер
```

Подключения (логин `ships`, пароль `my_super_secret`, БД `ships`):

* мастер: `localhost:5432`
* реплика: `localhost:5433`

Схемы создаются только при первом запуске контейнера, когда папки `data-master` и `data-slave` пусты.
Чтобы начать с чистого листа: `docker compose down`, удалить папки `data-master` и `data-slave`, запустить снова.

## Порядок выполнения

1. **Изоляция транзакций.** Откройте в DBeaver два (для файла 04 -- три) окна SQL-редактора с отдельными
   подключениями к мастеру и выполняйте шаги из файлов `01`–`04` строго по номерам, переключаясь между окнами.
   Те же сценарии выполняет `python isolation_demo.py` (выбрать один: `--only dirty|nonrepeatable|phantom|lost`).
2. **Триггеры и postgres_fdw.** Файл `05_replication_fdw.sql` выполняется на мастере целиком. Проверки на реплике
   (подключение к порту 5433) помечены в файле комментариями.
3. **WAL.** `06_wal_publication.sql` на мастере, затем `07_wal_subscription.sql` на реплике
   (режим автокоммита, команда `CREATE SUBSCRIPTION` не выполняется внутри транзакции),
   затем блоки `08_wal_checks.sql` на мастере и на реплике.

Внутри сети docker compose контейнеры видят друг друга по именам `db-master` и `db-slave` и порту 5432;
эти адреса используются в `CREATE SERVER` и `CREATE SUBSCRIPTION`. Порт 5433 нужен только для подключения с хоста.

## Заметки

* Для репликации триггерами нужен `postgres_fdw` -- он входит в стандартный образ `postgres:17`.
* Если `load_data.py` падает с `UnicodeEncodeError` (клиентская кодировка ASCII), задайте `PGCLIENTENCODING=UTF8`.
* Грязное чтение в PostgreSQL невоспроизводимо (подробности в отчёте): сценарий показывает именно это.
