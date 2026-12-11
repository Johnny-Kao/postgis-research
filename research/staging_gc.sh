#!/usr/bin/env bash
# shellcheck disable=SC2024
set -euo pipefail
base="$1"
head="$2"
root="$PWD"
mkdir -p results/modules results/red-regress results/green-regress
git init upstream
git -C upstream remote add origin https://github.com/Johnny-Kao/postgis.git
git -C upstream fetch --depth=3 origin "$head"
git -C upstream checkout --detach FETCH_HEAD
test "$(git -C upstream rev-parse HEAD)" = "$head"
git -C upstream merge-base --is-ancestor "$base" "$head"
test "$(git -C upstream rev-list --count "$base..$head")" -eq 2
git -C upstream diff --check "$base..$head"
git -C upstream diff "$base..$head" > results/staging.patch
git -C upstream diff --name-only "$base..$head" > results/changed-files.txt
python3 - <<'PY'
from pathlib import Path
expected = {"NEWS", "doc/credits.xml", "liblwgeom/ptarray.c", "regress/core/affine.sql", "regress/core/affine_expected"}
assert set(Path("results/changed-files.txt").read_text().splitlines()) == expected
print("Exact staging changed-file allowlist: PASS")
PY

pgconfig=/usr/lib/postgresql/16/bin/pg_config
lib="$("$pgconfig" --pkglibdir)/postgis-3.so"
sudo pg_ctlcluster 16 main start || sudo pg_ctlcluster 16 main status
sudo -u postgres createuser -s "$USER"
createdb nan_research
for dir in "$HOME" "$(dirname "$GITHUB_WORKSPACE")" "$GITHUB_WORKSPACE"; do
  sudo setfacl -m u:postgres:--x "$dir"
done
lscpu > results/runner.txt
"$pgconfig" --version >> results/runner.txt

for variant in baseline nan-z-only; do
  dir="$root/build-$variant"
  ref="$base"
  if [[ "$variant" == nan-z-only ]]; then ref="$head"; fi
  git clone --local "$root/upstream" "$dir"
  git -C "$dir" checkout --detach "$ref"
  test "$(git -C "$dir" rev-parse HEAD)" = "$ref"
  sudo setfacl -m u:postgres:--x "$dir"
  echo "=== $variant $ref: build and install ==="
  (
    cd "$dir" &&
    ./autogen.sh > "$root/results/$variant-autogen.log" 2>&1 &&
    ./configure --with-pgconfig="$pgconfig" --without-raster --without-topology --without-sfcgal --without-address-standardizer > "$root/results/$variant-configure.log" 2>&1 &&
    make -j1 > "$root/results/$variant-build.log" 2>&1 &&
    sudo make install > "$root/results/$variant-install.log" 2>&1
  ) || { for log in results/"$variant"-*.log; do tail -60 "$log"; done; exit 1; }
  test -s "$lib"
  cp "$lib" "results/modules/$variant.so"
  sha256sum "results/modules/$variant.so" >> results/module-sha256.txt
  echo "=== $variant: research matrix and compatibility ==="
  set +e
  psql -X -d nan_research -v ON_ERROR_STOP=1 -f tests/nan_xy.sql > "results/$variant-matrix.log" 2>&1
  status=$?
  set -e
  cat "results/$variant-matrix.log"
  if [[ "$variant" == baseline ]]; then test "$status" -eq 3; else test "$status" -eq 0; fi
  python3 research/check_matrix.py "$variant" "results/$variant-matrix.log"
  psql -X -d nan_research -v variant="$variant" -f tests/nan_xy_edge_assert.sql > "results/$variant-edges.log" 2>&1 || { cat "results/$variant-edges.log"; exit 1; }
  tail -18 "results/$variant-edges.log"
  if [[ "$variant" == baseline ]]; then
    # Only overlay the two native regression files; production source remains the base.
    cp upstream/regress/core/affine.sql upstream/regress/core/affine_expected "$dir/regress/core/"
    git -C "$dir" diff --name-only > results/red-changed-files.txt
    test "$(git -C "$dir" diff --name-only | wc -l)" -eq 2
    git -C "$dir" diff --exit-code -- liblwgeom/ptarray.c
    echo "=== baseline: native RED test ==="
    set +e
    (
      cd "$dir" &&
      PGIS_REG_TMPDIR="$root/results/red-regress" POSTGIS_REGRESS_DB=postgis_staging_red make installcheck-base TESTS="$dir/regress/core/affine" > "$root/results/native-red.log" 2>&1
    )
    status=$?
    set -e
    tail -80 results/native-red.log
    test "$status" -ne 0
    python3 research/check_staging_red.py results/red-regress
  else
    echo "=== staging: packaged native regression and self-upgrade ==="
    (
      cd "$dir" &&
      PGIS_REG_TMPDIR="$root/results/green-regress" POSTGIS_REGRESS_DB=postgis_staging_green make installcheck-base > "$root/results/native-green.log" 2>&1
    ) || { tail -180 results/native-green.log; exit 1; }
    tail -55 results/native-green.log
    test "$(git -C "$dir" rev-parse HEAD)" = "$head"
    git -C "$dir" diff --exit-code
  fi
done

test "$(cut -d' ' -f1 results/module-sha256.txt | sort -u | wc -l)" -eq 2
echo "=== paired timing: exact base vs exact staging HEAD ==="
psql -X -d nan_research -f tests/nan_xy_bench_setup.sql
: > results/paired.psv
for round in $(seq 1 12); do
  if (( round % 2 )); then order="baseline nan-z-only"; else order="nan-z-only baseline"; fi
  for variant in $order; do
    sudo install -m 755 "results/modules/$variant.so" "$lib.next"
    sudo mv -f "$lib.next" "$lib"
    cmp "$lib" "results/modules/$variant.so"
    psql -X -qAt -F '|' -d nan_research -v variant="$variant" -f tests/nan_xy_bench_trial.sql > results/trial.tmp
    while IFS= read -r line; do
      printf '%s|%s|%s\n' "$round" "$variant" "$line" >> results/paired.psv
    done < results/trial.tmp
  done
done
python3 research/paired_summary.py results/paired.psv staging | tee results/paired-summary.txt
