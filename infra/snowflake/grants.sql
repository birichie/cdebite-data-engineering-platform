use role securityadmin;

-- dbt reads the tables loaded by Airflow.
grant select on future tables in schema CDEBITE_DEV.LANDING to role CDEBITE_TRANSFORMER;
grant select on all tables in schema CDEBITE_DEV.LANDING to role CDEBITE_TRANSFORMER;

-- Analysts read the tables built by dbt.
grant select on future tables in schema CDEBITE_DEV.GOLD to role CDEBITE_ANALYST;
grant select on all tables in schema CDEBITE_DEV.GOLD to role CDEBITE_ANALYST;
