class_name ShopLogic
extends RefCounted
## 상점 로직 (static). 상태는 GameState.shop / gold / free_rerolls 에 둔다.

const SHOP_SLOTS: int = 5

## 레벨별 코스트 가중치 (순서 = cost 1..4). 가중치 합이 100이 아닐 수 있다.
const ODDS_TABLE: Dictionary = {
	3: [75, 25, 0, 0],
	4: [60, 35, 5, 0],
	5: [45, 40, 15, 0],
	6: [30, 40, 25, 5],
	7: [20, 35, 35, 10],
	8: [15, 25, 35, 25],
	9: [10, 20, 35, 35],
}


## 상점 굴림. 결과를 GameState.shop 에도 기록하고 반환한다.
static func roll_shop(level: int) -> Array:
	var lv: int = clampi(level, 3, 9)
	var odds: Array = ODDS_TABLE[lv]
	var result: Array = []
	for _i in range(SHOP_SLOTS):
		result.append(_roll_one(odds))
	GameState.shop = result
	EventBus.shop_changed.emit()
	return result


## 구매: 골드 확인 후 벤치에 추가(자동 합성 포함), 성공 시 골드 차감 + 슬롯 비움.
static func buy(slot: int) -> bool:
	if slot < 0 or slot >= GameState.shop.size():
		return false
	var raw: Variant = GameState.shop[slot]
	if raw == null:
		return false
	var uid: String = str(raw)
	var price: int = unit_price(uid)
	if GameState.gold < price:
		return false
	# 벤치 추가가 실패하면 골드를 쓰지 않는다 (합성으로 자리가 나는 경우도 허용)
	if not GameState.add_unit_to_bench(uid, 1):
		return false
	GameState.spend_gold(price)
	GameState.shop[slot] = null
	EventBus.shop_changed.emit()
	EventBus.bench_changed.emit()
	EventBus.synergy_changed.emit()
	return true


## 리롤: 무료 리롤이 있으면 소모, 없으면 reroll_cost() 만큼 엔케팔린 지불.
static func reroll() -> bool:
	var was_free: bool = GameState.free_rerolls > 0
	if was_free:
		GameState.free_rerolls -= 1
	elif not GameState.spend_gold(GameState.reroll_cost()):
		return false
	roll_shop(GameState.bus_level)
	return true


static func unit_price(id: String) -> int:
	var d: UnitData = DataRegistry.get_unit(id)
	if d == null:
		return 99
	return d.cost


static func _excluded_ids() -> Array:
	var ex = GameState.event_flags.get("excluded_units", [])
	if ex is Array:
		return ex
	return []


## 코스트별 상점 후보 (몬스터/보스 제외, 사건으로 제외된 유닛 제외).
static func _pool_for_cost(cost: int) -> Array[String]:
	var excluded: Array = _excluded_ids()
	var out: Array[String] = []
	for u in DataRegistry.units_of_cost(cost):
		var d: UnitData = u
		if d == null:
			continue
		var id: String = d.unit_id
		if id.begins_with("monster_") or id.begins_with("boss_"):
			continue
		if excluded.has(id):
			continue
		out.append(id)
	return out


static func _roll_one(odds: Array) -> Variant:
	var total: int = 0
	for w in odds:
		total += int(w)
	if total <= 0:
		return null
	var r: int = randi_range(0, total - 1)
	var cost: int = 1
	for i in range(odds.size()):
		var w: int = int(odds[i])
		if r < w:
			cost = i + 1
			break
		r -= w
	var pool: Array[String] = _pool_for_cost(cost)
	if pool.is_empty():
		# 해당 코스트 후보가 없으면 다른 코스트에서 채운다
		for c in range(1, 5):
			pool = _pool_for_cost(c)
			if not pool.is_empty():
				break
	if pool.is_empty():
		return null
	return pool.pick_random()
