class_name MoveState
extends State
## 목표 적을 향해 AStar 경로를 따라 이동. 사거리 안에 들어오면 decide()가 다른 상태를 고른다.

var _path: PackedVector2Array = PackedVector2Array()
var _idx := 0
var _repath := 0.0
var _goal := Vector2i(-1, -1)


func _init(u: Unit, sm: StateMachine) -> void:
	super(u, sm)


func enter() -> void:
	_path = PackedVector2Array()
	_idx = 0
	_repath = 0.0


func update(delta: float) -> void:
	var nxt: StringName = unit.decide()
	if nxt != &"move":
		machine.change(nxt)
		return
	var tgt: Unit = unit.target
	var grid: BoardGrid = unit.board.grid
	_repath -= delta
	if _idx >= _path.size() or _repath <= 0.0 or _goal != tgt.cell:
		_goal = tgt.cell
		_repath = 0.4
		_path = grid.find_path(unit.cell, tgt.cell, unit.team, unit)
		_idx = 0
		if _path.is_empty():
			_repath = 0.25
			return
	var p: Vector2 = _path[_idx]
	var next_cell := Vector2i(int(p.x), int(p.y))
	if grid.has_enemy_at(next_cell, unit.team):
		# 적이 다음 칸으로 들어왔다. 즉시 재탐색.
		_repath = 0.0
		return
	var wp: Vector2 = grid.cell_to_world(next_cell)
	var step: float = unit.move_speed * BoardGrid.CELL_W * delta
	unit.position = unit.position.move_toward(wp, step)
	if unit.position.distance_to(wp) < 0.5:
		unit.position = wp
		unit.step_to(next_cell)
		_idx += 1
