from pathlib import Path

from fastapi import FastAPI
from fastapi.staticfiles import StaticFiles

from config import settings

STATIC_DIR = Path(settings.static_dir)
if not STATIC_DIR.is_absolute():
    STATIC_DIR = Path(__file__).resolve().parent / STATIC_DIR

app = FastAPI()


@app.get("/api")
async def root():
    return {"message": "Hello World"}


# Front Astro (build statique) servi directement par FastAPI.
# Monté en dernier : les routes de l'API déclarées au-dessus restent prioritaires.
app.mount("/", StaticFiles(directory=STATIC_DIR, html=True), name="static")
