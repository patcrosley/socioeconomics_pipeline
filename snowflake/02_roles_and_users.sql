USE ROLE securityadmin;

CREATE ROLE IF NOT EXISTS socio_loader
COMMENT = 'Loads raw files from S3 into RAW tables (COPY INTO)';

CREATE ROLE IF NOT EXISTS socio_transformer
COMMENT = 'Runs dbt: reads RAW, builds STAGING, INTERMEDIATE and MARTS';

CREATE ROLE IF NOT EXISTS socio_reporter
COMMENT = 'Read-only access to marts for the dashboard';


GRANT ROLE socio_loader TO ROLE sysadmin;
GRANT ROLE socio_transformer TO ROLE sysadmin;
GRANT ROLE socio_reporter TO ROLE sysadmin;


CREATE USER IF NOT EXISTS svc_airflow
    TYPE = service
    DEFAULT_ROLE = socio_loader
    DEFAULT_WAREHOUSE = socio_wh
    RSA_PUBLIC_KEY
    = 'MIIBIjANBgkqhkiG9w0BAQEFAAOCAQ8AMIIBCgKCAQEAkUOmqBmCEGftsA4JQwQR33UPUxnxqsWW/FbCLj/06/FqHcIFaW5j0Xm3EtuI4HToglE5XWZ0cZrcBCIs22TghnsYV9/qADRWdK2fs0smRx1FdNEoe20/qFaQYtK2nRoxx802NY3x3yStX2bEIvhV2xsbztnvS1U1+ih+ZBHIHzhg5LUVJhNmRa6Z3WSCcImOoh06fVp9Qyk9zwZst6CO+rsHJYzsDAesyrmQ7TeJ0F+8ggHrLd9MQJFUKg3/mJofFdtQFb4u8vTXWW6kdJ1Tw74fm98Bz1bPxPZQ+GdjDfWGhBefS0VD5YNfxJ06nwnVLbJp89BIIABe/rqu3IMCXQIDAQAB' -- noqa: LT05
    COMMENT = 'Airflow: loads raw data and runs dbt';

CREATE USER IF NOT EXISTS svc_dbt
    TYPE = service
    DEFAULT_ROLE = socio_transformer
    DEFAULT_WAREHOUSE = socio_wh
    RSA_PUBLIC_KEY
    = 'MIIBIjANBgkqhkiG9w0BAQEFAAOCAQ8AMIIBCgKCAQEA8QEV7jny4svn2VG5qM1JbSwQirun5+wulHRkbJZgwZyssuthHFJhrN708VXC4Bje+1xikMLNuJERpJH1e80KB2cpuCyRrQspVyNF6P4pbaxhBXc8ETYV30ijEJHb3UaZipD48fwr8qIBqo8P947Q+bevCEEVvdIgiZ9cV2OH3HeJuvvzMLMr4l1gbWPSsX+XL5qcYaRlV74VlaP+Boq88iNPTePRHLpYYc0P8mXbQrGOfV0F8I6BmBIwvPOzh40SXsR6OMr7IigL4IiuVeB/o+/VP5EXK9CWnipATIkBTq+Y3Gi4OPs+/fYy/Q/OGHv0rEUvdkYDtF09br5oTb1qqQIDAQAB' -- noqa: LT05
    COMMENT = 'dbt runs from CI and local development';

CREATE USER IF NOT EXISTS svc_dashboard
    TYPE = service
    DEFAULT_ROLE = socio_reporter
    DEFAULT_WAREHOUSE = socio_wh
    RSA_PUBLIC_KEY
    = 'MIIBIjANBgkqhkiG9w0BAQEFAAOCAQ8AMIIBCgKCAQEAz0lCQjxnO0tl9CgCR5xN+/1Mhxi5Ayp8ydFKtseEhr/PKJxODiQu4AS1UaMT5OCGSyYBquYBQ1PwlEn6L8nTzmWWK8jMCxk1z6XnO8oVlefAu6g7KFjLV7YfV80d1GKJOet4J2j/RVzxeAlFQTaTlNkNVSKl/psG10NvGSlE6jrPfZcD5qkt8vUjWEAvM7VoYgJ4CJ7LXN97gQ5lqHs8zbXr4j8gjG1+GhTZrz2setw44lf6nUE2jnSbgKr0C9npra5mN7QltUkoKuvE9JrWeddE68kbWZG0LuieuvARX8iKDtJqcoBxktItaKEDeNzL5OPgi7WOCHGnztXYiQjKYQIDAQAB' -- noqa: LT05
    COMMENT = 'Streamlit dashboard, read-only';


GRANT ROLE socio_loader TO USER svc_airflow;
GRANT ROLE socio_transformer TO USER svc_airflow;
GRANT ROLE socio_transformer TO USER svc_dbt;
GRANT ROLE socio_reporter TO USER svc_dashboard;

GRANT ROLE socio_loader TO USER admin;
GRANT ROLE socio_transformer TO USER admin;
GRANT ROLE socio_reporter TO USER admin;

USE ROLE sysadmin;
