# Image d'exécution dbt.
#  - cible "runner"    : 1 exécution puis arrêt -> équivalent d'une tâche Amazon ECS (Fargate) planifiée
#  - cible "scheduler" : runner + cron (supercronic) -> planification locale (docker compose)
# Les identifiants (POSTGRES_HOST, DBT_DB_USER, DBT_DB_PASSWORD…) sont injectés au lancement
# (Secrets Manager sur AWS, env_file en local) : rien dans l'image.

FROM python:3.12-slim AS runner
RUN pip install --no-cache-dir "dbt-core~=1.12.0" "dbt-postgres~=1.11.0" \
 && useradd --create-home dbt
USER dbt
WORKDIR /app
COPY --chown=dbt:dbt . .
RUN dbt deps --profiles-dir .
# Fraîcheur des sources puis transformations + tests : code de sortie != 0 si un test échoue
CMD ["sh", "-c", "dbt source freshness --profiles-dir . && dbt build --profiles-dir ."]


FROM runner AS scheduler
USER root
ARG TARGETARCH
ARG SUPERCRONIC_VERSION=v0.2.51
ARG SUPERCRONIC_SHA256_amd64=cc232108374e8e2b537045f2d5eaa1229f619db314c3ba6a14d38b35dc0aa123
ARG SUPERCRONIC_SHA256_arm64=4ae22576a78223d8ccdf5f3b3660a5cbb5288416bf0ca96afc4a36d195932b94
ADD https://github.com/aptible/supercronic/releases/download/${SUPERCRONIC_VERSION}/supercronic-linux-${TARGETARCH} /usr/local/bin/supercronic
RUN if [ "$TARGETARCH" = "arm64" ]; then SHA="$SUPERCRONIC_SHA256_arm64"; else SHA="$SUPERCRONIC_SHA256_amd64"; fi \
 && echo "$SHA  /usr/local/bin/supercronic" | sha256sum -c - \
 && chmod 755 /usr/local/bin/supercronic
USER dbt
CMD ["supercronic", "-passthrough-logs", "/app/crontab"]
