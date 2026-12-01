#!/usr/bin/env python3
"""Generate persona map entries and PersonaUnits rows for new persona folders.

Usage (repo root; run with -I):
    python3 -I tools/gen_persona_rows.py --map-only          # tools/persona_map.json entries only
    python3 -I tools/gen_persona_rows.py                     # ROWS in resources/data/persona_units.gd too
    python3 -I tools/gen_persona_rows.py --table             # markdown summary table (docs/SPRITES.md)
    python3 -I tools/gen_persona_rows.py --dry-run           # print what would be added, write nothing

Input: persona folder names in the parts store (assets/sprite_parts). Persona folders already in
tools/persona_map.json are skipped; personas with a map entry but no ROWS row get a row.

Rules (all deterministic from the folder name, so re-running adds nothing new):
  persona_key  <org slug>_<sinner slug>[_<n>]  org slug from ORG (Korean word -> ascii), digits after
               a unit word (4과, 3팀, 4무리, 2등급) join the previous word; unknown words are reported and
               skipped; no known word at all -> 'p' + sha1 prefix; collisions get _2, _3 ...
  sinner       last word of the folder name (SINNERS). Players use PLAYER (explicit, below).
  role         enemy_elite when the name has an ELITE_WORDS word or the persona has >= 20 sprite files,
               else enemy_normal. Players: role "player" (mapping row only; stats live in unit_table.gd).
  keyword      ORG_KW word in the name (first match), else DEFAULT_KW[sinner].
  cost         elite 3 (1050 hp / 80 atk); normal 1 for LIGHT_WORDS names (480/48), else 2 (700/55).
  coins        from assets/sprites/<key>/meta.json frame counts of skill_1..3 (only after an import):
               clamp((frames + 2) // 4, 2, 5) per skill, same rule as the Donquixote rows. Omitted if absent.
  names        four templated Korean skill names from a short tag: "<tag> 베기", "<tag> 연타",
               "<tag> 돌진", "<tag>의 일격". Review them by hand if a persona needs better names.
"""
from __future__ import annotations

import argparse
import hashlib
import json
import os
import re
import sys
from pathlib import Path

TOOLS = Path(__file__).resolve().parent
sys.path.insert(0, str(TOOLS))
import import_sprites as imp  # noqa: E402  (classify / nfc / load_map / REPO_ROOT)

REPO = imp.REPO_ROOT
MAP_PATH = REPO / "tools" / "persona_map.json"
GD_PATH = REPO / "resources" / "data" / "persona_units.gd"
PARTS = REPO / "assets" / "sprite_parts"
OUT = REPO / "assets" / "sprites"

# Sinner word (last word of the folder name) -> sinner slug.
SINNERS = {
    "그레고르": "gregor", "로쟈": "rodion", "돈키호테": "donquixote", "료슈": "ryoshu",
    "뫼르소": "meursault", "싱클레어": "sinclair", "오티스": "otis", "이스마엘": "ishmael",
    "파우스트": "faust", "홍루": "hong_lu", "히스클리프": "heathcliff",
}

# Explicit player mapping: folder name -> (persona_key, unit_id). Keys equal unit ids (earlier convention).
PLAYER = {
    "LCB 수감자 뫼르소": ("lcb_meursault", "lcb_meursault"),
    "LCB 수감자 히스클리프": ("lcb_heathcliff", "lcb_heathcliff"),
    "라만차랜드 이발사 오티스": ("otis_barber", "otis_barber"),
    "남부 리우 협회 4과 이스마엘": ("liu_ishmael", "liu_ishmael"),
    "W사 2등급 정리 요원 파우스트": ("w_faust", "w_faust"),
    "W사 3등급 정리 요원 료슈": ("w_cleaner_ryoshu", "w_ryoshu"),  # existing row
}

# Korean word -> ascii slug (org prefix of a folder name).
ORG = {
    "LCB": "lcb", "LCCB": "lccb", "LCD": "lcd", "LCA": "lca", "LCE": "lce", "E.G.O": "ego",
    "N사": "n", "W사": "w", "R사": "r", "K사": "k", "S사": "s", "T사": "t", "G사": "g",
    "남부": "south", "북부": "north", "동부": "east", "서부": "west",
    "중지": "middle_finger", "약지": "ring_finger", "검지": "index_finger", "엄지": "thumb",
    "리우": "liu", "츠바이": "zwei", "세븐": "seven", "섕크": "shank", "시": "si", "디에치": "dieci",
    "제뱌찌": "zebazzi", "외우피": "ouphi", "거미집": "spider", "흑수": "heuksu", "흑운회": "heukunhoe",
    "홍원": "hongwon", "오트쿠튀르": "couture", "라만차랜드": "lamancha", "로보토미": "lobotomy",
    "쐐기": "wedge", "어금니": "fang", "장미스패너": "rose_spanner", "새벽": "dawn", "에드가": "edgar",
    "워더링하이츠": "wuthering", "피쿼드호": "pequod", "마리아치": "mariachi", "20구": "district20",
    "멀티크랙": "multicrack", "마침표": "period", "갈고리": "hook", "송곳니": "fangs",
    "콩콩이파": "kongkong", "데드레빗츠": "deadrabbits", "검계": "gumgye", "쌍갈고리": "twin_hook",
    "와일드헌트": "wildhunt", "토끼팀": "rabbit", "순록팀": "reindeer", "코뿔소팀": "rhino",
    "유로지비": "eurojibi", "K사": "k", "적출직": "extractor", "우제트": "uzette", "선봉": "vanguard",
    "현장추리팀": "detective", "홍염살": "hongyeomsal", "가주": "heir", "후보": "candidate",
    "소지": "sojae", "아비": "abi", "제자": "disciple", "우두머리": "boss", "보스": "boss",
    "두목": "boss", "수행자": "ascetic", "살수": "salsu", "해결사": "fixer", "사냥": "hunt",
    "대표": "head", "공방": "workshop", "바느질의": "sewing", "왕": "king", "왕자": "prince",
    "부티크": "boutique", "르루주": "rouge", "르누아르": "renoir", "방송실": "broadcast",
    "군주": "lord", "쥐는": "grasp", "쥐어들": "grasp", "묘": "mao", "유": "yu", "필두": "chief",
    "와카슈": "wakashu", "부조장": "vice", "여우비": "foxrain", "출렁임": "wobble", "마탄": "matan",
    "호넷": "hornet", "홍적": "hongjeok", "후회": "regret", "작살잡이": "harpooner", "선장": "captain",
    "버틀러": "butler", "치프": "chief", "카포": "capo", "솔다토": "soldato", "이발사": "barber",
    "스튜던트": "student", "야수파": "fauve", "점묘파": "pointillist", "정사무소": "jeong",
    "살아남은": "survivor", "도슨트": "docent", "부장": "", "이": "", "대리": "deputy",
    "조수": "assistant", "주방장": "chef", "망치": "hammer", "작은": "little", "큰": "big",
    "중간": "middle", "요원": "", "정리": "", "협회": "", "사무소": "", "직원": "", "팀장": "",
    "수감자": "", "추노꾼": "bounty", "방랑무사": "wanderer", "해적단": "pirate", "와일드": "",
    "엄지": "thumb", "발표": "",
}
# Words that describe the persona but add no slug. Listed explicitly so they are not reported.
NEUTRAL = {"", "협회", "사무소", "요원", "정리", "직원", "팀장", "수감자", "부장", "대표", "이", "제", "자", "사", "-"}
# Unit words after a number: '4과', '3팀', '4무리'. The digits join the previous slug word.
UNIT_NUM = re.compile(r"^(\d+)(과|팀|무리)$")
GRADE_NUM = re.compile(r"^([1-9])등급$")

# Keyword by org word (first match in the name).
ORG_KW = {
    "흑수": "RUPTURE", "흑운회": "RUPTURE", "홍원": "RUPTURE",
    "거미집": "BLEED", "라만차랜드": "BLEED",
    "츠바이": "TREMOR", "섕크": "TREMOR",
    "리우": "BURN", "시": "BURN", "세븐": "BURN",
    "W사": "CHARGE", "T사": "CHARGE", "R사": "CHARGE",
    "워더링하이츠": "SINKING", "에드가": "SINKING",
    "검계": "POISE",
}
DEFAULT_KW = {
    "gregor": "RUPTURE", "donquixote": "BLEED", "rodion": "BURN", "ryoshu": "CHARGE",
    "meursault": "BURN", "sinclair": "TREMOR", "otis": "BLEED", "ishmael": "BURN",
    "faust": "CHARGE", "hong_lu": "RUPTURE", "heathcliff": "CHARGE",
}
ELITE_WORDS = ["E.G.O", "보스", "대표", "두목", "군주", "선장", "왕", "우두머리", "와일드헌트",
               "토끼팀", "필두", "카포", "부장", "신부", "사장", "실장", "작살잡이"]
LIGHT_WORDS = ["대리", "조수", "주방장", "중지", "LCB 수감자"]
ELITE_FILES = 20
STAT = {1: (480, 48), 2: (700, 55), 3: (1050, 80)}
DIRECTIONS = {"남부", "북부", "동부", "서부"}
TAG_SKIP = DIRECTIONS | {"W사", "T사", "R사", "N사", "LCB", "LCCB", "LCA", "LCD", "LCE", "G사", "K사", "S사"}


def nfc(s: str) -> str:
    return imp.nfc(s)


def sinner_of(name: str) -> str:
    last = name.split()[-1]
    if last not in SINNERS:
        raise ValueError(f"no sinner word at the end of '{name}' (last word '{last}')")
    return SINNERS[last]


def _org_tokens(name: str) -> list[str]:
    prefix = name.split()[:-1]
    text = " ".join(prefix).replace("E.G.O", "E.G.O ").replace("【", " ").replace("】", " ")
    text = text.replace("·", " ").replace(",", " ")
    return [t for t in text.split() if t]


def org_slugs(name: str, unknown: list[str]) -> tuple[list[str], list[str]]:
    """Return (slug words, Korean words matched in order) for the org prefix of a folder name."""
    slugs: list[str] = []
    words: list[str] = []
    for t in _org_tokens(name):
        if t in ORG:
            if ORG[t]:
                slugs.append(ORG[t])
                words.append(t)
            continue
        m = UNIT_NUM.match(t)
        if m and slugs:
            slugs[-1] += m.group(1)
            continue
        m = GRADE_NUM.match(t)
        if m and slugs and m.group(1) != "3":
            slugs[-1] += m.group(1)
            continue
        if t in NEUTRAL or GRADE_NUM.match(t) or re.fullmatch(r"[IVX]+", t) or re.fullmatch(r"\d+", t):
            continue
        if t.isascii() and t.replace(".", "").isalnum() and t.upper() == t:
            # short ascii acronym (CCA, E.G.O): keep as a slug word only if mapped above
            unknown.append(t)
            continue
        unknown.append(t)
    return slugs, words


def base_key(name: str, unknown: list[str]) -> str:
    slugs, _ = org_slugs(name, unknown)
    sinner = sinner_of(name)
    if not slugs:
        slugs = ["p" + hashlib.sha1(name.encode("utf-8")).hexdigest()[:6]]
    return "_".join(slugs) + "_" + sinner


def unique_key(base: str, taken: set[str]) -> str:
    key, n = base, 2
    while key in taken:
        key = f"{base}_{n}"
        n += 1
    return key


def tag_for(name: str) -> str:
    """Korean tag word for the templated skill names: the last org word that is not a direction/abbrev."""
    prefix = _org_tokens(name)
    words = [t for t in prefix if t in ORG and ORG[t] and t not in TAG_SKIP]
    if words:
        return words[-1]
    if prefix:
        return prefix[0]
    return name.split()[0]


def skill_names(name: str) -> list[str]:
    tag = tag_for(name)
    return [f"{tag} 베기", f"{tag} 연타", f"{tag} 돌진", f"{tag}의 일격"]


def keyword_for(name: str, sinner: str) -> str:
    for t in _org_tokens(name):
        if t in ORG_KW:
            return ORG_KW[t]
    return DEFAULT_KW[sinner]


def is_elite(name: str, nfiles: int) -> bool:
    return any(w in name for w in ELITE_WORDS) or nfiles >= ELITE_FILES


def cost_for(name: str, elite: bool) -> int:
    if elite:
        return 3
    return 1 if any(w in name for w in LIGHT_WORDS) else 2


def count_files(name: str) -> int:
    """Sprite files (classified state names) of a persona across its parts copies."""
    seen: set[str] = set()
    if not PARTS.exists():
        return 0
    for dirpath, dirs, _ in os.walk(PARTS):
        if nfc(os.path.basename(dirpath)) != name:
            continue
        for sub, _, files in os.walk(dirpath):  # sprite files sit in the folder or its 스프라이트 subfolders
            for f in files:
                if imp.classify(f):
                    seen.add(nfc(f))
        dirs[:] = []
    return len(seen)


def coins_for(key: str):
    path = OUT / key / "meta.json"
    if not path.exists():
        return None
    try:
        states = json.loads(path.read_text(encoding="utf-8")).get("states", {})
    except (OSError, ValueError):
        return None
    coins = []
    for s in ("skill_1", "skill_2", "skill_3"):
        if s not in states or not states[s].get("frames"):
            return None
        frames = len(states[s]["frames"])
        coins.append(min(5, max(2, (frames + 2) // 4)))
    return coins


def parse_map() -> dict:
    return json.loads(MAP_PATH.read_text(encoding="utf-8"))


def write_map(data: dict) -> None:
    MAP_PATH.write_text(json.dumps(data, ensure_ascii=False, indent=2) + "\n", encoding="utf-8")


def persona_folders() -> list[str]:
    """NFC names of persona folders in the parts store (merged split packs appear once)."""
    names: list[str] = []
    if not PARTS.exists():
        return names
    for d in imp.find_persona_dirs(PARTS):
        n = nfc(d.name)
        if n not in names:
            names.append(n)
    return names


def map_only(dry: bool) -> list[str]:
    data = parse_map()
    taken = {v["persona_key"] for v in data.values()}
    added: list[str] = []
    for name in persona_folders():
        if name in data:
            continue
        if name in PLAYER:
            key, unit = PLAYER[name]
            if key in taken:
                key = unique_key(key, taken)
            entry = {"persona_key": key, "sinner": sinner_of(name), "unit_id": unit,
                     "note": "player unit (explicit mapping, generated)"}
        else:
            unknown: list[str] = []
            key = unique_key(base_key(name, unknown), taken)
            if unknown:
                print(f"note: '{name}': unknown words skipped in key: {unknown}", file=sys.stderr)
            sinner = sinner_of(name)
            elite = is_elite(name, count_files(name))
            kw = keyword_for(name, sinner)
            entry = {"persona_key": key, "sinner": sinner, "unit_id": "monster_" + key,
                     "note": f"enemy-only {'elite' if elite else 'normal'} ({kw}); generated by gen_persona_rows.py"}
        taken.add(entry["persona_key"])
        data[name] = entry
        added.append(name)
    if added and not dry:
        write_map(data)
    print(f"map: {len(added)} new entr{'y' if len(added) == 1 else 'ies'} (total {len(data)})")
    for n in added:
        print(f"  + {data[n]['persona_key']:<40} {data[n]['unit_id']:<44} {n}")
    return added


def row_text(name: str, entry: dict) -> str:
    key = entry["persona_key"]
    if entry["unit_id"] in ("", None) or not str(entry["unit_id"]).startswith("monster_"):
        return ('\t{"key": "%s", "folder": "%s", "sinner": "%s", "role": "player", "unit_id": "%s"},'
                % (key, name, entry["sinner"], entry["unit_id"]))
    nfiles = count_files(name)
    elite = is_elite(name, nfiles)
    cost = cost_for(name, elite)
    hp, atk = STAT[cost]
    kw = keyword_for(name, entry["sinner"])
    role = "ROLE_ELITE" if elite else "ROLE_NORMAL"
    tier, color = ("elite", "elite") if elite else ("mon", "normal")
    rng = 2 if elite else 1
    speed = "1.2" if cost == 1 else "1.0"
    coins = coins_for(key)
    coin_txt = (', "coins": [%s]' % ", ".join(str(c) for c in coins)) if coins else ""
    names = ", ".join('"%s"' % n for n in skill_names(name))
    return ('\t{"key": "%s", "folder": "%s", "sinner": "%s", "role": %s,\n'
            '\t\t"unit_id": "%s", "name": "%s", "cost": %d, "hp": %d, "atk": %d, "range": %d, "speed": %s,\n'
            '\t\t"kw": "%s", "tier": "%s", "color": "%s"%s,\n'
            '\t\t"names": [%s]},'
            % (key, name, entry["sinner"], role, entry["unit_id"], name, cost, hp, atk, rng, speed,
               kw, tier, color, coin_txt, names))


def rows_pass(dry: bool) -> int:
    data = parse_map()
    text = GD_PATH.read_text(encoding="utf-8")
    lines = text.split("\n")
    start = next(i for i, l in enumerate(lines) if l.startswith("const ROWS"))
    end = next(i for i in range(start, len(lines)) if lines[i] == "]")
    block = "\n".join(lines[start:end])
    have = set(re.findall(r'"key": "([^"]+)"', block))
    new_rows: list[str] = []
    for name, entry in data.items():
        if entry["persona_key"] in have:
            continue
        new_rows.append(row_text(name, entry))
    if not new_rows:
        print("rows: nothing to add")
        return 0
    header = f"\t# ---- 자동 생성 (tools/gen_persona_rows.py): {len(new_rows)} rows ----"
    lines[end:end] = (header + "\n" + "\n".join(new_rows)).split("\n")
    if not dry:
        GD_PATH.write_text("\n".join(lines), encoding="utf-8")
    print(f"rows: +{len(new_rows)} (ROWS now {len(have) + len(new_rows)})")
    return len(new_rows)


def table() -> None:
    data = parse_map()
    text = GD_PATH.read_text(encoding="utf-8")
    roles = dict(re.findall(r'"key": "([^"]+)", "folder": "[^"]*", "sinner": "[^"]*", "role": (\S+?)[,}]', text))
    names_role = {"ROLE_NORMAL": "적 전용 일반", "ROLE_ELITE": "적 전용 엘리트", '"player"': "플레이어"}
    print("| 폴더 이름 | persona_key | unit_id | 구분 | 메모 |")
    print("|---|---|---|---|---|")
    for name, e in data.items():
        role = names_role.get(roles.get(e["persona_key"], ""), "행 없음")
        print(f"| {name} | `{e['persona_key']}` | `{e['unit_id']}` | {role} | {e.get('note', '')} |")


def main() -> int:
    global MAP_PATH, PARTS, OUT
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("--map-only", action="store_true", help="only add persona_map.json entries")
    ap.add_argument("--table", action="store_true", help="print the markdown mapping table and exit")
    ap.add_argument("--dry-run", action="store_true", help="print what would change; write nothing")
    ap.add_argument("--map", default=str(MAP_PATH))
    ap.add_argument("--parts", default=str(PARTS))
    ap.add_argument("--out", default=str(OUT))
    args = ap.parse_args()
    MAP_PATH = Path(args.map).resolve()
    PARTS = Path(args.parts).resolve()
    OUT = Path(args.out).resolve()
    if args.table:
        table()
        return 0
    map_only(args.dry_run)
    if not args.map_only:
        rows_pass(args.dry_run)
    return 0


if __name__ == "__main__":
    sys.exit(main())
