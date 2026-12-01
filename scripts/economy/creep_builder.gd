class_name CreepBuilder extends RefCounted
## 크립/조우 적 편성 + 보상 (FORMAT_REDESIGN §1.2). static, 결정적(run_seed 기반 RNG).
## 적 셀은 x 4..7, y 0..3. 보스는 항상 (6,1). EnemyBuilder(유지, FR-F 전환 전 폴백)와 난이도 수치를 맞춘다.
## 반환 setup 형식: [{"unit_id", "star", "gifts": [], "cell": Vector2i}, ...]
## encounter_id: 타임라인("creep_1_2", "boss_f1" …) 또는 일반 조우("creep_flex_<stage>", "elite_<stage>").

const BOSS_CELL := Vector2i(6, 1)
const ENEMY_X_MIN := 4
const ENEMY_X_MAX := 7
const ENEMY_Y_MAX := 3


## 적 편성. 알 수 없는 id면 빈 배열.
static func build(encounter_id: String, run_seed: int = 0) -> Array:
	var sp := CreepTable.spec(encounter_id)
	if not sp.is_empty():
		return _build_members(encounter_id, sp, run_seed)
	var gen := _parse_generic(encounter_id)
	if gen.is_empty():
		push_warning("CreepBuilder: unknown encounter '%s'" % encounter_id)
		return []
	return build_generic(String(gen["kind"]), int(gen["stage"]), run_seed, encounter_id.hash())


## 일반 조우 편성. kind: "creep"(FLEX 크립) | "elite"(위험 조우). EnemyBuilder 수치 기준.
static func build_generic(kind: String, stage: int, run_seed: int = 0, salt: int = 0) -> Array:
	var st := clampi(stage, 1, 3)
	var rng := _rng(run_seed, kind, st, salt)
	var cells := _enemy_cells(rng)
	var out: Array = []
	if kind == "elite":
		var n := CreepTable.elite_count(st)
		var elite_ids := DataRegistry.elite_gregor_ids()
		out.append(_entry(elite_ids[rng.randi_range(0, elite_ids.size() - 1)], 1, cells[0]))
		var pool := DataRegistry.enemy_pool(st, Enums.NodeType.BATTLE)
		for i in range(1, n):
			out.append(_entry(_pick_pool(pool, rng), 1, cells[i]))
		return out
	# creep: 1 + stage + (0|1) 체. 별은 깊을수록 증가(EnemyBuilder._roll_star와 같은 확률 형태).
	var count := CreepTable.creep_count_base(st) + rng.randi_range(0, 1)
	var pool2 := DataRegistry.enemy_pool(st, Enums.NodeType.BATTLE)
	var col := 1 + 2 * st
	for i in range(count):
		out.append(_entry(_pick_pool(pool2, rng), _roll_star(col, rng), cells[i]))
	return out


## 보상. won=false면 엔케팔린만 절반(내림)(FORMAT §1.4). 반환: [{"type", ...}].
## 기프트/카드 보기는 시드로 고정되어 같은 encounter_id·run_seed면 같다.
static func rewards(encounter_id: String, won: bool, run_seed: int = 0) -> Array:
	var loot: Array = []
	var stage := 1
	var sp := CreepTable.spec(encounter_id)
	if not sp.is_empty():
		loot = sp["loot"]
		stage = int(sp["stage"])
	else:
		var gen := _parse_generic(encounter_id)
		if gen.is_empty():
			return []
		stage = int(gen["stage"])
		loot = CreepTable.generic_creep_loot(stage) if String(gen["kind"]) == "creep" else CreepTable.elite_loot(stage)
	var rng := _rng(run_seed, "loot", stage, encounter_id.hash())
	var out: Array = []
	for item in loot:
		var t := String(item["type"])
		if t == "encephalin":
			var amt := int(item["amount"])
			out.append({"type": "encephalin", "amount": amt if won else amt / 2})
			continue
		if not won:
			continue
		match t:
			"gift":
				var pool := CreepTable.gift_pool(int(item["tier"]))
				out.append({"type": "gift_choice", "tier": int(item["tier"]),
					"options": _pick_distinct(pool, int(item["choices"]), rng)})
			"unit":
				var cpool := CreepTable.unit_pool_of_cost(int(item["cost"]))
				out.append({"type": "unit", "cost": int(item["cost"]), "unit_id": _pick_pool(cpool, rng)})
			"mirror_shards":
				out.append({"type": "mirror_shards", "amount": int(item["amount"])})
	return out


## 편성 메타 정보: {"stage", "kind", "label", "final", "count"}. 알 수 없으면 {}.
static func encounter_info(encounter_id: String) -> Dictionary:
	var sp := CreepTable.spec(encounter_id)
	if not sp.is_empty():
		return {"stage": sp["stage"], "kind": sp["kind"], "label": sp["label"],
			"final": bool(sp["final"]), "count": (sp["members"] as Array).size()}
	var gen := _parse_generic(encounter_id)
	if gen.is_empty():
		return {}
	return {"stage": gen["stage"], "kind": gen["kind"], "label": "", "final": false, "count": -1}


static func is_known(encounter_id: String) -> bool:
	return not encounter_info(encounter_id).is_empty()


## 공통 전장 modifiers (KEYWORD Q3): 1층 적 팀 키워드 단계 상한 1. 그 외 빈 딕셔너리.
static func modifiers(stage: int) -> Dictionary:
	if stage <= 1:
		return {"enemy_kw_tier_cap": 1}
	return {}


static func _build_members(encounter_id: String, sp: Dictionary, run_seed: int) -> Array:
	var rng := _rng(run_seed, encounter_id, int(sp["stage"]), encounter_id.hash())
	var cells := _enemy_cells(rng)
	var is_boss := String(sp["kind"]) == "boss"
	var out: Array = []
	var ci := 0
	if is_boss:
		# 보스(members[0])는 중앙 전방 고정 칸. 나머지는 남은 칸을 시드로 배정.
		var m0: Array = sp["members"][0]
		out.append(_entry(String(m0[0]), int(m0[1]), BOSS_CELL))
		cells.erase(BOSS_CELL)
		for k in range(1, (sp["members"] as Array).size()):
			var mk: Array = sp["members"][k]
			out.append(_entry(String(mk[0]), int(mk[1]), cells[ci]))
			ci += 1
		return out
	for m in sp["members"]:
		out.append(_entry(String(m[0]), int(m[1]), cells[ci]))
		ci += 1
	return out


## x 4..7, y 0..3 의 16칸을 시드로 섞어 반환.
static func _enemy_cells(rng: RandomNumberGenerator) -> Array[Vector2i]:
	var cells: Array[Vector2i] = []
	for y in range(ENEMY_Y_MAX + 1):
		for x in range(ENEMY_X_MIN, ENEMY_X_MAX + 1):
			cells.append(Vector2i(x, y))
	for i in range(cells.size() - 1, 0, -1):
		var j := rng.randi_range(0, i)
		var tmp := cells[i]
		cells[i] = cells[j]
		cells[j] = tmp
	return cells


static func _entry(unit_id: String, star: int, cell: Vector2i) -> Dictionary:
	var g: Array[String] = []
	return {"unit_id": unit_id, "star": star, "gifts": g, "cell": cell}


static func _rng(run_seed: int, tag: String, stage: int, salt: int) -> RandomNumberGenerator:
	var rng := RandomNumberGenerator.new()
	rng.seed = (run_seed ^ tag.hash() ^ (salt * 31) ^ (stage * 7919)) & 0x7FFFFFFF
	return rng


static func _pick_pool(pool: Array, rng: RandomNumberGenerator) -> String:
	if pool.is_empty():
		return "monster_hound"
	return String(pool[rng.randi_range(0, pool.size() - 1)])


static func _pick_distinct(pool: Array[String], n: int, rng: RandomNumberGenerator) -> Array[String]:
	var src: Array[String] = pool.duplicate()
	var out: Array[String] = []
	while out.size() < n and not src.is_empty():
		var k := rng.randi_range(0, src.size() - 1)
		out.append(src[k])
		src.remove_at(k)
	return out


## EnemyBuilder._roll_star와 같은 형태: 깊을수록 2·3성 확률 증가.
static func _roll_star(col: int, rng: RandomNumberGenerator) -> int:
	var p3: float = 0.15 if col >= 6 else 0.0
	var p2: float = 0.35 if col >= 6 else (0.25 if col >= 3 else 0.0)
	var r := rng.randf()
	if r < p3:
		return 3
	if r < p3 + p2:
		return 2
	return 1


## "creep_flex_<s>" / "elite_<s>" → {"kind", "stage"}. 아니면 {}.
static func _parse_generic(encounter_id: String) -> Dictionary:
	var parts := encounter_id.split("_")
	if parts.size() == 3 and parts[0] == "creep" and parts[1] == "flex" and parts[2].is_valid_int():
		return {"kind": "creep", "stage": clampi(parts[2].to_int(), 1, 3)}
	if parts.size() == 2 and parts[0] == "elite" and parts[1].is_valid_int():
		return {"kind": "elite", "stage": clampi(parts[1].to_int(), 1, 3)}
	return {}
