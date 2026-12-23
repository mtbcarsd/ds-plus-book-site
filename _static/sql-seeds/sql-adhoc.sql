-- Демо-база спринта «SQL. Анализ данных и решение ad hoc задач» в браузере (PGlite).
-- Та же база fantasy, что в проекте «Секреты Темнолесья» (схема тренажёра), данные СИНТЕТИЧЕСКИЕ.
-- setseed делает данные одинаковыми при каждой загрузке страницы.

CREATE SCHEMA fantasy;

CREATE TABLE fantasy.race (
    race_id int PRIMARY KEY,
    race    text
);
INSERT INTO fantasy.race VALUES
    (1, 'Human'), (2, 'Northman'), (3, 'Orc'), (4, 'Hobbit'), (5, 'Angel'), (6, 'Demon');

CREATE TABLE fantasy.items (
    item_code  int PRIMARY KEY,
    game_items text,
    rarity     text
);
INSERT INTO fantasy.items VALUES
    (1, 'Book of Legend', 'epic'),
    (2, 'Bag of Holding', 'epic'),
    (3, 'Dragon Shield', 'epic'),
    (4, 'Elven Bow', 'rare'),
    (5, 'Mana Crystal', 'rare'),
    (6, 'Runestone', 'rare'),
    (7, 'Healing Potion', 'common'),
    (8, 'Iron Sword', 'common'),
    (9, 'Forest Map', 'common');

CREATE TABLE fantasy.users (
    id      int PRIMARY KEY,          -- игрок
    race_id int REFERENCES fantasy.race (race_id),
    payer   int                       -- 1 = совершал платные покупки, 0 = нет
);

CREATE TABLE fantasy.events (
    transaction_id int PRIMARY KEY,
    id             int REFERENCES fantasy.users (id),
    item_code      int REFERENCES fantasy.items (item_code),
    amount         real                -- цена покупки; 0 — «нулевая» покупка (аномалия)
);

SELECT setseed(0.71);

-- Профиль игрока: раса (с теми же пропорциями, что в базе курса) и склонность покупать.
-- Покупатели — 75 % игроков; платящие — 60 % (у рас Orc / Northman / Hobbit чуть выше, у Angel / Demon — ниже),
-- платящий всегда является покупателем.
CREATE TEMP TABLE profile AS
SELECT 1000 + row_number() OVER () AS id,
       f.race_id,
       (random() < 0.75)::int AS is_buyer,
       (random() < 0.60 * f.factor)::int AS is_payer
FROM (VALUES (1, 620, 1.00), (2, 350, 1.03), (3, 260, 1.04), (4, 260, 1.02), (5, 130, 0.98), (6, 120, 0.97))
         AS f(race_id, n, factor)
         CROSS JOIN LATERAL generate_series(1, f.n) AS g;

-- События: у платящего 1–5 покупок (95 % — оплаченные), у покупателя без оплат — с вероятностью 50 % одна «нулевая».
-- Оплаченные покупки на 98 % приходятся на Book of Legend и Bag of Holding.
CREATE TEMP TABLE raw_events AS
SELECT (row_number() OVER ())::int AS transaction_id,
       p.id,
       p.is_payer,
       random() AS r_item,
       random() AS r_zero,
       random() AS r_price
FROM profile AS p
         CROSS JOIN LATERAL generate_series(1, CASE WHEN p.is_payer = 1 THEN 1 + floor(random() * 5)::int
                                                    WHEN p.is_buyer = 1 AND random() < 0.5 THEN 1 ELSE 0 END) AS g;

INSERT INTO fantasy.users
SELECT p.id,
       p.race_id,
       EXISTS (SELECT 1 FROM raw_events AS r
                WHERE r.id = p.id AND r.is_payer = 1 AND r.r_zero < 0.95)::int AS payer
FROM profile AS p;

INSERT INTO fantasy.events
SELECT transaction_id,
       id,
       CASE WHEN is_payer = 1 AND r_zero < 0.95 AND r_item < 0.98
                THEN CASE WHEN r_item < 0.49 THEN 1 ELSE 2 END
            ELSE 3 + floor(random() * 7)::int END,
       CASE WHEN is_payer = 1 AND r_zero < 0.95
                THEN round((CASE WHEN r_item < 0.98 THEN 180 + r_price * 420 ELSE 10 + r_price * 110 END)::numeric, 2)
            ELSE 0 END
FROM raw_events;

-- ---------------------------------------------------------------- задачи на понимание: велопрокат (схема bike)
-- Одна строка rides = одна поездка; выручка проката = SUM(cost).
CREATE SCHEMA bike;
CREATE TABLE bike.bikes (
    bike_id     integer PRIMARY KEY,
    bike_type   text NOT NULL              -- «городской», «спортивный», «электро»
);
CREATE TABLE bike.riders (
    rider_id    integer PRIMARY KEY,
    city        text NOT NULL              -- город, где катается райдер
);
CREATE TABLE bike.rides (
    ride_id      integer PRIMARY KEY,
    rider_id     integer NOT NULL REFERENCES bike.riders,
    bike_id      integer NOT NULL REFERENCES bike.bikes,
    start_at     timestamp NOT NULL,       -- начало поездки
    duration_min integer NOT NULL,
    cost         numeric(6, 2) NOT NULL
);
INSERT INTO bike.bikes VALUES
 (1, 'городской'), (2, 'городской'), (3, 'городской'),
 (4, 'спортивный'), (5, 'спортивный'), (6, 'спортивный'),
 (7, 'электро'),    (8, 'электро'),    (9, 'электро');
INSERT INTO bike.riders VALUES
 (1, 'Москва'), (2, 'Москва'), (3, 'Москва'), (4, 'Казань'), (5, 'Казань'),
 (6, 'Сочи'),   (7, 'Сочи'),   (8, 'Москва'), (9, 'Казань'), (10, 'Сочи');
INSERT INTO bike.rides VALUES
 (1,  1, 1, '2024-06-01 09:00', 25,  150.00),
 (2,  1, 7, '2024-06-03 10:00', 40,  320.00),
 (3,  1, 4, '2024-06-10 09:30', 55,  280.00),
 (4,  1, 1, '2024-06-18 18:00', 30,  180.00),
 (5,  2, 5, '2024-06-02 08:30', 70,  350.00),
 (6,  2, 2, '2024-06-02 19:00', 20,  130.00),
 (7,  2, 8, '2024-06-20 08:00', 35,  300.00),
 (8,  3, 3, '2024-06-05 12:00', 15,  100.00),
 (9,  3, 6, '2024-06-15 14:00', 60,  330.00),
 (10, 4, 9, '2024-06-04 08:00', 45,  360.00),
 (11, 4, 4, '2024-06-06 19:30', 65,  300.00),
 (12, 4, 7, '2024-06-09 09:00', 20,  160.00),
 (13, 5, 1, '2024-06-07 10:00', 30,  170.00),
 (14, 5, 2, '2024-06-08 11:00', 30,  170.00),
 (15, 5, 8, '2024-06-14 17:00', 50,  400.00),
 (16, 5, 5, '2024-06-21 07:30', 80,  410.00),
 (17, 6, 6, '2024-06-11 13:00', 90,  450.00),
 (18, 6, 3, '2024-06-12 13:30', 25,  140.00),
 (19, 6, 9, '2024-06-19 16:00', 30,  240.00),
 (20, 7, 2, '2024-06-06 15:00', 20,  110.00),
 (21, 7, 7, '2024-06-16 15:00', 25,  260.00),
 (22, 8, 2, '2024-06-01 07:45', 20,  120.00),
 (23, 8, 7, '2024-06-02 07:45', 25,  200.00),
 (24, 8, 1, '2024-06-05 07:50', 20,  120.00),
 (25, 8, 8, '2024-06-09 07:40', 30,  240.00),
 (26, 8, 2, '2024-06-13 07:45', 20,  120.00),
 (27, 9, 5, '2024-06-03 18:00', 120, 600.00),
 (28, 9, 6, '2024-06-17 18:00', 95,  480.00),
 (29, 9, 4, '2024-06-24 18:00', 100, 500.00),
 (30, 10, 3, '2024-06-08 12:00', 20, 110.00);

-- ---------------------------------------------------------------- задачи на понимание: фитнес-клуб (схема gym)
-- Одна строка visits = один визит; член клуба может ходить в разные клубы сети.
CREATE SCHEMA gym;
CREATE TABLE gym.clubs (
    club_id     integer PRIMARY KEY,
    club_name   text NOT NULL,
    city        text NOT NULL
);
CREATE TABLE gym.members (
    member_id   integer PRIMARY KEY,
    plan        text NOT NULL,             -- «стандарт» или «премиум»
    joined_at   date NOT NULL
);
CREATE TABLE gym.visits (
    visit_id     integer PRIMARY KEY,
    member_id    integer NOT NULL REFERENCES gym.members,
    club_id      integer NOT NULL REFERENCES gym.clubs,
    visited_at   timestamp NOT NULL,
    duration_min integer NOT NULL
);
INSERT INTO gym.clubs VALUES
 (1, 'Северный', 'Москва'), (2, 'Центр', 'Москва'), (3, 'Южный', 'Казань');
INSERT INTO gym.members VALUES
 (1, 'стандарт', '2024-01-15'), (2, 'премиум', '2024-01-20'), (3, 'стандарт', '2024-02-01'),
 (4, 'премиум', '2024-02-05'),  (5, 'стандарт', '2024-02-10'), (6, 'стандарт', '2024-02-14'),
 (7, 'премиум', '2024-02-20'),  (8, 'стандарт', '2024-03-01'), (9, 'премиум', '2024-03-05'),
 (10, 'стандарт', '2024-03-10'), (11, 'премиум', '2024-03-15'), (12, 'стандарт', '2024-03-20');
INSERT INTO gym.visits VALUES
 (1,  1, 1, '2024-03-02 18:00', 60), (2,  1, 1, '2024-03-09 18:00', 75), (3,  1, 2, '2024-03-16 19:00', 45),
 (4,  1, 1, '2024-03-23 18:00', 90), (5,  1, 2, '2024-04-06 19:00', 50),
 (6,  2, 1, '2024-03-03 07:30', 40), (7,  2, 1, '2024-03-10 07:30', 50), (8,  2, 1, '2024-03-17 07:30', 45),
 (9,  2, 2, '2024-03-24 07:30', 55), (10, 2, 2, '2024-03-31 07:30', 65),
 (11, 3, 1, '2024-03-04 18:30', 30), (12, 3, 1, '2024-03-11 18:30', 35), (13, 3, 1, '2024-03-18 18:30', 40),
 (14, 3, 1, '2024-03-25 18:30', 30),
 (15, 4, 2, '2024-03-05 20:00', 80), (16, 4, 3, '2024-03-20 20:00', 70), (17, 4, 2, '2024-04-03 20:00', 60),
 (18, 4, 3, '2024-04-17 20:00', 85),
 (19, 5, 1, '2024-03-06 08:00', 55), (20, 5, 2, '2024-03-13 08:00', 50), (21, 5, 1, '2024-03-27 08:00', 65),
 (22, 5, 1, '2024-04-10 08:00', 45), (23, 5, 2, '2024-04-24 08:00', 70), (24, 5, 1, '2024-05-08 08:00', 58),
 (25, 6, 3, '2024-03-07 17:00', 25), (26, 6, 3, '2024-03-14 17:00', 30), (27, 6, 3, '2024-03-21 17:00', 35),
 (28, 6, 3, '2024-03-28 17:00', 20),
 (29, 7, 2, '2024-03-08 09:00', 100), (30, 7, 3, '2024-03-22 09:00', 95),
 (31, 8, 1, '2024-03-15 10:00', 50), (32, 8, 1, '2024-03-29 10:00', 55),
 (33, 9, 2, '2024-03-19 11:00', 62), (34, 9, 3, '2024-04-02 11:00', 58), (35, 9, 2, '2024-04-16 11:00', 61),
 (36, 9, 3, '2024-04-30 11:00', 72),
 (37, 10, 3, '2024-03-26 12:00', 40), (38, 10, 3, '2024-04-09 12:00', 45), (39, 10, 3, '2024-04-23 12:00', 38),
 (40, 10, 3, '2024-05-07 12:00', 42),
 (41, 11, 2, '2024-04-05 13:00', 85), (42, 11, 2, '2024-04-12 13:00', 66),
 (43, 12, 3, '2024-04-08 14:00', 30), (44, 12, 3, '2024-04-15 14:00', 35), (45, 12, 2, '2024-04-22 14:00', 28);

-- ---------------------------------------------------------------- схемы тренажёра: tools_shop и online_store
-- По ним решались практики тем 1–6. Структура и типы — как в базе курса (восстановлены по теории уроков
-- и запросам), данные СИНТЕТИЧЕСКИЕ: цифры не совпадут с курсом.

CREATE SCHEMA tools_shop;

CREATE TABLE tools_shop.users (
    user_id    integer PRIMARY KEY,
    first_name text,
    last_name  text,
    created_at timestamp                  -- дата и время регистрации
);

CREATE TABLE tools_shop.items (
    item_id   integer PRIMARY KEY,
    item_name text,                       -- названия анонимизированы, как в курсе: <прилагательное> <категория> <существительное>
    category  text,
    price     numeric(12, 2)
);

CREATE TABLE tools_shop.orders (
    order_id   integer PRIMARY KEY,
    user_id    integer REFERENCES tools_shop.users (user_id),
    created_at timestamp,                 -- дата и время создания заказа
    paid_at    timestamp,                 -- дата и время оплаты
    total_amt  numeric(12, 2)             -- сумма заказа = сумма цен входящих товаров
);

CREATE TABLE tools_shop.order_x_item (
    order_id integer REFERENCES tools_shop.orders (order_id),
    item_id  integer REFERENCES tools_shop.items (item_id)
);

CREATE TABLE tools_shop.events (
    event_id   integer PRIMARY KEY,
    user_id    integer REFERENCES tools_shop.users (user_id),
    event_time timestamp,
    event_name text,
    platform   text                       -- android / ios / web
);

CREATE TABLE tools_shop.costs (
    dt      date,                         -- в базе курса строки отсортированы по дате — держим так же
    channel varchar,
    costs   numeric(12, 2)
);

SELECT setseed(0.83);

-- 420 клиентов: в практике ROW_NUMBER ищет 374-го по регистрации. Заказы делают первые десять.
INSERT INTO tools_shop.users
SELECT i,
       (ARRAY['Анна', 'Борис', 'Вера', 'Глеб', 'Дарья', 'Егор', 'Жанна', 'Илья', 'Ксения', 'Лев', 'Мария', 'Никита'])[x.k],
       (ARRAY['Смирнова', 'Иванов', 'Кузнецова', 'Попов', 'Соколова', 'Лебедев', 'Козлова', 'Новиков', 'Морозова', 'Петров', 'Фёдорова', 'Волков'])[x.k],
       timestamp '2019-03-01 09:00' + i * interval '18 hours' + random() * interval '30 hours'   -- порядок регистрации не совпадает с id
FROM generate_series(1, 420) AS i
         CROSS JOIN LATERAL (SELECT 1 + (i * 5) % 12 AS k) AS x;

-- Шесть категорий по пять товаров. Industrial instrument — выброс по цене (для темы 5): его никто не заказывает.
INSERT INTO tools_shop.items VALUES
    (1,  'aerodynamic apparatus',        'apparatus',    270.00),
    (2,  'compact apparatus charger',    'apparatus',     84.00),
    (3,  'ergonomic apparatus cleaner',  'apparatus',    210.00),
    (4,  'wireless apparatus opener',    'apparatus',    168.00),
    (5,  'miniature apparatus warmer',   'apparatus',    252.00),
    (6,  'sleek contraption',            'contraption',  312.50),
    (7,  'deluxe contraption warmer',    'contraption',  302.50),
    (8,  'portable contraption stand',   'contraption',   45.00),
    (9,  'classic contraption kit',      'contraption',  750.00),
    (10, 'slim contraption cover',       'contraption',  250.00),
    (11, 'basic device',                 'device',        50.00),
    (12, 'pocket device',                'device',       129.90),
    (13, 'waterproof device charger',    'device',        66.00),
    (14, 'foldable device stand',        'device',        39.99),
    (15, 'bluetooth device adapter',     'device',       199.00),
    (16, 'smart gadget',                 'gadget',        15.50),
    (17, 'mini gadget charger',          'gadget',        22.00),
    (18, 'wireless gadget hub',          'gadget',       100.40),
    (19, 'pocket gadget light',          'gadget',         8.75),
    (20, 'vintage gadget set',           'gadget',        64.00),
    (21, 'multi-tool',                   'tool',           3.36),
    (22, 'ergonomic tool grip',          'tool',          25.00),
    (23, 'compact tool kit',             'tool',          48.90),
    (24, 'precision tool set',           'tool',         112.35),
    (25, 'heavy-duty tool box',          'tool',          89.99),
    (26, 'digital instrument',           'instrument',   295.00),
    (27, 'calibrated instrument',        'instrument',   310.00),
    (28, 'pocket instrument',            'instrument',   189.50),
    (29, 'optical instrument',           'instrument',   420.00),
    (30, 'industrial instrument',        'instrument', 148000.00);

-- 30 заказов десяти клиентов (январь–май 2021): у первого — два заказа в один день, у шестого и седьмого —
-- по три заказа и одинаковая сумма (связка для RANK), заказ 4 оплачен с задержкой почти в два месяца.
INSERT INTO tools_shop.orders (order_id, user_id, created_at, paid_at) VALUES
    (1,  1,  '2021-01-12 10:15', '2021-01-12 10:22'),
    (2,  1,  '2021-01-12 18:40', '2021-01-12 18:51'),
    (3,  1,  '2021-02-03 09:05', '2021-02-03 09:06'),
    (4,  1,  '2021-03-21 12:00', '2021-05-09 08:30'),
    (5,  1,  '2021-05-08 16:30', '2021-05-08 16:31'),
    (6,  2,  '2021-01-15 11:20', '2021-01-15 11:24'),
    (7,  2,  '2021-02-15 11:20', '2021-02-15 11:20'),
    (8,  2,  '2021-03-15 11:20', '2021-03-15 13:02'),
    (9,  2,  '2021-04-15 11:20', '2021-04-15 11:26'),
    (10, 3,  '2021-01-20 08:00', '2021-01-20 08:03'),
    (11, 3,  '2021-02-20 08:00', '2021-02-20 08:41'),
    (12, 3,  '2021-03-20 08:00', '2021-03-20 08:02'),
    (13, 3,  '2021-05-20 08:00', '2021-05-20 08:07'),
    (14, 4,  '2021-01-25 14:45', '2021-01-25 14:59'),
    (15, 4,  '2021-02-25 14:45', '2021-02-25 14:47'),
    (16, 4,  '2021-04-25 14:45', '2021-04-25 15:10'),
    (17, 5,  '2021-02-01 19:00', '2021-02-01 19:05'),
    (18, 5,  '2021-03-01 19:00', '2021-03-01 19:03'),
    (19, 5,  '2021-04-01 19:00', '2021-04-01 19:01'),
    (20, 6,  '2021-02-10 07:30', '2021-02-10 07:35'),
    (21, 6,  '2021-03-10 07:30', '2021-03-10 07:31'),
    (22, 6,  '2021-05-10 07:30', '2021-05-10 07:58'),
    (23, 7,  '2021-02-14 13:00', '2021-02-14 13:04'),
    (24, 7,  '2021-03-14 13:00', '2021-03-14 13:02'),
    (25, 7,  '2021-04-14 13:00', '2021-04-14 13:09'),
    (26, 8,  '2021-01-28 20:10', '2021-01-28 20:12'),
    (27, 8,  '2021-04-28 20:10', '2021-04-28 20:14'),
    (28, 9,  '2021-02-05 09:45', '2021-02-05 09:48'),
    (29, 9,  '2021-03-05 09:45', '2021-03-05 09:46'),
    (30, 10, '2021-05-15 17:05', '2021-05-15 17:06');

-- Состав заказов; товар 30 (выброс по цене) не заказывал никто — в LEFT JOIN у него будет 0 заказов.
INSERT INTO tools_shop.order_x_item VALUES
    (1, 2), (1, 3), (2, 11), (3, 8), (3, 21), (4, 1), (4, 4), (5, 26),
    (6, 9), (7, 6), (7, 10), (8, 13), (8, 14), (8, 15), (9, 22), (9, 24),
    (10, 7), (11, 3), (11, 5), (12, 12), (13, 23), (13, 25),
    (14, 1), (15, 18), (15, 20), (16, 2), (16, 4), (16, 5),
    (17, 11), (17, 13), (18, 6), (19, 16), (19, 17), (19, 19),
    (20, 28), (21, 27), (22, 29), (23, 28), (24, 10), (25, 1), (25, 3),
    (26, 11), (26, 14), (27, 8), (27, 9), (28, 15), (29, 16), (29, 17), (30, 12);

-- Сумма заказа = сумма цен входящих товаров
UPDATE tools_shop.orders AS o
SET total_amt = s.total
FROM (SELECT oxi.order_id, SUM(i.price) AS total
      FROM tools_shop.order_x_item AS oxi
      JOIN tools_shop.items AS i ON i.item_id = oxi.item_id
      GROUP BY oxi.order_id) AS s
WHERE s.order_id = o.order_id;

-- События в приложении по шести клиентам и трём платформам; у части пар «клиент — платформа» число событий совпадает,
-- чтобы RANK внутри платформы находил связки.
INSERT INTO tools_shop.events
SELECT 1 + row_number() OVER (ORDER BY e.user_id, e.platform, g.n),
       e.user_id,
       timestamp '2021-04-01 08:00' + e.user_id * interval '2 hours 13 minutes'
                                  + (CASE e.platform WHEN 'ios' THEN 1 WHEN 'web' THEN 2 ELSE 0 END) * interval '5 hours'
                                  + (g.n - 1) * interval '37 minutes',
       (ARRAY['view_catalog', 'view_item', 'add_to_cart', 'purchase'])[1 + (e.user_id + g.n) % 4],
       e.platform
FROM (VALUES (1, 'android', 4), (2, 'android', 4), (3, 'android', 2), (4, 'android', 1), (5, 'android', 1),
             (2, 'ios', 3), (6, 'ios', 3), (1, 'ios', 1), (4, 'ios', 1),
             (5, 'web', 5), (3, 'web', 2), (6, 'web', 2), (4, 'web', 1)) AS e(user_id, platform, events_cnt)
         CROSS JOIN LATERAL generate_series(1, e.events_cnt) AS g(n);

-- Рекламные расходы по дням и каналам, по возрастанию даты
INSERT INTO tools_shop.costs VALUES
    ('2021-01-04', 'yandex_direct', 1250.00), ('2021-01-04', 'google_ads', 980.50), ('2021-01-05', 'social_media', 410.00),
    ('2021-01-11', 'yandex_direct', 1315.25), ('2021-01-11', 'google_ads', 1020.00), ('2021-01-12', 'email', 150.00),
    ('2021-01-18', 'yandex_direct', 1190.00), ('2021-01-18', 'google_ads', 870.75), ('2021-01-18', 'social_media', 455.50),
    ('2021-01-25', 'yandex_direct', 1400.00), ('2021-01-25', 'email', 175.00),
    ('2021-02-01', 'yandex_direct', 1290.40), ('2021-02-01', 'google_ads', 1100.00), ('2021-02-01', 'social_media', 380.00);

-- Период данных — две недели июня 2020 года (14–21 июня; 14-е — воскресенье, т.е. попадает в «прошлую» неделю DATE_TRUNC).

CREATE SCHEMA online_store;

CREATE TABLE online_store.orders (
    user_id bigint,
    event_dt date,                       -- дата заказа
    revenue numeric(12, 2)
);

CREATE TABLE online_store.costs (
    costs   numeric(12, 2),
    channel varchar,
    dt      date                         -- дата расхода
);

CREATE TABLE online_store.sessions (
    user_id          bigint,
    region           text,
    device           text,
    channel          text,
    session_duration numeric(12, 2),     -- минут
    session_start    timestamp
);

CREATE TABLE online_store.events (
    user_id    bigint,
    event_dt   date,
    event_name text
);

CREATE TABLE online_store.profiles (
    user_id  bigint,
    first_ts timestamp,                  -- первый вход
    payer    boolean,
    dt       date,                       -- дата профиля
    region   text,
    channel  text,                       -- канал привлечения
    device   text,
    month    date                         -- первый день месяца профиля
);

-- Восемь покупателей (id — как в курсе, длинные bigint); у второго — два заказа в один день.
INSERT INTO online_store.orders VALUES
    (100200301, '2020-06-14',   2.62), (100200301, '2020-06-17',   9.18), (100200301, '2020-06-18',   2.88),
    (100200302, '2020-06-14',   4.93), (100200302, '2020-06-14',   1.55), (100200302, '2020-06-20',   8.08),
    (100200303, '2020-06-16',   1.35), (100200303, '2020-06-19',   7.19), (100200303, '2020-06-21',  12.40),
    (100200304, '2020-06-17',   0.99), (100200304, '2020-06-19',   3.77),
    (100200305, '2020-06-15',  15.20), (100200305, '2020-06-18',   6.45), (100200305, '2020-06-20',   2.10), (100200305, '2020-06-21', 4.40),
    (100200306, '2020-06-16',   3.30), (100200306, '2020-06-19',   5.55),
    (100200307, '2020-06-19',   1.10), (100200307, '2020-06-21',   9.90),
    (100200308, '2020-06-18',   0.50);

-- Расходы на три канала за каждую дату периода; часть дней по каналу разбита на две строки, чтобы SUM по дате был осмысленным.
INSERT INTO online_store.costs
SELECT round((40 + random() * 260)::numeric, 2),
       c.channel,
       d::date
FROM generate_series(date '2020-06-14', date '2020-06-21', interval '1 day') AS d
         CROSS JOIN (VALUES ('yandex_direct', 0), ('google_ads', 1), ('social_media', 2)) AS c(channel, ord)
         CROSS JOIN LATERAL generate_series(1, 1 + ((extract(isodow from d)::int + c.ord) % 2)) AS g(n);

-- Сессии: у 4-го пользователя четыре сессии с одного устройства, у 5-го — по паре с двух;
-- по разнице первой и последней сессии есть все три класса из практики («новый», «периодически активный», «долгосрочно активный»),
-- в том числе ровно 3 дня — граница классов.
INSERT INTO online_store.sessions VALUES
    (100200301, 'Москва',          'android', 'yandex_direct', 12.50, '2020-06-14 10:00'),
    (100200301, 'Москва',          'android', 'yandex_direct',  8.00, '2020-06-14 18:30'),
    (100200302, 'Москва',          'ios',     'google_ads',     22.00, '2020-06-15 09:00'),
    (100200302, 'Москва',          'ios',     'google_ads',     15.50, '2020-06-17 20:00'),
    (100200303, 'Казань',          'desktop', 'social_media',   40.00, '2020-06-16 12:00'),
    (100200303, 'Казань',          'desktop', 'social_media',   35.00, '2020-06-18 12:00'),
    (100200303, 'Казань',          'android', 'social_media',    9.00, '2020-06-19 12:00'),   -- ровно 3 дня после первой сессии
    (100200304, 'Сочи',            'desktop', 'email',          61.00, '2020-06-15 08:00'),
    (100200304, 'Сочи',            'desktop', 'email',          58.00, '2020-06-16 08:00'),
    (100200304, 'Сочи',            'desktop', 'email',          64.00, '2020-06-18 08:00'),
    (100200304, 'Сочи',            'desktop', 'email',          50.00, '2020-06-21 08:00'),
    (100200305, 'Казань',          'ios',     'google_ads',      7.50, '2020-06-15 21:00'),
    (100200305, 'Казань',          'ios',     'google_ads',      6.00, '2020-06-15 21:30'),
    (100200305, 'Казань',          'android', 'google_ads',     11.00, '2020-06-20 21:00'),
    (100200306, 'Москва',          'android', 'social_media',   30.00, '2020-06-16 19:00'),
    (100200307, 'Санкт-Петербург', 'desktop', 'yandex_direct',  95.00, '2020-06-14 11:00'),
    (100200307, 'Санкт-Петербург', 'ios',     'yandex_direct',  80.00, '2020-06-20 11:00'),
    (100200308, 'Москва',          'desktop', 'email',          48.00, '2020-06-18 07:00');

-- События в приложении: у 4-го и 8-го по одному событию — в практике им достаётся NULL вместо среднего числа дней.
INSERT INTO online_store.events VALUES
    (100200301, '2020-06-14', 'view_item'), (100200301, '2020-06-15', 'add_to_cart'),
    (100200301, '2020-06-17', 'purchase'),  (100200301, '2020-06-18', 'view_item'),
    (100200302, '2020-06-14', 'view_item'), (100200302, '2020-06-14', 'purchase'), (100200302, '2020-06-20', 'view_item'),
    (100200303, '2020-06-16', 'view_item'), (100200303, '2020-06-21', 'purchase'),
    (100200304, '2020-06-17', 'view_item'),
    (100200305, '2020-06-15', 'view_item'), (100200305, '2020-06-20', 'add_to_cart'), (100200305, '2020-06-21', 'purchase'),
    (100200306, '2020-06-16', 'view_item'), (100200306, '2020-06-19', 'view_item'),
    (100200307, '2020-06-14', 'search'),    (100200307, '2020-06-21', 'view_item'),
    (100200308, '2020-06-18', 'view_item');

INSERT INTO online_store.profiles VALUES
    (100200301, '2020-06-14 09:55', true,  '2020-06-14', 'Москва',          'yandex_direct', 'android', '2020-06-01'),
    (100200302, '2020-06-15 08:50', true,  '2020-06-15', 'Москва',          'google_ads',    'ios',     '2020-06-01'),
    (100200303, '2020-06-16 11:40', true,  '2020-06-16', 'Казань',          'social_media',  'desktop', '2020-06-01'),
    (100200304, '2020-06-15 07:45', false, '2020-06-15', 'Сочи',            'email',         'desktop', '2020-06-01'),
    (100200305, '2020-06-15 20:50', true,  '2020-06-15', 'Казань',          'google_ads',    'ios',     '2020-06-01'),
    (100200306, '2020-06-16 18:55', true,  '2020-06-16', 'Москва',          'social_media',  'android', '2020-06-01'),
    (100200307, '2020-06-14 10:40', true,  '2020-06-14', 'Санкт-Петербург', 'yandex_direct', 'desktop', '2020-06-01'),
    (100200308, '2020-06-18 06:50', false, '2020-06-18', 'Москва',          'email',         'desktop', '2020-06-01');
