class_name ClashManager
extends Node
## 합(Clash). 마나 75% 이상인 대상이, 자신을 마주 본 시전자의 스킬 요청을 맞받아칠 때 성립.
## 0.6초(실시간) 동안 두 유닛이 접근하고 코인 위력을 합산해 승패를 가른다.
## 승자는 스킬을 발동하고 SP +15, 패자는 넉백 + 마나 35%. 합 중에는 전장 틱이 멈춘다.

const DURATION := 0.6
const START_MANA_RATIO := 0.75
const LOSS_MANA_RATIO := 0.35
const WIN_SP := 15
const SLOWMO_SCALE := 0.4

var board = null  # BattleBoard (untyped: 순환 참조 회피)
var active := false
var unit_a: Unit = null
var unit_b: Unit = null
var _skill_a: SkillData = null
var _skill_b: SkillData = null
var _heads_a: Array = []
var _heads_b: Array = []
var _sum_a := 0.0
var _sum_b := 0.0
var _t := 0.0
var _start_a := Vector2.ZERO
var _start_b := Vector2.ZERO


func _ready() -> void:
	EventBus.skill_cast_requested.connect(_on_skill_cast_requested)


func _exit_tree() -> void:
	if EventBus.skill_cast_requested.is_connected(_on_skill_cast_requested):
		EventBus.skill_cast_requested.disconnect(_on_skill_cast_requested)
	cancel()


func _on_skill_cast_requested(caster: Variant, target: Variant) -> void:
	if active or board == null or not board.running:
		return
	if not (caster is Unit) or not (target is Unit):
		return
	var a: Unit = caster
	var b: Unit = target
	if not a.alive or not b.alive or a.team == b.team:
		return
	if a.state != &"skill":
		return
	if b.target != a:
		return
	if b.mana < b.max_mana * START_MANA_RATIO:
		return
	if not b.can_clash():
		return
	_start(a, b)


func _start(a: Unit, b: Unit) -> void:
	unit_a = a
	unit_b = b
	_skill_a = a.pick_skill()
	_skill_b = b.pick_skill()
	_heads_a = a.roll_heads(_skill_a)
	_heads_b = b.roll_heads(_skill_b)
	# 합계 = 코인 합 × 스킬 위력 배율(충전은 소모하지 않고 미리보기). 승자만 resolve에서 소모한다.
	_sum_a = _total(_skill_a, _heads_a) * a.compute_power(_skill_a, null, false, false)
	_sum_b = _total(_skill_b, _heads_b) * b.compute_power(_skill_b, null, false, false)
	_t = 0.0
	active = true
	# 상태 전환(이동 중이면 시각 위치가 논리 칸으로 되돌아감) 후에 시작 위치를 잡는다.
	a.machine.change(&"clash")
	b.machine.change(&"clash")
	_start_a = a.position
	_start_b = b.position
	Engine.time_scale = SLOWMO_SCALE
	EventBus.clash_started.emit(a, b)


## 보드가 매 프레임 호출. delta는 Engine.time_scale이 적용된 값이므로 실시간으로 환산한다.
func process_clash(delta: float) -> void:
	if not active:
		return
	_t += delta / maxf(Engine.time_scale, 0.05)
	var p := clampf(_t / DURATION, 0.0, 1.0)
	var mid := (_start_a + _start_b) * 0.5
	var fa := mid + (_start_a - mid) * 0.3
	var fb := mid + (_start_b - mid) * 0.3
	if is_instance_valid(unit_a):
		unit_a.position = _start_a.lerp(fa, p)
		unit_a.clash_progress = p
	if is_instance_valid(unit_b):
		unit_b.position = _start_b.lerp(fb, p)
		unit_b.clash_progress = p
	if _t >= DURATION:
		_resolve()


func _resolve() -> void:
	var a := unit_a
	var b := unit_b
	var a_wins := _sum_a >= _sum_b
	var winner: Unit = a if a_wins else b
	var loser: Unit = b if a_wins else a
	var w_skill: SkillData = _skill_a if a_wins else _skill_b
	var w_heads: Array = _heads_a if a_wins else _heads_b
	var l_skill: SkillData = _skill_b if a_wins else _skill_a
	var l_heads: Array = _heads_b if a_wins else _heads_a
	active = false
	Engine.time_scale = 1.0
	unit_a = null
	unit_b = null
	for u in [a, b]:
		if is_instance_valid(u):
			u.snap_to_cell()
	EventBus.clash_won.emit(winner, loser)
	winner.add_sp(WIN_SP)
	if winner.team == 0 and board != null:
		board.apply_clash_win_bonus()
	loser.knockback_from(winner)
	var half := false
	if board != null and loser.team == 0:
		half = bool(board.modifiers.get("clash_loss_half_power", false))
	# 승자: 충전을 실제 소모하고 그 위력을 확정해 스킬 발동(미리 굴린 코인 사용)
	var w_power := winner.compute_power(w_skill, null, false, true)
	winner.target = loser
	winner.pending_skill = {"skill": w_skill, "target": loser, "heads": w_heads, "power": w_power}
	winner.machine.change(&"skill")
	# 패자: 스킬 캔슬 또는 (아군 옵션) 50% 위력 발동(충전은 소모하지 않음). 마나 35% 환급.
	loser.target = winner
	if half:
		var l_power := 0.5 * loser.compute_power(l_skill, null, false, false)
		loser.pending_skill = {"skill": l_skill, "target": winner, "heads": l_heads, "power": l_power}
		loser.machine.change(&"skill")
	else:
		loser.machine.change(&"idle")
	loser.mana = loser.max_mana * LOSS_MANA_RATIO


## 전투 종료 등으로 합을 강제 중단.
func cancel() -> void:
	if not active:
		return
	active = false
	Engine.time_scale = 1.0
	for u in [unit_a, unit_b]:
		if is_instance_valid(u) and u.alive:
			u.snap_to_cell()
			u.machine.change(&"idle")
	unit_a = null
	unit_b = null


func _total(skill: SkillData, heads: Array) -> float:
	var s := 0.0
	for i in maxi(1, skill.coin_count):
		var h := i < heads.size() and bool(heads[i])
		s += float(skill.base_power) + (float(skill.coin_power) if h else 0.0)
	return s
