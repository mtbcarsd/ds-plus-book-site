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
