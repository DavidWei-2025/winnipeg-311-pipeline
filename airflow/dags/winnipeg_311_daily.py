"""Daily Winnipeg 311 pipeline.

Two tasks, the same two steps as `python -m pipeline.run`:
1. export_to_bronze: download the portal's bulk export and add new or changed rows to Bronze.
2. dbt_build: build and test Silver and Gold (the prod target).

The project folder is mounted at /opt/project (see docker-compose.yaml).
"""

from datetime import timedelta

import pendulum
from airflow.providers.standard.operators.bash import BashOperator
from airflow.sdk import DAG

PROJECT_DIR = "/opt/project"
DBT = "/home/airflow/dbt-venv/bin/dbt"  # dbt has its own virtual environment in the image

with DAG(
    dag_id="winnipeg_311_daily",
    description="Load Bronze from the portal, then build and test Silver and Gold with dbt",
    schedule="0 21 * * *",  # every day at 08:00 Winnipeg time
    start_date=pendulum.datetime(2026, 12, 1, tz="America/Winnipeg"),
    catchup=False,  # do not run the days missed before the DAG was turned on
    max_active_runs=1,
    default_args={
        "retries": 1,  # the portal sometimes times out
        "retry_delay": timedelta(minutes=10),
        "do_xcom_push": False,  # the tasks pass no data to each other
    },
    tags=["winnipeg-311"],
) as dag:
    export_to_bronze = BashOperator(
        task_id="export_to_bronze",
        bash_command="python -m extraction.run export",
        cwd=PROJECT_DIR,
        execution_timeout=timedelta(minutes=45),
    )

    dbt_build = BashOperator(
        task_id="dbt_build",
        bash_command=f"{DBT} build --target prod --project-dir w311_dbt --profiles-dir w311_dbt",
        cwd=PROJECT_DIR,
        execution_timeout=timedelta(minutes=45),
        retries=0,  # a failed data test needs a person, not a retry
    )

    export_to_bronze >> dbt_build