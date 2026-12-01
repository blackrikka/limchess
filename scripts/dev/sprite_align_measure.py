#!/usr/bin/env python3
"""Measure the probe output of scripts/dev/test_sprite_align.gd.

Usage: python3 -I scripts/dev/sprite_align_measure.py <probe_out_dir> [--csv out.csv]

For every rendered frame (unit feet at viewport (200, 300)):
  body  = dark, low-saturation, opaque pixels (the same rule the importer uses for the figure;
          skill effects are bright/red and mostly excluded)
  feet  = 99.5th percentile row of the body, relative to the unit feet (0 = feet line)
  cx    = median column of the body, relative to the unit x (0 = unit center)
  top   = 0.5th percentile row of the body
Also reports 'all' = every opaque pixel (includes effects) for reference.
Deltas are against the same (dir, team) idle frame 0.
"""
import csv, os, sys
import numpy as np
from PIL import Image

FEET_Y, CX = 300.0, 200.0
ALPHA = 128


def _bounds(mask):
    ys, xs = np.nonzero(mask)
    if len(ys) < 30:
        return None
    return dict(
        feet=float(np.percentile(ys, 99.5)) - FEET_Y,
        top=float(np.percentile(ys, 0.5)) - FEET_Y,
        cx=float(np.median(xs)) - CX,
    )


def measure(path):
    a = np.asarray(Image.open(path).convert("RGBA")).astype(np.int32)
    r, g, b, al = a[..., 0], a[..., 1], a[..., 2], a[..., 3]
    opaque = al >= ALPHA
    mx = np.maximum(np.maximum(r, g), b)
    mn = np.minimum(np.minimum(r, g), b)
    lum = (r * 299 + g * 587 + b * 114) // 1000
    dark = (al >= 200) & ((mx - mn) < 60) & (lum < 150)
    body = _bounds(dark) or _bounds(opaque)
    allb = _bounds(opaque)
    if body is None or allb is None:
        return None
    return {"feet": body["feet"], "top": body["top"], "cx": body["cx"],
            "all_feet": allb["feet"], "all_cx": allb["cx"]}


def main():
    out_dir = sys.argv[1]
    rows = list(csv.DictReader(open(os.path.join(out_dir, "manifest.csv"), encoding="utf-8")))
    res = []
    for r in rows:
        m = measure(os.path.join(out_dir, r["file"]))
        if m is not None:
            r.update(m)
            res.append(r)
    idle0 = {(r["dir"], r["team"]): r for r in res if r["state"] == "idle" and r["frame"] == "0"}
    out_rows = []
    for r in res:
        ref = idle0.get((r["dir"], r["team"]))
        if ref is None:
            continue
        out_rows.append([r["dir"], r["team"], r["state"], r["anim"], r["frame"],
                         round(r["feet"], 2), round(r["feet"] - ref["feet"], 2),
                         round(r["cx"], 2), round(r["cx"] - ref["cx"], 2),
                         round(r["top"], 2), float(r["hud_top"]),
                         round(r["all_feet"] - ref["feet"], 2), round(r["all_cx"] - ref["cx"], 2)])
    header = ["dir", "team", "state", "anim", "frame", "feet_rel", "d_feet_idle", "cx_rel", "d_cx_idle",
              "top_rel", "hud_top", "all_d_feet", "all_d_cx"]
    if "--csv" in sys.argv:
        path = sys.argv[sys.argv.index("--csv") + 1]
        with open(path, "w", newline="", encoding="utf-8") as fh:
            w = csv.writer(fh)
            w.writerow(header)
            w.writerows(out_rows)
        print("csv:", path, len(out_rows), "rows")
    else:
        print(",".join(header))
        for row in out_rows:
            print(",".join(str(x) for x in row))


if __name__ == "__main__":
    main()
