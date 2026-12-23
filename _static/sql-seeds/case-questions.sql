-- Демо-база кейса «Отток клиентов банка» (PGlite): фрагмент DWH розничного банка.
-- Измерение клиентов с историей изменений (SCD Type 2), факты транзакций и события оттока.
-- Данные СИНТЕТИЧЕСКИЕ (setseed делает их одинаковыми при каждой загрузке страницы).

CREATE SCHEMA dwh;

-- Измерение: одна строка = версия атрибутов клиента, действовавшая с valid_from по valid_to (NULL = действует сейчас).
-- customer_sk — суррогатный ключ версии, customer_id — бизнес-ключ (в витрину не попадает, только его хеш).
CREATE TABLE dwh.dim_customers (
    customer_sk     serial PRIMARY KEY,
    customer_id     int      NOT NULL,
    full_name       text,                 -- PII: в признаки не входит
    age             int,
    tenure_months   int,
    credit_score    int,
    balance         numeric(14, 2),
    num_of_products int,
    is_active_member boolean,
    valid_from      date     NOT NULL,
    valid_to        date
);

-- Факт: транзакции по клиентам (дата, сумма). После оттока транзакций нет.
CREATE TABLE dwh.fact_transactions (
    tx_id       serial PRIMARY KEY,
    customer_id int NOT NULL,
    tx_date     date NOT NULL,
    amount      numeric(12, 2) NOT NULL
);

-- Факт: события закрытия счёта. Целевая переменная берётся отсюда, а не из измерения.
CREATE TABLE dwh.fact_churn_events (
    customer_id int PRIMARY KEY,
    churn_date  date NOT NULL
);

SELECT setseed(0.42);

-- 3000 клиентов. Когорта 1 — срез на 2026-08-31 (окно оттока — сентябрь), когорта 2 — срез на 2026-09-30 (окно — октябрь).
-- У ~12 % клиентов 15 сентября меняется атрибут (число продуктов или флаг активности) — вторая версия в SCD2.
-- Склонность к оттоку зависит от атрибутов: неактивные, с 1 или 4 продуктами.
CREATE TEMP TABLE profile AS
SELECT 100000 + g                                          AS customer_id,
       CASE WHEN random() < 0.5 THEN 1 ELSE 2 END          AS cohort,
       18 + floor(random() * 60)::int                      AS age,
       floor(random() * 240)::int                          AS tenure_months,
       350 + floor(random() * 500)::int                    AS credit_score,
       round((random() * 250000)::numeric, 2)              AS balance,
       (ARRAY[1, 1, 1, 2, 2, 3, 4])[1 + floor(random() * 7)::int] AS num_of_products,
       random() < 0.50                                     AS is_active_member,
       (random() < 0.12)                                   AS changes_in_september,
       random()                                            AS u
FROM generate_series(1, 3000) AS g;

INSERT INTO dwh.dim_customers
    (customer_id, full_name, age, tenure_months, credit_score, balance, num_of_products, is_active_member, valid_from, valid_to)
SELECT customer_id, 'Client ' || customer_id, age, tenure_months, credit_score, balance, num_of_products, is_active_member,
       DATE '2025-01-01', CASE WHEN changes_in_september THEN DATE '2026-09-15' END
FROM profile
UNION ALL
SELECT customer_id, 'Client ' || customer_id, age, tenure_months, credit_score, balance,
       -- новая версия: один продукт закрыли; клиент с четырьмя продуктами стал неактивным
       CASE WHEN num_of_products = 4 THEN 3 ELSE num_of_products + 1 END,
       CASE WHEN num_of_products = 4 THEN false ELSE is_active_member END,
       DATE '2026-09-15', NULL
FROM profile
WHERE changes_in_september;

-- Отток: риск 32 % у неактивных, 22 % с 1 или 4 продуктами, иначе 9 %.
-- Когорта 1 уходит в сентябре. В когорте 2 часть уходит в сентябре — ДО среза (из базы «в зоне риска» их надо исключить),
-- остальные — в октябре, это и есть целевое событие.
CREATE TEMP TABLE churn AS
WITH risk AS (
    SELECT p.*,
           CASE WHEN NOT p.is_active_member THEN 0.32
                WHEN p.num_of_products IN (1, 4) THEN 0.22
                ELSE 0.09 END AS p_churn
    FROM profile AS p
)
SELECT customer_id, DATE '2026-09-01' + floor(random() * 30)::int AS churn_date
FROM risk WHERE cohort = 1 AND u < p_churn
UNION ALL
SELECT customer_id,
       CASE WHEN random() < 0.15 THEN DATE '2026-09-01' + floor(random() * 30)::int
            ELSE DATE '2026-10-01' + floor(random() * 31)::int END
FROM risk WHERE cohort = 2 AND u < p_churn;

INSERT INTO dwh.fact_churn_events (customer_id, churn_date)
SELECT customer_id, churn_date FROM churn;

-- Транзакции за июль–октябрь: у активного клиента 2–9 в месяц, у неактивного 0–1; не позже даты оттока.
INSERT INTO dwh.fact_transactions (customer_id, tx_date, amount)
SELECT p.customer_id, t.tx_date, round((50 + random() * 450)::numeric, 2)
FROM profile AS p
CROSS JOIN (VALUES (DATE '2026-07-01'), (DATE '2026-08-01'), (DATE '2026-09-01'), (DATE '2026-10-01')) AS m(month_start)
CROSS JOIN LATERAL (SELECT m.month_start + floor(random() * 28)::int AS tx_date) AS t
CROSS JOIN LATERAL generate_series(1, CASE WHEN p.is_active_member THEN 2 + floor(random() * 8)::int
                                           ELSE floor(random() * 2)::int END) AS n
WHERE NOT EXISTS (SELECT 1 FROM churn AS c WHERE c.customer_id = p.customer_id AND t.tx_date >= c.churn_date);
