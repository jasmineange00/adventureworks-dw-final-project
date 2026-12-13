# AdventureWorks Data Warehouse - DW1 Final Project

Members: Lisud, Jasmine Angela S. and Munzon, Mc Geomer M.
Pangasinan State University - Urdaneta City Campus

This project uses Apache Airflow to move AdventureWorks sales data from SQL Server into a PostgreSQL data warehouse.
Product prices use SCD Type 2, so old prices are kept when a price changes. Each sale is linked to the price that was valid on its order date.

## Report and video

https://drive.google.com/drive/folders/1GgpEKx-2mnGvrDkNqcCuI7qYeJC3xncp?usp=sharing

## Files

- `docker-compose.yml` and `Dockerfile` - start SQL Server, PostgreSQL and Airflow
- `dags/adventureworks_full_etl.py` - the Airflow DAG
- `dags/sql_queries.py` - the SQL used by the DAG
- `sql/01_create_warehouse.sql` - creates the warehouse tables
- `sql/02_reset_warehouse.sql` - empties all tables
- `sql/03_verification_queries.sql` - queries to check the results
- `sql/restore_source_1.sql` and `sql/restore_source_2.sql` - restore the two backups in SQL Server

The `.bak` files are not included because they are too big for GitHub.

## How to run

1. Make a `backups` folder and put `AW_Source_1.bak` and `AW_Source_2.bak` inside.
2. Start the containers:
   ```
   docker compose up -d --build
   ```
3. Restore the first backup:
   ```
   docker exec -it aw-sqlserver /opt/mssql-tools18/bin/sqlcmd -S localhost -U sa -P "Adv3ntureW0rks" -C -i /sql/restore_source_1.sql
   ```
4. Create the warehouse tables:
   ```
   docker exec -it aw-postgres-dw psql -U dw_user -d adventureworks_dw -f /sql/01_create_warehouse.sql
   ```
5. Open Airflow at http://localhost:8080 and trigger `adventureworks_full_etl`. The username is `admin`. To get the password:
   ```
   docker exec aw-airflow cat /opt/airflow/standalone_admin_password.txt
   ```
6. Restore the second backup, then trigger the DAG again:
   ```
   docker exec -it aw-sqlserver /opt/mssql-tools18/bin/sqlcmd -S localhost -U sa -P "Adv3ntureW0rks" -C -i /sql/restore_source_2.sql
   ```
7. Open `sql/03_verification_queries.sql` in DBeaver and run the queries (localhost, port 5433, database `adventureworks_dw`, user `dw_user`, password `dw_pass`).