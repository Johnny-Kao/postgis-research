#!/usr/bin/env bash
# The runner intentionally owns the sudo install log.
# shellcheck disable=SC2024
set -euo pipefail
sha="$1"
root="$PWD"
mkdir -p results/modules
git init upstream
git -C upstream remote add origin https://github.com/postgis/postgis.git
git -C upstream fetch --depth=1 origin "$sha"
git -C upstream checkout --detach FETCH_HEAD
test "$(git -C upstream rev-parse HEAD)" = "$sha"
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
for variant in baseline zero-elision nan-z-only; do
  dir="$root/build-$variant"
  git clone --local "$root/upstream" "$dir"
  git -C "$dir" checkout --detach "$sha"
  sudo setfacl -m u:postgres:--x "$dir"
  python3 research/apply_candidate.py "$dir" "$variant"
  git -C "$dir" diff --check
  git -C "$dir" diff > "results/$variant.patch"
  (
    cd "$dir" &&
    ./autogen.sh > "$root/results/$variant-autogen.log" 2>&1 &&
    ./configure --with-pgconfig="$pgconfig" --without-raster --without-topology --without-sfcgal --without-address-standardizer > "$root/results/$variant-configure.log" 2>&1 &&
    make -j1 > "$root/results/$variant-build.log" 2>&1 &&
    sudo make install > "$root/results/$variant-install.log" 2>&1
  ) || { for log in results/"$variant"-*.log; do tail -50 "$log"; done; exit 1; }
  test -s "$lib"
  cp "$lib" "results/modules/$variant.so"
  sha256sum "results/modules/$variant.so" >> results/module-sha256.txt
  set +e
  psql -X -d nan_research -v ON_ERROR_STOP=1 -f tests/nan_xy.sql > "results/$variant-matrix.log" 2>&1
  status=$?
  set -e
  cat "results/$variant-matrix.log"
  if [[ "$variant" == baseline ]]; then test "$status" -eq 3; else test "$status" -eq 0; fi
  python3 research/check_matrix.py "$variant" "results/$variant-matrix.log"
  psql -X -d nan_research -v variant="$variant" -f tests/nan_xy_edge_assert.sql > "results/$variant-edges.log" 2>&1 || { cat "results/$variant-edges.log"; exit 1; }
  tail -18 "results/$variant-edges.log"
  (
    cd "$dir" &&
    make installcheck-base > "$root/results/$variant-regression.log" 2>&1
  ) || { tail -150 "results/$variant-regression.log"; exit 1; }
done
test "$(cut -d' ' -f1 results/module-sha256.txt | sort -u | wc -l)" -eq 3
psql -X -d nan_research -f tests/nan_xy_bench_setup.sql
# All six permutations twice, reversing permutation order on the second pass.
: > results/paired.psv
for round in $(seq 1 12); do
  if (( round <= 6 )); then index=$((round-1)); else index=$((12-round)); fi
  case "$index" in
    0) order="baseline zero-elision nan-z-only";;
    1) order="zero-elision nan-z-only baseline";;
    2) order="nan-z-only baseline zero-elision";;
    3) order="baseline nan-z-only zero-elision";;
    4) order="nan-z-only zero-elision baseline";;
    5) order="zero-elision baseline nan-z-only";;
  esac
  for variant in $order; do
    # Atomic replacement; every psql invocation is a new backend.
    sudo install -m 755 "results/modules/$variant.so" "$lib.next"
    sudo mv -f "$lib.next" "$lib"
    cmp "$lib" "results/modules/$variant.so"
    psql -X -qAt -F '|' -d nan_research -v variant="$variant" -f tests/nan_xy_bench_trial.sql > results/trial.tmp
    while IFS= read -r line; do
      printf '%s|%s|%s\n' "$round" "$variant" "$line" >> results/paired.psv
    done < results/trial.tmp
  done
done
python3 research/paired_summary.py results/paired.psv | tee results/paired-summary.txt
