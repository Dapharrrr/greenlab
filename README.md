# GreenLab – Forecast 2.0 : pipeline ELT météo

Sources météo → **Airbyte** → **PostgreSQL** (`raw`) → **dbt** (`staging` → `intermediate` → `marts`) → Data Science.

Journal de bord détaillé : [`docs/journal.md`](docs/journal.md).

## Démarrage

```bash
cp .env.example .env                 # puis renseigner les mots de passe
docker compose up -d                 # PostgreSQL (5433) + planificateur dbt
abctl local install --low-resource-mode   # Airbyte -> http://localhost:8000
uv venv --python 3.12 .venv && uv pip install --python .venv/bin/python dbt-core dbt-postgres

# Airbyte : création des connecteurs (3 sources JSON lues en HTTPS) + planification horaire + synchronisation
.venv/bin/python scripts/airbyte_setup.py --sync

# dbt : dépendances, transformations + tests, documentation
./scripts/dbt.sh deps
./scripts/dbt.sh build
./scripts/dbt.sh docs generate && ./scripts/dbt.sh docs serve --port 8080

# Reporting accessibilité + qualité -> docs/reporting_pipeline.md
.venv/bin/python scripts/report_pipeline.py

# dbt en conteneur (comme une tâche ECS Fargate)
docker build -t greenlab-dbt:local dbt/
docker run --rm --env-file .env -e POSTGRES_HOST=host.docker.internal greenlab-dbt:local
```

Documents : [journal](docs/journal.md) · [recherches AWS](docs/etape5_aws.md) · [reporting](docs/reporting_pipeline.md)
