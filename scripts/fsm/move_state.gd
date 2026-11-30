class_name MoveState
extends State
## 목표 적을 향해 이동. 사거리 안의 "비어 있고 예약되지 않은" 칸을 목적지로 잡고(BoardGrid.plan_approach),
## 경로 중간의 아군 칸은 시각적으로만 지나간다(정지 불가). 목적지에 도착하면 decide()가 공격 상태로 넘긴다.
## 목적지를 찾지 못하면 제자리에서 기다린다(겹치지 않음).

const REPLAN_INTERVAL := 0.4
const WAIT_INTERVAL := 0.25

var _path: PackedVector2Array = PackedVector2Array()
var _idx := 0
var _repath := 0.0
var _goal := Vector2i(-1, -1)


func _init(u: Unit, sm: StateMachine) -> void:
	super(u, sm)


func enter() -> void:
	unit.pose(&"move")
	_path = PackedVector2Array()
	_idx = 0
	_repath = 0.0
	_goal = Vector2i(-1, -1)


func exit() -> void:
	if unit.board != null and unit.board.grid != null:
		unit.board.grid.release_reservation(unit)
	unit.end_passing()


func update(delta: float) -> void:
	var nxt: StringName = unit.decide()
	if nxt != &"move":
		machine.change(nxt)
		return
	var tgt: Unit = unit.target
	var grid: BoardGrid = unit.board.grid
	var passing := unit.is_passing()
	_repath -= delta
	# 통과 중에는 경로를 바꾸지 않는다(시각 위치와 논리 칸이 어긋나 있으므로).
	if not passing and (_repath <= 0.0 or _goal != tgt.cell):
		_replan(tgt, grid)
	if _path.is_empty() or _idx >= _path.size():
		if passing:
			# 경로를 잃은 통과 중 유닛: 논리 칸으로 되돌아간다.
			_return_to_cell(grid, delta)
		return
	var p: Vector2 = _path[_idx]
	var next_cell := Vector2i(int(p.x), int(p.y))
	var last := _idx == _path.size() - 1
	if grid.has_enemy_at(next_cell, unit.team):
		# 적이 길을 막았다. 통과 중이면 논리 칸으로 물러난 뒤 재탐색한다.
		_repath = 0.0
		if passing:
			_return_to_cell(grid, delta)
		return
	if last and not grid.can_stop(next_cell, unit):
		# 목적지가 다른 유닛에게 점유/예약됐다. 재탐색.
		_repath = 0.0
		if passing:
			_return_to_cell(grid, delta)
		return
	var wp: Vector2 = grid.cell_to_world(next_cell)
	var step: float = unit.move_speed * BoardGrid.CELL_W * delta
	unit.position = unit.position.move_toward(wp, step)
	if unit.position.distance_to(wp) < 0.5:
		unit.position = wp
		if grid.can_stop(next_cell, unit):
			unit.step_to(next_cell)
		else:
			# 아군이 서 있는 칸: 시각적으로만 통과한다(논리 칸은 그대로).
			unit.visual_cell = next_cell
		_idx += 1


func _replan(tgt: Unit, grid: BoardGrid) -> void:
	grid.release_reservation(unit)
	_goal = tgt.cell
	_repath = REPLAN_INTERVAL
	var plan: Dictionary = grid.plan_approach(unit, tgt.cell, unit.attack_range)
	_path = PackedVector2Array()
	_idx = 0
	if plan.is_empty():
		_repath = WAIT_INTERVAL
		return
	_path = plan["path"]
	var goal: Vector2i = plan["goal"]
	grid.reserve(goal, unit)
	if _path.is_empty():
		# 이미 사거리 안의 빈 칸: decide()가 다음 프레임에 공격으로 넘긴다.
		_repath = WAIT_INTERVAL


## 통과 중 경로를 잃었을 때 논리 칸으로 되돌아간다(같은 칸이므로 정지해도 겹치지 않는다).
func _return_to_cell(grid: BoardGrid, delta: float) -> void:
	var wp: Vector2 = grid.cell_to_world(unit.cell)
	var step: float = unit.move_speed * BoardGrid.CELL_W * delta
	unit.position = unit.position.move_toward(wp, step)
	if unit.position.distance_to(wp) < 0.5:
		unit.position = wp
		unit.end_passing()
	_path = PackedVector2Array()
	_idx = 0
	_repath = 0.0
