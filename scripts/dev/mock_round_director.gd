class_name MockRoundDirector
extends Node
## FR-D 테스트용 RoundDirector 목업 (FORMAT_REDESIGN §1.9 시그니처). FR-A 실제 구현이 들어오면 교체한다.
## 기록: ready_calls(ready_up 호출 수), choices(report_choice 인자 목록).

signal round_started(info: Object)
signal phase_changed(info: Object, phase: int)
signal prep_tick(seconds_left: float)
signal combat_requested(info: Object, enemy_setup: Array, modifiers: Dictionary)
signal choice_requested(info: Object, payload: Dictionary)
signal round_resolved(info: Object, summary: Dictionary)
signal run_ended(victory: bool, placement: int)

var ready_calls: int = 0
var choices: Array = []


func ready_up() -> void:
	ready_calls += 1


func report_choice(result: Dictionary) -> void:
	choices.append(result.duplicate(true))


func tick(_delta: float) -> void:
	pass
