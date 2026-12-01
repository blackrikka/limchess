class_name ShopLogic
extends RefCounted
## 상점 로직 (static). 상태는 GameState.shop / gold / free_rerolls 에 둔다.
## 2단계 추첨 (TFT_APPLICATION §2.2): ① 레벨표로 코스트 → ② 풀 잔여 수량 가중으로 기물.

const SHOP_SLOTS: int = 5

## 레벨별 코스트 가중치 (순서 = cost 1..5). 빈 코스트(후보 0)는 굴림에서 제외 후 재정규화.
const ODDS_TABLE: Dictionary = {
	3: [75, 25, 0, 0, 0],
	4: [60, 35, 5, 0, 0],
	5: [45, 38, 15, 2, 0],
	6: [30, 40, 25, 5, 0],
	7: [19, 35, 35, 10, 1],
	8: [15, 25, 32, 25, 3],
	9: [10, 18, 30, 34, 8],
}


## 상점 굴림 (풀 점유 제외 후 5슬롯). 결과를 GameState.shop 에도 기록하고 반환한다.
## 각 슬롯은 같은 굴림의 다음 슬롯에 대해 차감된 수량으로 뽑는다(순차 점유).
static func roll_shop(level: int, rng: RandomNumberGenerator = null) -> Array:
	var lv: int = clampi(level, 3, 9)
	var counts: Dictionary = UnitPool.remaining_all(false)
	var result: Array = []
	for _i in range(SHOP_SLOTS):
		result.append(roll_slot(lv, counts, rng))
	GameState.shop = result
	EventBus.shop_changed.emit()
	return result


## 상점 라운드 시작: 잠금 상태였으면 기존 상점을 1회 보존하고 잠금 해제, 아니면 새로 굴린다.
static func start_round_shop(level: int, rng: RandomNumberGenerator = null) -> Array:
	if GameState.has_method("consume_shop_lock") \
			and bool(GameState.call("consume_shop_lock")) \
			and not GameState.shop.is_empty():
		return GameState.shop.duplicate()
	return roll_shop(level, rng)


## 슬롯 1개 추첨. counts(id -> 남은 수량)는 뽑힌 id만큼 줄어든다(호출자 소유 Dictionary).
## 후보가 없으면 null. 코스트 후보 = row[c] > 0 이고 그 코스트에 수량 > 0 인 유닛이 있는 코스트.
static func roll_slot(level: int, counts: Dictionary, rng: RandomNumberGenerator = null) -> Variant:
	var row: Array = ODDS_TABLE[clampi(level, 3, 9)]
	var by_cost: Dictionary = _ids_by_cost(counts)
	var cands: Array = []
	var wsum: int = 0
	for c in range(1, 6):
		var w: int = int(row[c - 1])
		if w > 0 and by_cost.has(c):
			cands.append(c)
			wsum += w
	if cands.is_empty():
		return null
	# 1단계: 코스트 (후보끼리 재정규화)
	var r: int = _rand_int(rng, wsum)
	var chosen: int = int(cands[cands.size() - 1])
	for c in cands:
		var w: int = int(row[int(c) - 1])
		if r < w:
			chosen = int(c)
			break
		r -= w
	# 2단계: 기물 (수량 가중)
	var ids: Array = by_cost[chosen]
	var total: int = 0
	for id in ids:
		total += int(counts[id])
	var r2: int = _rand_int(rng, total)
	var pick: String = String(ids[ids.size() - 1])
	for id in ids:
		var n: int = int(counts[id])
		if r2 < n:
			pick = String(id)
			break
		r2 -= n
	counts[pick] = int(counts[pick]) - 1
	return pick


## 레벨·수량에서 특정 기물 1장이 한 슬롯에 나올 확률 (검산·테스트용, 차감하지 않는다).
## P = row[c] / Σ_후보 row[c'] × counts[id] / Σ_{i∈c} counts[i]
static func prob_of(id: String, level: int, counts: Dictionary) -> float:
	var n: int = int(counts.get(id, 0))
	if n <= 0:
		return 0.0
	var d: UnitData = DataRegistry.get_unit(id)
	if d == null or d.cost < 1 or d.cost > 5:
		return 0.0
	var row: Array = ODDS_TABLE[clampi(level, 3, 9)]
	var by_cost: Dictionary = _ids_by_cost(counts)
	if not by_cost.has(d.cost) or int(row[d.cost - 1]) <= 0:
		return 0.0
	var wsum: int = 0
	var total: int = 0
	for c in range(1, 6):
		var w: int = int(row[c - 1])
		if w > 0 and by_cost.has(c):
			wsum += w
	for i in by_cost[d.cost]:
		total += int(counts[i])
	return float(row[d.cost - 1]) / float(wsum) * float(n) / float(total)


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


## 코스트 → 수량>0 인 id 목록. 풀 대상이 아닌 id는 무시.
static func _ids_by_cost(counts: Dictionary) -> Dictionary:
	var out: Dictionary = {}
	for id in counts.keys():
		var n: int = int(counts[id])
		if n <= 0:
			continue
		var d: UnitData = DataRegistry.get_unit(String(id))
		if not UnitPool.is_pool_unit(d):
			continue
		if not out.has(d.cost):
			out[d.cost] = []
		out[d.cost].append(String(id))
	return out


static func _rand_int(rng: RandomNumberGenerator, n: int) -> int:
	if n <= 1:
		return 0
	if rng != null:
		return rng.randi_range(0, n - 1)
	return randi_range(0, n - 1)
