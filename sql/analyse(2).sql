-- ============================================================
-- QUESTION 1 — VENTES
-- ============================================================

-- Q1.1 : CA, nombre de commandes et panier moyen par mois
--        + évolution par rapport au mois précédent (LAG)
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
-- Interprétation :
-- 1) Le CA mensuel progresse globalement sur 2017-2018 avec des pics saisonniers
--    (notamment en fin d'année), tandis que 2016 reste un mois de démarrage très faible.
-- 2) Le panier moyen est relativement stable ; les variations du CA s'expliquent donc
--    surtout par l'évolution du nombre de commandes (effet volume).


-- Q1.2 : Les 10 catégories qui font le plus de CA, et leur part du CA total
WITH ca_categorie AS (
    SELECT
        p.categorie_anglais AS categorie,
        SUM(f.prix)         AS ca
    FROM dw.fact_ventes f
    JOIN dw.dim_produit p ON p.produit_key = f.produit_key
    GROUP BY p.categorie_anglais
)
SELECT
    RANK() OVER (ORDER BY ca DESC) AS rang,
    categorie,
    ca,
    ROUND(ca / NULLIF(SUM(ca) OVER (), 0) * 100, 2) AS part_ca_total_pct
FROM ca_categorie
ORDER BY ca DESC
LIMIT 10;
-- Interprétation :
-- 1) Les 10 premières catégories concentrent une part importante du CA total, ce qui
--    montre une dépendance de la marketplace à quelques familles de produits.
-- 2) Les catégories leaders identifiées par cette requête doivent être prioritaires
--    pour la gestion des stocks, la marge et les actions commerciales.



-- Q1.3 : CA par État (client) et par catégorie avec sous-totaux (ROLLUP)
SELECT
    COALESCE(gc.etat, 'TOTAL ETATS')                  AS etat_client,
    COALESCE(p.categorie_anglais, 'TOTAL CATEGORIES') AS categorie,
    SUM(f.prix)                AS ca,
    COUNT(DISTINCT f.order_id) AS nb_commandes
FROM dw.fact_ventes f
JOIN dw.dim_geographie gc ON gc.geo_key    = f.geo_client_key
JOIN dw.dim_produit    p  ON p.produit_key = f.produit_key
GROUP BY ROLLUP (gc.etat, p.categorie_anglais)
ORDER BY gc.etat NULLS LAST, p.categorie_anglais NULLS LAST;
-- Interprétation :
-- 1) Le CA est fortement concentré dans quelques États (notamment les plus peuplés
--    comme SP), comme le montrent les lignes de sous-total par État du ROLLUP.
-- 2) Le détail État/catégorie permet de cibler l'assortiment par région : certaines
--    catégories performent surtout dans les États à fort volume de commandes.



-- ============================================================
-- QUESTION 2 — LIVRAISON
-- ============================================================

-- Q2.1 : Délai moyen de livraison et taux de commandes en retard,
--        par État du client (commandes livrées uniquement)
WITH livraisons_par_commande AS (
    SELECT
        f.order_id,
        gc.etat                AS etat_client,
        MAX(f.delai_livraison) AS delai_livraison, -- jours (livraison - achat)
        MAX(f.retard)          AS retard            -- jours (livraison - estimée)
    FROM dw.fact_ventes f
    JOIN dw.dim_geographie gc ON gc.geo_key = f.geo_client_key
    WHERE f.retard IS NOT NULL        -- commandes livrées uniquement
    GROUP BY f.order_id, gc.etat
)
SELECT
    etat_client,
    COUNT(*)                                    AS nb_commandes_livrees,
    ROUND(AVG(delai_livraison), 1)              AS delai_moyen_jours,
    SUM(CASE WHEN retard > 0 THEN 1 ELSE 0 END) AS nb_commandes_en_retard,
    ROUND(
        SUM(CASE WHEN retard > 0 THEN 1 ELSE 0 END)::numeric
        / NULLIF(COUNT(*), 0) * 100,
        2
    ) AS taux_retard_pct
FROM livraisons_par_commande
GROUP BY etat_client
ORDER BY taux_retard_pct DESC, delai_moyen_jours DESC;
-- Interprétation :
-- 1) Le délai moyen et le taux de retard varient fortement selon l'État du client,
--    ce qui met en évidence des inégalités de performance logistique selon les régions.
-- 2) Le taux est calculé comme un rapport de deux sommes (commandes en retard /
--    commandes livrées), ce qui évite de biaiser l'indicateur par les moyennes de taux.


-- Q2.2 : Les 5 États les plus mal servis
WITH livraisons_par_commande AS (
    SELECT
        f.order_id,
        gc.etat                AS etat_client,
        MAX(f.delai_livraison) AS delai_livraison,
        MAX(f.retard)          AS retard
    FROM dw.fact_ventes f
    JOIN dw.dim_geographie gc ON gc.geo_key = f.geo_client_key
    WHERE f.retard IS NOT NULL
    GROUP BY f.order_id, gc.etat
)
SELECT
    etat_client,
    COUNT(*)                                    AS nb_commandes_livrees,
    ROUND(AVG(delai_livraison), 1)              AS delai_moyen_jours,
    SUM(CASE WHEN retard > 0 THEN 1 ELSE 0 END) AS nb_commandes_en_retard,
    ROUND(
        SUM(CASE WHEN retard > 0 THEN 1 ELSE 0 END)::numeric
        / NULLIF(COUNT(*), 0) * 100,
        2
    ) AS taux_retard_pct
FROM livraisons_par_commande
GROUP BY etat_client
ORDER BY taux_retard_pct DESC, delai_moyen_jours DESC
LIMIT 5;
-- Interprétation :
-- 1) Les 5 États affichés cumulent les taux de retard les plus élevés et doivent être
--    traités en priorité dans un plan d'amélioration de la logistique.
-- 2) L'analyse doit croiser taux et volume : un taux élevé sur un grand volume a un
--    impact business fort, tandis qu'un faible volume peut refléter un problème local.



-- ============================================================
-- QUESTION 3 — SATISFACTION
-- ============================================================

-- Q3.1 : Note moyenne selon à temps / en retard
WITH par_commande AS (
    SELECT
        f.order_id,
        MAX(f.retard) AS retard,   -- > 0 = en retard, 0 = à temps/en avance
        MAX(f.note)   AS note
    FROM dw.fact_ventes f
    WHERE f.retard IS NOT NULL
      AND f.note   IS NOT NULL
    GROUP BY f.order_id
)
SELECT
    CASE WHEN retard > 0 THEN 'En retard' ELSE 'A temps / en avance' END AS groupe_livraison,
    COUNT(*)            AS nb_commandes,
    ROUND(AVG(note), 2) AS note_moyenne
FROM par_commande
GROUP BY 1
ORDER BY note_moyenne DESC;
-- Interprétation :
-- 1) Les commandes livrées à temps obtiennent une note moyenne nettement supérieure
--    à celles livrées en retard, ce qui confirme l'impact négatif du retard sur la satisfaction.
-- 2) Le retard n'explique pas tout : des notes faibles existent aussi pour des livraisons
--    à temps, ce qui suggère d'autres facteurs (qualité produit, conformité, emballage).



-- Q3.2 : Note moyenne selon le nombre de jours de retard (0, 1-3, 4-7, > 7)
-- (dans le nouvel ETL, les avances sont ramenées à retard = 0)
WITH par_commande AS (
    SELECT
        f.order_id,
        MAX(f.retard) AS jours_retard,
        MAX(f.note)   AS note
    FROM dw.fact_ventes f
    WHERE f.retard IS NOT NULL
      AND f.note   IS NOT NULL
    GROUP BY f.order_id
)
SELECT
    CASE
        WHEN jours_retard = 0             THEN '0 (a temps / en avance)'
        WHEN jours_retard BETWEEN 1 AND 3 THEN '1 a 3 jours'
        WHEN jours_retard BETWEEN 4 AND 7 THEN '4 a 7 jours'
        ELSE 'Plus de 7 jours'
    END AS tranche_retard,
    COUNT(*)            AS nb_commandes,
    ROUND(AVG(note), 2) AS note_moyenne
FROM par_commande
GROUP BY 1
ORDER BY MIN(jours_retard);
-- Interprétation :
-- 1) La note moyenne diminue à mesure que le retard augmente, montrant une dégradation
--    progressive de la satisfaction client liée à la durée du retard.
-- 2) Les retards de plus de 7 jours sont les plus pénalisants et doivent déclencher des
--    actions préventives (alerte transporteur, geste commercial, suivi client).



-- ============================================================
-- QUESTION 4 — VENDEURS
-- ============================================================

-- Q4.1 : Classement des vendeurs par CA avec RANK(), à l'intérieur de chaque État
--        (État du vendeur = dim_geographie liée par geo_vendeur_key)
WITH ca_vendeur AS (
    SELECT
        gv.etat      AS etat_vendeur,
        v.seller_id,
        SUM(f.prix)                AS ca,
        COUNT(DISTINCT f.order_id) AS nb_commandes
    FROM dw.fact_ventes f
    JOIN dw.dim_vendeur    v  ON v.vendeur_key = f.vendeur_key
    JOIN dw.dim_geographie gv ON gv.geo_key    = f.geo_vendeur_key
    GROUP BY gv.etat, v.seller_id
)
SELECT
    etat_vendeur,
    RANK() OVER (PARTITION BY etat_vendeur ORDER BY ca DESC) AS rang_dans_etat,
    seller_id,
    ca,
    nb_commandes,
    ROUND(ca / NULLIF(SUM(ca) OVER (PARTITION BY etat_vendeur), 0) * 100, 2) AS part_ca_etat_pct
FROM ca_vendeur
ORDER BY etat_vendeur, rang_dans_etat;
-- Interprétation :
-- 1) Le classement met en évidence une forte concentration du CA : quelques vendeurs
--    dominent les ventes dans leur État tandis qu'une longue traîne réalise peu de volume.
-- 2) La part du CA dans l'État permet d'identifier les vendeurs stratégiques à fidéliser
--    et ceux qu'il faudrait accompagner pour augmenter leur performance.




-- Q4.2 : Vendeurs avec au moins 20 commandes et une note moyenne inférieure à 3
WITH par_commande_vendeur AS (
    SELECT
        v.seller_id,
        gv.etat     AS etat_vendeur,
        f.order_id,
        MAX(f.note) AS note_commande,
        SUM(f.prix) AS ca_commande
    FROM dw.fact_ventes f
    JOIN dw.dim_vendeur    v  ON v.vendeur_key = f.vendeur_key
    JOIN dw.dim_geographie gv ON gv.geo_key    = f.geo_vendeur_key
    WHERE f.note IS NOT NULL
    GROUP BY v.seller_id, gv.etat, f.order_id
)
SELECT
    seller_id,
    etat_vendeur,
    COUNT(*)                     AS nb_commandes,
    ROUND(AVG(note_commande), 2) AS note_moyenne,
    ROUND(SUM(ca_commande), 2)   AS ca
FROM par_commande_vendeur
GROUP BY seller_id, etat_vendeur
HAVING COUNT(*) >= 20
   AND AVG(note_commande) < 3
ORDER BY note_moyenne ASC, nb_commandes DESC;
-- Interprétation :
-- 1) Les vendeurs listés cumulent un volume significatif (>= 20 commandes) et une note
--    moyenne inférieure à 3, ce qui représente un risque pour la réputation de la marketplace.
-- 2) Ils doivent être priorisés pour un plan d'action (contrôle qualité, respect des délais,
--    accompagnement) ou une mise sous surveillance avant d'éventuelles sanctions.




