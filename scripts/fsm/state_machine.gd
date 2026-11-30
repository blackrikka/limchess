class_name StateMachine
extends RefCounted
## 유닛별 상태 머신. change()는 현재 상태 exit 후 새 상태 enter를 즉시 수행한다.

var owner_unit: Unit = null
var states: Dictionary = {}
var current: State = null
var current_name: StringName = &""


func _init(u: Unit) -> void:
	owner_unit = u


func add(state_name: StringName, st: State) -> void:
	states[state_name] = st


func change(state_name: StringName) -> void:
	if not states.has(state_name):
		push_warning("Unknown state: %s" % state_name)
		return
	if current != null:
		current.exit()
	current = states[state_name]
	current_name = state_name
	if owner_unit != null:
		owner_unit.state = state_name
	current.enter()


func update(delta: float) -> void:
	if current != null:
		current.update(delta)
