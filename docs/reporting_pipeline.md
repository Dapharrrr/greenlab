# Reporting pipeline – accessibilité et qualité des données

_Généré le 2026-12-22 15:06 par `scripts/report_pipeline.py`._

## 1. Temps d'accessibilité

| Étape | Mesure |
|---|---|
| Synchronisations Airbyte réussies (20 dernières par connexion) | 8 / 26 |
| Durée d'une synchro Airbyte (min / médiane / max) | 31 s / 34 s / 49 s |
| Durée du `dbt build` (modèles + tests) | 0.9 s |
| Fréquence de synchro | toutes les heures (H+05) |
| Planification dbt | toutes les heures (H+20), conteneur `greenlab-dbt-scheduler` |
| **Délai max dépôt du fichier → donnée exploitable dans `marts`** | **< 1 h 20** (attente de la synchro H+05, puis dbt à H+20) |

### Historique des synchronisations Airbyte

| Job | Connexion | Début (UTC) | Statut | Durée | Lignes |
|---|---|---|---|---|---|
| 179 | InfoClimat (HTTPS) -> PostgreSQL raw | 2026-12-09 13:05 | failed | 42 s | 1 |
| 180 | InfoClimat (HTTPS) -> PostgreSQL raw | 2026-12-09 14:05 | failed | 39 s | 1 |
| 183 | InfoClimat (HTTPS) -> PostgreSQL raw | 2026-12-09 15:05 | failed | 40 s | 1 |
| 184 | InfoClimat (HTTPS) -> PostgreSQL raw | 2026-12-09 16:05 | failed | 42 s | 1 |
| 187 | InfoClimat (HTTPS) -> PostgreSQL raw | 2026-12-09 17:05 | failed | 42 s | 1 |
| 189 | InfoClimat (HTTPS) -> PostgreSQL raw | 2026-12-09 18:05 | failed | 40 s | 1 |
| 190 | InfoClimat (HTTPS) -> PostgreSQL raw | 2026-12-09 19:05 | failed | 40 s | 1 |
| 193 | InfoClimat (HTTPS) -> PostgreSQL raw | 2026-12-09 20:05 | failed | 40 s | 1 |
| 194 | InfoClimat (HTTPS) -> PostgreSQL raw | 2026-12-10 01:51 | failed | 19389 s | 1 |
| 198 | InfoClimat (HTTPS) -> PostgreSQL raw | 2026-12-10 08:05 | failed | 40 s | 1 |
| 199 | InfoClimat (HTTPS) -> PostgreSQL raw | 2026-12-10 09:05 | failed | 41 s | 1 |
| 201 | InfoClimat (HTTPS) -> PostgreSQL raw | 2026-12-10 10:05 | failed | 39 s | 1 |
| 203 | InfoClimat (HTTPS) -> PostgreSQL raw | 2026-12-10 11:05 | failed | 41 s | 1 |
| 206 | InfoClimat (HTTPS) -> PostgreSQL raw | 2026-12-10 12:05 | failed | 39 s | 1 |
| 208 | InfoClimat (HTTPS) -> PostgreSQL raw | 2026-12-10 13:05 | failed | 42 s | 1 |
| 210 | InfoClimat (HTTPS) -> PostgreSQL raw | 2026-12-10 14:05 | failed | 40 s | 1 |
| 211 | InfoClimat (HTTPS) -> PostgreSQL raw | 2026-12-10 15:05 | failed | 40 s | 1 |
| 214 | InfoClimat (HTTPS) -> PostgreSQL raw | 2026-12-10 16:05 | failed | 41 s | 1 |
| 390 | WU La Madeleine (HTTPS) -> PostgreSQL raw | 2026-12-22 13:53 | succeeded | 49 s | 1 |
| 389 | WU Ichtegem (HTTPS) -> PostgreSQL raw | 2026-12-22 13:53 | succeeded | 49 s | 1 |
| 391 | WU Ichtegem (HTTPS) -> PostgreSQL raw | 2026-12-22 13:55 | succeeded | 32 s | 1 |
| 393 | WU La Madeleine (HTTPS) -> PostgreSQL raw | 2026-12-22 13:55 | succeeded | 31 s | 1 |
| 392 | InfoClimat (HTTPS) -> PostgreSQL raw | 2026-12-22 13:55 | succeeded | 47 s | 1 |
| 397 | InfoClimat (HTTPS) -> PostgreSQL raw | 2026-12-22 14:05 | succeeded | 34 s | 1 |
| 395 | WU La Madeleine (HTTPS) -> PostgreSQL raw | 2026-12-22 14:05 | succeeded | 34 s | 1 |
| 394 | WU Ichtegem (HTTPS) -> PostgreSQL raw | 2026-12-22 14:05 | succeeded | 34 s | 1 |

## 2. Contrôles dbt (dernier build)

| Type | Total | Succès | Avertissements | Échecs / erreurs |
|---|---|---|---|---|
| model | 11 | 11 | 0 | 0 |
| seed | 1 | 1 | 0 | 0 |
| test | 70 | 70 | 0 | 0 |

## 3. Qualité par station

Période couverte : 2024-09-30 22:04 → 2024-10-07 12:59 UTC, **4950 relevés**.

| Station | Jours | Relevés reçus / attendus | Complétude | Pire journée | Plus grand trou | Mesures manquantes* | Direction du vent manquante |
|---|---|---|---|---|---|---|---|
| Armentières (00052) | 3 | 361 / 361 | **100.00 %** | 100.0 % | 0:10:00 | 0 | 0 |
| Bergues (000R5) | 3 | 361 / 361 | **100.00 %** | 100.0 % | 0:10:00 | 0 | 11 |
| Lille-Lesquin (07015) | 3 | 60 / 60 | **100.00 %** | 100.0 % | 1:00:00 | 0 | 0 |
| WeerstationBS (IICHTE19) | 7 | 1899 / 1906 | **99.63 %** | 98.6 % | 0:27:00 | 0 | 7 |
| La Madeleine (ILAMAD25) | 7 | 1908 / 1908 | **100.00 %** | 100.0 % | 0:05:00 | 0 | 58 |
| Hazebrouck (STATIC0010) | 3 | 361 / 361 | **100.00 %** | 100.0 % | 0:10:00 | 0 | 12 |

\* température, humidité, pression, vitesse du vent.

Le détail par jour est dans la table `marts.rpt_data_quality_daily`.
