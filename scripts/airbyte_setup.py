"""Configuration "as code" d'Airbyte pour GreenLab (idempotent).

Crée (ou met à jour) :
  - la destination PostgreSQL  -> schéma `raw`
  - les sources File (Weather Underground x2, InfoClimat), lues en HTTPS
  - les connexions source -> destination, avec leur planification

Usage : .venv/bin/python scripts/airbyte_setup.py [--sync]
"""
import argparse
import time

from airbyte_api import api, load_env

ENV = load_env()
# Depuis les pods Airbyte (cluster kind dans Docker), l'hôte est joignable ainsi :
HOST = "host.docker.internal"

FILE_SOURCE_DEF = "778daa7c-feaf-4db6-96f3-70fd645acc77" # File (CSV, JSON, Excel…) 0.6.x
INFOCLIMAT_URL = (
    "https://s3.eu-west-1.amazonaws.com/course.oc-static.com/projects/"
    "922_Data+Engineer/922_P8/Data_Source1_011024-071024.json"
)
# Exports JSON Weather Underground : lus depuis le dépôt GitHub public, à un commit figé
# (le lien ne dépend ni d'une branche ni d'un merge).
WU_URL = (
    "https://raw.githubusercontent.com/Dapharrrr/greenlab/"
    "ae2aa111b7a6bb6d5fe75a72bf22b319ef44e935/data/sources/json/"
)
PG_DEST_DEF = "25c5221d-dce2-4163-ade9-739ef790f503"     # Postgres 3.x

DESTINATION = {
    "name": "PostgreSQL GreenLab (raw)",
    "definitionId": PG_DEST_DEF,
    "configuration": {
        "host": HOST,
        "port": int(ENV["POSTGRES_PORT"]),
        "database": ENV["POSTGRES_DB"],
        "schema": "raw",
        "raw_data_schema": "airbyte_internal",
        "username": ENV["AIRBYTE_DB_USER"],
        "password": ENV["AIRBYTE_DB_PASSWORD"],
        "ssl_mode": {"mode": "disable"},          # réseau local ; "require" sur RDS
        "tunnel_method": {"tunnel_method": "NO_TUNNEL"},
    },
}


def json_file_source(stream: str, url: str) -> dict:
    """Source File : le document JSON entier devient 1 enregistrement, 1 colonne par clé."""
    return {
        "definitionId": FILE_SOURCE_DEF,
        "configuration": {
            "dataset_name": stream,
            "format": "json",
            "url": url,
            "provider": {"storage": "HTTPS", "user_agent": False},
        },
    }


SOURCES = {
    # Weather Underground : 1 fichier par station, 1 clé par jour ("011024" = 01/10/2024).
    "WU - Ichtegem (JSON)": json_file_source("wu_iichte19", WU_URL + "wu_ichtegem_be.json"),
    "WU - La Madeleine (JSON)": json_file_source("wu_ilamad25", WU_URL + "wu_la_madeleine_fr.json"),
    # Export JSON de l'API open data InfoClimat (4 stations), lu tel quel depuis son URL
    # publique : le document entier (stations, metadata, hourly) devient 1 enregistrement.
    "InfoClimat - Open Data (JSON)": json_file_source("infoclimat_observations", INFOCLIMAT_URL),
}

# Quartz cron, fuseau Europe/Paris : toutes les heures à H+05.
SCHEDULE = {"scheduleType": "cron", "cronExpression": "0 5 * * * ?"}

# connexion -> (source, flux, mode de synchro)
# Le connecteur File ne gère que le full refresh ; "overwrite" évite d'empiler une copie
# complète du fichier à chaque synchro.
CONNECTIONS = {
    "WU Ichtegem (HTTPS) -> PostgreSQL raw": ("WU - Ichtegem (JSON)", ["wu_iichte19"], "full_refresh_overwrite"),
    "WU La Madeleine (HTTPS) -> PostgreSQL raw": ("WU - La Madeleine (JSON)", ["wu_ilamad25"], "full_refresh_overwrite"),
    "InfoClimat (HTTPS) -> PostgreSQL raw": ("InfoClimat - Open Data (JSON)", ["infoclimat_observations"], "full_refresh_overwrite"),
}


def workspace_id() -> str:
    return api("GET", "/api/public/v1/workspaces")["data"][0]["workspaceId"]


def find(kind: str, name: str, wid: str):
    items = api("GET", f"/api/public/v1/{kind}?workspaceIds={wid}&limit=100")["data"]
    return next((i for i in items if i["name"] == name), None)


def upsert(kind: str, id_key: str, wid: str, name: str, spec: dict) -> str:
    existing = find(kind, name, wid)
    if existing:
        api("PATCH", f"/api/public/v1/{kind}/{existing[id_key]}",
            {"name": name, "configuration": spec["configuration"]})
        print(f"  = {kind[:-1]} mis à jour : {name}")
        return existing[id_key]
    created = api("POST", f"/api/public/v1/{kind}",
                  {"name": name, "workspaceId": wid, **spec})
    print(f"  + {kind[:-1]} créé : {name}")
    return created[id_key]


def check(kind: str, obj_id: str):
    key = "sourceId" if kind == "sources" else "destinationId"
    res = api("POST", f"/api/v1/{kind}/check_connection", {key: obj_id})
    print(f"    test de connexion : {res['status']} {res.get('message') or ''}".rstrip())
    if res["status"] != "succeeded":
        raise SystemExit(1)


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--sync", action="store_true", help="lancer une synchronisation")
    args = parser.parse_args()
    wid = workspace_id()

    dest_id = upsert("destinations", "destinationId", wid, DESTINATION["name"],
                     {k: v for k, v in DESTINATION.items() if k != "name"})
    check("destinations", dest_id)

    source_ids = {}
    for name, spec in SOURCES.items():
        source_ids[name] = upsert("sources", "sourceId", wid, name, spec)
        check("sources", source_ids[name])

    for conn_name, (source_name, streams, sync_mode) in CONNECTIONS.items():
        body = {
            "name": conn_name,
            "sourceId": source_ids[source_name],
            "destinationId": dest_id,
            "schedule": SCHEDULE,
            "status": "active",   # réactive une connexion qu'Airbyte a coupée après trop d'échecs
            "namespaceDefinition": "destination",
            "nonBreakingSchemaUpdatesBehavior": "propagate_columns",
            "configurations": {"streams": [
                {"name": s, "syncMode": sync_mode} for s in streams
            ]},
        }
        existing = find("connections", conn_name, wid)
        if existing:
            conn_id = existing["connectionId"]
            api("PATCH", f"/api/public/v1/connections/{conn_id}",
                {k: v for k, v in body.items() if k not in ("sourceId", "destinationId")})
            print(f"  = connexion mise à jour : {conn_name}")
        else:
            conn_id = api("POST", "/api/public/v1/connections", body)["connectionId"]
            print(f"  + connexion créée : {conn_name}")

        if args.sync:
            job = api("POST", "/api/public/v1/jobs", {"connectionId": conn_id, "jobType": "sync"})
            print(f"    sync lancée (job {job['jobId']})", end="", flush=True)
            while True:
                time.sleep(10)
                j = api("GET", f"/api/public/v1/jobs/{job['jobId']}")
                if j["status"] not in ("pending", "running", "incomplete"):
                    break
                print(".", end="", flush=True)
            print(f" -> {j['status']} | lignes : {j.get('rowsSynced')} | durée : {j.get('duration')}")


if __name__ == "__main__":
    main()
