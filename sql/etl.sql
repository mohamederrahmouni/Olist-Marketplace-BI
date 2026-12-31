-- OLIST - ETAPE 2 - ALIMENTATION DE L ENTREPOT - PostgreSQL 16
-- 9 tables SRC -> 8 tables STAGING -> 7 tables DW.
-- Executer dans la nouvelle base olist_bi_final APRES creation_finale.sql.
-- Ce script est prevu pour une base fraichement creee. Aucun DROP ni TRUNCATE.
-- Si les SRC sont deja importees, executer seulement de BEGIN; a COMMIT;
-- en omettant les 9 instructions COPY.
-- En cas d'erreur : ROLLBACK; corriger, puis relancer le chargement.
BEGIN;

-- =============================================================
-- 1. IMPORTER LES 9 CSV DANS SRC (Q2).
-- Adapter les chemins si besoin. COPY lit les fichiers cote serveur.
-- =============================================================
COPY src.orders
FROM 'C:/bi/archive/olist_orders_dataset.csv'
WITH (FORMAT CSV, HEADER TRUE, DELIMITER ',', ENCODING 'UTF8');

COPY src.order_items
FROM 'C:/bi/archive/olist_order_items_dataset.csv'
WITH (FORMAT CSV, HEADER TRUE, DELIMITER ',', ENCODING 'UTF8');

COPY src.customers
FROM 'C:/bi/archive/olist_customers_dataset.csv'
WITH (FORMAT CSV, HEADER TRUE, DELIMITER ',', ENCODING 'UTF8');

COPY src.products
FROM 'C:/bi/archive/olist_products_dataset.csv'
WITH (FORMAT CSV, HEADER TRUE, DELIMITER ',', ENCODING 'UTF8');

COPY src.sellers
FROM 'C:/bi/archive/olist_sellers_dataset.csv'
WITH (FORMAT CSV, HEADER TRUE, DELIMITER ',', ENCODING 'UTF8');

COPY src.order_reviews
FROM 'C:/bi/archive/olist_order_reviews_dataset.csv'
WITH (FORMAT CSV, HEADER TRUE, DELIMITER ',', ENCODING 'UTF8');

COPY src.order_payments
FROM 'C:/bi/archive/olist_order_payments_dataset.csv'
WITH (FORMAT CSV, HEADER TRUE, DELIMITER ',', ENCODING 'UTF8');

COPY src.geolocation
FROM 'C:/bi/archive/olist_geolocation_dataset.csv'
WITH (FORMAT CSV, HEADER TRUE, DELIMITER ',', ENCODING 'UTF8');

COPY src.category_translation
FROM 'C:/bi/archive/product_category_name_translation.csv'
WITH (FORMAT CSV, HEADER TRUE, DELIMITER ',', ENCODING 'UTF8');

-- Pour ce jeu Olist complet, verifier les volumes de reference.
-- Ce verrou evite notamment de charger deux fois un fichier CSV.
DO $sources$
BEGIN
    IF (SELECT COUNT(*) FROM src.orders) <> 99441
       OR (SELECT COUNT(*) FROM src.order_items) <> 112650
       OR (SELECT COUNT(*) FROM src.customers) <> 99441
       OR (SELECT COUNT(*) FROM src.products) <> 32951
       OR (SELECT COUNT(*) FROM src.sellers) <> 3095
       OR (SELECT COUNT(*) FROM src.order_reviews) <> 99224
       OR (SELECT COUNT(*) FROM src.order_payments) <> 103886
       OR (SELECT COUNT(*) FROM src.geolocation) <> 1000163
       OR (SELECT COUNT(*) FROM src.category_translation) <> 71
    THEN
        RAISE EXCEPTION 'Nombre de lignes SRC non conforme au dataset Olist complet. Verifier les imports.';
    END IF;
END;
$sources$;

-- =============================================================
-- 2. PREPARER LES SIX DIMENSIONS DANS STAGING.
-- =============================================================
-- 2.1 Un client reel : customer_unique_id distinct.
INSERT INTO staging.dim_client (customer_unique_id)
SELECT DISTINCT customer_unique_id FROM src.customers
WHERE customer_unique_id IS NOT NULL AND TRIM(customer_unique_id) <> ''
ORDER BY customer_unique_id;

-- 2.2 Un vendeur.
INSERT INTO staging.dim_vendeur (seller_id)
SELECT DISTINCT seller_id FROM src.sellers
WHERE TRIM(seller_id) <> ''
ORDER BY seller_id;

-- 2.3 Un produit. Garder les categories portugaises, traduire par jointure.
-- 610 produits : inconnue. Deux categories / 13 produits : non_traduite.
-- Le dictionnaire source est unique sur les deux champs dans le dataset.
-- Le GROUP BY ici garantit une seule traduction par categorie.
INSERT INTO staging.dim_produit
    (produit_id, categorie_portugais, categorie_anglais, poids_g,
     longueur_cm, hauteur_cm, largeur_cm, nom_longueur, description_longueur,
     nbre_photos)
WITH traductions AS (
    SELECT product_category_name,
           MIN(product_category_name_english) AS categorie_anglais
    FROM src.category_translation
    GROUP BY product_category_name
)
SELECT p.product_id,
       COALESCE(p.product_category_name, 'inconnue'),
       CASE
           WHEN p.product_category_name IS NULL THEN 'inconnue'
           ELSE COALESCE(t.categorie_anglais, 'non_traduite')
       END,
       p.product_weight_g, p.product_length_cm, p.product_height_cm,
       p.product_width_cm, p.product_name_lenght, p.product_description_lenght,
       p.product_photos_qty
FROM src.products p
LEFT JOIN traductions t ON p.product_category_name = t.product_category_name
WHERE p.product_id IS NOT NULL AND TRIM(p.product_id) <> ''
ORDER BY p.product_id;

-- 2.4 Une dimension date partagee par les trois roles.
-- Stockage direct : uniquement les dates distinctes presentes dans les
-- commandes (achat, livraison reelle, estimation). Pas de generate_series.
INSERT INTO staging.dim_date (date_complet, jour, mois, trimestre, annee)
WITH dates_evenements AS (
    SELECT order_purchase_timestamp::DATE AS date_complet FROM src.orders
    UNION
    SELECT order_delivered_customer_date::DATE FROM src.orders
    UNION
    SELECT order_estimated_delivery_date::DATE FROM src.orders
)
SELECT date_complet,
       EXTRACT(DAY FROM date_complet)::INTEGER,
       EXTRACT(MONTH FROM date_complet)::INTEGER,
       EXTRACT(QUARTER FROM date_complet)::INTEGER,
       EXTRACT(YEAR FROM date_complet)::INTEGER
FROM dates_evenements
WHERE date_complet IS NOT NULL
ORDER BY date_complet;

-- 2.5 Un statut de commande.
INSERT INTO staging.dim_statut (statut_commande)
SELECT DISTINCT order_status FROM src.orders
WHERE order_status IS NOT NULL AND TRIM(order_status) <> ''
ORDER BY order_status;

-- 2.6 Une localisation (code postal, ville, Etat).
-- Les localisations et coordonnees sont calculees dans deux CTE.
INSERT INTO staging.dim_geographie (code_postal, latitude, longitude, ville, etat)
WITH localisations AS (
    SELECT customer_zip_code_prefix AS code_postal,
           UNACCENT(LOWER(TRIM(customer_city))) AS ville,
           UPPER(TRIM(customer_state)) AS etat
    FROM src.customers
    UNION
    SELECT seller_zip_code_prefix,
           UNACCENT(LOWER(TRIM(seller_city))),
           UPPER(TRIM(seller_state))
    FROM src.sellers
),
coordonnees AS (
    SELECT geolocation_zip_code_prefix AS code_postal,
           UNACCENT(LOWER(TRIM(geolocation_city))) AS ville,
           UPPER(TRIM(geolocation_state)) AS etat,
           AVG(geolocation_lat) AS latitude,
           AVG(geolocation_lng) AS longitude
    FROM src.geolocation
    WHERE geolocation_zip_code_prefix IS NOT NULL
      AND geolocation_city IS NOT NULL AND geolocation_state IS NOT NULL
    GROUP BY 1, 2, 3
)
SELECT l.code_postal, c.latitude, c.longitude, l.ville, l.etat
FROM localisations l
LEFT JOIN coordonnees c
       ON l.code_postal = c.code_postal
      AND l.ville = c.ville AND l.etat = c.etat
WHERE l.code_postal IS NOT NULL AND l.ville IS NOT NULL AND l.etat IS NOT NULL
ORDER BY l.code_postal, l.ville, l.etat;

-- =============================================================
-- 3. PREPARER, CONTROLER ET REPARTIR LES VENTES DANS STAGING.
-- =============================================================
-- Une seule instruction WITH calcule le jeu commun de lignes.
-- Les CTE commandes, avis, articles, ventes_preparees et
-- ventes_controlees n'existent que pendant cette instruction.
-- Les INSERT des deux dernieres CTE ont des cibles distinctes.
-- RETURNING permet au SELECT final de compter les lignes inserees.
-- Les mesures NULL (date reelle, note) sont autorisees.
-- LEFT JOIN conserve les articles dont une reference est absente.
-- ROW_NUMBER numerote les lignes lues, meme si un grain est duplique.
-- Une jointure qui multiplie les lignes doit faire echouer la conservation
-- du nombre de lignes ou la PK des rejets : elle n'est jamais acceptee.
WITH commandes AS (
    SELECT order_id, customer_id, order_status,
           order_purchase_timestamp::DATE AS date_achat,
           order_delivered_customer_date::DATE AS date_livraison,
           order_estimated_delivery_date::DATE AS date_estimee,
           order_delivered_customer_date::DATE
               - order_purchase_timestamp::DATE AS delai_livraison,
           CASE
               WHEN order_delivered_customer_date::DATE
                    < order_estimated_delivery_date::DATE THEN 0
               ELSE order_delivered_customer_date::DATE
                    - order_estimated_delivery_date::DATE
           END AS retard
    FROM src.orders
),
-- Regle des avis : la derniere date de reponse connue.
-- review_id et review_score departagent d'eventuelles egalites.
avis AS (
    SELECT DISTINCT ON (order_id)
           order_id, review_id, review_score AS note, review_answer_timestamp
    FROM src.order_reviews
    WHERE order_id IS NOT NULL
    ORDER BY order_id, review_answer_timestamp DESC NULLS LAST,
             review_id, review_score
),
articles AS (
    SELECT ROW_NUMBER() OVER (ORDER BY order_id, order_item_id) AS article_lu_key,
           order_id, order_item_id, product_id, seller_id, price, freight_value
    FROM src.order_items
),
ventes_preparees AS (
    SELECT i.article_lu_key, i.order_id, i.order_item_id,
           da.date_key AS date_achat_key,
           dl.date_key AS date_livraison_key,
           de.date_key AS date_estimee_key,
           dc.client_key, dv.vendeur_key, dp.produit_key,
           gc.geo_key AS geo_client_key, gv.geo_key AS geo_vendeur_key,
           ds.statut_key, i.price AS prix, i.freight_value AS frais_port,
           o.delai_livraison, o.retard, a.note
    FROM articles i
    LEFT JOIN commandes o ON i.order_id = o.order_id
    LEFT JOIN src.customers c ON o.customer_id = c.customer_id
    LEFT JOIN src.sellers v ON i.seller_id = v.seller_id
    LEFT JOIN staging.dim_client dc ON c.customer_unique_id = dc.customer_unique_id
    LEFT JOIN staging.dim_vendeur dv ON i.seller_id = dv.seller_id
    LEFT JOIN staging.dim_produit dp ON i.product_id = dp.produit_id
    LEFT JOIN staging.dim_date da ON o.date_achat = da.date_complet
    LEFT JOIN staging.dim_date dl ON o.date_livraison = dl.date_complet
    LEFT JOIN staging.dim_date de ON o.date_estimee = de.date_complet
    LEFT JOIN staging.dim_statut ds ON o.order_status = ds.statut_commande
    LEFT JOIN staging.dim_geographie gc
           ON c.customer_zip_code_prefix = gc.code_postal
          AND UNACCENT(LOWER(TRIM(c.customer_city))) = gc.ville
          AND UPPER(TRIM(c.customer_state)) = gc.etat
    LEFT JOIN staging.dim_geographie gv
           ON v.seller_zip_code_prefix = gv.code_postal
          AND UNACCENT(LOWER(TRIM(v.seller_city))) = gv.ville
          AND UPPER(TRIM(v.seller_state)) = gv.etat
    LEFT JOIN avis a ON i.order_id = a.order_id
),
-- NULL = ligne valide ; sinon le premier motif est conserve.
ventes_controlees AS (
    SELECT p.*,
           CASE
               WHEN order_id IS NULL OR TRIM(order_id) = ''
                    THEN 'Identifiant commande manquant'
               WHEN order_item_id IS NULL OR order_item_id <= 0
                    THEN 'Identifiant article invalide'
               WHEN COUNT(*) OVER (PARTITION BY order_id, order_item_id) > 1
                    THEN 'Doublon de ligne de commande'
               WHEN client_key IS NULL THEN 'Client introuvable'
               WHEN vendeur_key IS NULL THEN 'Vendeur introuvable'
               WHEN produit_key IS NULL THEN 'Produit introuvable'
               WHEN geo_client_key IS NULL THEN 'Geographie client introuvable'
               WHEN geo_vendeur_key IS NULL THEN 'Geographie vendeur introuvable'
               WHEN statut_key IS NULL THEN 'Statut introuvable'
               WHEN date_achat_key IS NULL THEN 'Date achat manquante'
               WHEN date_estimee_key IS NULL THEN 'Date estimee manquante'
               WHEN date_livraison_key IS NULL
                    AND (delai_livraison IS NOT NULL OR retard IS NOT NULL)
                    THEN 'Date livraison introuvable'
               WHEN prix IS NULL OR prix < 0 THEN 'Prix invalide'
               WHEN frais_port IS NULL OR frais_port < 0 THEN 'Frais de port invalides'
               WHEN delai_livraison < 0 THEN 'Delai de livraison negatif'
               WHEN retard < 0 THEN 'Retard negatif apres transformation'
               WHEN note IS NOT NULL AND note NOT BETWEEN 1 AND 5 THEN 'Note invalide'
                ELSE NULL
        END AS motif_rejet
FROM ventes_preparees p
),
rejets AS (
    INSERT INTO staging.rejets_ventes (
        article_lu_key, order_id, order_item_id,
        date_achat_key, date_livraison_key, date_estimee_key,
        client_key, vendeur_key, produit_key, geo_client_key, geo_vendeur_key,
        statut_key, prix, frais_port, delai_livraison, retard, note, motif_rejet
    )
    SELECT article_lu_key, order_id, order_item_id,
           date_achat_key, date_livraison_key, date_estimee_key,
           client_key, vendeur_key, produit_key, geo_client_key, geo_vendeur_key,
           statut_key, prix, frais_port, delai_livraison, retard, note, motif_rejet
    FROM ventes_controlees
    WHERE motif_rejet IS NOT NULL
    RETURNING article_lu_key
),
ventes_valides AS (
    INSERT INTO staging.fact_ventes (
        order_id, order_item_id, date_achat_key, date_livraison_key, date_estimee_key,
        client_key, vendeur_key, produit_key, geo_client_key, geo_vendeur_key,
        statut_key, prix, frais_port, delai_livraison, retard, note
    )
    SELECT order_id, order_item_id, date_achat_key, date_livraison_key, date_estimee_key,
           client_key, vendeur_key, produit_key, geo_client_key, geo_vendeur_key,
           statut_key, prix, frais_port, delai_livraison, retard, note
    FROM ventes_controlees
    WHERE motif_rejet IS NULL
    ORDER BY article_lu_key
    RETURNING vente_key
)
SELECT
    (SELECT COUNT(*) FROM articles) AS lignes_lues,
    (SELECT COUNT(*) FROM ventes_valides) AS lignes_valides,
    (SELECT COUNT(*) FROM rejets) AS lignes_rejetees;

-- Controler la conservation AVANT de charger DW.
DO $controle$
BEGIN
    IF (SELECT COUNT(*) FROM src.order_items) <>
       ((SELECT COUNT(*) FROM staging.fact_ventes)
        + (SELECT COUNT(*) FROM staging.rejets_ventes))
    THEN
        RAISE EXCEPTION 'Ecart de cardinalite avant le chargement DW.';
    END IF;
END;
$controle$;

-- =============================================================
-- 4. LOAD : SEULEMENT DES COPIES STAGING -> DW.
-- Toutes les transformations sont terminees.
-- Aucune jointure, aucun CASE, aucun filtre, aucun appel de fonction.
-- Les cles substituts sont explicitement copiees, jamais regenees.
-- =============================================================
INSERT INTO dw.dim_client (client_key, customer_unique_id)
SELECT client_key, customer_unique_id FROM staging.dim_client;

INSERT INTO dw.dim_vendeur (vendeur_key, seller_id)
SELECT vendeur_key, seller_id FROM staging.dim_vendeur;

INSERT INTO dw.dim_produit (
    produit_key, produit_id, categorie_portugais, categorie_anglais,
    poids_g, longueur_cm, hauteur_cm, largeur_cm, nom_longueur,
    description_longueur, nbre_photos
)
SELECT produit_key, produit_id, categorie_portugais, categorie_anglais,
       poids_g, longueur_cm, hauteur_cm, largeur_cm, nom_longueur,
       description_longueur, nbre_photos
FROM staging.dim_produit;

INSERT INTO dw.dim_date (date_key, date_complet, jour, mois, trimestre, annee)
SELECT date_key, date_complet, jour, mois, trimestre, annee FROM staging.dim_date;

INSERT INTO dw.dim_statut (statut_key, statut_commande)
SELECT statut_key, statut_commande FROM staging.dim_statut;

INSERT INTO dw.dim_geographie (geo_key, code_postal, latitude, longitude, ville, etat)
SELECT geo_key, code_postal, latitude, longitude, ville, etat FROM staging.dim_geographie;

INSERT INTO dw.fact_ventes (
    vente_key, order_id, order_item_id, date_achat_key, date_livraison_key,
    date_estimee_key, client_key, vendeur_key, produit_key, geo_client_key,
    geo_vendeur_key, statut_key, prix, frais_port, delai_livraison, retard, note
)
SELECT vente_key, order_id, order_item_id, date_achat_key, date_livraison_key,
       date_estimee_key, client_key, vendeur_key, produit_key, geo_client_key,
       geo_vendeur_key, statut_key, prix, frais_port, delai_livraison, retard, note
FROM staging.fact_ventes;

-- =============================================================
-- 5. VALIDATION FINALE (Q5).
-- Les requetes suivantes sont des controles, pas des transformations.
-- =============================================================
DO $verification$
BEGIN
    IF (SELECT COUNT(*) FROM src.order_items) <>
       ((SELECT COUNT(*) FROM dw.fact_ventes)
        + (SELECT COUNT(*) FROM staging.rejets_ventes))
    THEN
        RAISE EXCEPTION 'Le nombre de lignes lues <> chargees + rejetees.';
    END IF;

    -- Le CA source se decompose en montant charge et montant rejete.
    -- COALESCE sert seulement aux totaux : SUM sur une table vide est NULL.
    IF COALESCE((SELECT SUM(price) FROM src.order_items), 0)
       <> COALESCE((SELECT SUM(prix) FROM dw.fact_ventes), 0)
          + COALESCE((SELECT SUM(prix) FROM staging.rejets_ventes), 0)
    THEN
        RAISE EXCEPTION 'Montants non conserves : verifier les jointures et rejets.';
    END IF;
END;
$verification$;

COMMIT;

-- =============================================================
-- 6. VERIFICATIONS (Q2, Q3, Q4, Q5).
-- Executer chaque requete separement pour voir son resultat.
-- Aucune table supplementaire pour stocker les controles.
-- =============================================================
-- Q1 : verifier que les trois schemas contiennent 9, 8 et 7 tables.
SELECT table_schema, COUNT(*) AS nombre_tables
FROM information_schema.tables
WHERE table_schema IN ('src', 'staging', 'dw')
  AND table_type = 'BASE TABLE'
GROUP BY table_schema
ORDER BY table_schema;

-- Q2 : verification des volumes sources.
WITH controles(nom_table, attendu, obtenu) AS (
    SELECT 'orders', 99441, COUNT(*) FROM src.orders UNION ALL
    SELECT 'order_items', 112650, COUNT(*) FROM src.order_items UNION ALL
    SELECT 'customers', 99441, COUNT(*) FROM src.customers UNION ALL
    SELECT 'products', 32951, COUNT(*) FROM src.products UNION ALL
    SELECT 'sellers', 3095, COUNT(*) FROM src.sellers UNION ALL
    SELECT 'order_reviews', 99224, COUNT(*) FROM src.order_reviews UNION ALL
    SELECT 'order_payments', 103886, COUNT(*) FROM src.order_payments UNION ALL
    SELECT 'geolocation', 1000163, COUNT(*) FROM src.geolocation UNION ALL
    SELECT 'category_translation', 71, COUNT(*) FROM src.category_translation
)
SELECT *, CASE WHEN attendu = obtenu THEN 'OK' ELSE 'ANOMALIE' END AS verification
FROM controles;

-- Q3 : CONTROLE DE LA QUALITE DES DONNEES

WITH articles AS (
    SELECT order_id,
           SUM(price + freight_value) AS montant_attendu
    FROM src.order_items
    GROUP BY order_id
),
paiements AS (
    SELECT order_id,
           SUM(payment_value) AS montant_paye
    FROM src.order_payments
    GROUP BY order_id
),
controle_qualite(defaut, nombre, regle_traitement) AS (

    -- 1. Commandes sans date de livraison
    SELECT
        'Commandes sans date de livraison',
        COUNT(*),
        'Conserver NULL ; delai et retard non calculables'
    FROM src.orders
    WHERE order_delivered_customer_date IS NULL

    UNION ALL

    -- 2. Produits sans categorie
    SELECT
        'Produits sans categorie',
        COUNT(*),
        'Affecter inconnue aux deux libelles'
    FROM src.products
    WHERE product_category_name IS NULL

    UNION ALL

    -- 3. Produits avec categorie non traduite
    SELECT
        'Produits avec categorie non traduite',
        COUNT(*),
        'Conserver le portugais ; anglais non_traduite'
    FROM src.products p
    WHERE p.product_category_name IS NOT NULL
      AND NOT EXISTS (
          SELECT 1
          FROM src.category_translation t
          WHERE t.product_category_name =
                p.product_category_name
            AND t.product_category_name_english IS NOT NULL
      )

    UNION ALL

    -- 4. Commandes avec plusieurs avis
    SELECT
        'Commandes avec plusieurs avis',
        COUNT(*),
        'Retenir le dernier avis'
    FROM (
        SELECT order_id
        FROM src.order_reviews
        GROUP BY order_id
        HAVING COUNT(*) > 1
    ) a

    UNION ALL

    -- 5. Ecarts significatifs de paiement
    SELECT
        'Commandes avec ecart de paiement > 0.01 BRL',
        COUNT(*),
        'Signaler les ecarts ; conserver les montants'
    FROM articles a
    JOIN paiements p ON a.order_id = p.order_id
    WHERE ABS(p.montant_paye - a.montant_attendu) > 0.01
)

SELECT * FROM controle_qualite;

-- Q4 : verification de la concordance STAGING / DW.
WITH controles(nom_table, staging_lignes, dw_lignes) AS (
    SELECT 'dim_client', (SELECT COUNT(*) FROM staging.dim_client),
                         (SELECT COUNT(*) FROM dw.dim_client)
    UNION ALL
    SELECT 'dim_vendeur', (SELECT COUNT(*) FROM staging.dim_vendeur),
                          (SELECT COUNT(*) FROM dw.dim_vendeur)
    UNION ALL
    SELECT 'dim_produit', (SELECT COUNT(*) FROM staging.dim_produit),
                          (SELECT COUNT(*) FROM dw.dim_produit)
    UNION ALL
    SELECT 'dim_date', (SELECT COUNT(*) FROM staging.dim_date),
                       (SELECT COUNT(*) FROM dw.dim_date)
    UNION ALL
    SELECT 'dim_statut', (SELECT COUNT(*) FROM staging.dim_statut),
                         (SELECT COUNT(*) FROM dw.dim_statut)
    UNION ALL
    SELECT 'dim_geographie', (SELECT COUNT(*) FROM staging.dim_geographie),
                             (SELECT COUNT(*) FROM dw.dim_geographie)
    UNION ALL
    SELECT 'fact_ventes', (SELECT COUNT(*) FROM staging.fact_ventes),
                          (SELECT COUNT(*) FROM dw.fact_ventes)
)
SELECT *, CASE WHEN staging_lignes = dw_lignes THEN 'OK' ELSE 'ANOMALIE' END AS verification
FROM controles;

-- Q4 : controle des nouvelles regles.
SELECT COUNT(*) AS dates_distinctes, MIN(date_complet) AS date_min,
       MAX(date_complet) AS date_max
FROM staging.dim_date;

SELECT COUNT(*) AS localisations,
       COUNT(*) FILTER (WHERE latitude IS NULL OR longitude IS NULL)
           AS localisations_sans_coordonnees
FROM staging.dim_geographie;

-- Retards par commande, y compris les commandes sans article.
WITH commandes AS (
    SELECT order_id, customer_id, order_status,
           order_purchase_timestamp::DATE AS date_achat,
           order_delivered_customer_date::DATE AS date_livraison,
           order_estimated_delivery_date::DATE AS date_estimee,
           order_delivered_customer_date::DATE
               - order_purchase_timestamp::DATE AS delai_livraison,
           CASE
               WHEN order_delivered_customer_date::DATE
                    < order_estimated_delivery_date::DATE THEN 0
               ELSE order_delivered_customer_date::DATE
                    - order_estimated_delivery_date::DATE
           END AS retard
    FROM src.orders
)
SELECT COUNT(*) FILTER (WHERE retard < 0) AS retards_negatifs,
       COUNT(*) FILTER (WHERE retard = 0) AS commandes_a_temps_ou_en_avance,
       COUNT(*) FILTER (WHERE retard > 0) AS commandes_en_retard,
       COUNT(*) FILTER (WHERE retard IS NULL) AS retard_non_calculable
FROM commandes;

SELECT motif_rejet, COUNT(*) AS nombre_rejets
FROM staging.rejets_ventes GROUP BY motif_rejet ORDER BY nombre_rejets DESC;

-- Q5 : bilan de conservation du nombre de lignes et des montants.
WITH bilan AS (
    SELECT
        (SELECT COUNT(*) FROM src.order_items) AS lignes_lues,
        (SELECT COUNT(*) FROM dw.fact_ventes) AS lignes_chargees,
        (SELECT COUNT(*) FROM staging.rejets_ventes) AS lignes_rejetees,
        (SELECT COALESCE(SUM(price), 0) FROM src.order_items) AS ca_source,
        (SELECT COALESCE(SUM(prix), 0) FROM dw.fact_ventes) AS ca_entrepot,
        (SELECT COALESCE(SUM(prix), 0) FROM staging.rejets_ventes) AS montant_rejete
)
SELECT *,
       lignes_lues - lignes_chargees - lignes_rejetees AS ecart_lignes,
       ca_source - ca_entrepot AS ecart_ca,
       CASE WHEN lignes_lues = lignes_chargees + lignes_rejetees
            THEN 'OK' ELSE 'ANOMALIE' END AS verification_lignes,
       CASE WHEN ca_source = ca_entrepot
            THEN 'OK' ELSE 'A VERIFIER (consulter les rejets)' END AS verification_ca,
       CASE WHEN ca_source = ca_entrepot + montant_rejete
            THEN 'OK' ELSE 'ANOMALIE' END AS conservation_montants
FROM bilan;
