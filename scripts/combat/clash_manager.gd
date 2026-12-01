class_name ClashManager
extends Node
## 중합(HEAVY CLASH). docs/CLASH_V3.md §2.6 · §3.1 · §4 (FORMAT_REDESIGN §4 계승).
## 마나 75% 이상인 대상(응수자 b)이, 자신을 겨눈 시전자(a)의 스킬 요청을 맞받아칠 때 성립한다.
##
## - 결투 결과(승패·남은 코인)는 시작 순간 ClashResolver로 확정한다(결정적, 전용 rng). 타임라인은 연출 길이일 뿐이다.
## - 전역 정지·슬로모션은 없다. 합은 쌍 국소 상태(clash)만 잠그고, 나머지 전장은 BattleBoard가 계속 진행한다.
##   보드는 매 스텝 process(dt)를 호출한다(dt = 전투 시간, speed_scale 적용 후).
## - 승자: 남은 코인으로 스킬 발동(pending_skill.coins), SP +15, 충전 소모. 패자: 스킬 취소, 마나 35%, 넉백, SP +2. 패자는 피해 없음.
## - 제약(FORMAT §4.2): 동시 중합 최대 2, 유닛별 4 s · 쌍별 8 s 쿨다운(전투 시간), 광역(보스) 제외, 남은 전투 시간 2 s 이상.
## - 중단: 한쪽 사망, 경직 등으로 clash 상태를 잃으면 결과 없이 끝낸다(생존자 idle, SP 변화 없음).

const START_MANA_RATIO := 0.75
const LOSS_MANA_RATIO := 0.35
const MAX_ACTIVE := 2
const UNIT_CD := 4.0
const PAIR_CD := 8.0
const MIN_REMAIN := 2.0
## 연출 타임라인(전투 시간 초, FORMAT §4.4): 접근 0~0.18, 접촉 ~0.30, 교환마다 0.16, 여운 0.20, 상한 1.46.
const APPROACH_END := 0.06      ## 접촉 홀드 시작(히트스톱 포함). 쌍은 이미 접촉 위치라 접근 연출이 없다.
const CONTACT_END := 0.18       ## 접촉 홀드 0.12 s 뒤 첫 교환
const EXCHANGE_DUR := 0.16
const TAIL := 0.20
const MAX_DUR := 1.46
const HITSTOP := 0.06
## 호환용 상수. battle_board.toggle_pause가 아직 참조하므로 남겨 둔다(값 1.0 = 전역 시간 배율 없음). CV-2가 제거한다.
const SLOWMO_SCALE := 1.0

## 합 1건의 상태. 결과는 시작 시 확정(result), 연출은 t로 진행한다.
class Clash extends RefCounted:
	var a: Unit = null  # 시전자
	var b: Unit = null  # 응수자
	var skill_a: SkillData = null
	var skill_b: SkillData = null
	var sp_a := 0
	var sp_b := 0
	var result: Dictionary = {}
	var dur := 0.5
	var t := 0.0
	var shown := 0          # 연출을 끝낸 교환 수
	var contact := false    # 접촉 연출을 했는지
	# 테스트 강제 점수(seam, 기본 -1 = 미사용). 둘 중 하나라도 0 이상이면 결투 대신 점수 비교로 승패를 정한다.
	var sum_a := -1.0
	var sum_b := -1.0

	func forced() -> bool:
		return sum_a >= 0.0 or sum_b >= 0.0


## 합 연출 이벤트(CV-5 ClashFx 구독). kind: &"contact" | &"round" | &"result" | &"abort".
signal fx_event(kind: StringName, data: Dictionary)

var board = null  # BattleBoard (untyped: 순환 참조 회피)
var rng := RandomNumberGenerator.new()
var _clashes: Array = []        # 진행 중인 Clash (최대 MAX_ACTIVE)
var _unit_cd: Dictionary = {}   # instance_id -> 쿨다운 해제 시각(전투 시간)
var _pair_cd: Dictionary = {}   # "min:max" -> 쿨다운 해제 시각(전투 시간)
var _local_t := 0.0             # 보드가 없을 때의 시계

## 하나 이상 진행 중이면 true(기존 호출부 호환).
var active: bool:
	get:
		return not _clashes.is_empty()

## 가장 최근 합의 유닛(기존 호출부 호환). 없으면 null.
var unit_a: Unit:
	get:
		var c := _last()
		return c.a if c != null else null

var unit_b: Unit:
	get:
		var c := _last()
		return c.b if c != null else null

## 테스트 seam: 가장 최근 합의 강제 점수. 기존 smoke/pipeline 테스트가 사용한다.
var _sum_a: float:
	get:
		var c := _last()
		return c.sum_a if c != null else -1.0
	set(v):
		var c := _last()
		if c != null:
			c.sum_a = v

var _sum_b: float:
	get:
		var c := _last()
		return c.sum_b if c != null else -1.0
	set(v):
		var c := _last()
		if c != null:
			c.sum_b = v


func _ready() -> void:
	EventBus.skill_cast_requested.connect(_on_skill_cast_requested)


func _exit_tree() -> void:
	if EventBus.skill_cast_requested.is_connected(_on_skill_cast_requested):
		EventBus.skill_cast_requested.disconnect(_on_skill_cast_requested)
	cancel()


func _on_skill_cast_requested(caster: Variant, target: Variant) -> void:
	if board == null or not board.running:
		return
	if not (caster is Unit) or not (target is Unit):
		return
	var a: Unit = caster
	var b: Unit = target
	if not can_start(a, b):
		return
	_start(a, b)


## 합 성립 조건(FORMAT §4.2 · CLASH §2.6). 시전 요청 시점에 검사한다.
func can_start(a: Unit, b: Unit) -> bool:
	if not is_instance_valid(a) or not is_instance_valid(b):
		return false
	if not a.alive or not b.alive or a.team == b.team:
		return false
	if a.state != &"skill" or not b.can_clash():
		return false
	if b.target != a and BoardGrid.chebyshev(a.cell, b.cell) > b.attack_range:
		return false
	if b.mana < b.max_mana * START_MANA_RATIO:
		return false
	if _clashes.size() >= MAX_ACTIVE or _in_clash(a) or _in_clash(b):
		return false
	if KeywordRules.is_boss(a) or KeywordRules.is_boss(b):
		return false
	var now := _now()
	if float(_unit_cd.get(a.get_instance_id(), -1.0)) > now or float(_unit_cd.get(b.get_instance_id(), -1.0)) > now:
		return false
	if float(_pair_cd.get(_pair_key(a, b), -1.0)) > now:
		return false
	if board != null and BattleBoard.TIMEOUT - float(board.elapsed) < MIN_REMAIN:
		return false
	return true


## 합을 시작한다. 결과를 확정하고 타임라인을 연다. 테스트/하네스도 직접 호출한다.
func _start(a: Unit, b: Unit) -> Clash:
	var c := Clash.new()
	c.a = a
	c.b = b
	c.skill_a = a.pick_skill()
	c.skill_b = b.pick_skill()
	c.sp_a = a.sp
	c.sp_b = b.sp
	rng.seed = randi()
	var mult_a := a.compute_power(c.skill_a, b, false, false)
	var mult_b := b.compute_power(c.skill_b, a, false, false)
	c.result = ClashResolver.resolve(_duel_input(c.skill_a, a, mult_a),
			_duel_input(c.skill_b, b, mult_b), rng, 6, "a")
	var n := (c.result.get("rounds", []) as Array).size()
	c.dur = minf(MAX_DUR, CONTACT_END + float(n) * EXCHANGE_DUR + TAIL)
	_clashes.append(c)
	# 두 유닛이 같은 교전 쌍이면 쌍을 풀지 않고 접촉 위치 그대로 유지한다(뒤로 물러남 없음, CLASH_V3 §2.6).
	var held := _hold_pair(a, b)
	_enter(a, held)
	_enter(b, held)
	EventBus.clash_started.emit(a, b)
	return c


## 보드가 매 스텝 호출한다(dt = 전투 시간). 합 연출을 진행하고 끝난 합을 해소한다.
func process(dt: float) -> void:
	_local_t += dt
	for c in _clashes.duplicate():
		if not _clashes.has(c):
			continue
		if _broken(c):
			_abort(c)
			continue
		c.t += dt
		_show(c)
		if c.t >= c.dur:
			_resolve(c)


## 예전 이름(보드 호출부 호환). process와 같다.
func process_clash(delta: float) -> void:
	process(delta)


## 합을 강제로 끝낸다(전투 종료 등). 결과 없이 둘 다 idle로 돌린다.
func cancel() -> void:
	var list := _clashes.duplicate()
	_clashes.clear()
	for c in list:
		for u in [c.a, c.b]:
			if is_instance_valid(u) and u.alive and u.state == &"clash":
				u.machine.change(&"idle")


# ---------------------------------------------------------------- 내부

func _resolve(clash: Clash = null) -> void:
	var c: Clash = clash if clash != null else _last()
	if c == null or not _clashes.has(c):
		return
	if _broken(c):
		_abort(c)
		return
	_clashes.erase(c)
	var a: Unit = c.a
	var b: Unit = c.b
	var a_wins := _a_wins(c)
	var winner: Unit = a if a_wins else b
	var loser: Unit = b if a_wins else a
	var w_skill: SkillData = c.skill_a if a_wins else c.skill_b
	var l_skill: SkillData = c.skill_b if a_wins else c.skill_a
	var w_sp: int = c.sp_a if a_wins else c.sp_b
	var l_sp: int = c.sp_b if a_wins else c.sp_a
	var coins_left := _coins_left(c, a_wins)
	_set_cooldown(c)

	winner.add_sp(EngageRules.HEAVY_WIN_SP)
	loser.add_sp(EngageRules.HEAVY_LOSE_SP)
	EventBus.clash_won.emit(winner, loser)
	if winner.team == 0 and board != null:
		board.apply_clash_win_bonus()
	var half := false
	if board != null and loser.team == 0:
		half = bool(board.modifiers.get("clash_loss_half_power", false))

	# 패자: 피해 없음. 넉백(연출 후 해제), 마나 35%.
	_disengage(loser, &"heavy_loss")
	loser.knockback_from(winner)

	# 승자: 남은 코인으로 스킬 발동. 충전은 이 시점에 실제 소모한다.
	var w_power := winner.compute_power(w_skill, null, false, true)
	winner.target = loser
	winner.pending_skill = {"skill": w_skill, "target": loser, "heads": _roll(_p_heads(w_sp), coins_left),
			"power": w_power, "coins": coins_left}
	winner.machine.change(&"skill")

	# 패자: 스킬 취소, 또는 (아군 옵션 clash_loss_half_power) 원래 코인 수로 50% 위력 발동.
	loser.target = winner
	if half:
		var l_power := 0.5 * loser.compute_power(l_skill, null, false, false)
		var l_coins := maxi(1, l_skill.coin_count)
		loser.pending_skill = {"skill": l_skill, "target": winner, "heads": _roll(_p_heads(l_sp), l_coins),
				"power": l_power, "coins": -1}
		loser.machine.change(&"skill")
	else:
		loser.machine.change(&"idle")
	loser.mana = loser.max_mana * LOSS_MANA_RATIO

	var rounds: Array = c.result.get("rounds", [])
	var result := {"winner": winner, "loser": loser, "a_won": a_wins, "exchanges": rounds.size(),
			"coins_left": coins_left, "forced": c.forced()}
	fx_event.emit(&"result", result)
	if EventBus.has_signal("clash_resolved"):
		EventBus.emit_signal("clash_resolved", result)


## 합이 깨졌다(사망·경직 등). 결과 없이 끝내고 생존자를 idle로 돌린다.
func _abort(c: Clash) -> void:
	_clashes.erase(c)
	_set_cooldown(c)
	for u in [c.a, c.b]:
		if is_instance_valid(u) and u.alive and u.state == &"clash":
			u.machine.change(&"idle")
	fx_event.emit(&"abort", {"a": c.a, "b": c.b})


func _broken(c: Clash) -> bool:
	if not is_instance_valid(c.a) or not is_instance_valid(c.b):
		return true
	if not c.a.alive or not c.b.alive:
		return true
	return c.a.state != &"clash" or c.b.state != &"clash"


## 연출 이벤트: 접촉(히트스톱·포즈), 교환 k마다 라운드 이벤트.
func _show(c: Clash) -> void:
	if not c.contact and c.t >= APPROACH_END:
		c.contact = true
		for u in [c.a, c.b]:
			_hold(u, HITSTOP)
			_anim(u, &"heavy", &"hold", CONTACT_END - APPROACH_END)
		fx_event.emit(&"contact", {"a": c.a, "b": c.b})
	var rounds: Array = c.result.get("rounds", [])
	while c.shown < rounds.size() and c.t >= CONTACT_END + float(c.shown) * EXCHANGE_DUR:
		fx_event.emit(&"round", {"a": c.a, "b": c.b, "index": c.shown, "round": rounds[c.shown]})
		c.shown += 1


func _enter(u: Unit, held: bool) -> void:
	if not held:
		_disengage(u, &"heavy_start")
	u.machine.change(&"clash")
	u.end_passing()


## 두 유닛이 같은 교전 쌍이면 EngageManager가 쌍을 접촉 상태로 붙잡는다(교환 취소, 해제 없음).
func _hold_pair(a: Unit, b: Unit) -> bool:
	var eng = board.get("engage") if board != null else null
	return eng != null and eng.has_method("hold_pair") and eng.hold_pair(a, b)


## 교전 중인 유닛이 중합에 들어가면 교전 쌍을 푼다(CLASH_V3 §2.6, CV-3). board.engage가 없으면 무시.
func _disengage(u: Unit, reason: StringName) -> void:
	if board != null and is_instance_valid(u):
		var eng = board.get("engage")
		if eng != null and eng.has_method("dissolve"):
			eng.dissolve(u, reason)


func _duel_input(skill: SkillData, u: Unit, mult: float) -> Dictionary:
	return {"base": skill.base_power, "coin_power": skill.coin_power,
			"coins": maxi(1, skill.coin_count), "sp": u.sp, "mult": mult}


func _a_wins(c: Clash) -> bool:
	if c.forced():
		return c.sum_a >= c.sum_b
	return String(c.result.get("winner", "a")) != "b"


func _coins_left(c: Clash, a_wins: bool) -> int:
	if c.forced():
		return maxi(1, (c.skill_a if a_wins else c.skill_b).coin_count)
	return maxi(1, int(c.result.get("a_coins_left" if a_wins else "b_coins_left", 1)))


func _p_heads(sp: int) -> float:
	return clampi(50 + sp, 5, 95) / 100.0


func _roll(p: float, n: int) -> Array:
	var out: Array = []
	for i in maxi(1, n):
		out.append(rng.randf() < p)
	return out


func _last() -> Clash:
	return _clashes.back() if not _clashes.is_empty() else null


func _in_clash(u: Unit) -> bool:
	for c in _clashes:
		if c.a == u or c.b == u:
			return true
	return false


func _now() -> float:
	if board != null:
		return float(board.elapsed)
	return _local_t


func _pair_key(a: Unit, b: Unit) -> String:
	var ia := a.get_instance_id()
	var ib := b.get_instance_id()
	return "%d:%d" % [mini(ia, ib), maxi(ia, ib)]


func _set_cooldown(c: Clash) -> void:
	if not is_instance_valid(c.a) or not is_instance_valid(c.b):
		return
	var now := _now()
	_unit_cd[c.a.get_instance_id()] = now + UNIT_CD
	_unit_cd[c.b.get_instance_id()] = now + UNIT_CD
	_pair_cd[_pair_key(c.a, c.b)] = now + PAIR_CD


func _hold(u: Unit, dur: float) -> void:
	if is_instance_valid(u) and u.view != null and u.view.has_method("hold"):
		u.view.hold(dur)


func _anim(u: Unit, kind: StringName, phase: StringName, dur: float) -> void:
	if is_instance_valid(u) and u.has_method("play_exchange_anim"):
		u.play_exchange_anim(kind, phase, dur)
