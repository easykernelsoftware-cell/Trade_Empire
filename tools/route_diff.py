"""Compare two routes.json files (design.md §3.1, M4: every rebake is compared with the last one).

Run:  git show <rev>:data/baked/routes.json > old.json
      python -I tools/route_diff.py old.json data/baked/routes.json [--min-pct 1]
Prints pairs whose length changed by at least --min-pct percent, pairs whose points or reviewed segments changed,
pairs added and removed, and a summary.
"""
import argparse
import json


def main():
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("old")
    ap.add_argument("new")
    ap.add_argument("--min-pct", type=float, default=1.0)
    a = ap.parse_args()
    old = json.load(open(a.old, encoding="utf-8"))["routes"]
    new = json.load(open(a.new, encoding="utf-8"))["routes"]
    common = sorted(set(old) & set(new))
    changed = []
    for k in common:
        o, n = old[k]["nm"], new[k]["nm"]
        pct = 100.0 * (n - o) / o if o else 0.0
        if abs(pct) >= a.min_pct:
            changed.append((k, o, n, pct))
    for k, o, n, pct in sorted(changed, key=lambda r: -abs(r[3])):
        print("%-26s %8.1f -> %8.1f nm  %+6.1f %%" % (k, o, n, pct))
    print("common %d, changed >= %.1f %%: %d, added %d, removed %d" % (len(common), a.min_pct, len(changed),
          len(set(new) - set(old)), len(set(old) - set(new))))
    shape = [k for k in common if old[k]["points"] != new[k]["points"] or old[k].get("reviewed") != new[k].get("reviewed")]
    for k in shape:
        print("shape %s (%d -> %d points)" % (k, len(old[k]["points"]), len(new[k]["points"])))
    print("shape changed (points or reviewed segments, any length change): %d" % len(shape))
    for label, keys in (("added", set(new) - set(old)), ("removed", set(old) - set(new))):
        for k in sorted(keys):
            print("%s %s" % (label, k))
    if common:
        worst = max(common, key=lambda k: abs(new[k]["nm"] - old[k]["nm"]) / max(old[k]["nm"], 1e-9))
        print("largest change: %s %.1f -> %.1f nm" % (worst, old[worst]["nm"], new[worst]["nm"]))


if __name__ == "__main__":
    main()
