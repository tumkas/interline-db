# InterLine Database Project

Relational database design and PostgreSQL implementation for **InterLine**, an intercity coach scheduling, segment-based seat reservation, and ticketing platform.

**Course:** DSBA Databases 26/27 (HSE University, Faculty of Computer Science)  
**Team:** Georgy Kuznetsov, Daniil Kurbatov  
**DBMS:** PostgreSQL 16+

## Repository Structure

```text
.
├── InterLine_DB_Group_Project.md     # Full project report (Markdown)
├── InterLine_DB_Group_Project.pdf    # Typeset final submission (PDF)
├── figures/
│   ├── fig1_preliminary_er.png       # Preliminary data model and identified issues
│   ├── fig2_normalized_schema.png    # Final 4NF / BCNF relational schema
│   └── fig3_segment_seat_locking.png # Per-leg seat allocation example (Trip 102)
└── sql/
    ├── 01_schema_ddl.sql             # 21 tables, constraints, 7 triggers, 12 indexes, 2 views
    ├── 02_seed_data.sql              # Seed dataset (routes, coaches, trips, bookings, refunds)
    ├── 03_queries_dml.sql            # 10 queries (6 CRUD + 4 analytical)
    ├── 04_transactions.sql           # 3 ACID transaction workflows
    └── 05_anomaly_demo.sql           # Under-normalized table anomaly demonstration
```

## Key Design Points

- **4NF / BCNF schema (21 tables, 2 views):** Separates independent coach model amenities and safety certifications (`model_id ->> amenity_code`, `model_id ->> cert_code`), removes derived redundancies (`seat_capacity`, `bookings.total_amount_cents`), and enforces cross-table carrier/model rules via triggers instead of transitive columns.
- **Segment-based seat sharing:** Active seat occupancy is stored per elementary leg in `seat_allocations(trip_id, leg_seq, seat_id, ticket_id)` with `PRIMARY KEY (trip_id, leg_seq, seat_id)`, allowing non-overlapping passengers to share one seat while preventing double-booking without external extensions.
- **Atomic workflows:** Covers multi-leg seat booking with payment capture (`TX-1`), partial ticket cancellation with automatic seat release and refund cap checks (`TX-2`), and same-model coach breakdown swaps (`TX-3`).

## Running Locally with PostgreSQL

```bash
createdb interline
psql -d interline -f sql/01_schema_ddl.sql
psql -d interline -f sql/02_seed_data.sql
psql -d interline -f sql/03_queries_dml.sql
psql -d interline -f sql/04_transactions.sql
psql -d interline -f sql/05_anomaly_demo.sql
```
