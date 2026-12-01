class_name BoardView
extends Node
## FR-C: 전투/준비 보드 뷰의 인터페이스(docs/FORMAT_REDESIGN.md §2.7). 구현은 BoardView3D.
## 로직(GameState, BattleBoard)은 이 클래스를 모른다. 뷰는 로직 상태를 읽어 그리고, 입력은 슬롯 시그널로 올린다.
## 슬롯 Dictionary: {"zone": "board" | "bench" | "enemy" | "sell" | "", "index": int, "cell": Vector2i}
##   board : index = GameState.board 인덱스(row*4+col), cell = 아군 칸
##   enemy : index = row*4 + (col-4), cell = 적 칸(미러 보드)
##   bench : index = 벤치 칸(0..8), cell = Vector2i(index, -1)
##   sell  : index = 0

signal slot_pressed(slot: Dictionary, button: int)
signal slot_released(slot: Dictionary)


## 전투 시작 시 호출. sim은 숨겨진 BattleBoard(Node2D). 이후 매 프레임 sim의 유닛 상태를 따라 그린다.
func bind_sim(_sim: BattleBoard) -> void:
	pass


func unbind_sim() -> void:
	pass


## 준비 단계 정적 표시. board: GameState.board(16), bench: GameState.bench(9), enemy_setup: [{"unit_id","star","cell"}].
func show_prep(_board: Array, _bench: Array, _enemy_setup: Array) -> void:
	pass


## 화면 점이 가리키는 슬롯. 아무 데도 아니면 {"zone": "", ...}.
func screen_to_slot(_screen: Vector2) -> Dictionary:
	return {"zone": "", "index": -1, "cell": Vector2i(-1, -1)}


## 슬롯 중심(바닥)의 화면 좌표(픽셀).
func slot_to_screen(_zone: String, _index: int) -> Vector2:
	return Vector2(-1.0, -1.0)


## 슬롯들을 색으로 강조한다. 빈 배열이면 강조를 지운다.
func highlight(_slots: Array, _color: Color) -> void:
	pass


## 월드 좌표에 뜨는 텍스트(오버레이에서 그린다).
func popup_world(_world: Vector3, _text: String, _color: Color) -> void:
	pass


## 카메라 펀치(strength 0..1 권장). 플레이어 유닛이 관여한 합에서 쓴다.
func punch(_strength: float) -> void:
	pass
