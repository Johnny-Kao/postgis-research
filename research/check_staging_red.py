"""Ensure native RED is exactly the six new affine cases, not an unrelated failure."""
from collections import Counter
from pathlib import Path
import sys

expected = {
    "ST_Translate_nan_z", "ST_Affine_nan_z", "ST_Rotate_nan_z",
    "ST_Translate_nan_zm", "ST_Affine_nan_z_x", "ST_Affine_nan_z_y",
}
diffs = [p for p in Path(sys.argv[1]).rglob("test_*_diff") if p.stat().st_size]
assert len(diffs) == 1, diffs
removed, added = [], []
for line in diffs[0].read_text().splitlines():
    if line.startswith("---") or line.startswith("+++"):
        continue
    if line.startswith("-"):
        removed.append(line[1:].split("|", 1)[0])
    if line.startswith("+"):
        added.append(line[1:].split("|", 1)[0])
assert Counter(removed) == Counter(added) == Counter(expected), (removed, added)
print(diffs[0].read_text())
print("Native RED: exactly 6/6 new cases fail on upstream base")
