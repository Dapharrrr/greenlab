# Étape 5 – Recherche : la plateforme de données GreenLab sur AWS

> Objectif : comprendre comment la solution montée en local (Docker) est déployée chez GreenLab sur AWS, et savoir justifier les choix d'hébergement, de sauvegarde et de supervision. Aucun déploiement cloud n'est demandé.
> Recherches effectuées le 3 décembre 2026 dans la documentation AWS officielle (sources en fin de document).

---

## 1. Le cloud en deux mots

Le **cloud computing** consiste à louer à la demande des ressources informatiques (serveurs, stockage, bases de données) chez un fournisseur, au lieu d'acheter et d'exploiter ses propres machines. On paie à l'usage et on augmente ou réduit la capacité en quelques minutes.

On distingue trois niveaux de service :

| Modèle | Ce que gère AWS | Ce que gère GreenLab | Exemple dans notre projet |
|---|---|---|---|
| **IaaS** (Infrastructure) | matériel, réseau, virtualisation | OS, logiciels, données | EC2 (serveur Airbyte) |
| **PaaS / service managé** | + OS, moteur, sauvegardes, correctifs | schéma, données, requêtes | **RDS** (PostgreSQL), **ECS Fargate** (exécution de dbt) |
| **SaaS** | tout | utilisation | Airbyte Cloud (alternative) |

Plus on monte, moins on a d'exploitation à faire, au prix d'un peu moins de contrôle.

**Le stockage dans le cloud** prend trois formes :
- **objet** (Amazon **S3**) : fichiers adressés par une clé, durabilité très élevée, coût faible. Sur AWS, ce serait notre zone d'atterrissage des fichiers sources ;
- **bloc** (Amazon EBS) : disques attachés à un serveur. RDS l'utilise sous le capot ;
- **fichier** (Amazon EFS) : système de fichiers partagé entre plusieurs serveurs.

---

## 2. Correspondance entre l'installation locale et AWS

| Rôle | En local (TP) | Sur AWS (GreenLab) |
|---|---|---|
| Zone d'atterrissage des fichiers sources | aucune : Airbyte lit les fichiers directement en HTTPS | **Amazon S3** |
| Ingestion | Airbyte via `abctl` (Kubernetes kind dans Docker) | **Airbyte sur EC2** (`abctl`) ou sur **EKS** (chart Helm) |
| Base analytique | PostgreSQL 16 dans Docker | **Amazon RDS for PostgreSQL** |
| Transformations | conteneur `greenlab-dbt-scheduler` (cron H+20, même image dbt) | **Tâche ECS Fargate planifiée** (image dbt stockée dans **ECR**, déclenchée par **EventBridge Scheduler**) |
| Secrets | fichier `.env` | **AWS Secrets Manager** |
| Logs et métriques | sortie console, UI Airbyte | **Amazon CloudWatch** (Logs, Metrics, Alarms, Database Insights) |
| Consommation | psql / client SQL | **SageMaker** dans le même VPC, rôle lecture seule `ds_reader` |

```mermaid
flowchart LR
    subgraph Sources
        IC[InfoClimat]
        WU[Weather Underground]
    end
    subgraph AWS["AWS – VPC GreenLab"]
        S3[(Amazon S3<br/>zone d'atterrissage)]
        AB[Airbyte<br/>EC2 / EKS]
        RDS[(Amazon RDS<br/>PostgreSQL<br/>raw · staging · marts)]
        EB[EventBridge<br/>Scheduler]
        ECS[ECS Fargate<br/>tâche dbt build]
        ECR[(ECR<br/>image dbt)]
        SM[Secrets Manager]
        CW[CloudWatch<br/>Logs · Metrics · Alarms]
        SNS[SNS<br/>alertes e-mail]
        SG[SageMaker]
    end
    IC --> S3
    WU --> S3
    S3 --> AB --> RDS
    EB -->|cron| ECS
    ECR --> ECS
    SM --> AB
    SM --> ECS
    ECS -->|dbt build + tests| RDS
    RDS -->|marts, lecture seule| SG
    AB -.logs.-> CW
    ECS -.logs awslogs.-> CW
    RDS -.métriques, logs.-> CW
    CW -->|alarme| SNS
```

---

## 3. Amazon RDS (Relational Database Service)

### Ce que c'est

RDS est un **service de base de données relationnelle managé**. On choisit le moteur (PostgreSQL, MySQL, MariaDB, Oracle, SQL Server, Db2), une classe d'instance et un stockage, et AWS se charge de l'installation, des correctifs, des sauvegardes, de la haute disponibilité et de la supervision de base. Notre projet dbt fonctionne tel quel sur RDS PostgreSQL : seuls l'hôte et les identifiants changent dans `profiles.yml`.

### Notions clés

| Notion | Description | Intérêt pour GreenLab |
|---|---|---|
| **Classe d'instance** | CPU/RAM (ex. `db.t4g` burstable, `db.m7g` usage général, `db.r7g` mémoire) | volume modeste : une petite classe suffit au départ et peut être agrandie sans réinstaller |
| **Stockage** | SSD `gp3` (ou `io2` pour des IOPS garanties), **autoscaling** du stockage | la base grossit à chaque relevé : l'autoscaling évite la saturation du disque |
| **Multi-AZ** | réplique synchrone dans une 2ᵉ zone de disponibilité, bascule automatique | continuité de service pour les Data Scientists et pour les syncs |
| **Réplicas en lecture** | copies asynchrones en lecture seule | isoler les requêtes lourdes de SageMaker de l'ingestion |
| **Groupe de paramètres** | équivalent de `postgresql.conf` | ex. `rds.force_ssl = 1`, journalisation des requêtes lentes |
| **Sécurité** | VPC privé, groupes de sécurité, chiffrement KMS au repos, TLS en transit, authentification IAM possible | la base n'est pas exposée sur Internet ; seuls Airbyte, ECS et SageMaker y accèdent |

### Sauvegardes

| Mécanisme | Fonctionnement | Rétention |
|---|---|---|
| **Sauvegardes automatiques** | instantané quotidien pendant la fenêtre de sauvegarde + journaux de transactions | **1 à 35 jours** (0 = désactivé) |
| **Restauration à un instant donné (PITR)** | restaure l'état de la base à n'importe quel moment de la période de rétention | dans la période de rétention |
| **Instantanés manuels** | pris à la demande (ex. avant une migration de schéma) | conservés jusqu'à suppression |
| **AWS Backup** | plans de sauvegarde centralisés (multi-services, copie inter-régions / inter-comptes) | selon le plan |
| **Sauvegardes automatiques inter-régions** | réplication des sauvegardes dans une autre région (reprise après sinistre) | configurable |
| **Export d'instantané vers S3** | export au format Parquet | archivage long terme bon marché |

Une restauration crée **toujours une nouvelle instance** : l'originale reste intacte, ce qui permet de comparer avant de basculer.

**Proposition pour GreenLab** : rétention de **7 à 14 jours** avec PITR, instantané manuel avant chaque évolution majeure du schéma dbt, et plan AWS Backup mensuel avec copie dans une autre région. Les données RAW restent par ailleurs rejouables depuis S3 : en dernier recours, on peut reconstruire `marts` avec `dbt build`.

---

## 4. Amazon ECS (Elastic Container Service)

### Ce que c'est

ECS est l'**orchestrateur de conteneurs Docker d'AWS**. On décrit un conteneur dans une *définition de tâche* et ECS se charge de le lancer, de le surveiller et de le relancer.

### Vocabulaire

| Terme | Définition | Pour dbt chez GreenLab |
|---|---|---|
| **Cluster** | regroupement logique où tournent les tâches | `greenlab-data` |
| **Définition de tâche** | « recette » JSON : image, CPU/mémoire, variables, secrets, rôles IAM, logs | image `greenlab-dbt`, commande `dbt build`, secrets RDS lus dans Secrets Manager |
| **Tâche** | une exécution d'une définition de tâche | un run de `dbt build` (quelques secondes à quelques minutes, puis arrêt) |
| **Service** | maintient N tâches en permanence (applications longues) | pas nécessaire pour dbt (traitement par lots) |
| **Amazon ECR** | registre privé d'images Docker | stocke l'image dbt construite à partir du dépôt git |
| **Rôle d'exécution / rôle de tâche** | droits d'ECS pour tirer l'image, lire les secrets et écrire les logs / droits du code lui-même | principe du moindre privilège |

### Modes de lancement

| Mode | Principe | Quand l'utiliser |
|---|---|---|
| **Fargate** (serverless) | pas de serveur à gérer, facturation à la seconde du CPU/mémoire utilisés | **recommandé pour dbt** : tâche courte et périodique, on ne paie que la durée du run |
| **EC2** | les tâches tournent sur des instances qu'on gère | charges permanentes et importantes, besoin de GPU, optimisation fine du coût |
| **ECS Managed Instances** | instances EC2 provisionnées et maintenues par AWS | compromis entre les deux |

### Planification de dbt

1. L'image dbt (projet `dbt/` + `dbt-postgres`) est construite et poussée dans **ECR**, idéalement par la CI à chaque fusion sur `main`.
2. **Amazon EventBridge Scheduler** déclenche la tâche Fargate selon un cron, par exemple chaque heure à H+20, après la synchronisation Airbyte de H+05.
3. La tâche lance `dbt source freshness && dbt build`. Un test en échec rend le code de sortie non nul : la tâche est marquée en échec et une alarme se déclenche.
4. Les **logs** partent dans **CloudWatch Logs** via le pilote `awslogs` déclaré dans la définition de tâche (groupe de logs `/ecs/greenlab-dbt`).

Point de vigilance : EventBridge Scheduler lance une nouvelle tâche à chaque échéance, même si la précédente n'est pas terminée. L'intervalle doit donc rester bien supérieur à la durée d'un `dbt build`, ou il faut passer par un orchestrateur (Step Functions, Airflow/MWAA, Dagster) pour enchaîner explicitement « sync Airbyte terminée → dbt build ».

Pour Airbyte lui-même, la documentation officielle prévoit un déploiement **Kubernetes** (Amazon **EKS** avec le chart Helm) ou une **instance EC2** avec `abctl`. Il n'est pas packagé pour ECS.

---

## 5. Surveillance avec Amazon CloudWatch

CloudWatch centralise **métriques**, **logs**, **alarmes** et **tableaux de bord** de tous les services AWS.

### Ce qu'on surveille

| Composant | Signal CloudWatch | Seuil d'alarme proposé |
|---|---|---|
| RDS | `CPUUtilization` | > 80 % pendant 15 min |
| RDS | `FreeStorageSpace` | < 10 % du stockage alloué |
| RDS | `DatabaseConnections` | proche de `max_connections` |
| RDS | `FreeableMemory`, `ReadLatency` / `WriteLatency` | dérive durable |
| RDS | `ReplicaLag` (si réplica) | > quelques minutes |
| RDS | événements RDS (bascule, sauvegarde échouée, maintenance) | abonnement aux événements → SNS |
| ECS / dbt | logs `/ecs/greenlab-dbt` + filtre de métrique sur `ERROR` / `FAIL` | ≥ 1 |
| ECS / dbt | tâche arrêtée avec un code de sortie non nul (événement EventBridge) | ≥ 1 |
| EventBridge Scheduler | `TargetErrorCount`, `InvocationDroppedCount` | ≥ 1 |
| Airbyte | logs applicatifs, échec de job (webhook de notification Airbyte) | ≥ 1 |
| Données | fraîcheur `dbt source freshness` (déjà en place : warn > 2 h, erreur > 24 h) | erreur |

Les alarmes publient sur un sujet **SNS** (e-mail, Slack…) : l'équipe Data est prévenue avant les Data Scientists.

### Outils CloudWatch utiles pour RDS

- **Métriques standard RDS** : gratuites, au pas de 1 minute.
- **Enhanced Monitoring** : métriques système (processus, mémoire, I/O) jusqu'à la seconde, via un agent sur l'instance.
- **CloudWatch Database Insights** : remplace l'interface **Performance Insights**, en fin de vie en 2026 ; l'API reste disponible. Il montre la charge de la base, les requêtes SQL les plus coûteuses et les attentes. Le mode *Standard* garde l'historique 7 jours ; le mode *Advanced* va jusqu'à 15 mois, avec plans d'exécution et analyse guidée.
- **Export des logs PostgreSQL** vers CloudWatch Logs, par exemple les requêtes lentes avec `log_min_duration_statement`.
- **Tableau de bord CloudWatch** « GreenLab Data » : santé de RDS, durée et statut des runs dbt, fraîcheur des données.

---

## 6. Sécurité de la plateforme (synthèse)

- **Réseau** : RDS, ECS et Airbyte dans des sous-réseaux **privés** du VPC ; groupes de sécurité limitant le port 5432 aux seuls Airbyte, ECS et SageMaker.
- **Identités** : rôles IAM dédiés par composant ; comptes PostgreSQL séparés, déjà en place en local (`airbyte_loader`, `dbt_transformer`, `ds_reader`).
- **Secrets** : AWS Secrets Manager (rotation automatique possible des mots de passe RDS), injectés dans ECS et Airbyte. Aucun secret dans git.
- **Chiffrement** : KMS au repos (RDS, S3, sauvegardes), TLS en transit (`rds.force_ssl`).
- **Traçabilité** : AWS CloudTrail journalise les actions sur l'infrastructure.

---

## Sources

- [Amazon RDS for PostgreSQL](https://aws.amazon.com/rds/postgresql/)
- [Backing up and restoring your Amazon RDS DB instance](https://docs.aws.amazon.com/AmazonRDS/latest/gettingstartedguide/managing-backup-restore.html)
- [Introduction to backups – Amazon RDS](https://docs.aws.amazon.com/AmazonRDS/latest/UserGuide/USER_WorkingWithAutomatedBackups.html)
- [Retaining automated backups – Amazon RDS](https://docs.aws.amazon.com/AmazonRDS/latest/UserGuide/USER_WorkingWithAutomatedBackups.Retaining.html)
- [Amazon RDS backups – AWS Backup](https://docs.aws.amazon.com/aws-backup/latest/devguide/rds-backup.html)
- [Backup and recovery for Amazon RDS – AWS Prescriptive Guidance](https://docs.aws.amazon.com/prescriptive-guidance/latest/backup-recovery/rds.html)
- [Monitoring DB load with Performance Insights](https://docs.aws.amazon.com/AmazonRDS/latest/UserGuide/USER_PerfInsights.html)
- [CloudWatch Database Insights](https://docs.aws.amazon.com/AmazonCloudWatch/latest/monitoring/Database-Insights.html)
- [Using Amazon EventBridge Scheduler to schedule Amazon ECS tasks](https://docs.aws.amazon.com/AmazonECS/latest/developerguide/tasks-scheduled-eventbridge-scheduler.html)
- [Schedule your containers on Amazon ECS](https://docs.aws.amazon.com/AmazonECS/latest/developerguide/task-lifecycle.html)
- [Send Amazon ECS logs to CloudWatch](https://docs.aws.amazon.com/AmazonECS/latest/developerguide/using_awslogs.html)
- [Amazon ECS container logs for EC2 and Fargate – AWS Prescriptive Guidance](https://docs.aws.amazon.com/prescriptive-guidance/latest/implementing-logging-monitoring-cloudwatch/ec2-fargate-logs.html)
- [Troubleshooting ECS scheduled tasks – AWS re:Post](https://repost.aws/knowledge-center/ecs-scheduled-task-issues)
