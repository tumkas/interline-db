DROP SCHEMA IF EXISTS anomaly_demo CASCADE;
CREATE SCHEMA anomaly_demo;
SET search_path TO anomaly_demo, public;

CREATE TABLE trip_booking_raw (
    ticket_id        INT PRIMARY KEY,
    trip_id          INT          NOT NULL,
    route_code       VARCHAR(24)  NOT NULL,
    carrier_name     VARCHAR(120) NOT NULL,
    carrier_phone    VARCHAR(32)  NOT NULL,
    coach_plate      VARCHAR(20)  NOT NULL,
    coach_model      VARCHAR(80)  NOT NULL,
    driver_name      VARCHAR(120) NOT NULL,
    passenger_name   VARCHAR(120) NOT NULL,
    passenger_email  VARCHAR(120) NOT NULL,
    seat_number      VARCHAR(8)   NOT NULL,
    board_stop       VARCHAR(80)  NOT NULL,
    alight_stop      VARCHAR(80)  NOT NULL,
    fare_rub         NUMERIC(10,2) NOT NULL
);

INSERT INTO trip_booking_raw VALUES
(1001, 102, 'M11-EXP', 'NorthWest Express LLC', '+7-800-555-0101', 'A101AA777', 'Yutong ZK6128H', 'Alexey Smirnov', 'Elena Sokolova', 'e.sokolova@mail.ru', '2A', 'Moscow', 'Tver', 900.00),
(1002, 102, 'M11-EXP', 'NorthWest Express LLC', '+7-800-555-0101', 'A101AA777', 'Yutong ZK6128H', 'Alexey Smirnov', 'Ivan Petrov',    'i.petrov@yandex.ru', '2A', 'Tver',   'SPb',  1900.00),
(1003, 104, 'M7-VLG',  'VolgaLine Coaches JSC', '+7-800-555-0202', 'E301EE152', 'Yutong ZK6128H', 'Sergey Morozov', 'Daniil Kurbatov','d.kurbatov@hse.ru',  '1A', 'Moscow', 'N.Nov',2350.00);

UPDATE trip_booking_raw
SET carrier_phone = '+7-800-555-9999'
WHERE ticket_id = 1001;

SELECT carrier_name, COUNT(DISTINCT carrier_phone) AS distinct_phones_for_same_carrier
FROM trip_booking_raw
GROUP BY carrier_name;

DELETE FROM trip_booking_raw WHERE ticket_id = 1003;

SELECT COUNT(*) AS remaining_volgaline_records
FROM trip_booking_raw
WHERE carrier_name = 'VolgaLine Coaches JSC';
