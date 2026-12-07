DROP SCHEMA IF EXISTS interline CASCADE;
CREATE SCHEMA interline;
SET search_path TO interline, public;

CREATE TABLE cities (
    city_id       BIGSERIAL PRIMARY KEY,
    city_name     VARCHAR(120) NOT NULL,
    region_name   VARCHAR(120) NOT NULL,
    country_code  CHAR(2)      NOT NULL CHECK (country_code ~ '^[A-Z]{2}$'),
    timezone_name VARCHAR(64)  NOT NULL,

    CONSTRAINT uq_cities_identity UNIQUE (city_name, region_name, country_code)
);

CREATE TABLE stops (
    stop_id    BIGSERIAL PRIMARY KEY,
    city_id    BIGINT       NOT NULL REFERENCES cities(city_id) ON DELETE RESTRICT,
    stop_name  VARCHAR(150) NOT NULL,
    address    VARCHAR(255) NOT NULL,
    latitude   NUMERIC(9,6) NOT NULL CHECK (latitude BETWEEN -90 AND 90),
    longitude  NUMERIC(9,6) NOT NULL CHECK (longitude BETWEEN -180 AND 180),
    is_active  BOOLEAN      NOT NULL DEFAULT TRUE,

    CONSTRAINT uq_stops_city_name UNIQUE (city_id, stop_name)
);

CREATE TABLE carriers (
    carrier_id    BIGSERIAL PRIMARY KEY,
    legal_name    VARCHAR(180) NOT NULL,
    tax_id        VARCHAR(32)  NOT NULL UNIQUE,
    support_phone VARCHAR(32)  NOT NULL,
    is_active     BOOLEAN      NOT NULL DEFAULT TRUE
);

CREATE TABLE coach_models (
    model_id            BIGSERIAL PRIMARY KEY,
    manufacturer        VARCHAR(80) NOT NULL,
    model_name          VARCHAR(80) NOT NULL,
    luggage_capacity_kg INTEGER     NOT NULL CHECK (luggage_capacity_kg >= 0),

    CONSTRAINT uq_coach_models_name UNIQUE (manufacturer, model_name)
);

CREATE TABLE amenities (
    amenity_code VARCHAR(32) PRIMARY KEY CHECK (amenity_code ~ '^[A-Z0-9_]+$'),
    amenity_name VARCHAR(80) NOT NULL UNIQUE,
    description  TEXT
);

CREATE TABLE coach_model_amenities (
    model_id     BIGINT      NOT NULL REFERENCES coach_models(model_id) ON DELETE CASCADE,
    amenity_code VARCHAR(32) NOT NULL REFERENCES amenities(amenity_code) ON DELETE RESTRICT,

    PRIMARY KEY (model_id, amenity_code)
);

CREATE TABLE safety_certifications (
    cert_code         VARCHAR(32)  PRIMARY KEY CHECK (cert_code ~ '^[A-Z0-9_-]+$'),
    cert_name         VARCHAR(100) NOT NULL UNIQUE,
    issuing_authority VARCHAR(120) NOT NULL
);

CREATE TABLE coach_model_certifications (
    model_id    BIGINT      NOT NULL REFERENCES coach_models(model_id) ON DELETE CASCADE,
    cert_code   VARCHAR(32) NOT NULL REFERENCES safety_certifications(cert_code) ON DELETE RESTRICT,
    valid_from  DATE        NOT NULL,
    valid_until DATE,

    PRIMARY KEY (model_id, cert_code, valid_from),
    CONSTRAINT chk_cert_validity CHECK (valid_until IS NULL OR valid_until > valid_from)
);

CREATE TABLE seats (
    seat_id          BIGSERIAL PRIMARY KEY,
    model_id         BIGINT      NOT NULL REFERENCES coach_models(model_id) ON DELETE CASCADE,
    seat_number      VARCHAR(8)  NOT NULL,
    deck_number      SMALLINT    NOT NULL DEFAULT 1 CHECK (deck_number IN (1, 2)),
    seat_type        VARCHAR(16) NOT NULL CHECK (seat_type IN ('WINDOW', 'AISLE', 'ACCESSIBLE')),
    is_extra_legroom BOOLEAN     NOT NULL DEFAULT FALSE,

    CONSTRAINT uq_seats_model_number UNIQUE (model_id, seat_number)
);

CREATE TABLE coaches (
    coach_id         BIGSERIAL PRIMARY KEY,
    carrier_id       BIGINT      NOT NULL REFERENCES carriers(carrier_id) ON DELETE RESTRICT,
    model_id         BIGINT      NOT NULL REFERENCES coach_models(model_id) ON DELETE RESTRICT,
    license_plate    VARCHAR(20) NOT NULL UNIQUE,
    vin              VARCHAR(17) NOT NULL UNIQUE CHECK (LENGTH(vin) = 17),
    manufacture_year SMALLINT    NOT NULL CHECK (manufacture_year BETWEEN 1995 AND 2100),
    status           VARCHAR(16) NOT NULL DEFAULT 'ACTIVE'
                     CHECK (status IN ('ACTIVE', 'MAINTENANCE', 'RETIRED'))
);

CREATE TABLE drivers (
    driver_id           BIGSERIAL PRIMARY KEY,
    carrier_id          BIGINT       NOT NULL REFERENCES carriers(carrier_id) ON DELETE RESTRICT,
    full_name           VARCHAR(150) NOT NULL,
    license_number      VARCHAR(40)  NOT NULL UNIQUE,
    license_expiry_date DATE         NOT NULL,
    phone               VARCHAR(32)  NOT NULL,
    is_active           BOOLEAN      NOT NULL DEFAULT TRUE
);

CREATE TABLE routes (
    route_id    BIGSERIAL PRIMARY KEY,
    carrier_id  BIGINT       NOT NULL REFERENCES carriers(carrier_id) ON DELETE RESTRICT,
    route_code  VARCHAR(24)  NOT NULL UNIQUE,
    route_name  VARCHAR(180) NOT NULL,
    is_active   BOOLEAN      NOT NULL DEFAULT TRUE
);

CREATE TABLE route_stops (
    route_id                BIGINT       NOT NULL REFERENCES routes(route_id) ON DELETE CASCADE,
    stop_seq                SMALLINT     NOT NULL CHECK (stop_seq >= 1),
    stop_id                 BIGINT       NOT NULL REFERENCES stops(stop_id) ON DELETE RESTRICT,
    distance_from_origin_km NUMERIC(7,2) NOT NULL CHECK (distance_from_origin_km >= 0),
    offset_arrival_min      INTEGER      NOT NULL CHECK (offset_arrival_min >= 0),
    offset_departure_min    INTEGER      NOT NULL CHECK (offset_departure_min >= offset_arrival_min),

    PRIMARY KEY (route_id, stop_seq),
    CONSTRAINT uq_route_stops_no_loop UNIQUE (route_id, stop_id),
    CONSTRAINT chk_origin_zero_metrics CHECK (
        stop_seq > 1 OR (distance_from_origin_km = 0 AND offset_arrival_min = 0 AND offset_departure_min = 0)
    )
);

CREATE TABLE route_tariffs (
    tariff_id      BIGSERIAL PRIMARY KEY,
    route_id       BIGINT      NOT NULL,
    from_stop_seq  SMALLINT    NOT NULL,
    to_stop_seq    SMALLINT    NOT NULL,
    fare_tier      VARCHAR(16) NOT NULL CHECK (fare_tier IN ('STANDARD', 'FLEX')),
    seat_class     VARCHAR(16) NOT NULL CHECK (seat_class IN ('REGULAR', 'EXTRA_LEGROOM')),
    price_cents    INTEGER     NOT NULL CHECK (price_cents > 0),
    currency_code  CHAR(3)     NOT NULL DEFAULT 'RUB' CHECK (currency_code ~ '^[A-Z]{3}$'),
    effective_from TIMESTAMPTZ NOT NULL,
    effective_to   TIMESTAMPTZ,

    CONSTRAINT chk_tariff_direction CHECK (from_stop_seq < to_stop_seq),
    CONSTRAINT chk_tariff_window    CHECK (effective_to IS NULL OR effective_to > effective_from),
    CONSTRAINT fk_tariff_from_stop  FOREIGN KEY (route_id, from_stop_seq)
        REFERENCES route_stops(route_id, stop_seq) ON DELETE RESTRICT,
    CONSTRAINT fk_tariff_to_stop    FOREIGN KEY (route_id, to_stop_seq)
        REFERENCES route_stops(route_id, stop_seq) ON DELETE RESTRICT
);

CREATE TABLE trips (
    trip_id                BIGSERIAL PRIMARY KEY,
    route_id               BIGINT      NOT NULL REFERENCES routes(route_id) ON DELETE RESTRICT,
    coach_id               BIGINT      NOT NULL REFERENCES coaches(coach_id) ON DELETE RESTRICT,
    primary_driver_id      BIGINT      NOT NULL REFERENCES drivers(driver_id) ON DELETE RESTRICT,
    scheduled_departure_at TIMESTAMPTZ NOT NULL,
    scheduled_arrival_at   TIMESTAMPTZ NOT NULL,
    status                 VARCHAR(16) NOT NULL DEFAULT 'SCHEDULED'
                           CHECK (status IN ('SCHEDULED', 'BOARDING', 'DEPARTED', 'COMPLETED', 'CANCELLED')),
    created_at             TIMESTAMPTZ NOT NULL DEFAULT NOW(),

    CONSTRAINT chk_trip_time_order CHECK (scheduled_arrival_at > scheduled_departure_at)
);

CREATE TABLE trip_legs (
    trip_id              BIGINT      NOT NULL REFERENCES trips(trip_id) ON DELETE CASCADE,
    leg_seq              SMALLINT    NOT NULL CHECK (leg_seq >= 1),
    from_stop_id         BIGINT      NOT NULL REFERENCES stops(stop_id) ON DELETE RESTRICT,
    to_stop_id           BIGINT      NOT NULL REFERENCES stops(stop_id) ON DELETE RESTRICT,
    scheduled_leg_dep_at TIMESTAMPTZ NOT NULL,
    scheduled_leg_arr_at TIMESTAMPTZ NOT NULL,
    actual_leg_dep_at    TIMESTAMPTZ,
    actual_leg_arr_at    TIMESTAMPTZ,

    PRIMARY KEY (trip_id, leg_seq),
    CONSTRAINT chk_leg_distinct_stops CHECK (from_stop_id <> to_stop_id),
    CONSTRAINT chk_leg_sched_order    CHECK (scheduled_leg_arr_at > scheduled_leg_dep_at),
    CONSTRAINT chk_leg_actual_order   CHECK (
        actual_leg_arr_at IS NULL OR (actual_leg_dep_at IS NOT NULL AND actual_leg_arr_at >= actual_leg_dep_at)
    )
);

CREATE TABLE passengers (
    passenger_id             BIGSERIAL PRIMARY KEY,
    full_name                VARCHAR(150) NOT NULL,
    email                    VARCHAR(180),
    phone                    VARCHAR(32),
    document_type            VARCHAR(20)  NOT NULL
                             CHECK (document_type IN ('PASSPORT', 'NATIONAL_ID', 'BIRTH_CERT')),
    document_issuing_country CHAR(2)      NOT NULL DEFAULT 'RU'
                             CHECK (document_issuing_country ~ '^[A-Z]{2}$'),
    document_number          VARCHAR(40)  NOT NULL,
    date_of_birth            DATE         NOT NULL CHECK (date_of_birth <= CURRENT_DATE),
    created_at               TIMESTAMPTZ  NOT NULL DEFAULT NOW(),

    CONSTRAINT uq_passengers_document
        UNIQUE (document_type, document_issuing_country, document_number)
);

CREATE UNIQUE INDEX uq_passengers_email_nonnull
    ON passengers (LOWER(email))
    WHERE email IS NOT NULL;

CREATE TABLE bookings (
    booking_id         BIGSERIAL PRIMARY KEY,
    booking_reference  VARCHAR(20)  NOT NULL UNIQUE,
    buyer_passenger_id BIGINT       NOT NULL REFERENCES passengers(passenger_id) ON DELETE RESTRICT,
    contact_email      VARCHAR(180) NOT NULL,
    booking_status     VARCHAR(24)  NOT NULL DEFAULT 'PENDING'
                       CHECK (booking_status IN ('PENDING', 'CONFIRMED', 'PARTIALLY_REFUNDED', 'CANCELLED')),
    currency_code      CHAR(3)      NOT NULL DEFAULT 'RUB' CHECK (currency_code ~ '^[A-Z]{3}$'),
    created_at         TIMESTAMPTZ  NOT NULL DEFAULT NOW(),
    expires_at         TIMESTAMPTZ,

    CONSTRAINT uq_bookings_id_currency UNIQUE (booking_id, currency_code),
    CONSTRAINT chk_booking_expiry CHECK (
        (booking_status = 'PENDING' AND expires_at IS NOT NULL AND expires_at > created_at)
        OR (booking_status <> 'PENDING')
    )
);

CREATE TABLE tickets (
    ticket_id         BIGSERIAL PRIMARY KEY,
    booking_id        BIGINT      NOT NULL,
    trip_id           BIGINT      NOT NULL REFERENCES trips(trip_id) ON DELETE RESTRICT,
    passenger_id      BIGINT      NOT NULL REFERENCES passengers(passenger_id) ON DELETE RESTRICT,
    seat_id           BIGINT      NOT NULL REFERENCES seats(seat_id) ON DELETE RESTRICT,
    tariff_id         BIGINT      NOT NULL REFERENCES route_tariffs(tariff_id) ON DELETE RESTRICT,
    board_leg_seq     SMALLINT    NOT NULL,
    alight_leg_seq    SMALLINT    NOT NULL,
    fare_tier         VARCHAR(16) NOT NULL CHECK (fare_tier IN ('STANDARD', 'FLEX')),
    seat_class        VARCHAR(16) NOT NULL CHECK (seat_class IN ('REGULAR', 'EXTRA_LEGROOM')),
    fare_amount_cents INTEGER     NOT NULL CHECK (fare_amount_cents > 0),
    currency_code     CHAR(3)     NOT NULL DEFAULT 'RUB' CHECK (currency_code ~ '^[A-Z]{3}$'),
    ticket_status     VARCHAR(16) NOT NULL DEFAULT 'RESERVED'
                      CHECK (ticket_status IN ('RESERVED', 'ISSUED', 'BOARDED', 'CANCELLED', 'REFUNDED')),
    issued_at         TIMESTAMPTZ,
    cancelled_at      TIMESTAMPTZ,

    CONSTRAINT chk_ticket_leg_range CHECK (board_leg_seq >= 1 AND alight_leg_seq >= board_leg_seq),
    CONSTRAINT chk_ticket_lifecycle_ts CHECK (
        (ticket_status IN ('ISSUED', 'BOARDED') AND issued_at IS NOT NULL AND cancelled_at IS NULL)
        OR (ticket_status = 'RESERVED' AND issued_at IS NULL AND cancelled_at IS NULL)
        OR (ticket_status IN ('CANCELLED', 'REFUNDED') AND cancelled_at IS NOT NULL)
    ),
    CONSTRAINT fk_tickets_booking_currency
        FOREIGN KEY (booking_id, currency_code) REFERENCES bookings(booking_id, currency_code) ON DELETE RESTRICT,
    CONSTRAINT fk_tickets_board_leg
        FOREIGN KEY (trip_id, board_leg_seq) REFERENCES trip_legs(trip_id, leg_seq) ON DELETE RESTRICT,
    CONSTRAINT fk_tickets_alight_leg
        FOREIGN KEY (trip_id, alight_leg_seq) REFERENCES trip_legs(trip_id, leg_seq) ON DELETE RESTRICT,
    CONSTRAINT uq_tickets_allocation_ref UNIQUE (ticket_id, trip_id, seat_id),
    CONSTRAINT uq_tickets_booking_pair   UNIQUE (ticket_id, booking_id)
);

CREATE TABLE seat_allocations (
    trip_id   BIGINT   NOT NULL,
    leg_seq   SMALLINT NOT NULL,
    seat_id   BIGINT   NOT NULL REFERENCES seats(seat_id) ON DELETE RESTRICT,
    ticket_id BIGINT   NOT NULL,

    PRIMARY KEY (trip_id, leg_seq, seat_id),
    CONSTRAINT uq_seat_alloc_ticket_leg UNIQUE (ticket_id, leg_seq),
    CONSTRAINT fk_seat_alloc_trip_leg
        FOREIGN KEY (trip_id, leg_seq) REFERENCES trip_legs(trip_id, leg_seq) ON DELETE RESTRICT,
    CONSTRAINT fk_seat_alloc_ticket
        FOREIGN KEY (ticket_id, trip_id, seat_id) REFERENCES tickets(ticket_id, trip_id, seat_id) ON DELETE CASCADE
);

CREATE TABLE payments (
    payment_id     BIGSERIAL PRIMARY KEY,
    booking_id     BIGINT       NOT NULL,
    ticket_id      BIGINT,
    payment_type   VARCHAR(16)  NOT NULL CHECK (payment_type IN ('CHARGE', 'REFUND')),
    amount_cents   INTEGER      NOT NULL CHECK (amount_cents > 0),
    currency_code  CHAR(3)      NOT NULL DEFAULT 'RUB' CHECK (currency_code ~ '^[A-Z]{3}$'),
    payment_method VARCHAR(20)  NOT NULL CHECK (payment_method IN ('CARD', 'SBP', 'APPLE_PAY', 'CASH_DESK')),
    provider_tx_id VARCHAR(100) NOT NULL UNIQUE,
    payment_status VARCHAR(16)  NOT NULL CHECK (payment_status IN ('INITIATED', 'SUCCEEDED', 'FAILED')),
    created_at     TIMESTAMPTZ  NOT NULL DEFAULT NOW(),
    processed_at   TIMESTAMPTZ,

    CONSTRAINT chk_payment_processed_ts CHECK (
        (payment_status = 'INITIATED' AND processed_at IS NULL)
        OR (payment_status IN ('SUCCEEDED', 'FAILED') AND processed_at IS NOT NULL AND processed_at >= created_at)
    ),
    CONSTRAINT fk_payments_booking_currency
        FOREIGN KEY (booking_id, currency_code) REFERENCES bookings(booking_id, currency_code) ON DELETE RESTRICT,
    CONSTRAINT fk_payments_ticket_in_booking
        FOREIGN KEY (ticket_id, booking_id) REFERENCES tickets(ticket_id, booking_id) ON DELETE RESTRICT
);

CREATE OR REPLACE FUNCTION fn_validate_route_stop_monotonicity()
RETURNS TRIGGER LANGUAGE plpgsql AS $$
DECLARE
    v_prev RECORD;
    v_next RECORD;
BEGIN
    SELECT distance_from_origin_km, offset_departure_min
    INTO v_prev
    FROM route_stops
    WHERE route_id = NEW.route_id AND stop_seq < NEW.stop_seq
    ORDER BY stop_seq DESC LIMIT 1;

    IF FOUND THEN
        IF NEW.distance_from_origin_km <= v_prev.distance_from_origin_km THEN
            RAISE EXCEPTION 'route_stops monotonicity violation: distance (% km) must exceed previous stop (% km)',
                NEW.distance_from_origin_km, v_prev.distance_from_origin_km;
        END IF;

        IF NEW.offset_arrival_min <= v_prev.offset_departure_min THEN
            RAISE EXCEPTION 'route_stops monotonicity violation: arrival offset (% min) must exceed previous departure (% min)',
                NEW.offset_arrival_min, v_prev.offset_departure_min;
        END IF;
    END IF;

    SELECT distance_from_origin_km, offset_arrival_min
    INTO v_next
    FROM route_stops
    WHERE route_id = NEW.route_id AND stop_seq > NEW.stop_seq
    ORDER BY stop_seq ASC LIMIT 1;

    IF FOUND THEN
        IF NEW.distance_from_origin_km >= v_next.distance_from_origin_km THEN
            RAISE EXCEPTION 'route_stops monotonicity violation: distance (% km) must be less than next stop (% km)',
                NEW.distance_from_origin_km, v_next.distance_from_origin_km;
        END IF;

        IF NEW.offset_departure_min >= v_next.offset_arrival_min THEN
            RAISE EXCEPTION 'route_stops monotonicity violation: departure offset (% min) must precede next arrival (% min)',
                NEW.offset_departure_min, v_next.offset_arrival_min;
        END IF;
    END IF;

    RETURN NEW;
END;
$$;

CREATE TRIGGER trg_validate_route_stop_monotonicity
BEFORE INSERT OR UPDATE ON route_stops
FOR EACH ROW EXECUTE FUNCTION fn_validate_route_stop_monotonicity();

CREATE OR REPLACE FUNCTION fn_validate_tariff_no_overlap()
RETURNS TRIGGER LANGUAGE plpgsql AS $$
BEGIN
    IF EXISTS (
        SELECT 1
        FROM route_tariffs rt
        WHERE rt.route_id      = NEW.route_id
          AND rt.from_stop_seq = NEW.from_stop_seq
          AND rt.to_stop_seq   = NEW.to_stop_seq
          AND rt.fare_tier     = NEW.fare_tier
          AND rt.seat_class    = NEW.seat_class
          AND rt.currency_code = NEW.currency_code
          AND rt.tariff_id     <> COALESCE(NEW.tariff_id, -1)
          AND tstzrange(rt.effective_from, COALESCE(rt.effective_to, 'infinity'::timestamptz), '[)')
              && tstzrange(NEW.effective_from, COALESCE(NEW.effective_to, 'infinity'::timestamptz), '[)')
    ) THEN
        RAISE EXCEPTION 'Overlapping tariff window for route %, stops %->%, tier %, class %',
            NEW.route_id, NEW.from_stop_seq, NEW.to_stop_seq, NEW.fare_tier, NEW.seat_class;
    END IF;

    RETURN NEW;
END;
$$;

CREATE TRIGGER trg_validate_tariff_no_overlap
BEFORE INSERT OR UPDATE ON route_tariffs
FOR EACH ROW EXECUTE FUNCTION fn_validate_tariff_no_overlap();

CREATE OR REPLACE FUNCTION fn_validate_trip_scheduling()
RETURNS TRIGGER LANGUAGE plpgsql AS $$
DECLARE
    v_route_carrier  BIGINT;
    v_route_active   BOOLEAN;
    v_coach_carrier  BIGINT;
    v_coach_model    BIGINT;
    v_coach_status   VARCHAR(16);
    v_old_model      BIGINT;
    v_driver_carrier BIGINT;
    v_driver_active  BOOLEAN;
    v_driver_expiry  DATE;
BEGIN
    SELECT carrier_id, is_active INTO v_route_carrier, v_route_active
    FROM routes WHERE route_id = NEW.route_id;

    SELECT carrier_id, model_id, status INTO v_coach_carrier, v_coach_model, v_coach_status
    FROM coaches WHERE coach_id = NEW.coach_id FOR UPDATE;

    SELECT carrier_id, is_active, license_expiry_date
    INTO v_driver_carrier, v_driver_active, v_driver_expiry
    FROM drivers WHERE driver_id = NEW.primary_driver_id FOR UPDATE;

    IF v_route_carrier <> v_coach_carrier OR v_route_carrier <> v_driver_carrier THEN
        RAISE EXCEPTION 'Carrier boundary violation: route (%), coach (%), and driver (%) must belong to the same carrier',
            v_route_carrier, v_coach_carrier, v_driver_carrier;
    END IF;

    IF NEW.status IN ('SCHEDULED', 'BOARDING', 'DEPARTED') THEN
        IF NOT v_route_active THEN
            RAISE EXCEPTION 'Cannot schedule trip on inactive route %', NEW.route_id;
        END IF;

        IF v_coach_status <> 'ACTIVE' THEN
            RAISE EXCEPTION 'Coach % is in status % and cannot be assigned to an active trip', NEW.coach_id, v_coach_status;
        END IF;

        IF NOT v_driver_active OR v_driver_expiry < NEW.scheduled_arrival_at::DATE THEN
            RAISE EXCEPTION 'Driver % is inactive or license expires (%) before trip arrival',
                NEW.primary_driver_id, v_driver_expiry;
        END IF;

        IF EXISTS (
            SELECT 1 FROM trips t
            WHERE t.coach_id = NEW.coach_id
              AND t.trip_id <> COALESCE(NEW.trip_id, -1)
              AND t.status <> 'CANCELLED'
              AND tstzrange(t.scheduled_departure_at, t.scheduled_arrival_at, '[)')
                  && tstzrange(NEW.scheduled_departure_at, NEW.scheduled_arrival_at, '[)')
        ) THEN
            RAISE EXCEPTION 'Coach temporal overlap: coach % is already scheduled during [%, %)',
                NEW.coach_id, NEW.scheduled_departure_at, NEW.scheduled_arrival_at;
        END IF;

        IF EXISTS (
            SELECT 1 FROM trips t
            WHERE t.primary_driver_id = NEW.primary_driver_id
              AND t.trip_id <> COALESCE(NEW.trip_id, -1)
              AND t.status <> 'CANCELLED'
              AND tstzrange(t.scheduled_departure_at, t.scheduled_arrival_at, '[)')
                  && tstzrange(NEW.scheduled_departure_at, NEW.scheduled_arrival_at, '[)')
        ) THEN
            RAISE EXCEPTION 'Driver temporal overlap: driver % is already scheduled during [%, %)',
                NEW.primary_driver_id, NEW.scheduled_departure_at, NEW.scheduled_arrival_at;
        END IF;
    END IF;

    IF TG_OP = 'UPDATE' AND OLD.coach_id <> NEW.coach_id THEN
        SELECT model_id INTO v_old_model FROM coaches WHERE coach_id = OLD.coach_id;

        IF v_old_model <> v_coach_model AND EXISTS (
            SELECT 1 FROM tickets
            WHERE trip_id = NEW.trip_id
              AND ticket_status IN ('RESERVED', 'ISSUED', 'BOARDED')
        ) THEN
            RAISE EXCEPTION 'Cannot swap coach % (model %) to coach % (model %) while active tickets exist on trip %',
                OLD.coach_id, v_old_model, NEW.coach_id, v_coach_model, NEW.trip_id;
        END IF;
    END IF;

    RETURN NEW;
END;
$$;

CREATE TRIGGER trg_validate_trip_scheduling
BEFORE INSERT OR UPDATE ON trips
FOR EACH ROW EXECUTE FUNCTION fn_validate_trip_scheduling();

CREATE OR REPLACE FUNCTION fn_validate_trip_leg_stops()
RETURNS TRIGGER LANGUAGE plpgsql AS $$
DECLARE
    v_route_id  BIGINT;
    v_from_stop BIGINT;
    v_to_stop   BIGINT;
BEGIN
    SELECT route_id INTO v_route_id
    FROM trips WHERE trip_id = NEW.trip_id;

    SELECT stop_id INTO v_from_stop
    FROM route_stops WHERE route_id = v_route_id AND stop_seq = NEW.leg_seq;

    SELECT stop_id INTO v_to_stop
    FROM route_stops WHERE route_id = v_route_id AND stop_seq = NEW.leg_seq + 1;

    IF v_from_stop IS NULL OR v_to_stop IS NULL THEN
        RAISE EXCEPTION 'Trip % (route %) has no leg %', NEW.trip_id, v_route_id, NEW.leg_seq;
    END IF;

    IF NEW.from_stop_id <> v_from_stop OR NEW.to_stop_id <> v_to_stop THEN
        RAISE EXCEPTION 'Leg % of trip % must go from stop % to stop %, as on route %',
            NEW.leg_seq, NEW.trip_id, v_from_stop, v_to_stop, v_route_id;
    END IF;

    RETURN NEW;
END;
$$;

CREATE TRIGGER trg_validate_trip_leg_stops
BEFORE INSERT OR UPDATE OF trip_id, leg_seq, from_stop_id, to_stop_id ON trip_legs
FOR EACH ROW EXECUTE FUNCTION fn_validate_trip_leg_stops();

CREATE OR REPLACE FUNCTION fn_validate_ticket_integrity()
RETURNS TRIGGER LANGUAGE plpgsql AS $$
DECLARE
    v_trip_route_id BIGINT;
    v_trip_model_id BIGINT;
    v_seat_model_id BIGINT;
    v_extra_legroom BOOLEAN;
    v_tariff        RECORD;
BEGIN
    SELECT t.route_id, c.model_id
    INTO v_trip_route_id, v_trip_model_id
    FROM trips t
    JOIN coaches c ON c.coach_id = t.coach_id
    WHERE t.trip_id = NEW.trip_id;

    SELECT model_id, is_extra_legroom
    INTO v_seat_model_id, v_extra_legroom
    FROM seats WHERE seat_id = NEW.seat_id;

    IF v_seat_model_id <> v_trip_model_id THEN
        RAISE EXCEPTION 'Seat/model mismatch: seat % belongs to model %, but trip % uses coach model %',
            NEW.seat_id, v_seat_model_id, NEW.trip_id, v_trip_model_id;
    END IF;

    IF (NEW.seat_class = 'EXTRA_LEGROOM') <> v_extra_legroom THEN
        RAISE EXCEPTION 'Seat class mismatch: ticket seat_class % disagrees with seat % is_extra_legroom=%',
            NEW.seat_class, NEW.seat_id, v_extra_legroom;
    END IF;

    SELECT route_id, from_stop_seq, to_stop_seq, fare_tier, seat_class, currency_code
    INTO v_tariff
    FROM route_tariffs WHERE tariff_id = NEW.tariff_id;

    IF v_tariff.route_id <> v_trip_route_id
       OR v_tariff.from_stop_seq <> NEW.board_leg_seq
       OR v_tariff.to_stop_seq <> (NEW.alight_leg_seq + 1)
       OR v_tariff.fare_tier <> NEW.fare_tier
       OR v_tariff.seat_class <> NEW.seat_class
       OR v_tariff.currency_code <> NEW.currency_code THEN
        RAISE EXCEPTION 'Tariff % does not match trip % route/segment/tier/class/currency',
            NEW.tariff_id, NEW.trip_id;
    END IF;

    RETURN NEW;
END;
$$;

CREATE TRIGGER trg_validate_ticket_integrity
BEFORE INSERT OR UPDATE ON tickets
FOR EACH ROW EXECUTE FUNCTION fn_validate_ticket_integrity();

CREATE OR REPLACE FUNCTION fn_release_seats_on_ticket_cancel()
RETURNS TRIGGER LANGUAGE plpgsql AS $$
BEGIN
    IF NEW.ticket_status IN ('CANCELLED', 'REFUNDED')
       AND OLD.ticket_status NOT IN ('CANCELLED', 'REFUNDED') THEN
        DELETE FROM seat_allocations WHERE ticket_id = NEW.ticket_id;
    END IF;

    RETURN NEW;
END;
$$;

CREATE TRIGGER trg_release_seats_on_ticket_cancel
AFTER UPDATE OF ticket_status ON tickets
FOR EACH ROW EXECUTE FUNCTION fn_release_seats_on_ticket_cancel();

CREATE OR REPLACE FUNCTION fn_validate_seat_allocation()
RETURNS TRIGGER LANGUAGE plpgsql AS $$
DECLARE
    v_tk RECORD;
BEGIN
    SELECT board_leg_seq, alight_leg_seq, ticket_status
    INTO v_tk
    FROM tickets WHERE ticket_id = NEW.ticket_id;

    IF v_tk.ticket_status NOT IN ('RESERVED', 'ISSUED', 'BOARDED') THEN
        RAISE EXCEPTION 'Cannot allocate seat for non-active ticket % (status=%)',
            NEW.ticket_id, v_tk.ticket_status;
    END IF;

    IF NEW.leg_seq < v_tk.board_leg_seq OR NEW.leg_seq > v_tk.alight_leg_seq THEN
        RAISE EXCEPTION 'Allocated leg_seq % is outside ticket % range [%, %]',
            NEW.leg_seq, NEW.ticket_id, v_tk.board_leg_seq, v_tk.alight_leg_seq;
    END IF;

    RETURN NEW;
END;
$$;

CREATE TRIGGER trg_validate_seat_allocation
BEFORE INSERT OR UPDATE ON seat_allocations
FOR EACH ROW EXECUTE FUNCTION fn_validate_seat_allocation();

CREATE OR REPLACE FUNCTION fn_validate_refund_cap()
RETURNS TRIGGER LANGUAGE plpgsql AS $$
DECLARE
    v_charged  BIGINT;
    v_refunded BIGINT;
BEGIN
    IF NEW.payment_type = 'REFUND' AND NEW.payment_status = 'SUCCEEDED' THEN
        PERFORM 1 FROM bookings WHERE booking_id = NEW.booking_id FOR UPDATE;

        SELECT COALESCE(SUM(amount_cents), 0) INTO v_charged
        FROM payments
        WHERE booking_id = NEW.booking_id
          AND payment_type = 'CHARGE'
          AND payment_status = 'SUCCEEDED';

        SELECT COALESCE(SUM(amount_cents), 0) INTO v_refunded
        FROM payments
        WHERE booking_id = NEW.booking_id
          AND payment_type = 'REFUND'
          AND payment_status = 'SUCCEEDED'
          AND payment_id <> COALESCE(NEW.payment_id, -1);

        IF (v_refunded + NEW.amount_cents) > v_charged THEN
            RAISE EXCEPTION 'Over-refund blocked on booking %: refunds (% + %) exceed total charged (%)',
                NEW.booking_id, v_refunded, NEW.amount_cents, v_charged;
        END IF;
    END IF;

    RETURN NEW;
END;
$$;

CREATE TRIGGER trg_validate_refund_cap
BEFORE INSERT OR UPDATE ON payments
FOR EACH ROW EXECUTE FUNCTION fn_validate_refund_cap();

CREATE OR REPLACE FUNCTION fn_protect_payment_ledger()
RETURNS TRIGGER LANGUAGE plpgsql AS $$
BEGIN
    IF TG_OP = 'DELETE' THEN
        RAISE EXCEPTION 'Payment % cannot be deleted: payments are append-only', OLD.payment_id;
    END IF;

    IF OLD.payment_status <> 'INITIATED' THEN
        RAISE EXCEPTION 'Payment % is already % and cannot be changed', OLD.payment_id, OLD.payment_status;
    END IF;

    IF ROW(NEW.payment_id, NEW.booking_id, NEW.ticket_id, NEW.payment_type, NEW.amount_cents,
           NEW.currency_code, NEW.payment_method, NEW.provider_tx_id, NEW.created_at)
       IS DISTINCT FROM
       ROW(OLD.payment_id, OLD.booking_id, OLD.ticket_id, OLD.payment_type, OLD.amount_cents,
           OLD.currency_code, OLD.payment_method, OLD.provider_tx_id, OLD.created_at) THEN
        RAISE EXCEPTION 'Only the status of payment % can be changed', OLD.payment_id;
    END IF;

    RETURN NEW;
END;
$$;

CREATE TRIGGER trg_protect_payment_ledger
BEFORE UPDATE OR DELETE ON payments
FOR EACH ROW EXECUTE FUNCTION fn_protect_payment_ledger();

CREATE INDEX idx_stops_city            ON stops (city_id) WHERE is_active = TRUE;
CREATE INDEX idx_route_stops_stop      ON route_stops (stop_id, route_id, stop_seq);
CREATE INDEX idx_tariffs_lookup        ON route_tariffs (route_id, from_stop_seq, to_stop_seq, fare_tier, seat_class, effective_from);

CREATE INDEX idx_trips_route_dep       ON trips (route_id, scheduled_departure_at)
    INCLUDE (status, coach_id) WHERE status IN ('SCHEDULED', 'BOARDING');
CREATE INDEX idx_trips_coach_time      ON trips (coach_id, scheduled_departure_at) WHERE status <> 'CANCELLED';
CREATE INDEX idx_trips_driver_time     ON trips (primary_driver_id, scheduled_departure_at) WHERE status <> 'CANCELLED';

CREATE INDEX idx_bookings_pending_exp  ON bookings (expires_at) WHERE booking_status = 'PENDING';
CREATE INDEX idx_bookings_buyer        ON bookings (buyer_passenger_id, created_at DESC);

CREATE INDEX idx_tickets_booking       ON tickets (booking_id);
CREATE INDEX idx_tickets_trip_status   ON tickets (trip_id, ticket_status)
    INCLUDE (seat_id, board_leg_seq, alight_leg_seq);
CREATE INDEX idx_tickets_passenger     ON tickets (passenger_id);

CREATE INDEX idx_payments_booking      ON payments (booking_id, payment_type, payment_status);

CREATE OR REPLACE VIEW v_coach_model_capacity AS
SELECT
    cm.model_id,
    cm.manufacturer,
    cm.model_name,
    COUNT(s.seat_id)::INTEGER                                            AS seat_capacity,
    COUNT(s.seat_id) FILTER (WHERE s.is_extra_legroom)::INTEGER          AS extra_legroom_seats,
    COUNT(s.seat_id) FILTER (WHERE s.seat_type = 'ACCESSIBLE')::INTEGER  AS accessible_seats

FROM coach_models cm
LEFT JOIN seats s ON s.model_id = cm.model_id

GROUP BY cm.model_id, cm.manufacturer, cm.model_name;

CREATE OR REPLACE VIEW v_booking_financial_summary AS
SELECT
    b.booking_id,
    b.booking_reference,
    b.booking_status,
    b.currency_code,
    COALESCE(tk.active_ticket_count, 0)         AS active_ticket_count,
    COALESCE(tk.total_ticket_amount_cents, 0)   AS total_ticket_amount_cents,
    COALESCE(pm.total_charged_cents, 0)         AS total_charged_cents,
    COALESCE(pm.total_refunded_cents, 0)        AS total_refunded_cents,
    COALESCE(pm.total_charged_cents, 0)
        - COALESCE(pm.total_refunded_cents, 0)  AS net_paid_cents

FROM bookings b

LEFT JOIN (
    SELECT
        booking_id,
        COUNT(*) FILTER (WHERE ticket_status IN ('RESERVED', 'ISSUED', 'BOARDED')) AS active_ticket_count,
        SUM(fare_amount_cents)                                                     AS total_ticket_amount_cents
    FROM tickets
    GROUP BY booking_id
) tk ON tk.booking_id = b.booking_id

LEFT JOIN (
    SELECT
        booking_id,
        SUM(amount_cents) FILTER (WHERE payment_type = 'CHARGE' AND payment_status = 'SUCCEEDED') AS total_charged_cents,
        SUM(amount_cents) FILTER (WHERE payment_type = 'REFUND' AND payment_status = 'SUCCEEDED') AS total_refunded_cents
    FROM payments
    GROUP BY booking_id
) pm ON pm.booking_id = b.booking_id;
