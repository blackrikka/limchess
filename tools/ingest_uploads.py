#!/usr/bin/env python3
"""One-command ingest of persona sprite zips into assets/sprites/ (gitignored, local only).

Usage (from the repo root):
    python3 -I tools/ingest_uploads.py <zip-or-dir> [<zip-or-dir> ...] [--contact-sheets DIR] [--dry-run]

Each zip is extracted into its own fresh, empty temp directory (safe extraction from
import_sprites.extract_zip: no absolute paths, no '..', no symlinks). Its persona folders are kept
in a persistent parts store (assets/sprite_parts/<zip stem>/<persona>/), and the whole store is
imported with tools/import_sprites.py. Persona folders with the same name in several zips (split
packs) are merged: union of files, largest copy wins on a conflict (reported). A directory argument means every *.zip directly
inside it (not recursive). Nothing from the archives is executed.

Prints the persona keys, the unit id each one maps to, and the personas that are not in
tools/persona_map.json (they import with unit_id null and need a row).
"""
from __future__ import annotations

import argparse
import shutil
import subprocess
import sys
import tempfile
from pathlib import Path

TOOLS = Path(__file__).resolve().parent
sys.path.insert(0, str(TOOLS))
import import_sprites as imp  # noqa: E402  (same directory; extraction and discovery helpers)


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


def main() -> int:
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("inputs", nargs="*", help="zip files or folders containing zips (may be empty with --rebuild)")
    ap.add_argument("--out", default=str(imp.REPO_ROOT / "assets" / "sprites"))
    ap.add_argument("--map", default=str(imp.REPO_ROOT / "tools" / "persona_map.json"))
    ap.add_argument("--parts", default=str(imp.REPO_ROOT / "assets" / "sprite_parts"),
                    help="persistent store of extracted persona folders: <parts>/<zip stem>/<persona folder>/")
    ap.add_argument("--max-side", type=int, default=512)
    ap.add_argument("--contact-sheets", default=None)
    ap.add_argument("--dry-run", action="store_true", help="extract and list personas only; do not write assets")
    ap.add_argument("--rebuild", action="store_true", help="re-import everything already in the parts store (no new zips)")
    args = ap.parse_args()

    parts_root = Path(args.parts).resolve()
    zips = collect_zips(args.inputs) if args.inputs else []
    if not zips and not args.rebuild:
        print("no zip files found (pass zips or --rebuild)", file=sys.stderr)
        return 1
    pmap = imp.load_map(Path(args.map))

    # Each zip: fresh empty temp dir, safe extraction, then its persona folders are stored under
    # <parts>/<zip stem>/ (overwriting that zip's previous copy). Split packs (same persona folder
    # name in two zips) are merged by the importer, also across separate runs.
    with tempfile.TemporaryDirectory(prefix="ingest_sprites_") as tmp_s:
        tmp = Path(tmp_s)
        for i, z in enumerate(zips, 1):
            dest = tmp / f"pack{i:02d}"  # fresh, empty directory per archive
            try:
                imp.extract_zip(z, dest)
            except (ValueError, zipfile_error()) as e:
                print(f"error: {z.name}: {e}", file=sys.stderr)
                return 2
            stored = parts_root / z.stem
            if stored.exists():
                shutil.rmtree(stored)
            found = imp.find_persona_dirs(dest)
            for pdir in found:
                shutil.copytree(pdir, stored / pdir.name)
            print(f"stored {z.name}: {[d.name for d in found]}")

        if not parts_root.exists():
            print("nothing stored yet", file=sys.stderr)
            return 1
        personas = imp.discover([str(parts_root)], tmp / "discover")
        rows = []
        unmapped = []
        for pdir in personas:
            name = imp.nfc(pdir.name)
            entry = pmap.get(name)
            if entry:
                rows.append((entry["persona_key"], str(entry.get("unit_id")), name))
            else:
                rows.append((imp.auto_key(name), "null (unmapped)", name))
                unmapped.append(name)
        print(f"\n{len(personas)} persona(s) in the parts store ({len(zips)} zip(s) this run):")
        for key, uid, name in sorted(rows):
            print(f"  {key:<36} {uid:<40} {name}")
        if args.dry_run:
            print("\ndry run: nothing written")
            return 0

        cmd = [sys.executable, "-I", str(TOOLS / "import_sprites.py"), "--out", args.out,
               "--map", args.map, "--max-side", str(args.max_side), "--src", str(parts_root)]
        if args.contact_sheets:
            cmd += ["--contact-sheets", args.contact_sheets]
        rc = subprocess.call(cmd)
        if rc != 0:
            print("importer failed", file=sys.stderr)
            return rc

    if unmapped:
        print(f"\nunmapped personas ({len(unmapped)}): " + ", ".join(unmapped))
    print("\nnext steps:")
    print("  1. Add a row for each new persona to resources/data/persona_units.gd (role, unit_id, stats, keyword, skill names, coins).")
    print("  2. Add the folder name to tools/persona_map.json (persona_key, sinner, unit_id; default_variant / variant_by_star if needed).")
    print("  3. Re-run this command (the parts store keeps earlier packs) so skins.json picks up the mapping.")
    print("  4. Check: godot --headless --path . res://scripts/dev/test_persona_table.tscn")
    print("  5. Update the mapping table in docs/SPRITES.md.")
    return 0


def zipfile_error():
    import zipfile
    return zipfile.BadZipFile


if __name__ == "__main__":
    sys.exit(main())
