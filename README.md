# AdventureWorks Data Warehouse – SCD Type 2 ETL (DW1 Final Project)

By: <Partner A name>, <Partner B name>
Pangasinan State University – Urdaneta City Campus · DW1 Data Warehousing

An Apache Airflow pipeline that extracts AdventureWorks from SQL Server and loads a PostgreSQL star schema.
DimProduct is SCD Type 2 (price history); DimCustomer and DimSalesTerritory are SCD Type 1.
FactSales links each sale to the product version that was valid on its order date.

## Links
- Project report (PDF): <Google Drive link>
- Video demonstration: <Google Drive link>

## Repository structure
| Path | Contents |
|---|---|
| `docker-compose.yml`, `Dockerfile` | SQL Server, PostgreSQL and Airflow containers |
| `dags/adventureworks_full_etl.py` | The Airflow DAG: Python tasks and dependencies (extract → dimensions → fact) |
| `dags/sql_queries.py` | Every SQL statement the DAG runs (extracts, SCD Type 1/2, DimDate, fact load) |
| `sql/01_create_warehouse.sql` | DDL: `stg` and `dw` schemas, dimension and fact tables |
| `sql/02_reset_warehouse.sql` | Empties the warehouse for a clean run |
| `sql/03_verification_queries.sql` | Row counts, SCD history and time-aware join checks (Q1–Q6) |
| `sql/restore_source_1.sql`, `sql/restore_source_2.sql` | Restore AW_Source_1 / AW_Source_2 in SQL Server |
| `backups/` | Put the `.bak` files here (not pushed to GitHub) |
| `docs/` | Report PDF and evidence screenshots |

## How to run
1. Put `AW_Source_1.bak` and `AW_Source_2.bak` in `backups/`
2. `docker compose up -d --build`
3. Restore Source 1:
   `docker exec -it aw-sqlserver /opt/mssql-tools18/bin/sqlcmd -S localhost -U sa -P "Adv3ntureW0rks" -C -i /sql/restore_source_1.sql`
4. Create the warehouse:
   `docker exec -it aw-postgres-dw psql -U dw_user -d adventureworks_dw -f /sql/01_create_warehouse.sql`
5. Open Airflow at http://localhost:8080 (user `admin`, password from
   `docker exec aw-airflow cat /opt/airflow/standalone_admin_password.txt`) and trigger `adventureworks_full_etl`
6. Restore Source 2 (`restore_source_2.sql`) and trigger the DAG again
7. Run `sql/03_verification_queries.sql` to check the results
