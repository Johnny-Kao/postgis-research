\pset pager off
-- Report exact finite/signed-zero/Infinity behavior without imposing a new global contract.
CREATE TEMP TABLE edge (id text, g geometry, a float8,b float8,c float8,d float8,e float8,f float8,gc float8,h float8,i float8,xoff float8,yoff float8,zoff float8);
INSERT INTO edge VALUES
 ('E01-infinity-z-zero',ST_MakePoint(100,200,'Infinity'::float8),1,0,0,0,1,0,0,0,1,10,-20,0),
 ('E02-infinity-z-nonzero',ST_MakePoint(100,200,'Infinity'::float8),1,0,1,0,1,0,0,0,1,0,0,0),
 ('E03-nan-x',ST_MakePoint('NaN'::float8,200,450),1,0,0,0,1,0,0,0,1,0,0,0),
 ('E04-nan-y',ST_MakePoint(100,'NaN'::float8,450),1,0,0,0,1,0,0,0,1,0,0,0),
 ('E05-signed-zero',ST_MakePoint('-0'::float8,'-0'::float8,'-0'::float8),1,'-0',0,0,1,0,0,0,1,'-0','-0','-0'),
 ('E06-negative-zero-coefficient',ST_MakePoint(100,200,'NaN'::float8),1,0,'-0',0,1,'-0',0,0,1,10,-20,0),
 ('E07-finite-general',ST_MakePoint(100,200,450),2,3,4,5,6,7,8,9,10,11,12,13),
 ('E08-nan-z-dependency',ST_MakePoint(100,200,'NaN'::float8),1,0,1,0,1,0,0,0,1,0,0,0),
 ('E09-nan-z-no-z-dependency',ST_MakePoint(100,200,'NaN'::float8),1,0,0,0,1,0,0,0,0,0,0,5),
 ('E10-nan-xy-2d',ST_MakePoint('NaN'::float8,200),1,0,0,0,1,0,0,0,1,0,0,0),
 ('E11-signed-zero-isolation',ST_MakePoint('-0'::float8,-2,-3),1,0,0,0,1,0,0,0,1,'-0','-0','-0');
SELECT id, ST_AsEWKT(out), encode(float8send(ST_X(out)),'hex') AS x_bits,
 encode(float8send(ST_Y(out)),'hex') AS y_bits,
 encode(float8send(ST_Z(out)),'hex') AS z_bits
FROM (SELECT id, ST_Affine(g,a,b,c,d,e,f,gc,h,i,xoff,yoff,zoff) AS out FROM edge) s ORDER BY id;

-- Large deterministic finite inputs. Compare 2D/3D separately; timing is descriptive.
CREATE TEMP TABLE bench AS SELECT
 ST_MakeLine(ST_MakePoint(n::float8, n::float8*2) ORDER BY n) AS xy,
 ST_MakeLine(ST_MakePoint(n::float8, n::float8*2, n::float8*3) ORDER BY n) AS xyz,
 ST_MakeLine(ST_MakePoint(n::float8,n::float8*2,CASE WHEN n%10=0 THEN 'NaN'::float8 ELSE n::float8*3 END) ORDER BY n) AS mixed
 FROM generate_series(1,100000) n;
CREATE TEMP TABLE timings(kind text, trial int, ms float8, checksum bigint);
DO $$
DECLARE col text; k int; j int; started timestamptz; result bigint; total bigint;
BEGIN
 FOREACH col IN ARRAY ARRAY['xy','xyz','mixed'] LOOP
  FOR k IN 0..7 LOOP
   total := 0; started := clock_timestamp();
   FOR j IN 1..20 LOOP
    EXECUTE format('SELECT octet_length(ST_AsEWKB(ST_Translate(%I,$1,-20))) FROM bench',col) INTO result USING j::float8;
    total := total + result;
   END LOOP;
   IF k>0 THEN INSERT INTO timings VALUES (col,k,extract(epoch FROM clock_timestamp()-started)*1000,total); END IF;
  END LOOP;
 END LOOP;
END $$;
SELECT kind,trial,round(ms::numeric,3) AS ms,checksum FROM timings ORDER BY kind,trial;
SELECT kind,round(percentile_cont(0.5) WITHIN GROUP (ORDER BY ms)::numeric,3) AS median_ms FROM timings GROUP BY kind ORDER BY kind;
