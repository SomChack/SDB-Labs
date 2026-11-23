-- ============================================================================
-- Лабораторная работа №4. Схема БД-реплики (контейнер db-slave).
-- Создаётся автоматически при первом запуске контейнера (см. docker-compose.yml).
--
-- В реплике есть только те таблицы, которые копируются с мастера (db-master):
--   1. country, port            -- репликация триггерами и postgres_fdw (PUSH с мастера)
--   2. ship, ship_position      -- репликация пересылкой WAL (логическая: publication/subscription)
-- Остальные таблицы мастера (voyage, company, sea и т.д.) в реплику не копируются.
-- ============================================================================

-- ----------------------------------------------------------------------------
-- 1. Приёмники репликации через postgres_fdw
-- ----------------------------------------------------------------------------
-- Значение id приходит с мастера, поэтому здесь это обычный INTEGER, а не IDENTITY:
-- столбец GENERATED ALWAYS не принял бы явно переданное значение.
-- Ссылочная целостность port -> country сохранена: на мастере строки заносятся
-- в том же порядке (страна, затем порт), и в таком же порядке они попадают сюда.

CREATE TABLE country (
    id    INTEGER NOT NULL,
    code  VARCHAR(10) NOT NULL,
    CONSTRAINT pk_country PRIMARY KEY (id),
    CONSTRAINT uq_country_code UNIQUE (code),
    CONSTRAINT chk_country_code_format CHECK (code ~ '^[A-Z]{2,3}$')
);

CREATE TABLE port (
    id          INTEGER NOT NULL,
    name        VARCHAR(255) NOT NULL,
    country_id  INTEGER NOT NULL,
    CONSTRAINT pk_port PRIMARY KEY (id),
    CONSTRAINT uq_port_name_country UNIQUE (name, country_id),
    CONSTRAINT chk_port_name_clean CHECK (name <> '' AND name = btrim(name)),
    CONSTRAINT fk_port_country FOREIGN KEY (country_id)
        REFERENCES country (id) ON DELETE RESTRICT
);

-- ----------------------------------------------------------------------------
-- 2. Приёмники логической репликации (WAL, publisher/subscriber)
-- ----------------------------------------------------------------------------
-- Структура столбцов совпадает с мастером (имена и типы). Первичные ключи обязательны:
-- по ним подписчик находит строки для UPDATE и DELETE.
-- Внешних ключей нет намеренно: подписчик копирует таблицы независимо и параллельно,
-- порядок прихода строк между таблицами не гарантируется, а целостность уже проверена на мастере.

CREATE TABLE ship (
    imo               INTEGER NOT NULL,
    mmsi              VARCHAR(9),
    call_sign         VARCHAR(20),
    name              VARCHAR(255),
    name_lat          VARCHAR(255),
    flag_country_id   INTEGER,
    owner_country_id  INTEGER,
    ship_type_id      INTEGER,
    CONSTRAINT pk_ship PRIMARY KEY (imo)
);

CREATE TABLE ship_position (
    id              BIGINT NOT NULL,
    voyage_id       BIGINT NOT NULL,
    received_at     TIMESTAMPTZ NOT NULL,
    info_source_id  INTEGER NOT NULL,
    latitude        NUMERIC(9, 6) NOT NULL,
    longitude       NUMERIC(9, 6) NOT NULL,
    speed           NUMERIC(8, 3),
    course          NUMERIC(6, 2),
    rot             NUMERIC(8, 3),
    heading         SMALLINT,
    nav_status_id   INTEGER,
    sea_id          INTEGER,
    CONSTRAINT pk_ship_position PRIMARY KEY (id),
    CONSTRAINT uq_ship_position_voyage_time UNIQUE (voyage_id, received_at)
);
