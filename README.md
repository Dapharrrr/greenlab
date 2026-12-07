# GreenLab – Forecast 2.0 : pipeline ELT météo

Sources météo → **Airbyte** → **PostgreSQL** (`raw`) → **dbt** (`staging` → `intermediate` → `marts`) → Data Science.

Journal de bord détaillé : [`docs/journal.md`](docs/journal.md).

## Démarrage

```bash
cp .env.example .env                 # puis renseigner les mots de passe
docker compose up -d                 # PostgreSQL (5433) + S3 local (8333) + planificateur dbt
abctl local install --low-resource-mode   # Airbyte -> http://localhost:8000
uv venv --python 3.12 .venv && uv pip install --python .venv/bin/python dbt-core dbt-postgres openpyxl

# Données sources -> S3
.venv/bin/python scripts/split_wu_workbooks.py ILAMAD25=data/sources/wu_la_madeleine_fr.xlsx IICHTE19=data/sources/wu_ichtegem_be.xlsx --out data/landing
# (envoi dans le bucket : voir docs/journal.md, étape 1)

# Airbyte : création des connecteurs (WU via S3, InfoClimat via HTTPS) + planification horaire + synchronisation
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
