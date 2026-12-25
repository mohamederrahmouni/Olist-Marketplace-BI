CREATE OR REPLACE VIEW dw.v_dashboard AS
SELECT
    f.order_id,
    f.order_item_id,
    da.date_complet                    AS date_achat,
    dl.date_complet                    AS date_livraison,
    de.date_complet                    AS date_estimee,
    gc.etat                            AS etat_client,
    gv.etat                            AS etat_vendeur,
    gc.etat || ', Brazil'              AS etat_client_carte,
    p.categorie_anglais,
    v.seller_id,
    s.statut_commande,
    f.prix,
    f.delai_livraison,
    f.retard,
    f.note,
    CASE
        WHEN f.retard IS NULL             THEN 'Non livree'
        WHEN f.retard = 0                 THEN '0 (a temps/en avance)'
        WHEN f.retard BETWEEN 1 AND 3     THEN '1 a 3 jours'
        WHEN f.retard BETWEEN 4 AND 7     THEN '4 a 7 jours'
        ELSE 'Plus de 7 jours'
    END AS tranche_retard
FROM dw.fact_ventes f
JOIN dw.dim_date da       ON da.date_key = f.date_achat_key
LEFT JOIN dw.dim_date dl  ON dl.date_key = f.date_livraison_key   -- NULL si non livree
JOIN dw.dim_date de       ON de.date_key = f.date_estimee_key
JOIN dw.dim_geographie gc ON gc.geo_key  = f.geo_client_key
JOIN dw.dim_geographie gv ON gv.geo_key  = f.geo_vendeur_key
JOIN dw.dim_produit p     ON p.produit_key = f.produit_key
JOIN dw.dim_vendeur v     ON v.vendeur_key = f.vendeur_key
JOIN dw.dim_statut s      ON s.statut_key  = f.statut_key;




-- Vendeurs à surveiller (Q4.2)
CREATE OR REPLACE VIEW dw.v_vendeurs_a_surveiller AS
WITH par_commande AS (
    SELECT v.seller_id, gv.etat AS etat_vendeur, f.order_id,
           MAX(f.note) AS note_commande, SUM(f.prix) AS ca_commande
    FROM dw.fact_ventes f
    JOIN dw.dim_vendeur v     ON v.vendeur_key = f.vendeur_key
    JOIN dw.dim_geographie gv ON gv.geo_key    = f.geo_vendeur_key
    WHERE f.note IS NOT NULL
    GROUP BY v.seller_id, gv.etat, f.order_id
)
SELECT seller_id, etat_vendeur,
       COUNT(*) AS nb_commandes,
       ROUND(AVG(note_commande), 2) AS note_moyenne,
       ROUND(SUM(ca_commande), 2)   AS ca
FROM par_commande
GROUP BY seller_id, etat_vendeur
HAVING COUNT(*) >= 20 AND AVG(note_commande) < 3
ORDER BY note_moyenne ASC, nb_commandes DESC;

