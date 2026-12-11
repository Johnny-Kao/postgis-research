# PostGIS research: affine transformations and missing elevation

Independent baseline, motivated by [TEKSI Wastewater #1287](https://github.com/teksi/wastewater/pull/1287). No upstream code is modified in this round.

Hypothesis: the affine implementation multiplies a missing Z (IEEE NaN) by zero, contaminating independent XY coordinates. The candidate contract is that XY-only operations preserve a missing Z without corrupting finite XY, and nonzero dependencies still propagate NaN. This is a proposed semantic expectation, not a claim about a confirmed upstream API guarantee.

Matrix: official postgis/postgis images, PostgreSQL 14 held constant, PostGIS 3.2–3.7. Floating image tags are recorded with exact runtime versions in logs; pin digests before a final upstream submission.

Tests: 9 controls (finite 2D/3D, NaN construction, TEKSI-style 2D workaround and line endpoint) and 9 candidate assertions covering ST_Translate, ST_Affine, ST_Rotate, mixed-Z lines and a nonzero Z dependency. Coordinates, dimensionality and SRID are checked. Each case reports PASS/FAIL/ERROR independently. A failing candidate is a baseline finding, not a CI setup failure. A failing control or missing results makes that run inconclusive.

Run on an isolated PostGIS database: `psql -X -v ON_ERROR_STOP=1 -f tests/nan_xy.sql`. The script creates the extension if needed and uses temporary tables/functions; do not run on production.

References:
- [PostGIS SQL wrappers](https://github.com/postgis/postgis/blob/master/postgis/postgis.sql.in)
- [ptarray_affine implementation](https://github.com/postgis/postgis/blob/master/liblwgeom/ptarray.c)
- [ST_Translate](https://postgis.net/docs/ST_Translate.html)
- [ST_Affine](https://postgis.net/docs/ST_Affine.html)
- [ST_Rotate](https://postgis.net/docs/ST_Rotate.html)
