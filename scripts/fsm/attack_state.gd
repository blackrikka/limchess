class_name AttackState
extends State
## 평타 모션. 코인 coin_count회 타격. 마나 +10(시전자), 적중 대상 +5.
## 공격 간격(쿨다운 1.0초 / 공속)은 enter에서 atk_cd에 설정한다.
## 스킨이 있으면 skill_1 gif 길이/적중 프레임에 맞춘다(없으면 기존 DURATION 사용).

const DURATION := 0.45

var _elapsed := 0.0
var _hits: Array = []
var _next := 0
var _started := false
var _dur := DURATION


func _init(u: Unit, sm: StateMachine) -> void:
	super(u, sm)


func enter() -> void:
	_elapsed = 0.0
	_next = 0
	_started = false
	unit.atk_cd = 1.0 / maxf(0.2, unit.atk_speed_mult)
	unit.gain_mana(10.0)
	_dur = unit.basic_duration()
	var n := maxi(1, unit.basic_skill().coin_count)
	_hits = unit.hit_times_for("skill_1", n, _dur)
	if _hits.is_empty():
		for i in n:
			_hits.append(_dur * (0.2 + 0.6 * float(i + 1) / float(n + 1)))
	unit.start_action("skill_1", _dur)


func exit() -> void:
	unit.lunge = 0.0


func update(delta: float) -> void:
	if not unit.alive:
		return
	if not _started:
		_started = true
		unit.on_action()
		if machine.current != self:
			return
	if not unit.target_valid():
		machine.change(&"idle")
		return
	_elapsed += delta
	unit.lunge = sin(clampf(_elapsed / _dur, 0.0, 1.0) * PI) * 12.0
	while _next < _hits.size() and _elapsed >= float(_hits[_next]):
		if not unit.target_valid():
			machine.change(&"idle")
			return
		var tgt: Unit = unit.target
		if _next == 0:
			tgt.gain_mana(5.0)
		unit.strike(tgt, unit.basic_skill(), unit.roll_one(), 1.0, true)
		_next += 1
		if machine.current != self:
			return
	if _elapsed >= _dur:
		machine.change(&"idle")
