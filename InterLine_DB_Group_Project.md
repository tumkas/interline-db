# InterLine: a database for intercity coach tickets

Group project on relational database design and SQL

- Course: DSBA Databases 26/27, HSE University, Faculty of Computer Science
- Team: Georgy Kuznetsov (Кузнецов Георгий), Daniil Kurbatov (Курбатов Даниил), Dmitry Gusev (Гусев Дмитрий)
- DBMS: PostgreSQL 16 or newer. The scripts were run on PostgreSQL 17.9 and on PGlite.
- Date: November 27, 2026
- Repository: <https://github.com/tumkas/interline-db> (this report, the scripts in `sql/`, the diagrams in `figures/`)

## Contents

1. [Explanatory Note](#1-explanatory-note)
   - [1.1. Domain Description](#11-domain-description)
   - [1.2. Functional Requirements](#12-functional-requirements)
   - [1.3. Non-Functional Requirements](#13-non-functional-requirements)
   - [1.4. Preliminary Database Schema](#14-preliminary-database-schema)
   - [1.5. Textual Data Constraints](#15-textual-data-constraints)
   - [1.6. Formalization of Constraints](#16-formalization-of-constraints)
   - [1.7. Normalization](#17-normalization)
   - [1.8. Analysis of an Under-Normalized Schema](#18-analysis-of-an-under-normalized-schema)
   - [1.9. SQL DDL](#19-sql-ddl)
   - [1.10. SQL DML](#110-sql-dml)
   - [1.11. Transactions](#111-transactions)
   - [1.12. User Interface](#112-user-interface)
2. [AI Usage Appendix](#2-ai-usage-appendix)
   - [2.1. Representative Fragments of Work with the Primary AI Model](#21-representative-fragments-of-work-with-the-primary-ai-model)
   - [2.2. Independent Verification by a Second Model](#22-independent-verification-by-a-second-model)
   - [2.3. Team Comment on AI Usage](#23-team-comment-on-ai-usage)
3. [Controversial Design Decisions](#3-controversial-design-decisions)

## 1. Explanatory Note

### 1.1. Domain Description

InterLine is a database for a service that sells tickets for intercity coaches of several carriers. It stores routes and timetables, coaches and drivers, fares, bookings, tickets and payments.

The main difference from a flight booking system is that a coach route has intermediate stops, for example Moscow → Tver → Veliky Novgorod → Saint Petersburg. A seat does not have to be sold for the whole route. One passenger can take it from Moscow to Tver, and another passenger can take the same seat from Tver to Saint Petersburg. The database has to allow this and, at the same time, make it impossible to sell a seat twice on the same part of the route.

Who uses the system:

- Passengers, through a website or a mobile app. They search for trips between two cities, look at what the coach offers (Wi-Fi, restroom, sockets, wheelchair lift), choose a free seat for their part of the route, buy tickets for themselves and for other people (including children, who have no email) and return individual tickets.
- Dispatchers of a carrier. They keep the lists of coach models, seat layouts, coaches and drivers, set up routes and trips, enter the actual departure and arrival time of every leg, and replace a broken coach with another coach of the same model.
- Pricing managers. They set fares for route segments. A fare depends on the fare tier and the seat class and is valid for a period of time; two fares for the same segment must not be valid at the same moment.
- Analysts. They compare payments and refunds by carrier and route, look at how full each leg is and track delays.

Key scenarios:

1. Search and seat choice. A passenger looks for trips from Moscow to Saint Petersburg on December 1, compares carriers and coaches, picks a trip and sees which seats are free on all legs between the boarding stop and the destination.
2. Two purchases at the same time. Two users try to buy the same seat on overlapping legs. The first purchase is committed. The second one is rejected as a whole, and no partial rows are left.
3. Family booking with a partial refund. A parent buys tickets for themselves and for a child (the child is registered by birth certificate and has no email) and later returns only the child's ticket. The seat becomes free on that leg at once, and the refund is recorded for that ticket.
4. Coach replacement. A coach fails the inspection before departure. The dispatcher assigns a spare coach of the same model to the trip in one transaction. The seat numbers stay valid, so the tickets do not have to be reissued.

### 1.2. Functional Requirements

| ID | Type | Requirement | User | SQL |
|---|---|---|---|---|
| FR-01 | Create | Register a passenger. The identity document `(document_type, document_issuing_country, document_number)` must be unique. Email is optional, so that children can be registered. | Passenger, ticket agent | Q1 |
| FR-02 | Read | Find trips between two cities on a given date and show the carrier, the coach model, its amenities and the lowest fare valid at the moment. | Passenger | Q2 |
| FR-03 | Read | Show the seats that are free on a trip for the requested legs `[board_leg_seq, alight_leg_seq]`. A seat that is taken only on other legs is free. Expired holds are ignored. | Passenger | Q3 |
| FR-04 | Create | Make a booking in one transaction: release expired holds on the trip, create the booking, issue tickets with the price fixed at that moment, reserve the seat on every leg and record the payment. | Passenger, payment service | TX-1 |
| FR-05 | Update | Change the validity period of a fare (`effective_from`, `effective_to`) so that fares of the same segment, tier and class do not overlap. | Pricing manager | Q5 |
| FR-06 | Update | Record the actual departure and arrival time of every leg. | Dispatcher, GPS service | Q4 |
| FR-07 | Delete | Remove unpaid `PENDING` bookings whose hold time has passed: delete their reserved tickets, which frees the seats, and then the bookings themselves if no payments refer to them. | Background job | Q6 |
| FR-08 | Analytics | Compute the load factor of every leg of a route and rank the legs starting from the busiest one. | Operations analyst | Q7 |
| FR-09 | Analytics | Show the arrival delay on every leg, its change compared with the previous leg, and whether the leg is within the 10-minute limit. | Dispatch manager | Q8 |
| FR-10 | Analytics | Show ticket sales, refunds, the refund rate and the share of net revenue by carrier and route. | Finance analyst | Q9 |
| FR-11 | Analytics | Find seats sold to several passengers on different legs of one trip and compare their revenue with one Standard fare for the full route. | Revenue manager | Q10 |
| FR-12 | Update | Return one ticket of a booking (the seat is released and the refund is recorded) and replace a coach with another coach of the same model. Each operation is one transaction. | Passenger, dispatcher | TX-2, TX-3 |

### 1.3. Non-Functional Requirements

| Area | Requirement and how the schema meets it |
|---|---|
| Performance | Trip search (Q2) and the seat map (Q3) are the most frequent queries and must stay fast when the ticket history grows. Our target is under 50 ms for 95% of requests with about a million tickets; we did not measure it on such a volume. These queries are supported by 12 indexes, some of them partial (`WHERE`) or covering (`INCLUDE`), for example `idx_route_stops_stop`, `idx_trips_route_dep`, `idx_tickets_trip_status` and `idx_bookings_pending_exp`. |
| Multi-user access | Simultaneous purchases must not sell one seat twice on overlapping legs, and a coach or a driver must not be on two trips at the same time. The first rule is guaranteed by `PRIMARY KEY (trip_id, leg_seq, seat_id)` in `seat_allocations`. TX-1 also takes `SELECT ... FOR SHARE` on the trip, and the scheduling and refund triggers lock the rows they check with `FOR UPDATE`, always in the same order. |
| Money | All amounts are integers in minor units (`*_cents`), so there are no rounding errors. A ticket keeps the price at which it was sold. The booking total is not stored but computed in the view `v_booking_financial_summary`. Composite foreign keys `(booking_id, currency_code)` do not allow tickets or payments in a currency other than the booking currency. `payments` is a ledger: a refund is a new row. A trigger forbids deleting payments and changing anything except the status of a payment that is still `INITIATED`. |
| Data volume | Reference tables (`cities`, `stops`, `coach_models`, `amenities`) change rarely and are mostly read. `tickets`, `seat_allocations` and `payments` get most of the writes. Seat occupancy is kept in a separate table `seat_allocations` with four short columns and without cancelled tickets, so the seat map query does not read the ticket history. |
| Protection of history | Foreign keys with `ON DELETE RESTRICT` do not allow deleting a carrier, route, trip or tariff that other rows refer to, a booking that has tickets or payments, or a ticket that has payments. For example, a trip leg cannot be deleted while a ticket refers to it. |
| Maintainability | Rules that involve several tables are implemented as nine triggers, one rule per trigger. Only standard PostgreSQL features are used, with no extensions. The normal form of every table is described in section 1.7. |

### 1.4. Preliminary Database Schema

Our first draft was made directly from the domain description and had six tables.

![Figure 1. Preliminary schema](figures/fig1_preliminary_er.png)

*Figure 1. Preliminary schema. The diagram source is `figures/fig1_preliminary_er.mmd`.*

Problems of the draft:

1. It is not in 1NF. `stop_list_csv`, `segment_prices_json` and `leg_actual_times_csv` keep lists inside one column. Such values cannot be referenced by foreign keys, indexed or aggregated in SQL.
2. Partial dependencies (2NF). The key of `Coach_Model_Spec_Raw` is `(model_id, amenity_code, cert_code)`, but `manufacturer`, `model_name`, `seat_capacity` and `luggage_capacity_kg` depend on `model_id` only.
3. Transitive dependencies (3NF): `stop_id → (city_name, region_name) → timezone_name`, `route_id → carrier_name → carrier_phone`, `trip_id → driver_license → driver_name` and `trip_id → coach_plate → model_id`.
4. A multivalued dependency (4NF). Even without the model attributes, `(model_id, amenity_code, cert_code)` mixes two independent facts about a model, its amenities and its certificates (`model_id ↠ amenity_code` and `model_id ↠ cert_code`), so every amenity is repeated for every certificate.
5. Missing parts. A booking and a ticket are one table, there is no table for seat occupancy by leg, the booking total is stored next to the ticket prices, and a refund cannot be linked to a ticket.

### 1.5. Textual Data Constraints

1. Cities and stops
   - A city has one region, one country code and one time zone.
   - A stop belongs to exactly one city. A city has zero or more stops.
   - Stop names are unique within a city.
2. Routes
   - A route belongs to exactly one carrier. A carrier has zero or more routes.
   - A route has exactly one first stop (`stop_seq = 1`, with distance and time offsets equal to 0), exactly one last stop (`stop_seq = K`, K ≥ 2) and zero or more intermediate stops.
   - A stop can be the first, an intermediate or the last stop of zero or more routes, but it appears on a route at most once (no loops).
   - Along a route the distance from the origin and the time offsets strictly increase, and at every stop `offset_departure_min ≥ offset_arrival_min`.
3. Coaches and drivers
   - A coach model has zero or more amenities and zero or more safety certificates. The two sets do not depend on each other.
   - A coach belongs to exactly one carrier and has exactly one model. The VIN (17 characters) and the license plate are unique.
   - Seats are described per coach model, not per coach (`UNIQUE (model_id, seat_number)`), so all coaches of one model have the same seats.
   - A driver works for exactly one carrier. The license number is unique.
4. Tariffs
   - A tariff is the price of travelling from one stop of a route to a later stop (`from_stop_seq < to_stop_seq`) for one fare tier (`STANDARD` or `FLEX`) and one seat class (`REGULAR` or `EXTRA_LEGROOM`). The price is positive and stored in minor units.
   - A tariff is valid during `[effective_from, effective_to)`. Two tariffs with the same route, stops, tier, class and currency cannot have overlapping periods.
5. Trips
   - A trip runs on exactly one route with exactly one coach and one driver.
   - The route, the coach and the driver of a trip belong to the same carrier.
   - While a trip is scheduled, boarding or on the road, its route must be active, its coach must have the status `ACTIVE`, and its driver must be active with a license valid until the arrival date.
   - A coach or a driver cannot be assigned to two non-cancelled trips whose intervals `[scheduled_departure_at, scheduled_arrival_at)` overlap.
   - A trip on a route with K stops consists of K - 1 legs (`trip_legs`, `leg_seq = 1..K-1`). Leg k goes from stop k to stop k + 1 of the route, and its scheduled arrival is later than its scheduled departure.
6. Passengers, bookings and tickets
   - A passenger is identified by `(document_type, document_issuing_country, document_number)`. Email is optional. If it is given, it is unique regardless of letter case.
   - A booking has exactly one buyer and one currency. A confirmed booking has one or more tickets, all of them in the booking currency.
   - An unpaid booking has the status `PENDING` and holds its seats with `RESERVED` tickets until `expires_at`. After this time the hold does not count: the seats are shown as free, and the reserved tickets are deleted by the next purchase on the same trip or by the background job.
   - A ticket gives one passenger one seat on one trip for consecutive legs from `board_leg_seq` to `alight_leg_seq` (`1 ≤ board_leg_seq ≤ alight_leg_seq`).
   - The seat of a ticket must belong to the model of the trip's coach. The seat class of the ticket must match the seat (`seats.is_extra_legroom`). The tariff must be for the same route, the same stops (`from_stop_seq = board_leg_seq`, `to_stop_seq = alight_leg_seq + 1`), tier, class and currency.
   - For every `(trip_id, leg_seq, seat_id)` there is at most one active ticket (`RESERVED`, `ISSUED` or `BOARDED`). When a ticket is cancelled or refunded, its seat becomes free at once.
7. Payments
   - A payment is a `CHARGE` or a `REFUND` for one booking, in the booking currency. `provider_tx_id` is unique, so the same transaction of the payment provider cannot be recorded twice.
   - A refund for a ticket must refer to a ticket of the same booking.
   - The sum of successful refunds of a booking cannot be greater than the sum of its successful charges.
   - Payments are never deleted. A payment can be changed only while it is `INITIATED`, and only its status and processing time can change.

### 1.6. Formalization of Constraints

#### A. Functional dependencies

Geography and stops:

- `city_id → city_name, region_name, country_code, timezone_name`
- `(city_name, region_name, country_code) → city_id` (candidate key)
- `stop_id → city_id, stop_name, address, latitude, longitude, is_active`
- `(city_id, stop_name) → stop_id` (candidate key)

Carriers, coach models, coaches and drivers:

- `carrier_id → legal_name, tax_id, support_phone, is_active`; `tax_id → carrier_id`
- `model_id → manufacturer, model_name, luggage_capacity_kg`; `(manufacturer, model_name) → model_id`
- `amenity_code → amenity_name, description`; `amenity_name → amenity_code`
- `cert_code → cert_name, issuing_authority`; `cert_name → cert_code`
- `(model_id, cert_code, valid_from) → valid_until`
- `seat_id → model_id, seat_number, deck_number, seat_type, is_extra_legroom`; `(model_id, seat_number) → seat_id`
- `coach_id → carrier_id, model_id, license_plate, vin, manufacture_year, status`; `license_plate → coach_id`; `vin → coach_id`
- `driver_id → carrier_id, full_name, license_number, license_expiry_date, phone, is_active`; `license_number → driver_id`

Routes, tariffs and trips:

- `route_id → carrier_id, route_code, route_name, is_active`; `route_code → route_id`
- `(route_id, stop_seq) → stop_id, distance_from_origin_km, offset_arrival_min, offset_departure_min`
- `(route_id, stop_id) → stop_seq` (candidate key, a stop appears on a route once)
- `tariff_id → route_id, from_stop_seq, to_stop_seq, fare_tier, seat_class, price_cents, currency_code, effective_from, effective_to`
- `(route_id, from_stop_seq, to_stop_seq, fare_tier, seat_class, currency_code, effective_from) → tariff_id` (follows from the rule that validity periods do not overlap)
- `trip_id → route_id, coach_id, primary_driver_id, scheduled_departure_at, scheduled_arrival_at, status, created_at`
- `(trip_id, leg_seq) → from_stop_id, to_stop_id, scheduled_leg_dep_at, scheduled_leg_arr_at, actual_leg_dep_at, actual_leg_arr_at`

Passengers, bookings, tickets, seat allocations and payments:

- `passenger_id → full_name, email, phone, document_type, document_issuing_country, document_number, date_of_birth, created_at`
- `(document_type, document_issuing_country, document_number) → passenger_id`
- `email → passenger_id` for passengers who have an email (compared without regard to case)
- `booking_id → booking_reference, buyer_passenger_id, contact_email, booking_status, currency_code, created_at, expires_at`; `booking_reference → booking_id`
- `ticket_id → booking_id, trip_id, passenger_id, seat_id, tariff_id, board_leg_seq, alight_leg_seq, fare_tier, seat_class, fare_amount_cents, currency_code, ticket_status, issued_at, cancelled_at`
- `(trip_id, leg_seq, seat_id) → ticket_id` (one ticket per seat on a leg)
- `(ticket_id, leg_seq) → trip_id, seat_id` (one seat per ticket on a leg)
- `payment_id → booking_id, ticket_id, payment_type, amount_cents, currency_code, payment_method, provider_tx_id, payment_status, created_at, processed_at`; `provider_tx_id → payment_id`

Dependencies whose left side is not a key of the table where they hold. We keep them on purpose; section 1.7 explains why.

- In `seat_allocations`: `ticket_id → trip_id, seat_id` (a ticket is for one trip and one seat).
- In `tickets`: `booking_id → currency_code`; `tariff_id → board_leg_seq, alight_leg_seq, fare_tier, seat_class, currency_code` (checked when the ticket is written).
- In `payments`: `booking_id → currency_code`; `ticket_id → booking_id` for payments that refer to a ticket.

#### B. Multivalued dependencies

In the draft table `Coach_Model_Spec_Raw(model_id, manufacturer, model_name, luggage_capacity_kg, amenity_code, cert_code)` the amenities of a model and its safety certificates are two independent sets:

- `model_id ↠ amenity_code`
- `model_id ↠ cert_code`

Neither `amenity_code` nor `cert_code` is functionally determined by `model_id`, and `model_id` is not a superkey of `(model_id, amenity_code, cert_code)`, so this table is not in 4NF. A model with m = 5 amenities and c = 3 certificates needs m × c = 15 rows in one table instead of m + c = 8 rows in two.

#### C. Constraints that involve several rows or tables

1. Inclusion and consistency:
   - `tickets(trip_id, board_leg_seq)` and `tickets(trip_id, alight_leg_seq)` must exist in `trip_legs(trip_id, leg_seq)`.
   - `seat_allocations(ticket_id, trip_id, seat_id)` must exist in `tickets(ticket_id, trip_id, seat_id)`, and `leg_seq` must be within `[board_leg_seq, alight_leg_seq]` of that ticket.
   - For leg k of a trip, `trip_legs.from_stop_id` and `trip_legs.to_stop_id` equal `route_stops.stop_id` for `stop_seq = k` and `stop_seq = k + 1` on the route of the trip.
   - The model of a ticket's seat equals the model of the coach of the ticket's trip.
   - For a trip, the carrier of the route, the carrier of the coach and the carrier of the driver are the same.
2. No overlaps in time:
   - `∀ t1 ≠ t2 ∈ trips`, both not cancelled: `(t1.coach_id = t2.coach_id ∨ t1.primary_driver_id = t2.primary_driver_id) ⇒ [t1.dep, t1.arr) ∩ [t2.dep, t2.arr) = ∅`
   - The same rule holds for the validity periods of tariffs with equal `(route_id, from_stop_seq, to_stop_seq, fare_tier, seat_class, currency_code)`.
3. Refund limit:
   - `∀ b ∈ bookings`: the sum of `amount_cents` over successful `REFUND` payments of `b` ≤ the sum of `amount_cents` over successful `CHARGE` payments of `b`.
4. Payments are a ledger:
   - No row of `payments` is deleted, and a row does not change after its status becomes `SUCCEEDED` or `FAILED`.

### 1.7. Normalization

The table shows how we got from the draft to the final schema. Each split is lossless: the attributes shared by the two parts are a key of one of them (in the last step, the left side of the MVD). The dependencies from section 1.6 can still be enforced by keys of the new tables.

| Step | Problem | What we did | What it fixes |
|---|---|---|---|
| UNF → 1NF | Lists inside columns: `stop_list_csv`, `segment_prices_json`, `leg_actual_times_csv`. | Moved them to tables with one row per element: `route_stops(route_id, stop_seq, ...)`, `route_tariffs(...)` and `trip_legs(trip_id, leg_seq, ...)`. | Stops, prices and leg times can be referenced by foreign keys, indexed and used in joins and aggregates. |
| 1NF → 2NF | In `Coach_Model_Spec_Raw` with the key `(model_id, amenity_code, cert_code)` the model attributes depend on `model_id` only. | Moved `manufacturer`, `model_name` and `luggage_capacity_kg` to `coach_models`. Dropped `seat_capacity`, because it can be counted from `seats`. | Model data is not repeated in every amenity and certificate row. A model can be added before its amenities are known. |
| 2NF → 3NF | Transitive dependencies. A stop determines its city, and the city determines the region and the time zone. A route determines its carrier, and the carrier determines its name and phone. A trip determines its coach and driver, and they determine the plate, the model, the name and the license. A ticket determines its booking and passenger, and they determine the booking status, the passenger name and the document. | Created `cities`, `carriers`, `coaches`, `drivers`, `seats`, `passengers` and `bookings`. Dropped the stored booking total (it is now computed in `v_booking_financial_summary`). Added `seat_allocations(trip_id, leg_seq, seat_id, ticket_id)` for seat occupancy by leg. | City, carrier, driver and passenger data is stored once. Cancelling or deleting a ticket does not remove data about the coach, the route or the carrier. |
| 3NF → BCNF | For every table we checked that the left side of each dependency from 1.6 is a key. | `route_stops` has two candidate keys, `(route_id, stop_seq)` and `(route_id, stop_id)`, and `coaches` has three (`coach_id`, `license_plate`, `vin`); both tables are in BCNF. We did not add `carrier_id` or `model_id` to `trips` and `tickets`; these rules are checked by triggers. Three tables are left below BCNF on purpose (see below). | No dependencies on non-key columns, except in the three cases described below. |
| BCNF → 4NF | `(model_id, amenity_code, cert_code)` consists of key columns only, but it contains two independent MVDs, `model_id ↠ amenity_code` and `model_id ↠ cert_code`. | Split it into `coach_model_amenities(model_id, amenity_code)` and `coach_model_certifications(model_id, cert_code, valid_from, valid_until)` with the reference tables `amenities` and `safety_certifications`. | m + c rows instead of m × c. Adding an amenity or removing a certificate changes one row. |

#### Normal form of the final schema

The final schema has 21 tables and 2 views. Eighteen tables are in BCNF and in 4NF. In three tables we left redundant columns on purpose:

1. `seat_allocations(trip_id, leg_seq, seat_id, ticket_id)`. A ticket is for one trip and one seat, so `ticket_id → trip_id, seat_id` holds in this table, and `ticket_id` alone is not a key, because a ticket has one row per leg. The table is in 3NF (`trip_id` and `seat_id` are part of the key `(trip_id, leg_seq, seat_id)`), but not in BCNF. A BCNF decomposition would leave only `(ticket_id, leg_seq)` here, and then the rule `(trip_id, leg_seq, seat_id) → ticket_id`, one ticket per seat on a leg, could not be declared as a key of any table. This key is the reason the table exists, so we stop at 3NF.
2. `tickets`. `currency_code` is determined by `booking_id`, and `fare_tier`, `seat_class` and the leg numbers repeat attributes of the tariff. The currency is repeated so that the foreign key `(booking_id, currency_code)` can forbid mixing currencies in one booking. The tariff attributes are stored together with the price as a record of what was sold (Decision 4), and the leg numbers are needed for the foreign keys to `trip_legs`.
3. `payments`. `currency_code` is determined by `booking_id`, and for a payment that refers to a ticket, `booking_id` is determined by `ticket_id`. Both columns take part in composite foreign keys.

In all three cases the copy cannot differ from the original value. A row with a different value is rejected by the composite foreign key or, for the tariff attributes, by the ticket trigger when the ticket is inserted or updated. So these columns do not lead to update anomalies, although formally the three tables are not in BCNF.

Figure 2 shows the reference tables (geography, carriers, coaches, routes and tariffs). Figure 3 shows the tables for trips, bookings, tickets and payments; tables from Figure 2 appear there with the key column only.

![Figure 2. Final schema, reference tables](figures/fig2_schema_reference.png)

*Figure 2. Final schema: geography, carriers, coaches, routes and tariffs. Lines are labelled with the foreign key columns. Source: `figures/fig2_schema_reference.mmd`.*

![Figure 3. Final schema, trips and bookings](figures/fig3_schema_bookings.png)

*Figure 3. Final schema: trips, bookings, tickets, seat allocations and payments. Source: `figures/fig3_schema_bookings.mmd`.*

### 1.8. Analysis of an Under-Normalized Schema

To show what goes wrong without normalization, we made one flat table `trip_booking_raw` with the primary key `ticket_id` (script [`sql/05_anomaly_demo.sql`](sql/05_anomaly_demo.sql)). It keeps the ticket, the passenger, the trip, the driver, the coach, the route and the carrier in one row. The table below shows its rows without `passenger_email`.

| `ticket_id` | `trip_id` | `route_code` | `carrier_name` | `carrier_phone` | `coach_plate` | `coach_model` | `driver_name` | `passenger_name` | `seat_number` | `board_stop` → `alight_stop` | `fare_rub` |
|---:|---:|---|---|---|---|---|---|---|---|---|---:|
| 1001 | 102 | M11-EXP | NorthWest Express LLC | +7-800-555-0101 | A101AA777 | Yutong ZK6128H | Alexey Smirnov | Elena Sokolova | 2A | Moscow → Tver | 900.00 |
| 1002 | 102 | M11-EXP | NorthWest Express LLC | +7-800-555-0101 | A101AA777 | Yutong ZK6128H | Alexey Smirnov | Ivan Petrov | 2A | Tver → SPb | 1900.00 |
| 1003 | 104 | M7-VLG | VolgaLine Coaches JSC | +7-800-555-0202 | E301EE152 | Yutong ZK6128H | Sergey Morozov | Daniil Kurbatov | 1A | Moscow → N.Nov | 2350.00 |

The table has transitive dependencies `ticket_id → trip_id → route_code → carrier_name → carrier_phone` and `trip_id → coach_plate → coach_model`. Because of them all three anomalies appear.

1. Update anomaly: two phone numbers for one carrier.
   - Scenario. NorthWest Express changes its support phone to `+7-800-555-9999`, and the update reaches only ticket 1001: `UPDATE trip_booking_raw SET carrier_phone = '+7-800-555-9999' WHERE ticket_id = 1001;`
   - Result. `SELECT carrier_name, COUNT(DISTINCT carrier_phone) FROM trip_booking_raw GROUP BY carrier_name;` returns 2 for NorthWest Express LLC: ticket 1001 has the new number and ticket 1002 the old one.
   - In the normalized schema the phone is stored once, in `carriers.support_phone`, and one `UPDATE` of one row changes it for all routes, trips and tickets.
2. Deletion anomaly: the carrier disappears together with a ticket.
   - Scenario. Daniil returns ticket 1003, the only ticket sold for trip 104: `DELETE FROM trip_booking_raw WHERE ticket_id = 1003;`
   - Result. `SELECT COUNT(*) FROM trip_booking_raw WHERE carrier_name = 'VolgaLine Coaches JSC';` returns 0. Together with the ticket we lost everything we knew about VolgaLine Coaches JSC, route M7-VLG, coach E301EE152 and driver Sergey Morozov.
   - In the normalized schema `tickets` is separate from `trips`, `routes`, `coaches`, `drivers` and `carriers`. A refunded ticket is not even deleted: it stays in `tickets` for accounting, and only its rows in `seat_allocations` are removed.
3. Insertion anomaly: a trip cannot be added before the first ticket is sold.
   - Scenario. A dispatcher wants to add trip 105 (coach B205BB777, driver Dmitry Volkov) when no tickets are sold yet, so `ticket_id` and the passenger columns are unknown.
   - Result. PostgreSQL rejects the row: `null value in column "ticket_id" of relation "trip_booking_raw" violates not-null constraint`. The only way to store the trip is to invent a fake ticket.
   - In the normalized schema trips and their legs are stored in `trips` and `trip_legs` and do not need any tickets.

The first two anomalies are reproduced by the script. The failing `INSERT` of the third one is not included in it, because the script would stop with an error.

### 1.9. SQL DDL

The full script is [`sql/01_schema_ddl.sql`](sql/01_schema_ddl.sql). It creates the schema `interline` with 21 tables, 9 trigger functions with their triggers, 12 indexes (plus a unique index on the passenger email) and 2 views. The tables, indexes and views are listed below. The trigger functions are long, so here we only describe them; their code is in the script.

```sql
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
```

Triggers defined in the script:

1. `trg_validate_route_stop_monotonicity`: the distance and the time offsets of a route stop must be greater than those of the previous stop and smaller than those of the next one.
2. `trg_validate_tariff_no_overlap`: rejects a tariff whose period `[effective_from, effective_to)` overlaps another tariff with the same route, stops, tier, seat class and currency.
3. `trg_validate_trip_scheduling`: locks the coach and the driver rows (`FOR UPDATE`) and checks that the route, the coach and the driver belong to one carrier, that the route, the coach and the driver are active, that the license does not expire before the arrival, and that the coach and the driver have no other trip at the same time. It also rejects replacing the coach with a coach of another model while the trip has active tickets.
4. `trg_validate_trip_leg_stops`: leg k of a trip must go from stop k to stop k + 1 of the trip's route. A leg that the route does not have is rejected.
5. `trg_validate_ticket_integrity`: the seat must belong to the model of the trip's coach, `seat_class` must match `seats.is_extra_legroom`, and the tariff must match the route of the trip, the legs, the tier, the seat class and the currency of the ticket.
6. `trg_release_seats_on_ticket_cancel`: deletes the `seat_allocations` rows of a ticket when its status changes to `CANCELLED` or `REFUNDED`.
7. `trg_validate_seat_allocation`: an allocation can be created only for an active ticket and only for a leg within `[board_leg_seq, alight_leg_seq]`.
8. `trg_validate_refund_cap`: locks the booking row and rejects a successful refund if the refunds of the booking would exceed its successful charges.
9. `trg_protect_payment_ledger`: rejects deleting a payment and changing a payment that is already `SUCCEEDED` or `FAILED`. For an `INITIATED` payment only the status and `processed_at` can change.

### 1.10. SQL DML

The file [`sql/03_queries_dml.sql`](sql/03_queries_dml.sql) contains ten queries: six for creating, reading, updating and deleting data (Q1-Q6) and four analytical ones (Q7-Q10). Q6 consists of two statements. The results below were obtained on the test data from [`sql/02_seed_data.sql`](sql/02_seed_data.sql), with the scripts run in the order 01, 02, 03.

#### Q1. Register a passenger (create)

- Requirement: FR-01
- User: passenger or ticket agent
- Why it is needed: a booking and a ticket refer to a passenger, so the passenger has to be registered first. The query returns the generated `passenger_id`. A second passenger with the same document is rejected by the unique constraint.

```sql
INSERT INTO passengers (
    full_name, email, phone, document_type,
    document_issuing_country, document_number, date_of_birth
) VALUES (
    'Maria Ivanova', 'm.ivanova@example.ru', '+7-915-777-8899',
    'PASSPORT', 'RU', '4518-998877', '1999-05-12'
)
RETURNING passenger_id, full_name, document_type, document_number, created_at;
```

Result: `passenger_id = 6`, Maria Ivanova, `PASSPORT`, `4518-998877`.

#### Q2. Search for trips between two cities (read)

- Requirement: FR-02
- User: passenger
- Why it is needed: this is the main search of the service. It joins stops, routes, carriers, trips and coach models. The list of amenities and the lowest fare are computed in subqueries, so the joins do not multiply the trip rows.

```sql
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
```

Result: two trips from Moscow to Saint Petersburg on December 1, both on route M11-EXP with fares from 2400.00 RUB.

- Trip 102, Yutong ZK6128H: Climate Control, High-Speed Wi-Fi, USB-C / 220V Outlets.
- Trip 103, Setra S 516 HDH: Climate Control, High-Speed Wi-Fi, Onboard Restroom, USB-C / 220V Outlets, Wheelchair Lift.

#### Q3. Free seats for a part of the route (read)

- Requirement: FR-03
- User: passenger who is choosing a seat
- Why it is needed: the seat map must show seats that are free on the requested legs, even if they are taken on other legs. The example asks for legs 2-3 of trip 102 (Tver → Saint Petersburg). The query checks that the trip is open for sale and that both legs exist, and leaves out seats that have an allocation of an active ticket on leg 2 or 3. Holds of `PENDING` bookings that have expired are ignored; the test data has one such hold, on seat 2C. Seats are sorted by the number inside the seat code, so that `10A` comes after `2A`.

```sql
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
```

Result: 7 seats, `1A, 1B, 1C, 1D, 2B, 2C, 2D`. Seat 2B is taken only on leg 1 (by Mikhail), so it is offered. Seat 2C has an expired hold on legs 2-3 (booking `IL-2026-F6006`), so it is offered too. Seat 2A is taken on legs 2-3 (by Ivan), so it is not.

#### Q4. Record the actual time of a leg (update)

- Requirement: FR-06
- User: dispatcher or GPS service
- Why it is needed: the actual times are used to tell passengers the expected arrival time and for the delay report (Q8).

```sql
UPDATE trip_legs
SET actual_leg_dep_at = '2026-12-01 08:03+03',
    actual_leg_arr_at = '2026-12-01 10:26+03'
WHERE trip_id = 102
  AND leg_seq = 1
RETURNING trip_id, leg_seq, scheduled_leg_arr_at, actual_leg_arr_at,
          ROUND(EXTRACT(EPOCH FROM (actual_leg_arr_at - scheduled_leg_arr_at)) / 60.0, 1) AS delay_min;
```

Result: trip 102, leg 1, `delay_min = 6.0`.

#### Q5. Close an open tariff (update)

- Requirement: FR-05
- User: pricing manager
- Why it is needed: before a new seasonal price is added, the current tariff must get an end date. Otherwise the new tariff is rejected by `trg_validate_tariff_no_overlap`.

```sql
UPDATE route_tariffs
SET effective_to = '2026-12-20 00:00+03'
WHERE tariff_id = 6
  AND effective_to IS NULL
RETURNING tariff_id, route_id, from_stop_seq, to_stop_seq, price_cents, effective_from, effective_to;
```

Result: tariff 6 (`price_cents = 240000`) now ends at `2026-12-20 00:00+03`.

#### Q6. Remove expired unpaid bookings (delete)

- Requirement: FR-07
- User: background job
- Why it is needed: an unpaid booking holds its seats only until `expires_at`. The first statement deletes the reserved tickets of expired holds. Their rows in `seat_allocations` are deleted with them (`ON DELETE CASCADE`), so the seats really become free. The second statement deletes the expired bookings that have no tickets and no payments left. A booking with a payment attempt is kept, because `payments` refers to it. The background job runs both statements in one transaction; the expired bookings are found through the partial index `idx_bookings_pending_exp`.

```sql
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
```

Result: the first statement deletes ticket 8 (seat 2C, legs 2-3 of trip 102), and the second one deletes booking `IL-2026-F6006`.

#### Q7. Load factor of every leg (analytical)

- Requirement: FR-08
- User: operations analyst
- Why it is needed: it shows which legs of a route are the busiest, where more seats or more trips are needed.
- Uses: CTEs, `JOIN`, `GROUP BY`, aggregate functions, the window function `RANK()`.

Occupied seats are first counted per trip and leg and only then joined with the capacity. Otherwise the capacity of a trip would be counted once for every occupied seat.

```sql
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
```

Result: on M11-EXP leg 1 (Moscow → Tver) has 4 of 22 seats occupied, 18.18%, rank 1. Legs 2 and 3 have 3 of 22, 13.64%, rank 2. On M7-VLG both legs have 1 of 8 seats occupied, 12.50%.

#### Q8. Delay on every leg (analytical)

- Requirement: FR-09
- User: dispatch manager
- Why it is needed: `LAG()` separates the delay that a leg inherited from the previous leg from the delay it added itself, so it is visible where the timetable needs more time.
- Uses: a CTE, `JOIN`, the window functions `LAG()` and `AVG() OVER`.

```sql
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
```

Result for trip 101: leg 1 arrives 4.0 minutes late (`ON_TIME`), leg 2 arrives 12.0 minutes late, 8.0 of them added on this leg (`DELAYED`), and leg 3 arrives 8.0 minutes late, so 4.0 minutes were made up (`ON_TIME`). The average for the trip is 8.0 minutes. Trip 102 has one row, leg 1 with 6.0 minutes, recorded by Q4.

#### Q9. Revenue and refunds by carrier and route (analytical)

- Requirement: FR-10
- User: finance analyst
- Why it is needed: refunds are linked to tickets (`payments.ticket_id`), so a partial refund can be attributed to the route of that ticket. The query also shows the share of every route in the total net revenue.
- Uses: a CTE, `JOIN`, a subquery with `GROUP BY`, `FILTER`, the window function `SUM() OVER`.

```sql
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
```

Result: M11-EXP has 12,900.00 RUB of sales, 2,400.00 refunded and 10,500.00 net; the refund rate is 18.60% and the revenue share is 81.71%. M7-VLG has 2,350.00 net, a share of 18.29%.

#### Q10. Seats sold to several passengers on one trip (analytical)

- Requirement: FR-11
- User: revenue manager
- Why it is needed: it shows how much selling a seat by segments brings compared with one ticket for the whole route.
- Uses: `JOIN`, `GROUP BY` with `HAVING`, a correlated subquery, `STRING_AGG`.

```sql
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
```

Result: on trip 102 seat 2A was sold twice, `Elena Sokolova [L1-L1] | Ivan Petrov [L2-L3]`. The two tickets give 2,800.00 RUB, which is 16.7% more than one Standard ticket for the full route (2,400.00 RUB).

### 1.11. Transactions

Three operations consist of several statements that must be executed together. The scripts are in [`sql/04_transactions.sql`](sql/04_transactions.sql). They use the passenger created by Q1, so they are run after `03_queries_dml.sql`.

The table shows the rows of `seat_allocations` for seats 2A and 2B of trip 102 after TX-1 and TX-2.

| Seat | Leg 1: Moscow → Tver | Leg 2: Tver → Veliky Novgorod | Leg 3: Veliky Novgorod → Saint Petersburg |
|---|---|---|---|
| 2A (`seat_id = 5`) | ticket 3, Elena Sokolova | ticket 5, Ivan Petrov | ticket 5, Ivan Petrov |
| 2B (`seat_id = 6`) | free: ticket 4 was refunded in TX-2 | ticket 9, Maria Ivanova (TX-1) | ticket 9, Maria Ivanova (TX-1) |

An attempt to sell seat 2A to one more passenger for legs 1-2 fails on the primary key `(trip_id, leg_seq, seat_id)` with the error 23505 (`duplicate key value`), and the whole transaction is rolled back.

#### TX-1. Booking a seat for several legs with payment

- Steps: (1) `SELECT ... FOR SHARE` on the trip, so that it cannot be cancelled or get another coach while the booking is being made; (2) `DELETE` of the reserved tickets on this trip whose hold has expired (the same rule as in Q6), so that an expired hold cannot block the purchase; (3) `INSERT INTO bookings`; (4) `INSERT INTO tickets` with the price copied from the tariff; (5) `INSERT INTO seat_allocations`, one row for every leg from `generate_series(board_leg_seq::INT, alight_leg_seq::INT)`; (6) `INSERT INTO payments` with the type `CHARGE`.
- Why these boundaries: the booking, the reservation of every leg and the payment record make sense only together. The payment provider authorizes the charge before the commit, and the unique `provider_tx_id` protects from recording it twice.
- Without a transaction: if step 5 fails on leg 3 because another buyer already has this seat (SQLSTATE 23505), we would be left with a booking and a ticket whose seat is reserved only on some legs. The other legs could then be sold to someone else. A failure before step 6 would leave tickets without a payment.

#### TX-2. Returning one ticket of a booking

- Steps: (1) `SELECT ... FOR UPDATE` on the booking and on the ticket, so that two refunds of the same ticket cannot run in parallel; (2) `UPDATE tickets SET ticket_status = 'REFUNDED', cancelled_at = NOW()`, after which `trg_release_seats_on_ticket_cancel` deletes the seat allocations of the ticket; (3) `INSERT INTO payments` with the type `REFUND` and the `ticket_id`, checked by `trg_validate_refund_cap`; (4) `UPDATE bookings`: the status becomes `PARTIALLY_REFUNDED` if the booking still has active tickets and `CANCELLED` otherwise.
- Why these boundaries: the ticket status, the released seat and the refund record describe one event and must agree with each other.
- Without a transaction: a failure after step 2 would cancel the ticket and free the seat without a refund record. If the refund were recorded first and the ticket update failed, the passenger would get the money back and keep a valid ticket, and the refund could be requested once more.

#### TX-3. Replacing a broken coach with a coach of the same model

- Steps: (1) `SELECT ... FOR UPDATE` on both coaches, ordered by `coach_id`, so that two dispatchers who swap the same coaches cannot deadlock; (2) `SELECT ... FOR UPDATE` on the trip; (3) `UPDATE trips SET coach_id = <spare coach>`, where the trigger checks the carrier, the model, the status and the timetable of the spare coach; (4) `UPDATE coaches SET status = 'MAINTENANCE'` for the broken coach.
- Why these boundaries: the trip must get the new coach and the broken coach must leave service at the same moment. Otherwise another dispatcher could assign the broken coach to a trip between the two updates.
- Without a transaction: if step 3 failed (for example, the spare coach has another trip at that time) and step 4 was still executed, the coach would have the status `MAINTENANCE` and still be assigned to a trip that is about to depart.

### 1.12. User Interface

We did not build a user interface; the assignment allows this. Instead we wrote a script with operations that the database must reject, [`sql/06_constraint_checks.sql`](sql/06_constraint_checks.sql). It is run after the scripts 01-05. Every operation is executed by a small procedure that expects an error. If the expected error comes, the script prints it as a notice; if the operation is accepted, the script itself fails. All twelve operations are rejected.

| Test | What we tried | Error returned by PostgreSQL |
|---|---|---|
| T1 | Add a seat allocation for ticket 3 on leg 2 of trip 102 (seat 2A). The ticket covers only leg 1, and the seat is taken on leg 2. | `Allocated leg_seq 2 is outside ticket 3 range [1, 1]` (without the trigger the primary key would reject the row as well) |
| T2 | Create a trip on a route of carrier 1 with a coach of carrier 2. | `Carrier boundary violation: route (1), coach (2), and driver (1) must belong to the same carrier` |
| T3 | Create a trip for coach 2 at a time that overlaps trip 102 (after TX-3 this coach serves trip 102). | `Coach temporal overlap: coach 2 is already scheduled during ...` |
| T4 | Replace the coach of trip 102 with coach 3, which is another model, while the trip has active tickets. | `Cannot swap coach 2 (model 1) to coach 3 (model 2) while active tickets exist on trip 102` |
| T5 | Issue a ticket for trip 102 (model 1) with seat 9, which belongs to model 2. | `Seat/model mismatch: seat 9 belongs to model 2, but trip 102 uses coach model 1` |
| T6 | Add a refund of 150,000 cents to booking 2, which has 180,000 charged and 90,000 already refunded. | `Over-refund blocked on booking 2: refunds (90000 + 150000) exceed total charged (180000)` |
| T7 | Add one more `STANDARD` / `REGULAR` tariff for stops 1 → 2 of route 1 with an overlapping period. | `Overlapping tariff window for route 1, stops 1->2, tier STANDARD, class REGULAR` |
| T8 | Create a trip with coach 5, which has the status `MAINTENANCE`. | `Coach 5 is in status MAINTENANCE and cannot be assigned to an active trip` |
| T9 | Change leg 1 of trip 102 so that it ends at stop 4 instead of stop 2. | `Leg 1 of trip 102 must go from stop 1 to stop 2, as on route 1` |
| T10 | Change the amount of payment 1, which is already processed. | `Payment 1 is already SUCCEEDED and cannot be changed` |
| T11 | Delete payment 1. | `Payment 1 cannot be deleted: payments are append-only` |
| T12 | Reserve seat 2A on leg 2 of trip 102 for the ticket issued in TX-1. The seat is taken on this leg by ticket 5. | `duplicate key value violates unique constraint "seat_allocations_pkey"` |

## 2. AI Usage Appendix

### 2.1. Representative Fragments of Work with the Primary AI Model

#### Fragment 1. Selling one seat on different legs (domain modeling)

Our prompt:

> We are building an intercity bus booking database where one trip has several stops (Moscow -> Tver -> Novgorod -> SPb). Two people should be able to book the same seat on non-overlapping legs (e.g. Leg 1 and Legs 2-3), but overlapping legs must be blocked. Should we just store `board_stop_id` and `alight_stop_id` on `tickets` and validate overlaps in application code, or enforce it in PostgreSQL?

Answer of the model (summary). It suggested splitting every trip into legs, `trip_legs(trip_id, leg_seq)`, and enforcing the rule in PostgreSQL in one of two ways: (A) an `EXCLUDE USING gist` constraint on `int4range(board_leg_seq, alight_leg_seq, '[]')`, which needs the `btree_gist` extension, or (B) a separate occupancy table `seat_allocations(trip_id, leg_seq, seat_id, ticket_id)` with `PRIMARY KEY (trip_id, leg_seq, seat_id)`.

Our follow-up:

> If we go with `seat_allocations`, how do we stop `seat_allocations.trip_id` or `seat_id` from disagreeing with `tickets`, and what cleans up `seat_allocations` if a ticket gets cancelled? Also, is `btree_gist` installed by default in minimal Postgres setups?

Comment:

- What we were checking: whether double booking of a segment can be prevented by database constraints alone, without locks in the application and without extensions.
- What was useful: the composite foreign key `FOREIGN KEY (ticket_id, trip_id, seat_id) REFERENCES tickets(ticket_id, trip_id, seat_id)`, which keeps `seat_allocations` consistent with `tickets`. We checked the question about the extension ourselves: `btree_gist` is not available in PGlite.
- What was missing: the first version did not delete the allocations of a cancelled ticket and had `ON DELETE CASCADE` from `trip_legs`. We fixed both later, with a trigger and with `ON DELETE RESTRICT`.

#### Fragment 2. Choosing a real multivalued dependency (formalization of dependencies)

Our prompt:

> For sections 1.6 and 1.7 we need a real multivalued dependency and 4NF step. Can we write `trip_id ->> stop_id` and `trip_id ->> seat_id` on a single flat trip table?

Answer of the model (summary). At first it agreed that `trip_id ->> stop_id` and `trip_id ->> seat_id` could serve as an example of an MVD if both were put into one table. It also mentioned the amenities and certificates of a coach model as another option.

Our follow-up:

> Wait, `trip_id ->> stop_id` doesn't really work cleanly because stops are ordered (`stop_seq`) with leg timestamps, and seats depend on `coach_model`, not directly on `trip_id`. Isn't `(model_id, amenity_code, cert_code)` a cleaner 4NF case since amenities and safety certifications are completely independent sets for a coach model?

Comment:

- What we were checking: that our 4NF example is a real MVD and not two unrelated things put into one table for the sake of the example.
- What was useful: checking Fagin's definition of 4NF for `(model_id, amenity_code, cert_code)` and comparing m × c rows with m + c.
- What was weak: the model agreed with our first idea about `trip_id` and did not notice that ordered stops are separated already at the 1NF and 2NF steps. Only after we objected did we get the example with `coach_model_amenities` and `coach_model_certifications`.

#### Fragment 3. A stored price or a redundant column (normalization)

Our prompt:

> Our `tickets` table has both `tariff_id` and `fare_amount_cents`. Since `tariff_id -> price_cents`, is `fare_amount_cents` a 3NF violation that we should drop?

Answer of the model (summary). It pointed out that `route_tariffs.price_cents` is a catalog price that can change or be replaced, while `tickets.fare_amount_cents` is the amount agreed at the time of purchase. `bookings.total_amount_cents`, on the contrary, is just the sum of `tickets.fare_amount_cents` and leads to a real update anomaly.

Our follow-up:

> Makes sense. So we keep `tickets.fare_amount_cents` as a transaction snapshot, drop `bookings.total_amount_cents` and use a view instead. Should we also drop `coach_models.seat_capacity` for the same reason?

Comment:

- What we were checking: how to tell a price that must be fixed at the time of sale from a total that is simply stored twice.
- What was useful: the explanation why `tickets.fare_amount_cents` stays, while `bookings.total_amount_cents` and `coach_models.seat_capacity` are replaced by the views `v_booking_financial_summary` and `v_coach_model_capacity`.

#### Fragment 4. Running the transactions on PostgreSQL (SQL testing)

Our prompt:

> In TX-1 we populate `seat_allocations` with `CROSS JOIN LATERAL generate_series(tk.board_leg_seq, tk.alight_leg_seq)`. Are there any PostgreSQL locking or syntax issues here?

Answer of the model (summary). It checked the order of locks (`FOR SHARE` on `trips`, the primary key check on `seat_allocations`) and said that the query was valid. It did not notice the ambiguity in the argument types.

Our follow-up:

> When we actually ran `04_transactions.sql` in PostgreSQL (PGlite), it threw `ERROR 42725: function generate_series(smallint, smallint) is not unique` because `board_leg_seq` is `SMALLINT` and Postgres has `(int, int)` and `(bigint, bigint)` overloads. Casting both arguments to `::INT` fixed it.

Comment:

- What we were checking: whether a review of SQL by the model, without running it, finds errors in how PostgreSQL resolves types.
- What was useful: the order of locks (`FOR SHARE`, then `FOR UPDATE` in a fixed order) worked as described.
- What was wrong: the model missed the `generate_series(smallint, smallint)` error. We found it only when we ran the script.

### 2.2. Independent Verification by a Second Model

Before putting the final version together, we gave our first draft (the domain rules, the DDL of 21 tables and the draft queries) to a second model, Gemini Pro, in a new session without any earlier context. We used the reviewer prompt from the assignment and asked for at least six problems:

> You are a senior database architect with extensive practical experience and a critical reviewing style. I am giving you a domain description, a logical data model, a DDL script, and a set of SQL queries. Your task is to find at least 6 potential problems, questionable decisions, or weak points. Pay special attention to hidden anomalies, questionable dependencies, normalization weak points, performance issues, overlooked integrity constraints, and dubious SQL solutions.

The second model made 11 remarks:

1. The coach model was not checked across `trips`, `seats` and `tickets`. The draft allowed a ticket for a seat of model B on a trip served by model A, and allowed changing the coach of a trip to another model after tickets were sold. Suggested fix: add `coach_model_id` to `trips` and `tickets` and use composite foreign keys.
2. The carrier was not checked. A trip could combine a route of carrier A, a coach of carrier B and a driver of carrier C. Suggested fix: add `carrier_id` to `trips` with composite foreign keys.
3. Problems in `seat_allocations`: `ON DELETE CASCADE` from `trip_legs`, no check that `leg_seq` is inside `[board_leg_seq, alight_leg_seq]`, and rows were not removed when a ticket was cancelled. Suggested fix: drop the table and use `EXCLUDE USING GIST` with `btree_gist` on `tickets`.
4. No checks of time overlaps and resource status in `trips`. The same coach or driver could be on two trips at once, and a coach in `MAINTENANCE` or `RETIRED` status or a driver with an expired license could be assigned. Suggested fix: `EXCLUDE USING GIST` and a trigger.
5. `route_stops` allowed distances and offsets that do not increase, and routes could be changed without any history. Suggested fix: a `route_versions` table.
6. `route_tariffs` allowed overlapping periods. `fare_class IN ('STANDARD','FLEX','EXTRA_LEGROOM')` mixed refund rules with the type of the seat, so a `FLEX` ticket for an extra-legroom seat was impossible. `ON DELETE SET NULL` could remove the link from a ticket to its tariff.
7. `coach_models.seat_capacity` could differ from the number of rows in `seats`, and `valid_until` was `NOT NULL`, although certificates such as `EURO_6` have no end date.
8. Money: `bookings.total_amount_cents` could become wrong after a partial refund, currencies were not linked between tables, a refund was not linked to a ticket, nothing prevented refunding more than was charged, and status timestamps had no `CHECK` constraints.
9. `passengers`: `email NOT NULL UNIQUE` made it impossible to register a child without an email, and `UNIQUE (document_type, document_number)` ignored the issuing country. Suggested fix: a separate `accounts` subsystem and a copy of the traveler data in `tickets`.
10. No indexes. The draft had no `CREATE INDEX` statements, so `stops(city_id)`, `route_stops(stop_id)`, `trips(route_id, scheduled_departure_at)`, `tickets(booking_id)` and `bookings(expires_at)` would be read by sequential scans.
11. Errors in the draft queries: `NOT IN` instead of `NOT EXISTS`, no check of the trip status and of the existence of legs, expired `PENDING` holds were not ignored, seat numbers were sorted as text (`'10'` before `'2'`), and the load factor was grouped by trip instead of by route.

### 2.3. Team Comment on AI Usage

The second review found several integrity errors that we had missed in the first draft. Some of the proposed fixes, however, added redundant columns, required an extension or made the schema more complex than the task needs. The table shows what we did with every remark.

| # | Remark | Decision | What we changed and why |
|---|---|---|---|
| 1 | Coach model is not checked across `trips`, `seats`, `tickets` | Accepted, fixed in another way | The error is fixed, but without the proposed columns: `coach_model_id` in `trips` and `tickets` would be a copy of `coaches.model_id`. The check is done by `trg_validate_ticket_integrity` and `trg_validate_trip_scheduling`. |
| 2 | Carrier is not checked in `trips` | Accepted, fixed in another way | The error is fixed without adding `carrier_id` to `trips` (it would be a copy of `routes.carrier_id`). The check is done inside `trg_validate_trip_scheduling`. |
| 3 | Errors in `seat_allocations`; proposal to replace it with `btree_gist` | Partly accepted | All three errors are fixed: `ON DELETE RESTRICT` from `trip_legs`, the range check in `trg_validate_seat_allocation` and the cleanup in `trg_release_seats_on_ticket_cancel`. We kept `seat_allocations` and did not switch to `btree_gist`, see Decision 1. |
| 4 | Time overlaps and status of coaches and drivers | Accepted, fixed in another way | Implemented in `trg_validate_trip_scheduling`: `FOR UPDATE` locks on the coach and the driver, overlap checks with `tstzrange &&` (no extension is needed), checks of the status and of the license expiry. |
| 5 | `route_stops` order; proposal to add `route_versions` | Partly accepted | Added `chk_origin_zero_metrics` and `trg_validate_route_stop_monotonicity`. We did not add `route_versions`: `trip_legs` and `tickets` already keep the stops and prices of every trip as they were. |
| 6 | Overlapping tariffs, mixed `fare_class`, `ON DELETE SET NULL` | Accepted | Split `fare_class` into `fare_tier` (`STANDARD` / `FLEX`) and `seat_class` (`REGULAR` / `EXTRA_LEGROOM`), changed `tickets.tariff_id` to `ON DELETE RESTRICT`, added the seat class check to `trg_validate_ticket_integrity` and added `trg_validate_tariff_no_overlap`. |
| 7 | Redundant `seat_capacity`, certificates without an end date | Accepted | Dropped `coach_models.seat_capacity` (replaced by the view `v_coach_model_capacity`). `coach_model_certifications` got `valid_from` and a nullable `valid_until`. |
| 8 | Booking total, currencies, refunds | Accepted | Dropped `bookings.total_amount_cents` (replaced by `v_booking_financial_summary`), added the composite foreign keys `(booking_id, currency_code)`, added a nullable `payments.ticket_id` with the foreign key `(ticket_id, booking_id)`, added `CHECK` constraints on status timestamps and `trg_validate_refund_cap`. |
| 9 | Children without email, issuing country; proposal to add `accounts` | Partly accepted | `passengers.email` is now nullable with a partial unique index, `bookings` got `contact_email`, and `document_issuing_country` was added to `uq_passengers_document`. A separate subsystem for user accounts is outside the scope of the project. |
| 10 | No indexes | Accepted | Added 12 indexes for the foreign keys and for the queries from section 1.10, some of them partial or covering. |
| 11 | Errors in the draft queries | Accepted | Q3 was rewritten with `NOT EXISTS`, checks of the trip and the legs, a filter for expired holds and numeric sorting of seats. Q7 now counts occupied seats per leg before joining and uses `NULLIF`. |

The second review was most useful for rules that involve several tables: carriers, family bookings, the mixed fare class and refunds above the charged amount. We did not accept the proposals that needed an extension or new columns and tables without a clear benefit. Neither model noticed the `generate_series(smallint, smallint)` error; we found it only by running the script on PostgreSQL.

## 3. Controversial Design Decisions

### Decision 1. A separate table `seat_allocations` instead of an exclusion constraint on `tickets`

- What we chose: seat occupancy is stored by leg in `seat_allocations(trip_id, leg_seq, seat_id, ticket_id)` with `PRIMARY KEY (trip_id, leg_seq, seat_id)`. Two triggers keep it correct, `trg_validate_seat_allocation` and `trg_release_seats_on_ticket_cancel`.
- Alternative: no such table, and a constraint on `tickets`: `EXCLUDE USING GIST (trip_id WITH =, seat_id WITH =, int4range(board_leg_seq, alight_leg_seq, '[]') WITH &&) WHERE (ticket_status IN ('RESERVED','ISSUED','BOARDED'))`.
- Why not the alternative:
  1. It needs an extension. A GiST exclusion constraint that combines equality (`=`) with range overlap (`&&`) requires `btree_gist`, which is optional and absent in minimal PostgreSQL builds, including PGlite, where we also ran the scripts.
  2. Queries by leg are simpler. A route usually has 2 to 8 legs, so a ticket adds only a few rows. The load factor query (Q7) groups `seat_allocations` directly and does not have to expand every ticket with `generate_series`.
  3. The seat map reads a small table. `seat_allocations` has four short columns and no cancelled tickets, so Q3 does not depend on how many rows `tickets` has.
- Price of the decision: `seat_allocations` is in 3NF, not in BCNF (section 1.7), and it needs the two triggers.

### Decision 2. Seats belong to a coach model, not to a coach

- What we chose: `seats(seat_id, model_id, seat_number, ...)`, one set of seats per model.
- Alternative: seats of every vehicle, `seats(seat_id, coach_id, seat_number, ...)`.
- Why not the alternative:
  1. Replacing a coach is simple (TX-3). When coach 1 breaks down and the dispatcher assigns coach 2 of the same model (Yutong ZK6128H), every sold ticket keeps a valid `seat_id` after one `UPDATE trips SET coach_id = 2`. With seats per coach, all rows of `tickets` and `seat_allocations` for the trip would have to be moved to the seats of the new coach.
  2. Less repeated data. A carrier with 80 coaches of one model stores 50 seats instead of 4,000.
- Price of the decision: a broken seat in one particular coach cannot be marked. This would need a small extra table, for example `coach_seat_blocks(coach_id, seat_id, reason)`. We find it easier than moving tickets at every coach replacement.

### Decision 3. Triggers instead of extra `carrier_id` and `model_id` columns

- What we chose: the rules "route, coach and driver of a trip belong to one carrier" and "the seat belongs to the model of the trip's coach" are checked by the triggers `trg_validate_trip_scheduling` and `trg_validate_ticket_integrity`.
- Alternative (proposed by the second model): add `carrier_id` and `coach_model_id` to `trips`, and `coach_model_id` to `tickets`, so that composite foreign keys enforce the same rules declaratively.
- Why not the alternative: the new columns would be copies (`route_id → carrier_id`, `coach_id → model_id`), which takes `trips` out of 3NF and makes `tickets`, the largest table, wider. The trigger on `trips` is needed in any case for the checks of status, license and time overlaps, so the carrier and model checks cost almost nothing there. Tests T2, T4 and T5 show that the triggers reject wrong rows.
- We did accept redundant columns guarded by composite foreign keys in three places where the copied value never changes after the row is created: the currency in `tickets` and `payments`, the booking in `payments`, and the trip and the seat in `seat_allocations` (section 1.7).

### Decision 4. The price is stored in the ticket, the booking total is not stored

- What we chose: `tickets` keeps `fare_amount_cents` together with `fare_tier`, `seat_class` and `tariff_id` as the price at the time of sale. `bookings` has no total; it is computed in `v_booking_financial_summary`.
- Alternatives: (A) no `fare_amount_cents` in `tickets`, the price is taken from `route_tariffs` by a join; (B) both `tickets.fare_amount_cents` and `bookings.total_amount_cents` are stored.
- Why not the alternatives:
  - (A) breaks accounting. A change of a tariff must not change the price of tickets that are already sold or the amount of their refunds. `tickets.fare_amount_cents` is the price agreed at `issued_at`, not the current catalog price.
  - (B) creates an update anomaly. After a partial refund (TX-2) the stored total can differ from `SUM(tickets.fare_amount_cents)` and from `payments`. A view cannot become outdated.

### Decision 5. Surrogate keys for entities, natural keys for link tables, and no route versions

- What we chose: the main entities (`cities`, `stops`, `carriers`, `coaches`, `drivers`, `routes`, `trips`, `passengers`, `bookings`, `tickets`, `payments`) have a `BIGSERIAL` primary key and `UNIQUE` constraints on their natural identifiers (`tax_id`, `vin`, `route_code`, `booking_reference`, the passenger document). Link tables have natural composite keys: `route_stops(route_id, stop_seq)`, `trip_legs(trip_id, leg_seq)`, `seat_allocations(trip_id, leg_seq, seat_id)`, `coach_model_amenities(model_id, amenity_code)`. When the stops of a route change, the carrier deactivates the old route and registers a new one with a new `route_code`.
- Alternatives: (A) natural keys everywhere, for example `license_plate` or `document_number` as a primary key; (B) a `route_versions` table between `routes` and `route_stops`, `route_tariffs`, `trips`.
- Why not the alternatives:
  - (A) License plates and passport numbers change. If they were primary keys, every change would have to be propagated to large child tables such as `tickets` and `trips`. In link tables, on the contrary, the composite key is exactly the uniqueness rule we need, and a surrogate id would add nothing.
  - (B) `trip_legs` already stores the stops and the scheduled times of every trip (a trigger checks the stops against the route when a leg is written), so the history of past trips does not depend on the current state of the route. Route versions would add a join to every search query (Q2), while the stops of an intercity route change rarely.
