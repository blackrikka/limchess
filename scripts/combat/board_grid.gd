class_name BoardGrid
extends RefCounted
## 8x4 전장 격자.
## 불변식: 살아있는 유닛은 자기 논리 칸(unit.cell)을 혼자 점유한다(정지한 칸은 항상 비어 있어야 한다).
## - 적군 점유 칸은 장애물. 아군 점유 칸은 "통과"만 가능하다(시각적으로 겹쳐 지나갈 수 있음).
## - 정지(목적지)는 비어 있고 다른 이동자가 예약하지 않은 칸에서만 한다.
## - 목적지 예약(reserve)으로 같은 칸을 두 유닛이 동시에 노리는 일을 막는다(유닛 순서대로 결정적).

const COLS := 8
const ROWS := 4
const CELL_W := 120.0
const CELL_H := 110.0
const NEIGHBORS: Array[Vector2i] = [
	Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1),
	Vector2i(1, 1), Vector2i(1, -1), Vector2i(-1, 1), Vector2i(-1, -1),
]

var origin: Vector2 = Vector2.ZERO
## Vector2i -> Array(Unit). 논리 점유. 정상 상태에서는 칸당 1명.
var _occ: Dictionary = {}
## Vector2i(목적지) -> Unit(예약자).
var _resv: Dictionary = {}


func setup(origin_px: Vector2 = Vector2.ZERO) -> void:
	origin = origin_px
	_occ.clear()
	_resv.clear()


func in_bounds(c: Vector2i) -> bool:
	return c.x >= 0 and c.x < COLS and c.y >= 0 and c.y < ROWS


## 팀 진영 구역: 아군 x 0..3, 적군 x 4..7.
static func team_zone_ok(c: Vector2i, team: int) -> bool:
	if team == 0:
		return c.x < COLS / 2
	return c.x >= COLS / 2


static func chebyshev(a: Vector2i, b: Vector2i) -> int:
	return maxi(absi(a.x - b.x), absi(a.y - b.y))


func occupy(c: Vector2i, unit: Object) -> void:
	if not _occ.has(c):
		_occ[c] = []
	var arr: Array = _occ[c]
	if not arr.has(unit):
		arr.append(unit)


func vacate(c: Vector2i, unit: Object = null) -> void:
	if not _occ.has(c):
		return
	if unit == null:
		_occ.erase(c)
		return
	var arr: Array = _occ[c]
	arr.erase(unit)
	if arr.is_empty():
		_occ.erase(c)


## 살아있는 유닛 목록(논리 점유).
func units_at(c: Vector2i) -> Array:
	var out: Array = []
	if _occ.has(c):
		for u in _occ[c]:
			if is_instance_valid(u) and u.alive:
				out.append(u)
	return out


func unit_at(c: Vector2i) -> Object:
	var arr: Array = units_at(c)
	if arr.is_empty():
		return null
	return arr[0]


func is_occupied_by_other(c: Vector2i, mover: Object) -> bool:
	for u in units_at(c):
		if u != mover:
			return true
	return false


func has_enemy_at(c: Vector2i, team: int) -> bool:
	for u in units_at(c):
		if u.team != team:
			return true
	return false


## 통과 가능: 격자 안이고 적군이 없는 칸(아군/자기 칸은 통과 가능).
func passable_for(c: Vector2i, team: int) -> bool:
	return in_bounds(c) and not has_enemy_at(c, team)


## 정지 가능: 격자 안이고, mover 이외의 살아있는 유닛이 없고, 다른 유닛이 예약하지 않은 칸.
func can_stop(c: Vector2i, mover: Object) -> bool:
	if not in_bounds(c):
		return false
	if is_occupied_by_other(c, mover):
		return false
	var r: Variant = _resv.get(c, null)
	if r != null and r != mover and is_instance_valid(r) and r.alive:
		return false
	return true


func reserve(c: Vector2i, mover: Object) -> void:
	_resv[c] = mover


func release_reservation(mover: Object) -> void:
	var keys: Array = []
	for k in _resv.keys():
		if _resv[k] == mover:
			keys.append(k)
	for k in keys:
		_resv.erase(k)


## mover가 target_cell 기준 reach 이내(체비셰프)에서 정지할 수 있는 가장 가까운 칸까지의 경로.
## BFS 층 단위 탐색: 같은 층의 정지 가능 칸 중 목표에 가장 가까운 칸을 고른다(결정적).
## 반환: {"goal": Vector2i, "path": PackedVector2Array(출발점 제외)} 또는 빈 Dictionary(도달 가능한 칸 없음).
## 경로 중간 칸은 아군 통과 가능, 마지막 칸은 can_stop이어야 한다.
func plan_approach(mover: Object, target_cell: Vector2i, reach: int) -> Dictionary:
	if mover == null or not is_instance_valid(mover):
		return {}
	var start: Vector2i = mover.cell
	var team: int = mover.team
	var parent: Dictionary = {start: start}
	var frontier: Array[Vector2i] = [start]
	while not frontier.is_empty():
		var best := Vector2i(-1, -1)
		var best_e := INF
		for c in frontier:
			if chebyshev(c, target_cell) <= reach and can_stop(c, mover):
				var e := Vector2(c).distance_to(Vector2(target_cell))
				if e < best_e:
					best_e = e
					best = c
		if best.x >= 0:
			return {"goal": best, "path": _reconstruct(parent, start, best)}
		var nxt: Array[Vector2i] = []
		for c in frontier:
			for d in NEIGHBORS:
				var n: Vector2i = c + d
				if parent.has(n) or not passable_for(n, team):
					continue
				# 대각 이동: 두 직교 이웃 중 하나라도 통과 가능해야 한다.
				if d.x != 0 and d.y != 0:
					if not passable_for(Vector2i(c.x + d.x, c.y), team) and not passable_for(Vector2i(c.x, c.y + d.y), team):
						continue
				parent[n] = c
				nxt.append(n)
		frontier = nxt
	return {}


func _reconstruct(parent: Dictionary, start: Vector2i, goal: Vector2i) -> PackedVector2Array:
	var rev: Array[Vector2i] = []
	var c: Vector2i = goal
	while c != start:
		rev.append(c)
		c = parent[c]
	var out := PackedVector2Array()
	for i in range(rev.size() - 1, -1, -1):
		out.append(Vector2(rev[i]))
	return out


func cell_to_world(c: Vector2i) -> Vector2:
	return origin + Vector2(c.x * CELL_W + CELL_W * 0.5, c.y * CELL_H + CELL_H * 0.5)


func world_to_cell(p: Vector2) -> Vector2i:
	var local: Vector2 = p - origin
	return Vector2i(floori(local.x / CELL_W), floori(local.y / CELL_H))


## 체비셰프 거리 r 이내 칸(자기 칸 제외).
func cells_in_range(from: Vector2i, r: int) -> Array[Vector2i]:
	var out: Array[Vector2i] = []
	for x in range(from.x - r, from.x + r + 1):
		for y in range(from.y - r, from.y + r + 1):
			var c := Vector2i(x, y)
			if c != from and in_bounds(c):
				out.append(c)
	return out


## center에서 가장 가까운 빈 칸(팀 진영 내). 없으면 (-1,-1).
func find_free_adjacent(center: Vector2i, team: int) -> Vector2i:
	var best := Vector2i(-1, -1)
	var best_d := 99
	for x in range(COLS):
		for y in range(ROWS):
			var c := Vector2i(x, y)
			if not team_zone_ok(c, team) or not units_at(c).is_empty():
				continue
			var d := chebyshev(c, center)
			if d < best_d:
				best_d = d
				best = c
	return best


## 디버그: 두 살아있는 유닛이 같은 논리 칸을 점유한 칸 목록(정상이면 빈 배열).
func overlapping_cells() -> Array:
	var out: Array = []
	for k in _occ.keys():
		if units_at(k).size() > 1:
			out.append(k)
	return out
