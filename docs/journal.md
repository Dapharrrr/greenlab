# Journal de bord – GreenLab / Forecast 2.0

Pipeline ELT : sources météo (InfoClimat, Weather Underground) → **Airbyte** → **PostgreSQL** (`raw`) → **dbt** (`staging` → `intermediate` → `marts`) → Data Scientists (SageMaker).

---

## Étape 0 – Environnement de travail (2026-12-03)

### Ce qui a été mis en place

| Composant | Choix | Détail |
|---|---|---|
| PostgreSQL | `postgres:16` via `docker-compose.yml` | conteneur `greenlab-postgres`, port hôte **5433**, volume `greenlab_pgdata` |
| Init BDD | `docker/postgres/init/01_roles_schemas.sh` | rôles + schémas créés au 1er démarrage |
| dbt | dbt-core 1.12 + dbt-postgres 1.11, Python 3.12 (venv `uv` dans `.venv/`) | projet dans `dbt/`, lancé via `scripts/dbt.sh` |
| Airbyte | `abctl` v0.30.4 (méthode officielle), chart Helm 2.6.0, `--low-resource-mode` | interface sur http://localhost:8000 |
| Stockage S3 local (**supprimé le 2026-12-22**) | SeaweedFS (`greenlab-s3`, port 8333) | zone d'atterrissage des fichiers sources, équivalent local d'Amazon S3 |
| Versionnement | git, `.env` exclu | secrets uniquement dans `.env` (modèle : `.env.example`) |

### Schémas et comptes (moindre privilège)

| Schéma | Propriétaire | Rôle |
|---|---|---|
| `raw` | `airbyte_loader` | tables finales Airbyte, **sans transformation** |
| `airbyte_internal` | `airbyte_loader` | tables techniques d'Airbyte (Destinations V2) |
| `staging`, `intermediate`, `marts` | `dbt_transformer` | couches dbt |

- `dbt_transformer` a `SELECT` sur `raw` (y compris les futures tables, via `ALTER DEFAULT PRIVILEGES`).
- `ds_reader` (sans login) : lecture seule sur `marts`, attribuée par dbt (`+grants`). Les comptes Data Science en hériteront.
- `CREATE` sur `public` retiré à tous.

### Décisions et difficultés

- **Port 5433** : le 5432 est déjà pris sur la machine par d'autres projets.
- **Airbyte n'utilise plus Docker Compose.** Depuis Airbyte 1.0, `docker-compose` n'est plus supporté. La méthode officielle est `abctl`, qui déploie Airbyte dans un cluster Kubernetes local (kind) dans Docker. On garde donc Docker Compose pour PostgreSQL et `abctl` pour Airbyte.
- **Python 3.14** (version système) n'est pas supporté par dbt-core : venv dédié en Python 3.12.
- **Schémas dbt** : la macro `generate_schema_name` est surchargée pour obtenir `staging` / `marts` et non `staging_marts`.
- Airbyte (dans kind) joindra PostgreSQL via `host.docker.internal:5433`.
- **Installation d'abctl** : Homebrew demande d'approuver explicitement le tap tiers `airbytehq/tap` (`brew trust --formula airbytehq/tap/abctl`). La compilation a ensuite échoué (Command Line Tools trop anciens pour macOS 27). Solution : binaire officiel `abctl-v0.30.4-darwin-arm64` des releases GitHub d'Airbyte, empreinte SHA-256 vérifiée contre celle publiée (`f96f68d6…6543`), installé dans `~/.local/bin`.
- **Ressources** : Docker dispose de 8 Go de RAM, d'où `--low-resource-mode`. La télémétrie est désactivée (`DO_NOT_TRACK=1`).

### Vérifications

- `psql` avec `airbyte_loader` : OK.
- `\dn` : les 5 schémas existent avec les bons propriétaires.
- `./scripts/dbt.sh debug` : `All checks passed!`

---

## Étape 1 – Ingestion avec Airbyte (2026-12-03)

### Données reçues

| Source | Fichier | Contenu |
|---|---|---|
| WU La Madeleine (ILAMAD25) | `Weather Underground - La Madeleine, FR.xlsx` | 7 onglets `011024` … `071024`, 1 relevé / 5 min |
| WU Ichtegem (IICHTE19) | `Weather Underground - Ichtegem, BE.xlsx` | idem |
| InfoClimat (4 stations) | `Data_Source1_011024-071024.json` (lien du PDF du sujet, S3 OpenClassrooms) | JSON API open data : `stations`, `metadata`, `hourly` ; 5 → 7 oct. 2024, UTC |
| WU (2 stations), version JSON | `Weather Underground - … .json` | **mêmes données** que les .xlsx (clés `011024`… ; 1 899 et 1 908 relevés, identiques) : non utilisées, conservées dans `data/sources/json/` |

Particularités des exports WU :
- valeurs en **texte avec unité US**, séparées par une espace insécable (`56.8 °F`, `8.2 mph`, `29.48 in`, `0 w/m²`) ;
- **la date n'existe que dans le nom de l'onglet** (`011024` = 01/10/2024) : les lignes ne portent que l'heure locale ;
- une ligne vide sous l'en-tête de chaque onglet.

> **Remplacé le 2026-12-22** : WU ne passe plus par S3 (cf. « Simplification » en fin de journal). Les sections ci-dessous décrivent le premier choix.

### Problème : le connecteur « File » perd la date

Le connecteur Airbyte *File* lit bien tous les onglets d'un `.xlsx`, mais les fusionne dans un seul flux **sans conserver le nom de l'onglet** (vérifié dans le code du connecteur : `reader_options.sheet_name` est ignoré pour les .xlsx). On perdrait la date, ce qui est contraire à « conserver toutes les informations ».

**Solution retenue** :
1. `scripts/split_wu_workbooks.py` découpe chaque classeur en **1 fichier par jour**, sans modifier aucune cellule (reconditionnement du contenant, pas transformation des données) ;
2. les fichiers sont déposés dans un bucket S3 (`greenlab-landing`) sous `weather_underground/<STATION_ID>/<AAAA-MM-JJ>.xlsx` ;
3. le connecteur **Airbyte S3** (format Excel) lit tout le préfixe et ajoute à chaque ligne `_ab_source_file_url` : la station et la date sont conservées.

Avantage supplémentaire : c'est l'architecture cible sur AWS (fichiers déposés sur S3 → Airbyte → RDS).

### Configuration Airbyte (as code : `scripts/airbyte_setup.py`, idempotent)

| Élément | Valeur |
|---|---|
| Source | **S3** v4.17.1, bucket `greenlab-landing`, endpoint `http://host.docker.internal:8333`, auth IAM user (clés dans `.env`) |
| Flux | `wu_observations`, glob `weather_underground/*/*.xlsx`, format Excel, politique de validation `Emit Record` |
| Destination | **PostgreSQL** v3.0.26, `host.docker.internal:5433`, base `greenlab`, schéma **`raw`**, utilisateur `airbyte_loader`, SSL désactivé (local) |
| Mode de synchro | **Incremental – Append** : seuls les fichiers nouveaux ou modifiés sont relus ; aucun écrasement en RAW, les doublons éventuels sont traités dans dbt |
| Fréquence | cron `0 5 * * * ?` (toutes les heures à H+05) |
| Schéma source modifié | `propagate_columns` (nouvelles colonnes ajoutées automatiquement) |

**Justification de la fréquence** : les stations relèvent toutes les 5 à 30 min, mais les fichiers WU sont publiés par jour et InfoClimat est horaire. Une synchro horaire incrémentale ne coûte presque rien (elle ne relit que les nouveaux fichiers) et garantit des données disponibles en moins d'une heure, ce qui suffit pour une prévision de demande J+1. Sur un flux temps réel (API), on descendrait à 15 min.

Pour créer ou mettre à jour la configuration, et lancer une synchronisation :
```bash
.venv/bin/python scripts/airbyte_setup.py --sync
```

### Ajout d'InfoClimat (2026-12-03, après-midi)

Le lien vers le fichier figurait dans la nouvelle version du PDF du sujet (non publié dans le dépôt).

| Élément | Valeur |
|---|---|
| Source | **File** v0.6.1, format `json`, fournisseur HTTPS, URL publique du fichier (S3 OpenClassrooms) |
| Flux | `infoclimat_observations` → `raw.infoclimat_observations` |
| Contenu RAW | **1 ligne = le document complet** : colonnes `status`, `errors`, `data`, `stations`, `metadata`, `hourly` en **JSONB**. Aucune transformation avant ingestion ; le dépliage est fait dans dbt. |
| Mode | **Full refresh – Overwrite** (le connecteur File ne gère pas l'incrémental ; *append* empilerait une copie complète à chaque synchro) |
| Fréquence | même cron horaire (H+05) |
| 1re synchro | job 9 : succeeded, 1 enregistrement, 47 s |

Contenu : 4 stations, dont 3 « static » InfoClimat au pas de **10 min** (Armentières, Bergues, Hazebrouck) et 1 station **synoptique Météo-France** au pas **horaire** (Lille-Lesquin, avec en plus visibilité, nébulosité, neige au sol et temps présent OMM). Unités déjà SI.

### Erreurs rencontrées

| Erreur | Cause | Correction |
|---|---|---|
| `permission denied for database greenlab` (test destination) | le connecteur exécute `CREATE SCHEMA IF NOT EXISTS raw` ; PostgreSQL vérifie le droit CREATE même si le schéma existe | `GRANT CREATE ON DATABASE greenlab TO airbyte_loader` (ajouté au script d'init) |
| Image `minio/minio` introuvable | MinIO ne publie plus d'image Docker | stockage S3 local avec **SeaweedFS** |
| Job 4 (WU) : 692 s au lieu de ~35 s, démarré à 13h11 au lieu de 13h05 | non élucidé ; vraisemblablement la machine en veille (pause déjeuner) | aucune : la synchro a réussi ; à surveiller (alarme de durée en production) |

### Résultat de la 1re synchronisation

- Job 1 : **succeeded**, **3 821 lignes**, **43 s**.
- Table `raw.wu_observations` : colonnes source en texte (`Temperature`, `Dew_Point`, `Speed`, …) + métadonnées Airbyte (`_airbyte_raw_id`, `_airbyte_extracted_at`, `_airbyte_meta`, `_ab_source_file_url`, …).
- Contrôle : 3 835 lignes Excel = 14 en-têtes + 14 lignes vides + **3 807 relevés** (1 899 Ichtegem, 1 908 La Madeleine), aucun doublon `(fichier, heure)`.

---

## Étape 2 – Transformation avec dbt (2026-12-03)

### Organisation en couches

```
raw (Airbyte)               staging (tables)                   intermediate (vues)                    marts (tables)
wu_iichte19, wu_ilamad25 ►  stg_wu__observations         ─┐
infoclimat_observations──►  stg_infoclimat__observations ─┴─►  int_weather__observations_unioned ──►  fct_weather_observations
seed wu_station_metadata►   stg_wu__stations             ─┐                                         dim_date
infoclimat_observations──►  stg_infoclimat__stations     ─┴─►  int_weather__stations_unioned     ──►  dim_weather_stations
                            stg_infoclimat__parameters  (dictionnaire des unités)                     rpt_data_quality_daily
```

### Harmonisation des deux réseaux

| Mesure (marts) | Weather Underground | InfoClimat |
|---|---|---|
| `observed_at_utc` / `observed_at_local` | heure locale + date du fichier → UTC via le fuseau de la station | `dh_utc` (UTC) → heure locale Europe/Paris |
| `temperature_c`, `dew_point_c` | °F → °C | °C |
| `humidity_pct` | % | % |
| `wind_speed_kmh`, `wind_gust_kmh` | mph → km/h | km/h |
| `wind_direction_deg` / `_compass` | rose des vents → degrés | degrés → rose des vents |
| `pressure_hpa` | inHg → hPa | hPa (niveau de la mer) |
| `precip_rate_mm_h`, `precip_accum_mm` | in → mm | – (NULL) |
| `precip_1h_mm`, `precip_3h_mm` | – (NULL) | mm |
| `uv_index`, `solar_radiation_wm2` | ✓ | – (NULL) |
| `visibility_m`, `snow_depth_cm`, `cloud_cover_octas`, `weather_code_wmo` | – (NULL) | ✓ (synop Lille-Lesquin) |

Règle : **une mesure qu'un réseau ne fournit pas reste NULL**, aucune valeur n'est inventée. Toutes les informations des deux sources sont conservées (y compris licence, fournisseur et lien vers la fiche de chaque station InfoClimat dans `dim_weather_stations`, et le dictionnaire des unités dans `stg_infoclimat__parameters`).

Typologie des stations (`station_type`) : `amateur` (WU), `semi-professionnelle` (InfoClimat static), `officielle` (synop Météo-France).

- **staging** : 1 modèle par source. Extraction de la station et de la date depuis le chemin du fichier, retrait des unités, **conversion en unités SI** (°F→°C, mph→km/h, inHg→hPa, in→mm), direction du vent en degrés, horodatage **local + UTC** (fuseau de la station), suppression des lignes vides, dédoublonnage (on garde l'extraction la plus récente).
- **intermediate** : union de tous les réseaux au même format. Pour ajouter InfoClimat, il suffit d'ajouter son modèle de staging à la liste.
- **marts** : schéma en étoile.

### Schéma en étoile

- `fct_weather_observations` : grain = 1 relevé (station × horodatage). Mesures : température, point de rosée, humidité, vent (direction, vitesse, rafale), pression, précipitations (intensité, cumul), UV, rayonnement solaire. Traçabilité : `source_network`, `source_file`, `loaded_at`.
- `dim_weather_stations` : métadonnées des stations, dont celles des stations amateurs fournies par Enzo (seed `wu_station_metadata` : ID, nom, coordonnées, altitude, ville, matériel, logiciel) + fuseau horaire.
- `dim_date` : calendrier (année, mois, semaine ISO, jour, week-end, saison).

### Choix

- Les **métadonnées WU** ne figurent pas dans les exports : elles sont versionnées dans un **seed** dbt (`seeds/wu_station_metadata.csv`).
- **Clés de substitution** (md5) pour les stations et les relevés : deux réseaux pourraient avoir le même identifiant de station.
- L'**altitude** des fiches WU (23, 15) n'a pas d'unité : elle est supposée en mètres, ce qui est cohérent avec la topographie locale.
- Les **heures WU sont locales** (CEST en octobre 2024) : conversion en UTC pour pouvoir croiser les sources.

### Lire les modèles SQL : le Jinja (ajouté le 2026-12-22)

Les fichiers `.sql` du projet contiennent du **SQL et du Jinja**, le langage de modèles de dbt. dbt exécute ce qui est entre `{% %}` ou `{{ }}` et génère du SQL classique, envoyé ensuite à PostgreSQL. Un éditeur configuré pour du SQL pur peut donc souligner ces parties à tort.

| Écriture | Rôle |
|---|---|
| `{{ ref('modele') }}` | désigne un autre modèle : dbt en déduit l'ordre d'exécution et le lineage |
| `{{ source('raw', 'table') }}` | désigne une table brute déclarée dans `_sources.yml` |
| `{% set x = [...] %}` | crée une variable (liste de tables, de colonnes…) |
| `{% for x in liste %}` | répète un bloc de SQL |
| `{{ fahrenheit_to_celsius('col') }}` | appelle une macro du projet (`dbt/macros/`) |

Exemple : `int_weather__stations_unioned` déclare ses 2 tables et ses 19 colonnes, puis boucle sur les tables. SQL généré (abrégé) :

```sql
select station_id, source_network, station_name, … from "greenlab"."staging"."stg_wu__stations"
union all
select station_id, source_network, station_name, … from "greenlab"."staging"."stg_infoclimat__stations"
```

**Pourquoi une boucle** : `union all` associe les colonnes par position. Avec une seule liste, l'ordre est forcément le même des deux côtés. Le SQL généré de chaque modèle est consultable dans `dbt/target/compiled/`.

---

## Étape 3 – Optimisation et sécurisation du schéma (2026-12-03)

### Contraintes (contrats dbt `enforced`, `models/marts/_marts.yml`)

| Table | Contraintes |
|---|---|
| `dim_weather_stations` | PK `station_key`, UNIQUE `(source_network, station_id)`, NOT NULL |
| `dim_date` | PK `date_key`, UNIQUE `date_day` |
| `fct_weather_observations` | PK `observation_key`, UNIQUE `(station_key, observed_at_utc)`, **FK** `station_key` → `dim_weather_stations`, **FK** `date_key` → `dim_date`, NOT NULL |

Le contrat impose aussi le **type de chaque colonne** : un changement de type casse le build au lieu de passer inaperçu.

### Index (configurés dans dbt)

| Index | Origine | Usage |
|---|---|---|
| PK `observation_key` | contrainte | unicité |
| UNIQUE `(station_key, observed_at_utc)` | contrainte | **une station sur une période**, la requête la plus fréquente |
| `date_key` | `config(indexes=…)` | jointure avec `dim_date`, agrégats journaliers |
| `observed_at_utc` | `config(indexes=…)` | toutes stations sur une période |

Un index `(station_key, observed_at_utc)` déclaré en plus de la contrainte UNIQUE a été **retiré** car il faisait doublon (point de vigilance « index inutiles »).

### Mesures (`EXPLAIN ANALYZE`, après `ANALYZE`)

| Requête | Plan | Temps |
|---|---|---|
| 1 station, 1 journée | Bitmap Index Scan sur UNIQUE `(station_key, observed_at_utc)` | **0,09 ms** |
| Moyenne journalière par station (toute la table) | Seq Scan + Hash Join (normal : on lit tout) | **1,3 ms** |
| Toutes stations depuis une date | Bitmap Index Scan sur `observed_at_utc` | **0,10 ms** |

### Sécurité

- 3 comptes au moindre privilège (cf. étape 0). Les Data Scientists reçoivent le rôle `ds_reader` : `SELECT` sur `marts` uniquement, accordé automatiquement par dbt (`+grants`) à chaque reconstruction.
- Aucun secret dans le code : `.env` (ignoré par git) ; `profiles.yml` et `airbyte_setup.py` lisent les variables d'environnement.

Remarque : les noms de contraintes portent un suffixe `__dbt_tmp…` car dbt construit la table sous un nom temporaire avant de la renommer. C'est sans impact.

---

## Étape 4 – Tests de qualité et documentation (2026-12-03)

### Tests (`./scripts/dbt.sh build`) : **81 / 81 OK** (2 réseaux, 6 stations, 4 950 relevés)

| Type | Tests |
|---|---|
| Source | `_airbyte_raw_id` unique et non nul ; `_ab_source_file_url` non nul ; `status = 'OK'` (InfoClimat) ; **fraîcheur** : WU warn > 26 h / erreur > 48 h (fichiers journaliers), InfoClimat warn > 2 h / erreur > 24 h |
| Clés | `unique` / `not_null` sur toutes les clés, `unique_combination_of_columns` (station × horodatage) |
| Relations | `relationships` fait → dimensions (+ FK réelles en base) |
| Valeurs | `accepted_values` (réseau), `accepted_range` sur chaque mesure (température −40…50 °C, humidité 0…100 %, pression 900…1080 hPa, vent ≥ 0, direction 0…360°, UV 0…15, rayonnement 0…1400 W/m², coordonnées) |
| Métier (`tests/business/`) | point de rosée ≤ température (+0,5 °C) ; rafale ≥ vent moyen ; aucun relevé daté après son chargement ; stations dans la zone d'étude ; **trou de plus d'1 h dans une série** (en `warn`) |

### Documentation

- Descriptions des sources, modèles et colonnes dans les fichiers YAML.
- `./scripts/dbt.sh docs generate` puis `./scripts/dbt.sh docs serve --port 8080` : catalogue + **graphe de lineage** (capture à faire pour la présentation).

### Temps d'accessibilité (premier jalon)

Fichier déposé sur S3 → synchro Airbyte **43 s** → `dbt build` **< 1 s** (54 tests compris). Avec la synchro horaire, une donnée est consultable en moins d'1 h 05 après son dépôt.

---

### Reporting qualité et accessibilité (ajouté le 2026-12-03)

- Modèle **`marts.rpt_data_quality_daily`** : par station et par jour, relevés reçus et attendus (selon le pas nominal `observation_interval_min`, ajouté au seed et à `dim_weather_stations`), complétude, plus grand trou, valeurs manquantes par mesure, dernier chargement. Lisible par `ds_reader`.
- Script **`scripts/report_pipeline.py`** → `docs/reporting_pipeline.md` : durée des synchros Airbyte (API), durée et résultats du `dbt build` (`run_results.json`), qualité par station.
- Résultats : complétude **100 %** pour 5 stations sur 6, **99,63 %** pour Ichtegem (7 relevés manquants, plus grand trou 27 min). Aucune valeur manquante sur température, humidité, pression et vitesse du vent.
- Les relevés « attendus » sont comptés au pas nominal de la station **entre le premier et le dernier relevé de sa série** : un fichier qui commence à 02h00 n'est pas compté comme incomplet (correction faite après un premier calcul qui donnait 91,7 % à tort).

**Anomalie analysée (fraîcheur)** : après l'ajout du cron dbt, `dbt source freshness` a levé un WARN sur WU (dernier chargement > 2 h). Les fichiers WU étant journaliers, le seuil de 2 h n'avait pas de sens : seuils ajustés à 26 h / 48 h pour cette source.

**Anomalie analysée (vent)** : la direction du vent est absente sur 7 relevés à Ichtegem et 58 à La Madeleine. Ce n'est pas uniquement un vent nul (vitesse moyenne ~2 km/h sur ces relevés) : la station ne transmet pas de direction quand le vent est faible et variable. Décision : on garde `NULL` (pas d'imputation, qui reviendrait à inventer une direction) et on documente la colonne en conséquence.

---

## Étape 5 – Recherches AWS (2026-12-03)

Document complet : [`docs/etape5_aws.md`](etape5_aws.md). Il couvre le cloud et les types de stockage, la correspondance local → AWS avec un schéma d'architecture, RDS (concepts, Multi-AZ, sauvegardes automatiques 1 à 35 jours, PITR, instantanés, AWS Backup), ECS (Fargate, définition de tâche, ECR, planification EventBridge Scheduler, logs `awslogs`), CloudWatch (métriques et alarmes RDS, Database Insights qui remplace Performance Insights, logs ECS) et la sécurité.

Pour rendre l'étape concrète :
- **`dbt/Dockerfile`** : image d'exécution dbt telle qu'elle serait déployée en tâche ECS Fargate (`dbt source freshness && dbt build`, secrets injectés au lancement). Testée en local : `docker build -t greenlab-dbt:local dbt/` puis `docker run --env-file .env -e POSTGRES_HOST=host.docker.internal greenlab-dbt:local` → **59 / 59 OK**.

---

## Industrialisation : planification (2026-12-03)

Tout tourne **sans intervention manuelle** :

| Composant | Planification | Où c'est défini |
|---|---|---|
| Airbyte – WU et InfoClimat | cron `0 5 * * * ?` (H+05) | `scripts/airbyte_setup.py` (`SCHEDULE`), appliqué par l'API |
| dbt – fraîcheur + `dbt build` (modèles + tests) | `20 * * * *` (H+20) | `dbt/crontab`, exécuté par le conteneur **`greenlab-dbt-scheduler`** (docker compose) |
| dbt – documentation (`dbt docs generate`) | `0 3 * * *` (chaque nuit) | `dbt/crontab` |

- Le conteneur planificateur est construit depuis `dbt/Dockerfile` (cible `scheduler`) : l'image dbt (cible `runner`, celle qu'on déploierait en tâche ECS) + **supercronic** v0.2.51, un cron conçu pour les conteneurs (journalise sur la sortie standard, transmet les variables d'environnement, tourne sans root). Binaire épinglé et **vérifié par SHA-256** au build.
- Le décalage H+05 → H+20 laisse à la synchro Airbyte (≈ 35 s en temps normal) le temps de finir avant la transformation. En production, on chaînerait explicitement « fin de synchro → dbt » (orchestrateur ou webhook Airbyte).
- Journal d'exécution : `docker logs -f greenlab-dbt-scheduler`.
- Preuve : la synchro WU a tourné seule toutes les heures depuis 11h05 (jobs 2 à 7), sans recharger de lignes (incrémental).

---

## Simplification et correction (2026-12-22)

### Weather Underground sans S3

| | Avant | Maintenant |
|---|---|---|
| Fichiers | .xlsx découpés par jour, déposés sur un S3 local | JSON d'origine, lus tels quels en HTTPS (dépôt GitHub public, commit figé) |
| Connecteur | S3, incrémental – append | **File**, full refresh – overwrite (comme InfoClimat) |
| RAW | `wu_observations` | `wu_iichte19`, `wu_ilamad25` : 1 ligne par fichier, 1 colonne JSONB par jour |

**Pourquoi** : le S3 servait à ne pas perdre la date (nom d'onglet ignoré par le connecteur File sur les .xlsx). Les JSON contiennent les mêmes relevés et portent la date dans leurs clés (`011024`) : le S3, son conteneur, l'ancienne table `raw.wu_observations` et le script de découpage ont donc été supprimés. Contrepartie : tout le fichier est relu à chaque synchro (négligeable à ce volume).

### Synchronisation InfoClimat en échec

- **Symptôme** : échecs répétés, puis connexion désactivée (dernier essai le 10/12).
- **Cause** : en mode *overwrite*, Airbyte recrée la table RAW ; PostgreSQL refusait car les **vues** staging de dbt en dépendaient (`cannot drop table … other objects depend on it`).
- **Correction** : la couche staging est matérialisée en **tables** (`dbt_project.yml`). Connexion réactivée ; synchro par-dessus les tables existantes vérifiée sur les 3 sources.

### Regroupement SQL

CTE superflues fusionnées dans les 2 modèles staging d'observations, `dim_date` et `rpt_data_quality_daily` (`distinct on` au lieu de `row_number()`). Les couches ne changent pas.

### Vérifications

Hors colonnes de traçabilité (fichier source, identifiant et date de chargement), contenu identique avant / après : 3 807 relevés WU, 1 143 InfoClimat, 4 950 au total. `dbt build` : 82 / 82 OK. Fraîcheur : 3 / 3 OK.

---

## Reste à faire

- [ ] Étape 6 : présentation (captures Airbyte et lineage dbt, schéma en étoile, logigramme, architecture, reporting qualité et délais), démo de 3 min.
- Note : la nouvelle version du sujet ne demande plus de capture AWS ; l'étape 5 reste une recherche documentaire (`docs/etape5_aws.md`).
