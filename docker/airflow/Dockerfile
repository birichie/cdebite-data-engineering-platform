FROM apache/airflow:slim-3.4.1-python3.12

ENV DBT_VENV=/home/airflow/dbt-venv

COPY requirements.txt /tmp/requirements.txt

RUN pip install --no-cache-dir \
    "apache-airflow==${AIRFLOW_VERSION}" \
    -r /tmp/requirements.txt \
    --constraint "https://raw.githubusercontent.com/apache/airflow/constraints-${AIRFLOW_VERSION}/constraints-3.12.txt"

COPY requirements-dbt.txt /tmp/requirements-dbt.txt

RUN python -m venv ${DBT_VENV} \
    && ${DBT_VENV}/bin/pip install --no-cache-dir -r /tmp/requirements-dbt.txt \
    && ${DBT_VENV}/bin/pip check \
    && ${DBT_VENV}/bin/dbt --version

COPY release/ /opt/release/
