"""Reporting du pipeline : temps d'accessibilité des données et qualité.

Agrège :
  - les jobs Airbyte (statut, durée, lignes)            -> API Airbyte
  - le dernier `dbt build` (durée, résultats des tests) -> dbt/target/run_results.json
  - les indicateurs de qualité par station et par jour  -> marts.rpt_data_quality_daily

Écrit docs/reporting_pipeline.md.
Usage : .venv/bin/python scripts/report_pipeline.py   (après un ./scripts/dbt.sh build)
"""
import json
import re
from collections import Counter
from datetime import datetime
from pathlib import Path

import psycopg2

from airbyte_api import api, load_env

ROOT = Path(__file__).resolve().parent.parent
ENV = load_env()


def iso_duration_s(d: str | None) -> float | None:
    if not d:
        return None
    m = re.fullmatch(r"PT(?:(\d+)H)?(?:(\d+)M)?(?:([\d.]+)S)?", d)
    h, mi, s = (float(x) if x else 0 for x in m.groups())
    return h * 3600 + mi * 60 + s


def airbyte_jobs():
    wid = api("GET", "/api/public/v1/workspaces")["data"][0]["workspaceId"]
    conns = api("GET", f"/api/public/v1/connections?workspaceIds={wid}")["data"]
    jobs = []
    for c in conns:
        for j in api("GET", f"/api/public/v1/jobs?connectionId={c['connectionId']}&limit=20&orderBy=createdAt%7CDESC")["data"]:
            jobs.append({"connection": c["name"], **j})
    return jobs


def dbt_results():
    rr = json.loads((ROOT / "dbt/target/run_results.json").read_text())
    by_type = Counter()
    statuses = Counter()
    for r in rr["results"]:
        kind = r["unique_id"].split(".")[0]
        by_type[kind] += 1
        statuses[(kind, r["status"])] += 1
    return rr, by_type, statuses


def quality_rows():
    conn = psycopg2.connect(host=ENV["POSTGRES_HOST"], port=ENV["POSTGRES_PORT"], dbname=ENV["POSTGRES_DB"],
                            user=ENV["DBT_DB_USER"], password=ENV["DBT_DB_PASSWORD"])
    with conn, conn.cursor() as cur:
        cur.execute("""
            select station_id, station_name, count(*) as days,
                   sum(nb_observations), sum(nb_expected),
                   round(100.0 * sum(nb_observations) / sum(nb_expected), 2),
                   min(completeness_pct), max(max_gap),
                   sum(nb_missing_temperature + nb_missing_humidity + nb_missing_pressure + nb_missing_wind_speed),
                   sum(nb_missing_wind_direction)
            from marts.rpt_data_quality_daily group by 1, 2 order by 1""")
        per_station = cur.fetchall()
        cur.execute("select count(*), min(observed_at_utc), max(observed_at_utc) from marts.fct_weather_observations")
        totals = cur.fetchone()
    conn.close()
    return per_station, totals


def main():
    jobs = airbyte_jobs()
    rr, by_type, statuses = dbt_results()
    per_station, totals = quality_rows()
    dbt_elapsed = rr["elapsed_time"]

    syncs = [j for j in jobs if j["jobType"] == "sync"]
    ok = [j for j in syncs if j["status"] == "succeeded"]
    durations = [iso_duration_s(j.get("duration")) for j in ok if j.get("duration")]

    lines = [
        "# Reporting pipeline – accessibilité et qualité des données",
        "",
        f"_Généré le {datetime.now():%Y-%m-%d %H:%M} par `scripts/report_pipeline.py`._",
        "",
        "## 1. Temps d'accessibilité",
        "",
        "| Étape | Mesure |",
        "|---|---|",
        f"| Synchronisations Airbyte réussies (20 dernières par connexion) | {len(ok)} / {len(syncs)} |",
    ]
    if durations:
        med = sorted(durations)[len(durations) // 2]
        lines.append(f"| Durée d'une synchro Airbyte (min / médiane / max) | {min(durations):.0f} s / {med:.0f} s / {max(durations):.0f} s |")
    lines += [
        f"| Durée du `dbt build` (modèles + tests) | {dbt_elapsed:.1f} s |",
        "| Fréquence de synchro | toutes les heures (H+05) |",
        "| Planification dbt | toutes les heures (H+20), conteneur `greenlab-dbt-scheduler` |",
        "| **Délai max dépôt du fichier → donnée exploitable dans `marts`** | **< 1 h 20** (attente de la synchro H+05, puis dbt à H+20) |",
        "",
        "### Historique des synchronisations Airbyte",
        "",
        "| Job | Connexion | Début (UTC) | Statut | Durée | Lignes |",
        "|---|---|---|---|---|---|",
    ]
    for j in sorted(syncs, key=lambda x: x["startTime"]):
        lines.append(f"| {j['jobId']} | {j['connection']} | {j['startTime'].rstrip('Z').replace('T', ' ')[:16]} | {j['status']} "
                     f"| {iso_duration_s(j.get('duration')) or 0:.0f} s | {j.get('rowsSynced', 0)} |")

    lines += [
        "",
        "## 2. Contrôles dbt (dernier build)",
        "",
        "| Type | Total | Succès | Avertissements | Échecs / erreurs |",
        "|---|---|---|---|---|",
    ]
    for kind, n in sorted(by_type.items()):
        good = statuses[(kind, "pass")] + statuses[(kind, "success")]
        warn = statuses[(kind, "warn")]
        bad = statuses[(kind, "fail")] + statuses[(kind, "error")]
        lines.append(f"| {kind} | {n} | {good} | {warn} | {bad} |")

    lines += [
        "",
        "## 3. Qualité par station",
        "",
        f"Période couverte : {totals[1]:%Y-%m-%d %H:%M} → {totals[2]:%Y-%m-%d %H:%M} UTC, **{totals[0]} relevés**.",
        "",
        "| Station | Jours | Relevés reçus / attendus | Complétude | Pire journée | Plus grand trou | Mesures manquantes* | Direction du vent manquante |",
        "|---|---|---|---|---|---|---|---|",
    ]
    for sid, name, days, got, exp, pct, worst, gap, miss, miss_dir in per_station:
        lines.append(f"| {name} ({sid}) | {days} | {got} / {exp} | **{pct} %** | {worst} % | {gap} | {miss} | {miss_dir} |")
    lines += [
        "",
        "\\* température, humidité, pression, vitesse du vent.",
        "",
        "Le détail par jour est dans la table `marts.rpt_data_quality_daily`.",
        "",
    ]
    out = ROOT / "docs/reporting_pipeline.md"
    out.write_text("\n".join(lines))
    print(f"écrit : {out}")


if __name__ == "__main__":
    main()
