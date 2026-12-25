-- Creation des schemas 
CREATE SCHEMA IF NOT EXISTS src;
CREATE SCHEMA IF NOT EXISTS staging;
CREATE SCHEMA IF NOT EXISTS dw;

-- Creation des tables 
CREATE TABLE IF NOT EXISTS src.olist_orders (
    order_id TEXT,
    customer_id TEXT,
    order_status TEXT,
    order_purchase_timestamp TIMESTAMP,
    order_approved_at TIMESTAMP,
    order_delivered_carrier_date TIMESTAMP,
    order_delivered_customer_date TIMESTAMP,
    order_estimated_delivery_date TIMESTAMP
);

CREATE TABLE IF NOT EXISTS src.olist_order_items (
    order_id TEXT,
    order_item_id INTEGER,
    product_id TEXT,
    seller_id TEXT,
    shipping_limit_date TIMESTAMP,
    price NUMERIC(10,2),
    freight_value NUMERIC(10,2)
);

CREATE TABLE IF NOT EXISTS src.olist_order_payments (
    order_id TEXT,
    payment_sequential TEXT,
    payment_type TEXT,
    payment_installments INTEGER,
    payment_value NUMERIC(10,2)
);

CREATE TABLE IF NOT EXISTS src.olist_order_reviews (
    review_id TEXT,
    order_id TEXT,
    review_score INTEGER,
    review_comment_title TEXT,
    review_comment_message TEXT,
    review_creation_date TIMESTAMP,
    review_answer_timestamp TIMESTAMP
);

CREATE TABLE IF NOT EXISTS src.olist_customers (
    customer_id TEXT,
    customer_unique_id TEXT,
    customer_zip_code_prefix TEXT,
    customer_city TEXT,
    customer_state TEXT
);

CREATE TABLE IF NOT EXISTS src.olist_sellers (
    seller_id TEXT,
    seller_zip_code_prefix TEXT,
    seller_city TEXT,
    seller_state TEXT
);

CREATE TABLE IF NOT EXISTS src.olist_products (
    product_id TEXT,
    product_category_name TEXT,
    product_name_lenght INTEGER,
    product_description_lenght INTEGER,
    product_photos_qty INTEGER,
    product_weight_g INTEGER,
    product_length_cm INTEGER,
    product_height_cm INTEGER,
    product_width_cm INTEGER
);

CREATE TABLE IF NOT EXISTS src.olist_geolocation (
    geolocation_zip_code_prefix TEXT,
    geolocation_lat DOUBLE PRECISION,
    geolocation_lng DOUBLE PRECISION,
    geolocation_city TEXT,
    geolocation_state TEXT
);

CREATE TABLE IF NOT EXISTS src.product_category_name_translation (
    product_category_name TEXT,
    product_category_name_english TEXT
);



-- Vider les tables 

TRUNCATE TABLE
  src.olist_orders,
  src.olist_order_items,
  src.olist_order_payments,
  src.olist_order_reviews,
  src.olist_customers,
  src.olist_sellers,
  src.olist_products,
  src.olist_geolocation,
  src.product_category_name_translation;


-- Chargement des donnees 

COPY src.olist_orders
FROM 'C:/temp/olist_data/olist_orders_dataset.csv'
WITH (FORMAT CSV, HEADER TRUE, ENCODING 'UTF8', DELIMITER ',');

COPY src.olist_order_items
FROM 'C:/temp/olist_data/olist_order_items_dataset.csv'
WITH (FORMAT CSV, HEADER TRUE, ENCODING 'UTF8', DELIMITER ',');

COPY src.olist_order_payments
FROM 'C:/temp/olist_data/olist_order_payments_dataset.csv'
WITH (FORMAT CSV, HEADER TRUE, ENCODING 'UTF8', DELIMITER ',');

COPY src.olist_order_reviews
FROM 'C:/temp/olist_data/olist_order_reviews_dataset.csv'
WITH (FORMAT CSV, HEADER TRUE, ENCODING 'UTF8', DELIMITER ',');

COPY src.olist_customers
FROM 'C:/temp/olist_data/olist_customers_dataset.csv'
WITH (FORMAT CSV, HEADER TRUE, ENCODING 'UTF8', DELIMITER ',');

COPY src.olist_sellers
FROM 'C:/temp/olist_data/olist_sellers_dataset.csv'
WITH (FORMAT CSV, HEADER TRUE, ENCODING 'UTF8', DELIMITER ',');

COPY src.olist_products
FROM 'C:/temp/olist_data/olist_products_dataset.csv'
WITH (FORMAT CSV, HEADER TRUE, ENCODING 'UTF8', DELIMITER ',');

COPY src.olist_geolocation
FROM 'C:/temp/olist_data/olist_geolocation_dataset.csv'
WITH (FORMAT CSV, HEADER TRUE, ENCODING 'UTF8', DELIMITER ',');

COPY src.product_category_name_translation
FROM 'C:/temp/olist_data/product_category_name_translation.csv'
WITH (FORMAT CSV, HEADER TRUE, ENCODING 'UTF8', DELIMITER ',');

-- Creation des tables de preparation (staging)

-- 1 avis par commande (le plus récent)
CREATE TABLE IF NOT EXISTS staging.stg_reviews_uniques (
    order_id                TEXT PRIMARY KEY,
    review_id               TEXT,
    review_score            INTEGER,
    review_creation_date    TIMESTAMP,
    review_answer_timestamp TIMESTAMP
);

-- Produits avec catégories traduites + 'Unknown'
CREATE TABLE IF NOT EXISTS staging.stg_produits_traduits (
    product_id          TEXT PRIMARY KEY,
    categorie_portugais TEXT NOT NULL,
    categorie_anglais   TEXT NOT NULL,
    poids_g             INTEGER,
    longueur_cm         INTEGER,
    hauteur_cm          INTEGER,
    largeur_cm          INTEGER,
    nombre_photos       INTEGER
);

-- Lignes d'articles préparées (grain = 1 article), clés résolues + motif_rejet
CREATE TABLE IF NOT EXISTS staging.stg_lignes_ventes (
    order_id           TEXT NOT NULL,
    order_item_id      INTEGER NOT NULL,
    order_status       TEXT,
    date_achat_key     INTEGER NOT NULL,
    date_livraison_key INTEGER NOT NULL,
    date_estimee_key   INTEGER NOT NULL,
    client_key         BIGINT,
    vendeur_key        BIGINT,
    produit_key        BIGINT,
    geo_client_key     BIGINT NOT NULL,
    geo_vendeur_key    BIGINT NOT NULL,
    statut_key         BIGINT,
    prix               NUMERIC(10,2),
    frais_port         NUMERIC(10,2),
    delai_livraison    INTEGER,
    retard             INTEGER,
    note               INTEGER,
    motif_rejet        TEXT,          
    PRIMARY KEY (order_id, order_item_id)
);


-- Creation des tables de l'entropot


-- Dimension DATE  
CREATE TABLE IF NOT EXISTS dw.dim_date (
    date_key      INTEGER PRIMARY KEY,
    date_complet  DATE NOT NULL,
    annee         INTEGER NOT NULL,
    trimestre     INTEGER NOT NULL,
    mois          TEXT NOT NULL
	);

INSERT INTO dw.dim_date (date_key, date_complet, annee, trimestre, mois)
VALUES (0, DATE '1900-01-01', 1900, 1, 'Unknown')
ON CONFLICT (date_key) DO NOTHING;

-- Dimension CLIENT
CREATE TABLE IF NOT EXISTS dw.dim_client (
    client_key         BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    customer_unique_id TEXT NOT NULL UNIQUE  
);

-- Dimension VENDEUR
CREATE TABLE IF NOT EXISTS dw.dim_vendeur (
    vendeur_key BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    seller_id   TEXT NOT NULL UNIQUE         
);

-- Dimension GEOGRAPHIE (rôles : client / vendeur)
CREATE TABLE IF NOT EXISTS dw.dim_geographie (
    geo_key    BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    code_postal TEXT,
    latitude    DOUBLE PRECISION,
    longitude   DOUBLE PRECISION,
    ville       TEXT,
    etat        TEXT,
    UNIQUE (code_postal, ville, etat)
);

-- Dimension PRODUIT
CREATE TABLE IF NOT EXISTS dw.dim_produit (
    produit_key        BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    product_id         TEXT NOT NULL UNIQUE,  
    categorie_portugais TEXT,
    categorie_anglais   TEXT,
    poids_g             INTEGER,
    longueur_cm         INTEGER,
    hauteur_cm          INTEGER,
    largeur_cm          INTEGER,
    nombre_photos       INTEGER
);

-- Dimension STATUT COMMANDE
CREATE TABLE IF NOT EXISTS dw.dim_statut_commande (
    statut_commande_key BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    statut_commande     TEXT NOT NULL UNIQUE
);


--Table de faits 
CREATE TABLE IF NOT EXISTS dw.fact_ventes (
    vente_key  BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    order_id            TEXT NOT NULL,
    order_item_id       INTEGER NOT NULL,
    date_achat_key      INTEGER NOT NULL REFERENCES dw.dim_date(date_key),
    date_livraison_key  INTEGER NOT NULL REFERENCES dw.dim_date(date_key),
    date_estimee_key    INTEGER NOT NULL REFERENCES dw.dim_date(date_key),
    client_key          BIGINT NOT NULL REFERENCES dw.dim_client(client_key),
    vendeur_key         BIGINT NOT NULL REFERENCES dw.dim_vendeur(vendeur_key),
    produit_key         BIGINT NOT NULL REFERENCES dw.dim_produit(produit_key),
    geo_client_key      BIGINT NOT NULL REFERENCES dw.dim_geographie(geo_key),
    geo_vendeur_key     BIGINT NOT NULL REFERENCES dw.dim_geographie(geo_key),
    statut_key BIGINT NOT NULL REFERENCES dw.dim_statut_commande(statut_commande_key),

    -- Mesures
    prix                NUMERIC(10,2) NOT NULL,
    frais_port          NUMERIC(10,2) NOT NULL,
    delai_livraison     INTEGER,   --(livraison - achat)
    retard              INTEGER,   --(livraison - estimee)
    note                INTEGER CHECK (note BETWEEN 1 AND 5),

UNIQUE (order_id, order_item_id)
);

-- 8. Table des rejets

CREATE TABLE IF NOT EXISTS dw.rejet_fact_ventes (
    rejet_id      BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    source_table  TEXT NOT NULL,
    order_id      TEXT,
    order_item_id TEXT,
    motif_rejet   TEXT NOT NULL,
    payload       JSONB,
    rejected_at   TIMESTAMP NOT NULL DEFAULT now()
);
