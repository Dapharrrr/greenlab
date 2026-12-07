#!/bin/bash
# Exécuté une seule fois, au premier démarrage (volume vide).
# Principe du moindre privilège :
#   - airbyte_loader  : écrit uniquement les données brutes (schémas raw + airbyte_internal)
#   - dbt_transformer : lit raw, écrit staging / intermediate / marts
#   - ds_reader       : rôle lecture seule sur marts (Data Scientists / SageMaker)
set -euo pipefail

psql -v ON_ERROR_STOP=1 --username "$POSTGRES_USER" --dbname "$POSTGRES_DB" <<-SQL
  CREATE ROLE ${AIRBYTE_DB_USER} LOGIN PASSWORD '${AIRBYTE_DB_PASSWORD}';
  CREATE ROLE ${DBT_DB_USER}     LOGIN PASSWORD '${DBT_DB_PASSWORD}';
  CREATE ROLE ds_reader NOLOGIN;

  REVOKE CREATE ON SCHEMA public FROM PUBLIC;
  -- Airbyte exécute "CREATE SCHEMA IF NOT EXISTS" : PostgreSQL exige le droit CREATE
  -- sur la base même si le schéma existe. dbt fait de même pour ses schémas.
  GRANT CREATE ON DATABASE ${POSTGRES_DB} TO ${AIRBYTE_DB_USER}, ${DBT_DB_USER};

  -- Couche RAW (Airbyte). airbyte_internal = tables brutes "Destinations V2".
  CREATE SCHEMA raw              AUTHORIZATION ${AIRBYTE_DB_USER};
  CREATE SCHEMA airbyte_internal AUTHORIZATION ${AIRBYTE_DB_USER};

  -- Couches dbt
  CREATE SCHEMA staging      AUTHORIZATION ${DBT_DB_USER};
  CREATE SCHEMA intermediate AUTHORIZATION ${DBT_DB_USER};
  CREATE SCHEMA marts        AUTHORIZATION ${DBT_DB_USER};

  -- dbt lit les tables RAW, y compris celles créées plus tard par Airbyte
  GRANT USAGE ON SCHEMA raw TO ${DBT_DB_USER};
  GRANT SELECT ON ALL TABLES IN SCHEMA raw TO ${DBT_DB_USER};
  ALTER DEFAULT PRIVILEGES FOR ROLE ${AIRBYTE_DB_USER} IN SCHEMA raw
    GRANT SELECT ON TABLES TO ${DBT_DB_USER};

  -- Data Scientists : lecture seule sur marts
  GRANT USAGE ON SCHEMA marts TO ds_reader;
  ALTER DEFAULT PRIVILEGES FOR ROLE ${DBT_DB_USER} IN SCHEMA marts
    GRANT SELECT ON TABLES TO ds_reader;
SQL
