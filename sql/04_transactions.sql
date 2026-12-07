SET search_path TO interline, public;

BEGIN;

SELECT trip_id, status
FROM trips
WHERE trip_id = 102
FOR SHARE;

DELETE FROM tickets tk
USING bookings b
WHERE b.booking_id = tk.booking_id
  AND tk.trip_id = 102
  AND tk.ticket_status = 'RESERVED'
  AND b.booking_status = 'PENDING'
  AND b.expires_at <= NOW();

INSERT INTO bookings (
    booking_reference, buyer_passenger_id, contact_email,
    booking_status, currency_code, created_at
) VALUES (
    'IL-2026-E5005', 6, 'm.ivanova@example.ru',
    'CONFIRMED', 'RUB', NOW()
);

INSERT INTO tickets (
    booking_id, trip_id, passenger_id, seat_id, tariff_id,
    board_leg_seq, alight_leg_seq, fare_tier, seat_class,
    fare_amount_cents, currency_code, ticket_status, issued_at
)
SELECT
    b.booking_id, 102, 6, 6, rt.tariff_id,
    2, 3, rt.fare_tier, rt.seat_class,
    rt.price_cents, rt.currency_code, 'ISSUED', NOW()
FROM bookings b
JOIN route_tariffs rt ON rt.tariff_id = 4
WHERE b.booking_reference = 'IL-2026-E5005';

INSERT INTO seat_allocations (trip_id, leg_seq, seat_id, ticket_id)
SELECT tk.trip_id, gs.leg_seq, tk.seat_id, tk.ticket_id
FROM tickets tk
JOIN bookings b ON b.booking_id = tk.booking_id
CROSS JOIN LATERAL generate_series(tk.board_leg_seq::INT, tk.alight_leg_seq::INT) AS gs(leg_seq)
WHERE b.booking_reference = 'IL-2026-E5005';

INSERT INTO payments (
    booking_id, ticket_id, payment_type, amount_cents, currency_code,
    payment_method, provider_tx_id, payment_status, created_at, processed_at
)
SELECT
    b.booking_id, NULL, 'CHARGE', 190000, 'RUB',
    'SBP', 'PGW-TX-10006', 'SUCCEEDED', NOW(), NOW()
FROM bookings b
WHERE b.booking_reference = 'IL-2026-E5005';

COMMIT;

BEGIN;

SELECT booking_id, booking_status
FROM bookings
WHERE booking_id = 2
FOR UPDATE;

SELECT ticket_id, fare_amount_cents, ticket_status
FROM tickets
WHERE ticket_id = 4 AND booking_id = 2
FOR UPDATE;

UPDATE tickets
SET ticket_status = 'REFUNDED',
    cancelled_at  = NOW()
WHERE ticket_id = 4
  AND ticket_status = 'ISSUED';

INSERT INTO payments (
    booking_id, ticket_id, payment_type, amount_cents, currency_code,
    payment_method, provider_tx_id, payment_status, created_at, processed_at
) VALUES (
    2, 4, 'REFUND', 90000, 'RUB',
    'SBP', 'PGW-RF-10007', 'SUCCEEDED', NOW(), NOW()
);

UPDATE bookings b
SET booking_status = CASE
    WHEN EXISTS (
        SELECT 1 FROM tickets tk
        WHERE tk.booking_id = b.booking_id
          AND tk.ticket_status IN ('RESERVED', 'ISSUED', 'BOARDED')
    ) THEN 'PARTIALLY_REFUNDED'
    ELSE 'CANCELLED'
END
WHERE b.booking_id = 2;

COMMIT;

BEGIN;

SELECT coach_id, model_id, status
FROM coaches
WHERE coach_id IN (1, 2)
ORDER BY coach_id
FOR UPDATE;

SELECT trip_id, coach_id, status
FROM trips
WHERE trip_id = 102
FOR UPDATE;

UPDATE trips
SET coach_id = 2
WHERE trip_id = 102;

UPDATE coaches
SET status = 'MAINTENANCE'
WHERE coach_id = 1;

COMMIT;
