\pset pager off
CREATE EXTENSION IF NOT EXISTS postgis;
SELECT version(), postgis_full_version();

CREATE TEMP TABLE inputs (name text PRIMARY KEY, g geometry);
INSERT INTO inputs VALUES
 ('xy', ST_SetSRID(ST_MakePoint(100, 200), 2056)),
 ('xyz', ST_SetSRID(ST_MakePoint(100, 200, 450), 2056)),
 ('nan_z', ST_SetSRID(ST_MakePoint(100, 200, 'NaN'::float8), 2056)),
 ('nan_line', ST_SetSRID(ST_MakeLine(
     ST_MakePoint(100, 200, 'NaN'::float8), ST_MakePoint(120, 240, 450)), 2056));

CREATE TEMP TABLE cases (
  id text PRIMARY KEY, kind text, input_name text, expr text,
  expected_x float8, expected_y float8, expected_z float8, expected_dims integer
);
INSERT INTO cases VALUES
 ('C01', 'control', 'xy', 'ST_Translate(g,10,-20)', 110,180,NULL,2),
 ('C02', 'control', 'xyz', 'ST_Translate(g,10,-20)', 110,180,450,3),
 ('C03', 'control', 'nan_z', 'g', 100,200,'NaN',3),
 ('C04', 'control', 'xy', 'ST_Affine(g,1,0,0,1,10,-20)', 110,180,NULL,2),
 ('C05', 'control', 'xyz', 'ST_Affine(g,1,0,0,1,10,-20)', 110,180,450,3),
 ('C06', 'control', 'xy', 'ST_Rotate(g,pi()/2)', -200,100,NULL,2),
 ('C07', 'control', 'xyz', 'ST_Rotate(g,pi()/2)', -200,100,450,3),
 ('C08', 'control', 'nan_z',
  'ST_SetSRID(ST_MakePoint(ST_X(ST_Translate(ST_MakePoint(ST_X(g),ST_Y(g)),10,-20)),ST_Y(ST_Translate(ST_MakePoint(ST_X(g),ST_Y(g)),10,-20)),ST_Z(g)),ST_SRID(g))',
  110,180,'NaN',3),
 ('C09', 'control', 'nan_line', 'ST_PointN(g,2)', 120,240,450,3),
 ('N01', 'candidate', 'nan_z', 'ST_Translate(g,10,-20)', 110,180,'NaN',3),
 ('N02', 'candidate', 'nan_z', 'ST_Translate(g,10,-20,0)', 110,180,'NaN',3),
 ('N03', 'candidate', 'nan_z', 'ST_Affine(g,1,0,0,1,10,-20)', 110,180,'NaN',3),
 ('N04', 'candidate', 'nan_z', 'ST_Affine(g,1,0,0,0,1,0,0,0,1,10,-20,0)', 110,180,'NaN',3),
 ('N05', 'candidate', 'nan_z', 'ST_Rotate(g,pi()/2)', -200,100,'NaN',3),
 ('N06', 'candidate', 'nan_line', 'ST_PointN(ST_Translate(g,10,-20),1)', 110,180,'NaN',3),
 ('N07', 'candidate', 'nan_line', 'ST_PointN(ST_Translate(g,10,-20),2)', 130,220,450,3),
 ('N08', 'candidate', 'nan_line', 'ST_PointN(ST_Rotate(g,pi()/2),1)', -200,100,'NaN',3),
 ('N09', 'candidate', 'nan_z', 'ST_Affine(g,1,0,1,0,1,0,0,0,1,0,0,0)', 'NaN',200,'NaN',3);

CREATE TEMP TABLE results (
  id text, kind text, status text, actual text, expected text, detail text
);

CREATE FUNCTION pg_temp.coord_matches(actual float8, expected float8)
RETURNS boolean LANGUAGE sql AS $$
 SELECT CASE WHEN expected IS NULL THEN actual IS NULL
             WHEN expected = 'NaN'::float8 THEN actual IS NOT DISTINCT FROM expected
             ELSE actual IS NOT NULL AND abs(actual - expected) < 1e-9 END
$$;

DO $$
DECLARE
 c record;
 p geometry;
 ok boolean;
 expected text;
BEGIN
 FOR c IN SELECT * FROM cases ORDER BY id LOOP
   expected := format('x=%s y=%s z=%s dims=%s srid=2056',
     c.expected_x,c.expected_y,coalesce(c.expected_z::text,'NULL'),c.expected_dims);
   BEGIN
     EXECUTE format('SELECT %s FROM inputs WHERE name = $1', c.expr)
        INTO STRICT p USING c.input_name;
     ok := pg_temp.coord_matches(ST_X(p),c.expected_x)
       AND pg_temp.coord_matches(ST_Y(p),c.expected_y)
       AND pg_temp.coord_matches(ST_Z(p),c.expected_z)
       AND ST_NDims(p) = c.expected_dims AND ST_SRID(p) = 2056;
     INSERT INTO results VALUES (c.id,c.kind,
       CASE WHEN ok IS TRUE THEN 'PASS' ELSE 'FAIL' END,
       ST_AsEWKT(p),expected,c.expr);
   EXCEPTION WHEN OTHERS THEN
     INSERT INTO results VALUES (c.id,c.kind,'ERROR',NULL,expected,SQLSTATE || ': ' || SQLERRM);
   END;
 END LOOP;
END $$;

SELECT * FROM results ORDER BY id;
SELECT kind,status,count(*) FROM results GROUP BY kind,status ORDER BY kind,status;
SELECT count(*) AS total, count(*) FILTER (WHERE status='PASS') AS passed,
       count(*) FILTER (WHERE status='FAIL') AS failed,
       count(*) FILTER (WHERE status='ERROR') AS errors FROM results;
SELECT EXISTS(SELECT 1 FROM results WHERE status <> 'PASS') AS has_failures \gset
\if :has_failures
DO $$ BEGIN RAISE EXCEPTION 'One or more research assertions failed; inspect per-case results above'; END $$;
\endif
