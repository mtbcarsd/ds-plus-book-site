-- Демо-база проекта «Секреты Темнолесья» (внутриигровые покупки в фантазийной игре) для запуска SQL в браузере (PGlite).
-- Схема повторяет базу проекта тренажёра, данные СИНТЕТИЧЕСКИЕ: числа не совпадут с курсом, но качественная картина та же
-- (эпические Book of Legend и Bag of Holding — драйверы покупок, есть «нулевые» покупки, расы различаются по активности).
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
