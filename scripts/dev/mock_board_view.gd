class_name MockBoardView
extends Node
## FR-D 테스트용 BoardView 목업 (FORMAT_REDESIGN §2.7 시그니처와 동일). FR-C의 실제 BoardView가 들어오면 교체한다.
## 좌표는 단순 2D 격자: 아군 칸(col 0..3, row 0..3) = ORIGIN + (col, row) * CELL, 벤치 9칸은 가로 한 줄.
## 최소 구현: 같은 시그니처 + 마지막 하이라이트 기록(테스트 단언용).

signal slot_pressed(slot: Dictionary, button: int)
signal slot_released(slot: Dictionary)

const ORIGIN := Vector2(420, 180)
const CELL := Vector2(78, 78)
const CELL_INNER := Vector2(72, 72)
const BENCH_ORIGIN := Vector2(330, 520)
const BENCH_STEP := 74.0
const BENCH_INNER := Vector2(70, 66)

var last_highlight: Array = []
var last_highlight_color: Color = Color(0, 0, 0, 0)
var highlight_calls: int = 0


func bind_sim(_sim: Node) -> void:
	pass


func unbind_sim() -> void:
	pass


func show_prep(_board: Array, _bench: Array, _enemy_setup: Array) -> void:
	pass


## 화면 좌표 → 칸. 아무 칸도 아니면 {} 가 아니라 zone "" 을 돌려준다(§2.7 Dictionary).
func screen_to_slot(screen: Vector2) -> Dictionary:
	for i in range(9):
		var r := Rect2(BENCH_ORIGIN + Vector2(float(i) * BENCH_STEP, 0.0), BENCH_INNER)
		if r.has_point(screen):
			return {"zone": "bench", "index": i, "cell": Vector2i(-1, -1)}
	for row in range(4):
		for col in range(4):
			var r2 := Rect2(ORIGIN + Vector2(float(col) * CELL.x, float(row) * CELL.y), CELL_INNER)
			if r2.has_point(screen):
				return {"zone": "board", "index": row * 4 + col, "cell": Vector2i(col, row)}
	return {"zone": "", "index": -1, "cell": Vector2i(-1, -1)}


func slot_to_screen(zone: String, index: int) -> Vector2:
	if zone == "bench":
		return BENCH_ORIGIN + Vector2(float(index) * BENCH_STEP, 0.0) + BENCH_INNER * 0.5
	if zone == "board":
		var col: int = index % 4
		var row: int = index / 4
		return ORIGIN + Vector2(float(col) * CELL.x, float(row) * CELL.y) + CELL_INNER * 0.5
	return Vector2.ZERO


func highlight(slots: Array, color: Color) -> void:
	last_highlight = slots.duplicate()
	last_highlight_color = color
	highlight_calls += 1


func popup_world(_world: Vector3, _text: String, _color: Color) -> void:
	pass


func punch(_strength: float) -> void:
	pass
