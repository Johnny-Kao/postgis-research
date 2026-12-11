"""Apply a narrowly scoped experimental patch to the pinned upstream source."""
import pathlib
import re
import sys

path = pathlib.Path(sys.argv[1]) / "liblwgeom/ptarray.c"
variant = sys.argv[2]
if variant not in ("baseline", "zero-elision", "nan-z-only"):
    raise SystemExit("unknown variant")
source = path.read_text()
start = source.index("\nptarray_affine(")
end = source.index("\n}", start)
body = source[start:end]
assert body.count("a->cfac * z") == 1 and body.count("a->ffac * z") == 1
assert body.count("a->ifac * z") == 1
if variant == "zero-elision":
    # All XYZ/XY terms: eliminate structurally absent dependencies.
    body, count = re.subn(r"a->(\w+) \* ([xyz])", r"(a->\1 == 0.0 ? 0.0 : a->\1 * \2)", body)
    # Both pinned versions use local x/y in the 2D path as well.
    # Accept the alternate pt->x/y spelling only if the total still matches.
    body, count2 = re.subn(r"a->(\w+) \* (pt->[xy])", r"(a->\1 == 0.0 ? 0.0 : a->\1 * \2)", body)
    assert count + count2 == 13, (count, count2)
elif variant == "nan-z-only":
    # Preserve finite and infinite arithmetic; only isolate unknown Z in XY.
    for c in ("cfac", "ffac"):
        old = f"a->{c} * z"
        body = body.replace(old, f"(a->{c} == 0.0 && isnan(z) ? 0.0 : {old})")
path.write_text(source[:start] + body + source[end:])
