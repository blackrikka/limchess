class_name RivalAI extends RefCounted
## 라이벌 빌드 진화 (FORMAT_REDESIGN §1.6 RivalAI.evolve). 전부 static, 순수 함수 + 결정적 RNG.
## 라운드 라벨("s-i")마다 목표 레벨(=최대 배치 수)과 목표 PI를 향해 보드를 키운다.
## 기존 유닛은 유지(추가 · 별 상승 · 기프트만). 복사본은 `free`(라이벌이 더 쓸 수 있는 사본 수)로 제한.

const STAGE_SIZE: Array[int] = [9, 8, 8]     # 1층 9라운드(보스 포함), 2·3층 8라운드
const STAGE_OFFSET: Array[int] = [0, 9, 17]  # 전역 인덱스 0..24
const MAX_UNITS := 10                        # GameState.MAX_BOARD_UNITS와 동일
const START_LEVEL := 3
const FILL_TOLERANCE := 0.97
const MAX_STEPS := 80
const RNG_SALT := 7919

## [라벨, 목표 레벨] — 계단 함수(해당 라벨 이상 마지막 키프레임 적용).
const LEVEL_KEYS: Array = [
	["1-5", 4], ["1-8", 5], ["2-1", 5], ["2-4", 6], ["2-6", 7], ["3-1", 7], ["3-4", 8], ["3-6", 8],
]
## [라벨, 목표 PI]. 1-1 값(2.0)은 문서에 없는 시작점(설계 보정: 1-1부터 단조 증가를 보장하려고 추가).
const PI_KEYS: Array = [
	["1-1", 2.0], ["1-5", 6.0], ["1-8", 8.0], ["2-2", 11.0], ["2-6", 15.0], ["3-2", 20.0], ["3-6", 25.0],
]

## 보드 채움 순서: 앞줄(col 3, 적과 가까운 쪽)부터 row 0..3. index = row*4 + col.
const FILL_ORDER: Array[int] = [3, 7, 11, 15, 2, 6, 10, 14, 1, 5, 9, 13, 0, 4, 8, 12]


## "s-i" → 전역 인덱스 0..24. 잘못된 라벨이면 -1.
static func index_of(label: String) -> int:
	var parts := label.split("-")
	if parts.size() != 2:
		return -1
	var s := parts[0].to_int()
	var i := parts[1].to_int()
	if s < 1 or s > STAGE_SIZE.size() or i < 1 or i > STAGE_SIZE[s - 1]:
		return -1
	return STAGE_OFFSET[s - 1] + i - 1


static func stage_of(label: String) -> int:
	var parts := label.split("-")
	if parts.size() != 2:
		return 0
	return parts[0].to_int()


static func target_level(label: String) -> int:
	var idx := index_of(label)
	var lv := START_LEVEL
	for key in LEVEL_KEYS:
		if index_of(String(key[0])) <= idx:
			lv = int(key[1])
	return lv


static func target_pi(label: String) -> float:
	var idx := index_of(label)
	var pi := 0.0
	for key in PI_KEYS:
		if index_of(String(key[0])) <= idx:
			pi = float(key[1])
	return pi


## 신규 유닛 코스트 상한: 1층 2코, 2층 3코, 3층 4코.
static func cost_cap(label: String) -> int:
	return clampi(stage_of(label) + 1, 1, 4)


## 유닛당 기프트 상한: 1층 1, 2층 2, 3층 3. 기프트 티어 상한: 1층 T1, 이후 T2.
static func gift_slots(label: String) -> int:
	return clampi(stage_of(label), 1, 3)


static func gift_tier_cap(label: String) -> int:
	return 1 if stage_of(label) <= 1 else 2


## 결정적 RNG: seed = run_seed ^ hash(tag) ^ ((idx+1) × 7919), 31비트로 자른다.
static func rng_for(run_seed: int, tag: String, idx: int) -> RandomNumberGenerator:
	var rng := RandomNumberGenerator.new()
	var s: int = (run_seed ^ tag.hash() ^ ((idx + 1) * RNG_SALT)) & 0x7FFFFFFF
	rng.seed = s
	return rng


## 라이벌 1명을 라벨 시점으로 진화시킨다. 같은 라벨 재호출은 무시(evolved_index).
## free: {unit_id: int} = 이 라이벌이 추가로 가져갈 수 있는 사본 수(풀 잔여 − 타 라이벌 − 플레이어 − 상점).
## 없는 id는 제한 없음(몬스터 등 풀 밖 유닛).
## 반환: {"added": n, "upgraded": n, "gifts": n} 또는 {"skipped": true}.
static func evolve(rival: RivalState, label: String, run_seed: int, free: Dictionary) -> Dictionary:
	var idx := index_of(label)
	if idx < 0:
		return {"skipped": true}
	if idx <= rival.evolved_index:
		return {"skipped": true}
	rival.evolved_index = idx
	rival.level = maxi(rival.level, target_level(label))
	var cap_units: int = mini(rival.level, MAX_UNITS)
	var target: float = target_pi(label) * rival.power_mult
	var avail: Dictionary = free.duplicate()
	var rng := rng_for(run_seed, rival.id, idx)
	var stats := {"added": 0, "upgraded": 0, "gifts": 0}
	var steps := 0
	while steps < MAX_STEPS:
		steps += 1
		var cur := rival.power_score()
		var cur_err := absf(cur - target)
		var opt := _best_option(rival, label, cap_units, avail, rng, target)
		if opt.is_empty():
			break
		var forced := bool(opt.get("force", false))
		if not forced:
			if cur >= target * FILL_TOLERANCE:
				break
			var new_err := absf(cur + float(opt["gain"]) - target)
			if new_err >= cur_err:
				break
		_apply_option(rival, label, opt, avail, rng, stats)
	return stats


## 한 단계에서 고를 수 있는 행동 중 목표에 가장 가까워지는 것. 없으면 {}.
## 공정 규칙: 슬롯이 남으면 추가에 약간 가산점(유닛 수를 먼저 채움).
static func _best_option(rival: RivalState, label: String, cap_units: int, avail: Dictionary,
		rng: RandomNumberGenerator, target: float) -> Dictionary:
	var cur := rival.power_score()
	var best: Dictionary = {}
	var best_err := INF
	var cap_cost := cost_cap(label)
	var units_now := rival.unit_count()
	# 정체성 보장: 선호 키워드 유닛이 하나도 없으면(로스터에 있을 때) 그것부터 추가한다.
	# 목표 PI를 크게 넘지 않는 범위(×1.25 + 1)에서만 강제한다.
	if units_now < cap_units and rival.keyword != Enums.Keyword.NONE and not _has_kw_unit(rival):
		var kwc := _draw_candidate(rival, cap_cost, avail, rng, true)
		if not kwc.is_empty() and cur + float(kwc["cost"]) <= target * 1.25 + 1.0 and _first_empty(rival) >= 0:
			return {"kind": "add", "gain": float(kwc["cost"]), "cand": kwc, "force": true}
	var cand := _draw_candidate(rival, cap_cost, avail, rng)
	if units_now < cap_units and not cand.is_empty() and _first_empty(rival) >= 0:
		var gain := float(cand["cost"])
		var err := absf(cur + gain - target)
		best = {"kind": "add", "gain": gain, "cand": cand}
		best_err = err
	for u in rival.units():
		var idx: int = int(u["index"])
		var uid: String = u["unit_id"]
		var star: int = int(u["star"])
		var cost: float = float(u["cost"])
		if star < RivalState.STAR_MULT.size():
			var need: int = UnitPool.copies_of_star(star + 1) - UnitPool.copies_of_star(star)
			if int(avail.get(uid, 999999)) >= need:
				var gain_up := cost * (RivalState.STAR_MULT[star] - RivalState.STAR_MULT[star - 1])
				var err_up := absf(cur + gain_up - target) + (0.25 * gain_up if units_now < cap_units else 0.0)
				if err_up < best_err:
					best = {"kind": "upgrade", "index": idx, "gain": gain_up, "need": need, "unit_id": uid}
					best_err = err_up
		var gifts: Array = u["gifts"]
		if gifts.size() < gift_slots(label) and _gift_pool(gift_tier_cap(label), gifts).size() > 0:
			var base := cost * RivalState.STAR_MULT[star - 1]
			var gain_g := base * RivalState.GIFT_POWER_STEP
			var err_g := absf(cur + gain_g - target) + (0.25 * gain_g if units_now < cap_units else 0.0)
			if err_g < best_err:
				best = {"kind": "gift", "index": idx, "gain": gain_g}
				best_err = err_g
	return best


static func _apply_option(rival: RivalState, label: String, opt: Dictionary, avail: Dictionary,
		rng: RandomNumberGenerator, stats: Dictionary) -> void:
	match String(opt["kind"]):
		"add":
			var cand: Dictionary = opt["cand"]
			var slot := _first_empty(rival)
			if slot < 0:
				return
			var uid: String = cand["unit_id"]
			rival.board[slot] = {"unit_id": uid, "star": 1, "gifts": []}
			if avail.has(uid):
				avail[uid] = int(avail[uid]) - 1
			stats["added"] = int(stats["added"]) + 1
		"upgrade":
			var idx: int = int(opt["index"])
			var inst: Dictionary = rival.board[idx]
			var uid2: String = opt["unit_id"]
			inst["star"] = int(inst["star"]) + 1
			if avail.has(uid2):
				avail[uid2] = int(avail[uid2]) - int(opt["need"])
			stats["upgraded"] = int(stats["upgraded"]) + 1
		"gift":
			var idx2: int = int(opt["index"])
			var inst2: Dictionary = rival.board[idx2]
			var pool := _gift_pool(gift_tier_cap(label), inst2["gifts"])
			if pool.is_empty():
				return
			var gid: String = pool[rng.randi_range(0, pool.size() - 1)]
			(inst2["gifts"] as Array).append(gid)
			stats["gifts"] = int(stats["gifts"]) + 1


## 선호 키워드 후보 또는 기타 후보 하나를 RNG로 고른다. 후보 없음 → {}.
## 반환: {"unit_id", "cost", "kw": bool}
static func _has_kw_unit(rival: RivalState) -> bool:
	for u in rival.units():
		var d: UnitData = DataRegistry.get_unit(String(u["unit_id"]))
		if d != null and d.keyword_tags.has(rival.keyword):
			return true
	return false


## kw_only=true면 선호 키워드 후보 중에서만 고른다(없으면 {}).
static func _draw_candidate(rival: RivalState, cap_cost: int, avail: Dictionary, rng: RandomNumberGenerator,
		kw_only: bool = false) -> Dictionary:
	var kw: int = rival.keyword
	var kw_list: Array = []
	var other: Array = []
	for u in DataRegistry.all_units():
		if not UnitPool.is_pool_unit(u) or u.cost > cap_cost:
			continue
		if int(avail.get(u.unit_id, 999999)) < 1:
			continue
		var is_kw := kw != Enums.Keyword.NONE and u.keyword_tags.has(kw)
		var entry := {"unit_id": u.unit_id, "cost": u.cost, "kw": is_kw}
		if is_kw:
			kw_list.append(entry)
		else:
			other.append(entry)
	# 선호 키워드 로스터 유닛이 없으면(예: POISE) 키워드 없이 로스터 풀로 대체한다(문서 §1.6 폴백).
	var from: Array = []
	if kw_only:
		if kw_list.is_empty():
			return {}
		from = kw_list
	elif not kw_list.is_empty() and (other.is_empty() or rng.randf() < rival.kw_ratio):
		from = kw_list
	elif not other.is_empty():
		from = other
	else:
		return {}
	return from[rng.randi_range(0, from.size() - 1)]


## 기프트 후보(해당 티어 이하, 이 유닛이 아직 가지지 않은 것).
static func _gift_pool(tier_cap: int, have: Array) -> Array[String]:
	var out: Array[String] = []
	for g in DataRegistry.all_gifts():
		if g.tier <= tier_cap and not have.has(g.gift_id):
			out.append(g.gift_id)
	return out


## 채움 순서상 비어 있는 첫 칸 index. 없으면 -1.
static func _first_empty(rival: RivalState) -> int:
	for idx in FILL_ORDER:
		if rival.board[idx] == null:
			return idx
	return -1
