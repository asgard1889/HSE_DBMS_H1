SET search_path TO dz1;

-- ************************************************************
-- Задача 1. Когорты и ретеншн 
-- ************************************************************
WITH first_buy AS (
    SELECT customer_id,
           date_trunc('month', min(created_at))::date AS cogort_month
    FROM orders
    WHERE status <> 'cancelled'
    GROUP BY customer_id
),
cogort_sizes AS (
    SELECT cogort_month, count(*) AS cogort_sizes
    FROM first_buy
    GROUP BY cogort_month
),
activity AS (
    SELECT fp.cogort_month,
           o.customer_id,
           (EXTRACT(YEAR  FROM age(date_trunc('month', o.created_at), fp.cogort_month)) * 12
          + EXTRACT(MONTH FROM age(date_trunc('month', o.created_at), fp.cogort_month)))::int AS month_num
    FROM first_buy fp
    JOIN orders o ON o.customer_id = fp.customer_id
    WHERE o.status <> 'cancelled'
)
SELECT
    to_char(cs.cogort_month, 'YYYY-MM') AS cogort_month,
    cs.cogort_sizes,
    round(100.0 * count(DISTINCT a.customer_id) FILTER (WHERE a.month_num = 0) / cs.cogort_sizes, 1) AS month_0,
    CASE WHEN cs.cogort_month + interval '1 month' <= date '2024-12-01'
         THEN round(100.0 * count(DISTINCT a.customer_id) FILTER (WHERE a.month_num = 1) / cs.cogort_sizes, 1) END AS month_1,
    CASE WHEN cs.cogort_month + interval '2 months' <= date '2024-12-01'
         THEN round(100.0 * count(DISTINCT a.customer_id) FILTER (WHERE a.month_num = 2) / cs.cogort_sizes, 1) END AS month_2,
    CASE WHEN cs.cogort_month + interval '3 months' <= date '2024-12-01'
         THEN round(100.0 * count(DISTINCT a.customer_id) FILTER (WHERE a.month_num = 3) / cs.cogort_sizes, 1) END AS month_3,
    CASE WHEN cs.cogort_month + interval '4 months' <= date '2024-12-01'
         THEN round(100.0 * count(DISTINCT a.customer_id) FILTER (WHERE a.month_num = 4) / cs.cogort_sizes, 1) END AS month_4,
    CASE WHEN cs.cogort_month + interval '5 months' <= date '2024-12-01'
         THEN round(100.0 * count(DISTINCT a.customer_id) FILTER (WHERE a.month_num = 5) / cs.cogort_sizes, 1) END AS month_5,
    CASE WHEN cs.cogort_month + interval '6 months' <= date '2024-12-01'
         THEN round(100.0 * count(DISTINCT a.customer_id) FILTER (WHERE a.month_num = 6) / cs.cogort_sizes, 1) END AS month_6
FROM cogort_sizes cs
LEFT JOIN activity a ON a.cogort_month = cs.cogort_month
GROUP BY cs.cogort_month, cs.cogort_sizes
ORDER BY cs.cogort_month;



-- ************************************************************
-- Задача 2а. Воронка  
-- ************************************************************
WITH steps AS (
    SELECT 
        event_type,
        CASE event_type 
            WHEN 'view' THEN 1 
            WHEN 'cart' THEN 2 
            WHEN 'order' THEN 3 
        END AS step,
        count(DISTINCT customer_id) AS users
    FROM events
    GROUP BY event_type
)
SELECT 
    step,
    event_type,
    users,
    round(100.0 * users / lag(users) OVER (ORDER BY step), 2) AS conversion_1,
    round(100.0 * users / first_value(users) OVER (ORDER BY step), 2) AS conversion_2
FROM steps
ORDER BY step;



-- ************************************************************
-- Задача 2б. Воронка  
-- ************************************************************
WITH weekly AS (
    SELECT 
        date_trunc('week', created_at)::date AS week,
        count(DISTINCT created_at::date) AS days,
        count(DISTINCT customer_id) FILTER (WHERE event_type = 'view') AS views,
        count(DISTINCT customer_id) FILTER (WHERE event_type = 'cart') AS carts,
        count(DISTINCT customer_id) FILTER (WHERE event_type = 'order') AS orders
    FROM events
    GROUP BY 1
)
SELECT 
    week,
    days,
    views,
    carts,
    orders,
    round(100.0 * carts / nullif(views, 0), 2) AS view_in_cart,
    round(100.0 * orders / nullif(carts, 0), 2) AS cart_in_order,
    round(100.0 * orders / nullif(views, 0), 2) AS view_in_order
FROM weekly
ORDER BY week;



-- ************************************************************
-- Задача 3а. Скользящие агрегаты  
-- ************************************************************
WITH calendar AS (
    SELECT generate_series(date '2024-01-01', date '2024-12-31', interval '1 day')::date AS date
),
daily AS (
    SELECT 
        o.created_at::date AS date,
        sum(oi.quantity * oi.unit_price) AS profit
    FROM orders o
    JOIN order_items oi ON o.order_id = oi.order_id
    WHERE o.status <> 'cancelled'
    GROUP BY 1
)
SELECT 
    c.date,
    coalesce(dr.profit, 0) AS daily,
    round(avg(coalesce(dr.profit, 0)) OVER (
        ORDER BY c.date ROWS BETWEEN 6 PRECEDING AND CURRENT ROW
    ), 2) AS avg_7d,
    sum(coalesce(dr.profit, 0)) OVER (
        PARTITION BY date_trunc('month', c.date) ORDER BY c.date
    ) AS mtd_profit
FROM calendar c
LEFT JOIN daily dr ON c.date = dr.date
ORDER BY c.date;




-- ************************************************************
-- Задача 3б. Скользящие агрегаты  
-- ************************************************************
WITH cat_monthly AS (
    SELECT 
        date_trunc('month', o.created_at)::date AS month_start,
        p.category,
        sum(oi.quantity * oi.unit_price) AS profit
    FROM orders o
    JOIN order_items oi ON o.order_id = oi.order_id
    JOIN products p ON oi.product_id = p.product_id
    WHERE o.status <> 'cancelled'
    GROUP BY 1, 2
),
cat_metrics AS (
    SELECT 
        month_start,
        category,
        profit,
        rank() OVER (PARTITION BY month_start ORDER BY profit DESC) AS place,
        round(100.0 * profit / sum(profit) OVER (PARTITION BY month_start), 2) AS category_share,
        round(100.0 * (profit - lag(profit) OVER (PARTITION BY category ORDER BY month_start)) 
              / lag(profit) OVER (PARTITION BY category ORDER BY month_start), 2) AS change_profit
    FROM cat_monthly
)
SELECT 
    to_char(month_start, 'YYYY-MM') AS month,
    place,
    category,
    profit,
    category_share,
    change_profit
FROM cat_metrics
WHERE place <= 3
ORDER BY month_start, place;


-- ************************************************************
-- Задача 4. Медленные запросы (оптимизация)
-- ************************************************************

-- 4.1 ДО:
EXPLAIN (ANALYZE, BUFFERS)
SELECT event_type, count(*)
FROM events
WHERE created_at::date = '2024-12-10'
GROUP BY event_type;

-- 4.1 ПОСЛЕ: индекс по времени
CREATE INDEX idx_events_created_at ON events (created_at);

EXPLAIN (ANALYZE, BUFFERS)
SELECT event_type, count(*)
FROM events
WHERE created_at >= timestamp '2024-12-10 00:00:00'
  AND created_at < timestamp '2024-12-11 00:00:00'
GROUP BY event_type;


-- 4.2 ДО:
EXPLAIN (ANALYZE, BUFFERS)
SELECT event_id, event_type, product_id, created_at
FROM events
WHERE customer_id = 777
ORDER BY created_at DESC
LIMIT 20;

-- 4.2 ПОСЛЕ: составной индекс (customer_id, created_at DESC)
CREATE INDEX idx_events_cust_created ON events (customer_id, created_at DESC);

EXPLAIN (ANALYZE, BUFFERS)
SELECT event_id, event_type, product_id, created_at
FROM events
WHERE customer_id = 777
ORDER BY created_at DESC
LIMIT 20;


-- 4.3 ДО:
EXPLAIN (ANALYZE, BUFFERS)
SELECT *
FROM customers
WHERE lower(email) = 'user4242@example.com';

-- 4.3 ПОСЛЕ: функциональный индекс на lower(email)
CREATE INDEX idx_customers_lower_email ON customers (lower(email));

EXPLAIN (ANALYZE, BUFFERS)
SELECT *
FROM customers
WHERE lower(email) = 'user4242@example.com';