# InterLine

Database project for the DSBA Databases course (HSE University, Faculty of Computer Science, 2026/27).

InterLine is a PostgreSQL database for selling tickets for intercity coaches. A route has intermediate stops, and one seat can be sold to different passengers on different parts of the route.

Team: Georgy Kuznetsov, Daniil Kurbatov, Dmitry Gusev

## Files

```text
.
├── InterLine_DB_Group_Project.md     # project report
├── InterLine_DB_Group_Project.pdf    # the same report as PDF
├── figures/                          # diagrams: Mermaid sources (.mmd) and PNG
│   ├── fig1_preliminary_er           # preliminary schema
│   ├── fig2_schema_reference         # final schema: geography, carriers, coaches, routes, tariffs
│   └── fig3_schema_bookings          # final schema: trips, bookings, tickets, payments
└── sql/
    ├── 01_schema_ddl.sql             # 21 tables, 9 triggers, indexes, 2 views
    ├── 02_seed_data.sql              # test data
    ├── 03_queries_dml.sql            # 10 queries (Q1-Q10 in the report)
    ├── 04_transactions.sql           # 3 transactions (TX-1, TX-2, TX-3 in the report)
    ├── 05_anomaly_demo.sql           # anomalies in a flat table
    └── 06_constraint_checks.sql      # 12 operations that the database must reject
```

## How to run

PostgreSQL 16 or newer is needed. Run the scripts in this order, because each of them uses the data left by the previous ones:

```bash
createdb interline
psql -d interline -f sql/01_schema_ddl.sql
psql -d interline -f sql/02_seed_data.sql
psql -d interline -f sql/03_queries_dml.sql
psql -d interline -f sql/04_transactions.sql
psql -d interline -f sql/05_anomaly_demo.sql
psql -d interline -f sql/06_constraint_checks.sql
```

The first script drops and recreates the schema `interline`, so the whole sequence can be repeated. The last script prints one notice for every rejected operation and fails if an operation is accepted.

The PNG diagrams are rendered from the `.mmd` files with [mermaid-cli](https://github.com/mermaid-js/mermaid-cli), for example `mmdc -i figures/fig1_preliminary_er.mmd -o figures/fig1_preliminary_er.png`.
