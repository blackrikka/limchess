class_name BoardGrid
extends RefCounted
## 8x4 전장 격자. AStarGrid2D 기반 경로 탐색.
## 적군 점유 타일만 장애물이며, 같은 팀 점유 타일은 통과(고스팅)할 수 있다.
## 최종 목적지가 점유되어 있으면 그 직전까지의 경로를 반환한다.

const COLS := 8
const ROWS := 4
const CELL_W := 120.0
const CELL_H := 110.0

var origin: Vector2 = Vector2.ZERO
var _astar: AStarGrid2D = null
## Vector2i -> Array(Unit). 한 칸에 여러 유닛이 겹칠 수 있다(아군 통과 중).
var _occ: Dictionary = {}


func setup(origin_px: Vector2 = Vector2.ZERO) -> void:
	origin = origin_px
	_astar = AStarGrid2D.new()
	_astar.region = Rect2i(0, 0, COLS, ROWS)
	_astar.cell_size = Vector2.ONE
	_astar.diagonal_mode = AStarGrid2D.DIAGONAL_MODE_AT_LEAST_ONE_WALKABLE
	_astar.default_compute_heuristic = AStarGrid2D.HEURISTIC_OCTILE
	_astar.default_estimate_heuristic = AStarGrid2D.HEURISTIC_OCTILE
	_astar.update()
	_occ.clear()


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


## 살아있는 유닛 목록(칸에 겹친 아군 포함).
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


## from -> to 경로(출발점 제외). 적군 점유 칸은 장애물, 아군 점유 칸은 통과 가능.
## 목적지가 누군가에게 점유되어 있으면 목적지 직전 칸까지만 반환한다.
func find_path(from: Vector2i, to: Vector2i, mover_team: int, mover: Object = null) -> PackedVector2Array:
	var out := PackedVector2Array()
	if _astar == null or not in_bounds(from) or not in_bounds(to) or from == to:
		return out
	var solids: Array[Vector2i] = []
	for key in _occ.keys():
		var c: Vector2i = key
		for u in _occ[key]:
			if is_instance_valid(u) and u.alive and u != mover and u.team != mover_team:
				solids.append(c)
				_astar.set_point_solid(c, true)
				break
	_astar.set_point_solid(to, false)
	var pts: PackedVector2Array = _astar.get_point_path(from, to)
	for c in solids:
		_astar.set_point_solid(c, false)
	if pts.size() < 2:
		return out
	var end_idx := pts.size() - 1
	if is_occupied_by_other(to, mover):
		end_idx -= 1
	for i in range(1, end_idx + 1):
		out.append(pts[i])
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
