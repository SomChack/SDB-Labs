--
-- PostgreSQL database dump
--

\restrict AcaoWPaflKi7QOcmQVUlBFOLxuD1fqH6l3zBbFhxVYLAZUhwwPbROZ6y0BMEiDa

-- Dumped from database version 17.12 (Debian 17.12-1.pgdg13+1)
-- Dumped by pg_dump version 17.12 (Debian 17.12-1.pgdg13+1)

SET statement_timeout = 0;
SET lock_timeout = 0;
SET idle_in_transaction_session_timeout = 0;
SET transaction_timeout = 0;
SET client_encoding = 'UTF8';
SET standard_conforming_strings = on;
SELECT pg_catalog.set_config('search_path', '', false);
SET check_function_bodies = false;
SET xmloption = content;
SET client_min_messages = warning;
SET row_security = off;

SET default_tablespace = '';

SET default_table_access_method = heap;

--
-- Name: audit_log; Type: TABLE; Schema: public; Owner: ships
--

CREATE TABLE public.audit_log (
    id bigint NOT NULL,
    table_name text NOT NULL,
    operation text NOT NULL,
    record_pk text NOT NULL,
    changed_fields text[] NOT NULL,
    old_values jsonb,
    new_values jsonb,
    changed_by text DEFAULT SESSION_USER NOT NULL,
    changed_at timestamp with time zone DEFAULT clock_timestamp() NOT NULL,
    CONSTRAINT chk_audit_log_operation CHECK ((operation = ANY (ARRAY['INSERT'::text, 'UPDATE'::text, 'DELETE'::text])))
);


ALTER TABLE public.audit_log OWNER TO ships;

--
-- Name: audit_log_id_seq; Type: SEQUENCE; Schema: public; Owner: ships
--

ALTER TABLE public.audit_log ALTER COLUMN id ADD GENERATED ALWAYS AS IDENTITY (
    SEQUENCE NAME public.audit_log_id_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1
);


--
-- Data for Name: audit_log; Type: TABLE DATA; Schema: public; Owner: ships
--

INSERT INTO public.audit_log OVERRIDING SYSTEM VALUE VALUES (1, 'ship', 'UPDATE', '5418197', '{name}', '{"name": "Tor"}', '{"name": "Tor (audit test)"}', 'ships', '2026-12-07 11:47:12.904575+00');
INSERT INTO public.audit_log OVERRIDING SYSTEM VALUE VALUES (2, 'ship', 'UPDATE', '5418197', '{call_sign,name_lat}', '{"name_lat": "Tor", "call_sign": "UBWX"}', '{"name_lat": "Tor-AUDIT", "call_sign": "UBWX9"}', 'ships', '2026-12-07 11:48:07.616668+00');
INSERT INTO public.audit_log OVERRIDING SYSTEM VALUE VALUES (3, 'ship', 'UPDATE', '6920094', '{name}', '{"name": "Dudinka"}', '{"name": "Dudinka (editor)"}', 'ship_editor', '2026-12-07 11:50:10.279314+00');
INSERT INTO public.audit_log OVERRIDING SYSTEM VALUE VALUES (4, 'ship', 'INSERT', '1234567', '{call_sign,flag_country_id,imo,mmsi,name,name_lat,owner_country_id,ship_type_id}', NULL, '{"imo": 1234567, "mmsi": "273000001", "name": "Test ship", "name_lat": "Test ship", "call_sign": "TEST1", "ship_type_id": null, "flag_country_id": 6, "owner_country_id": null}', 'ships', '2026-12-07 11:52:36.401404+00');
INSERT INTO public.audit_log OVERRIDING SYSTEM VALUE VALUES (5, 'ship', 'DELETE', '1234567', '{call_sign,flag_country_id,imo,mmsi,name,name_lat,owner_country_id,ship_type_id}', '{"imo": 1234567, "mmsi": "273000001", "name": "Test ship", "name_lat": "Test ship", "call_sign": "TEST1", "ship_type_id": null, "flag_country_id": 6, "owner_country_id": null}', NULL, 'ships', '2026-12-07 11:52:39.248675+00');
INSERT INTO public.audit_log OVERRIDING SYSTEM VALUE VALUES (6, 'ship', 'UPDATE', '5418197', '{call_sign,name,name_lat}', '{"name": "Tor (audit test)", "name_lat": "Tor-AUDIT", "call_sign": "UBWX9"}', '{"name": "Tor", "name_lat": "Tor", "call_sign": "UBWX"}', 'ships', '2026-12-07 11:53:08.121751+00');
INSERT INTO public.audit_log OVERRIDING SYSTEM VALUE VALUES (7, 'ship', 'UPDATE', '6920094', '{name}', '{"name": "Dudinka (editor)"}', '{"name": "Dudinka"}', 'ship_editor', '2026-12-07 11:53:08.122395+00');


--
-- Name: audit_log_id_seq; Type: SEQUENCE SET; Schema: public; Owner: ships
--

SELECT pg_catalog.setval('public.audit_log_id_seq', 7, true);


--
-- Name: audit_log pk_audit_log; Type: CONSTRAINT; Schema: public; Owner: ships
--

ALTER TABLE ONLY public.audit_log
    ADD CONSTRAINT pk_audit_log PRIMARY KEY (id);


--
-- Name: audit_log trg_audit_log_no_change; Type: TRIGGER; Schema: public; Owner: ships
--

CREATE TRIGGER trg_audit_log_no_change BEFORE DELETE OR UPDATE ON public.audit_log FOR EACH ROW EXECUTE FUNCTION public.fn_audit_log_immutable();


--
-- Name: audit_log trg_audit_log_no_truncate; Type: TRIGGER; Schema: public; Owner: ships
--

CREATE TRIGGER trg_audit_log_no_truncate BEFORE TRUNCATE ON public.audit_log FOR EACH STATEMENT EXECUTE FUNCTION public.fn_audit_log_immutable();


--
-- PostgreSQL database dump complete
--

\unrestrict AcaoWPaflKi7QOcmQVUlBFOLxuD1fqH6l3zBbFhxVYLAZUhwwPbROZ6y0BMEiDa

