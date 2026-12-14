\pset pager off
\set ON_ERROR_STOP on
CREATE EXTENSION IF NOT EXISTS postgis;
SELECT version(), postgis_full_version();
CREATE SCHEMA tww_od;
CREATE SCHEMA tww_app;

CREATE TABLE tww_od.wastewater_structure (
  obj_id text PRIMARY KEY, detail_geometry3d_geometry geometry
);
CREATE TABLE tww_od.wastewater_node (
  obj_id text PRIMARY KEY, fk_wastewater_structure text,
  situation3d_geometry geometry(PointZ,2056)
);
CREATE TABLE tww_od.reach_point (
  obj_id text PRIMARY KEY, fk_wastewater_networkelement text,
  situation3d_geometry geometry(PointZ,2056)
);
CREATE TABLE tww_od.reach (
  obj_id text PRIMARY KEY, fk_reach_point_from text, fk_reach_point_to text,
  progression3d_geometry geometry(GeometryZ,2056)
);
CREATE VIEW tww_app.vw_tww_wastewater_node AS SELECT * FROM tww_od.wastewater_node;

CREATE FUNCTION pg_temp.pointz(x float8,y float8,z float8)
RETURNS geometry LANGUAGE sql IMMUTABLE AS
$$ SELECT ST_SetSRID(ST_MakePoint(x,y,z),2056) $$;
CREATE FUNCTION pg_temp.matches(g geometry,x float8,y float8,z float8)
RETURNS boolean LANGUAGE sql AS
$$ SELECT COALESCE(abs(ST_X(g)-x)<1e-9 AND abs(ST_Y(g)-y)<1e-9
     AND ST_Z(g) IS NOT DISTINCT FROM z AND ST_SRID(g)=2056 AND ST_NDims(g)=3,false) $$;

CREATE TEMP TABLE observations(id text PRIMARY KEY, status text, actual text);
-- Keep tests independent and retain SQL exceptions as evidence.
CREATE FUNCTION pg_temp.record(id text, query text)
RETURNS void LANGUAGE plpgsql AS $$
DECLARE ok boolean; actual text;
BEGIN
  EXECUTE query INTO STRICT ok,actual;
  INSERT INTO observations VALUES(id,CASE WHEN ok IS NULL THEN 'OBSERVED' WHEN ok THEN 'PASS' ELSE 'FAIL' END,actual);
EXCEPTION WHEN OTHERS THEN
  INSERT INTO observations VALUES(id,'ERROR',SQLSTATE||': '||SQLERRM);
END $$;

CREATE TEMP VIEW sample AS SELECT pg_temp.pointz(100,200,'NaN') AS p,
 ST_MakeLine(pg_temp.pointz(100,200,'NaN'),pg_temp.pointz(120,240,450)) AS l;
SELECT pg_temp.record('A01-translate', 'SELECT pg_temp.matches(ST_Translate(p,10,-20),110,180,''NaN''),ST_AsEWKT(ST_Translate(p,10,-20)) FROM sample');
SELECT pg_temp.record('A02-legacy-workaround', 'SELECT pg_temp.matches(q,110,180,''NaN''),ST_AsEWKT(q) FROM (SELECT pg_temp.pointz(ST_X(ST_Translate(ST_MakePoint(ST_X(p),ST_Y(p)),10,-20)),ST_Y(ST_Translate(ST_MakePoint(ST_X(p),ST_Y(p)),10,-20)),ST_Z(p)) q FROM sample) s');
SELECT pg_temp.record('A03-affine', 'SELECT pg_temp.matches(ST_Affine(p,1,0,0,1,10,-20),110,180,''NaN''),ST_AsEWKT(ST_Affine(p,1,0,0,1,10,-20)) FROM sample');
SELECT pg_temp.record('A04-rotate', 'SELECT pg_temp.matches(ST_Rotate(p,pi()/2),-200,100,''NaN''),ST_AsEWKT(ST_Rotate(p,pi()/2)) FROM sample');
SELECT pg_temp.record('A05-line-translate', 'SELECT pg_temp.matches(ST_StartPoint(q),110,180,''NaN'') AND pg_temp.matches(ST_EndPoint(q),130,220,450),ST_AsEWKT(q) FROM (SELECT ST_Translate(l,10,-20) q FROM sample) s');
SELECT pg_temp.record('A06-scale', 'SELECT pg_temp.matches(ST_Scale(p,2,3),200,600,''NaN''),ST_AsEWKT(ST_Scale(p,2,3)) FROM sample');
SELECT pg_temp.record('B01-equals-moved', 'SELECT NOT ST_Equals(p,pg_temp.pointz(110,180,''NaN'')),ST_Equals(p,pg_temp.pointz(110,180,''NaN''))::text FROM sample');
SELECT pg_temp.record('B02-equals-same', 'SELECT ST_Equals(p,pg_temp.pointz(100,200,''NaN'')),ST_Equals(p,pg_temp.pointz(100,200,''NaN''))::text FROM sample');
SELECT pg_temp.record('B03-setpoint', 'SELECT pg_temp.matches(ST_StartPoint(q),110,180,''NaN'') AND pg_temp.matches(ST_EndPoint(q),120,240,450),ST_AsEWKT(q) FROM (SELECT ST_SetPoint(l,0,pg_temp.pointz(110,180,''NaN'')) q FROM sample) s');
SELECT pg_temp.record('B04-curve-roundtrip', 'SELECT pg_temp.matches(ST_StartPoint(q),100,200,''NaN'') AND pg_temp.matches(ST_EndPoint(q),120,240,450),ST_AsEWKT(q) FROM (SELECT ST_CurveToLine(ST_ForceCurve(l)) q FROM sample) s');
SELECT pg_temp.record('B05-2d-distance', 'SELECT ST_Distance(p,pg_temp.pointz(103,204,''NaN''))=5,ST_Distance(p,pg_temp.pointz(103,204,''NaN''))::text FROM sample');
SELECT pg_temp.record('B06-length', 'SELECT abs(ST_Length(l)-sqrt(2000.0))<1e-9,ST_Length(l)::text FROM sample');
SELECT pg_temp.record('B07-3d-distance-observation', 'SELECT NULL::boolean,ST_3DDistance(p,pg_temp.pointz(103,204,450))::text FROM sample');
SELECT pg_temp.record('B08-transform-observation', 'SELECT NULL::boolean,ST_AsEWKT(ST_Transform(pg_temp.pointz(2600000,1200000,''NaN''),4326))');
SELECT pg_temp.record('B09-validity', 'SELECT ST_IsValid(l),ST_IsValid(l)::text FROM sample');

-- Run both unmodified TEKSI trigger bodies with a minimal fixture schema.
-- The generated column-update fragments are represented by a simple equivalent node update;
-- this is a targeted trigger test, not a complete TEKSI/QGIS installation.
\i results/teksi-main-trigger.sql
INSERT INTO tww_od.wastewater_structure VALUES ('no-detail',NULL),('detail',pg_temp.pointz(100,200,450));
INSERT INTO tww_od.wastewater_node
SELECT id,id,pg_temp.pointz(100,200,'NaN') FROM (VALUES ('no-detail'),('detail')) t(id);
INSERT INTO tww_od.reach_point
SELECT id,id,pg_temp.pointz(100,200,'NaN') FROM (VALUES ('no-detail'),('detail')) t(id);
INSERT INTO tww_od.reach
SELECT id||'-out',id,NULL,ST_MakeLine(pg_temp.pointz(100,200,'NaN'),pg_temp.pointz(120,240,450))
FROM (VALUES ('no-detail'),('detail')) t(id)
UNION ALL
SELECT id||'-in',NULL,id,ST_MakeLine(pg_temp.pointz(80,160,450),pg_temp.pointz(100,200,'NaN'))
FROM (VALUES ('no-detail'),('detail')) t(id);

CREATE FUNCTION pg_temp.try_move(case_id text, node_id text)
RETURNS void LANGUAGE plpgsql AS $$
BEGIN
  UPDATE tww_app.vw_tww_wastewater_node
    SET situation3d_geometry=pg_temp.pointz(110,180,'NaN') WHERE obj_id=node_id;
  INSERT INTO observations VALUES(case_id,'PASS','UPDATE completed');
EXCEPTION WHEN OTHERS THEN
  INSERT INTO observations VALUES(case_id,'ERROR',SQLSTATE||': '||SQLERRM);
END $$;

CREATE FUNCTION pg_temp.verify_move(case_id text,node_id text,move_reaches boolean)
RETURNS void LANGUAGE plpgsql AS $$
DECLARE n geometry; p geometry; outgoing geometry; incoming geometry; x float8; y float8;
BEGIN
 SELECT situation3d_geometry INTO STRICT n FROM tww_od.wastewater_node WHERE obj_id=node_id;
 SELECT situation3d_geometry INTO STRICT p FROM tww_od.reach_point WHERE obj_id=node_id;
 SELECT ST_CurveToLine(progression3d_geometry) INTO STRICT outgoing FROM tww_od.reach WHERE obj_id=node_id||'-out';
 SELECT ST_CurveToLine(progression3d_geometry) INTO STRICT incoming FROM tww_od.reach WHERE obj_id=node_id||'-in';
 x:=CASE WHEN move_reaches THEN 110 ELSE 100 END; y:=CASE WHEN move_reaches THEN 180 ELSE 200 END;
 INSERT INTO observations VALUES(case_id,
 CASE WHEN pg_temp.matches(n,110,180,'NaN') AND pg_temp.matches(p,x,y,'NaN')
 AND pg_temp.matches(ST_StartPoint(outgoing),x,y,'NaN') AND pg_temp.matches(ST_EndPoint(outgoing),120,240,450)
 AND pg_temp.matches(ST_EndPoint(incoming),x,y,'NaN') AND pg_temp.matches(ST_StartPoint(incoming),80,160,450)
 THEN 'PASS' ELSE 'FAIL' END,
 concat_ws(' | ',ST_AsEWKT(n),ST_AsEWKT(p),ST_AsEWKT(outgoing),ST_AsEWKT(incoming)));
EXCEPTION WHEN OTHERS THEN
 INSERT INTO observations VALUES(case_id,'ERROR',SQLSTATE||': '||SQLERRM);
END $$;

SELECT pg_temp.try_move('C01-main-no-detail-update','no-detail');
SELECT pg_temp.verify_move('C02-main-no-detail-reaches','no-detail',true);
SELECT pg_temp.try_move('C03-main-detail-update','detail');
-- main historically moves reaches even when detail geometry exists.
SELECT pg_temp.verify_move('C04-main-detail-reaches','detail',true);

-- Restore fixtures directly, then install exact #1287 trigger.
UPDATE tww_od.wastewater_node SET situation3d_geometry=pg_temp.pointz(100,200,'NaN');
UPDATE tww_od.reach_point SET situation3d_geometry=pg_temp.pointz(100,200,'NaN');
UPDATE tww_od.reach SET progression3d_geometry=CASE WHEN obj_id LIKE '%-out'
 THEN ST_MakeLine(pg_temp.pointz(100,200,'NaN'),pg_temp.pointz(120,240,450))
 ELSE ST_MakeLine(pg_temp.pointz(80,160,450),pg_temp.pointz(100,200,'NaN')) END;
\i results/teksi-pr-trigger.sql
SELECT pg_temp.try_move('C05-pr-no-detail-update','no-detail');
SELECT pg_temp.verify_move('C06-pr-no-detail-reaches','no-detail',true);
SELECT pg_temp.try_move('C07-pr-detail-update','detail');
SELECT pg_temp.verify_move('C08-pr-detail-reaches','detail',false);

\copy (SELECT * FROM observations ORDER BY id) TO 'results/observations.tsv' WITH (FORMAT CSV, DELIMITER E'\t', HEADER)
SELECT * FROM observations ORDER BY id;
SELECT status,count(*) FROM observations GROUP BY status ORDER BY status;
