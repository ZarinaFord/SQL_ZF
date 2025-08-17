CREATE DATABASE transactions_customers;
UPDATE customers_final SET Gender = NULL WHERE Gender="";
UPDATE customers_final SET Age = NULL WHERE Age="";
ALTER TABLE customers_final MODIFY Age INT NULL;

SELECT * FROM customers_final;

CREATE TABLE transactions_final
(date_new DATE,
Id_check INT,
ID_client INT,
Count_products DECIMAL (10,3),
Sum_payment DECIMAL (10,2)
);

SHOW VARIABLES LIKE 'secure_file_priv';

LOAD DATA INFILE "C:\\ProgramData\\MySQL\\MySQL Server 8.0\\Uploads\\transactions_final.csv"
INTO TABLE transactions_final
FIELDS TERMINATED BY ','
LINES TERMINATED BY '\n'
IGNORE 1 ROWS;

SELECT * FROM transactions_final;

#1  Identify customers with continuous activity
#Select customers who made at least one transaction every month during the 12-month period (June 2015 to May 2016)

WITH params AS (
  SELECT 
    CAST('2015-06-01' AS DATE) AS start_date,
    CAST('2016-06-01' AS DATE) AS end_date
),

checks AS (
  SELECT t.Id_check, t.ID_client, DATE(t.date_new) AS check_date,
    CAST(DATE_FORMAT(t.date_new, '%Y-%m-01') AS DATE) AS month_start,
    SUM(t.Sum_payment) AS check_total
  FROM transactions_final t
  JOIN params p
    ON t.date_new >= p.start_date
   AND t.date_new <  p.end_date
  GROUP BY 
    t.Id_check,
    t.ID_client,
    DATE(t.date_new),
    CAST(DATE_FORMAT(t.date_new, '%Y-%m-01') AS DATE)
),

months AS (
  SELECT DISTINCT 
    CAST(DATE_FORMAT(date_new, '%Y-%m-01') AS DATE) AS month_start
  FROM transactions_final
  JOIN params p
    ON date_new >= p.start_date
   AND date_new <  p.end_date
),

months_cnt AS (
  SELECT COUNT(*) AS months_total FROM months
),

continuous_customers AS (
  SELECT c.ID_client
  FROM checks c
  GROUP BY c.ID_client
  HAVING COUNT(DISTINCT c.month_start) = (SELECT months_total FROM months_cnt)
)

SELECT
  cc.ID_client,
  AVG(ch.check_total) AS avg_check,
  SUM(ch.check_total) / (SELECT months_total FROM months_cnt) AS avg_monthly_spend,
  COUNT(*) AS operations_count
FROM continuous_customers cc
JOIN checks ch
  ON ch.ID_client = cc.ID_client
GROUP BY cc.ID_client
ORDER BY cc.ID_client;

#2 Monthly summary (avg check, ops, active customers, and shares)

WITH RECURSIVE
params AS (
  SELECT CAST('2015-06-01' AS DATE) AS start_date,
         CAST('2016-06-01' AS DATE) AS end_date
),
months AS (
  SELECT start_date AS month_start
  FROM params
  UNION ALL
  SELECT DATE_ADD(month_start, INTERVAL 1 MONTH)
  FROM months
  JOIN params ON month_start < DATE_SUB(end_date, INTERVAL 1 MONTH)
),
tx AS (
  SELECT Id_check,ID_client,
    CAST(DATE_FORMAT(date_new, '%Y-%m-01') AS DATE) AS month_start,
    CAST(Sum_payment AS DECIMAL(18,2)) AS amount
  FROM transactions_final
  JOIN params ON date_new >= start_date AND date_new < end_date
),
year_totals AS (
  SELECT
    COUNT(*) AS ops_year,
    COALESCE(SUM(amount), 0) AS amount_year
  FROM tx
),
monthly AS (
  SELECT
    m.month_start,
    COUNT(t.ID_check) AS ops_count,
    COALESCE(SUM(t.amount), 0) AS amount_sum,
    AVG(t.amount) AS avg_check,
    COUNT(DISTINCT t.ID_client) AS customers_active
  FROM months m
  LEFT JOIN tx t ON t.month_start = m.month_start
  GROUP BY m.month_start
)

SELECT
  month_start, ROUND(avg_check, 2)  AS avg_check, ops_count, customers_active,
  ROUND(CASE WHEN customers_active > 0 
			 THEN ops_count / customers_active 
             ELSE 0 
             END, 2) AS avg_ops_per_active_customer,
  ROUND(CASE WHEN yt.ops_year > 0 
			 THEN ops_count / yt.ops_year 
             ELSE 0 
             END, 4) AS share_of_year_ops,
  ROUND(CASE WHEN yt.amount_year > 0 
			 THEN amount_sum / yt.amount_year 
             ELSE 0 
             END, 4) AS share_of_year_amount
FROM monthly
CROSS JOIN year_totals yt
ORDER BY month_start;


#3 Monthly gender breakdown

WITH RECURSIVE
params AS (
  SELECT CAST('2015-06-01' AS DATE) AS start_date,
         CAST('2016-06-01' AS DATE) AS end_date
),

months AS (
  SELECT start_date AS month_start
  FROM params
  UNION ALL
  SELECT DATE_ADD(month_start, INTERVAL 1 MONTH)
  FROM months
  JOIN params ON month_start < DATE_SUB(end_date, INTERVAL 1 MONTH)
),

tx AS (
  SELECT
    t.Id_check, t.ID_client,
    CAST(DATE_FORMAT(t.date_new, '%Y-%m-01') AS DATE) AS month_start,
    CAST(t.Sum_payment AS DECIMAL(18,2)) AS amount
  FROM transactions_final AS t
  JOIN params AS p
    ON t.date_new >= p.start_date
   AND t.date_new <  p.end_date
),

cust AS (
  SELECT
    c.Id_client,
    COALESCE(NULLIF(TRIM(c.Gender), ''), 'NA') AS gender
  FROM customers_final AS c
),
mg AS (
  SELECT
    m.month_start,
    c.gender,
    COUNT(DISTINCT t.ID_client) AS customers_active_gender,
    COUNT(DISTINCT t.Id_check)  AS ops_count_gender, 
    COALESCE(SUM(t.amount), 0)  AS amount_sum_gender
  FROM months AS m
  LEFT JOIN tx   AS t ON t.month_start = m.month_start
  LEFT JOIN cust AS c ON c.Id_client   = t.ID_client
  GROUP BY m.month_start, c.gender
),

month_totals AS (
  SELECT
    month_start,
    SUM(ops_count_gender) AS ops_count_month,
    SUM(amount_sum_gender) AS amount_sum_month,
    SUM(customers_active_gender) AS customers_active_month
  FROM mg
  GROUP BY month_start
)

SELECT
  mg.month_start,
  mg.gender,
  mg.customers_active_gender,
  mg.ops_count_gender,
  mg.amount_sum_gender,
  ROUND(CASE WHEN mt.customers_active_month > 0
             THEN mg.customers_active_gender / mt.customers_active_month
             ELSE 0 END, 4) AS pct_customers_in_month,
  ROUND(CASE WHEN mt.ops_count_month > 0
             THEN mg.ops_count_gender / mt.ops_count_month
             ELSE 0 END, 4) AS pct_ops_in_month,
  ROUND(CASE WHEN mt.amount_sum_month > 0
             THEN mg.amount_sum_gender / mt.amount_sum_month
             ELSE 0 END, 4) AS pct_amount_in_month
FROM mg
JOIN month_totals AS mt USING (month_start)
ORDER BY mg.month_start, mg.gender;

#4 (A) Totals by age group for the entire period

WITH RECURSIVE
params AS (
  SELECT CAST('2015-06-01' AS DATE) AS start_date,
         CAST('2016-06-01' AS DATE) AS end_date
),

tx AS (
  SELECT
    t.Id_check,                               
    t.ID_client,                              
    CAST(DATE_FORMAT(t.date_new, '%Y-%m-01') AS DATE) AS month_start,
    CAST(t.Sum_payment AS DECIMAL(18,2)) AS amount
  FROM transactions_final t
  JOIN params p
    ON t.date_new >= p.start_date
   AND t.date_new <  p.end_date
),

age_groups AS (
  SELECT
    c.Id_client,
    CASE
      WHEN c.Age IS NULL THEN 'NA'
      WHEN c.Age >= 80     THEN '80+'
      ELSE CONCAT(
             LPAD(FLOOR(c.Age / 10) * 10, 2, '0'), '-', 
             LPAD(FLOOR(c.Age / 10) * 10 + 9, 2, '0')
           )
    END AS age_group
  FROM customers_final c
),

tx_age AS (
  SELECT
    t.month_start,
    ag.age_group,
    t.Id_check,
    t.amount
  FROM tx t
  LEFT JOIN age_groups ag ON t.ID_client = ag.Id_client
)
SELECT
  age_group,
  COUNT(DISTINCT Id_check) AS ops_count,        
  ROUND(SUM(amount), 2)     AS amount_sum
FROM tx_age
GROUP BY age_group
ORDER BY
  CASE
    WHEN age_group = 'NA'  THEN 999
    WHEN age_group = '80+' THEN 98
    ELSE CAST(SUBSTRING_INDEX(age_group, '-', 1) AS UNSIGNED)
  END;
  
  
  #4 (B)  Quarterly breakdown: averages and shares
WITH RECURSIVE
params AS (
  SELECT CAST('2015-06-01' AS DATE) AS start_date,
         CAST('2016-06-01' AS DATE) AS end_date
),

tx_raw AS (
  SELECT
    t.Id_check,       
    t.ID_client,                                  
    DATE(t.date_new) AS txn_date,                 
    CAST(t.Sum_payment AS DECIMAL(18,2)) AS line_amount
  FROM transactions_final AS t
  JOIN params AS p
    ON t.date_new >= p.start_date
   AND t.date_new <  p.end_date
),

checks AS (
  SELECT
    r.Id_check AS check_id,
    r.ID_client,
    r.txn_date,
  
    STR_TO_DATE(
      CONCAT(YEAR(r.txn_date), '-',
        LPAD(((QUARTER(r.txn_date)-1)*3 + 1), 2, '0'),
        '-01'
      ),
      '%Y-%m-%d'
    ) AS quarter_start,
    SUM(r.line_amount)    AS check_total
  FROM tx_raw AS r
  GROUP BY r.Id_check, r.ID_client, r.txn_date
),

age_groups AS (
  SELECT
    c.Id_client,
    CASE
      WHEN c.Age IS NULL THEN 'NA'
      WHEN c.Age >= 80     THEN '80+'
      ELSE CONCAT(
             LPAD(FLOOR(c.Age / 10) * 10, 2, '0'), '-', 
             LPAD(FLOOR(c.Age / 10) * 10 + 9, 2, '0')
           )
    END AS age_group
  FROM customers_final AS c
),

checks_age AS (
  SELECT
    k.quarter_start,
    COALESCE(a.age_group, 'NA') AS age_group,
    k.check_id,
    k.ID_client,
    k.check_total
  FROM checks AS k
  LEFT JOIN age_groups AS a
    ON k.ID_client = a.Id_client
),

quarters AS (
  SELECT quarter_start, age_group, COUNT(check_id) AS ops_count,      
SUM(check_total) AS amount_sum,      
AVG(check_total) AS avg_check,         
COUNT(DISTINCT ID_client)  AS customers_active   
  FROM checks_age
  GROUP BY quarter_start, age_group
),
quarter_totals AS (
  SELECT
    quarter_start,
    SUM(ops_count)  AS ops_count_q,
    SUM(amount_sum) AS amount_sum_q
  FROM quarters
  GROUP BY quarter_start
),

year_totals AS (
  SELECT
    COUNT(check_id)  AS ops_year,
    SUM(check_total) AS amount_year
  FROM checks
)
SELECT
  q.quarter_start,
  q.age_group,
  q.ops_count,
  ROUND(q.amount_sum, 2) AS amount_sum,
  ROUND(q.avg_check, 2) AS avg_check,
  q.customers_active,
  ROUND(CASE WHEN q.customers_active > 0
             THEN q.ops_count / q.customers_active
             ELSE 0 END, 3) AS avg_ops_per_active_customer_q,
  ROUND(CASE WHEN qt.ops_count_q > 0
             THEN q.ops_count / qt.ops_count_q
             ELSE 0 END, 4) AS pct_ops_in_quarter,
  ROUND(CASE WHEN qt.amount_sum_q > 0
             THEN q.amount_sum / qt.amount_sum_q
             ELSE 0 END, 4) AS pct_amount_in_quarter,
  ROUND(CASE WHEN yt.ops_year > 0
             THEN q.ops_count / yt.ops_year
             ELSE 0 END, 4)  AS pct_ops_of_year,
  ROUND(CASE WHEN yt.amount_year > 0
             THEN q.amount_sum / yt.amount_year
             ELSE 0 END, 4) AS pct_amount_of_year
FROM quarters AS q
JOIN quarter_totals AS qt USING (quarter_start)
CROSS JOIN year_totals AS yt
ORDER BY
  q.quarter_start,
  CASE
    WHEN q.age_group = 'NA'  THEN 999
    WHEN q.age_group = '80+' THEN 98
    ELSE CAST(SUBSTRING_INDEX(q.age_group, '-', 1) AS UNSIGNED)
  END;