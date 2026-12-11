\set ON_ERROR_STOP on
CREATE EXTENSION IF NOT EXISTS postgis;
CREATE TABLE paired_bench AS SELECT
 ST_MakeLine(ST_MakePoint(n::float8,n::float8*2) ORDER BY n) AS xy,
 ST_MakeLine(ST_MakePoint(n::float8,n::float8*2,n::float8*3) ORDER BY n) AS xyz,
 ST_MakeLine(ST_MakePoint(n::float8,n::float8*2,CASE WHEN n%10=0 THEN 'NaN'::float8 ELSE n::float8*3 END) ORDER BY n) AS mixed
 FROM generate_series(1,100000) n;
ANALYZE paired_bench;
