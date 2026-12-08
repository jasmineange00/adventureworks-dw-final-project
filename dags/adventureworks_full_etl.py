"""
adventureworks_full_etl
SQL Server (AdventureWorks OLTP) -> PostgreSQL data warehouse
  1. Extract & Stage   : truncate stg tables, copy fresh data from SQL Server
  2. Load Dimensions   : SCD Type 2 (DimProduct), SCD Type 1 (DimCustomer, DimSalesTerritory), DimDate
  3. Load Fact         : FactSales with a time-aware lookup of the product version
"""
import logging
from datetime import datetime

from airflow import DAG
from airflow.operators.python import PythonOperator
from airflow.providers.microsoft.mssql.hooks.mssql import MsSqlHook
from airflow.providers.postgres.hooks.postgres import PostgresHook
from psycopg2.extras import execute_values

# All SQL lives in dags/sql_queries.py
from sql_queries import (
    EXTRACT_PRODUCT_SQL, EXTRACT_CUSTOMER_SQL, EXTRACT_TERRITORY_SQL, EXTRACT_SALES_SQL,
    EFFECTIVE_TS_SQL, SCD2_EXPIRE_SQL, SCD2_INSERT_SQL,
    LOAD_DIM_CUSTOMER_SQL, LOAD_DIM_TERRITORY_SQL, LOAD_DIM_DATE_SQL,
    LOAD_FACT_SALES_SQL,
)

MSSQL_CONN_ID = "mssql_aw"
PG_CONN_ID = "pg_dw"
log = logging.getLogger(__name__)
  
# Python callables
  
def extract_to_staging(source_sql, target_table, columns):
    """Read rows from SQL Server and bulk-insert them into an (emptied) staging table."""
    rows = MsSqlHook(mssql_conn_id=MSSQL_CONN_ID).get_records(source_sql)
    conn = PostgresHook(postgres_conn_id=PG_CONN_ID).get_conn()
    try:
        with conn:                      # one transaction: commit on success, rollback on error
            with conn.cursor() as cur:
                cur.execute(f"TRUNCATE TABLE {target_table};")
                if rows:
                    execute_values(
                        cur,
                        f"INSERT INTO {target_table} ({', '.join(columns)}) VALUES %s",
                        rows,
                        page_size=5000,
                    )
    finally:
        conn.close()
    log.info("Extracted %s rows into %s", len(rows), target_table)
    return len(rows)

def run_pg(sql, label):
    """Run one SQL statement in PostgreSQL and log how many rows it touched."""
    conn = PostgresHook(postgres_conn_id=PG_CONN_ID).get_conn()
    try:
        with conn:
            with conn.cursor() as cur:
                cur.execute(sql)
                log.info("%s: %s rows affected", label, cur.rowcount)
    finally:
        conn.close()

def load_dim_product():
    """SCD Type 2: expire changed rows, then insert new versions / new products."""
    conn = PostgresHook(postgres_conn_id=PG_CONN_ID).get_conn()
    try:
        with conn:
            with conn.cursor() as cur:
                cur.execute(EFFECTIVE_TS_SQL)
                eff = cur.fetchone()[0]
                log.info("Price changes in this run take effect from %s", eff)

                cur.execute(SCD2_EXPIRE_SQL, {"eff": eff})
                log.info("Expired %s old product versions", cur.rowcount)

                cur.execute(SCD2_INSERT_SQL, {"eff": eff})
                log.info("Inserted %s rows (new versions + brand-new products)", cur.rowcount)
    finally:
        conn.close()

def load_fact_sales():
    """Truncate & reload FactSales, then warn if any staged sales line found no dimension match."""
    conn = PostgresHook(postgres_conn_id=PG_CONN_ID).get_conn()
    try:
        with conn:
            with conn.cursor() as cur:
                cur.execute("TRUNCATE TABLE dw.FactSales RESTART IDENTITY;")
                cur.execute(LOAD_FACT_SALES_SQL)
                inserted = cur.rowcount
                cur.execute("SELECT COUNT(*) FROM stg.Sales_Raw;")
                staged = cur.fetchone()[0]
    finally:
        conn.close()
    log.info("FactSales: %s rows inserted, %s rows staged", inserted, staged)
    if inserted != staged:
        log.warning("%s sales lines were NOT loaded - run the orphan check query (Q5)", staged - inserted)

# DAG definition

with DAG(
    dag_id="adventureworks_full_etl",
    description="AdventureWorks SQL Server -> PostgreSQL DW with SCD Type 2 on products",
    start_date=datetime(2025, 1, 1),
    schedule=None,          # run manually with the Trigger button
    catchup=False,
    tags=["dw1", "final-project", "scd2"],
) as dag:

    # ---- Step 1: Extract & Stage ----
    extract_product = PythonOperator(
        task_id="extract_product",
        python_callable=extract_to_staging,
        op_kwargs={
            "source_sql": EXTRACT_PRODUCT_SQL,
            "target_table": "stg.Product_Raw",
            "columns": ["ProductID", "Name", "ProductNumber", "Color", "StandardCost", "ListPrice", "ModifiedDate"],
        },
    )
    extract_customer = PythonOperator(
        task_id="extract_customer",
        python_callable=extract_to_staging,
        op_kwargs={
            "source_sql": EXTRACT_CUSTOMER_SQL,
            "target_table": "stg.Customer_Raw",
            "columns": ["CustomerID", "PersonID", "StoreID", "TerritoryID", "FirstName", "LastName", "CustomerName"],
        },
    )
    extract_territory = PythonOperator(
        task_id="extract_territory",
        python_callable=extract_to_staging,
        op_kwargs={
            "source_sql": EXTRACT_TERRITORY_SQL,
            "target_table": "stg.Territory_Raw",
            "columns": ["TerritoryID", "Name", "CountryRegionCode", "TerritoryGroup"],
        },
    )
    extract_sales_fact = PythonOperator(
        task_id="extract_sales_fact",
        python_callable=extract_to_staging,
        op_kwargs={
            "source_sql": EXTRACT_SALES_SQL,
            "target_table": "stg.Sales_Raw",
            "columns": ["SalesOrderID", "SalesOrderDetailID", "OrderDate", "CustomerID", "TerritoryID",
                        "ProductID", "OrderQty", "UnitPrice", "UnitPriceDiscount", "LineTotal"],
        },
    )

    # ---- Step 2: Load Dimensions ----
    load_dim_product_task = PythonOperator(
        task_id="load_dim_product",
        python_callable=load_dim_product,
    )
    load_dim_customer = PythonOperator(
        task_id="load_dim_customer",
        python_callable=run_pg,
        op_kwargs={"sql": LOAD_DIM_CUSTOMER_SQL, "label": "DimCustomer upsert"},
    )
    load_dim_territory = PythonOperator(
        task_id="load_dim_territory",
        python_callable=run_pg,
        op_kwargs={"sql": LOAD_DIM_TERRITORY_SQL, "label": "DimSalesTerritory upsert"},
    )
    load_dim_date = PythonOperator(
        task_id="load_dim_date",
        python_callable=run_pg,
        op_kwargs={"sql": LOAD_DIM_DATE_SQL, "label": "DimDate insert"},
    )

    # ---- Step 3: Load Fact ----
    load_fact_sales_task = PythonOperator(
        task_id="load_fact_sales",
        python_callable=load_fact_sales,
    )

    # ---- Dependencies ----
    extract_product >> load_dim_product_task
    extract_customer >> load_dim_customer
    extract_territory >> load_dim_territory
    extract_sales_fact >> load_dim_date
    [load_dim_product_task, load_dim_customer, load_dim_territory, load_dim_date] >> load_fact_sales_task