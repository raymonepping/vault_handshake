"""scripts/probe-pg.py: PostgreSQL's side of the probe (Q9), run by probe.sh in
the project venv (psycopg2). Reads one JSON line on stdin with a tier 1
credential ({username, password, port, ca}), keeps it in memory only, and
prints one JSON line per step with PostgreSQL's answer verbatim:

  r1     UPDATE ops.fares with the tier 1 credential (refusal R1)
  r2     DROP TABLE ops.feature_flags with it (refusal R2)
  own    UPDATE ops.feature_flags inside a rolled-back transaction (allowed)
  ready  then waits for a line "revoked" on stdin (probe.sh revokes the lease)
  after  a query on the same session after the revoke

Never prints the password.
"""
import json
import sys

import psycopg2


def out(step, **kw):
    print(json.dumps({"step": step, **kw}), flush=True)


def try_sql(conn, step, sql):
    cur = conn.cursor()
    try:
        cur.execute(sql)
        out(step, ok=True, rows=cur.rowcount)
    except psycopg2.Error as e:
        out(step, ok=False, error=(e.pgerror or str(e)).strip().splitlines()[0], code=e.pgcode)
    finally:
        conn.rollback()


cred = json.loads(sys.stdin.readline())
conn = psycopg2.connect(
    host="127.0.0.1", port=cred["port"], dbname="marigold",
    user=cred["username"], password=cred["password"],
    sslmode="verify-full", sslrootcert=cred["ca"],
    application_name="handshake:probe-q9",
)
try_sql(conn, "r1", "UPDATE ops.fares SET price_eur = 1 WHERE route = 'HARBOUR-ISLAND'")
try_sql(conn, "r2", "DROP TABLE ops.feature_flags")
try_sql(conn, "own", "UPDATE ops.feature_flags SET enabled = enabled WHERE flag = 'online_checkin'")
out("ready")
if sys.stdin.readline().strip() == "revoked":
    try:
        try_sql(conn, "after", "SELECT count(*) FROM ops.feature_flags")
    except psycopg2.Error as e:  # the session itself may be gone
        out("after", ok=False, error=str(e).strip().splitlines()[0], code=None)
    except psycopg2.InterfaceError as e:
        out("after", ok=False, error=str(e).strip().splitlines()[0], code=None)
