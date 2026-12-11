"""Validate complete paired measurements and report ratios; no arbitrary perf gate."""
import csv
import itertools
import math
import statistics
import sys
from pathlib import Path

variants = ("baseline", "nan-z-only") if sys.argv[2:] == ["staging"] else ("baseline", "zero-elision", "nan-z-only")
kinds = ("xy", "xyz", "mixed", "general_xyz")
rounds = range(1, 13)
data = {}
with Path(sys.argv[1]).open() as f:
    for row in csv.reader(f, delimiter="|"):
        trial, variant, marker, kind, ms, checksum = row
        key = (int(trial), variant, kind)
        if key in data or marker != "BENCH":
            raise ValueError(row)
        ms, checksum = float(ms), int(checksum)
        if not math.isfinite(ms) or ms <= 0 or checksum <= 0:
            raise ValueError(row)
        data[key] = (ms, checksum)
expected = set(itertools.product(rounds, variants, kinds))
assert set(data) == expected, (expected-set(data), set(data)-expected)
print(f"Paired measurements: {len(data)}/{len(expected)}")
print("workload | variant | median ms | median paired delta % | min delta % | max delta %")
for kind in kinds:
    assert len({data[r,v,kind][1] for r in rounds for v in variants}) == 1, kind
    for variant in variants:
        samples = [data[r,variant,kind][0] for r in rounds]
        deltas = [(data[r,variant,kind][0]/data[r,"baseline",kind][0]-1)*100 for r in rounds]
        print(f"{kind} | {variant} | {statistics.median(samples):.3f} | {statistics.median(deltas):+.2f} | {min(deltas):+.2f} | {max(deltas):+.2f}")
