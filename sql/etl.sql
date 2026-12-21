
-- Vider les tables alimentées
TRUNCATE TABLE
    dw.fact_ventes,
    dw.rejet_fact_ventes,
    dw.dim_client,
    dw.dim_vendeur,
    dw.dim_produit,
    dw.dim_geographie,
    dw.dim_statut_commande;

-- Alimantation de dim_date
INSERT INTO dw.dim_date (
    date_key, date_complet, annee, trimestre, mois)
	
SELECT
    TO_CHAR(d, 'YYYYMMDD')::INTEGER AS date_key,
    d                               AS date_complet,
    EXTRACT(YEAR    FROM d)::INTEGER AS annee,
    EXTRACT(QUARTER FROM d)::INTEGER AS trimestre,
    TO_CHAR(d, 'FMMonth')     AS   mois   
FROM (
    SELECT order_purchase_timestamp::date        AS d FROM src.olist_orders
    UNION
    SELECT order_approved_at::date               FROM src.olist_orders
    UNION
    SELECT order_delivered_customer_date::date   FROM src.olist_orders
    UNION
    SELECT order_estimated_delivery_date::date   FROM src.olist_orders
) dates
WHERE d IS NOT NULL
ON CONFLICT (date_key) DO NOTHING;


--Dimension CLIENT
INSERT INTO dw.dim_client (customer_unique_id)
SELECT DISTINCT customer_unique_id --Disrinct: elimine les doublons
FROM src.olist_customers
WHERE customer_unique_id IS NOT NULL
ON CONFLICT (customer_unique_id) DO NOTHING;

-- Dimension VENDEUR
INSERT INTO dw.dim_vendeur (seller_id)
SELECT DISTINCT seller_id
FROM src.olist_sellers
WHERE seller_id IS NOT NULL
ON CONFLICT (seller_id) DO NOTHING;

-- Dimension GEOGRAPHIE

-- Ligne "Inconnu" : indispensable pour les code postal absents de la géoloc
INSERT INTO dw.dim_geographie (geo_key, code_postal, latitude, longitude, ville, etat)
OVERRIDING SYSTEM VALUE
VALUES (0, 'Unknown', NULL, NULL, 'Unknown', 'Unknown')
ON CONFLICT (geo_key) DO NOTHING;

-- Une ligne par (code postal, ville, état), avec lat/lng moyens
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

-- Dimension PRODUIT (traduction des catégories)
INSERT INTO dw.dim_produit (
    product_id,
    categorie_portugais,
    categorie_anglais,
    poids_g,
    longueur_cm,
    hauteur_cm,
    largeur_cm,
    nombre_photos
)
SELECT
    p.product_id,
    COALESCE(NULLIF(p.product_category_name, ''), 'Unknown') AS categorie_portugais,
    COALESCE(
        NULLIF(t.product_category_name_english, ''),
        NULLIF(p.product_category_name, ''),
        'Unknown'
    ) AS categorie_anglais,
    p.product_weight_g,
    p.product_length_cm,
    p.product_height_cm,
    p.product_width_cm,
    p.product_photos_qty
FROM src.olist_products p
LEFT JOIN src.product_category_name_translation t
    ON p.product_category_name = t.product_category_name
ON CONFLICT (product_id) DO NOTHING;

-- Dimension STATUT COMMANDE
INSERT INTO dw.dim_statut_commande (statut_commande)
SELECT DISTINCT order_status
FROM src.olist_orders
WHERE order_status IS NOT NULL
ON CONFLICT (statut_commande) DO NOTHING;

