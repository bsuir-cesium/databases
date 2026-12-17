\set ON_ERROR_STOP on
\connect bank
\i /schemas/bank.sql
CREATE DATABASE personal;
\connect personal
\i /schemas/personal.sql
