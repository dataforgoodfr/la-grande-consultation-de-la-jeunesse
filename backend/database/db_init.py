"""Build the self-contained DuckDB database from ``db.sql``.

The script is intentionally standalone (standard library + duckdb only) so it
can run inside the Docker ``database-builder`` stage without copying the
application config. Paths default to files next to this script; the CLI
overrides environment variables, which override the defaults.

Encryption at rest is enabled through ``ATTACH ... (ENCRYPTION_KEY ...)``.
The key is optional: when no key is provided the builder creates a plaintext
database. Teams are responsible for supplying the key in encrypted builds and
deployments; the builder warns when it falls back to plaintext.
"""

from __future__ import annotations

import argparse
import os
import sys
from pathlib import Path
from typing import Any

import duckdb

DATABASE_DIR = Path(__file__).resolve().parent
BACKEND_DIR = DATABASE_DIR.parent
DEFAULT_SQL_PATH = DATABASE_DIR / "db.sql"
DEFAULT_DB_PATH = DATABASE_DIR / "db.duckdb"


def _resolve_env_path(env_name: str, default: Path) -> Path:
    raw = os.environ.get(env_name)
    if not raw:
        return default
    path = Path(raw).expanduser()
    if not path.is_absolute():
        path = BACKEND_DIR / path
    return path


def _resolve_cli_path(raw: str) -> Path:
    path = Path(raw).expanduser()
    if not path.is_absolute():
        path = Path.cwd() / path
    return path


def _escape_sql_literal(value: str) -> str:
    return value.replace("'", "''")


def _read_key_file(path: Path) -> str:
    if not path.exists():
        raise FileNotFoundError(f"Encryption key file not found: {path}")
    key = path.read_text(encoding="utf-8").strip()
    if not key:
        raise ValueError(f"Encryption key file is empty: {path}")
    return key


def _resolve_encryption_key(
    encryption_key: str | None,
    encryption_key_file: str | Path | None,
) -> str | None:
    if encryption_key and encryption_key_file:
        raise ValueError(
            "Provide either --encryption-key or --encryption-key-file, not both."
        )
    if encryption_key_file is not None:
        return _read_key_file(Path(encryption_key_file).expanduser())
    if encryption_key:
        return encryption_key
    env_key = os.environ.get("DB_ENCRYPTION_KEY")
    if env_key:
        return env_key
    return None


def _query_summary(conn: duckdb.DuckDBPyConnection) -> dict[str, int]:
    row = conn.execute(
        """
        SELECT
            (SELECT COUNT(*) FROM question) AS questions,
            (SELECT COUNT(*) FROM question_option) AS options,
            (SELECT COUNT(*) FROM dim_age_bracket)
              + (SELECT COUNT(*) FROM dim_department)
              + (SELECT COUNT(*) FROM dim_education_level)
              + (SELECT COUNT(*) FROM dim_gender)
              + (SELECT COUNT(*) FROM dim_study_domain)
              + (SELECT COUNT(*) FROM dim_housing)
              + (SELECT COUNT(*) FROM dim_income_bracket) AS dimensions,
            (SELECT COUNT(*) FROM respondent) AS respondents,
            (SELECT COUNT(*) FROM fact_answer_choice)
              + (SELECT COUNT(*) FROM fact_answer_matrix)
              + (SELECT COUNT(*) FROM fact_answer_number)
              + (SELECT COUNT(*) FROM fact_answer_boolean)
              + (SELECT COUNT(*) FROM fact_answer_text) AS answers
        """
    ).fetchone()
    assert row is not None
    return {
        "questions": int(row[0]),
        "options": int(row[1]),
        "dimensions": int(row[2]),
        "respondents": int(row[3]),
        "answers": int(row[4]),
    }


def init_database(
    sql_path: str | Path | None = None,
    output_path: str | Path | None = None,
    *,
    encryption_key: str | None = None,
    encryption_key_file: str | Path | None = None,
    allow_plaintext: bool = False,
    overwrite: bool = True,
    threads: int | None = None,
) -> dict[str, Any]:
    """Atomically build a fresh DuckDB database from the SQL script.

    Returns a summary dictionary. Raises on any error while preserving any
    existing target database file.
    """
    resolved_sql = (
        _resolve_cli_path(str(sql_path))
        if sql_path is not None
        else _resolve_env_path("DB_INIT_SCRIPT_PATH", DEFAULT_SQL_PATH)
    )
    resolved_output = (
        _resolve_cli_path(str(output_path))
        if output_path is not None
        else _resolve_env_path("DB_PATH", DEFAULT_DB_PATH)
    )

    if not resolved_sql.exists():
        raise FileNotFoundError(f"SQL init script not found: {resolved_sql}")
    if not overwrite and resolved_output.exists():
        raise FileExistsError(f"Output database already exists: {resolved_output}")

    key = _resolve_encryption_key(encryption_key, encryption_key_file)
    encrypted = key is not None and not allow_plaintext
    if not encrypted:
        print(
            "WARNING: building an unencrypted database. Set DB_ENCRYPTION_KEY "
            "or pass --encryption-key-file to enable encryption at rest.",
            file=sys.stderr,
        )

    if threads is None:
        raw_threads = os.environ.get("DB_BUILD_THREADS", "1")
        try:
            threads = int(raw_threads)
        except ValueError as exc:
            raise ValueError(
                f"DB_BUILD_THREADS must be an integer, got {raw_threads!r}"
            ) from exc
    if threads < 1:
        raise ValueError("Build threads must be >= 1")

    resolved_output.parent.mkdir(parents=True, exist_ok=True)
    tmp_path = resolved_output.with_name(f"{resolved_output.name}.tmp-{os.getpid()}")
    tmp_wal = Path(f"{tmp_path}.wal")

    # Remove a stale temp file from an interrupted run with the same pid.
    for stale in (tmp_path, tmp_wal):
        if stale.exists():
            stale.unlink()

    conn: duckdb.DuckDBPyConnection | None = None
    summary: dict[str, int] = {}
    try:
        sql_script = resolved_sql.read_text(encoding="utf-8")

        if encrypted:
            assert key is not None
            conn = duckdb.connect()
            escaped_path = _escape_sql_literal(str(tmp_path))
            escaped_key = _escape_sql_literal(key)
            conn.execute(
                f"ATTACH '{escaped_path}' AS build_db (ENCRYPTION_KEY '{escaped_key}')"
            )
            conn.execute("USE build_db")
        else:
            conn = duckdb.connect(str(tmp_path))

        conn.execute(f"PRAGMA threads = {threads}")
        conn.execute(sql_script)
        summary = _query_summary(conn)

        if encrypted:
            conn.execute("CHECKPOINT build_db")
            conn.execute("USE memory")
            conn.execute("DETACH build_db")
        else:
            conn.execute("CHECKPOINT")
        conn.close()
        conn = None

        # A clean checkpoint/close must not leave a WAL behind.
        if tmp_wal.exists():
            tmp_wal.unlink()
        if not tmp_path.exists():
            raise RuntimeError("Database build did not produce an output file.")

        target_wal = Path(f"{resolved_output}.wal")
        if target_wal.exists():
            target_wal.unlink()
        os.replace(tmp_path, resolved_output)
    except Exception:
        if conn is not None:
            try:
                conn.close()
            except duckdb.Error:  # pragma: no cover - best effort cleanup
                pass
        for leftover in (tmp_path, tmp_wal):
            if leftover.exists():
                try:
                    leftover.unlink()
                except OSError:
                    pass
        raise

    path = str(resolved_output)
    print(f"Database built: {path}")
    print(f"Encrypted: {'yes' if encrypted else 'no'}")
    print(
        "Contents: "
        f"{summary['questions']} questions, "
        f"{summary['options']} options, "
        f"{summary['dimensions']} dimension rows, "
        f"{summary['respondents']} respondents, "
        f"{summary['answers']} answers"
    )
    return {
        "path": path,
        "encrypted": encrypted,
        **summary,
    }


def build_parser() -> argparse.ArgumentParser:
    parser = argparse.ArgumentParser(
        description="Build the DuckDB database from db.sql."
    )
    parser.add_argument(
        "--sql",
        help="Path to db.sql (default: DB_INIT_SCRIPT_PATH or database/db.sql).",
    )
    parser.add_argument(
        "--output",
        help="Path to output .duckdb (default: DB_PATH or database/db.duckdb).",
    )
    parser.add_argument(
        "--encryption-key",
        help="Encryption key (discouraged: visible in process args).",
    )
    parser.add_argument(
        "--encryption-key-file",
        help="Path to a file containing the encryption key.",
    )
    parser.add_argument(
        "--allow-plaintext",
        action="store_true",
        help=(
            "Force an unencrypted database even if a key is available. "
            "Plaintext is already the default when no key is set."
        ),
    )
    parser.add_argument(
        "--no-overwrite",
        action="store_true",
        help="Fail if the target database already exists.",
    )
    parser.add_argument(
        "--threads",
        type=int,
        default=None,
        help="DuckDB build threads (default: DB_BUILD_THREADS or 1).",
    )
    return parser


def main(argv: list[str] | None = None) -> int:
    args = build_parser().parse_args(argv)
    try:
        init_database(
            sql_path=args.sql,
            output_path=args.output,
            encryption_key=args.encryption_key,
            encryption_key_file=args.encryption_key_file,
            allow_plaintext=args.allow_plaintext,
            overwrite=not args.no_overwrite,
            threads=args.threads,
        )
    except (duckdb.Error, OSError, ValueError, RuntimeError) as exc:
        print(f"Database build failed: {exc}", file=sys.stderr)
        return 1
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
