
-- verefications du nombre des lignes 

SELECT 'orders' AS table_name, COUNT(*) AS total FROM src.olist_orders
UNION ALL
SELECT 'order_items', COUNT(*) FROM src.olist_order_items
UNION ALL
SELECT 'order_payments', COUNT(*) FROM src.olist_order_payments
UNION ALL
SELECT 'order_reviews', COUNT(*) FROM src.olist_order_reviews
UNION ALL
SELECT 'customers', COUNT(*) FROM src.olist_customers
UNION ALL
SELECT 'sellers', COUNT(*) FROM src.olist_sellers
UNION ALL
SELECT 'products', COUNT(*) FROM src.olist_products
UNION ALL
SELECT 'geolocation', COUNT(*) FROM src.olist_geolocation
UNION ALL
SELECT 'category_translation', COUNT(*) FROM src.product_category_name_translation;

-- Controle 1 (commandes sans date de livraison)

SELECT COUNT(*) AS commandes_sans_livraison
FROM src.olist_orders
WHERE order_delivered_customer_date IS NULL;

-- Controle 2 (Produits sans categorie)

SELECT COUNT(*) AS produits_sans_categorie
FROM src.olist_products
WHERE product_category_name IS NULL;

-- Controle 3 (Commande avec plusieurs avis)

SELECT order_id, COUNT(*) AS nombre_avis
FROM src.olist_order_reviews
GROUP BY order_id
HAVING COUNT(*) > 1
ORDER BY nombre_avis DESC;

-- nombre de commande avec plusieurs avis 

SELECT COUNT(*) AS commandes_avec_plusieurs_avis
FROM ( SELECT order_id
    FROM src.olist_order_reviews
    GROUP BY order_id
    HAVING COUNT(*) > 1
) AS multiple_reviews;


-- Controle 4 (Ecart)


WITH pay AS (SELECT order_id, SUM(payment_value) AS total_paye
    FROM src.olist_order_payments
    GROUP BY order_id),
it AS ( SELECT order_id, SUM(price + freight_value) AS total_commande
    FROM src.olist_order_items
    GROUP BY order_id)
	
SELECT COUNT(*) AS nb_commandes_avec_ecart
FROM pay
FULL JOIN it USING (order_id)
WHERE total_paye IS NULL OR total_commande IS NULL OR ABS(
    COALESCE(total_paye, 0) - COALESCE(total_commande, 0)
) > 0.01;


-- Controles complementaires 

-- Catégories non nulles sans traduction anglaise
SELECT COUNT(DISTINCT p.product_category_name) AS nb_categories_sans_traduction
FROM src.olist_products p
LEFT JOIN src.product_category_name_translation t
  ON p.product_category_name = t.product_category_name
WHERE NULLIF(p.product_category_name, '') IS NOT NULL
  AND t.product_category_name_english IS NULL;


-- Incohérence : statut "delivered" mais pas de date de livraison
SELECT COUNT(*) AS nb_delivered_sans_date
FROM src.olist_orders
WHERE order_status = 'delivered'
  AND order_delivered_customer_date IS NULL;





