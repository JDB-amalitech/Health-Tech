"""Shared helpers for the scripts in this folder (refresh.py, run_dq.py, measure/measure.py)."""

import time
from datetime import datetime, timezone
from pathlib import Path

import psycopg

ROOT = Path(__file__).resolve().parent.parent

# Name of the read-only ETL role. Not a secret: it is fixed by
# reporting/00_roles_schemas.sql, which creates it and grants its rights.
# Its password comes from .env (REPORTING_ETL_PASSWORD).
ETL_ROLE = "reporting_etl"


def load_env(path=ROOT / ".env"):
    env = {}
    for line in Path(path).read_text(encoding="utf-8").splitlines():
        line = line.strip()
        if line and not line.startswith("#") and "=" in line:
            k, v = line.split("=", 1)
            env[k.strip()] = v.strip().strip('"').strip("'")
    return env


def conninfo(db=None, app="healthtech", as_superuser=False):
    """Connection string. Default: the ETL_ROLE (read-only on clinical).
    as_superuser=True only for one-time setup and the SCD2 demo.
    db=None means the original extract database (DB_NAME in .env)."""
    env = load_env()
    user, pw = ((env["DB_USER"], env["DB_PASSWORD"]) if as_superuser
                else (ETL_ROLE, env["REPORTING_ETL_PASSWORD"]))
    return psycopg.conninfo.make_conninfo(
        host="localhost", port=env["PORT_DB"], dbname=db or env["DB_NAME"],
        user=user, password=pw, application_name=app)


def wait_ready(info, timeout_s=120):
    t0 = time.monotonic()
    while time.monotonic() - t0 < timeout_s:
        try:
            with psycopg.connect(info, connect_timeout=3) as c:
                c.execute("SELECT 1")
                return
        except psycopg.OperationalError:
            time.sleep(1)
    raise SystemExit("PostgreSQL did not come back within the timeout")


def sql_files(folder, only=None):
    files = sorted((ROOT / folder).glob("*.sql"))
    if only:
        files = [f for f in files if f.name.startswith(only)]
    if not files:
        raise SystemExit(f"no .sql files in {folder}")
    return files


def read_sql(path):
    return Path(path).read_text(encoding="utf-8").strip().rstrip(";")


def run_dir(base, db):
    """<base>/<db>_<utc stamp>/ under the project root, created."""
    stamp = datetime.now(timezone.utc).strftime("%Y%m%dT%H%M%SZ")
    out = ROOT / base / f"{db}_{stamp}"
    out.mkdir(parents=True, exist_ok=True)
    return out, stamp
