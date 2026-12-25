-- =============================================================
-- DEFI FINAL — ETAPE 1 : PREPARER LES DONNEES DEPUIS L'ENTREPOT
-- =============================================================
-- Table d'apprentissage : 1 ligne = 1 commande livree ayant une note.
-- Cible : mecontent = 1 si note <= 2, sinon 0.
-- Regles de reduction du grain article -> commande :
--   * delai_livraison / retard : MAX sur les articles de la commande
--     (mesure identique sur chaque article d'une meme commande) ;
--   * frais_port / prix_total : somme sur les articles ;
--   * nb_articles : nombre de lignes d'articles ;
--   * nb_vendeurs : nombre de vendeurs distincts ;
--   * categorie et etat du vendeur : ceux de l'article le plus cher
--     (regle deterministe : une seule categorie par commande) ;
--   * mode_paiement / nb_echeances : 1er paiement (payment_sequential)
--     et nb max d'echeances, sans multiplier les lignes.
-- Aucune information postérieure a l'avis n'est utilisee
-- (pas de commentaire, ni de date de reponse, ni de review_id).
-- =============================================================

DROP TABLE IF EXISTS dw.apprentissage_mecontentement;

CREATE TABLE dw.apprentissage_mecontentement AS
WITH articles AS (
    SELECT
        f.order_id,
        f.order_item_id,
        f.date_achat_key,
        f.vendeur_key,
        f.prix,
        f.freight_value,
        f.delai_livraison,
        f.retard,
        f.note,
        p.categorie_anglais,
        gc.etat AS etat_client,
        gv.etat AS etat_vendeur,
        ROW_NUMBER() OVER (
            PARTITION BY f.order_id
            ORDER BY f.prix DESC, f.order_item_id
        ) AS rang_prix
    FROM dw.fact_ventes f
    JOIN dw.dim_statut s      ON s.statut_key = f.statut_key
    JOIN dw.dim_produit p     ON p.produit_key = f.produit_key
    JOIN dw.dim_geographie gc ON gc.geo_key = f.geo_client_key
    JOIN dw.dim_geographie gv ON gv.geo_key = f.geo_vendeur_key
    WHERE s.statut_commande = 'delivered'
      AND f.retard IS NOT NULL
      AND f.delai_livraison IS NOT NULL
      AND f.note IS NOT NULL
),
commandes AS (
    SELECT
        order_id,
        MIN(date_achat_key)                  AS date_achat_key,
        MAX(delai_livraison)::INTEGER        AS delai_livraison,
        MAX(retard)::INTEGER                 AS retard,
        ROUND(SUM(freight_value), 2)         AS frais_port,
        ROUND(SUM(prix), 2)                  AS prix_total,
        COUNT(*)::INTEGER                    AS nb_articles,
        COUNT(DISTINCT vendeur_key)::INTEGER AS nb_vendeurs,
        MIN(note)::INTEGER                   AS note
    FROM articles
    GROUP BY order_id
),
article_principal AS (
    SELECT order_id, categorie_anglais, etat_client, etat_vendeur
    FROM articles
    WHERE rang_prix = 1
),
paiements AS (
    SELECT
        order_id,
        (ARRAY_AGG(payment_type ORDER BY payment_sequential))[1] AS mode_paiement,
        MAX(payment_installments)::INTEGER AS nb_echeances
    FROM src.order_payments
    GROUP BY order_id
)
SELECT
    c.order_id,
    d.date_complet                                       AS date_achat,
    c.delai_livraison,
    c.retard,
    c.frais_port,
    c.prix_total,
    c.nb_articles,
    c.nb_vendeurs,
    ap.categorie_anglais                                 AS categorie,
    pa.mode_paiement,
    pa.nb_echeances,
    CASE WHEN ap.etat_client = ap.etat_vendeur THEN 1 ELSE 0 END AS meme_etat,
    c.note,
    CASE WHEN c.note <= 2 THEN 1 ELSE 0 END               AS mecontent
FROM commandes c
JOIN article_principal ap ON ap.order_id = c.order_id
LEFT JOIN paiements pa     ON pa.order_id = c.order_id
JOIN dw.dim_date d         ON d.date_key = c.date_achat_key;

ALTER TABLE dw.apprentissage_mecontentement ADD PRIMARY KEY (order_id);
CREATE INDEX idx_apprentissage_date_achat
    ON dw.apprentissage_mecontentement (date_achat);
ANALYZE dw.apprentissage_mecontentement;

-- =============================================================
-- VERIFICATIONS (a executer apres creation)
-- =============================================================

-- 1) Volume, proportion de mecontents, periode et valeurs manquantes.
SELECT
    COUNT(*)                                                     AS commandes_livrees,
    SUM(mecontent)                                               AS nb_mecontents,
    ROUND(100.0 * SUM(mecontent) / NULLIF(COUNT(*), 0), 2)       AS pct_mecontents,
    MIN(date_achat)                                              AS date_min,
    MAX(date_achat)                                              AS date_max,
    COUNT(*) FILTER (WHERE categorie IS NULL)                    AS categories_manquantes,
    COUNT(*) FILTER (WHERE mode_paiement IS NULL)                AS paiements_manquants
FROM dw.apprentissage_mecontentement;

-- 2) Controle : une seule note par commande dans le DW (attendu : 0).
SELECT COUNT(*) AS commandes_avec_notes_multiples
FROM (
    SELECT order_id
    FROM dw.fact_ventes
    WHERE note IS NOT NULL
    GROUP BY order_id
    HAVING COUNT(DISTINCT note) > 1
) t;

-- 3) Apercu des donnees.
SELECT *
FROM dw.apprentissage_mecontentement
ORDER BY date_achat
LIMIT 10;

-- =============================================================
-- EXPORT CSV POUR LE NOTEBOOK (si Python ne se connecte pas a PostgreSQL)
-- A decommenter et executer dans pgAdmin :
-- =============================================================
-- COPY dw.apprentissage_mecontentement
-- TO 'C:/temp/olist_data/apprentissage_mecontentement.csv'
-- WITH (FORMAT CSV, HEADER TRUE, ENCODING 'UTF8');
