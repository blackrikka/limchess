#!/usr/bin/env python3
"""One-command ingest of persona sprite zips into assets/sprites/ (gitignored, local only).

Usage (from the repo root):
    python3 -I tools/ingest_uploads.py <zip-or-dir> [<zip-or-dir> ...] [--contact-sheets DIR]
                                       [--dry-run] [--store-only] [--force] [--batch N]

Pipeline (incremental: a re-run only touches zips that are new or changed):
  1. Store. Each zip is hashed (sha256) and compared with assets/sprite_parts/_manifest.json.
     A zip whose hash is already recorded (and whose parts folder exists) is skipped. Other zips
     are extracted into a fresh empty temp dir (safe extraction: no absolute paths, '..' or symlinks;
     nothing is executed) and their persona folders are copied into the persistent parts store
     assets/sprite_parts/<zip stem>/<persona folder>/. A zip already stored before the manifest existed
     is recorded with its current hash (bootstrap).
  2. Map. tools/gen_persona_rows.py --map-only adds tools/persona_map.json entries for persona folders
     that are not mapped yet (persona_key, sinner, unit_id, note).
  3. Import. Every persona whose folder name came from a newly stored zip (new or split-pack parts)
     is imported with tools/import_sprites.py --only <keys>, in batches of --batch (default 20).
  4. Rows. tools/gen_persona_rows.py (full) adds tools/persona_map.json rows' missing PersonaUnits
     ROWS in resources/data/persona_units.gd. Coin counts use the imported meta.json frame counts.

--store-only stops after step 1. --dry-run lists what would be stored and writes nothing.
--force re-stores every given zip even when the manifest already has it.
Prints the persona keys, the unit id each one maps to, failures, and the next steps.
"""
from __future__ import annotations

import argparse
import hashlib
import json
import shutil
import subprocess
import sys
import tempfile
import zipfile
from pathlib import Path

TOOLS = Path(__file__).resolve().parent
sys.path.insert(0, str(TOOLS))
import import_sprites as imp  # noqa: E402  (same directory; extraction and discovery helpers)

MANIFEST_NAME = "_manifest.json"


def collect_zips(inputs: list[str]) -> list[Path]:
    zips: list[Path] = []
    for s in inputs:
        p = Path(s).expanduser().resolve()
        if p.is_file() and p.suffix.lower() == ".zip":
            zips.append(p)
        elif p.is_dir():
            zips.extend(sorted(p.glob("*.zip")))
        else:
            print(f"warning: skipped (not a zip or folder): {s}", file=sys.stderr)
    return zips


def sha256_of(path: Path) -> str:
    h = hashlib.sha256()
    with open(path, "rb") as f:
        for chunk in iter(lambda: f.read(1 << 20), b""):
            h.update(chunk)
    return h.hexdigest()


def load_manifest(path: Path) -> dict:
    if not path.exists():
        return {}
    return json.loads(path.read_text(encoding="utf-8"))


def save_manifest(path: Path, manifest: dict) -> None:
    path.parent.mkdir(parents=True, exist_ok=True)
    path.write_text(json.dumps(manifest, ensure_ascii=False, indent=2, sort_keys=True) + "\n", encoding="utf-8")


def zipfile_error():
    return zipfile.BadZipFile


def run_tool(args: list[str]) -> int:
    return subprocess.call([sys.executable, "-I", *args])


def map_keys(map_path: Path) -> dict:
    return imp.load_map(map_path)


def main() -> int:
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("inputs", nargs="*", help="zip files or folders containing zips")
    ap.add_argument("--out", default=str(imp.REPO_ROOT / "assets" / "sprites"))
    ap.add_argument("--map", default=str(imp.REPO_ROOT / "tools" / "persona_map.json"))
    ap.add_argument("--parts", default=str(imp.REPO_ROOT / "assets" / "sprite_parts"),
                    help="persistent store of extracted persona folders: <parts>/<zip stem>/<persona folder>/")
    ap.add_argument("--max-side", type=int, default=512)
    ap.add_argument("--contact-sheets", default=None)
    ap.add_argument("--dry-run", action="store_true", help="hash and list what would be stored; write nothing")
    ap.add_argument("--store-only", action="store_true", help="store zips only (no map, import or rows)")
    ap.add_argument("--force", action="store_true", help="re-store the given zips even if the manifest has them")
    ap.add_argument("--batch", type=int, default=20, help="personas per importer call (default 20)")
    args = ap.parse_args()

    parts_root = Path(args.parts).resolve()
    manifest_path = parts_root / MANIFEST_NAME
    zips = collect_zips(args.inputs)
    if not zips:
        print("no zip files found", file=sys.stderr)
        return 1

    manifest = load_manifest(manifest_path)
    todo: list[tuple[Path, str]] = []
    for z in zips:
        digest = sha256_of(z)
        entry = manifest.get(z.stem)
        stored = parts_root / z.stem
        if not args.force and stored.is_dir() and entry is None:
            # Stored before the manifest existed: record the current hash (bootstrap).
            names = sorted(imp.nfc(d.name) for d in imp.find_persona_dirs(stored))
            manifest[z.stem] = {"sha256": digest, "personas": names, "imported": True, "bootstrapped": True}
            print(f"skip {z.name}: already stored (manifest bootstrapped)")
            continue
        if not args.force and stored.is_dir() and entry and entry.get("sha256") == digest:
            print(f"skip {z.name}: unchanged (sha256 in manifest)")
            continue
        todo.append((z, digest))
    if args.dry_run:
        for z, digest in todo:
            print(f"would store {z.name} ({digest[:12]})")
        print(f"dry run: {len(todo)} zip(s) to store, nothing written")
        return 0
    # Both folders hold PNGs that Godot must not import (see import_sprites.ensure_gdignore).
    imp.ensure_gdignore(parts_root)
    imp.ensure_gdignore(Path(args.out).resolve())
    if not todo and not args.store_only:
        print("nothing new to store")
    save_manifest(manifest_path, manifest)

    # 1. Store: each zip -> its own fresh temp dir -> persona folders into the parts store.
    touched: set[str] = set()  # persona folder names that came from a newly stored zip
    with tempfile.TemporaryDirectory(prefix="ingest_sprites_") as tmp_s:
        tmp = Path(tmp_s)
        for i, (z, digest) in enumerate(todo, 1):
            dest = tmp / f"pack{i:03d}"
            try:
                imp.extract_zip(z, dest)
            except (ValueError, zipfile_error()) as e:
                print(f"error: {z.name}: {e}", file=sys.stderr)
                return 2
            stored = parts_root / z.stem
            if stored.exists():
                shutil.rmtree(stored)
            found = imp.find_persona_dirs(dest)
            names = []
            for pdir in found:
                name = imp.nfc(pdir.name)
                shutil.copytree(pdir, stored / pdir.name)
                names.append(name)
                touched.add(name)
            manifest[z.stem] = {"sha256": digest, "personas": sorted(names), "imported": False}
            save_manifest(manifest_path, manifest)
            print(f"stored {z.name}: {len(found)} persona folder(s): {sorted(names)}")
            shutil.rmtree(dest, ignore_errors=True)

    if args.store_only:
        print(f"stored {len(todo)} zip(s); manifest {manifest_path} (run again without --store-only to map and import)")
        return 0
    # Zips stored but not yet mapped/imported (this run or an earlier --store-only run).
    pending = [stem for stem, e in manifest.items() if not e.get("imported", False)]
    for stem in pending:
        touched.update(manifest[stem].get("personas", []))
    if not touched:
        print("no new or changed persona folders; nothing to map or import")
        return 0
    print(f"pending zip(s) to map and import: {len(pending)}")

    # 2. Map: entries for the newly stored persona folders that are not mapped yet.
    map_path = Path(args.map).resolve()
    before = set(map_keys(map_path).keys())
    rc = run_tool([str(TOOLS / "gen_persona_rows.py"), "--map-only", "--map", str(map_path),
                   "--parts", str(parts_root)])
    if rc != 0:
        print("gen_persona_rows.py --map-only failed", file=sys.stderr)
        return rc
    after_map = map_keys(map_path)
    # 3. Import: keys of every touched persona folder (new mappings and re-grouped split packs).
    keys = sorted({after_map[n]["persona_key"] for n in touched if n in after_map})
    new_keys = sorted(after_map[n]["persona_key"] for n in after_map if after_map[n]["persona_key"] not in before)
    print(f"\n{len(keys)} persona key(s) to import ({len(new_keys)} new mapping(s))")
    failures: list[str] = []
    for start in range(0, len(keys), max(1, args.batch)):
        batch = keys[start:start + max(1, args.batch)]
        cmd = [str(TOOLS / "import_sprites.py"), "--out", args.out, "--map", str(map_path),
               "--max-side", str(args.max_side), "--src", str(parts_root), "--only", *batch]
        if args.contact_sheets:
            cmd += ["--contact-sheets", args.contact_sheets]
        rc = run_tool(cmd)
        if rc != 0:
            failures.append(f"batch {start // max(1, args.batch) + 1} exited {rc}: {batch}")
    out_root = Path(args.out).resolve()
    for k in keys:
        if not (out_root / k / "meta.json").exists():
            failures.append(f"no output for {k}")

    # 4. Rows: PersonaUnits ROWS for every mapped persona without one.
    rc = run_tool([str(TOOLS / "gen_persona_rows.py"), "--map", str(map_path), "--parts", str(parts_root),
                   "--out", args.out])
    if rc != 0:
        failures.append("gen_persona_rows.py (rows) failed")

    if not failures:
        for stem in pending:
            manifest[stem]["imported"] = True
        save_manifest(manifest_path, manifest)
    print(f"\nimported {len(keys) - len([f for f in failures if f.startswith('no output')])} of {len(keys)} persona(s)")
    if failures:
        print("failures:")
        for f in failures:
            print("  " + f)
    print("next: godot --headless --path . --import, then the persona/test suites (see docs/SPRITES.md)")
    return 1 if failures else 0


if __name__ == "__main__":
    sys.exit(main())
