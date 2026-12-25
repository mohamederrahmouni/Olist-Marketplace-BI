-- Vider les tables 

TRUNCATE TABLE
  src.orders,
  src.order_items,
  src.customers,
  src.products,
  src.sellers,
  src.order_reviews,
  src.order_payments,
  src.geolocation,
  src.category_translation;

-- Chargement des tables 

COPY src.orders
FROM 'C:/temp/olist_data/olist_orders_dataset.csv'
WITH (FORMAT CSV, HEADER TRUE, ENCODING 'UTF8', DELIMITER ',');

COPY src.order_items
FROM 'C:/temp/olist_data/olist_order_items_dataset.csv'
WITH (FORMAT CSV, HEADER TRUE, ENCODING 'UTF8', DELIMITER ',');

COPY src.order_payments
FROM 'C:/temp/olist_data/olist_order_payments_dataset.csv'
WITH (FORMAT CSV, HEADER TRUE, ENCODING 'UTF8', DELIMITER ',');

COPY src.order_reviews
FROM 'C:/temp/olist_data/olist_order_reviews_dataset.csv'
WITH (FORMAT CSV, HEADER TRUE, ENCODING 'UTF8', DELIMITER ',');

COPY src.customers
FROM 'C:/temp/olist_data/olist_customers_dataset.csv'
WITH (FORMAT CSV, HEADER TRUE, ENCODING 'UTF8', DELIMITER ',');

COPY src.sellers
FROM 'C:/temp/olist_data/olist_sellers_dataset.csv'
WITH (FORMAT CSV, HEADER TRUE, ENCODING 'UTF8', DELIMITER ',');

COPY src.products
FROM 'C:/temp/olist_data/olist_products_dataset.csv'
WITH (FORMAT CSV, HEADER TRUE, ENCODING 'UTF8', DELIMITER ',');

COPY src.geolocation
FROM 'C:/temp/olist_data/olist_geolocation_dataset.csv'
WITH (FORMAT CSV, HEADER TRUE, ENCODING 'UTF8', DELIMITER ',');

COPY src.category_translation
FROM 'C:/temp/olist_data/product_category_name_translation.csv'
WITH (FORMAT CSV, HEADER TRUE, ENCODING 'UTF8', DELIMITER ',');
