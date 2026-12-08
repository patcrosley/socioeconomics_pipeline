USE ROLE sysadmin;

CREATE TRANSIENT DATABASE IF NOT EXISTS socio_dev;

CREATE DATABASE IF NOT EXISTS socio_prod;

DROP SCHEMA IF EXISTS socio_dev.public;
DROP SCHEMA IF EXISTS socio_prod.public;

CREATE SCHEMA IF NOT EXISTS socio_prod.raw;
CREATE SCHEMA IF NOT EXISTS socio_prod.staging;
CREATE SCHEMA IF NOT EXISTS socio_prod.intermediate;
CREATE SCHEMA IF NOT EXISTS socio_prod.marts;

CREATE SCHEMA IF NOT EXISTS socio_dev.raw;
CREATE SCHEMA IF NOT EXISTS socio_dev.staging;
CREATE SCHEMA IF NOT EXISTS socio_dev.intermediate;
CREATE SCHEMA IF NOT EXISTS socio_dev.marts;
