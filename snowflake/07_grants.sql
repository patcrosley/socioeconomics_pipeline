USE ROLE sysadmin;

GRANT USAGE ON WAREHOUSE socio_wh TO ROLE socio_loader;
GRANT USAGE ON WAREHOUSE socio_wh TO ROLE socio_transformer;
GRANT USAGE ON WAREHOUSE socio_wh TO ROLE socio_reporter;

GRANT USAGE ON DATABASE {{ db }} TO ROLE socio_loader;
GRANT USAGE ON DATABASE {{ db }} TO ROLE socio_transformer;
GRANT USAGE ON DATABASE {{ db }} TO ROLE socio_reporter;
GRANT CREATE SCHEMA ON DATABASE {{ db }} TO ROLE socio_transformer;

GRANT USAGE ON SCHEMA {{ db }}.raw TO ROLE socio_loader;
GRANT USAGE ON SCHEMA {{ db }}.raw TO ROLE socio_transformer;

GRANT INSERT, SELECT ON ALL TABLES IN SCHEMA {{ db }}.raw TO ROLE socio_loader;
GRANT INSERT, SELECT ON FUTURE TABLES IN SCHEMA {{ db }}.raw TO ROLE socio_loader;

GRANT USAGE ON ALL STAGES IN SCHEMA {{ db }}.raw TO ROLE socio_loader;
GRANT USAGE ON FUTURE STAGES IN SCHEMA {{ db }}.raw TO ROLE socio_loader;
GRANT USAGE ON ALL FILE FORMATS IN SCHEMA {{ db }}.raw TO ROLE socio_loader;
GRANT USAGE ON FUTURE FILE FORMATS IN SCHEMA {{ db }}.raw TO ROLE socio_loader;

GRANT SELECT ON ALL TABLES IN SCHEMA {{ db }}.raw TO ROLE socio_transformer;
GRANT SELECT ON FUTURE TABLES IN SCHEMA {{ db }}.raw TO ROLE socio_transformer;

GRANT USAGE, CREATE TABLE, CREATE VIEW ON SCHEMA {{ db }}.staging TO ROLE socio_transformer;
GRANT USAGE, CREATE TABLE, CREATE VIEW ON SCHEMA {{ db }}.intermediate TO ROLE socio_transformer;
GRANT USAGE, CREATE TABLE, CREATE VIEW ON SCHEMA {{ db }}.marts TO ROLE socio_transformer;

GRANT USAGE ON SCHEMA {{ db }}.marts TO ROLE socio_reporter;
GRANT SELECT ON ALL TABLES IN SCHEMA {{ db }}.marts TO ROLE socio_reporter;
GRANT SELECT ON FUTURE TABLES IN SCHEMA {{ db }}.marts TO ROLE socio_reporter;
GRANT SELECT ON ALL VIEWS IN SCHEMA {{ db }}.marts TO ROLE socio_reporter;
GRANT SELECT ON FUTURE VIEWS IN SCHEMA {{ db }}.marts TO ROLE socio_reporter;
