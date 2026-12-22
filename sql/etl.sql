
-- Vider les tables alimentées
TRUNCATE TABLE
    dw.fact_ventes,
    dw.rejet_fact_ventes,
    dw.dim_client,
    dw.dim_vendeur,
    dw.dim_produit,
    dw.dim_geographie,
    dw.dim_statut_commande,
    staging.stg_lignes_ventes,
    staging.stg_reviews_uniques,
    staging.stg_produits_traduits;

-- 2. Dimension DATE 
INSERT INTO dw.dim_date (
    date_key, date_complet, annee, trimestre, mois
)
SELECT
    TO_CHAR(d, 'YYYYMMDD')::INTEGER,
    d,
    EXTRACT(YEAR    FROM d)::INTEGER,
    EXTRACT(QUARTER FROM d)::INTEGER,
    TO_CHAR(d, 'FMMonth')
FROM (
    SELECT order_purchase_timestamp::date      AS d FROM src.olist_orders
    UNION
    SELECT order_approved_at::date               FROM src.olist_orders
    UNION
    SELECT order_delivered_customer_date::date   FROM src.olist_orders
    UNION
    SELECT order_estimated_delivery_date::date   FROM src.olist_orders
) dates
WHERE d IS NOT NULL
ON CONFLICT (date_key) DO NOTHING;

-- 3. STAGING : 1 avis par commande (le plus récent)
INSERT INTO staging.stg_reviews_uniques (
    order_id, review_id, review_score, review_creation_date, review_answer_timestamp
)
SELECT
    order_id, review_id, review_score, review_creation_date, review_answer_timestamp
FROM (
    SELECT
        r.*,
        ROW_NUMBER() OVER (
            PARTITION BY r.order_id
            ORDER BY r.review_creation_date DESC NULLS LAST,
                     r.review_answer_timestamp DESC NULLS LAST,
                     r.review_id DESC
        ) AS rn
    FROM src.olist_order_reviews r
    WHERE r.order_id IS NOT NULL
) t
WHERE rn = 1;

-- 4. STAGING : produits traduits + catégorie 'Unknown'
INSERT INTO staging.stg_produits_traduits (
    product_id, categorie_portugais, categorie_anglais,
    poids_g, longueur_cm, hauteur_cm, largeur_cm, nombre_photos
)
SELECT
    p.product_id,
    COALESCE(NULLIF(p.product_category_name, ''), 'Unknown'),
    COALESCE(
        NULLIF(t.product_category_name_english, ''),
        NULLIF(p.product_category_name, ''),
        'Unknown'
    ),
    p.product_weight_g,
    p.product_length_cm,
    p.product_height_cm,
    p.product_width_cm,
    p.product_photos_qty
FROM src.olist_products p
LEFT JOIN src.product_category_name_translation t
    ON p.product_category_name = t.product_category_name;

-- 5. Dimension CLIENT
INSERT INTO dw.dim_client (customer_unique_id)
SELECT DISTINCT customer_unique_id
FROM src.olist_customers
WHERE customer_unique_id IS NOT NULL
ON CONFLICT (customer_unique_id) DO NOTHING;

-- 6. Dimension VENDEUR
INSERT INTO dw.dim_vendeur (seller_id)
SELECT DISTINCT seller_id
FROM src.olist_sellers
WHERE seller_id IS NOT NULL
ON CONFLICT (seller_id) DO NOTHING;


-- 7. Dimension GEOGRAPHIE
-- Ligne "Inconnu" pour les codes postaux absents
INSERT INTO dw.dim_geographie (geo_key, code_postal, latitude, longitude, ville, etat)
OVERRIDING SYSTEM VALUE
VALUES (0, 'Unknown', NULL, NULL, 'Unknown', 'Unknown')
ON CONFLICT (geo_key) DO NOTHING;

-- Une ligne par (code postal, ville, état), lat/lng moyens
INSERT INTO dw.dim_geographie (
    code_postal, latitude, longitude, ville, etat
)
SELECT
    geolocation_zip_code_prefix,
    AVG(geolocation_lat),
    AVG(geolocation_lng),
    geolocation_city,
    geolocation_state
FROM src.olist_geolocation
GROUP BY
    geolocation_zip_code_prefix,
    geolocation_city,
    geolocation_state
ON CONFLICT (code_postal, ville, etat) DO NOTHING;

-- 8. Dimension PRODUIT (depuis staging)
INSERT INTO dw.dim_produit (
    product_id, categorie_portugais, categorie_anglais,
    poids_g, longueur_cm, hauteur_cm, largeur_cm, nombre_photos
)
SELECT
    product_id, categorie_portugais, categorie_anglais,
    poids_g, longueur_cm, hauteur_cm, largeur_cm, nombre_photos
FROM staging.stg_produits_traduits
ON CONFLICT (product_id) DO NOTHING;

-- 9. Dimension STATUT COMMANDE
INSERT INTO dw.dim_statut_commande (statut_commande)
SELECT DISTINCT order_status
FROM src.olist_orders
WHERE order_status IS NOT NULL
ON CONFLICT (statut_commande) DO NOTHING;

-- 10. STAGING : lignes de vente préparées (grain = 1 article)
INSERT INTO staging.stg_lignes_ventes (
    order_id, order_item_id, order_status,
    date_achat_key, date_livraison_key, date_estimee_key,
    client_key, vendeur_key, produit_key,
    geo_client_key, geo_vendeur_key, statut_key,
    prix, frais_port, delai_livraison, retard, note, motif_rejet
)
SELECT
    oi.order_id,
    oi.order_item_id,
    o.order_status,

    COALESCE(TO_CHAR(o.order_purchase_timestamp::date,      'YYYYMMDD')::INTEGER, 0),
    COALESCE(TO_CHAR(o.order_delivered_customer_date::date, 'YYYYMMDD')::INTEGER, 0),
    COALESCE(TO_CHAR(o.order_estimated_delivery_date::date, 'YYYYMMDD')::INTEGER, 0),

    dc.client_key,
    dv.vendeur_key,
    dp.produit_key,
    COALESCE(dgc.geo_key, 0),
    COALESCE(dgv.geo_key, 0),
    ds.statut_commande_key,

    oi.price,
    oi.freight_value,

    CASE
        WHEN o.order_delivered_customer_date IS NOT NULL
         AND o.order_purchase_timestamp IS NOT NULL
        THEN (o.order_delivered_customer_date::date - o.order_purchase_timestamp::date)
    END,
    CASE
        WHEN o.order_delivered_customer_date IS NOT NULL
         AND o.order_estimated_delivery_date IS NOT NULL
        THEN (o.order_delivered_customer_date::date - o.order_estimated_delivery_date::date)
    END,

    ru.review_score,

    CASE
        WHEN o.order_id IS NULL        THEN 'commande introuvable'
        WHEN c.customer_id IS NULL     THEN 'client introuvable'
        WHEN p.product_id IS NULL      THEN 'produit introuvable'
        WHEN s.seller_id IS NULL       THEN 'vendeur introuvable'
        WHEN ds.statut_commande_key IS NULL THEN 'statut introuvable'
        WHEN oi.price IS NULL OR oi.price < 0 THEN 'prix invalide'
        WHEN oi.freight_value IS NULL OR oi.freight_value < 0 THEN 'frais_port invalide'
       
        
    END

FROM src.olist_order_items oi
LEFT JOIN src.olist_orders    o ON o.order_id    = oi.order_id
LEFT JOIN src.olist_customers c ON c.customer_id = o.customer_id
LEFT JOIN src.olist_sellers   s ON s.seller_id   = oi.seller_id
LEFT JOIN src.olist_products  p ON p.product_id  = oi.product_id

LEFT JOIN dw.dim_client          dc  ON dc.customer_unique_id = c.customer_unique_id
LEFT JOIN dw.dim_vendeur         dv  ON dv.seller_id          = oi.seller_id
LEFT JOIN dw.dim_produit         dp  ON dp.product_id         = oi.product_id
LEFT JOIN dw.dim_statut_commande ds  ON ds.statut_commande    = o.order_status

LEFT JOIN dw.dim_geographie dgc
    ON dgc.code_postal = c.customer_zip_code_prefix
   AND dgc.ville       = c.customer_city
   AND dgc.etat        = c.customer_state
LEFT JOIN dw.dim_geographie dgv
    ON dgv.code_postal = s.seller_zip_code_prefix
   AND dgv.ville       = s.seller_city
   AND dgv.etat        = s.seller_state

LEFT JOIN staging.stg_reviews_uniques ru
    ON ru.order_id = oi.order_id;

-- 11. Rejets (depuis staging)
INSERT INTO dw.rejet_fact_ventes (
    source_table, order_id, order_item_id, motif_rejet, payload
)
SELECT
    'src.olist_order_items',
    order_id,
    order_item_id::TEXT,
    motif_rejet,
    jsonb_build_object(
        'order_id', order_id,
        'order_item_id', order_item_id,
        'order_status', order_status,
        'prix', prix,
        'frais_port', frais_port
    )
FROM staging.stg_lignes_ventes
WHERE motif_rejet IS NOT NULL;

-- 12. Chargement de la fact (lignes valides)
INSERT INTO dw.fact_ventes (
    order_id, order_item_id,
    date_achat_key, date_livraison_key, date_estimee_key,
    client_key, vendeur_key, produit_key,
    geo_client_key, geo_vendeur_key, statut_key,
    prix, frais_port, delai_livraison, retard, note
)

SELECT
    order_id, order_item_id,
    date_achat_key, date_livraison_key, date_estimee_key,
    client_key, vendeur_key, produit_key,
    geo_client_key, geo_vendeur_key, statut_key,
    prix, frais_port, delai_livraison, retard, note
FROM staging.stg_lignes_ventes
WHERE motif_rejet IS NULL
ON CONFLICT (order_id, order_item_id) DO NOTHING;


-- 13. PREUVES

-- Preuve 1 : lignes lues = lignes chargées + lignes rejetées
WITH t AS (
    SELECT
        (SELECT COUNT(*) FROM src.olist_order_items)     AS lignes_lues,
        (SELECT COUNT(*) FROM dw.fact_ventes)            AS lignes_chargees,
        (SELECT COUNT(*) FROM dw.rejet_fact_ventes)      AS lignes_rejetees
)
SELECT
    lignes_lues,
    lignes_chargees,
    lignes_rejetees,
    lignes_chargees + lignes_rejetees AS total_charge_plus_rejet,
    CASE
        WHEN lignes_lues = lignes_chargees + lignes_rejetees THEN 'OK'
        ELSE 'ERREUR'
    END AS preuve
FROM t;

-- Preuve 2 : CA source = CA dw (+ CA rejeté si option B)
SELECT
    (SELECT SUM(price) FROM src.olist_order_items)                              AS ca_source,
    (SELECT SUM(prix)  FROM dw.fact_ventes)                                     AS ca_dw,
    (SELECT SUM((payload->>'prix')::numeric) FROM dw.rejet_fact_ventes)          AS ca_rejete,
    (SELECT SUM(price) FROM src.olist_order_items)
  - (SELECT SUM(prix)  FROM dw.fact_ventes)
  - COALESCE((SELECT SUM((payload->>'prix')::numeric) FROM dw.rejet_fact_ventes), 0) AS ecart;