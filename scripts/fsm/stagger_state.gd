class_name StaggerState
extends State
## 경직(HP 임계 경직 또는 진동 흐트러짐). 지속 시간은 unit.stagger_dur(기본 1.2초)을 따른다.
## 끝나면 대기 상태로 복귀한다.

const DURATION := 1.2

var _t := 0.0
var _dur := DURATION


func _init(u: Unit, sm: StateMachine) -> void:
	super(u, sm)


func enter() -> void:
	unit.pose(&"stagger")
	_t = 0.0
	_dur = unit.stagger_dur
	unit.pending_skill = {}
	unit.lunge = 0.0


func update(delta: float) -> void:
	_t += delta
	if _t >= _dur:
		machine.change(&"idle")
