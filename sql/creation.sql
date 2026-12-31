-- OLIST - ETAPE 2 - CONSTRUCTION DE L ENTREPOT - PostgreSQL 16 / pgAdmin 4
-- CREATION : uniquement les structures du schema src, staging et dw.
-- 1. Depuis la base postgres, executer separement :
--    CREATE DATABASE olist_bi_final;
-- 2. Ouvrir le Query Tool de olist_bi_final puis executer CE fichier.
-- 3. Executer ensuite etl_final.sql (adapter le chemin CSV en haut de ce fichier).
-- Executer sur une base vide : aucun DROP automatique.
-- Les tables sources gardent l'ordre et les types des colonnes CSV.
-- La creation des cles de substitution est deleguee a STAGING.
BEGIN;

CREATE DATABASE olist_dw;

DROP SCHEMA IF EXISTS dw CASCADE;
DROP SCHEMA IF EXISTS staging CASCADE;
DROP SCHEMA IF EXISTS src CASCADE;

CREATE SCHEMA src;
CREATE SCHEMA staging;
CREATE SCHEMA dw;


-- =============================================================
-- 1. SRC : neuf tables contenant les donnees brutes.
-- Pas de contrainte metier afin de garder les defauts a diagnostiquer.
-- =============================================================

CREATE TABLE src.orders (
    order_id TEXT, -- Identifiant ou libelle textuel; aucun calcul numerique.
    customer_id TEXT, -- Identifiant ou libelle textuel; aucun calcul numerique.
    order_status TEXT, -- Identifiant ou libelle textuel; aucun calcul numerique.
    order_purchase_timestamp TIMESTAMP, -- Date et heure de l evenement.
    order_approved_at TIMESTAMP, -- Date et heure de l evenement.
    order_delivered_carrier_date TIMESTAMP, -- Date et heure de l evenement.
    order_delivered_customer_date TIMESTAMP, -- Date et heure de l evenement.
    order_estimated_delivery_date TIMESTAMP -- Date et heure de l evenement.
);

CREATE TABLE src.order_items (
    order_id TEXT, -- Identifiant ou libelle textuel; aucun calcul numerique.
    order_item_id INTEGER, -- Nombre entier (compte, mesure ou identifiant de ligne).
    product_id TEXT, -- Identifiant ou libelle textuel; aucun calcul numerique.
    seller_id TEXT, -- Identifiant ou libelle textuel; aucun calcul numerique.
    shipping_limit_date TIMESTAMP, -- Date et heure de l evenement.
    price NUMERIC(12,2), -- Montant decimal exact, deux chiffres apres la virgule.
    freight_value NUMERIC(12,2) -- Montant decimal exact, deux chiffres apres la virgule.
);

CREATE TABLE src.customers (
    customer_id TEXT, -- Identifiant ou libelle textuel; aucun calcul numerique.
    customer_unique_id TEXT, -- Identifiant ou libelle textuel; aucun calcul numerique.
    customer_zip_code_prefix VARCHAR(5), -- Code postal sur cinq caracteres; conserve les zeros initiaux.
    customer_city TEXT, -- Identifiant ou libelle textuel; aucun calcul numerique.
    customer_state VARCHAR(2) -- Code Etat sur deux caracteres.
);

CREATE TABLE src.products (
    product_id TEXT, -- Identifiant ou libelle textuel; aucun calcul numerique.
    product_category_name TEXT, -- Identifiant ou libelle textuel; aucun calcul numerique.
    product_name_lenght INTEGER, -- Nombre entier (compte, mesure ou identifiant de ligne).
    product_description_lenght INTEGER, -- Nombre entier (compte, mesure ou identifiant de ligne).
    product_photos_qty INTEGER, -- Nombre entier (compte, mesure ou identifiant de ligne).
    product_weight_g INTEGER, -- Nombre entier (compte, mesure ou identifiant de ligne).
    product_length_cm INTEGER, -- Nombre entier (compte, mesure ou identifiant de ligne).
    product_height_cm INTEGER, -- Nombre entier (compte, mesure ou identifiant de ligne).
    product_width_cm INTEGER -- Nombre entier (compte, mesure ou identifiant de ligne).
);

CREATE TABLE src.sellers (
    seller_id TEXT, -- Identifiant ou libelle textuel; aucun calcul numerique.
    seller_zip_code_prefix VARCHAR(5), -- Code postal sur cinq caracteres; conserve les zeros initiaux.
    seller_city TEXT, -- Identifiant ou libelle textuel; aucun calcul numerique.
    seller_state VARCHAR(2) -- Code Etat sur deux caracteres.
);

CREATE TABLE src.order_reviews (
    review_id TEXT, -- Identifiant ou libelle textuel; aucun calcul numerique.
    order_id TEXT, -- Identifiant ou libelle textuel; aucun calcul numerique.
    review_score INTEGER, -- Nombre entier (compte, mesure ou identifiant de ligne).
    review_comment_title TEXT, -- Identifiant ou libelle textuel; aucun calcul numerique.
    review_comment_message TEXT, -- Identifiant ou libelle textuel; aucun calcul numerique.
    review_creation_date TIMESTAMP, -- Date et heure de l evenement.
    review_answer_timestamp TIMESTAMP -- Date et heure de l evenement.
);

CREATE TABLE src.order_payments (
    order_id TEXT, -- Identifiant ou libelle textuel; aucun calcul numerique.
    payment_sequential INTEGER, -- Nombre entier (compte, mesure ou identifiant de ligne).
    payment_type TEXT, -- Identifiant ou libelle textuel; aucun calcul numerique.
    payment_installments INTEGER, -- Nombre entier (compte, mesure ou identifiant de ligne).
    payment_value NUMERIC(12,2) -- Montant decimal exact, deux chiffres apres la virgule.
);

CREATE TABLE src.geolocation (
    geolocation_zip_code_prefix VARCHAR(5), -- Code postal sur cinq caracteres; conserve les zeros initiaux.
    geolocation_lat DOUBLE PRECISION, -- Coordonnee geographique a precision flottante.
    geolocation_lng DOUBLE PRECISION, -- Coordonnee geographique a precision flottante.
    geolocation_city TEXT, -- Identifiant ou libelle textuel; aucun calcul numerique.
    geolocation_state VARCHAR(2) -- Code Etat sur deux caracteres.
);

CREATE TABLE src.category_translation (
    product_category_name TEXT, -- Identifiant ou libelle textuel; aucun calcul numerique.
    product_category_name_english TEXT -- Identifiant ou libelle textuel; aucun calcul numerique.
);

-- =============================================================
-- 2. STAGING : 8 tables physiques : six dimensions, faits valides et rejets.
-- Les traitements et les cles techniques sont realises ici.
-- =============================================================

-- Les six dimensions pretes a charger.
CREATE TABLE staging.dim_client (
    client_key INTEGER GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    customer_unique_id TEXT NOT NULL UNIQUE
);

CREATE TABLE staging.dim_vendeur (
    vendeur_key INTEGER GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    seller_id TEXT NOT NULL UNIQUE
);

CREATE TABLE staging.dim_produit (
    produit_key INTEGER GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    produit_id TEXT NOT NULL UNIQUE,
    categorie_portugais TEXT NOT NULL,
    categorie_anglais TEXT NOT NULL,
    poids_g INTEGER,
    longueur_cm INTEGER,
    hauteur_cm INTEGER,
    largeur_cm INTEGER,
    nom_longueur INTEGER,
    description_longueur INTEGER,
    nbre_photos INTEGER
);

CREATE TABLE staging.dim_date (
    date_key INTEGER GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    date_complet DATE NOT NULL UNIQUE,
    jour INTEGER NOT NULL,
    mois INTEGER NOT NULL,
    trimestre INTEGER NOT NULL,
    annee INTEGER NOT NULL
);

CREATE TABLE staging.dim_statut (
    statut_key INTEGER GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    statut_commande TEXT NOT NULL UNIQUE
);

CREATE TABLE staging.dim_geographie (
    geo_key INTEGER GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    code_postal VARCHAR(5) NOT NULL,
    latitude DOUBLE PRECISION,
    longitude DOUBLE PRECISION,
    ville TEXT NOT NULL,
    etat VARCHAR(2) NOT NULL,
    UNIQUE (code_postal, ville, etat)
);

-- Articles invalides avec le motif de rejet.
CREATE TABLE staging.rejets_ventes (
    article_lu_key BIGINT PRIMARY KEY,
    order_id TEXT,
    order_item_id INTEGER,
    date_achat_key INTEGER,
    date_livraison_key INTEGER,
    date_estimee_key INTEGER,
    client_key INTEGER,
    vendeur_key INTEGER,
    produit_key INTEGER,
    geo_client_key INTEGER,
    geo_vendeur_key INTEGER,
    statut_key INTEGER,
    prix NUMERIC(12,2),
    frais_port NUMERIC(12,2),
    delai_livraison INTEGER,
    retard INTEGER,
    note INTEGER,
    motif_rejet TEXT NOT NULL
);

CREATE TABLE staging.fact_ventes (
    vente_key BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    order_id TEXT NOT NULL,
    order_item_id INTEGER NOT NULL,
    date_achat_key INTEGER NOT NULL REFERENCES staging.dim_date(date_key),
    date_livraison_key INTEGER REFERENCES staging.dim_date(date_key),
    date_estimee_key INTEGER NOT NULL REFERENCES staging.dim_date(date_key),
    client_key INTEGER NOT NULL REFERENCES staging.dim_client(client_key),
    vendeur_key INTEGER NOT NULL REFERENCES staging.dim_vendeur(vendeur_key),
    produit_key INTEGER NOT NULL REFERENCES staging.dim_produit(produit_key),
    geo_client_key INTEGER NOT NULL REFERENCES staging.dim_geographie(geo_key),
    geo_vendeur_key INTEGER NOT NULL REFERENCES staging.dim_geographie(geo_key),
    statut_key INTEGER NOT NULL REFERENCES staging.dim_statut(statut_key),
    prix NUMERIC(12,2) NOT NULL,
    frais_port NUMERIC(12,2) NOT NULL,
    delai_livraison INTEGER,
    retard INTEGER,
    note INTEGER,
    UNIQUE (order_id, order_item_id),
    CHECK (order_item_id > 0),
    CHECK (prix >= 0),
    CHECK (frais_port >= 0),
    CHECK (delai_livraison >= 0),
    CHECK (retard >= 0),
    CHECK (note BETWEEN 1 AND 5)
);

-- =============================================================
-- 3. DW : uniquement les sept tables finales du schema en etoile.
-- Le DW reprend les memes cles que staging. Pas de nouvelles sequences
-- ni de cle recalculee dans le DW. Les PK/FK/UNIQUE garantissent le grain.
-- =============================================================

CREATE TABLE dw.dim_client (
    client_key INTEGER PRIMARY KEY,
    customer_unique_id TEXT NOT NULL UNIQUE
);

CREATE TABLE dw.dim_vendeur (
    vendeur_key INTEGER PRIMARY KEY,
    seller_id TEXT NOT NULL UNIQUE
);

CREATE TABLE dw.dim_produit (
    produit_key INTEGER PRIMARY KEY,
    produit_id TEXT NOT NULL UNIQUE,
    categorie_portugais TEXT NOT NULL,
    categorie_anglais TEXT NOT NULL,
    poids_g INTEGER,
    longueur_cm INTEGER,
    hauteur_cm INTEGER,
    largeur_cm INTEGER,
    nom_longueur INTEGER,
    description_longueur INTEGER,
    nbre_photos INTEGER
);

CREATE TABLE dw.dim_date (
    date_key INTEGER PRIMARY KEY,
    date_complet DATE NOT NULL UNIQUE,
    jour INTEGER NOT NULL,
    mois INTEGER NOT NULL,
    trimestre INTEGER NOT NULL,
    annee INTEGER NOT NULL
);

CREATE TABLE dw.dim_statut (
    statut_key INTEGER PRIMARY KEY,
    statut_commande TEXT NOT NULL UNIQUE
);

CREATE TABLE dw.dim_geographie (
    geo_key INTEGER PRIMARY KEY,
    code_postal VARCHAR(5) NOT NULL,
    latitude DOUBLE PRECISION,
    longitude DOUBLE PRECISION,
    ville TEXT NOT NULL,
    etat VARCHAR(2) NOT NULL,
    UNIQUE (code_postal, ville, etat)
);

CREATE TABLE dw.fact_ventes (
    vente_key BIGINT PRIMARY KEY,
    order_id TEXT NOT NULL,
    order_item_id INTEGER NOT NULL,
    date_achat_key INTEGER NOT NULL REFERENCES dw.dim_date(date_key),
    date_livraison_key INTEGER REFERENCES dw.dim_date(date_key),
    date_estimee_key INTEGER NOT NULL REFERENCES dw.dim_date(date_key),
    client_key INTEGER NOT NULL REFERENCES dw.dim_client(client_key),
    vendeur_key INTEGER NOT NULL REFERENCES dw.dim_vendeur(vendeur_key),
    produit_key INTEGER NOT NULL REFERENCES dw.dim_produit(produit_key),
    geo_client_key INTEGER NOT NULL REFERENCES dw.dim_geographie(geo_key),
    geo_vendeur_key INTEGER NOT NULL REFERENCES dw.dim_geographie(geo_key),
    statut_key INTEGER NOT NULL REFERENCES dw.dim_statut(statut_key),
    prix NUMERIC(12,2) NOT NULL,
    frais_port NUMERIC(12,2) NOT NULL,
    delai_livraison INTEGER,
    retard INTEGER,
    note INTEGER,
    UNIQUE (order_id, order_item_id),
    CHECK (order_item_id > 0),
    CHECK (prix >= 0),
    CHECK (frais_port >= 0),
    CHECK (delai_livraison >= 0),
    CHECK (retard >= 0),
    CHECK (note BETWEEN 1 AND 5)
);

COMMIT;
