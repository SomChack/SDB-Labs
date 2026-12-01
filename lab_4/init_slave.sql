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
