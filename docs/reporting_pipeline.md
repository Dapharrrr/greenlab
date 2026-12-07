# Reporting pipeline – accessibilité et qualité des données

_Généré le 2026-12-03 16:31 par `scripts/report_pipeline.py`._

## 1. Temps d'accessibilité

| Étape | Mesure |
|---|---|
| Synchronisations Airbyte réussies | 9 / 9 |
| Durée d'une synchro Airbyte (min / médiane / max) | 32 s / 34 s / 692 s |
| Durée du `dbt build` (modèles + tests) | 0.3 s |
| Fréquence de synchro | toutes les heures (H+05) |
| Planification dbt | toutes les heures (H+20), conteneur `greenlab-dbt-scheduler` |
| **Délai max dépôt du fichier → donnée exploitable dans `marts`** | **< 1 h 20** (attente de la synchro H+05, puis dbt à H+20) |

### Historique des synchronisations Airbyte

| Job | Connexion | Début (UTC) | Statut | Durée | Lignes |
|---|---|---|---|---|---|
| 1 | WU (S3) -> PostgreSQL raw | 2026-12-03 09:45 | succeeded | 43 s | 3821 |
| 2 | WU (S3) -> PostgreSQL raw | 2026-12-03 10:05 | succeeded | 32 s | 0 |
| 3 | WU (S3) -> PostgreSQL raw | 2026-12-03 11:05 | succeeded | 34 s | 0 |
| 4 | WU (S3) -> PostgreSQL raw | 2026-12-03 12:11 | succeeded | 692 s | 0 |
| 5 | WU (S3) -> PostgreSQL raw | 2026-12-03 13:05 | succeeded | 33 s | 0 |
| 6 | WU (S3) -> PostgreSQL raw | 2026-12-03 14:05 | succeeded | 35 s | 0 |
| 7 | WU (S3) -> PostgreSQL raw | 2026-12-03 15:05 | succeeded | 33 s | 0 |
| 8 | WU (S3) -> PostgreSQL raw | 2026-12-03 15:26 | succeeded | 34 s | 0 |
| 9 | InfoClimat (HTTPS) -> PostgreSQL raw | 2026-12-03 15:27 | succeeded | 47 s | 1 |

## 2. Contrôles dbt (dernier build)

| Type | Total | Succès | Avertissements | Échecs / erreurs |
|---|---|---|---|---|
| model | 11 | 11 | 0 | 0 |
| seed | 1 | 1 | 0 | 0 |
| test | 69 | 69 | 0 | 0 |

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
