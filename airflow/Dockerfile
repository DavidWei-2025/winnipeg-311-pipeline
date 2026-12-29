# Airflow image for the Winnipeg 311 pipeline.
FROM apache/airflow:3.4.0-python3.12

# The extraction code (extraction/) runs in Airflow's own Python.
# Pinning apache-airflow stops pip from upgrading or downgrading Airflow by accident.
COPY requirements.txt /requirements.txt
RUN pip install --no-cache-dir "apache-airflow==${AIRFLOW_VERSION}" -r /requirements.txt

# dbt gets its own virtual environment, so its dependencies cannot conflict with Airflow's.
RUN python -m venv /home/airflow/dbt-venv \
    && /home/airflow/dbt-venv/bin/pip install --no-cache-dir dbt-core==1.12.8 dbt-postgres==1.11.0
