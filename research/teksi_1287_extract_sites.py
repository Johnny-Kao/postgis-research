"""Extract exact TWW workaround expressions and generate differential SQL."""
from pathlib import Path
import re
files = {"vw_tww_wastewater_node":3,"vw_tww_infiltration_installation":5,"vw_tww_wastewater_structure":5,"vw_tww_additional_ws":4}
out = [r"""
\pset pager off
\set ON_ERROR_STOP on
CREATE EXTENSION IF NOT EXISTS postgis;
SELECT postgis_full_version();
CREATE TEMP TABLE site_results(site text, fixture text, legacy text, direct text, legacy_ok boolean, direct_ok boolean, error text);
CREATE FUNCTION pg_temp.match_point(g geometry,x float8,y float8,z float8)
RETURNS boolean LANGUAGE sql AS $$
SELECT COALESCE(GeometryType(g)='POINT' AND ST_NDims(g)=3 AND ST_SRID(g)=2056
 AND abs(ST_X(g)-x)<1e-9 AND abs(ST_Y(g)-y)<1e-9
 AND ST_Z(g) IS NOT DISTINCT FROM z,false)
$$;
CREATE FUNCTION pg_temp.probe(site text,fixture text,sql_text text,x float8,y float8,z float8)
RETURNS void LANGUAGE plpgsql AS $$
DECLARE a geometry; b geometry;
BEGIN
 EXECUTE sql_text INTO STRICT a,b;
 INSERT INTO site_results VALUES(site,fixture,ST_AsEWKT(a),ST_AsEWKT(b),pg_temp.match_point(a,x,y,z),pg_temp.match_point(b,x,y,z),NULL);
EXCEPTION WHEN OTHERS THEN
 INSERT INTO site_results VALUES(site,fixture,NULL,NULL,false,false,SQLSTATE||': '||SQLERRM);
END $$;
"""]
for name, expected_count in files.items():
    lines = Path(f"results/{name}.py").read_text().splitlines()
    sites = [i for i,l in enumerate(lines) if "ST_X(ST_TRANSLATE(ST_MakePoint" in l]
    assert len(sites) == expected_count, (name,sites)
    for i in sites:
        old = " ".join(l.strip() for l in lines[i-1:i+3])
        old = old.removeprefix("SET situation3d_geometry = ")
        assert old.startswith("ST_SetSRID( ST_MakePoint("), old
        old = old.replace("{{srid}}","2056").replace("{srid}","2056")
        m = re.search(r"ST_X\(ST_TRANSLATE\(ST_MakePoint\(ST_X\((.+?)\), ST_Y\(\1\)\), dx, dy", old)
        assert m, old
        src = m.group(1)
        alias = re.search(r"\b(RP|WN|CO|RE)\.", src).group(1)
        col = "progression3d_geometry" if alias == "RE" else "situation3d_geometry"
        direct = f"ST_SetSRID(ST_Translate({src}, dx, dy),2056)"
        site = f"{name}:{i+1}"
        if alias == "RE":
            end = "ST_EndPoint" in src
            fixtures = []
            for kind in ("line","compound","arc"):
                for tag,z0,z1,dx,dy in (("nan","NaN","NaN",10,-20),("finite","450","470",10,-20),
                    ("mixed-start","NaN","470",-7,3),("mixed-end","450","NaN",-7,3),
                    ("zero","NaN","NaN",0,0)):
                    coords=f"100 200 {z0},115 225 460,120 240 {z1}"
                    wkt = (f"LINESTRING Z ({coords})" if kind=="line" else
                           f"COMPOUNDCURVE Z (({coords}))" if kind=="compound" else
                           f"COMPOUNDCURVE Z (CIRCULARSTRING({coords}))")
                    fixtures.append((kind+"-"+tag,wkt,dx,dy,120 if end else 100,240 if end else 200,z1 if end else z0))
        else:
            fixtures = [(tag,f"POINT Z (100 200 {z})",dx,dy,100,200,z)
                        for tag,z,dx,dy in (("nan","NaN",10,-20),("finite","450",10,-20),
                             ("negative","NaN",-7,3),("zero","NaN",0,0))]
        for fixture,wkt,dx,dy,x,y,z in fixtures:
            query = f"SELECT {old}, {direct} FROM (SELECT ST_GeomFromText('{wkt}',2056) AS {col}, {dx}::float8 AS dx, {dy}::float8 AS dy) {alias}"
            out.append(f"SELECT pg_temp.probe('{site}','{fixture}',$probe$" + query + f"$probe$,{x+dx},{y+dy},'{z}'::float8);")
out.append(r"""
SELECT site, count(*) AS cases, count(*) FILTER (WHERE legacy_ok) AS legacy_pass,
 count(*) FILTER (WHERE direct_ok) AS direct_pass, count(*) FILTER (WHERE error IS NOT NULL) AS errors
 FROM site_results GROUP BY site ORDER BY site;
SELECT fixture,count(*) AS cases,count(*) FILTER (WHERE legacy_ok) AS legacy_pass,
 count(*) FILTER (WHERE direct_ok) AS direct_pass FROM site_results GROUP BY fixture ORDER BY fixture;
SELECT * FROM site_results WHERE NOT legacy_ok OR NOT direct_ok ORDER BY site,fixture;
\copy (SELECT * FROM site_results ORDER BY site,fixture) TO 'results/site-results.tsv' WITH (FORMAT CSV, DELIMITER E'\t', HEADER)
""")
Path("results/site-probes.sql").write_text("\n".join(out))
