## Installation

Ce projet utilise [uv](https://docs.astral.sh/uv/) pour la gestion des dépendances Python. Il est préréquis pour l'installation de ce projet.

Une fois installé, il suffit de lancer la commande suivante dans ce dossier pour installer la version de Python adéquate, créer un environnement virtuel et installer les dépendances du projet.

```bash
uv sync
```

## Lancer le backend

```bash
uv run fastapi dev
```

A l'usage, si vous utilisez VSCode, l'environnement virtuel sera automatiquement activé lorsque vous ouvrirez le projet. Sinon, il suffit de l'activer manuellement avec la commande suivante :

```bash
source .venv/bin/activate
```

Ou alors, utilisez la commande `uv run ...` (au lieu de `python ...`) pour lancer un script Python. Par exemple:

```bash
uv run pipelines/run.py run build_database
```

## Lancer les precommit-hook localement

[Installer les precommit](https://pre-commit.com/)

    pre-commit run --all-files

## Utiliser Tox pour tester votre code

    tox -vv

## Base de données DuckDB

La base est générée à partir de `backend/database/db.sql` via le script `backend/database/db_init.py`.

```bash
cd backend
# En environnement déployé: Clé de chiffrement obligatoire
DB_ENCRYPTION_KEY=... uv run python database/db_init.py
uv run python database/db_init.py --encryption-key-file /run/secrets/db_encryption_key

# Développement/tests locaux uniquement : build en clair explicite
uv run python database/db_init.py --allow-plaintext
```

Variables d'environnement (voir `backend/.env.example`) :

- `DB_INIT_SCRIPT_PATH`: Emplacement du script SQL représentant le data model de la DB (défaut : `backend/database/db.sql`)
- `DB_PATH`: Chemin du fichier .duckdb de sortie après génération de la DB (défaut : `backend/database/db.duckdb`, relatif à `backend/` sauf chemin absolu)
- `DB_ENCRYPTION_KEY` : requis en déploiement pour le build (via secret BuildKit) et l'ouverture en lecture seule. Ne jamais le committer ni le logger. Une clé
  perdue rend la base irrécupérable.
- `ANONYMITY_THRESHOLD`: seuil de répondant·es en dessous duquel les résulats filtrés ne seront plus affichés pour garantir leur anonymité (défaut : `10`)
- `DB_BUILD_THREADS` (défaut : `1`)

En Docker, le build exige le secret BuildKit et l'injecte au runtime via
l'environnement de la plateforme :

```bash
docker build --secret id=db_encryption_key,src=/path/to/key.txt .
docker run -e DB_ENCRYPTION_KEY=... -p 8080:8080 <image>
```
