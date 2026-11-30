class_name AttackState
extends State
## 평타 모션. 코인 coin_count회 타격. 마나 +10(시전자), 적중 대상 +5.
## 공격 간격(쿨다운 1.0초 / 공속)은 enter에서 atk_cd에 설정한다.
## 진동 T1: 진동 유닛의 평타 3회째마다 대상에게 진동 폭발(basic_hits 카운터).
## 스킨이 있으면 skill_1 gif 길이/적중 프레임에 맞춘다(없으면 기존 DURATION 사용).

const DURATION := 0.45

var _elapsed := 0.0
var _hits: Array = []
var _next := 0
var _started := false
var _dur := DURATION
var _burst_now := false


func _init(u: Unit, sm: StateMachine) -> void:
	super(u, sm)


func enter() -> void:
	_elapsed = 0.0
	_next = 0
	_started = false
	_burst_now = false
	unit.atk_cd = 1.0 / maxf(0.2, unit.attack_speed())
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
		unit.basic_hits += 1
		_burst_now = unit.syn.kw(Enums.Keyword.TREMOR) >= 1 and unit._has_kw(Enums.Keyword.TREMOR) \
			and unit.basic_hits % 3 == 0
		unit.begin_action(1)
		if machine.current != self:
			return
	if not unit.target_valid():
		machine.change(&"idle")
		return
	_elapsed += delta
	unit.lunge = sin(clampf(_elapsed / _dur, 0.0, 1.0) * PI) * 12.0
	var n := _hits.size()
	while _next < n and _elapsed >= float(_hits[_next]):
		if not unit.target_valid():
			machine.change(&"idle")
			return
		var tgt: Unit = unit.target
		if _next == 0:
			tgt.gain_mana(5.0)
		unit.strike(tgt, unit.basic_skill(), unit.roll_one(), 1.0, true, _next, n)
		_next += 1
		if _next == n and _burst_now and tgt.alive:
			tgt.status.tremor_burst(unit)
		if machine.current != self:
			return
	if _elapsed >= _dur:
		machine.change(&"idle")
