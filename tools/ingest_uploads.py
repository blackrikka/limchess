#!/usr/bin/env python3
"""One-command ingest of persona sprite zips into assets/sprites/ (gitignored, local only).

Usage (from the repo root):
    python3 -I tools/ingest_uploads.py <zip-or-dir> [<zip-or-dir> ...] [--contact-sheets DIR] [--dry-run]

Each zip is extracted into its own fresh, empty temp directory (safe extraction from
import_sprites.extract_zip: no absolute paths, no '..', no symlinks), then all of them are
imported with tools/import_sprites.py. A directory argument means every *.zip directly
inside it (not recursive). Nothing from the archives is executed.

Prints the persona keys, the unit id each one maps to, and the personas that are not in
tools/persona_map.json (they import with unit_id null and need a row).
"""
from __future__ import annotations

import argparse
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
    ap.add_argument("inputs", nargs="+", help="zip files or folders containing zips")
    ap.add_argument("--out", default=str(imp.REPO_ROOT / "assets" / "sprites"))
    ap.add_argument("--map", default=str(imp.REPO_ROOT / "tools" / "persona_map.json"))
    ap.add_argument("--max-side", type=int, default=512)
    ap.add_argument("--contact-sheets", default=None)
    ap.add_argument("--dry-run", action="store_true", help="extract and list personas only; do not write assets")
    args = ap.parse_args()

    zips = collect_zips(args.inputs)
    if not zips:
        print("no zip files found", file=sys.stderr)
        return 1
    pmap = imp.load_map(Path(args.map))

    with tempfile.TemporaryDirectory(prefix="ingest_sprites_") as tmp_s:
        tmp = Path(tmp_s)
        staged: list[Path] = []
        for i, z in enumerate(zips, 1):
            dest = tmp / f"pack{i:02d}"  # fresh, empty directory per archive
            try:
                imp.extract_zip(z, dest)
            except (ValueError, zipfile_error()) as e:
                print(f"error: {z.name}: {e}", file=sys.stderr)
                return 2
            staged.append(dest)
            print(f"extracted {z.name} -> pack{i:02d}")

        personas = []
        for root in staged:
            personas.extend(imp.find_persona_dirs(root))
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
        print(f"\n{len(personas)} persona folder(s) from {len(zips)} zip(s):")
        for key, uid, name in sorted(rows):
            print(f"  {key:<36} {uid:<40} {name}")
        if args.dry_run:
            print("\ndry run: nothing written")
            return 0

        cmd = [sys.executable, "-I", str(TOOLS / "import_sprites.py"), "--out", args.out,
               "--map", args.map, "--max-side", str(args.max_side)]
        for root in staged:
            cmd += ["--src", str(root)]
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
    print("  3. Re-run this command with the same inputs so skins.json picks up the mapping.")
    print("  4. Check: godot --headless --path . res://scripts/dev/test_persona_table.tscn")
    print("  5. Update the mapping table in docs/SPRITES.md.")
    return 0


def zipfile_error():
    import zipfile
    return zipfile.BadZipFile


if __name__ == "__main__":
    sys.exit(main())
