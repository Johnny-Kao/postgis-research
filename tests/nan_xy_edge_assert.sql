\set ON_ERROR_STOP on
-- Reuse GC-02 inputs; diagnostic timing is not used for paired comparison.
\ir nan_xy_edges.sql
CREATE FUNCTION pg_temp.coord_key(v float8) RETURNS text LANGUAGE sql AS $$
 SELECT CASE WHEN v IS NULL THEN 'NULL'
             WHEN v = 0::float8 THEN encode(float8send(v),'hex')
             ELSE v::text END
$$;
CREATE TEMP TABLE edge_expected (id text PRIMARY KEY, baseline text[], a text[], b text[]);
INSERT INTO edge_expected VALUES
 ('E01-infinity-z-zero',ARRAY['NaN','NaN','Infinity'],ARRAY['110','180','Infinity'],ARRAY['NaN','NaN','Infinity']),
 ('E02-infinity-z-nonzero',ARRAY['Infinity','NaN','Infinity'],ARRAY['Infinity','200','Infinity'],ARRAY['Infinity','NaN','Infinity']),
 ('E03-nan-x',ARRAY['NaN','NaN','NaN'],ARRAY['NaN','200','450'],ARRAY['NaN','NaN','NaN']),
 ('E04-nan-y',ARRAY['NaN','NaN','NaN'],ARRAY['100','NaN','450'],ARRAY['NaN','NaN','NaN']),
 ('E05-signed-zero',ARRAY['0000000000000000','8000000000000000','8000000000000000'],ARRAY['8000000000000000','0000000000000000','0000000000000000'],ARRAY['0000000000000000','8000000000000000','8000000000000000']),
 ('E06-negative-zero-coefficient',ARRAY['NaN','NaN','NaN'],ARRAY['110','180','NaN'],ARRAY['110','180','NaN']),
 ('E07-finite-general',ARRAY['2611','4862','7113'],ARRAY['2611','4862','7113'],ARRAY['2611','4862','7113']),
 ('E08-nan-z-dependency',ARRAY['NaN','NaN','NaN'],ARRAY['NaN','200','NaN'],ARRAY['NaN','200','NaN']),
 ('E09-nan-z-no-z-dependency',ARRAY['NaN','NaN','NaN'],ARRAY['100','200','5'],ARRAY['100','200','NaN']),
 ('E10-nan-xy-2d',ARRAY['NaN','NaN','NULL'],ARRAY['NaN','200','NULL'],ARRAY['NaN','NaN','NULL']),
 ('E11-signed-zero-isolation',ARRAY['8000000000000000','-2','-3'],ARRAY['8000000000000000','-2','-3'],ARRAY['8000000000000000','-2','-3']);
CREATE TEMP TABLE edge_results AS
 SELECT coalesce(s.id,e.id) AS id,
        ARRAY[pg_temp.coord_key(ST_X(s.out)),pg_temp.coord_key(ST_Y(s.out)),pg_temp.coord_key(ST_Z(s.out))] AS actual,
        CASE :'variant' WHEN 'baseline' THEN e.baseline WHEN 'zero-elision' THEN e.a WHEN 'nan-z-only' THEN e.b END AS expected
 FROM (SELECT id,ST_Affine(g,a,b,c,d,e,f,gc,h,i,xoff,yoff,zoff) AS out FROM edge) s
 FULL JOIN edge_expected e USING (id);
SELECT id,actual,expected,CASE WHEN actual=expected THEN 'PASS' ELSE 'FAIL' END AS status FROM edge_results ORDER BY id;
DO $$ BEGIN
 IF (SELECT count(*) FROM edge_results) <> 11
 OR EXISTS (SELECT 1 FROM edge_results WHERE (actual=expected) IS NOT TRUE)
 THEN RAISE EXCEPTION 'Edge compatibility assertions failed'; END IF;
END $$;
SELECT 'EDGE_ASSERTIONS: 11/11 PASS';
