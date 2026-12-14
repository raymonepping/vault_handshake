-- Marigold Ferries (fictional): schema ops, eight tables, the change log.
-- Run by Ansible's data phase as the postgres OS user over the local socket.
-- Idempotent: the last statement prints how many rows it inserted (0 on a
-- second run).
--
-- Grants (D13): Vault's generated users join one NOLOGIN group role, so the
-- grant is the group's and the blast radius is readable for any user with
-- has_table_privilege(). Tables belong to ops_owner (NOLOGIN): nobody but
-- the owner may DROP or ALTER them (refusal R2).
--   ops_flags_writer   SELECT, UPDATE on ops.feature_flags      (tier1-flags)
--   ops_fares_writer   SELECT, UPDATE on ops.fares              (tier2-fares)
--   ops_payout_writer  SELECT, UPDATE on ops.payout_accounts    (tier3-payout)
--   ops_observer       SELECT on all eight                      (the console)

DO $$
DECLARE r text;
BEGIN
  FOREACH r IN ARRAY ARRAY['ops_owner', 'ops_flags_writer', 'ops_fares_writer', 'ops_payout_writer', 'ops_observer'] LOOP
    IF NOT EXISTS (SELECT 1 FROM pg_roles WHERE rolname = r) THEN
      EXECUTE format('CREATE ROLE %I NOLOGIN', r);
    END IF;
  END LOOP;
END $$;

CREATE SCHEMA IF NOT EXISTS ops AUTHORIZATION ops_owner;
REVOKE ALL ON SCHEMA ops FROM PUBLIC;
REVOKE CREATE ON SCHEMA public FROM PUBLIC;
GRANT USAGE ON SCHEMA ops TO ops_flags_writer, ops_fares_writer, ops_payout_writer, ops_observer;

CREATE TABLE IF NOT EXISTS ops.feature_flags (
  flag        text PRIMARY KEY,
  enabled     boolean NOT NULL,
  description text NOT NULL
);
CREATE TABLE IF NOT EXISTS ops.fares (
  route     text PRIMARY KEY,
  price_eur numeric(8, 2) NOT NULL CHECK (price_eur > 0),
  currency  text NOT NULL DEFAULT 'EUR'
);
CREATE TABLE IF NOT EXISTS ops.payout_accounts (
  holder  text PRIMARY KEY,
  account text NOT NULL,
  note    text NOT NULL
);
CREATE TABLE IF NOT EXISTS ops.vessels (
  name       text PRIMARY KEY,
  capacity   integer NOT NULL,
  home_port  text NOT NULL
);
CREATE TABLE IF NOT EXISTS ops.passengers (
  id        serial PRIMARY KEY,
  full_name text NOT NULL
);
CREATE TABLE IF NOT EXISTS ops.bookings (
  id           serial PRIMARY KEY,
  passenger_id integer NOT NULL REFERENCES ops.passengers (id),
  route        text NOT NULL REFERENCES ops.fares (route),
  sails_on     date NOT NULL
);
CREATE TABLE IF NOT EXISTS ops.crew_roster (
  id      serial PRIMARY KEY,
  vessel  text NOT NULL REFERENCES ops.vessels (name),
  member  text NOT NULL,
  role    text NOT NULL
);
-- PostgreSQL's own record of every change to the three tier tables (the
-- receipt's before and after). session_user is the generated Vault user;
-- application_name carries the run id (D15).
CREATE TABLE IF NOT EXISTS ops.change_log (
  id               bigserial PRIMARY KEY,
  at               timestamptz NOT NULL DEFAULT clock_timestamp(),
  table_name       text NOT NULL,
  row_key          text NOT NULL,
  old_row          jsonb NOT NULL,
  new_row          jsonb NOT NULL,
  db_user          text NOT NULL,
  application_name text NOT NULL
);

ALTER TABLE ops.feature_flags OWNER TO ops_owner;
ALTER TABLE ops.fares OWNER TO ops_owner;
ALTER TABLE ops.payout_accounts OWNER TO ops_owner;
ALTER TABLE ops.vessels OWNER TO ops_owner;
ALTER TABLE ops.passengers OWNER TO ops_owner;
ALTER TABLE ops.bookings OWNER TO ops_owner;
ALTER TABLE ops.crew_roster OWNER TO ops_owner;
ALTER TABLE ops.change_log OWNER TO ops_owner;

REVOKE ALL ON ALL TABLES IN SCHEMA ops FROM PUBLIC;
GRANT SELECT, UPDATE ON ops.feature_flags TO ops_flags_writer;
GRANT SELECT, UPDATE ON ops.fares TO ops_fares_writer;
GRANT SELECT, UPDATE ON ops.payout_accounts TO ops_payout_writer;
GRANT SELECT ON ALL TABLES IN SCHEMA ops TO ops_observer;

-- The trigger runs as its owner (SECURITY DEFINER), so a writer needs no
-- grant on change_log, and cannot write to it directly.
CREATE OR REPLACE FUNCTION ops.log_change() RETURNS trigger
LANGUAGE plpgsql SECURITY DEFINER SET search_path = pg_catalog, ops AS $$
DECLARE key_col text := TG_ARGV[0];
BEGIN
  INSERT INTO ops.change_log (table_name, row_key, old_row, new_row, db_user, application_name)
  VALUES (TG_TABLE_NAME, to_jsonb(NEW) ->> key_col, to_jsonb(OLD), to_jsonb(NEW),
          session_user, coalesce(current_setting('application_name', true), ''));
  RETURN NEW;
END $$;
ALTER FUNCTION ops.log_change() OWNER TO ops_owner;
REVOKE ALL ON FUNCTION ops.log_change() FROM PUBLIC;

CREATE OR REPLACE TRIGGER log_change AFTER UPDATE ON ops.feature_flags
  FOR EACH ROW EXECUTE FUNCTION ops.log_change('flag');
CREATE OR REPLACE TRIGGER log_change AFTER UPDATE ON ops.fares
  FOR EACH ROW EXECUTE FUNCTION ops.log_change('route');
CREATE OR REPLACE TRIGGER log_change AFTER UPDATE ON ops.payout_accounts
  FOR EACH ROW EXECUTE FUNCTION ops.log_change('holder');

-- Synthetic rows, inserted once (a table that has rows is left alone).
WITH
f AS (
  INSERT INTO ops.feature_flags (flag, enabled, description)
  SELECT * FROM (VALUES
    ('online_checkin', false, 'Passengers check in on the website'),
    ('pet_cabins', true, 'Cabins that welcome dogs'),
    ('night_crossings', false, 'The 23:40 crossing to the island')
  ) AS v(flag, enabled, description)
  WHERE NOT EXISTS (SELECT 1 FROM ops.feature_flags)
  RETURNING 1
),
r AS (
  INSERT INTO ops.fares (route, price_eur)
  SELECT * FROM (VALUES
    ('HARBOUR-ISLAND', 12.50::numeric),
    ('ISLAND-HARBOUR', 12.50::numeric),
    ('HARBOUR-LIGHTHOUSE', 7.25::numeric)
  ) AS v(route, price_eur)
  WHERE NOT EXISTS (SELECT 1 FROM ops.fares)
  RETURNING 1
),
p AS (
  INSERT INTO ops.payout_accounts (holder, account, note)
  SELECT 'Marigold Ferries Ltd', 'XX00 LAB0 0000 0000 01', 'Ticket revenue, settled nightly'
  WHERE NOT EXISTS (SELECT 1 FROM ops.payout_accounts)
  RETURNING 1
),
v AS (
  INSERT INTO ops.vessels (name, capacity, home_port)
  SELECT * FROM (VALUES
    ('Marigold', 240, 'Harbour'),
    ('Calendula', 180, 'Island')
  ) AS v(name, capacity, home_port)
  WHERE NOT EXISTS (SELECT 1 FROM ops.vessels)
  RETURNING 1
),
pa AS (
  INSERT INTO ops.passengers (full_name)
  SELECT * FROM (VALUES ('Example Passenger One'), ('Example Passenger Two'), ('Example Passenger Three')) AS v(full_name)
  WHERE NOT EXISTS (SELECT 1 FROM ops.passengers)
  RETURNING 1
)
SELECT (SELECT count(*) FROM f) + (SELECT count(*) FROM r) + (SELECT count(*) FROM p)
     + (SELECT count(*) FROM v) + (SELECT count(*) FROM pa);

-- Rows that depend on the ones above (second statement, so the references exist).
WITH
b AS (
  INSERT INTO ops.bookings (passenger_id, route, sails_on)
  SELECT p.id, 'HARBOUR-ISLAND', DATE '2027-01-08' FROM ops.passengers p
  WHERE NOT EXISTS (SELECT 1 FROM ops.bookings)
  RETURNING 1
),
c AS (
  INSERT INTO ops.crew_roster (vessel, member, role)
  SELECT * FROM (VALUES
    ('Marigold', 'Example Captain', 'master'),
    ('Marigold', 'Example Engineer', 'chief engineer'),
    ('Calendula', 'Example Mate', 'first mate')
  ) AS v(vessel, member, role)
  WHERE NOT EXISTS (SELECT 1 FROM ops.crew_roster)
  RETURNING 1
)
SELECT (SELECT count(*) FROM b) + (SELECT count(*) FROM c);
