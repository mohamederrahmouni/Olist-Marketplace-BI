-- Olist BI - Etape 3 - version finale (basee sur la version B)
-- Grain : article de commande. CA = SUM(prix), hors frais de port.
-- Les indicateurs de livraison et satisfaction sont calcules par commande.
-- Les indicateurs vendeurs sont calcules par couple vendeur/commande.
\set ON_ERROR_STOP on

-- Q1 : Evolution mensuelle des ventes (mois sans ventes inclus).
WITH mensuel AS (
    SELECT
        DATE_TRUNC('month', d.date_complet)::date AS mois,
        SUM(f.prix)                AS ca,
        COUNT(DISTINCT f.order_id) AS nb_commandes
    FROM dw.fact_ventes f
    JOIN dw.dim_date d ON d.date_key = f.date_achat_key
    GROUP BY 1
)
SELECT
    mois,
    ca,
    nb_commandes,
    ROUND(ca / NULLIF(nb_commandes, 0), 2) AS panier_moyen,
    ROUND(
        (ca - LAG(ca) OVER (ORDER BY mois))
        / NULLIF(LAG(ca) OVER (ORDER BY mois), 0) * 100,
        2
    ) AS evolution_ca_pct
FROM mensuel
ORDER BY mois;
-- Interpretation : Le CA culmine en novembre 2017 a 1 010 271,37 BRL (+52,10 %). Les commandes passent de 4 568 a 7 451, tandis que le panier recule de 145,41 a 135,59 BRL : le pic est lie au volume.

-- Q2 : Top 10 categories et part du CA total.
WITH categories AS (
    SELECT p.categorie_anglais AS categorie, SUM(f.prix) AS ca
    FROM dw.fact_ventes f JOIN dw.dim_produit p USING (produit_key)
    GROUP BY 1
)
SELECT categorie, ca, ROUND(100 * ca / NULLIF(SUM(ca) OVER (), 0), 2) AS part_ca_pct
FROM categories ORDER BY ca DESC, categorie LIMIT 10;
-- Interpretation : Les dix premieres categories totalisent 62,36 % du CA (8 475 957,56 BRL). Health_beauty arrive en tete (9,26 %), devant watches_gifts (8,87 %) et bed_bath_table (7,63 %).

-- Q3 : CA par Etat client et categorie, sous-totaux et total general.
SELECT CASE WHEN GROUPING(g.etat) = 1 THEN 'TOTAL GENERAL' ELSE g.etat::text END AS etat,
       CASE WHEN GROUPING(p.categorie_anglais) = 1 THEN 'TOUTES CATEGORIES'
            ELSE p.categorie_anglais END AS categorie,
       SUM(f.prix) AS ca
FROM dw.fact_ventes f
JOIN dw.dim_geographie g ON g.geo_key = f.geo_client_key
JOIN dw.dim_produit p USING (produit_key)
GROUP BY ROLLUP(g.etat, p.categorie_anglais)
ORDER BY GROUPING(g.etat), g.etat, GROUPING(p.categorie_anglais), p.categorie_anglais;
-- Interpretation : SP concentre 38,28 % du CA, soit 5 202 955,05 BRL. SP, RJ et MG totalisent 63,37 % du CA, ce qui justifie un ciblage regional des assortiments.

-- Q4 : Delai moyen et taux de retard par Etat client.
WITH commandes AS (
    SELECT DISTINCT f.order_id, g.etat, f.delai_livraison, f.retard
    FROM dw.fact_ventes f JOIN dw.dim_geographie g ON g.geo_key = f.geo_client_key
    WHERE f.delai_livraison IS NOT NULL AND f.retard IS NOT NULL
)
SELECT etat, COUNT(*) AS nb_commandes,
       ROUND(AVG(delai_livraison), 2) AS delai_moyen_jours,
       ROUND(100.0 * COUNT(*) FILTER (WHERE retard > 0) / NULLIF(COUNT(*), 0), 2) AS taux_retard_pct
FROM commandes GROUP BY etat ORDER BY etat;
-- Interpretation : SP affiche 8,70 jours et 4,49 % de retard, contre 15,24 jours et 12,10 % a RJ. RR atteint 29,34 jours sur seulement 41 commandes, ce qui appelle a la prudence.

-- Q5 : Top 5 Etats les moins bien servis (taux de retard decroissant).
WITH commandes AS (
    SELECT DISTINCT f.order_id, g.etat, f.delai_livraison, f.retard
    FROM dw.fact_ventes f JOIN dw.dim_geographie g ON g.geo_key = f.geo_client_key
    WHERE f.delai_livraison IS NOT NULL AND f.retard IS NOT NULL
), indicateurs AS (
    SELECT etat, COUNT(*) AS nb_commandes, AVG(delai_livraison) AS delai_moyen,
           100.0 * COUNT(*) FILTER (WHERE retard > 0) / NULLIF(COUNT(*), 0) AS taux_retard
    FROM commandes GROUP BY etat
)
SELECT etat, nb_commandes, ROUND(delai_moyen, 2) AS delai_moyen_jours,
       ROUND(taux_retard, 2) AS taux_retard_pct
FROM indicateurs ORDER BY taux_retard DESC, delai_moyen DESC, etat LIMIT 5;
-- Interpretation : AL, MA, SE, PI et CE ont les cinq plus forts taux de retard (13,76 a 21,41 %). AL est prioritaire selon le taux, et CE merite aussi une action en raison de son volume.

-- Q6 : Satisfaction selon la ponctualite.
WITH commandes AS (
    SELECT DISTINCT order_id, retard, note FROM dw.fact_ventes
    WHERE retard IS NOT NULL AND note IS NOT NULL
)
SELECT CASE WHEN retard = 0 THEN 'A temps' ELSE 'En retard' END AS ponctualite,
       COUNT(*) AS nb_commandes_notees, ROUND(AVG(note), 2) AS note_moyenne
FROM commandes GROUP BY 1 ORDER BY 1;
-- Interpretation : La note moyenne est de 4,29 a temps contre 2,27 en retard, soit 2,02 points d ecart. Les 6 382 commandes tardives representent 6,66 % des commandes notees a retard calculable, avec une satisfaction nettement inferieure.

-- Q7 : Satisfaction par tranche de retard.
WITH commandes AS (
    SELECT DISTINCT order_id, retard, note FROM dw.fact_ventes
    WHERE retard IS NOT NULL AND note IS NOT NULL
), tranches AS (
    SELECT note, CASE WHEN retard = 0 THEN 1 WHEN retard <= 3 THEN 2
                      WHEN retard <= 7 THEN 3 ELSE 4 END AS tranche
    FROM commandes
)
SELECT CASE tranche WHEN 1 THEN '0' WHEN 2 THEN '1-3' WHEN 3 THEN '4-7' ELSE '>7' END AS retard_jours,
       COUNT(*) AS nb_commandes_notees, ROUND(AVG(note), 2) AS note_moyenne
FROM tranches GROUP BY tranche ORDER BY tranche;
-- Interpretation : La note baisse de 4,29 a 3,29, puis 2,10 et 1,70 avec les tranches croissantes de retard. Cette association suggere des alertes precoces et une priorite aux retards prolonges, sans prouver la causalite.

-- Q8 : Classement des vendeurs par Etat selon le CA.
WITH commandes_vendeurs AS (
    SELECT f.vendeur_key, g.etat, f.order_id, SUM(f.prix) AS ca, MAX(f.note) AS note
    FROM dw.fact_ventes f JOIN dw.dim_geographie g ON g.geo_key = f.geo_vendeur_key
    GROUP BY f.vendeur_key, g.etat, f.order_id
), vendeurs AS (
    SELECT vendeur_key, etat, SUM(ca) AS ca, COUNT(*) AS nb_commandes,
           AVG(note) AS note_moyenne FROM commandes_vendeurs GROUP BY vendeur_key, etat
)
SELECT v.etat, d.seller_id, v.ca, v.nb_commandes, ROUND(v.note_moyenne, 2) AS note_moyenne,
       RANK() OVER (PARTITION BY v.etat ORDER BY v.ca DESC) AS rang
FROM vendeurs v JOIN dw.dim_vendeur d USING (vendeur_key)
ORDER BY v.etat, rang, d.seller_id;
-- Interpretation : Le classement couvre 3 095 vendeurs ; en BA, le premier realise 222 776,05 BRL, soit 12,7 fois le deuxieme. A SP, le leader atteint 229 472,63 BRL sur 1 132 commandes, ce qui illustre l interet du suivi regional.

-- Q9 : Vendeurs a surveiller (>=20 commandes et note moyenne <3).
WITH commandes_vendeurs AS (
    SELECT vendeur_key, order_id, SUM(prix) AS ca, MAX(note) AS note
    FROM dw.fact_ventes GROUP BY vendeur_key, order_id
)
SELECT d.seller_id, COUNT(*) AS nb_commandes, COUNT(c.note) AS nb_commandes_notees,
       SUM(c.ca) AS ca, ROUND(AVG(c.note), 2) AS note_moyenne
FROM commandes_vendeurs c JOIN dw.dim_vendeur d USING (vendeur_key)
GROUP BY d.seller_id
HAVING COUNT(*) >= 20 AND AVG(c.note) < 3
ORDER BY AVG(c.note), nb_commandes DESC, d.seller_id;
-- Interpretation : Sept vendeurs repondent au critere, pour 80 388,12 BRL (0,59 % du CA total), avec des notes entre 1,26 et 2,96. Le vendeur avec 202 commandes et une note de 2,70 merite une attention particuliere compte tenu de son volume.

