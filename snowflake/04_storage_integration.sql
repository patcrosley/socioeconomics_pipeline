USE ROLE accountadmin;

-- create a storage integration object to allow SF read access to S3
CREATE STORAGE INTEGRATION IF NOT EXISTS socio_sf_s3
TYPE = EXTERNAL_STAGE
STORAGE_PROVIDER = S3
ENABLED = TRUE
STORAGE_AWS_ROLE_ARN = 'arn:aws:iam::381319006221:role/socio-dev-data-SnowflakeReadRole-rrp3DZXH3esz'
STORAGE_ALLOWED_LOCATIONS = (
    's3://socio-dev-raw-381319006221-ap-southeast-1/worldbank',
    's3://socio-dev-raw-381319006221-ap-southeast-1/unhcr'
);

GRANT USAGE ON INTEGRATION socio_sf_s3 TO ROLE sysadmin;
