# --- Stage 1 : Build statique Astro ---
FROM node:26-alpine AS frontend-builder
WORKDIR /app/frontend
COPY frontend/package*.json ./
RUN npm ci

COPY frontend/astro.config.mjs frontend/tsconfig.json ./
COPY frontend/public ./public
COPY frontend/src ./src
RUN npm run build

# --- Stage 2 : Construction de la base DuckDB ---
# Le secret BuildKit db_encryption_key est optionnel : s'il est fourni, la base
# est chiffrée ; sinon elle est construite en clair (responsabilité des devs de
# fournir la clé pour les builds/déploiements chiffrés).
FROM python:3.14-slim AS database-builder

COPY --from=ghcr.io/astral-sh/uv:latest /uv /uvx /bin/

WORKDIR /app/backend
COPY backend/pyproject.toml backend/uv.lock ./
RUN uv export --no-hashes --no-emit-project --no-dev > requirements.txt \
 && uv pip install --system --no-cache -r requirements.txt

COPY backend/database/db.sql backend/database/db_init.py ./database/
RUN --mount=type=secret,id=db_encryption_key,required=false \
    if [ -s /run/secrets/db_encryption_key ]; then \
        python database/db_init.py --encryption-key-file /run/secrets/db_encryption_key; \
    else \
        python database/db_init.py; \
    fi

# --- Stage 3 : Image finale (FastAPI + front statique) ---
FROM python:3.14-slim AS runtime

COPY --from=ghcr.io/astral-sh/uv:latest /uv /uvx /bin/

WORKDIR /app/backend
COPY backend/pyproject.toml backend/uv.lock ./
RUN uv export --no-hashes --no-emit-project --no-dev > requirements.txt \
 && uv pip install --system --no-cache -r requirements.txt

COPY backend/main.py backend/config.py ./
COPY backend/database/db_client.py ./database/
COPY --from=database-builder /app/backend/database/db.duckdb ./database/db.duckdb
COPY backend/schemas ./schemas

ENV DB_PATH=/app/backend/database/db.duckdb

# Front Astro servi directement par FastAPI (monté sur "/" dans main.py)
COPY --from=frontend-builder /app/frontend/dist ./static

EXPOSE 8080

# PORT est injecté par la plateforme (Clever Cloud) ; 8080 par défaut en local
CMD ["sh", "-c", "exec uvicorn main:app --host 0.0.0.0 --port \"${PORT:-8080}\""]
