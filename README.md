# Conception et mise en œuvre d’une solution Business Intelligence pour l’analyse des ventes de la marketplace Olist

Projet académique d'informatique décisionnelle — ENSA de Tétouan, filière Sciences des Données, Big Data & IA, 2026–2027.

## Table des matières

- [Présentation du projet](#1-présentation-du-projet)
- [Dataset](#2-présentation-du-dataset)
- [Technologies](#3-technologies-utilisées)
- [Architecture](#4-architecture-globale)
- [Modélisation](#5-étape-1--modélisation-dimensionnelle)
- [ETL](#6-étape-2--construction-du-data-warehouse-et-etl)
- [Analyse](#7-étape-3--analyse-décisionnelle)
- [Power BI](#8-étape-4--tableau-de-bord-power-bi)
- [Machine Learning](#9-défi-machine-learning)
- [Structure](#10-structure-du-projet)
- [Installation](#11-installation-et-exécution)
- [Conclusion](#12-conclusion-et-perspectives)
- [Auteurs](#13-auteurs-du-projet)

## 1. Présentation du projet

Olist est une marketplace brésilienne qui met en relation des vendeurs et des clients. Ce projet transforme ses données transactionnelles en informations utiles au pilotage commercial et opérationnel.

**Problématique :** comment exploiter des données e-commerce dispersées pour suivre les ventes, améliorer la livraison, mesurer la satisfaction et identifier les commandes à risque de mécontentement ?

La solution repose sur un entrepôt dimensionnel PostgreSQL, un processus ETL, neuf analyses SQL, un tableau de bord Power BI et un modèle de classification supervisée.

## 2. Présentation du dataset

Le jeu de données Olist couvre la période 2016–2018. Les neuf fichiers CSV sont disponibles dans [`Data/`](Data/).

| Table source | Description | Lignes |
|---|---|---:|
| `orders` | Commandes et dates du cycle de livraison | 99 441 |
| `order_items` | Articles, prix et frais de port | 112 650 |
| `customers` | Identifiants et localisation des clients | 99 441 |
| `products` | Catégories et caractéristiques des produits | 32 951 |
| `sellers` | Vendeurs et localisation | 3 095 |
| `order_reviews` | Avis et notes | 99 224 |
| `order_payments` | Paiements | 103 886 |
| `geolocation` | Coordonnées géographiques | 1 000 163 |
| `category_translation` | Traduction des catégories | 71 |

Les montants sont exprimés en réal brésilien (BRL). Les volumes correspondent aux références contrôlées par le script ETL.

## 3. Technologies utilisées

| Technologie | Rôle |
|---|---|
| PostgreSQL 16, pgAdmin 4 | Entrepôt, administration et exécution SQL |
| SQL | Création, ETL, contrôles et analyses |
| Draw.io | Modélisation dimensionnelle |
| Power BI Desktop | Restitution interactive |
| Python, Jupyter | Exploration et apprentissage automatique |
| Pandas, NumPy, Matplotlib | Préparation et visualisation des données |
| SQLAlchemy, psycopg2 | Connexion Python à PostgreSQL |
| Scikit-learn | Classification et évaluation |

## 4. Architecture globale

```mermaid
flowchart LR
    A[9 fichiers CSV] --> B[SRC : 9 tables]
    B --> C[STAGING : 8 tables]
    C --> D[DW : 7 tables]
    C --> R[Rejets dans staging]
    D --> E[Analyses SQL]
    D --> F[Vue apprentissage]
    F --> G[Modèles Python]
    G --> H[Scores de mécontentement]
    D --> I[Power BI]
    H --> I
```

La couche `src` conserve les données brutes, `staging` prépare et contrôle les données, et `dw` expose les dimensions et faits destinés à l'analyse. Les scores prédictifs constituent une alimentation complémentaire de Power BI.

## 5. Étape 1 — Modélisation dimensionnelle

Le grain retenu est **un article de commande**, identifié par `(order_id, order_item_id)`. Il permet d'analyser les ventes par produit et vendeur sans perdre le détail transactionnel.

La table centrale `dw.fact_ventes` est reliée à six dimensions :

| Dimension | Rôle |
|---|---|
| `dim_client` | Client réel identifié par `customer_unique_id` |
| `dim_vendeur` | Vendeur |
| `dim_produit` | Produit et catégorie |
| `dim_date` | Achat, livraison réelle et livraison estimée |
| `dim_geographie` | Localisation client et vendeur |
| `dim_statut` | Statut de commande |

Une seule dimension Date est utilisée pour les trois rôles temporels. La dimension géographique est également réutilisée pour les deux localisations.

Les prix et frais de port sont additifs. Les délais, retards et notes sont non additifs : ils sont agrégés après déduplication au grain commande, ou vendeur–commande pour les indicateurs vendeurs. Le CA correspond à la somme des prix hors port, sans filtre de statut dans les analyses SQL ; le panier moyen divise ce CA par le nombre de commandes distinctes.

**Livrables :** [schéma en étoile Draw.io](star_schema/star_schema.drawio) et [justification du modèle](star_schema/Justification_schema_etoile_Olist.pdf).

## 6. Étape 2 — Construction du Data Warehouse et ETL

Les scripts [`creation.sql`](sql/creation.sql) et [`etl.sql`](sql/etl.sql) mettent en place 24 tables : 9 sources, 8 tables de staging (dont les rejets) et 7 tables décisionnelles.

| Anomalie documentée | Nombre | Traitement |
|---|---:|---|
| Commandes sans date réelle de livraison | 2 965 | Conserver NULL pour les durées non calculables |
| Produits sans catégorie | 610 | Libellé `inconnue` |
| Produits avec catégorie non traduite | 13 | Libellé anglais `non_traduite` |
| Commandes avec plusieurs avis | 547 | Retenir le dernier avis selon la date de réponse |
| Écarts de paiement signalés | 303 | Signaler sans modifier les montants |

Les transformations utilisent notamment `DISTINCT`, `LEFT JOIN`, `CASE`, `COALESCE`, `UNION`, `UNACCENT`, les CTE et `DISTINCT ON`. Les clés de substitution sont générées dans staging puis conservées dans dw. Le délai est la différence entre livraison réelle et achat ; le retard décisionnel est la différence positive entre livraison réelle et estimée, en jours calendaires.

### Validation du chargement

| Indicateur | Résultat de référence documenté |
|---|---:|
| Articles lus | 112 650 |
| Articles chargés | 112 650 |
| Articles rejetés | 0 |
| CA source | 13 591 643,70 BRL |
| CA entrepôt | 13 591 643,70 BRL |
| Écart de CA | 0,00 BRL |

Les contrôles intégrés à `etl.sql` permettent de vérifier ces références après exécution. L'égalité attendue est `lignes lues = lignes chargées + lignes rejetées`.

## 7. Étape 3 — Analyse décisionnelle

Le fichier [`analyse.sql`](sql/analyse.sql) regroupe neuf questions métiers. Les résultats ci-dessous sont ceux documentés dans le script et le rapport. La version fournie de Q1 ne génère pas de calendrier mensuel complet, contrairement à son commentaire et au rapport : les mois sans ventes sont absents et `LAG` compare les mois présents.

| Question | Résultat principal |
|---|---|
| Q1 — Évolution mensuelle | Pic en novembre 2017 : 1 010 271,37 BRL, +52,10 % |
| Q2 — Top 10 catégories | 62,36 % du CA total |
| Q3 — CA par État et catégorie | São Paulo : 38,28 % du CA |
| Q4 — Délais et retards par État | São Paulo : 8,70 jours et 4,49 % de retard |
| Q5 — États les moins bien servis | Alagoas : 21,41 % de retard |
| Q6 — Satisfaction et ponctualité | 4,29/5 à temps contre 2,27/5 en retard |
| Q7 — Satisfaction par tranche de retard | 1,70/5 au-delà de sept jours |
| Q8 — Classement régional des vendeurs | 3 095 vendeurs classés |
| Q9 — Vendeurs à surveiller | 7 vendeurs, 80 388,12 BRL de CA cumulé |

Le pic de novembre s'explique principalement par le volume : les commandes passent de 4 568 à 7 451, tandis que le panier moyen diminue de 145,41 à 135,59 BRL. Les résultats logistiques suggèrent de cibler les régions les moins bien servies et les retards prolongés. Les associations entre retard et satisfaction ne démontrent pas de causalité.

## 8. Étape 4 — Tableau de bord Power BI

Le fichier [`olist_dashboard.pbix`](PowerBI_dashboard/olist_dashboard.pbix) contient la restitution décisionnelle. Trois captures illustrent les pages réalisées.

### Direction

Suivi du CA, du taux de retard, du panier moyen et de la note moyenne ; évolution mensuelle et carte du CA par État, avec filtre annuel.

![Tableau de bord Direction](PowerBI_dashboard/imgs/page1_direction.png)

### Pilotage des opérations

Analyse de la satisfaction par tranche de retard et suivi des vendeurs selon leur volume de commandes et leur note moyenne.

![Pilotage des opérations](PowerBI_dashboard/imgs/page2_operation.png)

### Clients à risque

Répartition des classes prédites, taux de risque, filtres par État et catégorie et liste des commandes prioritaires avec leur probabilité.

![Clients à risque](PowerBI_dashboard/imgs/page3_clients_risque.png)

> Les captures représentent des états du tableau de bord, pas nécessairement les agrégats SQL globaux. La page opérations affiche notamment des statuts « Normal » et des valeurs vides dans le tableau de surveillance ; ses filtres et agrégations doivent être vérifiés avant d'en déduire la liste des sept vendeurs identifiés en SQL. Les valeurs par tranche de retard doivent également être rapprochées de Q7. Le modèle Power BI n'a pas été actualisé pour cette documentation.

## 9. Défi Machine Learning

Le notebook [`olist_ML.ipynb`](ML/olist_ML.ipynb) prédit le mécontentement client, défini par une note inférieure ou égale à 2. La vue `dw.v_apprentissage` fournit 95 830 commandes disposant d'une note et d'une date réelle de livraison ; 12,81 % appartiennent à la classe mécontente.

Le découpage chronologique comprend 57 616 observations d'entraînement, 19 134 de validation et 19 080 de test. Le prétraitement combine imputation, encodage One-Hot et pondération équilibrée des classes. Deux modèles sont comparés : Decision Tree et Random Forest.

| Métrique sur le test | Decision Tree | Random Forest |
|---|---:|---:|
| Accuracy | 90,1 % | 89,5 % |
| Précision (classe mécontente) | 47,8 % | 43,7 % |
| Rappel | 25,6 % | 28,5 % |
| F1-score | 33,3 % | 34,5 % |
| Average Precision | 28,4 % | 30,3 % |

Le Random Forest est retenu selon le F1 de validation (54,3 %), avec un seuil de 0,645. Le retard et le délai de livraison figurent parmi les variables prédictives majeures. Le rappel reste limité ; une prédiction systématique de la classe majoritaire atteint déjà 90,34 % d'accuracy sur le test.

Le notebook prépare les scores destinés à `dw.score_mecontentement`. L'export SQL est désactivé par défaut. Les variables de livraison réelle limitent l'utilisation du modèle avant livraison ; de plus, le test ayant été consulté lors d'essais antérieurs, il s'agit d'une évaluation de référence et non d'un test totalement indépendant.

## 10. Structure du projet

```text
Projet_BI/
├── Data/                       # Neuf fichiers CSV Olist
├── ML/
│   └── olist_ML.ipynb
├── PowerBI_dashboard/
│   ├── olist_dashboard.pbix
│   └── imgs/
│       ├── page1_direction.png
│       ├── page2_operation.png
│       └── page3_clients_risque.png
├── Rapport/
│   └── Rapport_BI.pdf
├── sql/
│   ├── creation.sql
│   ├── etl.sql
│   └── analyse.sql
├── star_schema/
│   ├── Justification_schema_etoile_Olist.pdf
│   └── star_schema.drawio
└── README.md
```

Le [rapport académique](Rapport/Rapport_BI.pdf) détaille la modélisation, l'ETL, les analyses et le défi IA. Aucun script d'importation séparé n'est nécessaire : les instructions `COPY` figurent dans `etl.sql`.

## 11. Installation et exécution

### Prérequis

PostgreSQL 16 avec `psql` ou pgAdmin 4, Python avec Jupyter, Power BI Desktop pour la restitution et Draw.io pour consulter le modèle.

### Récupération du projet

```bash
git clone https://github.com/mohamederrahmouni/Olist-Marketplace-BI.git
cd Olist-Marketplace-BI
```

### Création de la base

Depuis une connexion à la base `postgres`, exécuter séparément :

```sql
CREATE DATABASE olist_dw;
```

**Attention :** le script fourni contient aussi `CREATE DATABASE olist_dw;` après `BEGIN;`, ce qui est interdit dans PostgreSQL. Il contient également des `DROP SCHEMA ... CASCADE`. Utiliser une base dédiée vide et retirer uniquement cette instruction `CREATE DATABASE` d'une copie de travail du script avant de l'exécuter dans `olist_dw`. Ne pas lancer le script sur une base contenant des données à conserver.

### Importation et chargement

Dans une copie de travail de `etl.sql`, remplacer les neuf chemins `C:/bi/archive/` par le chemin absolu du dossier `Data/`, accessible au serveur PostgreSQL. `COPY` lit côté serveur ; les droits de lecture et les privilèges PostgreSQL doivent être adaptés. L'extension `unaccent` doit être disponible.

Depuis la racine du dépôt, après avoir enregistré les copies adaptées sous `creation_local.sql` et `etl_local.sql` :

```bash
psql -U postgres -d olist_dw -v ON_ERROR_STOP=1 -c 'CREATE EXTENSION IF NOT EXISTS unaccent;'
psql -U postgres -d olist_dw -v ON_ERROR_STOP=1 -f creation_local.sql
psql -U postgres -d olist_dw -v ON_ERROR_STOP=1 -f etl_local.sql
psql -U postgres -d olist_dw -v ON_ERROR_STOP=1 -f sql/analyse.sql
```

Dans pgAdmin, ouvrir le Query Tool de `olist_dw` et exécuter les mêmes scripts dans cet ordre, en retirant de la copie de travail de `analyse.sql` la méta-commande `\set ON_ERROR_STOP on`, réservée à `psql`. Vérifier les résultats des contrôles en fin d'ETL. Ne pas relancer le chargement sur des tables déjà alimentées sans préparation préalable.

### Machine Learning

```bash
python -m pip install jupyter numpy pandas matplotlib sqlalchemy psycopg2-binary scikit-learn
jupyter notebook ML/olist_ML.ipynb
```

Adapter si nécessaire les paramètres de connexion (`localhost`, port `5432`, utilisateur `postgres`, base `olist_dw`), saisir le mot de passe à l'invite et exécuter les cellules dans l'ordre. Pour alimenter Power BI avec de nouveaux scores, décommenter explicitement l'instruction `score.to_sql(...)` après vérification : elle remplace la table de scores existante.

### Power BI

Ouvrir `PowerBI_dashboard/olist_dashboard.pbix` dans Power BI Desktop. Adapter les paramètres de source et les identifiants PostgreSQL si nécessaire, vérifier la disponibilité de la table de scores, puis actualiser les données. Contrôler les filtres et les mesures par rapport aux résultats SQL avant utilisation.

Les commandes ci-dessus sont une procédure proposée à partir des fichiers fournis ; elles n'ont pas été exécutées sur un serveur PostgreSQL lors de la rédaction du README.

## 12. Conclusion et perspectives

Le projet relie données transactionnelles, modélisation dimensionnelle, ETL, analyse SQL, visualisation et classification supervisée. Il permet de mieux comprendre les performances commerciales et les difficultés logistiques, et propose un outil complémentaire de priorisation des commandes à risque.

Les perspectives comprennent l'automatisation du chargement, la validation des mesures Power BI, l'amélioration du rappel du modèle et une prédiction plus précoce utilisant uniquement les variables disponibles au moment de la décision.

## 13. Auteurs du projet

- Hazem Douzi
- Mohamed Errahmouni
- Ayoub El-moujahid
- Meryem Nounah

**Encadrante :** Mme Nisrine EL AYAT  
**Établissement :** École Nationale des Sciences Appliquées de Tétouan — Université Abdelmalek Essaâdi  
**Année universitaire :** 2026–2027
