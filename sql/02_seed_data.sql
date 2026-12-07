SET search_path TO interline, public;

INSERT INTO cities (city_id, city_name, region_name, country_code, timezone_name) VALUES
(1, 'Moscow',           'Moscow',              'RU', 'Europe/Moscow'),
(2, 'Tver',             'Tver Oblast',         'RU', 'Europe/Moscow'),
(3, 'Veliky Novgorod',  'Novgorod Oblast',     'RU', 'Europe/Moscow'),
(4, 'Saint Petersburg', 'Saint Petersburg',    'RU', 'Europe/Moscow'),
(5, 'Vladimir',         'Vladimir Oblast',     'RU', 'Europe/Moscow'),
(6, 'Nizhny Novgorod',  'Nizhny Novgorod Obl.','RU', 'Europe/Moscow');

INSERT INTO stops (stop_id, city_id, stop_name, address, latitude, longitude) VALUES
(1, 1, 'Severnye Vorota Bus Terminal', '73A Dybenko St, Moscow',           55.880556, 37.482778),
(2, 2, 'Tver Central Bus Station',     '2 Kominterna St, Tver',            56.835000, 35.892500),
(3, 3, 'Novgorod Bus Station',         '1 Oktyabrskaya St, V. Novgorod',   58.525556, 31.261389),
(4, 4, 'Obvodny Canal Bus Station',    '36 Obvodny Canal Emb, SPb',        59.914167, 30.355278),
(5, 1, 'Shchyolkovsky Bus Terminal',   '75 Shchyolkovskoye Hwy, Moscow',   55.811111, 37.798889),
(6, 5, 'Vladimir Bus Station',         '2 Vokzalnaya St, Vladimir',        56.127778, 40.417778),
(7, 6, 'Shcherbinki Bus Terminal',     '234A Gagarin Ave, N. Novgorod',    56.239722, 43.963611);

INSERT INTO carriers (carrier_id, legal_name, tax_id, support_phone) VALUES
(1, 'NorthWest Express LLC', '7701234567', '+7-800-555-0101'),
(2, 'VolgaLine Coaches JSC', '5260987654', '+7-800-555-0202');

INSERT INTO coach_models (model_id, manufacturer, model_name, luggage_capacity_kg) VALUES
(1, 'Yutong',   'ZK6128H',    1800),
(2, 'Setra',    'S 516 HDH',  2400);

INSERT INTO amenities (amenity_code, amenity_name, description) VALUES
('WIFI',            'High-Speed Wi-Fi',     '4G/LTE passenger Wi-Fi router'),
('USB_OUTLET',      'USB-C / 220V Outlets', 'Individual charging ports at every seat'),
('WC',              'Onboard Restroom',     'Chemical toilet at rear cabin'),
('AC',              'Climate Control',      'Dual-zone HVAC system'),
('WHEELCHAIR_LIFT', 'Wheelchair Lift',      'Hydraulic boarding lift at mid-door');

INSERT INTO coach_model_amenities (model_id, amenity_code) VALUES
(1, 'WIFI'), (1, 'USB_OUTLET'), (1, 'AC'),
(2, 'WIFI'), (2, 'USB_OUTLET'), (2, 'WC'), (2, 'AC'), (2, 'WHEELCHAIR_LIFT');

INSERT INTO safety_certifications (cert_code, cert_name, issuing_authority) VALUES
('EURO_6',   'Euro 6 Emission Standard',    'UN ECE Transport Division'),
('ECE_R66',  'Rollover Strength Approval',  'UN ECE Regulation No. 66'),
('GLONASS',  'ERA-GLONASS Telemetry Cert',  'Rosstandart');

INSERT INTO coach_model_certifications (model_id, cert_code, valid_from, valid_until) VALUES
(1, 'EURO_6',  '2022-01-01', NULL),
(1, 'GLONASS', '2024-01-01', '2028-12-31'),
(2, 'EURO_6',  '2023-01-01', NULL),
(2, 'ECE_R66', '2023-06-01', '2029-06-01'),
(2, 'GLONASS', '2024-01-01', '2028-12-31');

INSERT INTO seats (seat_id, model_id, seat_number, deck_number, seat_type, is_extra_legroom) VALUES
(1,  1, '1A', 1, 'WINDOW', TRUE),
(2,  1, '1B', 1, 'AISLE',  TRUE),
(3,  1, '1C', 1, 'AISLE',  TRUE),
(4,  1, '1D', 1, 'WINDOW', TRUE),
(5,  1, '2A', 1, 'WINDOW', FALSE),
(6,  1, '2B', 1, 'AISLE',  FALSE),
(7,  1, '2C', 1, 'AISLE',  FALSE),
(8,  1, '2D', 1, 'WINDOW', FALSE);

INSERT INTO seats (seat_id, model_id, seat_number, deck_number, seat_type, is_extra_legroom) VALUES
(9,  2, '1A', 1, 'WINDOW',     TRUE),
(10, 2, '1B', 1, 'AISLE',      TRUE),
(11, 2, '2A', 1, 'WINDOW',     FALSE),
(12, 2, '2B', 1, 'AISLE',      FALSE),
(13, 2, '2C', 1, 'WINDOW',     FALSE),
(14, 2, '2D', 1, 'ACCESSIBLE', FALSE);

INSERT INTO coaches (coach_id, carrier_id, model_id, license_plate, vin, manufacture_year, status) VALUES
(1, 1, 1, 'A101AA777', 'LZYTBTD60N1000001', 2023, 'ACTIVE'),
(2, 1, 1, 'A102AA777', 'LZYTBTD60N1000002', 2024, 'ACTIVE'),
(3, 1, 2, 'B205BB777', 'WKK41021013000003', 2024, 'ACTIVE'),
(4, 2, 1, 'E301EE152', 'LZYTBTD60N1000004', 2023, 'ACTIVE'),
(5, 1, 1, 'A199AA777', 'LZYTBTD60N1000005', 2020, 'MAINTENANCE');

INSERT INTO drivers (driver_id, carrier_id, full_name, license_number, license_expiry_date, phone) VALUES
(1, 1, 'Alexey Smirnov',  '77-AA-100201', '2029-05-15', '+7-916-100-0001'),
(2, 1, 'Dmitry Volkov',   '77-AA-100202', '2028-11-30', '+7-916-100-0002'),
(3, 2, 'Sergey Morozov',  '52-BB-200301', '2029-08-20', '+7-920-200-0001');

INSERT INTO routes (route_id, carrier_id, route_code, route_name) VALUES
(1, 1, 'M11-EXP', 'Moscow - Tver - Veliky Novgorod - Saint Petersburg'),
(2, 2, 'M7-VLG',  'Moscow - Vladimir - Nizhny Novgorod');

INSERT INTO route_stops (route_id, stop_seq, stop_id, distance_from_origin_km, offset_arrival_min, offset_departure_min) VALUES
(1, 1, 1,   0.00,   0,   0),
(1, 2, 2, 178.50, 140, 155),
(1, 3, 3, 526.00, 410, 425),
(1, 4, 4, 712.00, 560, 560),
(2, 1, 5,   0.00,   0,   0),
(2, 2, 6, 188.00, 165, 180),
(2, 3, 7, 424.50, 360, 360);

INSERT INTO route_tariffs (tariff_id, route_id, from_stop_seq, to_stop_seq, fare_tier, seat_class, price_cents, currency_code, effective_from, effective_to) VALUES
(1,  1, 1, 2, 'STANDARD', 'REGULAR',       90000,  'RUB', '2026-01-01 00:00+03', NULL),
(2,  1, 1, 2, 'FLEX',     'REGULAR',       115000, 'RUB', '2026-01-01 00:00+03', NULL),
(3,  1, 1, 2, 'STANDARD', 'EXTRA_LEGROOM', 120000, 'RUB', '2026-01-01 00:00+03', NULL),

(4,  1, 2, 4, 'STANDARD', 'REGULAR',       190000, 'RUB', '2026-01-01 00:00+03', NULL),
(5,  1, 2, 4, 'FLEX',     'EXTRA_LEGROOM', 260000, 'RUB', '2026-01-01 00:00+03', NULL),

(6,  1, 1, 4, 'STANDARD', 'REGULAR',       240000, 'RUB', '2026-01-01 00:00+03', NULL),
(7,  1, 1, 4, 'FLEX',     'REGULAR',       290000, 'RUB', '2026-01-01 00:00+03', NULL),
(8,  1, 1, 4, 'FLEX',     'EXTRA_LEGROOM', 340000, 'RUB', '2026-01-01 00:00+03', NULL),

(9,  1, 1, 3, 'STANDARD', 'REGULAR',       180000, 'RUB', '2026-01-01 00:00+03', NULL),

(10, 2, 1, 3, 'STANDARD', 'REGULAR',       165000, 'RUB', '2026-01-01 00:00+03', NULL),
(11, 2, 1, 3, 'FLEX',     'EXTRA_LEGROOM', 235000, 'RUB', '2026-01-01 00:00+03', NULL),

(12, 2, 1, 2, 'STANDARD', 'REGULAR',       85000,  'RUB', '2026-01-01 00:00+03', NULL);

INSERT INTO trips (trip_id, route_id, coach_id, primary_driver_id, scheduled_departure_at, scheduled_arrival_at, status) VALUES
(101, 1, 1, 1, '2026-11-25 08:00+03', '2026-11-25 17:20+03', 'COMPLETED'),
(102, 1, 1, 1, '2026-12-01 08:00+03', '2026-12-01 17:20+03', 'SCHEDULED'),
(103, 1, 3, 2, '2026-12-01 21:00+03', '2026-12-02 06:20+03', 'SCHEDULED'),
(104, 2, 4, 3, '2026-12-01 09:30+03', '2026-12-01 15:30+03', 'SCHEDULED');

INSERT INTO trip_legs (trip_id, leg_seq, from_stop_id, to_stop_id, scheduled_leg_dep_at, scheduled_leg_arr_at, actual_leg_dep_at, actual_leg_arr_at) VALUES
(101, 1, 1, 2, '2026-11-25 08:00+03', '2026-11-25 10:20+03', '2026-11-25 08:02+03', '2026-11-25 10:24+03'),
(101, 2, 2, 3, '2026-11-25 10:35+03', '2026-11-25 14:50+03', '2026-11-25 10:38+03', '2026-11-25 15:02+03'),
(101, 3, 3, 4, '2026-11-25 15:05+03', '2026-11-25 17:20+03', '2026-11-25 15:10+03', '2026-11-25 17:28+03'),

(102, 1, 1, 2, '2026-12-01 08:00+03', '2026-12-01 10:20+03', NULL, NULL),
(102, 2, 2, 3, '2026-12-01 10:35+03', '2026-12-01 14:50+03', NULL, NULL),
(102, 3, 3, 4, '2026-12-01 15:05+03', '2026-12-01 17:20+03', NULL, NULL),

(103, 1, 1, 2, '2026-12-01 21:00+03', '2026-12-01 23:20+03', NULL, NULL),
(103, 2, 2, 3, '2026-12-01 23:35+03', '2026-12-02 03:50+03', NULL, NULL),
(103, 3, 3, 4, '2026-12-02 04:05+03', '2026-12-02 06:20+03', NULL, NULL),

(104, 1, 5, 6, '2026-12-01 09:30+03', '2026-12-01 12:15+03', NULL, NULL),
(104, 2, 6, 7, '2026-12-01 12:30+03', '2026-12-01 15:30+03', NULL, NULL);

INSERT INTO passengers (passenger_id, full_name, email, phone, document_type, document_issuing_country, document_number, date_of_birth) VALUES
(1, 'Georgy Kuznetsov',  'g.kuznetsov@hse.ru', '+7-916-111-1111', 'PASSPORT',   'RU', '4510-123456', '2004-03-14'),
(2, 'Daniil Kurbatov',   'd.kurbatov@hse.ru',  '+7-916-222-2222', 'PASSPORT',   'RU', '4511-654321', '2004-07-22'),
(3, 'Elena Sokolova',    'e.sokolova@mail.ru', '+7-921-333-3333', 'PASSPORT',   'RU', '4012-777888', '1988-11-05'),
(4, 'Mikhail Sokolov',   NULL,                 NULL,              'BIRTH_CERT', 'RU', 'IV-AK-901234','2017-04-19'),
(5, 'Ivan Petrov',       'i.petrov@yandex.ru', '+7-903-444-4444', 'PASSPORT',   'RU', '4615-555666', '1995-09-30');

INSERT INTO bookings (booking_id, booking_reference, buyer_passenger_id, contact_email, booking_status, currency_code, created_at, expires_at) VALUES
(1, 'IL-2026-A1001', 1, 'g.kuznetsov@hse.ru', 'CONFIRMED',          'RUB', '2026-11-20 12:00+03', NULL),
(2, 'IL-2026-B2002', 3, 'e.sokolova@mail.ru', 'CONFIRMED',          'RUB', '2026-11-26 14:15+03', NULL),
(3, 'IL-2026-C3003', 5, 'i.petrov@yandex.ru', 'CONFIRMED',          'RUB', '2026-11-26 16:00+03', NULL),
(4, 'IL-2026-D4004', 2, 'd.kurbatov@hse.ru',  'PARTIALLY_REFUNDED', 'RUB', '2026-11-26 18:30+03', NULL),

(5, 'IL-2026-F6006', 1, 'g.kuznetsov@hse.ru', 'PENDING',            'RUB', '2026-11-27 09:00+03', '2026-11-27 09:15+03');

INSERT INTO tickets (ticket_id, booking_id, trip_id, passenger_id, seat_id, tariff_id, board_leg_seq, alight_leg_seq, fare_tier, seat_class, fare_amount_cents, currency_code, ticket_status, issued_at, cancelled_at) VALUES
(1, 1, 101, 1, 1, 8, 1, 3, 'FLEX',     'EXTRA_LEGROOM', 340000, 'RUB', 'BOARDED',  '2026-11-20 12:01+03', NULL),
(2, 1, 101, 2, 2, 8, 1, 3, 'FLEX',     'EXTRA_LEGROOM', 340000, 'RUB', 'BOARDED',  '2026-11-20 12:01+03', NULL),

(3, 2, 102, 3, 5, 1, 1, 1, 'STANDARD', 'REGULAR',        90000, 'RUB', 'ISSUED',   '2026-11-26 14:16+03', NULL),
(4, 2, 102, 4, 6, 1, 1, 1, 'STANDARD', 'REGULAR',        90000, 'RUB', 'ISSUED',   '2026-11-26 14:16+03', NULL),

(5, 3, 102, 5, 5, 4, 2, 3, 'STANDARD', 'REGULAR',       190000, 'RUB', 'ISSUED',   '2026-11-26 16:02+03', NULL),

(6, 4, 102, 2, 7, 6, 1, 3, 'STANDARD', 'REGULAR',       240000, 'RUB', 'REFUNDED', '2026-11-26 18:31+03', '2026-11-27 10:00+03'),
(7, 4, 104, 2, 1, 11,1, 2, 'FLEX',     'EXTRA_LEGROOM', 235000, 'RUB', 'ISSUED',   '2026-11-26 18:31+03', NULL),

(8, 5, 102, 1, 7, 4, 2, 3, 'STANDARD', 'REGULAR',       190000, 'RUB', 'RESERVED', NULL,                  NULL);

INSERT INTO seat_allocations (trip_id, leg_seq, seat_id, ticket_id) VALUES
(101, 1, 1, 1), (101, 2, 1, 1), (101, 3, 1, 1),
(101, 1, 2, 2), (101, 2, 2, 2), (101, 3, 2, 2),
(102, 1, 5, 3),
(102, 1, 6, 4),
(102, 2, 5, 5), (102, 3, 5, 5),
(104, 1, 1, 7), (104, 2, 1, 7),
(102, 2, 7, 8), (102, 3, 7, 8);

INSERT INTO payments (payment_id, booking_id, ticket_id, payment_type, amount_cents, currency_code, payment_method, provider_tx_id, payment_status, created_at, processed_at) VALUES
(1, 1, NULL, 'CHARGE', 680000, 'RUB', 'CARD', 'PGW-TX-10001', 'SUCCEEDED', '2026-11-20 12:00+03', '2026-11-20 12:01+03'),
(2, 2, NULL, 'CHARGE', 180000, 'RUB', 'SBP',  'PGW-TX-10002', 'SUCCEEDED', '2026-11-26 14:15+03', '2026-11-26 14:16+03'),
(3, 3, NULL, 'CHARGE', 190000, 'RUB', 'CARD', 'PGW-TX-10003', 'SUCCEEDED', '2026-11-26 16:01+03', '2026-11-26 16:02+03'),
(4, 4, NULL, 'CHARGE', 475000, 'RUB', 'CARD', 'PGW-TX-10004', 'SUCCEEDED', '2026-11-26 18:30+03', '2026-11-26 18:31+03'),
(5, 4, 6,    'REFUND', 240000, 'RUB', 'CARD', 'PGW-RF-10005', 'SUCCEEDED', '2026-11-27 10:00+03', '2026-11-27 10:01+03');

SELECT setval(pg_get_serial_sequence('cities',        'city_id'),      (SELECT MAX(city_id)      FROM cities));
SELECT setval(pg_get_serial_sequence('stops',         'stop_id'),      (SELECT MAX(stop_id)      FROM stops));
SELECT setval(pg_get_serial_sequence('carriers',      'carrier_id'),   (SELECT MAX(carrier_id)   FROM carriers));
SELECT setval(pg_get_serial_sequence('coach_models',  'model_id'),     (SELECT MAX(model_id)     FROM coach_models));
SELECT setval(pg_get_serial_sequence('seats',         'seat_id'),      (SELECT MAX(seat_id)      FROM seats));
SELECT setval(pg_get_serial_sequence('coaches',       'coach_id'),     (SELECT MAX(coach_id)     FROM coaches));
SELECT setval(pg_get_serial_sequence('drivers',       'driver_id'),    (SELECT MAX(driver_id)    FROM drivers));
SELECT setval(pg_get_serial_sequence('routes',        'route_id'),     (SELECT MAX(route_id)     FROM routes));
SELECT setval(pg_get_serial_sequence('route_tariffs', 'tariff_id'),    (SELECT MAX(tariff_id)    FROM route_tariffs));
SELECT setval(pg_get_serial_sequence('trips',         'trip_id'),      (SELECT MAX(trip_id)      FROM trips));
SELECT setval(pg_get_serial_sequence('passengers',    'passenger_id'), (SELECT MAX(passenger_id) FROM passengers));
SELECT setval(pg_get_serial_sequence('bookings',      'booking_id'),   (SELECT MAX(booking_id)   FROM bookings));
SELECT setval(pg_get_serial_sequence('tickets',       'ticket_id'),    (SELECT MAX(ticket_id)    FROM tickets));
SELECT setval(pg_get_serial_sequence('payments',      'payment_id'),   (SELECT MAX(payment_id)   FROM payments));
