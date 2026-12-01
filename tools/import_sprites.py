#!/usr/bin/env python3
"""Import fan-game persona sprite packs into assets/sprites/ (gitignored, local only).

Usage (from the repo root):
    python3 -I tools/import_sprites.py --src <zip-or-folder> [--src ...] [--out assets/sprites]
                                       [--map tools/persona_map.json] [--max-side 512]
                                       [--contact-sheets <dir>]

Input discovery: a persona folder is any directory that either contains sprite files
directly (flat layout) or has a '스프라이트' / '스킬 애니메이션' subfolder. Zip archives
are extracted into a temporary directory; absolute paths, '..' components and symlinks
are rejected and nothing from the archive is ever executed.

Output per persona (see docs/SPRITES.md):
    assets/sprites/<key>/meta.json            form I (or the lowest form present)
    assets/sprites/<key>_ii/, <key>_iii/      forms II / III when the pack has II_/III_ files
    assets/sprites/<dir>/<state>/<state>_NNN.png
    assets/sprites/skins.json                 unit_id -> persona_key (from persona_map.json)
"""
from __future__ import annotations

import argparse
import hashlib
import json
import os
import re
import shutil
import sys
import tempfile
import unicodedata
import zipfile
from pathlib import Path

import numpy as np
from PIL import Image, ImageChops, ImageDraw, ImageSequence, ImageStat

REPO_ROOT = Path(__file__).resolve().parent.parent
SPRITE_SUBDIR = "스프라이트"
SKILL_SUBDIR = "스킬 애니메이션"
DEFAULT_DURATION_MS = 100
HIT_TOP_K = 2
HIT_MIN_SEPARATION = 2
MAX_EXTRACT_BYTES = 4 * 1024**3

# Logical states exposed to the game, with the raw source keys that can provide them
# (first match wins). Keys in `LOGICAL` are the names used in meta.json and folders.
LOGICAL = {
    "idle": ["idle_gif", "idle_static"],
    "move": ["move"],
    "hurt": ["hurt"],
    "guard": ["guard"],
    "evade": ["evade"],
    "dead": ["dead"],
    "skill_1": ["skill_1"],
    "skill_2": ["skill_2"],
    "skill_3": ["skill_3"],
    "skill3_pose": ["skill3_pose"],
    "counter": ["counter"],
}
# States whose absence is reported in missing_states (the others are optional extras).
EXPECTED_STATES = ["idle", "move", "hurt", "guard", "evade", "dead", "skill_1", "skill_2", "skill_3"]
# Only these are animated sequences that get hit-frame detection.
HIT_STATES = {"skill_1", "skill_2", "skill_3", "counter"}

# (source key, filename regex on the lowercased name without form prefix)
STATE_RULES = [
    ("idle_gif", r"idle_animation\.gif"),
    ("idle_static", r"idle_sprite\.png"),
    ("move", r"moving_sprite\.png"),
    ("hurt", r"hurt_sprite\.png"),
    ("guard", r"guard_sprite\.png"),
    ("evade", r"evade_sprite\.png"),
    ("dead", r"dead_sprite\.png"),
    ("skill3_pose", r"skill3_sprite\.png"),
    ("skill_1", r"skill_1\.(?:gif|png)"),
    ("skill_2", r"skill_2\.(?:gif|png)"),
    ("skill_3", r"skill_3\.(?:gif|png)"),
    ("counter", r"counter\.(?:gif|png)"),
]
FORM_PREFIX = re.compile(r"^(II|III)_(?=.)")
FORM_ROMAN = {2: "ii", 3: "iii"}


def nfc(s: str) -> str:
    return unicodedata.normalize("NFC", s)


def classify(name: str):
    """Return (form, source_key, is_af_duplicate) for a sprite file name, or None."""
    name = nfc(name)
    form = 1
    rest = name
    m = FORM_PREFIX.match(name)
    if m:
        form = {"II": 2, "III": 3}[m.group(1)]
        rest = name[m.end():]
    low = rest.lower()
    is_af = low.startswith("af_2025_")
    for key, core in STATE_RULES:
        if re.fullmatch(r"(?:af_2025_\S*?_)?" + core, low):
            return form, key, is_af
    return None


# ---------------------------------------------------------------- zip / discovery

def decode_zip_name(info: zipfile.ZipInfo) -> str:
    if info.flag_bits & 0x800:
        return info.filename
    # Legacy zips store names as cp437 when the UTF-8 flag is missing; Korean
    # Windows tools write cp949 bytes there.
    try:
        return info.filename.encode("cp437").decode("cp949")
    except (UnicodeEncodeError, UnicodeDecodeError):
        return info.filename


def extract_zip(zpath: Path, dest: Path) -> None:
    dest.mkdir(parents=True, exist_ok=True)
    root = dest.resolve()
    total = 0
    with zipfile.ZipFile(zpath) as zf:
        for info in zf.infolist():
            name = decode_zip_name(info).replace("\\", "/")
            if not name or name.startswith("/") or re.match(r"^[A-Za-z]:", name):
                raise ValueError(f"absolute path in {zpath.name}: {name!r}")
            parts = [p for p in name.split("/") if p not in ("", ".")]
            if any(p == ".." for p in parts):
                raise ValueError(f"path traversal in {zpath.name}: {name!r}")
            if not parts:
                continue
            if ((info.external_attr >> 16) & 0o170000) == 0o120000:
                raise ValueError(f"symlink entry rejected in {zpath.name}: {name!r}")
            target = root.joinpath(*parts).resolve()
            if target != root and root not in target.parents:
                raise ValueError(f"escapes extraction dir in {zpath.name}: {name!r}")
            if info.is_dir():
                target.mkdir(parents=True, exist_ok=True)
                continue
            total += info.file_size
            if total > MAX_EXTRACT_BYTES:
                raise ValueError(f"{zpath.name} expands beyond {MAX_EXTRACT_BYTES} bytes")
            target.parent.mkdir(parents=True, exist_ok=True)
            with zf.open(info) as src, open(target, "wb") as dst:
                shutil.copyfileobj(src, dst)


def find_persona_dirs(root: Path) -> list[Path]:
    found: list[Path] = []
    for dirpath, dirnames, filenames in os.walk(root):
        names = {nfc(n) for n in dirnames}
        has_sub = SPRITE_SUBDIR in names or SKILL_SUBDIR in names
        has_flat = any(classify(f) for f in filenames)
        if has_sub or has_flat:
            found.append(Path(dirpath))
            dirnames[:] = []  # do not descend into a persona folder
    return found


def discover(srcs: list[str], tmp: Path) -> list[Path]:
    roots: list[Path] = []
    zip_idx = 0
    for s in srcs:
        p = Path(s).expanduser().resolve()
        if p.is_file() and p.suffix.lower() == ".zip":
            zip_idx += 1
            dest = tmp / f"zip{zip_idx}"
            extract_zip(p, dest)
            roots.append(dest)
        elif p.is_dir():
            for z in sorted(p.rglob("*.zip")):
                zip_idx += 1
                dest = tmp / f"zip{zip_idx}"
                extract_zip(z, dest)
                roots.append(dest)
            roots.append(p)
        else:
            print(f"warning: --src not found: {s}", file=sys.stderr)
    personas: list[Path] = []
    seen_names: set[str] = set()
    for r in roots:
        for d in find_persona_dirs(r):
            n = nfc(d.name)
            if n in seen_names:
                print(f"warning: duplicate persona folder name, skipping {d}", file=sys.stderr)
                continue
            seen_names.add(n)
            personas.append(d)
    return personas


# ---------------------------------------------------------------- persona map

def load_map(path: Path) -> dict:
    if not path.exists():
        return {}
    raw = json.loads(path.read_text(encoding="utf-8"))
    return {nfc(k): v for k, v in raw.items() if not k.startswith("_")}


def auto_key(name: str) -> str:
    ascii_part = unicodedata.normalize("NFKD", name).encode("ascii", "ignore").decode()
    slug = re.sub(r"[^a-z0-9]+", "_", ascii_part.lower()).strip("_")
    if not slug:
        slug = "persona_" + hashlib.sha1(name.encode("utf-8")).hexdigest()[:8]
    return slug


# ---------------------------------------------------------------- image processing

def load_frames(path: Path):
    """Return (list of full-canvas RGBA frames, durations_ms). Static images -> one frame.

    Pillow's ImageSequence yields each GIF frame already composited with the previous
    frames' disposal methods; we convert every frame to RGBA immediately (before the
    iterator advances) so no frame aliases the shared buffer.
    """
    if path.suffix.lower() == ".gif":
        frames, durs = [], []
        with Image.open(path) as im:
            default = im.info.get("duration") or DEFAULT_DURATION_MS
            for fr in ImageSequence.Iterator(im):
                durs.append(int(fr.info.get("duration") or default))
                frames.append(fr.convert("RGBA"))
        return frames, durs
    with Image.open(path) as im:
        return [im.convert("RGBA")], [DEFAULT_DURATION_MS]


def trim_union(frames: list[Image.Image]):
    box = None
    for f in frames:
        b = f.getchannel("A").getbbox()
        if b:
            box = b if box is None else (min(box[0], b[0]), min(box[1], b[1]), max(box[2], b[2]), max(box[3], b[3]))
    return box


def hit_frames(frames: list[Image.Image]) -> list[int]:
    """Heuristic: frames where the RGBA change from the previous frame is a local maximum
    well above the sequence average. Returns up to HIT_TOP_K frame indices, ascending."""
    n = len(frames)
    if n < 3:
        return []
    scores = [0.0] * n  # scores[i] = change from frame i-1 to frame i
    for i in range(1, n):
        diff = ImageChops.difference(frames[i - 1], frames[i])
        scores[i] = sum(ImageStat.Stat(diff).mean) / 4.0
    body = scores[1:]
    mean = sum(body) / len(body)
    std = (sum((s - mean) ** 2 for s in body) / len(body)) ** 0.5
    threshold = mean + 0.5 * std
    cands = []
    for i in range(1, n):
        left = scores[i - 1] if i - 1 >= 1 else -1.0
        right = scores[i + 1] if i + 1 < n else -1.0
        if scores[i] >= left and scores[i] >= right and scores[i] > threshold and scores[i] > 0:
            cands.append(i)
    cands.sort(key=lambda i: -scores[i])
    picked: list[int] = []
    for i in cands:
        if all(abs(i - j) >= HIT_MIN_SEPARATION for j in picked):
            picked.append(i)
        if len(picked) >= HIT_TOP_K:
            break
    return sorted(picked)


# Figure (character) estimate used for anchors and per-state scale. Characters are dark,
# low-saturation sprites; skill effects are bright or red and sparse. Percentiles keep a
# few stray effect pixels from moving the bounds. Needs numpy (Pillow alone is not enough).
FIG_ALPHA = 200
FIG_MIN_PIXELS = 30
FIG_SAT_MAX = 60
FIG_LUM_MAX = 150
# Per-state figure scale is clamped. Upscaling also enlarges the skill effects drawn in the same
# gif (the effect canvas cannot be split from the figure), so the cap limits that side effect.
# Persona packs whose skill canvas needs more than FIG_SCALE_MAX keep a smaller figure (documented).
FIG_SCALE_MIN, FIG_SCALE_MAX = 0.5, 2.0
NO_FIGURE_SCALE = {"dead"}  # states whose figure height is not a scale cue


def figure_bounds(im: Image.Image):
    """(left, top, right, bottom, cx) of the character in one RGBA frame, or None if empty.

    bottom is the 99.5th percentile row of the figure pixels (feet line); cx is the median
    column. Falls back to all opaque pixels when the dark mask finds too few pixels.
    """
    a = np.asarray(im, dtype=np.int32)
    r, g, b, al = a[..., 0], a[..., 1], a[..., 2], a[..., 3]
    opaque = al >= FIG_ALPHA
    mx = np.maximum(np.maximum(r, g), b)
    mn = np.minimum(np.minimum(r, g), b)
    lum = (r * 299 + g * 587 + b * 114) // 1000
    dark = opaque & ((mx - mn) < FIG_SAT_MAX) & (lum < FIG_LUM_MAX)
    mask = dark if int(dark.sum()) >= FIG_MIN_PIXELS else opaque
    ys, xs = np.nonzero(mask)
    if ys.size == 0:
        return None
    return (
        float(np.percentile(xs, 0.5)),
        float(np.percentile(ys, 0.5)),
        float(np.percentile(xs, 99.5)) + 1.0,
        float(np.percentile(ys, 99.5)) + 1.0,
        float(np.median(xs)) + 0.5,
    )


def choose_files(pdir: Path) -> dict:
    """Map (form, source_key) -> chosen file path. Plain names beat AF_2025_ duplicates."""
    cands: dict[tuple[int, str], list[tuple[bool, str, Path]]] = {}
    for dirpath, _, files in os.walk(pdir):
        for f in files:
            c = classify(f)
            if c is None:
                continue
            form, key, is_af = c
            cands.setdefault((form, key), []).append((is_af, nfc(f), Path(dirpath) / f))
    chosen = {}
    for k, lst in cands.items():
        lst.sort(key=lambda t: (t[0], t[1]))
        if len(lst) > 1:
            print(f"  note: {k[1]} (form {k[0]}) has {len(lst)} candidates, using {lst[0][2].name}")
        chosen[k] = lst[0][2]
    return chosen


def resolve_forms(chosen: dict) -> dict[int, dict[str, tuple[Path, bool]]]:
    """form -> logical state -> (path, inherited_from_form1)."""
    forms = sorted({f for f, _ in chosen})
    out: dict[int, dict[str, tuple[Path, bool]]] = {}
    for f in forms:
        res: dict[str, tuple[Path, bool]] = {}
        for logical, sources in LOGICAL.items():
            hit = None
            for src in sources:
                if (f, src) in chosen:
                    hit = (chosen[(f, src)], False)
                    break
            if hit is None and f != forms[0]:
                for src in sources:
                    if (forms[0], src) in chosen:
                        hit = (chosen[(forms[0], src)], True)
                        break
            if hit is not None:
                res[logical] = hit
        out[f] = res
    return out


def write_contact_sheet(out_dir: Path, meta: dict, path: Path) -> None:
    thumb = 160
    label_w = 110
    pad = 8
    rows = []
    for name, st in meta["states"].items():
        n = len(st["frames"])
        idxs = list(range(n)) if n <= 8 else [round(i * (n - 1) / 7) for i in range(8)]
        ims = [Image.open(out_dir / st["frames"][i]).convert("RGBA") for i in idxs]
        rows.append((name, ims, idxs))
    if not rows:
        return
    row_h = thumb + 28
    width = label_w + max(sum(min(thumb, max(im.size)) + pad for im in ims) for _, ims, _ in rows) + pad
    sheet = Image.new("RGB", (width, row_h * len(rows) + pad), (255, 255, 255))
    d = ImageDraw.Draw(sheet)
    for r, (name, ims, idxs) in enumerate(rows):
        y0 = pad + r * row_h
        d.text((pad, y0 + 4), name, fill=(0, 0, 0))
        x = label_w
        for im, fi in zip(ims, idxs):
            s = min(1.0, thumb / max(im.size))
            t = im.resize((max(1, round(im.size[0] * s)), max(1, round(im.size[1] * s))), Image.LANCZOS)
            bg = Image.new("RGBA", t.size, (200, 200, 200, 255))
            bg.alpha_composite(t)
            sheet.paste(bg.convert("RGB"), (x, y0 + 24))
            d.text((x, y0 + 12), str(fi), fill=(0, 0, 0))
            x += min(thumb, max(im.size)) + pad
    path.parent.mkdir(parents=True, exist_ok=True)
    sheet.save(path)


# ---------------------------------------------------------------- main processing

def form_dirname(key: str, form: int, min_form: int) -> str:
    if form == min_form:
        return key
    return f"{key}_{FORM_ROMAN.get(form, f'f{form}')}"


def process_persona(pdir: Path, key: str, info: dict, out_root: Path, max_side: int, sheet_dir: Path | None):
    print(f"[{key}] {pdir.name}")
    chosen = choose_files(pdir)
    forms = resolve_forms(chosen)
    if not forms:
        print("  no sprite files found, skipped")
        return None
    min_form = min(forms)
    # Load every distinct source once; scale is shared by all forms of a persona so the
    # relative size of states and forms is preserved.
    cache: dict[Path, tuple[list, list]] = {}
    raw_max = 0
    for res in forms.values():
        for path, _ in res.values():
            if path not in cache:
                cache[path] = load_frames(path)
                w, h = cache[path][0][0].size
                raw_max = max(raw_max, w, h)
    scale = min(1.0, max_side / raw_max) if raw_max else 1.0
    if scale < 1.0:
        print(f"  scale {scale:.4f} (raw max side {raw_max} -> {max_side})")

    # Clean old output for this persona (base key and form suffixes).
    dirnames = {f: form_dirname(key, f, min_form) for f in forms}
    for name in set(dirnames.values()) | {key, key + "_ii", key + "_iii"}:
        p = out_root / name
        if p.exists():
            shutil.rmtree(p)

    forms_map = {str(f): dirnames[f] for f in sorted(forms)}
    summary = {}
    for f in sorted(forms):
        res = forms[f]
        out_dir = out_root / dirnames[f]
        out_dir.mkdir(parents=True, exist_ok=True)
        states = {}
        ref_height = 0
        for logical in LOGICAL:
            if logical not in res:
                continue
            path, inherited = res[logical]
            frames, durs = cache[path]
            W, H = frames[0].size
            box = trim_union(frames) or (0, 0, W, H)
            ox = (box[0] - W / 2.0) * scale
            oy = (box[1] - H) * scale
            cropped = [fr.crop(box) for fr in frames]
            if scale < 1.0:
                bw, bh = cropped[0].size
                nsize = (max(1, round(bw * scale)), max(1, round(bh * scale)))
                cropped = [c.resize(nsize, Image.LANCZOS) for c in cropped]
            rels = []
            sub = out_dir / logical
            sub.mkdir(parents=True, exist_ok=True)
            for i, im in enumerate(cropped):
                rel = f"{logical}/{logical}_{i:03d}.png"
                im.save(out_dir / rel, optimize=True)
                rels.append(rel)
            # Feet anchor = the character's feet (not the canvas bottom): median over frames of
            # the figure's bottom row and center column. Effects in skill canvases do not move it.
            figs = [f for f in (figure_bounds(c) for c in cropped) if f is not None]
            if figs:
                ax = float(np.median([f[4] for f in figs]))
                ay = float(np.median([f[3] for f in figs]))
                fig_rel = [
                    round(float(np.median([f[0] for f in figs])) - ax, 2),
                    round(float(np.median([f[1] for f in figs])) - ay, 2),
                    round(float(np.median([f[2] for f in figs])) - ax, 2),
                    round(float(np.median([f[3] for f in figs])) - ay, 2),
                ]
                fig_h = float(np.median([f[3] - f[1] for f in figs]))
                off_pair = [round(-ax, 2), round(-ay, 2)]
            else:
                fig_rel, fig_h = None, 0.0
                off_pair = [round(ox, 2), round(oy, 2)]
            entry = {
                "frames": rels,
                "durations_ms": durs,
                "size": list(cropped[0].size),
                "offset": off_pair,
                "source_canvas": [W, H],
                "source_file": path.name,
            }
            if fig_rel is not None:
                entry["figure"] = fig_rel
                entry["figure_height"] = round(fig_h, 2)
            if inherited:
                entry["inherited_from_form"] = min_form
            if logical in HIT_STATES:
                entry["hit_frames"] = hit_frames(cropped)
            states[logical] = entry
            if logical == "idle":
                ref_height = entry.get("figure_height") or cropped[0].size[1]
        # Per-state figure scale: multiply the idle scale by this so the figure is idle-sized.
        for st_name, entry in states.items():
            fh = float(entry.get("figure_height") or 0.0)
            # A lying (dead) figure is not as tall as a standing one: its height says nothing about scale.
            if ref_height and fh > 0.0 and st_name not in NO_FIGURE_SCALE:
                fs = min(max(ref_height / fh, FIG_SCALE_MIN), FIG_SCALE_MAX)
            else:
                fs = 1.0
            entry["figure_scale"] = round(fs, 4)
        missing = [s for s in EXPECTED_STATES if s not in states]
        inherited_list = sorted(s for s, e in states.items() if e.get("inherited_from_form"))
        meta = {
            "persona_key": key,
            "form": f,
            "dir": dirnames[f],
            "forms": forms_map,
            "sinner": info["sinner"],
            "display_name": pdir.name,
            "folder_name": pdir.name,
            "unit_id": info.get("unit_id"),
            "note": info.get("note", ""),
            "scale": round(scale, 6),
            "max_side": max_side,
            "scale_ref_height": ref_height,
            "anchor": {
                "convention": "figure_feet",
                "detail": "offset = -(figure median center x, figure 99.5th-percentile bottom row) in stored px; the character's feet sit at the unit feet point. figure = [l, t, r, b] of the character relative to that anchor. figure_scale multiplies the idle scale so the figure height matches idle.",
                "units": "stored px (after scale)",
            },
            "missing_states": missing,
            "inherited_states": inherited_list,
            "states": states,
        }
        (out_dir / "meta.json").write_text(json.dumps(meta, ensure_ascii=False, indent=2), encoding="utf-8")
        if sheet_dir is not None:
            write_contact_sheet(out_dir, meta, sheet_dir / f"{dirnames[f]}.png")
        counts = {s: len(e["frames"]) for s, e in states.items()}
        print(f"  {dirnames[f]} (form {f}): {counts}")
        print(f"    missing: {missing}  inherited: {inherited_list}")
        summary[dirnames[f]] = counts
    return summary


def main() -> int:
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("--src", action="append", required=True, help="zip file, folder containing zips, or extracted persona folder(s); repeatable")
    ap.add_argument("--out", default=str(REPO_ROOT / "assets" / "sprites"))
    ap.add_argument("--map", default=str(REPO_ROOT / "tools" / "persona_map.json"))
    ap.add_argument("--max-side", type=int, default=512)
    ap.add_argument("--contact-sheets", default=None, help="directory for one contact sheet PNG per output dir")
    args = ap.parse_args()

    out_root = Path(args.out).resolve()
    out_root.mkdir(parents=True, exist_ok=True)
    pmap = load_map(Path(args.map))
    sheet_dir = Path(args.contact_sheets).resolve() if args.contact_sheets else None

    used_keys: set[str] = set()
    results = {}
    with tempfile.TemporaryDirectory(prefix="sprite_import_") as tmp:
        personas = discover(args.src, Path(tmp))
        if not personas:
            print("no persona folders found", file=sys.stderr)
            return 1
        for pdir in personas:
            name = nfc(pdir.name)
            entry = pmap.get(name)
            if entry:
                key = entry["persona_key"]
                info = {"sinner": entry.get("sinner", ""), "unit_id": entry.get("unit_id"), "note": entry.get("note", "")}
            else:
                key = auto_key(name)
                base, n = key, 2
                while key in used_keys:
                    key = f"{base}_{n}"
                    n += 1
                last = name.split()[-1] if name.split() else ""
                info = {"sinner": auto_key(last) or last, "unit_id": None, "note": ""}
                print(f"warning: '{name}' is not in persona_map.json; using key '{key}' with unit_id null", file=sys.stderr)
            if key in used_keys:
                print(f"error: persona_key '{key}' used twice, skipping {name}", file=sys.stderr)
                continue
            used_keys.add(key)
            summary = process_persona(pdir, key, info, out_root, args.max_side, sheet_dir)
            if summary is not None:
                results[key] = summary

    skins = {}
    for folder, entry in pmap.items():
        if entry.get("unit_id"):
            skins[entry["unit_id"]] = entry["persona_key"]
    (out_root / "skins.json").write_text(json.dumps(skins, ensure_ascii=False, indent=2, sort_keys=True), encoding="utf-8")
    print(f"done: {len(results)} persona(s) -> {out_root}; skins.json has {len(skins)} unit mapping(s)")
    return 0


if __name__ == "__main__":
    sys.exit(main())
