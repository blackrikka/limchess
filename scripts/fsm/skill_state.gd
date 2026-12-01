class_name SkillState
extends State
## 스킬 시전. 마나가 가득 차면 발동(마나 0으로 소모).
## 첫 프레임에 행동 seq 증가·출혈 발동 후 skill_cast_requested를 보내 합(Clash) 여부를 확인한다.
## - 합이 시작되면 이 상태는 빠져나가고, 승자는 pending_skill(미리 굴린 코인 + 확정된 위력 + 남은 코인 수 coins)으로 다시 진입한다.
##   중합에서 진 쪽 코인은 빠지므로 남은 coins 개만 적중한다(CLASH_V3 §3.1, FORMAT §4.3).
## - 합이 없으면 요청 직후 충전을 실제로 소모하고 코인을 친다(충전은 합 승자에서만 소모).

const DURATION := 0.9

var _elapsed := 0.0
var _skill: SkillData = null
var _target = null
var _heads: Array = []
var _power := 1.0
var _pre := false
var _requested := false
var _next := 0
var _hits: Array = []
var _dur := DURATION
var _coins_left := -1   # 합 승자가 남긴 코인 수(-1 = 스킬의 coin_count 그대로)


func _init(u: Unit, sm: StateMachine) -> void:
	super(u, sm)


func enter() -> void:
	_elapsed = 0.0
	_next = 0
	_hits = []
	_coins_left = -1
	var pend: Dictionary = unit.pending_skill
	unit.pending_skill = {}
	unit.mana = 0.0
	if not pend.is_empty():
		# 합 승자: 위력·충전 소모·남은 코인은 ClashManager가 이미 확정했다.
		_pre = true
		_requested = true
		_skill = pend.get("skill", null)
		_target = pend.get("target", null)
		_heads = pend.get("heads", [])
		_power = float(pend.get("power", 1.0))
		_coins_left = int(pend.get("coins", -1))
	else:
		_pre = false
		_requested = false
		_skill = unit.pick_skill()
		_target = unit.target
		# 합 판정 전이므로 충전은 소모하지 않는다(미리보기 배율만).
		_power = unit.compute_power(_skill, null, false, false)
	_dur = DURATION
	if _skill != null:
		_dur = unit.skill_duration(_skill)
		_hits = _compute_hits()
		if _coins_left >= 0 and _coins_left < _hits.size():
			_hits = _hits.slice(0, _coins_left)
		unit.start_action(unit.skill_anim_name(_skill), _dur)
		if _skill != unit.basic_skill() and unit.has_skin_sprite() and unit.board != null:
			unit.board.shake(0.25, 6.0)


func update(delta: float) -> void:
	if _skill == null:
		machine.change(&"idle")
		return
	if not _requested:
		_requested = true
		unit.begin_action(_hits.size())
		if machine.current != self or not unit.alive:
			return
		EventBus.skill_cast_requested.emit(unit, _target)
		if machine.current != self:
			return  # 합 시작: 결과는 ClashManager가 pending_skill로 돌려준다.
		# 합이 없었다: 충전을 이 시점에 실제 소모한다.
		_power = unit.compute_power(_skill, null, false, true)
	_elapsed += delta
	unit.lunge = sin(clampf(_elapsed / _dur, 0.0, 1.0) * PI) * 8.0
	var n := _hits.size()
	while _next < n and _elapsed >= float(_hits[_next]):
		var tgt = _resolve_target()
		if tgt == null:
			break
		var heads: bool
		if _pre and _next < _heads.size():
			heads = bool(_heads[_next])
		else:
			heads = unit.roll_one()
		unit.strike(tgt, _skill, heads, _power, false, _next, n)
		_next += 1
		if machine.current != self:
			return
	if _elapsed >= _dur:
		machine.change(&"idle")


func exit() -> void:
	unit.lunge = 0.0


func _resolve_target():
	if is_instance_valid(_target) and _target.alive:
		return _target
	var near = unit.board.find_nearest_enemy(unit)
	if near != null and BoardGrid.chebyshev(unit.cell, near.cell) <= unit.attack_range + 1:
		return near
	return null


func _compute_hits() -> Array:
	var n := maxi(1, _skill.coin_count)
	# 스킨 gif의 적중 프레임이 있으면 그 시점을 쓴다(애니메이션과 타격 동기화).
	var from_gif: Array = unit.hit_times_for(unit.skill_anim_name(_skill), n, _dur)
	if not from_gif.is_empty():
		return from_gif
	var out: Array = []
	for i in n:
		var t := (float(i) + 0.5) / float(n)
		# hit_frames는 0..1 정규화 시점으로 해석한다(범위를 벗어나면 균등 배치).
		if _skill.hit_frames.size() >= n:
			var v := float(_skill.hit_frames[i])
			if v > 0.0 and v <= 1.0:
				t = v
		out.append(t * _dur)
	return out
