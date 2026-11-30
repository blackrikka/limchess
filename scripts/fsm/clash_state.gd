class_name ClashState
extends State
## 합 진행 중. 타이밍과 결과는 ClashManager가 처리하므로 여기서는 아무것도 하지 않는다.


func _init(u: Unit, sm: StateMachine) -> void:
	super(u, sm)


func enter() -> void:
	unit.pose(&"clash")
