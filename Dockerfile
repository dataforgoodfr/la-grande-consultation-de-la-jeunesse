# --- Stage 1 : Build statique Astro ---
FROM node:26-alpine AS frontend-builder
WORKDIR /app/frontend
COPY frontend/package*.json ./
RUN npm ci

COPY frontend/astro.config.mjs frontend/tsconfig.json ./
COPY frontend/public ./public
COPY frontend/src ./src
RUN npm run build

# --- Stage 2 : Image finale (FastAPI + front statique) ---
FROM python:3.14-slim AS runtime

COPY --from=ghcr.io/astral-sh/uv:latest /uv /uvx /bin/

WORKDIR /app/backend
COPY backend/pyproject.toml backend/uv.lock ./
RUN uv export --no-hashes --no-emit-project --no-dev > requirements.txt \
 && uv pip install --system --no-cache -r requirements.txt

COPY backend/main.py backend/config.py ./
COPY backend/database ./database
COPY backend/schemas ./schemas

# Front Astro servi directement par FastAPI (monté sur "/" dans main.py)
COPY --from=frontend-builder /app/frontend/dist ./static

EXPOSE 8080

# PORT est injecté par la plateforme (Clever Cloud) ; 8080 par défaut en local
CMD ["sh", "-c", "exec uvicorn main:app --host 0.0.0.0 --port \"${PORT:-8080}\""]
