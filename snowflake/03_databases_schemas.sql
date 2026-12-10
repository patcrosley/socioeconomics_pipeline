USE ROLE sysadmin;

-- dev is transient (no fail-safe, cheaper storage); prod is permanent
CREATE {% if env == 'dev' %}TRANSIENT {% endif %}DATABASE IF NOT EXISTS {{ db }};

DROP SCHEMA IF EXISTS {{ db }}.public;

CREATE SCHEMA IF NOT EXISTS {{ db }}.raw;
CREATE SCHEMA IF NOT EXISTS {{ db }}.staging;
CREATE SCHEMA IF NOT EXISTS {{ db }}.intermediate;
CREATE SCHEMA IF NOT EXISTS {{ db }}.marts;
