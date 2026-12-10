USE ROLE sysadmin;

CREATE OR REPLACE FILE FORMAT {{ db }}.raw.json_ff
    TYPE = JSON
    COMPRESSION = AUTO
    STRIP_OUTER_ARRAY = FALSE
    STRIP_NULL_VALUES = FALSE;

-- PROD and DEV environments will use the same bucket. Unfortunate naming.
CREATE OR REPLACE STAGE {{ db }}.raw.s3_worldbank_stage
    STORAGE_INTEGRATION = socio_sf_s3
    URL = 's3://socio-dev-raw-381319006221-ap-southeast-1/worldbank/'
    FILE_FORMAT = (FORMAT_NAME = '{{ db }}.raw.json_ff');

CREATE OR REPLACE STAGE {{ db }}.raw.s3_unhcr_stage
    STORAGE_INTEGRATION = socio_sf_s3
    URL = 's3://socio-dev-raw-381319006221-ap-southeast-1/unhcr/'
    FILE_FORMAT = (FORMAT_NAME = '{{ db }}.raw.json_ff');
