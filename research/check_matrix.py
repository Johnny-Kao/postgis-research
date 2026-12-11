"""Check actual SQL outputs against the declared baseline/candidate matrix."""
import pathlib
import re
import sys
variant, log = sys.argv[1:]
s = pathlib.Path(log).read_text()
rows = re.findall(r"^\s*([CN]0[1-9])\s*\|\s*(?:control|candidate)\s*\|\s*(PASS|FAIL|ERROR)\s*\|", s, re.M)
expected = {f"{p}{n:02d}": "PASS" for p in "CN" for n in range(1,10)}
if variant == "baseline":
    for n in (1,2,3,4,5,6,8,9):
        expected[f"N{n:02d}"] = "FAIL"
actual = dict(rows)
if len(rows) != 18 or actual != expected:
    raise SystemExit(f"unexpected matrix: {actual}; expected {expected}")
print(f"Expected matrix verified: {variant}; {list(actual.values()).count('PASS')} PASS, {list(actual.values()).count('FAIL')} expected FAIL")
