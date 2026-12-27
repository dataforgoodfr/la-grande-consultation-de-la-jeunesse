from pathlib import Path

from pydantic import field_validator
from pydantic_settings import BaseSettings, SettingsConfigDict

BASE_DIR = Path(__file__).resolve().parent


class Settings(BaseSettings):
    db_path: Path = BASE_DIR / "database" / "db.duckdb"
    db_init_script_path: Path = BASE_DIR / "database" / "db.sql"
    db_encryption_key: str | None = None
    anonymity_threshold: int = 10
    db_build_threads: int = 1
    # Répertoire du build statique Astro servi par FastAPI
    static_dir: str = "static"
    model_config = SettingsConfigDict(env_file=BASE_DIR / ".env", extra="ignore")

    @field_validator("db_path", "db_init_script_path", mode="after")
    @classmethod
    def resolve_backend_relative_path(cls, value: Path) -> Path:
        if not value.is_absolute():
            return (BASE_DIR / value).resolve()
        return value

    @field_validator("db_encryption_key", mode="after")
    @classmethod
    def empty_key_is_unset(cls, value: str | None) -> str | None:
        if value is None or value.strip() == "":
            return None
        return value


settings = Settings()
