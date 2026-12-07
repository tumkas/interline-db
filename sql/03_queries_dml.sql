SET search_path TO interline, public;

INSERT INTO passengers (
    full_name, email, phone, document_type,
    document_issuing_country, document_number, date_of_birth
) VALUES (
    'Maria Ivanova', 'm.ivanova@example.ru', '+7-915-777-8899',
    'PASSPORT', 'RU', '4518-998877', '1999-05-12'
)
RETURNING passenger_id, full_name, document_type, document_number, created_at;

WITH matching_segments AS (
    SELECT
        r.route_id,
        r.route_code,
        cr.legal_name          AS carrier_name,
        rs_from.stop_seq       AS board_seq,
        rs_to.stop_seq         AS alight_seq,
        s_from.stop_name       AS origin_stop,
        s_to.stop_name         AS dest_stop

    FROM routes r
    JOIN carriers    cr      ON cr.carrier_id = r.carrier_id AND cr.is_active
    JOIN route_stops rs_from ON rs_from.route_id = r.route_id
    JOIN route_stops rs_to   ON rs_to.route_id   = r.route_id
                            AND rs_to.stop_seq   > rs_from.stop_seq
    JOIN stops       s_from  ON s_from.stop_id = rs_from.stop_id AND s_from.is_active
    JOIN stops       s_to    ON s_to.stop_id   = rs_to.stop_id   AND s_to.is_active
    JOIN cities      c_from  ON c_from.city_id = s_from.city_id
    JOIN cities      c_to    ON c_to.city_id   = s_to.city_id

    WHERE r.is_active
      AND c_from.city_name = 'Moscow'
      AND c_to.city_name   = 'Saint Petersburg'
)

SELECT
    t.trip_id,
    ms.route_code,
    ms.carrier_name,
    ms.origin_stop,
    ms.dest_stop,
    tl_board.scheduled_leg_dep_at                          AS departure_at,
    tl_alight.scheduled_leg_arr_at                         AS arrival_at,
    cm.manufacturer || ' ' || cm.model_name                AS coach_model,
    (
        SELECT STRING_AGG(a.amenity_name, ', ' ORDER BY a.amenity_name)
        FROM coach_model_amenities cma
        JOIN amenities a ON a.amenity_code = cma.amenity_code
        WHERE cma.model_id = cm.model_id
    )                                                      AS amenities,
    ROUND((
        SELECT MIN(rt.price_cents)
        FROM route_tariffs rt
        WHERE rt.route_id      = ms.route_id
          AND rt.from_stop_seq = ms.board_seq
          AND rt.to_stop_seq   = ms.alight_seq
          AND rt.effective_from <= NOW()
          AND (rt.effective_to IS NULL OR rt.effective_to > NOW())
    ) / 100.0, 2)                                          AS min_price_rub

FROM matching_segments ms
JOIN trips        t         ON t.route_id = ms.route_id
JOIN coaches      ch        ON ch.coach_id = t.coach_id
JOIN coach_models cm        ON cm.model_id = ch.model_id
JOIN trip_legs    tl_board  ON tl_board.trip_id = t.trip_id AND tl_board.leg_seq = ms.board_seq
JOIN trip_legs    tl_alight ON tl_alight.trip_id = t.trip_id AND tl_alight.leg_seq = ms.alight_seq - 1

WHERE t.status IN ('SCHEDULED', 'BOARDING')
  AND tl_board.scheduled_leg_dep_at >= '2026-12-01 00:00+03'
  AND tl_board.scheduled_leg_dep_at <  '2026-12-02 00:00+03'
ORDER BY tl_board.scheduled_leg_dep_at;

SELECT
    s.seat_id,
    s.deck_number,
    s.seat_number,
    s.seat_type,
    s.is_extra_legroom

FROM trips t
JOIN coaches c ON c.coach_id = t.coach_id
JOIN seats   s ON s.model_id = c.model_id

WHERE t.trip_id = 102
  AND t.status IN ('SCHEDULED', 'BOARDING')
  AND EXISTS (SELECT 1 FROM trip_legs tl WHERE tl.trip_id = t.trip_id AND tl.leg_seq = 2)
  AND EXISTS (SELECT 1 FROM trip_legs tl WHERE tl.trip_id = t.trip_id AND tl.leg_seq = 3)
  AND NOT EXISTS (
      SELECT 1
      FROM seat_allocations sa
      JOIN tickets  tk ON tk.ticket_id  = sa.ticket_id
      JOIN bookings b  ON b.booking_id  = tk.booking_id
      WHERE sa.trip_id = t.trip_id
        AND sa.seat_id = s.seat_id
        AND sa.leg_seq BETWEEN 2 AND 3
        AND tk.ticket_status IN ('RESERVED', 'ISSUED', 'BOARDED')
        AND (b.booking_status <> 'PENDING' OR b.expires_at > NOW())
  )
ORDER BY s.deck_number,
         NULLIF(regexp_replace(s.seat_number, '\D', '', 'g'), '')::INT NULLS LAST,
         s.seat_number;

UPDATE trip_legs
SET actual_leg_dep_at = '2026-12-01 08:03+03',
    actual_leg_arr_at = '2026-12-01 10:26+03'
WHERE trip_id = 102
  AND leg_seq = 1
RETURNING trip_id, leg_seq, scheduled_leg_arr_at, actual_leg_arr_at,
          ROUND(EXTRACT(EPOCH FROM (actual_leg_arr_at - scheduled_leg_arr_at)) / 60.0, 1) AS delay_min;

UPDATE route_tariffs
SET effective_to = '2026-12-20 00:00+03'
WHERE tariff_id = 6
  AND effective_to IS NULL
RETURNING tariff_id, route_id, from_stop_seq, to_stop_seq, price_cents, effective_from, effective_to;

DELETE FROM tickets tk
USING bookings b
WHERE b.booking_id = tk.booking_id
  AND tk.ticket_status = 'RESERVED'
  AND b.booking_status = 'PENDING'
  AND b.expires_at <= NOW()
RETURNING tk.ticket_id, b.booking_reference, tk.trip_id, tk.seat_id, tk.board_leg_seq, tk.alight_leg_seq;

DELETE FROM bookings b
WHERE b.booking_status = 'PENDING'
  AND b.expires_at <= NOW()
  AND NOT EXISTS (
      SELECT 1 FROM payments p
      WHERE p.booking_id = b.booking_id
  )
  AND NOT EXISTS (
      SELECT 1 FROM tickets tk
      WHERE tk.booking_id = b.booking_id
  )
RETURNING b.booking_id, b.booking_reference, b.expires_at;

WITH trip_capacity AS (
    SELECT
        t.trip_id,
        t.route_id,
        r.route_code,
        cap.seat_capacity

    FROM trips t
    JOIN routes                 r   ON r.route_id   = t.route_id
    JOIN coaches                c   ON c.coach_id   = t.coach_id
    JOIN v_coach_model_capacity cap ON cap.model_id = c.model_id

    WHERE t.status IN ('SCHEDULED', 'BOARDING', 'DEPARTED', 'COMPLETED')
),

leg_occupancy AS (
    SELECT
        sa.trip_id,
        sa.leg_seq,
        COUNT(*) AS occupied_seats

    FROM seat_allocations sa
    JOIN tickets tk ON tk.ticket_id = sa.ticket_id

    WHERE tk.ticket_status IN ('ISSUED', 'BOARDED')
    GROUP BY sa.trip_id, sa.leg_seq
),

route_leg_stats AS (
    SELECT
        tc.route_id,
        tc.route_code,
        tl.leg_seq,
        s_from.stop_name                                       AS leg_from,
        s_to.stop_name                                         AS leg_to,
        COUNT(DISTINCT tc.trip_id)                             AS trip_count,
        COALESCE(SUM(lo.occupied_seats), 0)                    AS total_occupied,
        SUM(tc.seat_capacity)                                  AS total_capacity,
        ROUND(
            100.0 * COALESCE(SUM(lo.occupied_seats), 0)
            / NULLIF(SUM(tc.seat_capacity), 0),
            2
        )                                                      AS load_factor_pct

    FROM trip_capacity tc
    JOIN trip_legs tl          ON tl.trip_id     = tc.trip_id
    JOIN stops     s_from      ON s_from.stop_id = tl.from_stop_id
    JOIN stops     s_to        ON s_to.stop_id   = tl.to_stop_id
    LEFT JOIN leg_occupancy lo ON lo.trip_id = tl.trip_id AND lo.leg_seq = tl.leg_seq

    GROUP BY tc.route_id, tc.route_code, tl.leg_seq, s_from.stop_name, s_to.stop_name
)

SELECT
    route_code,
    leg_seq,
    leg_from,
    leg_to,
    trip_count,
    total_occupied,
    total_capacity,
    load_factor_pct,
    RANK() OVER (PARTITION BY route_id ORDER BY load_factor_pct DESC) AS bottleneck_rank

FROM route_leg_stats
ORDER BY route_code, leg_seq;

WITH leg_delays AS (
    SELECT
        cr.legal_name                                          AS carrier_name,
        r.route_code,
        tl.trip_id,
        tl.leg_seq,
        s_from.stop_name || ' -> ' || s_to.stop_name           AS segment_label,
        ROUND(EXTRACT(EPOCH FROM (tl.actual_leg_arr_at - tl.scheduled_leg_arr_at)) / 60.0, 1) AS arr_delay_min

    FROM trip_legs tl
    JOIN trips    t      ON t.trip_id    = tl.trip_id
    JOIN routes   r      ON r.route_id   = t.route_id
    JOIN carriers cr     ON cr.carrier_id = r.carrier_id
    JOIN stops    s_from ON s_from.stop_id = tl.from_stop_id
    JOIN stops    s_to   ON s_to.stop_id   = tl.to_stop_id

    WHERE tl.actual_leg_arr_at IS NOT NULL
)

SELECT
    carrier_name,
    route_code,
    trip_id,
    leg_seq,
    segment_label,
    arr_delay_min,
    COALESCE(
        arr_delay_min - LAG(arr_delay_min) OVER (PARTITION BY trip_id ORDER BY leg_seq),
        arr_delay_min
    )                                                          AS incremental_delay_min,
    ROUND(AVG(arr_delay_min) OVER (PARTITION BY trip_id), 1)   AS trip_avg_delay_min,
    CASE WHEN arr_delay_min <= 10.0 THEN 'ON_TIME' ELSE 'DELAYED' END AS sla_status

FROM leg_delays
ORDER BY trip_id, leg_seq;

WITH route_financials AS (
    SELECT
        cr.legal_name                                          AS carrier_name,
        r.route_code,
        COUNT(tk.ticket_id)                                    AS total_tickets,
        COUNT(tk.ticket_id) FILTER (WHERE tk.ticket_status IN ('ISSUED', 'BOARDED')) AS active_tickets,
        SUM(tk.fare_amount_cents)                              AS gross_ticket_cents,
        COALESCE(SUM(rf.refunded_cents), 0)                    AS refunded_cents,
        SUM(tk.fare_amount_cents) - COALESCE(SUM(rf.refunded_cents), 0) AS net_revenue_cents

    FROM tickets tk
    JOIN trips    t  ON t.trip_id     = tk.trip_id
    JOIN routes   r  ON r.route_id    = t.route_id
    JOIN carriers cr ON cr.carrier_id = r.carrier_id
    LEFT JOIN (
        SELECT ticket_id, SUM(amount_cents) AS refunded_cents
        FROM payments
        WHERE payment_type = 'REFUND' AND payment_status = 'SUCCEEDED' AND ticket_id IS NOT NULL
        GROUP BY ticket_id
    ) rf ON rf.ticket_id = tk.ticket_id

    WHERE tk.ticket_status <> 'RESERVED'
    GROUP BY cr.legal_name, r.route_code
)

SELECT
    carrier_name,
    route_code,
    total_tickets,
    active_tickets,
    ROUND(gross_ticket_cents / 100.0, 2)                       AS gross_rub,
    ROUND(refunded_cents / 100.0, 2)                           AS refunded_rub,
    ROUND(net_revenue_cents / 100.0, 2)                        AS net_revenue_rub,
    ROUND(100.0 * refunded_cents / NULLIF(gross_ticket_cents, 0), 2) AS refund_rate_pct,
    ROUND(
        100.0 * net_revenue_cents / NULLIF(SUM(net_revenue_cents) OVER (), 0),
        2
    )                                                          AS revenue_share_pct

FROM route_financials
ORDER BY net_revenue_cents DESC;

SELECT
    t.trip_id,
    r.route_code,
    s.seat_number,
    COUNT(DISTINCT tk.ticket_id)                               AS distinct_tickets_on_seat,
    STRING_AGG(
        p.full_name || ' [L' || tk.board_leg_seq || '-L' || tk.alight_leg_seq || ']',
        ' | ' ORDER BY tk.board_leg_seq
    )                                                          AS passenger_chain,
    ROUND(SUM(tk.fare_amount_cents) / 100.0, 2)                AS combined_seat_revenue_rub,
    (
        SELECT ROUND(MAX(rt.price_cents) / 100.0, 2)
        FROM route_tariffs rt
        WHERE rt.route_id      = t.route_id
          AND rt.from_stop_seq = 1
          AND rt.to_stop_seq   = (SELECT MAX(stop_seq) FROM route_stops WHERE route_id = t.route_id)
          AND rt.fare_tier     = 'STANDARD'
          AND rt.seat_class    = CASE WHEN s.is_extra_legroom THEN 'EXTRA_LEGROOM' ELSE 'REGULAR' END
    )                                                          AS full_route_standard_rub

FROM tickets tk
JOIN trips      t  ON t.trip_id      = tk.trip_id
JOIN routes     r  ON r.route_id     = t.route_id
JOIN seats      s  ON s.seat_id      = tk.seat_id
JOIN passengers p  ON p.passenger_id = tk.passenger_id

WHERE tk.ticket_status IN ('ISSUED', 'BOARDED')
GROUP BY t.trip_id, t.route_id, r.route_code, s.seat_id, s.seat_number, s.is_extra_legroom
HAVING COUNT(DISTINCT tk.ticket_id) > 1
ORDER BY combined_seat_revenue_rub DESC;
