# La Grande Consultation de la Jeunesse

Bienvenue dans le dépôt du projet de la saison 15 La Grande Consultation de la Jeunesse.
Ici vous trouverez le code du backend et du frontend, ainsi que l'ensemble des liens utiles pour contribuer au développement du projet.

## Liens utiles

- Architecture générale: [Ici](https://outline.services.dataforgood.fr/doc/architecture-technique-eRTCoAWsgq)
- Swagger (contrat front/back): [Ici](https://outline.services.dataforgood.fr/doc/swagger-backend-YD7ct10oxA)
- Maquettes: Épinglées dans le [canal Mattermost](https://mattermost.services.dataforgood.fr/data-for-good/channels/15-la-grande-consultation-de-la-jeunesse-admin)
- Onboarding Front: [Ici](./frontend/ONBOARDING.md)
- Onboarding Back: [Ici](./backend/ONBOARDING.md)

## Organisation du projet

Toutes les discussions se font dans le canal Mattermost dédié au projet.

### Workflow des tickets

L'ensemble des tâches du projet sont définies sur Github directement. Vous pouvez vous assigner librement les tickets et ouvrir une ou des PRs en les liant au ticket.

La priorisation des tickets se fait lors des Weekly ou des discussions textuelles sur Mattermost.

### Workflow git

Vous trouverez plus d'informations [ici](./GIT-WORKFLOW.md) concernant le workflow git.

La branche de développement est la branche develop. L'environnement de dev est aligné sur celle-ci.
L'environnement de staging est aligné sur staging, et la prod est alignée sur main.

Le dev se fait sur des branches dédiées à l'issue, les commits directement sur develop sont désactivés.

Une fois le dev terminé, vous pouvez ouvrir une ou plusieurs PR et assigner directement des membres du projet en reviewer.

Une fois la PR validée par au moins une personne, vous pourrez la merger sur develop.

## Base de données

La base DuckDB est construite depuis `backend/database/db.sql` (schéma, catalogue
des questions et de leurs branches, dimensions, données référentielles).
La clé de chiffrement `DB_ENCRYPTION_KEY` est optionnelle au build : sans clé, la
base est produite en clair. Voir
[backend/ONBOARDING.md](./backend/ONBOARDING.md#base-de-données-duckdb) pour les
commandes de build chiffré et le secret Docker optionnel.
