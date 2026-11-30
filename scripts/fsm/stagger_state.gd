class_name StaggerState
extends State
## 경직. 일정 시간 행동 불가. 끝나면 대기 상태로 복귀.

const DURATION := 1.2

var _t := 0.0


func _init(u: Unit, sm: StateMachine) -> void:
	super(u, sm)


func enter() -> void:
	_t = 0.0
	unit.pending_skill = {}
	unit.lunge = 0.0


func update(delta: float) -> void:
	_t += delta
	if _t >= DURATION:
		machine.change(&"idle")
