CREATE DATABASE retail_analytics;

CREATE VIEW v_sales AS
SELECT 
  oi.order_id,
  o.order_date,
  c.customer_id,
  p.product_id,
  b.brand_name,
  g.category_name,
  s.store_id,
  st.staff_id,
  (oi.quantity * oi.list_price * (1 - oi.discount)) AS revenue
FROM order_items oi
JOIN orders o ON oi.order_id = o.order_id
JOIN customers c ON o.customer_id = c.customer_id
JOIN products p ON oi.product_id = p.product_id
JOIN brands b ON p.brand_id = b.brand_id
JOIN categories g ON p.category_id = g.category_id
JOIN stores s ON o.store_id = s.store_id
JOIN staffs st ON o.staff_id = st.staff_id;

CREATE TABLE customers (
    customer_id INT PRIMARY KEY,
    first_name VARCHAR(50),
    last_name VARCHAR(50),
    phone VARCHAR(20),
    email VARCHAR(100),
    street VARCHAR(100),
    city VARCHAR(100),
    state VARCHAR(50),
    zip_code VARCHAR(10)
);

CREATE TABLE staffs (
    staff_id INT PRIMARY KEY,
    first_name VARCHAR(50),
    last_name VARCHAR(50),
    email VARCHAR(100),
    phone VARCHAR(20),
    active TINYINT,
    store_id INT,
    manager_id INT,
    FOREIGN KEY (manager_id) REFERENCES staffs(staff_id)
);

CREATE TABLE stores (
    store_id INT PRIMARY KEY,
    store_name VARCHAR(100),
    phone VARCHAR(20),
    email VARCHAR(100),
    street VARCHAR(100),
    city VARCHAR(100),
    state VARCHAR(50),
    zip_code VARCHAR(10)
);

CREATE TABLE brands (
    brand_id INT PRIMARY KEY,
    brand_name VARCHAR(100)
);

CREATE TABLE categories (
    category_id INT PRIMARY KEY,
    category_name VARCHAR(100)
);

CREATE TABLE products (
    product_id INT PRIMARY KEY,
    product_name VARCHAR(100),
    brand_id INT,
    category_id INT,
    model_year INT,
    list_price DECIMAL(10,2),
    FOREIGN KEY (brand_id) REFERENCES brands(brand_id),
    FOREIGN KEY (category_id) REFERENCES categories(category_id)
);

CREATE TABLE orders (
    order_id INT PRIMARY KEY,
    customer_id INT,
	status VARCHAR(50),
    order_date DATE,
    required_date DATE,
    shipped_date DATE,
    store_id INT,
    staff_id INT,
    FOREIGN KEY (customer_id) REFERENCES customers(customer_id),
    FOREIGN KEY (store_id) REFERENCES stores(store_id),
    FOREIGN KEY (staff_id) REFERENCES staffs(staff_id)
);

drop table oders;

CREATE TABLE order_items (
    order_id INT,
    item_id INT,
    product_id INT,
    quantity INT,
    list_price DECIMAL(10,2),
    discount DECIMAL(5,2),
    PRIMARY KEY (order_id, item_id),
    FOREIGN KEY (order_id) REFERENCES orders(order_id),
    FOREIGN KEY (product_id) REFERENCES products(product_id)
);

CREATE TABLE stocks (
    store_id INT,
    product_id INT,
    quantity INT,
    PRIMARY KEY (store_id, product_id),
    FOREIGN KEY (store_id) REFERENCES stores(store_id),
    FOREIGN KEY (product_id) REFERENCES products(product_id)
);


select * from brands;

select * from categories;

select * from customers;

select * from order_items;

select * from orders;

select * from products;

select * from staffs;

select * from stocks;

select * from stores;

DROP TABLE IF EXISTS orders_stage;
CREATE TABLE orders_stage (
  order_id           INT,
  customer_id        INT,
  order_date_str     VARCHAR(20),
  required_date_str  VARCHAR(20),
  shipped_date_str   VARCHAR(20),
  order_status       VARCHAR(50),
  store_id           INT,
  staff_id           INT
);

select * from orders_stage;

-- Accepts DD-MM-YYYY or DD/MM/YYYY
SET @pat := '^[0-9]{1,2}[-/][0-9]{1,2}[-/][0-9]{4}$';

INSERT INTO orders
  (order_id, customer_id, order_date, required_date, shipped_date, status, store_id, staff_id)
SELECT
  s.order_id,
  s.customer_id,

  /* order_date */
  CASE
    WHEN s.order_date_str REGEXP @pat
      THEN STR_TO_DATE(REPLACE(s.order_date_str,'/','-'), '%d-%m-%Y')
    ELSE NULL
  END,

  /* required_date */
  CASE
    WHEN s.required_date_str REGEXP @pat
      THEN STR_TO_DATE(REPLACE(s.required_date_str,'/','-'), '%d-%m-%Y')
    ELSE NULL
  END,

  /* shipped_date (NULL if invalid/blank/junk) */
  CASE
    WHEN s.shipped_date_str REGEXP @pat
      THEN STR_TO_DATE(REPLACE(s.shipped_date_str,'/','-'), '%d-%m-%Y')
    ELSE NULL
  END,

  s.order_status,          -- CSV column name -> table column `status`
  s.store_id,
  s.staff_id
FROM orders_stage s
JOIN customers c ON c.customer_id = s.customer_id
JOIN stores    st ON st.store_id   = s.store_id
JOIN staffs    sf ON sf.staff_id   = s.staff_id
WHERE s.order_date_str    REGEXP @pat
  AND s.required_date_str REGEXP @pat
ON DUPLICATE KEY UPDATE
  customer_id   = VALUES(customer_id),
  order_date    = VALUES(order_date),
  required_date = VALUES(required_date),
  shipped_date  = VALUES(shipped_date),
  status        = VALUES(status),
  store_id      = VALUES(store_id),
  staff_id      = VALUES(staff_id);

SELECT COUNT(*) AS orders_rows FROM orders;
SELECT * FROM orders ORDER BY order_id LIMIT 10;

/* ========= 0) Helpful check: parents loaded? ========= */
SELECT 'brands',COUNT(*) FROM brands
UNION ALL SELECT 'categories',COUNT(*) FROM categories
UNION ALL SELECT 'customers',COUNT(*) FROM customers
UNION ALL SELECT 'stores',COUNT(*) FROM stores
UNION ALL SELECT 'staffs',COUNT(*) FROM staffs
UNION ALL SELECT 'products',COUNT(*) FROM products
UNION ALL SELECT 'orders',COUNT(*) FROM orders
UNION ALL SELECT 'order_items',COUNT(*) FROM order_items
UNION ALL SELECT 'stocks',COUNT(*) FROM stocks;

/* ========= 1) Revenue formula =========
   net_amount = quantity * list_price * (1 - discount)
   discount_amount = quantity * list_price * discount
*/

/* ========= 2) Canonical sales view (use this everywhere) ========= */
DROP VIEW IF EXISTS v_sales_detail;
CREATE VIEW v_sales_detail AS
SELECT
    o.order_id,
    o.customer_id,
    o.store_id,
    o.staff_id,
    o.status,
    o.order_date,
    o.required_date,
    o.shipped_date,
    DATEDIFF(o.shipped_date, o.order_date)      AS days_to_ship,
    DATEDIFF(o.shipped_date, o.required_date)   AS days_late,        -- >0 = late

    oi.item_id,
    oi.product_id,
    p.product_name,
    p.brand_id,
    p.category_id,
    p.model_year,
    p.list_price          AS product_list_price, -- catalog price

    b.brand_name,
    c.category_name,

    s.store_name,          -- if your stores table has these
    s.city,
    s.state,

    st.first_name  AS staff_first_name,
    st.last_name   AS staff_last_name,

    cust.first_name AS customer_first_name,
    cust.last_name  AS customer_last_name,

    oi.quantity,
    oi.list_price   AS trans_list_price,         -- price used in order item
    oi.discount,

    (oi.quantity * oi.list_price)                      AS gross_amount,
    (oi.quantity * oi.list_price * oi.discount)        AS discount_amount,
    (oi.quantity * oi.list_price * (1 - oi.discount))  AS net_amount
FROM orders o
JOIN order_items oi ON oi.order_id = o.order_id
JOIN products p     ON p.product_id = oi.product_id
JOIN brands b       ON b.brand_id = p.brand_id
JOIN categories c   ON c.category_id = p.category_id
JOIN stores s       ON s.store_id = o.store_id
JOIN staffs st      ON st.staff_id = o.staff_id
JOIN customers cust ON cust.customer_id = o.customer_id;

## 1)Top - selling brands(overall,by store, by stage/region)

/* Overall top brands */
SELECT brand_name,
       ROUND(SUM(net_amount),2) AS revenue,
       SUM(quantity)            AS units
FROM v_sales_detail
GROUP BY brand_name
ORDER BY revenue DESC;

/* Top brands by store */
SELECT store_id, store_name,
       brand_name,
       ROUND(SUM(net_amount),2) AS revenue,
       SUM(quantity)            AS units
FROM v_sales_detail
GROUP BY store_id, store_name, brand_name
ORDER BY store_id, revenue DESC;

/* Top brands by state (or city) — keep the one you have */
SELECT state,
       brand_name,
       ROUND(SUM(net_amount),2) AS revenue,
       SUM(quantity)            AS units
FROM v_sales_detail
GROUP BY state, brand_name
ORDER BY state, revenue DESC;

## 2) Staff performance (sales handled)

/* Revenue & orders handled by staff */
SELECT staff_id,
       CONCAT(staff_first_name,' ',staff_last_name) AS staff_name,
       COUNT(DISTINCT order_id)                     AS orders_handled,
       SUM(quantity)                                AS units_sold,
       ROUND(SUM(net_amount),2)                     AS revenue
FROM v_sales_detail
GROUP BY staff_id, staff_first_name, staff_last_name
ORDER BY revenue DESC;

/* Staff performance by store */
SELECT store_id, store_name,
       staff_id, CONCAT(staff_first_name,' ',staff_last_name) AS staff_name,
       COUNT(DISTINCT order_id) AS orders_handled,
       ROUND(SUM(net_amount),2) AS revenue
FROM v_sales_detail
GROUP BY store_id, store_name, staff_id, staff_first_name, staff_last_name
ORDER BY store_id, revenue DESC;

## 3) Track orders & fulfillment status

/* Orders by status */
SELECT status, COUNT(*) AS orders
FROM orders
GROUP BY status
ORDER BY orders DESC;

/* Fulfillment KPIs: shipped on time vs late vs not shipped */
SELECT
  SUM(CASE WHEN shipped_date IS NULL THEN 1 ELSE 0 END)                                             AS not_shipped,
  SUM(CASE WHEN shipped_date IS NOT NULL AND shipped_date <= required_date THEN 1 ELSE 0 END)       AS shipped_on_time,
  SUM(CASE WHEN shipped_date IS NOT NULL AND shipped_date >  required_date THEN 1 ELSE 0 END)       AS shipped_late
FROM orders;

/* List of late shipments with delay days */
SELECT o.order_id, o.customer_id, o.store_id, o.staff_id, o.order_date, o.required_date, o.shipped_date,
       DATEDIFF(o.shipped_date, o.required_date) AS days_late
FROM orders o
WHERE o.shipped_date IS NOT NULL
  AND o.required_date IS NOT NULL
  AND o.shipped_date > o.required_date
ORDER BY days_late DESC;

## 4) Most “profitable” categories (use net revenue)

/* Revenue by category (proxy for profitability) */
SELECT category_name,
       ROUND(SUM(net_amount),2) AS revenue,
       SUM(quantity)            AS units
FROM v_sales_detail
GROUP BY category_name
ORDER BY revenue DESC;

## 5) Inventory: stock levels & low-stock alerts

/* Current stock by store & product */
SELECT st.store_id, s.store_name, s.city, s.state,
       st.product_id, p.product_name, b.brand_name, c.category_name,
       st.quantity AS stock_qty
FROM stocks st
JOIN stores s     ON s.store_id = st.store_id
JOIN products p   ON p.product_id = st.product_id
JOIN brands b     ON b.brand_id = p.brand_id
JOIN categories c ON c.category_id = p.category_id
ORDER BY st.store_id, p.product_name;

/* Low-stock items (tune the threshold) */
SET @threshold := 10;
SELECT st.store_id, s.store_name,
       st.product_id, p.product_name,
       st.quantity AS stock_qty
FROM stocks st
JOIN stores s   ON s.store_id = st.store_id
JOIN products p ON p.product_id = st.product_id
WHERE st.quantity < @threshold
ORDER BY st.store_id, stock_qty ASC;

/* Top 20 fastest-moving products (by units sold) */
SELECT product_id, product_name, brand_name, category_name,
       SUM(quantity) AS units_sold,
       ROUND(SUM(net_amount),2) AS revenue
FROM v_sales_detail
GROUP BY product_id, product_name, brand_name, category_name
ORDER BY units_sold DESC
LIMIT 20;

## 6) Order trends (daily / monthly) + seasonality

/* Daily trend */
SELECT DATE(order_date) AS order_day,
       COUNT(DISTINCT order_id) AS orders,
       ROUND(SUM(net_amount),2) AS revenue
FROM v_sales_detail
GROUP BY DATE(order_date)
ORDER BY order_day;

/* Monthly trend */
SELECT DATE_FORMAT(order_date, '%Y-%m') AS ym,
       COUNT(DISTINCT order_id) AS orders,
       ROUND(SUM(net_amount),2) AS revenue
FROM v_sales_detail
GROUP BY DATE_FORMAT(order_date, '%Y-%m')
ORDER BY ym;

/* Weekday pattern */
SELECT DAYNAME(order_date) AS weekday,
       COUNT(DISTINCT order_id) AS orders,
       ROUND(SUM(net_amount),2) AS revenue
FROM v_sales_detail
GROUP BY DAYNAME(order_date)
ORDER BY orders DESC;

## 7) Customer concentration & spend

/* Top customers by revenue */
SELECT customer_id,
       CONCAT(customer_first_name,' ',customer_last_name) AS customer_name,
       COUNT(DISTINCT order_id) AS orders,
       ROUND(SUM(net_amount),2) AS revenue
FROM v_sales_detail
GROUP BY customer_id, customer_first_name, customer_last_name
ORDER BY revenue DESC
LIMIT 50;

/* Customer order frequency (simple) */
SELECT customer_id,
       COUNT(DISTINCT order_id) AS orders,
       MIN(order_date) AS first_order,
       MAX(order_date) AS last_order,
       DATEDIFF(MAX(order_date), MIN(order_date)) AS days_span
FROM v_sales_detail
GROUP BY customer_id
ORDER BY orders DESC;

## 8) Optional: RFM buckets (for segmentation later)

/* RFM using the latest date in dataset as 'today' */
SET @today := (SELECT COALESCE(MAX(order_date), CURRENT_DATE()) FROM orders);

WITH cust AS (
  SELECT customer_id,
         MAX(order_date) AS last_order,
         COUNT(DISTINCT order_id) AS freq,
         SUM(net_amount) AS monetary
  FROM v_sales_detail
  GROUP BY customer_id
)
SELECT customer_id,
       DATEDIFF(@today, last_order) AS recency_days,
       freq AS frequency,
       ROUND(monetary,2) AS monetary,
       CASE
         WHEN DATEDIFF(@today, last_order) <= 30 THEN 'R1'
         WHEN DATEDIFF(@today, last_order) <= 90 THEN 'R2'
         WHEN DATEDIFF(@today, last_order) <= 180 THEN 'R3'
         ELSE 'R4'
       END AS R_bucket,
       CASE
         WHEN freq >= 10 THEN 'F1'
         WHEN freq >= 5  THEN 'F2'
         WHEN freq >= 2  THEN 'F3'
         ELSE 'F4'
       END AS F_bucket,
       CASE
         WHEN monetary >= 5000 THEN 'M1'
         WHEN monetary >= 2000 THEN 'M2'
         WHEN monetary >= 500  THEN 'M3'
         ELSE 'M4'
       END AS M_bucket
FROM cust;


## 9) Handy views for Power BI (plug-and-play)

DROP VIEW IF EXISTS v_kpi_daily;
CREATE VIEW v_kpi_daily AS
SELECT DATE(order_date) AS order_day,
       COUNT(DISTINCT order_id) AS orders,
       COUNT(DISTINCT customer_id) AS customers,
       ROUND(SUM(net_amount),2) AS revenue
FROM v_sales_detail
GROUP BY DATE(order_date);

DROP VIEW IF EXISTS v_sales_by_store_brand;
CREATE VIEW v_sales_by_store_brand AS
SELECT store_id, store_name, brand_name,
       ROUND(SUM(net_amount),2) AS revenue,
       SUM(quantity) AS units
FROM v_sales_detail
GROUP BY store_id, store_name, brand_name;

DROP VIEW IF EXISTS v_staff_performance;
CREATE VIEW v_staff_performance AS
SELECT staff_id,
       CONCAT(staff_first_name,' ',staff_last_name) AS staff_name,
       store_id, store_name,
       COUNT(DISTINCT order_id) AS orders_handled,
       SUM(quantity) AS units_sold,
       ROUND(SUM(net_amount),2) AS revenue
FROM v_sales_detail
GROUP BY staff_id, staff_first_name, staff_last_name, store_id, store_name;

DROP VIEW IF EXISTS v_order_fulfillment;
CREATE VIEW v_order_fulfillment AS
SELECT o.order_id, o.customer_id, o.store_id, o.staff_id, o.status,
       o.order_date, o.required_date, o.shipped_date,
       CASE
         WHEN o.shipped_date IS NULL THEN 'Not Shipped'
         WHEN o.shipped_date <= o.required_date THEN 'On Time'
         ELSE 'Late'
       END AS fulfillment_flag,
       DATEDIFF(o.shipped_date, o.required_date) AS days_late
FROM orders o;

SET sql_notes = 0;
DROP VIEW IF EXISTS v_order_fulfillment;
SET sql_notes = 1;

DROP VIEW IF EXISTS v_order_fulfillment;
CREATE VIEW v_order_fulfillment AS
SELECT
  o.order_id,
  o.customer_id,
  o.store_id,
  s.store_name,     -- remove if not in your table
  o.staff_id,
  CONCAT(st.first_name,' ',st.last_name) AS staff_name,  -- remove if needed
  o.status,
  o.order_date,
  o.required_date,
  o.shipped_date,
  CASE
    WHEN o.shipped_date IS NULL THEN 'Not Shipped'
    WHEN o.required_date IS NULL THEN 'Unknown'
    WHEN o.shipped_date <= o.required_date THEN 'On Time'
    ELSE 'Late'
  END AS fulfillment_flag,
  CASE
    WHEN o.shipped_date IS NULL OR o.required_date IS NULL THEN NULL
    ELSE DATEDIFF(o.shipped_date, o.required_date)
  END AS days_late
FROM orders o
LEFT JOIN stores s ON s.store_id = o.store_id
LEFT JOIN staffs st ON st.staff_id = o.staff_id;

SHOW FULL TABLES WHERE Table_type = 'VIEW';

SELECT * FROM v_order_fulfillment ORDER BY days_late DESC LIMIT 20;

## 1) Performance & QA (run once)
-- SPEED: helpful indexes (run once; ignore if you already created similar)
CREATE INDEX ix_orders_dates         ON orders(order_date, required_date, shipped_date);
CREATE INDEX ix_orders_staff_store   ON orders(staff_id, store_id);
CREATE INDEX ix_orders_customer      ON orders(customer_id, status);

CREATE INDEX ix_orderitems_order     ON order_items(order_id);
CREATE INDEX ix_orderitems_product   ON order_items(product_id);

CREATE INDEX ix_products_brand_cat   ON products(brand_id, category_id);
CREATE INDEX ix_stocks_store_product ON stocks(store_id, product_id);

-- QA: basic referential sanity (should be zero rows)
SELECT COUNT(*) AS orphan_order_items_no_order
FROM order_items oi LEFT JOIN orders o ON o.order_id = oi.order_id
WHERE o.order_id IS NULL;

SELECT COUNT(*) AS orphan_order_items_no_product
FROM order_items oi LEFT JOIN products p ON p.product_id = oi.product_id
WHERE p.product_id IS NULL;

-- QA: negative or weird values (should be 0)
SELECT COUNT(*) AS neg_qty_or_price
FROM order_items WHERE quantity <= 0 OR list_price < 0 OR discount < 0 OR discount > 1;

-- QA: date logic (should be 0 or explainable)
SELECT COUNT(*) AS shipped_before_order
FROM orders WHERE shipped_date IS NOT NULL AND order_date IS NOT NULL AND shipped_date < order_date;

## 2) Helpful extra summary views

-- monthly store revenue
DROP VIEW IF EXISTS v_monthly_store;
CREATE VIEW v_monthly_store AS
SELECT DATE_FORMAT(order_date,'%Y-%m') AS ym,
       store_id, store_name,
       ROUND(SUM(net_amount),2) AS revenue,
       COUNT(DISTINCT order_id) AS orders,
       SUM(quantity) AS units
FROM v_sales_detail
GROUP BY DATE_FORMAT(order_date,'%Y-%m'), store_id, store_name;

-- brand x category matrix
DROP VIEW IF EXISTS v_brand_category_sales;
CREATE VIEW v_brand_category_sales AS
SELECT brand_name, category_name,
       ROUND(SUM(net_amount),2) AS revenue,
       SUM(quantity) AS units
FROM v_sales_detail
GROUP BY brand_name, category_name;

-- 30-day sales velocity per product (for inventory)
DROP VIEW IF EXISTS v_product_velocity_30d;
CREATE VIEW v_product_velocity_30d AS
SELECT product_id, product_name, brand_name, category_name,
       SUM(CASE WHEN order_date >= DATE_SUB((SELECT COALESCE(MAX(order_date),CURDATE()) FROM orders), INTERVAL 30 DAY)
                THEN quantity ELSE 0 END) AS units_last_30d
FROM v_sales_detail
GROUP BY product_id, product_name, brand_name, category_name;

-- low stock with recent demand
DROP VIEW IF EXISTS v_restock_candidates;
CREATE VIEW v_restock_candidates AS
SELECT st.store_id, s.store_name, st.product_id, p.product_name, b.brand_name,
       st.quantity AS stock_qty,
       v.units_last_30d
FROM stocks st
JOIN stores s  ON s.store_id = st.store_id
JOIN products p ON p.product_id = st.product_id
JOIN brands b   ON b.brand_id = p.brand_id
LEFT JOIN v_product_velocity_30d v ON v.product_id = st.product_id
WHERE st.quantity < 10
ORDER BY st.store_id, st.quantity, v.units_last_30d DESC;


## 4) Extra analytic queries

-- Top 20 products by revenue
SELECT product_id, product_name, brand_name, category_name,
       ROUND(SUM(net_amount),2) AS revenue, SUM(quantity) AS units
FROM v_sales_detail
GROUP BY product_id, product_name, brand_name, category_name
ORDER BY revenue DESC
LIMIT 20;

-- AOV by store
SELECT store_id, store_name,
       ROUND(SUM(net_amount)/NULLIF(COUNT(DISTINCT order_id),0),2) AS avg_order_value
FROM v_sales_detail
GROUP BY store_id, store_name
ORDER BY avg_order_value DESC;

-- Late shipment rate by store
SELECT store_id, store_name,
       SUM(CASE WHEN fulfillment_flag='Late' THEN 1 ELSE 0 END) AS late_orders,
       COUNT(*) AS total,
       ROUND(100 * SUM(CASE WHEN fulfillment_flag='Late' THEN 1 ELSE 0 END) / COUNT(*), 2) AS late_pct
FROM v_order_fulfillment
GROUP BY store_id, store_name
ORDER BY late_pct DESC;

-- Repeat vs first-time customers
WITH firsts AS (
  SELECT customer_id, MIN(order_date) AS first_order
  FROM orders
  GROUP BY customer_id
)
SELECT
  SUM(CASE WHEN DATE(o.order_date) = DATE(f.first_order) THEN 1 ELSE 0 END) AS first_time_orders,
  SUM(CASE WHEN DATE(o.order_date) > DATE(f.first_order) THEN 1 ELSE 0 END) AS repeat_orders
FROM orders o
JOIN firsts f ON f.customer_id = o.customer_id;













