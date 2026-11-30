class_name State
extends RefCounted
## 유닛 상태 머신의 상태 베이스. 하위 클래스가 enter/exit/update를 오버라이드한다.

var unit: Unit = null
var machine: StateMachine = null


func _init(u: Unit, sm: StateMachine) -> void:
	unit = u
	machine = sm


func enter() -> void:
	pass


func exit() -> void:
	pass


func update(_delta: float) -> void:
	pass
