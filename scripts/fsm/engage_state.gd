class_name EngageState
extends State
## 교전 대기 상태(CV-2, CLASH_V3 §1.1). 교환 스케줄은 EngageManager가 구동하므로 이 상태는 decide()를 부르지 않는다.
## - 마나가 가득 차면 스킬로 넘어간다(교전 상대가 스킬 대상, 쌍은 busy).
## - 교전이 풀렸으면 대기로 돌려보낸다. 복귀 연출(접촉 위치 → 칸) 중에는 스킬 전환을 막는다.


func _init(u: Unit, sm: StateMachine) -> void:
	super(u, sm)


func enter() -> void:
	unit.pose(&"idle")


func update(_delta: float) -> void:
	var m = _manager()
	if m == null or not m.is_engaged(unit):
		machine.change(&"idle")
		return
	if m.is_returning(unit):
		return
	if unit.mana >= unit.max_mana:
		machine.change(&"skill")


func _manager():
	if unit.board == null:
		return null
	return unit.board.get("engage")
