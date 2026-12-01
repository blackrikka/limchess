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

Variants: a persona pack may ship alternate full sets with a leading prefix
(Masked_, Procuration_, Reversed_, ...). Each prefix is a variant (skin) of the same
persona. The plain (unprefixed) set is the default; persona_map.json can set
"default_variant" (used when the plain set is incomplete) and "variant_by_star"
(e.g. {"2": "masked"}) so the runtime picks a skin by star level.
Prefixes listed in IGNORED_PREFIXES (e.g. Old_) are skipped.

Output per persona (see docs/SPRITES.md):
    assets/sprites/<key>/meta.json            plain set, form I (or the lowest form present)
    assets/sprites/<key>_ii/, <key>_iii/      forms II / III when the pack has II_/III_ files
    assets/sprites/<key>__<variant>/...       same layout for each variant set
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
# Leading words that are NOT variants (old/superseded files in some packs).
IGNORED_PREFIXES = {"af", "old"}

# Logical states exposed to the game, with the raw source keys that can provide them
# (first match wins). Keys in `LOGICAL` are the names used in meta.json and folders.
LOGICAL = {
    "idle": ["idle_gif", "idle_static"],
    "idle2_pose": ["idle2_pose"],
    "move": ["move"],
    "hurt": ["hurt"],
    "guard": ["guard"],
    "evade": ["evade"],
    "dead": ["dead"],
    "special_guard": ["special_guard"],
    "skill_1": ["skill_1"],
    "skill_1_enhanced": ["skill_1_enhanced"],
    "skill1_pose": ["skill1_pose"],
    "skill_2": ["skill_2"],
    "skill_2_enhanced": ["skill_2_enhanced"],
    "skill2_pose": ["skill2_pose"],
    "skill_3": ["skill_3"],
    "skill_3b": ["skill_3b"],
    "skill3_pose": ["skill3_pose"],
    "counter": ["counter"],
    "counter_pose": ["counter_pose"],
    "critique": ["critique"],
    "critique_idle": ["critique_idle"],
    "mask_on": ["mask_on"],
}
# States whose absence is reported in missing_states (the others are optional extras).
EXPECTED_STATES = ["idle", "move", "hurt", "guard", "evade", "dead", "skill_1", "skill_2", "skill_3"]
# Only these are animated sequences that get hit-frame detection.
HIT_STATES = {"skill_1", "skill_2", "skill_3", "skill_3b", "skill_1_enhanced", "skill_2_enhanced", "counter", "critique"}

# (source key, filename regex on the lowercased name without form/variant prefix)
STATE_RULES = [
    ("idle_gif", r"idle_animation\.gif"),
    ("idle_static", r"idle_sprite\.png"),
    ("idle2_pose", r"idle_?2_sprite\.png"),
    ("critique_idle", r"critique_idle_animation\.gif"),
    ("critique", r"critique\.gif"),
    ("mask_on", r"mask\.gif"),
    ("move", r"moving_sprite\.png"),
    ("hurt", r"hurt_sprite\.png"),
    ("guard", r"guard_sprite\.png"),
    ("special_guard", r"special_guard_sprite\.(?:gif|png)"),
    ("evade", r"evade_sprite\.png"),
    ("dead", r"dead_sprite\.png"),
    ("skill3_pose", r"skill3_sprite\.png"),
    ("skill1_pose", r"skill1_enhanced_attack_sprite\.png"),
    ("skill2_pose", r"skill2_enhanced_attack_sprite\.png"),
    ("skill_1", r"skill_?1\.(?:gif|png)"),
    ("skill_1_enhanced", r"skill_1_enhanced\.(?:gif|png)"),
    ("skill_2", r"skill_?2\.(?:gif|png)"),
    ("skill_2_enhanced", r"skill_2_enhanced\.(?:gif|png)"),
    ("skill_3", r"skill_?3\.(?:gif|png)"),
    ("skill_3b", r"skill_3-2\.(?:gif|png)"),
    ("counter", r"counter\.(?:gif|png)"),
    ("counter", r"skill_clashable_counter_\w+\.(?:gif|png)"),
    ("counter_pose", r"enhanced_counter_sprite\.png"),
]
FORM_PREFIX = re.compile(r"^(II|III)_(?=.)")
VARIANT_PREFIX = re.compile(r"^([A-Za-z]+)_(?=.)")
FORM_ROMAN = {2: "ii", 3: "iii"}


def nfc(s: str) -> str:
    return unicodedata.normalize("NFC", s)


def _match_state(low: str):
    for key, core in STATE_RULES:
        if re.fullmatch(r"(?:af_2025_\S*?_)?" + core, low):
            return key, low.startswith("af_2025_")
    return None


# Leading words that modify a state instead of naming a skin: 'Critique_Idle_Animation.gif'.
# Maps (modifier, plain state) -> state name.
MODIFIER_STATES = {"critique": {"idle_gif": "critique_idle"}}


def _match_prefixed(low: str):
    """'Masked_Idle_Sprite.png' -> ('idle_static', False, 'masked'); 'Critique_Masked_Idle_Animation.gif' ->
    ('critique_idle', False, 'masked'). Returns (key, is_af, variant) or None."""
    m = VARIANT_PREFIX.match(low)
    if not m or m.group(1) in IGNORED_PREFIXES:
        return None
    word, rest = m.group(1), low[m.end():]
    hit = _match_state(rest)
    if hit:
        return hit[0], hit[1], word
    if word in MODIFIER_STATES:
        m2 = VARIANT_PREFIX.match(rest)
        if m2 and m2.group(1) not in IGNORED_PREFIXES:
            hit2 = _match_state(rest[m2.end():])
            if hit2 and hit2[0] in MODIFIER_STATES[word]:
                return MODIFIER_STATES[word][hit2[0]], hit2[1], m2.group(1)
        return None
    # Multi-word variant prefix: 'Hardblood_Armor_Skill_1.gif' -> variant 'hardblood_armor'.
    toks = low.split("_")
    for n in (2, 3):
        if len(toks) <= n or any(t in IGNORED_PREFIXES or not t for t in toks[:n]):
            break
        hit = _match_state("_".join(toks[n:]))
        if hit:
            return hit[0], hit[1], "_".join(toks[:n])
    return None


# Words that name a skin inside a long title ('Lobotomy_E.G.O_..._Ryoshu_Alert_Evade_Sprite.png').
NOISE_VARIANT_WORDS = {"alert", "devouring"}


def _match_any(low: str):
    """Plain match, then one variant/modifier prefix."""
    hit = _match_state(low)
    if hit:
        return hit[0], hit[1], ""
    p = _match_prefixed(low)
    return p


def _match_with_noise(low: str):
    """Last resort for long file names: a long title prefix ('Lobotomy_EGO_..._Rodion_') and/or a
    trailing variant tag after the state ('..._Idle_Animation_Despair.gif'). The title prefix is only
    dropped when it has at least 3 words, so short names are never reinterpreted."""
    hit = _match_any(low)
    if hit:
        return hit
    stem, dot, ext = low.rpartition(".")
    if not dot:
        return None
    toks = stem.split("_")
    # Plain state names first at every title offset, so a title word ('..._Rodion_Skill_1') is never
    # mistaken for a variant prefix; variant prefixes are only tried when no plain name matches.
    for pass_plain in (True, False):
        for k in range(3, len(toks)):
            cand = "_".join(toks[k:]) + "." + ext
            hit = _match_state(cand) if pass_plain else _match_prefixed(cand)
            if hit:
                if not pass_plain:
                    return hit
                word = toks[k - 1] if k >= 1 else ""
                return (hit[0], hit[1], word if word in NOISE_VARIANT_WORDS else "")
    # trailing tag: '<core>_<tag>.ext' where core matches
    for k in range(0, len(toks) - 1):
        cand_stem = "_".join(toks[k:-1])
        cand = cand_stem + "." + ext
        if k > 0 and k < 3:
            continue
        hit = _match_any(cand)
        if hit and hit[2] == "":
            return hit[0], hit[1], toks[-1]
    return None


def classify(name: str):
    """Return (variant, form, source_key, is_af_duplicate) for a sprite file name, or None.

    variant is "" for the plain set. Prefixes are tried after the form prefix (II_/III_) and
    only when the bare name does not match a state, so 'Masked_Idle_Sprite.png' -> ('masked', ...).
    """
    name = nfc(name)
    form = 1
    rest = name
    m = FORM_PREFIX.match(name)
    if m:
        form = {"II": 2, "III": 3}[m.group(1)]
        rest = name[m.end():]
    hit = _match_with_noise(rest.lower())
    if hit is None:
        return None
    key, is_af, variant = hit
    return variant, form, key, is_af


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


def merge_persona_parts(name: str, parts: list[Path], tmp: Path, idx: int) -> Path:
    """Union of several folders that hold parts of one persona (same folder name in two packs).

    A file present in several parts is taken from the largest copy; differing duplicates are
    reported as conflicts. Nothing is executed; files are only copied.
    """
    dest = tmp / f"merged{idx:03d}" / name
    dest.mkdir(parents=True, exist_ok=True)
    sources: dict[str, Path] = {}
    for part in parts:
        for dirpath, _, files in os.walk(part):
            for f in files:
                src = Path(dirpath) / f
                rel = nfc(str(src.relative_to(part)))
                if rel not in sources:
                    sources[rel] = src
                    continue
                cur = sources[rel]
                if src.stat().st_size != cur.stat().st_size or src.read_bytes() != cur.read_bytes():
                    print(f"  conflict in '{name}': {rel} differs between parts; keeping the larger file")
                    if src.stat().st_size > cur.stat().st_size:
                        sources[rel] = src
    for rel, src in sources.items():
        out = dest / rel
        out.parent.mkdir(parents=True, exist_ok=True)
        shutil.copyfile(src, out)
    print(f"  merged {len(parts)} part(s) of '{name}': {len(sources)} file(s)")
    return dest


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
    # Group persona folders by name: the same name in several packs means parts of one persona.
    groups: dict[str, list[Path]] = {}
    order: list[str] = []
    for r in roots:
        for d in find_persona_dirs(r):
            n = nfc(d.name)
            if n not in groups:
                groups[n] = []
                order.append(n)
            if d not in groups[n]:
                groups[n].append(d)
    personas: list[Path] = []
    for i, n in enumerate(order):
        parts = groups[n]
        if len(parts) == 1:
            personas.append(parts[0])
        else:
            personas.append(merge_persona_parts(n, parts, tmp, i))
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
# Uniform character size (one constant per animation): the body height of an animation is the median
# of its tallest BODY_TALL_FRAC frames (poses and effects ignored), measured on rows that are not much
# wider than the body (weapon swings / effects are dropped). state_scale = idle body / animation body.
BODY_ROW_FRAC = 0.10
BODY_ROW_WIDTH_MAX = 2.2     # rows wider than this x the median row width are weapons / effects
BODY_TALL_FRAC = 0.30
STATE_SCALE_MIN, STATE_SCALE_MAX = 0.5, 4.5
EFFECT_CANVAS_MAX = 1024      # longest side (stored px x state scale) before an animation is stored smaller
NO_FIGURE_SCALE = {"dead"}  # states whose figure height is not a scale cue (keep idle scale)


def figure_bounds(im: Image.Image):
    """(left, top, right, bottom, cx) of the character in one RGBA frame, or None if empty.

    bottom is the 99.5th percentile row of the figure pixels (feet line); cx is the median
    column. Falls back to all opaque pixels when the dark mask finds too few pixels.
    Dark-outfit and bright-outfit personas both work: the dark mask is only used when it
    finds enough pixels, otherwise every opaque pixel counts.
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


def common_word_prefix(names: list[str]) -> str:
    """Longest prefix shared by every name, cut after its last '_' (e.g. a long pack title + '_')."""
    if not names:
        return ""
    cp = os.path.commonprefix(names)
    if "_" not in cp:
        return ""
    return cp[: cp.rfind("_") + 1]


def body_height(im: Image.Image):
    """Body height (stored px) of one RGBA frame: rows that are wide enough but not weapon-wide, or None."""
    a = np.asarray(im, dtype=np.int32)
    r, g, b, al = a[..., 0], a[..., 1], a[..., 2], a[..., 3]
    opaque = al >= FIG_ALPHA
    mx = np.maximum(np.maximum(r, g), b)
    mn = np.minimum(np.minimum(r, g), b)
    lum = (r * 299 + g * 587 + b * 114) // 1000
    dark = opaque & ((mx - mn) < FIG_SAT_MAX) & (lum < FIG_LUM_MAX)
    mask = dark if int(dark.sum()) >= FIG_MIN_PIXELS else opaque
    rows = mask.sum(axis=1).astype(float)
    nz = rows[rows > 0]
    if nz.size == 0:
        return None
    med_w = float(np.median(nz))
    usable = rows.copy()
    usable[usable > BODY_ROW_WIDTH_MAX * med_w] = 0.0
    if usable.max() <= 0:
        return None
    idx = np.nonzero(usable >= BODY_ROW_FRAC * usable.max())[0]
    return float(idx.max() + 1 - idx.min())


def choose_files(pdir: Path) -> dict:
    """Map (variant, form, source_key) -> chosen file path. Plain names beat AF_2025_ duplicates.

    A prefix shared by ALL files of the persona folder (e.g. 'The_House_of_Spiders_..._Rodion_')
    is stripped before state matching, but only when stripping makes more files match.
    """
    all_files = [(dirpath, f) for dirpath, _, files in os.walk(pdir) for f in files]
    names = [nfc(f) for _, f in all_files]
    prefix = common_word_prefix(names)
    if prefix:
        plain_hits = sum(1 for n in names if classify(n) is not None)
        stripped_hits = sum(1 for n in names if n.startswith(prefix) and classify(n[len(prefix):]) is not None)
        if stripped_hits <= plain_hits:
            prefix = ""
    if prefix:
        print(f"  common file prefix stripped: '{prefix}'")
    cands: dict[tuple[str, int, str], list[tuple[bool, str, Path]]] = {}
    for dirpath, f in all_files:
        name = nfc(f)
        if prefix and name.startswith(prefix):
            name = name[len(prefix):]
        c = classify(name)
        if c is None:
            continue
        variant, form, key, is_af = c
        cands.setdefault((variant, form, key), []).append((is_af, nfc(f), Path(dirpath) / f))
    chosen = {}
    for k, lst in cands.items():
        lst.sort(key=lambda t: (t[0], t[1]))
        if len(lst) > 1:
            print(f"  note: {k[0] or 'plain'}/{k[2]} (form {k[1]}) has {len(lst)} candidates, using {lst[0][2].name}")
        chosen[k] = lst[0][2]
    return chosen


def resolve_forms(chosen: dict) -> dict[int, dict[str, tuple[Path, bool]]]:
    """chosen: (form, source_key) -> path (one variant set). Returns form -> logical state -> (path, inherited)."""
    forms = sorted({f for f, _ in chosen})
    out: dict[int, dict[str, tuple[Path, bool]]] = {}
    if not forms:
        return out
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

def form_dirname(base: str, form: int, min_form: int) -> str:
    if form == min_form:
        return base
    return f"{base}_{FORM_ROMAN.get(form, f'f{form}')}"


def robust_body(vals: list[float]) -> float:
    """Reference body height of an animation: median of its tallest ~30% of frames (standing-like poses)."""
    if not vals:
        return 0.0
    srt = sorted(vals, reverse=True)
    k = max(1, round(BODY_TALL_FRAC * len(srt)))
    top = sorted(srt[:k])
    return float(top[len(top) // 2])


def write_set(out_root: Path, base: str, forms: dict, cache: dict, scale: float, max_side: int,
              info: dict, display: str, variant: str, ref_by_form: dict | None, sheet_dir: Path | None):
    """Write every form of one sprite set (the plain set or one variant).

    Uniform character size, one constant per animation:
      ref      = robust idle body height of this form (tallest 30% of idle frames)
      anim_ref = robust body height of an animation (same rule, poses and effects ignored)
      state_scale = ref / anim_ref, clamped to [STATE_SCALE_MIN, STATE_SCALE_MAX], times any
                    persona 'state_scale' override. The SAME constant applies to every frame of the
                    animation, so lunges and crouches keep their natural size.
    Animations whose scaled canvas would exceed EFFECT_CANVAS_MAX are stored at a smaller size
    (state_scale is divided by the same factor, so the displayed size does not change).
    """
    min_form = min(forms)
    dirnames = {f: form_dirname(base, f, min_form) for f in forms}
    forms_map = {str(f): dirnames[f] for f in sorted(forms)}
    own_ref: dict[int, float] = {}
    summary: dict[str, dict] = {}
    for f in sorted(forms):
        res = forms[f]
        out_dir = out_root / dirnames[f]
        out_dir.mkdir(parents=True, exist_ok=True)
        # 1) crop + measure every state (in memory)
        pending: dict[str, dict] = {}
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
            bh_list = [body_height(c) for c in cropped]
            valid = [v for v in bh_list if v is not None]
            bh_list = [(float(np.median(valid)) if v is None else v) for v in bh_list] if valid else []
            figs = [fg for fg in (figure_bounds(c) for c in cropped) if fg is not None]
            if figs:
                ax = float(np.median([fg[4] for fg in figs]))
                ay = float(np.median([fg[3] for fg in figs]))
                fig_rel = [
                    round(float(np.median([fg[0] for fg in figs])) - ax, 2),
                    round(float(np.median([fg[1] for fg in figs])) - ay, 2),
                    round(float(np.median([fg[2] for fg in figs])) - ax, 2),
                    round(float(np.median([fg[3] for fg in figs])) - ay, 2),
                ]
                fig_h = float(np.median([fg[3] - fg[1] for fg in figs]))
                off_pair = [round(-ax, 2), round(-ay, 2)]
            else:
                fig_rel, fig_h = None, 0.0
                off_pair = [round(ox, 2), round(oy, 2)]
            pending[logical] = {
                "cropped": cropped, "durs": durs, "inherited": inherited, "path": path,
                "W": W, "H": H, "fig_rel": fig_rel, "fig_h": fig_h, "off": off_pair,
                "body": bh_list,
                "hits": hit_frames(cropped) if logical in HIT_STATES else None,
            }
        # 2) one reference per form, one constant per animation
        idle_body = pending["idle"]["body"] if "idle" in pending else []
        ref = robust_body(idle_body) if idle_body else robust_body(
            [v for e in pending.values() for v in e["body"]]) or 1.0
        own_ref[f] = ref
        fix_fh = float(info.get("figure_height_px") or 0.0)
        scale_ref = fix_fh if fix_fh > 0.0 else ref
        # persona-wide 'state_scale' first, then 'state_scale_by_form' {"1"|"2"|"3": {...}} for this form
        # (per-form multipliers, applied on top of the persona-wide ones; see docs/SPRITES.md)
        overrides = {str(k): float(v) for k, v in (info.get("state_scale") or {}).items()}
        for k, v in ((info.get("state_scale_by_form") or {}).get(str(f)) or {}).items():
            overrides[str(k)] = overrides.get(str(k), 1.0) * float(v)
        for name, e in pending.items():
            if name in NO_FIGURE_SCALE:
                s_state = 1.0  # a lying figure keeps the idle scale
            else:
                anim_ref = robust_body(e["body"]) or ref
                s_state = min(max(ref / anim_ref, STATE_SCALE_MIN), STATE_SCALE_MAX)
            s_state *= overrides.get(name, 1.0)
            e["s"] = s_state
            # 3) keep oversized effect canvases bounded: store smaller, scale up by the same factor
            longest = max(e["cropped"][0].size)
            r = 1.0
            if s_state * longest > EFFECT_CANVAS_MAX:
                r = EFFECT_CANVAS_MAX / (s_state * longest)
            e["r"] = r
        # 4) save and write entries
        states = {}
        for name, e in pending.items():
            r = e["r"]
            sub = out_dir / name
            sub.mkdir(parents=True, exist_ok=True)
            rels = []
            for i, im in enumerate(e["cropped"]):
                if r < 1.0:
                    im = im.resize((max(1, round(im.size[0] * r)), max(1, round(im.size[1] * r))), Image.LANCZOS)
                rel = f"{name}/{name}_{i:03d}.png"
                im.save(out_dir / rel, optimize=True)
                rels.append(rel)
            cw, ch = e["cropped"][0].size
            entry = {
                "frames": rels,
                "durations_ms": e["durs"],
                "size": [max(1, round(cw * r)), max(1, round(ch * r))],
                "offset": [round(e["off"][0] * r, 2), round(e["off"][1] * r, 2)],
                "source_canvas": [e["W"], e["H"]],
                "source_file": e["path"].name,
                "state_scale": round(e["s"] / r, 4),
                "figure_scale": round(e["s"] / r, 4),
                "display_scale": round(e["s"], 4),   # the uniform-size constant (before any canvas shrink)
                "canvas_shrink": round(r, 4),         # frames stored at this fraction; state_scale = display / shrink
                "body_ref_px": round(robust_body(e["body"]) if e["body"] else 0.0, 2),
                "body_px": [round(v, 2) for v in e["body"]],
            }
            if e["fig_rel"] is not None:
                entry["figure"] = [round(v * r, 2) for v in e["fig_rel"]]
                entry["figure_height"] = round(e["fig_h"] * r, 2)
            if e["inherited"]:
                entry["inherited_from_form"] = min_form
            if e["hits"] is not None:
                entry["hit_frames"] = e["hits"]
            states[name] = entry
        missing = [s for s in EXPECTED_STATES if s not in states]
        inherited_list = sorted(s for s, e in states.items() if e.get("inherited_from_form"))
        meta = {
            "persona_key": info["key"],
            "variant": variant,
            "form": f,
            "dir": dirnames[f],
            "forms": forms_map,
            "sinner": info["sinner"],
            "display_name": display,
            "folder_name": display,
            "unit_id": info.get("unit_id"),
            "note": info.get("note", ""),
            "scale": round(scale, 6),
            "max_side": max_side,
            "scale_ref_height": round(float(scale_ref), 2),
            "measured_idle_body": round(ref, 2),
            "anchor": {
                "convention": "figure_feet",
                "detail": "offset = -(figure median center x, figure 99.5th-percentile bottom row) in stored px; the feet sit at the unit feet point. figure = [l, t, r, b] relative to that anchor. state_scale is ONE constant per animation (idle body / animation body, robust), applied to every frame.",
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
        label = variant or "plain"
        print(f"  [{label}] {dirnames[f]} (form {f}): {counts}")
        print(f"    ref idle body {ref:.1f}px  state_scale " + ", ".join(f"{k}={v['state_scale']}" for k, v in states.items() if k in ("idle", "skill_1", "skill_2", "skill_3")))
        print(f"    missing: {missing}  inherited: {inherited_list}")
        summary[dirnames[f]] = counts
    return forms_map, own_ref, summary


def process_persona(pdir: Path, key: str, info: dict, out_root: Path, max_side: int, sheet_dir: Path | None):
    print(f"[{key}] {pdir.name}")
    chosen = choose_files(pdir)
    sets: dict[str, dict] = {}
    for (variant, form, src), path in chosen.items():
        sets.setdefault(variant, {})[(form, src)] = path
    plain = resolve_forms(sets.get("", {}))
    if not plain:
        print("  no plain sprite set found, skipped")
        return None
    variant_sets = {v: resolve_forms(s) for v, s in sets.items() if v}
    variant_sets = {v: f for v, f in variant_sets.items() if f}
    # Load every distinct source once; scale is shared by all sets and forms of a persona so
    # the relative size of states, forms and variants is preserved.
    cache: dict[Path, tuple[list, list]] = {}
    raw_max = 0
    for forms in [plain, *variant_sets.values()]:
        for res in forms.values():
            for path, _ in res.values():
                if path not in cache:
                    cache[path] = load_frames(path)
                    w, h = cache[path][0][0].size
                    raw_max = max(raw_max, w, h)
    scale = min(1.0, max_side / raw_max) if raw_max else 1.0
    if scale < 1.0:
        print(f"  scale {scale:.4f} (raw max side {raw_max} -> {max_side})")

    # Clean old output for this persona: base key, its form suffixes, and all variant dirs.
    for p in list(out_root.iterdir()) if out_root.exists() else []:
        if p.name in {key, key + "_ii", key + "_iii"} or p.name.startswith(key + "__"):
            shutil.rmtree(p)

    _, own_ref, summary = write_set(out_root, key, plain, cache, scale, max_side, {**info, "key": key},
                                    pdir.name, "", None, sheet_dir)
    variants_meta = {}
    for v in sorted(variant_sets):
        vmap, _, vsum = write_set(out_root, f"{key}__{v}", variant_sets[v], cache, scale, max_side,
                                  {**info, "key": key}, pdir.name, v, own_ref, sheet_dir)
        variants_meta[v] = {"forms": vmap}
        summary.update(vsum)

    # Root meta (plain form I): variant table and selection hints for SpriteLibrary.
    default_variant = str(info.get("default_variant") or "")
    if default_variant and default_variant not in variants_meta:
        print(f"  warning: default_variant '{default_variant}' has no set; using plain")
        default_variant = ""
    by_star = {str(k): str(v) for k, v in (info.get("variant_by_star") or {}).items()}
    bad_star = [v for v in by_star.values() if v not in variants_meta]
    if bad_star:
        print(f"  warning: variant_by_star refers to missing sets {bad_star}; ignored")
        by_star = {k: v for k, v in by_star.items() if v in variants_meta}
    root_path = out_root / key / "meta.json"
    root = json.loads(root_path.read_text(encoding="utf-8"))
    root["variants"] = variants_meta
    root["default_variant"] = default_variant
    root["variant_by_star"] = by_star
    root_path.write_text(json.dumps(root, ensure_ascii=False, indent=2), encoding="utf-8")
    if variants_meta:
        print(f"  variants: {sorted(variants_meta)} default='{default_variant}' by_star={by_star}")
    return summary


def ensure_gdignore(path: Path) -> None:
    """Create `path` (if needed) and an empty `.gdignore` inside it. Godot then skips the folder when
    importing, so its ~20k PNGs are not turned into textures (that took >300 s). The game loads these
    files at runtime with Image.load_from_file (SpriteLibrary), so no import is needed. Idempotent."""
    path.mkdir(parents=True, exist_ok=True)
    marker = path / ".gdignore"
    if not marker.exists():
        marker.touch()


def main() -> int:
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("--src", action="append", required=True, help="zip file, folder containing zips, or extracted persona folder(s); repeatable")
    ap.add_argument("--out", default=str(REPO_ROOT / "assets" / "sprites"))
    ap.add_argument("--map", default=str(REPO_ROOT / "tools" / "persona_map.json"))
    ap.add_argument("--max-side", type=int, default=512)
    ap.add_argument("--contact-sheets", default=None, help="directory for one contact sheet PNG per output dir")
    ap.add_argument("--only", nargs="+", default=None, metavar="PERSONA_KEY",
                    help="import only these persona_keys (fast re-import after an override change)")
    args = ap.parse_args()
    only = set(args.only) if args.only else None

    out_root = Path(args.out).resolve()
    ensure_gdignore(out_root)
    pmap = load_map(Path(args.map))
    sheet_dir = Path(args.contact_sheets).resolve() if args.contact_sheets else None

    used_keys: set[str] = set()
    results = {}
    unmapped: list[str] = []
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
                info = {"sinner": entry.get("sinner", ""), "unit_id": entry.get("unit_id"),
                        "note": entry.get("note", ""), "default_variant": entry.get("default_variant", ""),
                        "variant_by_star": entry.get("variant_by_star", {}),
                        "state_scale": entry.get("state_scale", {}),
                        "state_scale_by_form": entry.get("state_scale_by_form", {}),
                        "figure_height_px": entry.get("figure_height_px")}
            else:
                key = auto_key(name)
                base, n = key, 2
                while key in used_keys:
                    key = f"{base}_{n}"
                    n += 1
                last = name.split()[-1] if name.split() else ""
                info = {"sinner": auto_key(last) or last, "unit_id": None, "note": ""}
                unmapped.append(name)
                print(f"warning: '{name}' is not in persona_map.json; using key '{key}' with unit_id null", file=sys.stderr)
            if only is not None and key not in only:
                continue
            if key in used_keys:
                print(f"error: persona_key '{key}' used twice, skipping {name}", file=sys.stderr)
                continue
            used_keys.add(key)
            summary = process_persona(pdir, key, info, out_root, args.max_side, sheet_dir)
            if summary is not None:
                results[key] = summary

    skins = {}
    for folder, entry in pmap.items():
        # Keep every persona whose output exists (a run over a subset of packs must not drop the others).
        if entry.get("unit_id") and (out_root / entry["persona_key"] / "meta.json").exists():
            skins[entry["unit_id"]] = entry["persona_key"]
    (out_root / "skins.json").write_text(json.dumps(skins, ensure_ascii=False, indent=2, sort_keys=True), encoding="utf-8")
    print(f"done: {len(results)} persona(s) -> {out_root}; skins.json has {len(skins)} unit mapping(s)")
    if unmapped:
        print(f"unmapped personas (unit_id null): {unmapped}")
    return 0


if __name__ == "__main__":
    sys.exit(main())
