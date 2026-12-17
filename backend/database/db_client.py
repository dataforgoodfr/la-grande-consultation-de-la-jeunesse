"""Read-only DuckDB access for the FastAPI backend.

Encrypted databases are opened with DuckDB's native
``ATTACH ... (ENCRYPTION_KEY ..., READ_ONLY)`` pattern, which is the only
working read-only path for encrypted files in DuckDB 2.x. Plaintext opening is
kept for local development and tests only. Connections are read-only, so
multiple connections may coexist; ``get_connection()`` returns a fresh one for
per-request use.
"""

from __future__ import annotations

from pathlib import Path
from typing import Any

import duckdb

from config import settings


def _escape_sql_literal(value: str) -> str:
    return value.replace("'", "''")


def _resolve_path(db_path: str | Path | None) -> Path:
    path = Path(db_path) if db_path is not None else Path(settings.db_path)
    return path


def _resolve_key(encryption_key: str | None) -> str | None:
    if encryption_key is not None and encryption_key != "":
        return encryption_key
    return settings.db_encryption_key or None


def connect_read_only(
    db_path: str | Path | None = None,
    encryption_key: str | None = None,
) -> duckdb.DuckDBPyConnection:
    """Open the DuckDB database read-only, encrypted when a key is set."""
    path = _resolve_path(db_path)
    key = _resolve_key(encryption_key)

    if not path.exists():
        raise FileNotFoundError(f"Database file not found: {path}")

    if key is not None:
        escaped_path = _escape_sql_literal(str(path))
        escaped_key = _escape_sql_literal(key)
        conn = duckdb.connect()
        try:
            conn.execute(
                f"ATTACH '{escaped_path}' AS app "
                f"(ENCRYPTION_KEY '{escaped_key}', READ_ONLY)"
            )
            conn.execute("USE app")
        except Exception:
            conn.close()
            raise
        return conn

    try:
        return duckdb.connect(str(path), read_only=True)
    except duckdb.Error as exc:
        if "encrypted" in str(exc).lower():
            raise RuntimeError(
                "The database is encrypted; set DB_ENCRYPTION_KEY to open it."
            ) from exc
        raise


def get_connection() -> duckdb.DuckDBPyConnection:
    """Return a fresh read-only connection (safe per request)."""
    return connect_read_only()


def __getattr__(name: str) -> Any:
    # Backwards-compatible lazy ``conn`` attribute without opening the
    # database at import time (important for tests and build tooling).
    if name == "conn":
        return get_connection()
    raise AttributeError(f"module {__name__!r} has no attribute {name!r}")
