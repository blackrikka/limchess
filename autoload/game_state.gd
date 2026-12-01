extends Node
## 런(한 번의 진행) 상태 오토로드 (GameState).
## 골드/보드/벤치/상점 등 모든 변경은 이 스크립트의 메서드로 한다. 변경마다 EventBus 시그널을 방출한다.
## 보드 인덱스 = row*4 + col (col 0..3 = 전장 x, row 0..3). 벤치 인덱스 0..8.
## 슬롯 원소: null 또는 {"unit_id": String, "star": int, "gifts": Array[String]}.

const BOARD_SIZE := 16
const BENCH_SIZE := 9
const SHOP_SIZE := 5
const MAX_BUS_LEVEL := 9
const MAX_STAR := 3
const REROLL_COST := 2
const XP_BUY_COST := 4
const XP_BUY_AMOUNT := 4
const BASE_INCOME := 5
const MAX_INTEREST := 5
## 버스 레벨 n의 누적 XP 임계값은 인덱스 n-1. 레벨 n→n+1 필요 XP = [n] - [n-1].
const XP_THRESHOLDS := [0, 0, 2, 6, 10, 20, 36, 56, 80]
## XP 곡선 v2(TFT_APPLICATION §2.4). 패시브 XP(FR-F) 병합 시점에만 true로 켠다.
const XP_CURVE_V2 := false
const XP_THRESHOLDS_V2 := [0, 0, 2, 6, 12, 22, 40, 64, 96]
## 배치 가능 유닛 상한(증강 board_slots 포함).
const MAX_BOARD_UNITS := 10
## 전투 payload에서 가산되는 증강 키 / OR 처리되는 증강 키.
const AUG_ADDITIVE_BATTLE_KEYS := ["start_team_sp", "start_team_mana", "clash_win_team_sp", "clash_win_team_mana"]
const AUG_OR_BATTLE_KEYS := ["clash_loss_half_power"]
## LCB 시너지 단계(인덱스 1/2/3 = T1/T2/T3)별 추가 무료 리롤(기본 +1과 별도). 비누적: T2 +1, T3도 +1(T2 값과 동일, 누적 아님).
const LCB_REROLL_BY_TIER := [0, 0, 1, 1]
## 히든 시너지(kind 3) 카운트: 고유 sinner_id 수. 적 전용(sinner_id < 0)은 제외.
const SYNERGY_KIND_HIDDEN := 3
const ZONE_BOARD := "board"
const ZONE_BENCH := "bench"
## 판매 환급 배수: star 1=1배, 2=3배, 3=9배 (cost 곱).
const SELL_MULT := [1, 3, 9]
## 유닛 1명이 장착할 수 있는 기프트 수.
const MAX_GIFTS_PER_UNIT := 3
## 기프트 강화 단계: 0='' (기본), 1='+', 2='++'(최대). 효과 배율은 인덱스 그대로.
const MAX_GIFT_PLUS := 2
const GIFT_PLUS_FACTOR := [1.0, 1.5, 2.0]

var dante_hp: int = 100
var dante_max_hp: int = 100
## 엔케팔린(재화).
var gold: int = 5
var win_streak: int = 0
var lose_streak: int = 0
var bus_level: int = 3
var bus_xp: int = 0
var floor_index: int = 1
var node_col: int = -1
var node_row: int = -1
var mirror_shards: int = 2
var round_no: int = 0
## 미장착 기프트 인벤토리.
var owned_gifts: Array[String] = []
var event_flags: Dictionary = {}
## MirrorMap이 저장하는 맵 데이터.
var map_data: Dictionary = {}
var board: Array = []
var bench: Array = []
var shop: Array = []
var free_rerolls: int = 0
## 사건 변조: clash_loss_half_power(bool), clash_win_team_mana(int), clash_win_team_sp(int),
## start_team_sp(int), first_battle_atk_speed_mult(float).
var battle_modifiers: Dictionary = {}
## 상점 잠금(다음 라운드 상점 1회 보존). consume_shop_lock()이 소비한다.
var shop_locked: bool = false
## 라이벌 점유 수량 {unit_id: int}. 쓰기는 TA-1/FR-B 담당, 읽기는 UnitPool이 덕 타이핑으로 한다.
var rival_holdings: Dictionary = {}
## 선택한 증강체 id 목록 / 증강 누적 효과 {key: value}(숫자 가산, synergy_bonus는 {kw: int}).
var augments: Array[String] = []
var augment_mods: Dictionary = {}
## 설정: 전투 개시 시 벤치→보드 자동 배치(기본 ON).
var board_auto_fill: bool = true
## 런 시드(FR-F와 같은 이름). 이 파일에서는 저장/불러오기만 한다.
var run_seed: int = 0


func _init() -> void:
	_reset_slots()


## 새 런 시작: 모든 진행 상태 초기화.
func new_run() -> void:
	dante_hp = 100
	dante_max_hp = 100
	gold = 5
	win_streak = 0
	lose_streak = 0
	bus_level = 3
	bus_xp = 0
	floor_index = 1
	node_col = -1
	node_row = -1
	mirror_shards = 2
	round_no = 0
	owned_gifts.clear()
	event_flags.clear()
	map_data.clear()
	battle_modifiers.clear()
	shop_locked = false
	rival_holdings.clear()
	augments.clear()
	augment_mods.clear()
	free_rerolls = 0
	_reset_slots()
	_emit_all()


func add_gold(n: int) -> void:
	gold += n
	EventBus.gold_changed.emit(gold)


func spend_gold(n: int) -> bool:
	if n < 0 or n > gold:
		return false
	gold -= n
	EventBus.gold_changed.emit(gold)
	return true


func damage_dante(n: int) -> void:
	dante_hp = maxi(0, dante_hp - n)
	EventBus.hp_changed.emit(dante_hp)


func heal_dante(n: int) -> void:
	dante_hp = mini(dante_max_hp, dante_hp + n)
	EventBus.hp_changed.emit(dante_hp)


## 현재 버스 레벨에서 보드에 배치 가능한 최대 유닛 수.
func get_max_units_on_board() -> int:
	return mini(bus_level + int(augment_value("board_slots", 0.0)), MAX_BOARD_UNITS)


func count_board_units() -> int:
	var n := 0
	for u in board:
		if u != null:
			n += 1
	return n


## 벤치 빈 칸에 유닛 추가 후 자동 합성 시도.
## 벤치가 가득 찼으면: 1★ 유닛이고 보드+벤치에 같은 1★ 사본이 2개 이상일 때만 합성 완성 구매(_merge_incoming). 아니면 false.
func add_unit_to_bench(unit_id: String, star: int = 1) -> bool:
	var idx := _first_empty_bench()
	if idx < 0:
		if star != 1 or copies_owned(unit_id, 1) < 2:
			return false
		_merge_incoming(unit_id)
		return true
	bench[idx] = _make_instance(unit_id, star)
	EventBus.bench_changed.emit()
	try_merge()
	return true


## 구매 가능 여부: 벤치 빈 칸이 있거나, 보드+벤치에 같은 1★ 사본이 2개 이상 있다.
func can_accept_unit(unit_id: String) -> bool:
	return _first_empty_bench() >= 0 or copies_owned(unit_id, 1) >= 2


## 보드+벤치에서 unit_id이고 star가 같은 유닛 수.
func copies_owned(unit_id: String, star: int = 1) -> int:
	var n := 0
	for arr in [board, bench]:
		for inst in arr:
			if inst != null and String(inst["unit_id"]) == unit_id and int(inst["star"]) == star:
				n += 1
	return n


## 들어오는 1★ 유닛 = 세 번째 사본. 기존 1★ 사본 2개(보드 우선)를 합쳐 2★ 한 개로 만든다. 연쇄 합성 포함.
func _merge_incoming(unit_id: String) -> void:
	var refs: Array = []
	for i in range(board.size()):
		if _is_one_star(board[i], unit_id):
			refs.append(Vector2i(0, i))
	for i in range(bench.size()):
		if _is_one_star(bench[i], unit_id):
			refs.append(Vector2i(1, i))
	if refs.size() < 2:
		return
	_apply_merge([refs[0], refs[1]])
	try_merge()


func _is_one_star(inst: Variant, unit_id: String) -> bool:
	return inst != null and String(inst["unit_id"]) == unit_id and int(inst["star"]) == 1


func _first_empty_bench() -> int:
	for i in range(BENCH_SIZE):
		if bench[i] == null:
			return i
	return -1


## 보드+벤치에서 같은 unit_id·star 3개를 찾아 star+1 한 개로 합친다. 반복 수행.
## 결과 위치는 먼저 발견된 보드 칸 우선(보드 → 벤치 순 탐색). 합쳐진 유닛의 기프트는 합집합.
## 하나라도 합성되면 true.
func try_merge() -> bool:
	var merged_any := false
	while true:
		var triple := _find_merge_triple()
		if triple.is_empty():
			break
		_apply_merge(triple)
		merged_any = true
	return merged_any


## 판매 미리보기(UI 호버용). 실제 판매와 같은 환급 값, 상태는 바꾸지 않는다. 빈 칸이면 0.
func sell_preview(from_board: bool, index: int) -> int:
	var arr: Array = board if from_board else bench
	if index < 0 or index >= arr.size() or arr[index] == null:
		return 0
	return _sell_refund(arr[index])


## 판매. from_board=true면 board[index], 아니면 bench[index]. 환급 골드를 반환(실패 시 0).
func sell_unit(from_board: bool, index: int) -> int:
	var arr: Array = board if from_board else bench
	if index < 0 or index >= arr.size():
		return 0
	var inst = arr[index]
	if inst == null:
		return 0
	var refund := _sell_refund(inst)
	# 판매한 유닛의 기프트는 보관함으로 돌아간다.
	for g in inst["gifts"]:
		owned_gifts.append(String(g))
	arr[index] = null
	add_gold(refund)
	EventBus.board_changed.emit()
	EventBus.bench_changed.emit()
	EventBus.synergy_changed.emit()
	EventBus.gifts_changed.emit()
	return refund


## ---------------------------------------------------------------- 기프트

## 보관함(owned_gifts)의 기프트 한 개를 유닛에 장착한다. 실패 조건: 유닛 없음, 3개 가득 참, 보관함에 없음.
func equip_gift(gift_id: String, zone: String, index: int) -> bool:
	var inst := _unit_at(zone, index)
	if inst.is_empty():
		return false
	var gifts: Array = inst["gifts"]
	if gifts.size() >= MAX_GIFTS_PER_UNIT:
		return false
	var oi := owned_gifts.find(gift_id)
	if oi < 0:
		return false
	owned_gifts.remove_at(oi)
	gifts.append(gift_id)
	_emit_gift_changes()
	return true


## 장착 기프트 한 개(gift_slot)를 해제해 보관함으로 돌려보낸다.
func unequip_gift(zone: String, index: int, gift_slot: int) -> bool:
	var inst := _unit_at(zone, index)
	if inst.is_empty():
		return false
	var gifts: Array = inst["gifts"]
	if gift_slot < 0 or gift_slot >= gifts.size():
		return false
	owned_gifts.append(String(gifts[gift_slot]))
	gifts.remove_at(gift_slot)
	_emit_gift_changes()
	return true


## 유닛 간 기프트 이동(장착 기프트 하나를 다른 유닛으로). 대상이 3개 가득 찼으면 false.
func move_gift(from_zone: String, from_index: int, gift_slot: int, to_zone: String, to_index: int) -> bool:
	if from_zone == to_zone and from_index == to_index:
		return false
	var src := _unit_at(from_zone, from_index)
	var dst := _unit_at(to_zone, to_index)
	if src.is_empty() or dst.is_empty():
		return false
	var sg: Array = src["gifts"]
	var dg: Array = dst["gifts"]
	if gift_slot < 0 or gift_slot >= sg.size() or dg.size() >= MAX_GIFTS_PER_UNIT:
		return false
	dg.append(String(sg[gift_slot]))
	sg.remove_at(gift_slot)
	_emit_gift_changes()
	return true


## 기프트 id의 강화 단계(0/1/2). "gift_x++"는 2.
static func gift_plus_level(gift_id: String) -> int:
	return mini(gift_id.length() - gift_id.rstrip("+").length(), MAX_GIFT_PLUS)


## 강화 단계를 제외한 기본 id.
static func gift_base_id(gift_id: String) -> String:
	return gift_id.rstrip("+")


## 표시 이름: 기프트 이름 + 강화 표시('+' / '++'). 데이터가 없으면 id 그대로.
func gift_name(gift_id: String) -> String:
	var gd: GiftData = DataRegistry.get_gift(gift_id)
	var nm := gift_id
	if gd != null:
		nm = gd.display_name
	return nm + plus_marks(gift_plus_level(gift_id))


## 기프트 id 목록의 합산 효과. 키별 합계(float). '+'는 ×1.5, '++'는 ×2.0 배율.
func gift_effective_mods(gift_ids: Array) -> Dictionary:
	var out: Dictionary = {}
	for g in gift_ids:
		var gid := String(g)
		var gd: GiftData = DataRegistry.get_gift(gid)
		if gd == null:
			continue
		var factor := float(GIFT_PLUS_FACTOR[gift_plus_level(gid)])
		for key in gd.stat_mods.keys():
			out[key] = float(out.get(key, 0.0)) + float(gd.stat_mods[key]) * factor
	return out


## 강화 대상 목록. 보관함 기프트와 장착 기프트 모두 포함(최대 단계도 포함하며, UI에서 비활성 처리).
## 항목: {"where": "owned"|"unit", "index": int(보관함 인덱스 또는 칸 인덱스), "zone": String, "slot": int, "gift_id": String, "unit_name": String}
func enhance_candidates() -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for i in range(owned_gifts.size()):
		out.append({"where": "owned", "index": i, "zone": "", "slot": -1,
			"gift_id": owned_gifts[i], "unit_name": ""})
	for zone in [ZONE_BOARD, ZONE_BENCH]:
		var arr := _zone_array(zone)
		for i in range(arr.size()):
			var inst = arr[i]
			if inst == null:
				continue
			var uname := String(inst["unit_id"])
			var ud := DataRegistry.get_unit(uname)
			if ud != null:
				uname = ud.display_name
			var gifts: Array = inst["gifts"]
			for s in range(gifts.size()):
				out.append({"where": "unit", "index": i, "zone": zone, "slot": s,
					"gift_id": String(gifts[s]), "unit_name": uname})
	return out


## 기프트 한 개를 한 단계 강화('+' 추가). 이미 최대 단계이거나 대상이 없으면 false.
func enhance_gift_ref(ref: Dictionary) -> bool:
	var gid := ""
	if String(ref.get("where", "")) == "owned":
		var oi := int(ref.get("index", -1))
		if oi < 0 or oi >= owned_gifts.size():
			return false
		gid = owned_gifts[oi]
		var nxt := _enhanced_id(gid)
		if nxt == "":
			return false
		owned_gifts[oi] = nxt
	else:
		var inst := _unit_at(String(ref.get("zone", "")), int(ref.get("index", -1)))
		if inst.is_empty():
			return false
		var gifts: Array = inst["gifts"]
		var slot := int(ref.get("slot", -1))
		if slot < 0 or slot >= gifts.size():
			return false
		var nxt2 := _enhanced_id(String(gifts[slot]))
		if nxt2 == "":
			return false
		gifts[slot] = nxt2
	_emit_gift_changes()
	return true


static func _enhanced_id(gift_id: String) -> String:
	var lvl := gift_plus_level(gift_id)
	if lvl >= MAX_GIFT_PLUS:
		return ""
	return gift_base_id(gift_id) + plus_marks(lvl + 1)


## 강화 단계 표시 문자열: 0='', 1='+', 2='++'.
static func plus_marks(lvl: int) -> String:
	var s := ""
	for _i in range(lvl):
		s += "+"
	return s


func _unit_at(zone: String, index: int) -> Dictionary:
	var arr := _zone_array(zone)
	if index < 0 or index >= arr.size():
		return {}
	var inst = arr[index]
	if inst == null:
		return {}
	return inst as Dictionary


func _emit_gift_changes() -> void:
	EventBus.gifts_changed.emit()
	EventBus.board_changed.emit()
	EventBus.bench_changed.emit()



## 칸 이동. zone ∈ "board" / "bench". 대상 칸이 차 있으면 스왑.
## 벤치→보드 이동이고 대상 칸이 비어 있는데 보드가 가득 찼으면 false.
func move_unit(from_zone: String, from_idx: int, to_zone: String, to_idx: int) -> bool:
	var src_arr := _zone_array(from_zone)
	var dst_arr := _zone_array(to_zone)
	if src_arr.is_empty() or dst_arr.is_empty():
		return false
	if from_idx < 0 or from_idx >= src_arr.size():
		return false
	if to_idx < 0 or to_idx >= dst_arr.size():
		return false
	var src = src_arr[from_idx]
	if src == null:
		return false
	var dst = dst_arr[to_idx]
	if to_zone == ZONE_BOARD and from_zone == ZONE_BENCH and dst == null \
			and count_board_units() >= get_max_units_on_board():
		return false
	src_arr[from_idx] = dst
	dst_arr[to_idx] = src
	EventBus.board_changed.emit()
	EventBus.bench_changed.emit()
	EventBus.synergy_changed.emit()
	return true


## 보드 위 활성 시너지. {synergy_id: {"count": int, "tier": int}}.
## count = 보드 위 서로 다른 unit_id 중 해당 시너지에 속하는 수.
## 히든(kind 3, 단테의 시계 공명)은 count = 보드 위 고유 sinner_id 수(같은 수감자 여러 명은 1).
## tier = 도달한 가장 높은 임계값(미달성 0). 예: 화상 4명이면 tier 4.
## 모든 시너지를 포함하며(비활성은 0/0), LCB/키워드/테마 규칙은 SynergyData에 따른다.
func compute_synergies() -> Dictionary:
	var datas := _board_datas()
	var bonus := effective_synergy_bonus()
	var result: Dictionary = {}
	for syn in DataRegistry.all_synergies():
		var count := _synergy_count(syn, datas) + int(bonus.get(syn.synergy_id, 0))
		var tier := 0
		for t in syn.thresholds:
			if count >= t:
				tier = t
		result[syn.synergy_id] = {"count": count, "tier": tier}
	return result


## 라운드 종료 수입. 기본 5 + 이자(gold/10, 최대 5) + 연승/연패 보너스 + LCB 시너지 보너스.
## 즉시 add_gold 적용, 무료 리롤 +1. 내역 반환: {"base","interest","streak","synergy","total"}.
## 증강 보정: 이자 상한 +interest_cap, 수입 +flat_income, 무료 리롤 +free_reroll. round_no += 1.
func end_round_income() -> Dictionary:
	var base := BASE_INCOME
	var interest_cap := MAX_INTEREST + int(augment_value("interest_cap", 0.0))
	var interest := mini(floori(float(gold) / 10.0), interest_cap)
	var streak := _streak_bonus()
	var syn: Dictionary = compute_synergies()
	var syn_bonus := _synergy_income_bonus(syn)
	var lcb_reroll := _lcb_reroll_bonus(syn)
	var flat := int(augment_value("flat_income", 0.0))
	var aug_reroll := int(augment_value("free_reroll", 0.0))
	var total := base + interest + streak + syn_bonus + flat
	add_gold(total)
	free_rerolls += 1 + lcb_reroll + aug_reroll
	round_no += 1
	return {"base": base, "interest": interest, "streak": streak, "synergy": syn_bonus,
		"lcb_reroll": lcb_reroll, "flat_income": flat, "augment_reroll": aug_reroll, "total": total}


## 전투 노드 결과 기록. 승: 연승+1, 연패 0 / 패: 연승 0, 연패+1. (비전투 노드는 호출하지 않는다.)
func record_battle(player_won: bool) -> void:
	if player_won:
		win_streak += 1
		lose_streak = 0
	else:
		win_streak = 0
		lose_streak += 1


## 4엔케팔린으로 버스 XP +4. 레벨업 처리(최대 9). 실패(골드 부족/최대 레벨)면 false.
func xp_buy() -> bool:
	if bus_level >= MAX_BUS_LEVEL:
		return false
	if not spend_gold(XP_BUY_COST):
		return false
	add_bus_xp(XP_BUY_AMOUNT)
	return true


## 버스 경험치를 직접 더하고 레벨업을 처리한다(최대 레벨이면 무시). 디버그 치트와 xp_buy가 함께 쓴다.
func add_bus_xp(amount: int) -> void:
	if bus_level >= MAX_BUS_LEVEL or amount <= 0:
		return
	bus_xp += amount
	while bus_level < MAX_BUS_LEVEL:
		var need := xp_to_next_level(bus_level)
		if bus_xp < need:
			break
		bus_xp -= need
		bus_level += 1
	if bus_level >= MAX_BUS_LEVEL:
		bus_xp = 0
	EventBus.gold_changed.emit(gold)


## 현재 레벨 → 다음 레벨까지 필요한 XP. 최대 레벨이면 0.
## v2=true면 XP_THRESHOLDS_V2 표를 쓴다. 기본값은 XP_CURVE_V2 플래그.
func xp_to_next_level(level: int, v2: bool = XP_CURVE_V2) -> int:
	if level < 2 or level >= MAX_BUS_LEVEL:
		return 0
	var t: Array = XP_THRESHOLDS_V2 if v2 else XP_THRESHOLDS
	return maxi(1, int(t[level]) - int(t[level - 1]))


func reroll_cost() -> int:
	return 0 if free_rerolls > 0 else REROLL_COST


func save_to_dict() -> Dictionary:
	return {
		"dante_hp": dante_hp,
		"dante_max_hp": dante_max_hp,
		"gold": gold,
		"win_streak": win_streak,
		"lose_streak": lose_streak,
		"bus_level": bus_level,
		"bus_xp": bus_xp,
		"floor_index": floor_index,
		"node_col": node_col,
		"node_row": node_row,
		"mirror_shards": mirror_shards,
		"round_no": round_no,
		"owned_gifts": owned_gifts.duplicate(),
		"event_flags": event_flags.duplicate(true),
		"map_data": map_data.duplicate(true),
		"board": board.duplicate(true),
		"bench": bench.duplicate(true),
		"shop": shop.duplicate(true),
		"free_rerolls": free_rerolls,
		"battle_modifiers": battle_modifiers.duplicate(true),
		"shop_locked": shop_locked,
		"rival_holdings": rival_holdings.duplicate(true),
		"augments": augments.duplicate(),
		"augment_mods": augment_mods.duplicate(true),
		"board_auto_fill": board_auto_fill,
		"run_seed": run_seed,
	}


func load_from_dict(d: Dictionary) -> void:
	dante_hp = int(d.get("dante_hp", 100))
	dante_max_hp = int(d.get("dante_max_hp", 100))
	gold = int(d.get("gold", 5))
	win_streak = int(d.get("win_streak", 0))
	lose_streak = int(d.get("lose_streak", 0))
	bus_level = int(d.get("bus_level", 3))
	bus_xp = int(d.get("bus_xp", 0))
	floor_index = int(d.get("floor_index", 1))
	node_col = int(d.get("node_col", -1))
	node_row = int(d.get("node_row", -1))
	mirror_shards = int(d.get("mirror_shards", 2))
	round_no = int(d.get("round_no", 0))
	free_rerolls = int(d.get("free_rerolls", 0))
	owned_gifts.clear()
	for g in d.get("owned_gifts", []):
		owned_gifts.append(String(g))
	event_flags = (d.get("event_flags", {}) as Dictionary).duplicate(true)
	map_data = (d.get("map_data", {}) as Dictionary).duplicate(true)
	battle_modifiers = (d.get("battle_modifiers", {}) as Dictionary).duplicate(true)
	shop_locked = bool(d.get("shop_locked", false))
	rival_holdings = (d.get("rival_holdings", {}) as Dictionary).duplicate(true)
	augments.clear()
	for a in d.get("augments", []):
		augments.append(String(a))
	augment_mods = (d.get("augment_mods", {}) as Dictionary).duplicate(true)
	board_auto_fill = bool(d.get("board_auto_fill", true))
	run_seed = int(d.get("run_seed", 0))
	board = _load_slots(d.get("board", []), BOARD_SIZE)
	bench = _load_slots(d.get("bench", []), BENCH_SIZE)
	shop = _load_slots(d.get("shop", []), SHOP_SIZE)
	_emit_all()


# ---------------------------------------------------------------- 상점 잠금 · 자동 배치 · 기프트 획득 · 증강 (TA-2)

## 상점 잠금 토글. 반환 = 새 상태.
func toggle_shop_lock() -> bool:
	shop_locked = not shop_locked
	EventBus.shop_changed.emit()
	return shop_locked


## 라운드 시작 시 호출. 잠겨 있었으면 true를 반환하고 잠금을 푼다(상점 1회 보존 후 해제).
func consume_shop_lock() -> bool:
	if not shop_locked:
		return false
	shop_locked = false
	return true


## 전투 개시 자동 배치. 벤치 유닛을 (코스트 내림, 별 내림, 벤치 인덱스 오름) 순으로 배치 한도까지 보드에 올린다.
## 반환 = 배치 수. board_auto_fill이 false면 0.
func auto_fill_board() -> int:
	if not board_auto_fill:
		return 0
	var room := get_max_units_on_board() - count_board_units()
	if room <= 0:
		return 0
	var cands: Array = []
	for i in range(BENCH_SIZE):
		var inst = bench[i]
		if inst == null:
			continue
		cands.append({"idx": i, "cost": _unit_cost(String(inst["unit_id"])), "star": int(inst["star"])})
	cands.sort_custom(_bench_order_less)
	var placed := 0
	for c in cands:
		if placed >= room:
			break
		var bidx := int(c["idx"])
		var cell := _auto_fill_cell(_unit_range(String(bench[bidx]["unit_id"])))
		if cell < 0:
			break
		board[cell] = bench[bidx]
		bench[bidx] = null
		placed += 1
	if placed > 0:
		EventBus.board_changed.emit()
		EventBus.bench_changed.emit()
		EventBus.synergy_changed.emit()
	return placed


func _bench_order_less(a: Dictionary, b: Dictionary) -> bool:
	if int(a["cost"]) != int(b["cost"]):
		return int(a["cost"]) > int(b["cost"])
	if int(a["star"]) != int(b["star"]):
		return int(a["star"]) > int(b["star"])
	return int(a["idx"]) < int(b["idx"])


## 사거리별 선호 열 → 행 순서(1,2,0,3)로 첫 빈 칸. 없으면 아무 빈 칸. 없으면 -1.
func _auto_fill_cell(attack_range: int) -> int:
	var cols: Array = [3, 2]
	if attack_range >= 3:
		cols = [0, 1]
	elif attack_range == 2:
		cols = [2, 1]
	for col in cols:
		for row in [1, 2, 0, 3]:
			var idx: int = row * 4 + int(col)
			if board[idx] == null:
				return idx
	for idx in range(BOARD_SIZE):
		if board[idx] == null:
			return idx
	return -1


## 기프트 획득. 같은 base이고 강화 가능(plus < 2)한 사본 중 장착본 우선, 그다음 plus가 높은 것을 +1.
## 대상이 없으면 gift_id를 보관함에 추가. 반환 = 획득 결과 id.
func gain_gift(gift_id: String) -> String:
	var base := gift_base_id(gift_id)
	var best: Dictionary = {}
	var best_rank := 1000000
	for ref in enhance_candidates():
		var gid := String(ref["gift_id"])
		if gift_base_id(gid) != base:
			continue
		var lvl := gift_plus_level(gid)
		if lvl >= MAX_GIFT_PLUS:
			continue
		var rank := (0 if String(ref["where"]) == "unit" else 10) - lvl
		if best.is_empty() or rank < best_rank:
			best = ref
			best_rank = rank
	if best.is_empty():
		owned_gifts.append(gift_id)
		EventBus.gifts_changed.emit()
		return gift_id
	var result := _enhanced_id(String(best["gift_id"]))
	enhance_gift_ref(best)
	return result


## ---- 증강 훅 (AugmentLogic이 augment_mods를 채운다)

## 증강 누적 수치. 없으면 default_v.
func augment_value(key: String, default_v: float = 0.0) -> float:
	if not augment_mods.has(key):
		return default_v
	return float(augment_mods[key])


## 보드 위 키워드 시너지 보정 {synergy_id: int}: augment_mods.synergy_bonus + crown(보드 최다 키워드 +2).
## crown: 카운트 > 0인 키워드 중 최다, 동률은 Enums.Keyword 값이 작은 쪽. 키워드 시너지(kind 1)만 대상.
func effective_synergy_bonus() -> Dictionary:
	var out: Dictionary = {}
	var raw: Variant = augment_mods.get("synergy_bonus", {})
	if raw is Dictionary:
		for k in (raw as Dictionary).keys():
			out[String(k)] = int(raw[k])
	if int(augment_value("crown", 0.0)) > 0:
		var datas := _board_datas()
		var best_id := ""
		var best_count := 0
		var best_kw := 0
		for syn in DataRegistry.all_synergies():
			if syn.kind != 1:
				continue
			var c := _synergy_count(syn, datas)
			if c <= 0:
				continue
			if c > best_count or (c == best_count and syn.keyword < best_kw):
				best_id = syn.synergy_id
				best_count = c
				best_kw = syn.keyword
		if best_id != "":
			out[best_id] = int(out.get(best_id, 0)) + 2
	return out


## 전투 시작 payload: battle_modifiers 사본에 증강 값을 합친다. battle_modifiers 원본은 바꾸지 않는다.
## synergy_bonus는 팀 0 전용으로 {0: effective_synergy_bonus()}를 항상 넣는다.
func battle_payload_modifiers() -> Dictionary:
	var out: Dictionary = battle_modifiers.duplicate(true)
	for key in AUG_ADDITIVE_BATTLE_KEYS:
		if augment_mods.has(key):
			out[key] = out.get(key, 0) + augment_mods[key]
	for key in AUG_OR_BATTLE_KEYS:
		if augment_mods.has(key):
			out[key] = bool(out.get(key, false)) or bool(augment_mods[key])
	out["synergy_bonus"] = {0: effective_synergy_bonus()}
	return out


# ---------------------------------------------------------------- 내부 구현

func _reset_slots() -> void:
	board = []
	bench = []
	shop = []
	for i in range(BOARD_SIZE):
		board.append(null)
	for i in range(BENCH_SIZE):
		bench.append(null)
	for i in range(SHOP_SIZE):
		shop.append(null)


func _emit_all() -> void:
	EventBus.gold_changed.emit(gold)
	EventBus.hp_changed.emit(dante_hp)
	EventBus.board_changed.emit()
	EventBus.bench_changed.emit()
	EventBus.shop_changed.emit()
	EventBus.synergy_changed.emit()


func _load_slots(src: Array, size: int) -> Array:
	var out: Array = []
	for i in range(size):
		out.append(null)
	for i in range(mini(size, src.size())):
		var v = src[i]
		if v is Dictionary:
			out[i] = (v as Dictionary).duplicate(true)
		else:
			out[i] = v
	return out


func _make_instance(unit_id: String, star: int) -> Dictionary:
	var gifts: Array[String] = []
	return {"unit_id": unit_id, "star": clampi(star, 1, MAX_STAR), "gifts": gifts}


func _zone_array(zone: String) -> Array:
	if zone == ZONE_BOARD:
		return board
	if zone == ZONE_BENCH:
		return bench
	return []


## 합성 가능한 3개 묶음을 [Vector2i(zone, idx), ...] 형태로 반환. zone 0=보드, 1=벤치. 없으면 [].
func _find_merge_triple() -> Array:
	var groups: Dictionary = {}
	for i in range(board.size()):
		var inst = board[i]
		if inst != null:
			_group_add(groups, inst, Vector2i(0, i))
	for i in range(bench.size()):
		var inst = bench[i]
		if inst != null:
			_group_add(groups, inst, Vector2i(1, i))
	for key in groups.keys():
		var refs: Array = groups[key]
		if refs.size() >= 3:
			return refs.slice(0, 3)
	return []


func _group_add(groups: Dictionary, inst: Dictionary, ref: Vector2i) -> void:
	var star := int(inst["star"])
	if star >= MAX_STAR:
		return
	var key := "%s|%d" % [String(inst["unit_id"]), star]
	if not groups.has(key):
		groups[key] = []
	(groups[key] as Array).append(ref)


## 3개 합성. 대상 칸(refs[0])이 기프트를 우선 유지하고, 나머지 기프트는 최대 3개까지 채우며 넘치면 보관함으로 돌린다.
func _apply_merge(refs: Array) -> void:
	var target: Vector2i = refs[0]
	var tgt: Dictionary = _slot_value(target)
	var pool: Array[String] = []
	for ref in refs:
		var src: Dictionary = _slot_value(ref)
		for g in src["gifts"]:
			pool.append(String(g))
		if ref != target:
			_set_slot(ref, null)
	var kept: Array[String] = []
	for g in pool:
		if kept.size() < MAX_GIFTS_PER_UNIT:
			kept.append(g)
		else:
			owned_gifts.append(g)
	tgt["star"] = int(tgt["star"]) + 1
	tgt["gifts"] = kept
	_set_slot(target, tgt)
	EventBus.gifts_changed.emit()
	EventBus.board_changed.emit()
	EventBus.bench_changed.emit()
	EventBus.synergy_changed.emit()


func _slot_value(ref: Vector2i) -> Variant:
	var arr: Array = board if ref.x == 0 else bench
	return arr[ref.y]


func _set_slot(ref: Vector2i, value: Variant) -> void:
	var arr: Array = board if ref.x == 0 else bench
	arr[ref.y] = value


## 판매 환급 = cost × SELL_MULT[star-1] − (star≥2이고 cost≥2이면 1). 계약서 §3: cost 1은 −1 없음.
func _sell_refund(inst: Dictionary) -> int:
	var cost := _unit_cost(String(inst["unit_id"]))
	var star := clampi(int(inst["star"]), 1, MAX_STAR)
	var penalty := 1 if (star >= 2 and cost >= 2) else 0
	return maxi(0, cost * int(SELL_MULT[star - 1]) - penalty)


func _unit_cost(unit_id: String) -> int:
	var d := DataRegistry.get_unit(unit_id)
	return d.cost if d != null else 1


func _unit_range(unit_id: String) -> int:
	var d := DataRegistry.get_unit(unit_id)
	return d.attack_range if d != null else 1


func _board_datas() -> Array[UnitData]:
	var seen: Dictionary = {}
	var datas: Array[UnitData] = []
	for inst in board:
		if inst == null:
			continue
		var uid := String(inst["unit_id"])
		if seen.has(uid):
			continue
		seen[uid] = true
		var d := DataRegistry.get_unit(uid)
		if d != null:
			datas.append(d)
	return datas


## 시너지 한 개의 보드 카운트. 히든(kind 3)은 고유 sinner_id 수, 그 외는 유닛 매칭 수.
func _synergy_count(syn: SynergyData, datas: Array[UnitData]) -> int:
	if syn.kind == SYNERGY_KIND_HIDDEN:
		var sinners: Dictionary = {}
		for d in datas:
			if d.sinner_id >= 0:
				sinners[d.sinner_id] = true
		return sinners.size()
	var count := 0
	for d in datas:
		if _unit_matches_synergy(d, syn):
			count += 1
	return count


func _unit_matches_synergy(d: UnitData, syn: SynergyData) -> bool:
	match syn.kind:
		0:
			return d.is_lcb()
		1:
			return d.keyword_tags.has(syn.keyword)
		2:
			return d.theme_tag == syn.theme
	return false


func _streak_bonus() -> int:
	var s := maxi(win_streak, lose_streak)
	if s >= 6:
		return 3
	if s >= 4:
		return 2
	if s >= 2:
		return 1
	return 0


## LCB 단계별 라운드 종료 엔케팔린 보너스: T1 +1, T2 +2, T3 +4.
func _synergy_income_bonus(syn: Dictionary) -> int:
	var tier := _lcb_tier(syn)
	if tier >= 6:
		return 4
	if tier >= 4:
		return 2
	if tier >= 2:
		return 1
	return 0


## LCB 단계별 추가 무료 리롤(기본 +1과 별도).
func _lcb_reroll_bonus(syn: Dictionary) -> int:
	var tier := _lcb_tier(syn)
	var idx := 0
	if tier >= 6:
		idx = 3
	elif tier >= 4:
		idx = 2
	elif tier >= 2:
		idx = 1
	return int(LCB_REROLL_BY_TIER[idx])


func _lcb_tier(syn: Dictionary) -> int:
	var lcb: Dictionary = syn.get("LCB", {})
	return int(lcb.get("tier", 0))
