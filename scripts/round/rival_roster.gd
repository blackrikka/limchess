class_name RivalRoster extends RefCounted
## 거울 너머의 단테 라이벌 로스터 (FORMAT_REDESIGN §1.5·§1.6). 화면을 모른다. 전부 시드로 결정적.
## RoundDirector가 쓰는 API: pick_opponent / resolve_vs_round / evolve_all / alive_by_kw / holdings / standings.
## 라운드 인덱스는 "s-i" 라벨로 받는다(RivalAI.index_of).

const DEFAULT_COUNT := 7
const DAMAGE_BASE := {1: 2, 2: 5, 3: 8}   # VS 패배 기본 피해(층별)
const MATCH_SCALE := 0.15                   # AI 대 AI 승률 로지스틱 척도
const RECENT_KEEP := 2                      # 플레이어 직전 상대 제외 수
const PICK_HP_SCALE := 10.0                 # 매칭 가중치: HP 차 10마다 가중 절반

var run_seed: int = 0
var rivals: Array[RivalState] = []
var player_recent: Array[String] = []


func _init(seed_v: int = 0, count: int = DEFAULT_COUNT) -> void:
	run_seed = seed_v
	if count <= 0:
		return
	var specs := _specs()
	var n := clampi(count, 1, specs.size())
	for i in range(n):
		var sp: Dictionary = specs[i]
		var r := RivalState.new()
		r.id = sp["id"]
		r.display_name = sp["name"]
		r.keyword = sp["kw"]
		r.theme = sp["theme"]
		r.personality = sp["personality"]
		r.power_mult = sp["power_mult"]
		r.kw_ratio = sp["kw_ratio"]
		rivals.append(r)
	# 초기 보드: 1-1 시점 진화(부족한 사본은 제외하고 배정)
	for r in rivals:
		RivalAI.evolve(r, "1-1", run_seed, free_for(r, {}, {}))


## 성향 표. 키워드 1:1 대응(RIVAL 7명 = 키워드 7종). 키워드 순서: BURN 1 … CHARGE 7.
static func _specs() -> Array:
	return [
		{"id": "rival_ash", "name": "잿빛 거울의 단테", "kw": Enums.Keyword.BURN, "theme": Enums.ThemeTag.LIU,
			"personality": "level", "power_mult": 1.00, "kw_ratio": 0.70},
		{"id": "rival_feast", "name": "핏빛 연회의 단테", "kw": Enums.Keyword.BLEED, "theme": Enums.ThemeTag.LAMANCHALAND,
			"personality": "reroll", "power_mult": 0.95, "kw_ratio": 0.70},
		{"id": "rival_oath", "name": "강철 서약의 단테", "kw": Enums.Keyword.TREMOR, "theme": Enums.ThemeTag.ZWEI,
			"personality": "tank", "power_mult": 1.05, "kw_ratio": 0.60},
		{"id": "rival_beast", "name": "검은 짐승의 단테", "kw": Enums.Keyword.RUPTURE, "theme": Enums.ThemeTag.HEUKSU,
			"personality": "aggro", "power_mult": 1.15, "kw_ratio": 0.80},
		{"id": "rival_hill", "name": "폭풍 언덕의 단테", "kw": Enums.Keyword.SINKING, "theme": Enums.ThemeTag.WUTHERING,
			"personality": "lose_streak", "power_mult": 0.85, "kw_ratio": 0.70},
		{"id": "rival_sheath", "name": "칼집의 단테", "kw": Enums.Keyword.POISE, "theme": Enums.ThemeTag.GEOMGYE,
			"personality": "synergy", "power_mult": 1.00, "kw_ratio": 0.70},
		{"id": "rival_train", "name": "정리 열차의 단테", "kw": Enums.Keyword.CHARGE, "theme": Enums.ThemeTag.WSHIP,
			"personality": "balance", "power_mult": 1.00, "kw_ratio": 0.50},
	]


func get_rival(rid: String) -> RivalState:
	for r in rivals:
		if r.id == rid:
			return r
	return null


func rival_ids() -> Array[String]:
	var out: Array[String] = []
	for r in rivals:
		out.append(r.id)
	return out


func alive_rivals() -> Array[RivalState]:
	var out: Array[RivalState] = []
	for r in rivals:
		if r.alive:
			out.append(r)
	return out


func alive_count() -> int:
	var n := 0
	for r in rivals:
		if r.alive:
			n += 1
	return n


## UnitPool.simulated_rival_holdings(round, alive_by_kw)와 같은 형식: {keyword(int): bool}.
## 로스터에 있는 키워드만 키로 가진다(라이벌 3명이면 3키).
func alive_by_kw() -> Dictionary:
	var out: Dictionary = {}
	for r in rivals:
		out[r.keyword] = r.alive
	return out


## 생존 라이벌 보드의 사본 합계 {unit_id: copies}. 탈락 라이벌은 release(0).
## 실제 풀 점유 입력(GameState.rival_holdings)으로 쓸 수 있다. 상한 0.6×BAG는 UnitPool이 적용한다.
func holdings() -> Dictionary:
	var out: Dictionary = {}
	for r in rivals:
		if not r.alive:
			continue
		var cp: Dictionary = r.copies()
		for uid in cp:
			out[uid] = int(out.get(uid, 0)) + int(cp[uid])
	return out


## 라이벌 r이 추가로 가져갈 수 있는 사본 수 {unit_id: int}(풀 대상 id만).
## = min(BAG − 플레이어 − 상점 − 타 라이벌, floor(0.6×BAG) − 타 라이벌) − 자기 보유.
func free_for(r: RivalState, player_copies: Dictionary, shop_copies: Dictionary) -> Dictionary:
	var others: Dictionary = {}
	for o in rivals:
		if o == r or not o.alive:
			continue
		for uid in o.copies():
			others[uid] = int(others.get(uid, 0)) + int(o.copies()[uid])
	var own := r.copies()
	var out: Dictionary = {}
	for id in UnitPool.pool_ids():
		var bag := UnitPool.bag_of(id)
		var o_n := int(others.get(id, 0))
		var cap := floori(UnitPool.RIVAL_CAP_RATIO * float(bag))
		var by_bag := bag - int(player_copies.get(id, 0)) - int(shop_copies.get(id, 0)) - o_n
		var by_cap := cap - o_n
		var mine := int(own.get(id, 0))
		out[id] = maxi(mini(by_bag, by_cap) - mine, 0)
	return out


## 생존 라이벌 전원을 라벨 시점으로 진화. 순서는 로스터 순서(결정적).
func evolve_all(label: String, player_copies: Dictionary = {}, shop_copies: Dictionary = {}) -> void:
	for r in rivals:
		if not r.alive:
			continue
		RivalAI.evolve(r, label, run_seed, free_for(r, player_copies, shop_copies))


## 이번 VS 라운드의 상대. 생존 라이벌 중 플레이어 직전 2명을 제외하고, HP가 플레이어와 가까울수록 가중.
## 전원 탈락이면 Mirror Echo. 순수 함수(상태 변경 없음): 기록은 record_opponent.
func pick_opponent(label: String, player_hp: int) -> RivalState:
	var alive := alive_rivals()
	if alive.is_empty():
		return mirror_echo(label)
	var pool: Array[RivalState] = []
	for r in alive:
		if not player_recent.has(r.id):
			pool.append(r)
	if pool.is_empty():
		pool = alive
	var weights: Array[float] = []
	var total := 0.0
	for r in pool:
		var w := 1.0 / (1.0 + absf(float(r.hp - player_hp)) / PICK_HP_SCALE)
		weights.append(w)
		total += w
	var rng := RivalAI.rng_for(run_seed, "pick", RivalAI.index_of(label))
	var roll := rng.randf() * total
	var acc := 0.0
	for i in range(pool.size()):
		acc += weights[i]
		if roll < acc:
			return pool[i]
	return pool[pool.size() - 1]


## 플레이어 직전 상대 기록(최대 RECENT_KEEP개).
func record_opponent(rid: String) -> void:
	player_recent.append(rid)
	while player_recent.size() > RECENT_KEEP:
		player_recent.pop_front()


## 라운드 하나의 라이벌 측 처리(VS 전용). 순서: 플레이어 상대 HP 손실 → 나머지 자동 판정 → 상대 기록.
## player_survivors: [{"unit_id","star"}] 플레이어 생존 유닛(플레이어 승리 시에만 사용).
## 반환: {"opponent", "rival_damage", "opponent_eliminated", "others": [...duels], "eliminated": [ids], "alive": n}
func resolve_vs_round(label: String, opponent_id: String, player_won: bool, player_survivors: Array) -> Dictionary:
	var summary := {"opponent": opponent_id, "rival_damage": 0, "opponent_eliminated": false,
		"others": [], "eliminated": [], "alive": alive_count()}
	var r := get_rival(opponent_id)
	if r != null and r.alive:
		var res := apply_vs_loss(label, opponent_id, player_won, player_survivors)
		summary["rival_damage"] = int(res.get("damage", 0))
		summary["opponent_eliminated"] = bool(res.get("eliminated", false))
		record_opponent(opponent_id)
	var duels := simulate_others(label, opponent_id)
	summary["others"] = duels
	var elim: Array = []
	for d in duels:
		if bool(d["eliminated"]):
			elim.append(d["loser"])
	if bool(summary["opponent_eliminated"]):
		elim.push_front(opponent_id)
	summary["eliminated"] = elim
	summary["alive"] = alive_count()
	return summary


## 플레이어가 상대 라이벌을 이기면 그 라이벌이 피해를 받는다(공식: loss_damage). 패배·에코면 변화 없음.
func apply_vs_loss(label: String, rival_id: String, player_won: bool, player_survivors: Array) -> Dictionary:
	var r := get_rival(rival_id)
	if r == null or not r.alive:
		return {"damage": 0, "eliminated": false}
	if not player_won:
		return {"damage": 0, "eliminated": false}
	var dmg := loss_damage(RivalAI.stage_of(label), player_survivors)
	var out := _take_damage(r, dmg, RivalAI.index_of(label))
	return {"damage": dmg, "eliminated": out}


## 나머지 생존 라이벌끼리 한 번씩 자동 판정(VS 라운드마다 1회). 시드 셔플 후 2명씩 짝짓는다.
## 홀수면 남은 1명은 Mirror Echo와 판정. 반환: 판정 결과 배열.
func simulate_others(label: String, opponent_id: String) -> Array:
	var stage := RivalAI.stage_of(label)
	var idx := RivalAI.index_of(label)
	var others: Array[RivalState] = []
	for r in alive_rivals():
		if r.id != opponent_id:
			others.append(r)
	var rng := RivalAI.rng_for(run_seed, "others", idx)
	for i in range(others.size() - 1, 0, -1):
		var j := rng.randi_range(0, i)
		var tmp := others[i]
		others[i] = others[j]
		others[j] = tmp
	var out: Array = []
	var i := 0
	while i + 1 < others.size():
		out.append(_duel(others[i], others[i + 1], label, rng))
		i += 2
	if others.size() % 2 == 1:
		out.append(_duel(others[others.size() - 1], mirror_echo(label), label, rng))
	return out


## 두 판정자의 한 판. P(A승) = 1/(1+exp(-(PS_A-PS_B)/(0.15×(PS_A+PS_B)/2))).
## 승자 생존 수 k = clamp(round(n_W×(1−PS_L/PS_W)) + 1, 1, n_W), 패자 피해 = loss_damage(stage, 승자 생존 k체).
func _duel(a: RivalState, b: RivalState, label: String, rng: RandomNumberGenerator) -> Dictionary:
	var stage := RivalAI.stage_of(label)
	var ps_a := a.power_score()
	var ps_b := b.power_score()
	var p := win_prob(ps_a, ps_b)
	var a_wins := rng.randf() < p
	var w: RivalState = a if a_wins else b
	var l: RivalState = b if a_wins else a
	var ps_w := w.power_score() if a_wins else ps_b
	var ps_l := ps_b if a_wins else ps_a
	var n_w := w.unit_count()
	var k := 0
	var survivors: Array = []
	if n_w > 0:
		var ratio := ps_l / ps_w if ps_w > 0.0 else 1.0
		k = clampi(roundi(float(n_w) * (1.0 - ratio)) + 1, 1, n_w)
		survivors = _top_units(w, k)
	var dmg := loss_damage(stage, survivors)
	var eliminated := false
	if not l.is_echo and l.alive:
		eliminated = _take_damage(l, dmg, RivalAI.index_of(label))
	_note_pair(a, b)
	return {"a": a.id, "b": b.id, "p_a": p, "winner": w.id, "loser": l.id,
		"survivors": k, "damage": dmg, "eliminated": eliminated}


func _note_pair(a: RivalState, b: RivalState) -> void:
	if not a.is_echo:
		_push_recent(a, b.id)
	if not b.is_echo:
		_push_recent(b, a.id)


func _push_recent(r: RivalState, other_id: String) -> void:
	r.recent_opponents.append(other_id)
	while r.recent_opponents.size() > RECENT_KEEP:
		r.recent_opponents.pop_front()


## HP 차감 + 탈락 처리. 탈락 순위 = (탈락 시점 생존 라이벌 수) + 1 (플레이어 포함). 첫 탈락 = 8위.
func _take_damage(r: RivalState, dmg: int, idx: int) -> bool:
	r.hp = maxi(r.hp - dmg, 0)
	if r.hp > 0 or not r.alive:
		return false
	var before := alive_count()
	r.alive = false
	r.eliminated_round = idx
	r.placement = before + 1
	return true


## 생존 유닛 중 강한 순(cost×star 내림차순, index 오름차순)으로 k개.
func _top_units(w: RivalState, k: int) -> Array:
	var us := w.units()
	us.sort_custom(func(a, b):
		var pa: int = int(a["cost"]) * int(a["star"])
		var pb: int = int(b["cost"]) * int(b["star"])
		if pa != pb:
			return pa > pb
		return int(a["index"]) < int(b["index"]))
	var out: Array = []
	for i in range(mini(k, us.size())):
		out.append({"unit_id": us[i]["unit_id"], "star": us[i]["star"]})
	return out


## Mirror Echo: 탈락 라이벌 중 가장 강했던(탈락 시 보드 파워 최대) 라이벌의 마지막 보드, 한 명 별 +1.
## 탈락자가 없으면 라벨 시점 목표 PI로 만든 가상 보드(키워드 없음).
func mirror_echo(label: String) -> RivalState:
	var src: RivalState = null
	var best := -1.0
	for r in rivals:
		if r.alive:
			continue
		var p := r.power_score()
		if p > best:
			best = p
			src = r
	var e := RivalState.new()
	e.id = RivalState.ECHO_ID
	e.display_name = "거울 메아리"
	e.is_echo = true
	e.hp = 0
	if src != null:
		e.keyword = src.keyword
		e.theme = src.theme
		e.level = src.level
		e.board = src.clone_board()
		for i in range(e.board.size()):
			var inst = e.board[i]
			if inst is Dictionary and int(inst["star"]) < RivalState.STAR_MULT.size():
				inst["star"] = int(inst["star"]) + 1
				break
		return e
	e.keyword = Enums.Keyword.NONE
	e.level = RivalAI.target_level(label)
	e.power_mult = 1.0
	e.kw_ratio = 0.0
	RivalAI.evolve(e, label, run_seed ^ 0x51ED, {})
	return e


## 플레이어 순위(1..8). HP > 0(클리어): 1 + (나보다 HP가 높은 생존 라이벌 수). 사망: (생존 라이벌 수) + 1.
func player_placement(player_hp: int) -> int:
	if player_hp <= 0:
		return alive_count() + 1
	var higher := 0
	for r in rivals:
		if r.alive and r.hp > player_hp:
			higher += 1
	return higher + 1


## 전체 순위표 1..(라이벌 수+1). 생존 참가자(플레이어 포함, HP 내림차순, 동률은 플레이어 우선, 라이벌은 로스터 순)가 앞,
## 탈락 라이벌은 탈락 순서 역순(placement). 반환: [{"id","rank","hp","alive"}] rank 오름차순.
func standings(player_hp: int, player_alive: bool) -> Array:
	var entries: Array = []
	var live: Array = []
	if player_alive and player_hp > 0:
		live.append({"id": "player", "hp": player_hp, "order": -1})
	for i in range(rivals.size()):
		var r: RivalState = rivals[i]
		if r.alive:
			live.append({"id": r.id, "hp": r.hp, "order": i})
	live.sort_custom(func(a, b):
		if int(a["hp"]) != int(b["hp"]):
			return int(a["hp"]) > int(b["hp"])
		return int(a["order"]) < int(b["order"]))
	for i in range(live.size()):
		entries.append({"id": live[i]["id"], "rank": i + 1, "hp": live[i]["hp"], "alive": true})
	if not (player_alive and player_hp > 0):
		entries.append({"id": "player", "rank": live.size() + 1, "hp": player_hp, "alive": false})
	var dead: Array = []
	for r in rivals:
		if not r.alive:
			dead.append(r)
	dead.sort_custom(func(a, b): return a.placement < b.placement)
	for r in dead:
		entries.append({"id": r.id, "rank": r.placement, "hp": 0, "alive": false})
	entries.sort_custom(func(a, b): return int(a["rank"]) < int(b["rank"]))
	return entries


## 두 파워의 승률. PS 합이 0이면 0.5.
static func win_prob(ps_a: float, ps_b: float) -> float:
	var avg := (ps_a + ps_b) * 0.5
	if avg <= 0.0:
		return 0.5
	var z := (ps_a - ps_b) / (MATCH_SCALE * avg)
	return 1.0 / (1.0 + exp(-z))


## VS 패배 피해 (FORMAT §1.4): STAGE_BASE[stage] + Σ 승자 생존체 (star + (cost ≥ 4 ? 1 : 0)).
## survivors: [{"unit_id","star"}]. 플레이어 측 RoundRules.loss_damage와 같은 공식.
static func loss_damage(stage: int, survivors: Array) -> int:
	var dmg: int = int(DAMAGE_BASE.get(clampi(stage, 1, 3), 2))
	for s in survivors:
		var d: UnitData = DataRegistry.get_unit(String(s.get("unit_id", "")))
		var cost := d.cost if d != null else 1
		dmg += int(s.get("star", 1)) + (1 if cost >= 4 else 0)
	return dmg


func to_dict() -> Dictionary:
	var rs: Array = []
	for r in rivals:
		rs.append(r.to_dict())
	return {"run_seed": run_seed, "player_recent": Array(player_recent), "rivals": rs}


static func from_dict(d: Dictionary) -> RivalRoster:
	var ro := RivalRoster.new(int(d.get("run_seed", 0)), 0)
	ro.run_seed = int(d.get("run_seed", 0))
	ro.rivals.clear()
	for rd in Array(d.get("rivals", [])):
		ro.rivals.append(RivalState.from_dict(rd))
	ro.player_recent.clear()
	for x in Array(d.get("player_recent", [])):
		ro.player_recent.append(String(x))
	return ro
