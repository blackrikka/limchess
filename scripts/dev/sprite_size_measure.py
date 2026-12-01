#!/usr/bin/env python3
"""Uniform character size check for assets/sprites (independent of the importer's metric).

Usage (repo root):
    python3 -I scripts/dev/sprite_size_measure.py [--root assets/sprites] [--target 120]
                                                  [--csv out.csv] [--sheet out.png]

For every persona directory (plain set, forms, variants) and every state frame, the runtime node scale is
    scale = target / scale_ref_height * frame_scales[i]        (SpriteLibrary.get_frame_scale_px)
and the rendered body height is  body_px_measured(frame PNG) * scale.
body_px_measured uses ALPHA (opaque pixels), not the importer's dark-outfit mask, and counts only the
rows that are at least 12% as wide as the widest row (weapons, sparks and small effects drop out).
Idle must land within +-5% of the target; other states within +-8%; skill / counter frames +-12%.
'dead' is reported but not checked (a lying body has no standing height; it keeps the idle scale).
Exit code 1 when any check fails.
"""
from __future__ import annotations

import argparse
import csv
import json
import sys
from pathlib import Path

import numpy as np
from PIL import Image, ImageDraw

REPO = Path(__file__).resolve().parents[2]
ALPHA_MIN = 128
ROW_FRAC = 0.12
TOL_IDLE, TOL_STATE, TOL_SKILL = 0.05, 0.08, 0.12
SKILL_PREFIX = ("skill", "counter")


def body_px(path: Path) -> float | None:
    a = np.asarray(Image.open(path).convert("RGBA"))[..., 3]
    rows = (a >= ALPHA_MIN).sum(axis=1)
    if rows.max() == 0:
        return None
    idx = np.nonzero(rows >= ROW_FRAC * rows.max())[0]
    return float(idx.max() + 1 - idx.min())


def persona_dirs(root: Path):
    for meta in sorted(root.glob("*/meta.json")):
        yield meta.parent, json.loads(meta.read_text(encoding="utf-8"))


def tolerance(state: str) -> float | None:
    if state == "dead":
        return None
    if state == "idle":
        return TOL_IDLE
    if state.startswith(SKILL_PREFIX) or state.startswith("critique"):
        return TOL_SKILL
    return TOL_STATE


def main() -> int:
    ap = argparse.ArgumentParser()
    ap.add_argument("--root", default=str(REPO / "assets" / "sprites"))
    ap.add_argument("--target", type=float, default=120.0)
    ap.add_argument("--csv", default=None)
    ap.add_argument("--sheet", default=None)
    args = ap.parse_args()
    root = Path(args.root)
    rows = []
    failures = []
    per_dir = {}
    for d, meta in persona_dirs(root):
        ref = float(meta.get("scale_ref_height", 0.0))
        if ref <= 0.0:
            continue
        name = d.name
        per_dir[name] = {}
        for state, st in meta["states"].items():
            # new metas: per-frame frame_scales; old metas (before this change): the scalar figure_scale
            ks = st.get("frame_scales") or [float(st.get("figure_scale", 1.0))] * len(st["frames"])
            vals = []
            for i, rel in enumerate(st["frames"]):
                b = body_px(d / rel)
                if b is None:
                    continue
                k = float(ks[min(i, len(ks) - 1)])
                rendered = b * (args.target / ref) * k
                vals.append(rendered)
                tol = tolerance(state)
                ok = True
                if tol is not None:
                    ok = abs(rendered - args.target) <= tol * args.target
                    if not ok:
                        failures.append((name, state, i, round(rendered, 1)))
                rows.append((name, meta["persona_key"], meta.get("variant", ""), meta.get("form", 1), state, i,
                             round(rendered, 2), "" if tol is None else tol, ok))
            if vals:
                per_dir[name][state] = (min(vals), max(vals))
    print(f"persona dirs: {len(per_dir)}  frames checked: {len(rows)}  failures: {len(failures)}")
    print(f"{'dir':<46} {'idle_min':>8} {'idle_max':>8} {'all_min':>8} {'all_max':>8}  worst state")
    for name in sorted(per_dir):
        st = per_dir[name]
        if "idle" not in st:
            print(f"{name:<46} (no idle)")
            continue
        others = [v for s, v in st.items() if s != "dead"]
        lo = min(v[0] for v in others)
        hi = max(v[1] for v in others)
        worst = max(others, key=lambda v: max(abs(v[0] - args.target), abs(v[1] - args.target)))
        worst_state = [s for s, v in st.items() if v == worst][0]
        print(f"{name:<46} {st['idle'][0]:8.1f} {st['idle'][1]:8.1f} {lo:8.1f} {hi:8.1f}  {worst_state}")
    if failures:
        print("OUTLIERS (dir, state, frame, rendered px):")
        for f in failures[:200]:
            print("  ", f)
    if args.csv:
        with open(args.csv, "w", newline="", encoding="utf-8") as fh:
            w = csv.writer(fh)
            w.writerow(["dir", "persona_key", "variant", "form", "state", "frame", "rendered_body_px", "tol", "ok"])
            w.writerows(rows)
    if args.sheet:
        write_sheet(root, Path(args.sheet), args.target)
    return 1 if failures else 0


def write_sheet(root: Path, out: Path, target: float) -> None:
    """One row per plain persona: idle frame 0, then a skill frame, both scaled to the uniform size."""
    cell_w, cell_h, pad = 170, 200, 6
    items = []
    for d, meta in persona_dirs(root):
        if meta.get("variant") or meta.get("form", 1) != 1:
            continue
        st = meta["states"]
        if "idle" not in st:
            continue
        ref = float(meta["scale_ref_height"])
        picks = [("idle", 0)]
        for sk in ("skill_1", "skill_2", "skill_3"):
            if sk in st and st[sk]["frames"]:
                n = len(st[sk]["frames"])
                picks.append((sk, max(0, min(n - 1, n // 2))))
                break
        items.append((meta["persona_key"], d, st, picks, ref))
    cols = 6
    rows_n = (len(items) + cols - 1) // cols
    sheet = Image.new("RGB", (cols * (cell_w * 2 + pad) + pad, rows_n * (cell_h + 18) + pad), (235, 235, 235))
    dr = ImageDraw.Draw(sheet)
    base_y = cell_h - 12
    for n, (key, d, st, picks, ref) in enumerate(items):
        cx0 = pad + (n % cols) * (cell_w * 2 + pad)
        cy0 = pad + (n // cols) * (cell_h + 18)
        dr.text((cx0, cy0), key[:28], fill=(0, 0, 0))
        for j, (state, fi) in enumerate(picks[:2]):
            rel = st[state]["frames"][fi]
            im = Image.open(d / rel).convert("RGBA")
            k = float(st[state].get("frame_scales", [1.0])[min(fi, len(st[state].get("frame_scales", [1.0])) - 1)])
            s = (target / ref) * k
            w, h = im.size
            im = im.resize((max(1, round(w * s)), max(1, round(h * s))), Image.LANCZOS)
            ox = cx0 + j * cell_w + 10
            bg = Image.new("RGBA", (cell_w - 4, cell_h), (120, 120, 120, 255))
            # feet line at base_y; the offset is in stored px (feet anchor), scaled like the node
            off_x = round(float(st[state]["offset"][0]) * s)
            off_y = round(float(st[state]["offset"][1]) * s)
            bg.alpha_composite(im, (cell_w // 2 - 2 + off_x, base_y + off_y))
            sheet.paste(bg.convert("RGB"), (ox - 6, cy0 + 16))
            dr.text((ox, cy0 + 16), state, fill=(255, 255, 0))
    sheet.save(out)
    print(f"sheet: {out} ({len(items)} personas)")


if __name__ == "__main__":
    sys.exit(main())
