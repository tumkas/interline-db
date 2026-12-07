SET search_path TO interline, public;

CREATE OR REPLACE PROCEDURE pg_temp.expect_rejected(p_label TEXT, p_expected_error TEXT, p_statement TEXT)
LANGUAGE plpgsql AS $$
BEGIN
    BEGIN
        EXECUTE p_statement;
    EXCEPTION WHEN OTHERS THEN
        IF POSITION(p_expected_error IN SQLERRM) = 0 THEN
            RAISE EXCEPTION '% failed with an unexpected error: %', p_label, SQLERRM;
        END IF;

        RAISE NOTICE '% rejected: %', p_label, SQLERRM;
        RETURN;
    END;

    RAISE EXCEPTION '% was accepted, but the database must reject it', p_label;
END;
$$;

CALL pg_temp.expect_rejected('T1', 'is outside ticket 3 range', $$
    INSERT INTO seat_allocations (trip_id, leg_seq, seat_id, ticket_id)
    VALUES (102, 2, 5, 3)
$$);

CALL pg_temp.expect_rejected('T2', 'Carrier boundary violation', $$
    INSERT INTO trips (route_id, coach_id, primary_driver_id, scheduled_departure_at, scheduled_arrival_at)
    VALUES (1, 4, 2, '2026-12-10 08:00+03', '2026-12-10 17:20+03')
$$);

CALL pg_temp.expect_rejected('T3', 'Coach temporal overlap', $$
    INSERT INTO trips (route_id, coach_id, primary_driver_id, scheduled_departure_at, scheduled_arrival_at)
    VALUES (1, 2, 2, '2026-12-01 10:00+03', '2026-12-01 19:20+03')
$$);

CALL pg_temp.expect_rejected('T4', 'Cannot swap coach', $$
    UPDATE trips
    SET coach_id = 3
    WHERE trip_id = 102
$$);

CALL pg_temp.expect_rejected('T5', 'Seat/model mismatch', $$
    INSERT INTO tickets (
        booking_id, trip_id, passenger_id, seat_id, tariff_id,
        board_leg_seq, alight_leg_seq, fare_tier, seat_class,
        fare_amount_cents, currency_code, ticket_status, issued_at
    ) VALUES (
        3, 102, 5, 9, 8,
        1, 3, 'FLEX', 'EXTRA_LEGROOM',
        340000, 'RUB', 'ISSUED', NOW()
    )
$$);

CALL pg_temp.expect_rejected('T6', 'Over-refund blocked', $$
    INSERT INTO payments (
        booking_id, ticket_id, payment_type, amount_cents, currency_code,
        payment_method, provider_tx_id, payment_status, created_at, processed_at
    ) VALUES (
        2, 3, 'REFUND', 150000, 'RUB',
        'SBP', 'PGW-RF-10008', 'SUCCEEDED', NOW(), NOW()
    )
$$);

CALL pg_temp.expect_rejected('T7', 'Overlapping tariff window', $$
    INSERT INTO route_tariffs (route_id, from_stop_seq, to_stop_seq, fare_tier, seat_class, price_cents, effective_from)
    VALUES (1, 1, 2, 'STANDARD', 'REGULAR', 95000, '2026-06-01 00:00+03')
$$);

CALL pg_temp.expect_rejected('T8', 'is in status MAINTENANCE', $$
    INSERT INTO trips (route_id, coach_id, primary_driver_id, scheduled_departure_at, scheduled_arrival_at)
    VALUES (1, 5, 2, '2026-12-15 08:00+03', '2026-12-15 17:20+03')
$$);

CALL pg_temp.expect_rejected('T9', 'must go from stop 1 to stop 2', $$
    UPDATE trip_legs
    SET to_stop_id = 4
    WHERE trip_id = 102
      AND leg_seq = 1
$$);

CALL pg_temp.expect_rejected('T10', 'cannot be changed', $$
    UPDATE payments
    SET amount_cents = 100
    WHERE payment_id = 1
$$);

CALL pg_temp.expect_rejected('T11', 'cannot be deleted', $$
    DELETE FROM payments
    WHERE payment_id = 1
$$);

CALL pg_temp.expect_rejected('T12', 'seat_allocations_pkey', $$
    INSERT INTO seat_allocations (trip_id, leg_seq, seat_id, ticket_id)
    SELECT 102, 2, 5, tk.ticket_id
    FROM tickets tk
    JOIN bookings b ON b.booking_id = tk.booking_id
    WHERE b.booking_reference = 'IL-2026-E5005'
$$);
