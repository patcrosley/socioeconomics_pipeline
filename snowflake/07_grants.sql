USE ROLE sysadmin;

GRANT USAGE ON WAREHOUSE socio_wh TO ROLE socio_loader;
GRANT USAGE ON WAREHOUSE socio_wh TO ROLE socio_transformer;
GRANT USAGE ON WAREHOUSE socio_wh TO ROLE socio_reporter;

GRANT USAGE ON DATABASE socio_dev TO ROLE socio_loader;
GRANT USAGE ON DATABASE socio_dev TO ROLE socio_transformer;
GRANT USAGE ON DATABASE socio_dev TO ROLE socio_reporter;
GRANT CREATE SCHEMA ON DATABASE socio_dev TO ROLE socio_transformer;

GRANT USAGE ON SCHEMA socio_dev.raw TO ROLE socio_loader;
GRANT USAGE ON SCHEMA socio_dev.raw TO ROLE socio_transformer;

GRANT INSERT, SELECT ON ALL TABLES IN SCHEMA socio_dev.raw TO ROLE socio_loader;
GRANT INSERT, SELECT ON FUTURE TABLES IN SCHEMA socio_dev.raw TO ROLE socio_loader;

GRANT SELECT ON ALL TABLES IN SCHEMA socio_dev.raw TO ROLE socio_transformer;
GRANT SELECT ON FUTURE TABLES IN SCHEMA socio_dev.raw TO ROLE socio_transformer;

GRANT USAGE, CREATE TABLE, CREATE VIEW ON SCHEMA socio_dev.staging TO ROLE socio_transformer;
GRANT USAGE, CREATE TABLE, CREATE VIEW ON SCHEMA socio_dev.intermediate TO ROLE socio_transformer;
GRANT USAGE, CREATE TABLE, CREATE VIEW ON SCHEMA socio_dev.marts TO ROLE socio_transformer;

GRANT USAGE ON SCHEMA socio_dev.marts TO ROLE socio_reporter;
GRANT SELECT ON ALL TABLES IN SCHEMA socio_dev.marts TO ROLE socio_reporter;
GRANT SELECT ON FUTURE TABLES IN SCHEMA socio_dev.marts TO ROLE socio_reporter;
GRANT SELECT ON ALL VIEWS IN SCHEMA socio_dev.marts TO ROLE socio_reporter;
GRANT SELECT ON FUTURE VIEWS IN SCHEMA socio_dev.marts TO ROLE socio_reporter;
