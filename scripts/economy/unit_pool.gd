class_name UnitPool
extends RefCounted
## 공유 기물 풀 (static). 저장 상태가 아니라 매번 재계산하는 값이다 (TFT_APPLICATION §2.1).
## remaining(id) = max(0, BAG - 플레이어 사본 - 라이벌 점유 - 상점 점유 - (사건 제외 ? BAG : 0))
## 판매·합성·탈락 시 반환은 재계산식에 의해 자동으로 일어난다.

## 코스트별 챔피언 1종당 수량 (1★ 기준 장 수). 5코는 현재 로스터에 유닛이 없다.
const BAG_SIZE: Dictionary = {1: 22, 2: 18, 3: 14, 4: 10, 5: 8}

## 라이벌 점유 (임시 모델, §2.1.2). 선호 키워드 라이벌 / 전체 라이벌 점유 계수.
const RIVAL_PREF: Dictionary = {1: 0.25, 2: 0.30, 3: 0.30, 4: 0.30, 5: 0.25}
const RIVAL_OFF: Dictionary = {1: 0.10, 2: 0.10, 3: 0.10, 4: 0.10, 5: 0.05}
## 라이벌이 한 유닛에 점유할 수 있는 상한 비율 (플레이어가 최소 몇 장은 보도록).
const RIVAL_CAP_RATIO: float = 0.6
## 라이벌 수 = 키워드 수(Enums.Keyword 7종). 키워드 하나당 라이벌 한 명.
const RIVAL_COUNT: int = 7
## 라운드 20에서 라이벌 점유가 완전히 찬다.
const RIVAL_FULL_ROUND: float = 20.0


## 1★=1, 2★=3, 3★=9 (star 1..3 기준, 그 이상은 계속 3배).
static func copies_of_star(star: int) -> int:
	return int(pow(3.0, float(maxi(star, 1) - 1)))


## 풀 대상: 플레이어 로스터 중 몬스터/보스/적 전용(sinner_id < 0)이 아니고 BAG에 코스트가 있는 유닛.
static func is_pool_unit(d: UnitData) -> bool:
	if d == null:
		return false
	var id: String = d.unit_id
	if id.begins_with("monster_") or id.begins_with("boss_"):
		return false
	if d.sinner_id < 0:
		return false
	return BAG_SIZE.has(d.cost)


## 풀 대상 유닛 id 목록 (로스터 순서, 결정적).
static func pool_ids() -> Array[String]:
	var out: Array[String] = []
	for u in DataRegistry.all_units():
		if is_pool_unit(u):
			out.append(u.unit_id)
	return out


## 유닛 id 하나의 BAG 수량 (풀 대상이 아니면 0).
static func bag_of(id: String) -> int:
	var d: UnitData = DataRegistry.get_unit(id)
	if not is_pool_unit(d):
		return 0
	return int(BAG_SIZE[d.cost])


## 플레이어 보드+벤치의 id별 사본 수 (별 가중: 1★=1, 2★=3, 3★=9).
static func player_copies() -> Dictionary:
	var out: Dictionary = {}
	for arr in [GameState.board, GameState.bench]:
		for inst in arr:
			if not (inst is Dictionary):
				continue
			var uid: String = String(inst.get("unit_id", ""))
			if uid == "":
				continue
			var star: int = int(inst.get("star", 1))
			out[uid] = int(out.get(uid, 0)) + copies_of_star(star)
	return out


## 상점(GameState.shop)에 표시 중인 id별 개수.
static func shop_copies() -> Dictionary:
	var out: Dictionary = {}
	for raw in GameState.shop:
		if raw == null:
			continue
		var uid: String = str(raw)
		out[uid] = int(out.get(uid, 0)) + 1
	return out


## 모든 풀 대상 id의 남은 수량. include_shop=false면 상점 점유를 빼지 않는다(상점 재굴림용).
static func remaining_all(include_shop: bool = true) -> Dictionary:
	var player: Dictionary = player_copies()
	var rival: Dictionary = _rival_holdings()
	var shop_n: Dictionary = shop_copies() if include_shop else {}
	var excluded: Array = _excluded_ids()
	var out: Dictionary = {}
	for id in pool_ids():
		var bag: int = bag_of(id)
		var rem: int = bag \
			- int(player.get(id, 0)) \
			- _rival_for(id, rival, bag) \
			- int(shop_n.get(id, 0))
		if excluded.has(id):
			rem = 0
		out[id] = maxi(rem, 0)
	return out


## 단일 유닛의 남은 수량 (상점 점유 포함).
static func remaining(id: String) -> int:
	return int(remaining_all(true).get(id, 0))


## FR-B 이전 임시 라이벌 점유 모델 (§2.1.2).
## alive_by_kw: 키워드(Enums.Keyword int) -> bool(라이벌 생존). 없는 키는 생존으로 본다.
## hold(id) = floori(BAG × (PREF × alive_pref(id) + OFF × alive_frac) × p), p = clamp(round/20, 0, 1)
static func simulated_rival_holdings(round_idx: int, alive_by_kw: Dictionary = {}) -> Dictionary:
	var p: float = clampf(float(round_idx) / RIVAL_FULL_ROUND, 0.0, 1.0)
	var dead: int = 0
	for k in alive_by_kw.keys():
		if not bool(alive_by_kw[k]):
			dead += 1
	var alive_frac: float = float(RIVAL_COUNT - dead) / float(RIVAL_COUNT)
	var out: Dictionary = {}
	for id in pool_ids():
		var d: UnitData = DataRegistry.get_unit(id)
		var c: int = d.cost
		var alive_pref: float = 0.0
		if not d.keyword_tags.is_empty():
			alive_pref = 1.0 if bool(alive_by_kw.get(d.keyword_tags[0], true)) else 0.0
		var raw: float = float(BAG_SIZE[c]) * (RIVAL_PREF[c] * alive_pref + RIVAL_OFF[c] * alive_frac) * p
		var held: int = floori(raw + 1e-9)
		out[id] = mini(held, floori(RIVAL_CAP_RATIO * float(BAG_SIZE[c])))
	return out


## GameState.rival_holdings 필드가 있을 때만 갱신한다 (덕 타이핑, TA-2 병합 순서 무관).
static func refresh_rival_holdings(round_idx: int) -> void:
	if GameState.get("rival_holdings") == null:
		return
	GameState.set("rival_holdings", simulated_rival_holdings(round_idx))


static func _rival_holdings() -> Dictionary:
	var h = GameState.get("rival_holdings")
	if h is Dictionary:
		return h
	return {}


static func _rival_for(id: String, holdings: Dictionary, bag: int) -> int:
	var cap: int = floori(RIVAL_CAP_RATIO * float(bag))
	return mini(int(holdings.get(id, 0)), cap)


static func _excluded_ids() -> Array:
	var ex = GameState.event_flags.get("excluded_units", [])
	if ex is Array:
		return ex
	return []
