\set ON_ERROR_STOP on
SET jit=off;
-- Check that the expected module is actually executing in this backend.
SELECT CASE :'variant'
  WHEN 'baseline' THEN ST_X(ST_Translate(ST_MakePoint(100,200,'NaN'::float8),10,-20)) = 'NaN'::float8
  WHEN 'zero-elision' THEN ST_X(ST_Translate(ST_MakePoint(100,200,'Infinity'::float8),10,-20)) = 110
  WHEN 'nan-z-only' THEN ST_X(ST_Translate(ST_MakePoint(100,200,'NaN'::float8),10,-20)) = 110
    AND ST_X(ST_Translate(ST_MakePoint(100,200,'Infinity'::float8),10,-20)) = 'NaN'::float8
  ELSE false END AS correct_module \gset
\if :correct_module
\else
DO $$ BEGIN RAISE EXCEPTION 'Unexpected loaded PostGIS module'; END $$;
\endif
CREATE TEMP TABLE sample(kind text,ms double precision,checksum bigint);
DO $$
DECLARE kind text; expr text; j int; k int; t timestamptz; sz bigint; total bigint;
BEGIN
 FOREACH kind IN ARRAY ARRAY['xy','xyz','mixed','general_xyz'] LOOP
   expr := CASE WHEN kind='general_xyz'
     THEN 'ST_Affine(xyz,1,0.2,0.3,0.4,1,0.6,0.7,0.8,1,$1,-20,5)'
     ELSE format('ST_Translate(%I,$1,-20)',kind) END;
   FOR k IN 0..1 LOOP
     total := 0; t := clock_timestamp();
     FOR j IN 1..20 LOOP
       EXECUTE 'SELECT octet_length(ST_AsEWKB('||expr||')) FROM paired_bench' INTO STRICT sz USING j::float8;
       total := total + sz;
     END LOOP;
     IF k=1 THEN INSERT INTO sample VALUES(kind,extract(epoch FROM clock_timestamp()-t)*1000,total); END IF;
   END LOOP;
 END LOOP;
END $$;
SELECT 'BENCH',kind,round(ms::numeric,3),checksum FROM sample ORDER BY kind;
