#!/usr/bin/env python3
"""Uniform character size check for assets/sprites (independent measure on the stored PNGs).

Usage (repo root):
    python3 -I scripts/dev/sprite_size_measure.py [--root assets/sprites] [--target 120] [--csv out.csv]
                                                  [--sheet-dir <dir>]

Model (what the game does): every animation has ONE constant node scale
    node_scale = target / scale_ref_height * state_scale          (SpriteLibrary.get_frame_scale_px)
so the rendered body of an animation = reference body of its frames (in stored px) * node_scale.

This script measures the stored PNGs with a DIFFERENT method than the importer: alpha (opaque) pixels,
rows wider than 2.2x the median row are dropped (weapons, effects), and the reference is the median of the
tallest 30% of an animation's frames. It then reports, per persona/variant/form and per animation:
    rendered_ref_px = indep_ref_px * target / scale_ref_height * state_scale
Checks:  idle within +-5 % of target; every other animation within +-12 % (dead is not checked).
         The constant is one value per animation (not per frame); the stored value must match the
         independent ratio idle_ref / anim_ref within +-15 % (a disagreement is reported as an outlier).
Exit code 1 on any failure.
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
ROW_WIDTH_MAX = 2.2
TALL_FRAC = 0.30
TOL_IDLE, TOL_STATE, RATIO_TOL = 0.05, 0.12, 0.15


def indep_body(path: Path) -> float | None:
    a = np.asarray(Image.open(path).convert("RGBA"))[..., 3] >= ALPHA_MIN
    rows = a.sum(axis=1).astype(float)
    nz = rows[rows > 0]
    if nz.size == 0:
        return None
    med = float(np.median(nz))
    rows[rows > ROW_WIDTH_MAX * med] = 0.0
    if rows.max() <= 0:
        return None
    idx = np.nonzero(rows >= 0.12 * rows.max())[0]
    return float(idx.max() + 1 - idx.min())


def tall_median(vals: list[float]) -> float:
    srt = sorted(vals, reverse=True)
    k = max(1, round(TALL_FRAC * len(srt)))
    top = sorted(srt[:k])
    return top[len(top) // 2]


def persona_dirs(root: Path):
    for meta in sorted(root.glob("*/meta.json")):
        yield meta.parent, json.loads(meta.read_text(encoding="utf-8"))


def main() -> int:
    ap = argparse.ArgumentParser()
    ap.add_argument("--root", default=str(REPO / "assets" / "sprites"))
    ap.add_argument("--target", type=float, default=120.0)
    ap.add_argument("--csv", default=None)
    ap.add_argument("--sheet-dir", default=None)
    ap.add_argument("--only", nargs="+", default=None, help="persona_keys to measure/sheet (default: all)")
    ap.add_argument("--states", choices=["skills", "all"], default="skills",
                    help="sheet columns: skill_1..3 only, or move/hurt/guard/evade too")
    args = ap.parse_args()
    only = set(args.only) if args.only else None
    root = Path(args.root)
    out_rows = []
    failures = []
    per_dir: dict[str, dict] = {}
    for d, meta in persona_dirs(root):
        if only is not None and meta.get("persona_key") not in only:
            continue
        ref_stored = float(meta.get("scale_ref_height", 0.0))
        if ref_stored <= 0.0:
            continue
        name = d.name
        measured = {}
        for state, st in meta["states"].items():
            vals = []
            for rel in st["frames"]:
                b = indep_body(d / rel)
                if b is not None:
                    vals.append(b)
            if vals:
                measured[state] = tall_median(vals)
        if "idle" not in measured:
            continue
        idle_ind = measured["idle"]
        per_dir[name] = {}
        for state, ref_ind in measured.items():
            ss = float(meta["states"][state].get("state_scale", meta["states"][state].get("figure_scale", 1.0)))
            if state == "dead":
                rendered = ref_ind * args.target / ref_stored * ss
                per_dir[name][state] = (rendered, None)
                continue
            rendered = ref_ind * args.target / ref_stored * ss
            tol = TOL_IDLE if state == "idle" else TOL_STATE
            ratio_indep = idle_ind / ref_ind
            ok = abs(rendered - args.target) <= tol * args.target
            ratio_ok = abs(ss - ratio_indep) <= RATIO_TOL * ratio_indep or state == "idle"
            per_dir[name][state] = (rendered, ss)
            out_rows.append((name, meta["persona_key"], meta.get("variant", ""), meta.get("form", 1), state,
                             round(ref_ind, 1), round(ss, 3), round(ratio_indep, 3), round(rendered, 1), ok and ratio_ok))
            if not ok:
                failures.append((name, state, round(rendered, 1)))
            if not ratio_ok:
                failures.append((name, state + " (stored constant vs independent ratio)", round(ss, 3), round(ratio_indep, 3)))
    print(f"persona dirs: {len(per_dir)}  animations checked: {len(out_rows)}  failures: {len(failures)}")
    print(f"{'dir':<40} {'idle':>7} {'min':>7} {'max':>7}  worst animation (rendered px)")
    for name in sorted(per_dir):
        st = per_dir[name]
        others = {s: v[0] for s, v in st.items() if s not in ("dead", "idle")}
        idle = st["idle"][0]
        if others:
            lo, hi = min(others.values()), max(others.values())
            worst = max(others, key=lambda s: abs(others[s] - args.target))
            print(f"{name:<40} {idle:7.1f} {lo:7.1f} {hi:7.1f}  {worst} {others[worst]:.1f}")
        else:
            print(f"{name:<40} {idle:7.1f}")
    for f in failures[:300]:
        print("  OUTLIER", f)
    if args.csv:
        with open(args.csv, "w", newline="", encoding="utf-8") as fh:
            w = csv.writer(fh)
            w.writerow(["dir", "persona_key", "variant", "form", "state", "indep_ref_px", "state_scale",
                        "indep_idle_over_anim", "rendered_ref_px", "ok"])
            w.writerows(out_rows)
    if args.sheet_dir:
        write_sheets(root, Path(args.sheet_dir), args.target, only, args.states)
    return 1 if failures else 0


def write_sheets(root: Path, out_dir: Path, target: float, only: set[str] | None = None,
                 states: str = "skills") -> None:
    """Contact sheets: per plain persona, idle plus skill_1/2/3 at first / middle / last frame,
    every frame drawn at the uniform node scale (target / ref x state_scale) on a shared feet line."""
    items = []
    for d, meta in persona_dirs(root):
        if meta.get("variant") or meta.get("form", 1) != 1 or "idle" not in meta["states"]:
            continue
        if only is not None and meta["persona_key"] not in only:
            continue
        items.append((meta["persona_key"], d, meta))
    out_dir.mkdir(parents=True, exist_ok=True)
    cell_w, cell_h = 118, 150
    per_page = 12
    # states="skills": idle + skill_1/2/3 first/mid/last. states="all": idle + every other state
    # (single-frame poses show as one column with first == mid == last).
    skill_states = ("skill_1", "skill_2", "skill_3")
    if states == "all":
        extra = [s for s in ("move", "hurt", "guard", "evade", "skill_1", "skill_2", "skill_3")]
    else:
        extra = list(skill_states)
    cols_states = [("idle", 0)] + [(f"{sk}:{pos}", pos_i) for sk in extra
                                    for pos, pos_i in (("first", 0), ("mid", 1), ("last", 2))]
    for page in range(0, len(items), per_page):
        chunk = items[page:page + per_page]
        label_w = 170
        sheet = Image.new("RGB", (label_w + len(cols_states) * (cell_w + 4) + 8,
                                  len(chunk) * (cell_h + 22) + 40), (235, 235, 235))
        dr = ImageDraw.Draw(sheet)
        for j, (cname, _) in enumerate(cols_states):
            dr.text((label_w + j * (cell_w + 4) + 4, 10), cname, fill=(0, 0, 0))
        for r, (key, d, meta) in enumerate(chunk):
            y0 = 30 + r * (cell_h + 22)
            dr.text((6, y0 + cell_h // 2), key[:26], fill=(0, 0, 0))
            ref = float(meta["scale_ref_height"])
            for j, (cname, _) in enumerate(cols_states):
                x0 = label_w + j * (cell_w + 4)
                bg = Image.new("RGBA", (cell_w, cell_h), (120, 120, 120, 255))
                if cname == "idle":
                    state, fi = "idle", 0
                else:
                    sk, pos = cname.split(":")
                    state = sk if sk in meta["states"] else None
                    if state is None:
                        sheet.paste(bg.convert("RGB"), (x0, y0))
                        continue
                    n = len(meta["states"][state]["frames"])
                    fi = {"first": 0, "mid": n // 2, "last": n - 1}[pos]
                st = meta["states"][state]
                im = Image.open(d / st["frames"][fi]).convert("RGBA")
                s = target / ref * float(st.get("state_scale", st.get("figure_scale", 1.0)))
                w, h = im.size
                im = im.resize((max(1, round(w * s)), max(1, round(h * s))), Image.LANCZOS)
                off_x = round(float(st["offset"][0]) * s)
                off_y = round(float(st["offset"][1]) * s)
                feet = (cell_w // 2, cell_h - 14)
                bg.alpha_composite(im, (feet[0] + off_x, feet[1] + off_y))
                sheet.paste(bg.convert("RGB"), (x0, y0))
        sheet.save(out_dir / f"sheet_{page // per_page + 1:02d}.png")
    print(f"sheets: {out_dir} ({len(items)} personas)")


if __name__ == "__main__":
    sys.exit(main())
