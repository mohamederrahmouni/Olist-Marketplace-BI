-- =============================================================
-- DEFI FINAL — ETAPE 6 : REINTEGRATION DES PREDICTIONS DANS LE DW
-- =============================================================
-- Le notebook ecrit les scores dans dw.score_mecontentement
-- (commande, probabilite, classe predite, date du calcul).
-- La vue dw.v_clients_a_risque sert a la page Power BI
-- "Clients a risque" (filtrable par Etat et par categorie).
-- =============================================================

DROP VIEW IF EXISTS dw.v_clients_a_risque;
DROP TABLE IF EXISTS dw.score_mecontentement;

CREATE TABLE dw.score_mecontentement (
    order_id        TEXT PRIMARY KEY,
    probabilite     DOUBLE PRECISION NOT NULL CHECK (probabilite BETWEEN 0 AND 1),
    classe_predite  INTEGER NOT NULL CHECK (classe_predite IN (0, 1)),
    date_calcul     TIMESTAMP NOT NULL DEFAULT NOW()
);

-- Une seule ligne par commande : on reprend la table d'apprentissage
-- (deja au grain commande) et l'Etat client du DW.
CREATE VIEW dw.v_clients_a_risque AS
SELECT
    sc.order_id,
    sc.probabilite,
    sc.classe_predite,
    sc.date_calcul,
    a.date_achat,
    gc.etat                                AS etat_client,
    a.categorie,
    a.prix_total,
    a.delai_livraison,
    a.retard,
    a.note,
    a.meme_etat
FROM dw.score_mecontentement sc
JOIN dw.apprentissage_mecontentement a ON a.order_id = sc.order_id
JOIN (
    SELECT DISTINCT order_id, geo_client_key
    FROM dw.fact_ventes
) f                        ON f.order_id = a.order_id
JOIN dw.dim_geographie gc  ON gc.geo_key = f.geo_client_key;

-- =============================================================
-- CHARGEMENT DES SCORES
-- 1) Par le notebook (psycopg2 / execute_values) : automatique.
-- 2) Ou depuis le CSV exporte par le notebook, si pas de connexion
--    directe depuis Python (a decommenter dans pgAdmin) :
-- =============================================================
-- COPY dw.score_mecontentement (order_id, probabilite, classe_predite, date_calcul)
-- FROM 'C:/temp/olist_data/scores_mecontentement.csv'
-- WITH (FORMAT CSV, HEADER TRUE, ENCODING 'UTF8');

-- Verifications.
SELECT COUNT(*) AS lignes_scorees,
       SUM(classe_predite) AS nb_predits_mecontents,
       MIN(probabilite) AS proba_min,
       MAX(probabilite) AS proba_max
FROM dw.score_mecontentement;

-- Top 20 des commandes a risque pour la page "Clients a risque".
SELECT *
FROM dw.v_clients_a_risque
ORDER BY probabilite DESC
LIMIT 20;
