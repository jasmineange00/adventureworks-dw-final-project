FROM apache/airflow:2.10.5-python3.11

RUN pip install --no-cache-dir \
    "apache-airflow==2.10.5" \
    apache-airflow-providers-microsoft-mssql \
    apache-airflow-providers-postgres \
    --constraint "https://raw.githubusercontent.com/apache/airflow/constraints-2.10.5/constraints-3.11.txt"
