class_name IdleState
extends State
## 대기. 매 프레임 unit.decide()로 다음 행동을 고른다.


func _init(u: Unit, sm: StateMachine) -> void:
	super(u, sm)


func enter() -> void:
	unit.pose(&"idle")


func update(_delta: float) -> void:
	var nxt: StringName = unit.decide()
	if nxt != &"idle":
		machine.change(nxt)
