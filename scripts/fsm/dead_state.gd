class_name DeadState
extends State
## 사망. 페이드 아웃 후 노드 제거.


func _init(u: Unit, sm: StateMachine) -> void:
	super(u, sm)


func enter() -> void:
	unit.start_fade()
