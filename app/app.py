"""TechStore - a small Flask app that actually uses the database.

Every page load increments a counter stored in MySQL, so the number on the page
is coming from the database, not from the instance that served the request.
Reload the page and the number goes up even though the load balancer sends you
to a different instance in a different Availability Zone.

Environment: DB_HOST, DB_PORT, DB_NAME, DB_USER, DB_PASSWORD, plus INSTANCE_ID
and AVAILABILITY_ZONE which the instance passes in at container start.
"""

import os
import socket
import time

import pymysql
from flask import Flask, jsonify, render_template

app = Flask(__name__)

DB_CONFIG = {
    "host": os.environ.get("DB_HOST", ""),
    "port": int(os.environ.get("DB_PORT", "3306")),
    "user": os.environ.get("DB_USER", ""),
    "password": os.environ.get("DB_PASSWORD", ""),
    "database": os.environ.get("DB_NAME", "techstore"),
    "connect_timeout": 3,
    "read_timeout": 5,
    "autocommit": True,
    "charset": "utf8mb4",
}

INSTANCE_ID = os.environ.get("INSTANCE_ID", "unknown")
AVAILABILITY_ZONE = os.environ.get("AVAILABILITY_ZONE", "unknown")


def connect():
    return pymysql.connect(**DB_CONFIG)


def ensure_schema(attempts=10, delay=3):
    """Create the counter table if it is not there yet.

    RDS can take a few seconds longer than the instance to accept connections,
    so this retries instead of crashing the container on the first try.
    """
    last_error = None
    for _ in range(attempts):
        try:
            with connect() as connection, connection.cursor() as cursor:
                cursor.execute(
                    """
                    CREATE TABLE IF NOT EXISTS visits (
                        id TINYINT UNSIGNED NOT NULL PRIMARY KEY,
                        hits BIGINT UNSIGNED NOT NULL DEFAULT 0,
                        updated_at TIMESTAMP NOT NULL
                            DEFAULT CURRENT_TIMESTAMP ON UPDATE CURRENT_TIMESTAMP
                    ) ENGINE=InnoDB
                    """
                )
                cursor.execute(
                    "INSERT INTO visits (id, hits) VALUES (1, 0) "
                    "ON DUPLICATE KEY UPDATE id = id"
                )
            return True
        except Exception as error:  # noqa: BLE001 - retried, then surfaced on the page
            last_error = error
            time.sleep(delay)
    app.logger.warning("database not ready: %s", last_error)
    return False


def increment_and_read():
    with connect() as connection, connection.cursor() as cursor:
        cursor.execute(
            "INSERT INTO visits (id, hits) VALUES (1, 1) "
            "ON DUPLICATE KEY UPDATE hits = hits + 1"
        )
        cursor.execute("SELECT hits FROM visits WHERE id = 1")
        row = cursor.fetchone()
        return int(row[0]) if row else 0


def read_counter():
    with connect() as connection, connection.cursor() as cursor:
        cursor.execute("SELECT hits FROM visits WHERE id = 1")
        row = cursor.fetchone()
        return int(row[0]) if row else 0


@app.get("/health")
def health():
    """Liveness only, no database call. This is what the target group polls."""
    return jsonify(status="ok"), 200


@app.get("/")
def index():
    try:
        hits = increment_and_read()
        database_error = None
    except Exception as error:  # noqa: BLE001 - shown on the page on purpose
        hits = None
        database_error = str(error)

    return render_template(
        "index.html",
        hits=hits,
        database_error=database_error,
        hostname=socket.gethostname(),
        instance_id=INSTANCE_ID,
        availability_zone=AVAILABILITY_ZONE,
        db_host=DB_CONFIG["host"] or "not configured",
        db_name=DB_CONFIG["database"],
    )


@app.get("/api/visits")
def api_visits():
    """Same number as the page, as JSON, for scripts and for the failover test."""
    try:
        hits = increment_and_read()
    except Exception as error:  # noqa: BLE001
        return jsonify(ok=False, error=str(error), instance_id=INSTANCE_ID), 503
    return jsonify(
        ok=True,
        hits=hits,
        instance_id=INSTANCE_ID,
        availability_zone=AVAILABILITY_ZONE,
        hostname=socket.gethostname(),
    )


@app.get("/db-check")
def db_check():
    try:
        hits = read_counter()
    except Exception as error:  # noqa: BLE001
        return jsonify(ok=False, db_host=DB_CONFIG["host"], error=str(error)), 503
    return jsonify(ok=True, db_host=DB_CONFIG["host"], hits=hits)


# Create the table when the process starts. Both gunicorn workers run this;
# CREATE TABLE IF NOT EXISTS and the idempotent insert make that safe. Skipped
# when there is no database configured, so the image can be smoke tested on its
# own without waiting on connection retries.
if DB_CONFIG["host"]:
    ensure_schema()

if __name__ == "__main__":
    app.run(host="0.0.0.0", port=int(os.environ.get("PORT", "8080")))
