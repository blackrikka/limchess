class_name EnemyBuilder
extends RefCounted
## 적 구성 생성 (static). 적 셀은 x 4..7, y 0..3.
## 일반 BATTLE: 로스터 + 사냥개/폭력배 + 일반 그레고르(1~2코) 혼합.
## ELITE: 첫 칸 1체는 엘리트 그레고르(3코, 별 1 — 기본 스탯이 이미 약 1.5배).
## BOSS: 호위 2체 중 하나는 50% 확률로 엘리트 그레고르.

const BOSS_ELITE_CHANCE := 0.5


## 반환: [{"unit_id":String, "star":int, "gifts":Array, "cell":Vector2i}, ...]
static func build(floor_no: int, node_col: int, node_type: int) -> Array:
	var col: int = clampi(node_col, 0, 7)
	var floor_v: int = maxi(floor_no, 1)
	var cells: Array[Vector2i] = []
	for y in range(4):
		for x in range(4, 8):
			cells.append(Vector2i(x, y))
	var pool: Array[String] = _pool(floor_v)
	var out: Array = []

	if node_type == Enums.NodeType.BOSS:
		# 보스 1체(중앙 전방) + 졸개 2체
		var boss_cell: Vector2i = Vector2i(6, 1)
		cells.erase(boss_cell)
		cells.shuffle()
		out.append(_entry(_boss_id(), 1, boss_cell))
		for i in range(2):
			var boss_uid: String = _pick_elite() if (i == 1 and randf() < BOSS_ELITE_CHANCE) else _pick_unit(pool, col, floor_v)
			out.append(_entry(boss_uid, _roll_star(col), cells[i]))
		return out

	var count: int = clampi(2 + col / 2 + (floor_v - 1) / 2, 2, 8)
	if node_type == Enums.NodeType.ELITE:
		count = mini(count + 1, 8)
	cells.shuffle()
	for i in range(count):
		var star: int = _roll_star(col)
		if node_type == Enums.NodeType.ELITE and i == 0:
			# 엘리트 그레고르: 별 1 고정(기본 스탯이 이미 높음).
			out.append(_entry(_pick_elite(), 1, cells[i]))
			continue
		out.append(_entry(_pick_unit(pool, col, floor_v), star, cells[i]))
	return out


static func _entry(unit_id: String, star: int, cell: Vector2i) -> Dictionary:
	return {"unit_id": unit_id, "star": star, "gifts": [], "cell": cell}


static func _pool(floor_v: int) -> Array[String]:
	# 레지스트리 캐시 배열을 변형하지 않도록 복사한다
	var src: Array[String] = DataRegistry.enemy_pool(floor_v, Enums.NodeType.BATTLE)
	var p: Array[String] = []
	p.append_array(src)
	if p.is_empty():
		p.append("monster_hound")
	return p


## 엘리트 그레고르(monster_, 3코) 한 체를 고른다.
static func _pick_elite() -> String:
	var elites: Array[String] = DataRegistry.elite_gregor_ids()
	if elites.is_empty():
		return "monster_hound"
	return elites.pick_random()


static func _boss_id() -> String:
	var bosses: Array[String] = DataRegistry.boss_unit_ids()
	if bosses.is_empty():
		return "boss_nchromer"
	return bosses[0]


static func _cost_of(id: String) -> int:
	var d: UnitData = DataRegistry.get_unit(id)
	if d == null:
		return 1
	return d.cost


## 깊은 열일수록 높은 코스트 후보를 허용한다.
static func _pick_unit(pool: Array[String], col: int, floor_v: int) -> String:
	var cap: int = clampi(1 + col / 3 + (floor_v - 1) / 2, 1, 4)
	var cands: Array[String] = []
	for id in pool:
		if _cost_of(id) <= cap:
			cands.append(id)
	if cands.is_empty():
		cands = pool
	return cands.pick_random()


## 열이 깊어질수록 별 2·3 확률 증가.
static func _roll_star(col: int) -> int:
	var p3: float = 0.15 if col >= 6 else 0.0
	var p2: float = 0.35 if col >= 6 else (0.25 if col >= 3 else 0.0)
	var r: float = randf()
	if r < p3:
		return 3
	if r < p3 + p2:
		return 2
	return 1
