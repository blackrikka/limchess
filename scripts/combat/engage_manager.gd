class_name EngageManager
extends Node
## 교전 관리자 (CV-2, docs/CLASH_V3.md §1·§2·§3.2·§4.2·§6.1·§6.2·§7.3).
## BattleBoard.step이 유닛 tick 이전에 update(dt)를 부른다(dt = 전투 시간, 배속 반영).
## 담당: 쌍 짝짓기·해제(§1.2–1.3), 접촉 오프셋 보간(§1.5), 공속 토큰 스케줄러(§2.1–2.3),
##       교환 AR / CLASH 타임라인과 결과 적용(§3.2, §5의 로직 시간), 경합 합 SP 지급(§4.2), 텔레메트리(§6.2).
## 담당하지 않음: 중합(HEAVY, CV-4 ClashManager), 스프라이트·스파크 연출(CV-3·CV-5).
## 유닛 쪽 훅은 has_method로 가드한다. 필요한 시그니처는 보고서와 §7.3을 따른다.

## 교환 타임라인 (공속 1.0 기준 전투 시간, 실제 길이 = 기준 × pace).
const AR_HIT0 := 0.255           ## AR 첫 코인 타격 시점(§5.3 t_hit)
const AR_HIT_STEP := 0.13        ## AR 다음 코인 간격(§5.3)
const CLASH_RES_T := 0.48        ## CLASH 결과 확정 시점(§5.2 480 ms)
const CLASH_HIT_STEP := 0.07     ## CLASH 승자 코인 간격(§5.2 480 → 550 ms)
const HIT_REACT_DUR := 0.2       ## 피격 반응 연출 길이(유닛 쪽 연출 힌트)

signal fx_event(kind: StringName, data: Dictionary)

var board = null                  ## BattleBoard (untyped: 순환 참조 회피)
var rng := RandomNumberGenerator.new()    ## 짝짓기 · 결투 코인 · 미터 지터 전용(§6.1)
var fx_rng := RandomNumberGenerator.new() ## 연출 전용(게임 결과에 쓰지 않는다)
var pairs: Array = []             ## EngagePair (활성 + 복귀 중)
var enabled := true               ## modifiers["engage_off"] 이면 false(v2 기준선 경로)

## instance_id -> 공속 토큰(swing). 진입 시 atk_cd에서 승계, 이탈 시 atk_cd로 환원(§2.1).
var _tokens: Dictionary = {}
## 쌍 key -> 남은 재성립 쿨다운(PAIR_REFORM_CD).
var _reform_cd: Dictionary = {}
## instance_id -> true: 진동 T1 3회째 평타가 합에서 졌을 때 다음 착탄 평타로 이월(§3.3).
var _burst_carry: Dictionary = {}
## strike()가 kw_mult 인자를 받는지(CV-3 시그니처). -1 = 미확인.
var _strike_argc := -1

var _s_pairs := 0
var _s_exch := 0
var _s_clash := 0
var _s_ar := 0
var _s_draw := 0
var _s_overflow := 0.0
var _s_sp := [0, 0]
var _s_pair_seconds := 0.0
var _s_ended := 0
var _s_ended_age := 0.0


## 전투 시작 시 한 번 호출한다(BattleBoard.start, modifiers 설정 이후).
func setup(board_ref, seed_v: int) -> void:
	board = board_ref
	rng.seed = seed_v
	fx_rng.seed = seed_v ^ 0x5F3759DF
	pairs.clear()
	_tokens.clear()
	_reform_cd.clear()
	_burst_carry.clear()
	_s_pairs = 0
	_s_exch = 0
	_s_clash = 0
	_s_ar = 0
	_s_draw = 0
	_s_overflow = 0.0
	_s_sp = [0, 0]
	_s_pair_seconds = 0.0
	_s_ended = 0
	_s_ended_age = 0.0
	enabled = true
	if board != null:
		var mods = board.get("modifiers")
		if mods is Dictionary and mods.has("engage_off"):
			enabled = not bool(mods["engage_off"])


## 매 전투 스텝 호출(유닛 tick 이전). 순서: 쿨다운 → 복귀 진행 → 해제 판정 → 짝짓기 → 쌍 구동 → 접촉 위치 적용.
func update(dt: float) -> void:
	if not enabled or board == null or dt <= 0.0:
		return
	for k in _reform_cd.keys():
		_reform_cd[k] = maxf(0.0, float(_reform_cd[k]) - dt)
	for p in pairs.duplicate():
		if p.returning:
			_advance_return(p, dt)
	for p in pairs.duplicate():
		if p.returning:
			continue
		p.age += dt
		_s_pair_seconds += dt
		var why: StringName = _release_reason(p)
		if why != &"":
			dissolve_pair(p, why)
	_form_pairs()
	for p in pairs.duplicate():
		if not p.returning:
			_drive(p, dt)
	for p in pairs:
		_apply_visual(p)


## 스텝 끝(모든 유닛 tick 이후) 교전 쌍의 바라보기를 맞춘다. tick 중 돌진·넉백으로 상대 x가 바뀌어도 이번 스텝에 반영한다.
func refresh_facing() -> void:
	for p in pairs:
		if p.returning:
			continue
		for x in [p.a, p.b]:
			if _alive(x) and x.has_method("face_now"):
				x.face_now()


# ---------------------------------------------------------------- 조회 · 외부 훅

func is_engaged(u: Variant) -> bool:
	return pair_of(u) != null


## 복귀 중(해제되어 접촉 위치에서 돌아가는 중)인 유닛이면 true. 이때 스킬 전환은 막는다.
func is_returning(u: Variant) -> bool:
	var p = pair_of(u)
	return p != null and bool(p.returning)


## 활성 쌍의 상대. 복귀 중이거나 쌍이 없으면 null.
func partner_of(u: Variant):
	var p = pair_of(u)
	if p == null or bool(p.returning):
		return null
	return p.other(u)


func pair_of(u: Variant):
	for p in pairs:
		if p.has(u):
			return p
	return null


## 중합 시작: 두 유닛이 같은 쌍이면 쌍을 유지한 채 진행 중 교환을 취소한다(해제·복귀 없음). 쌍이 살아 있으면 true.
func hold_pair(a: Variant, b: Variant) -> bool:
	var p = pair_of(a)
	if p == null or bool(p.returning) or pair_of(b) != p:
		return false
	p.ex = {}
	p.gap = 0.0
	return true


## 외부(CV-4 중합 패배 등)가 쌍을 풀 때 쓴다. reason 예: &"heavy_loss", &"untargetable".
func dissolve(u: Variant, reason: StringName) -> void:
	var p = pair_of(u)
	if p != null:
		dissolve_pair(p, reason)


## 전투 종료·취소. 모든 쌍을 즉시 끊고 유닛을 칸에 스냅한다.
func cancel_all() -> void:
	for p in pairs.duplicate():
		if not bool(p.returning):
			EventBus.engage_ended.emit(p.a, p.b, &"end")
		for x in [p.a, p.b]:
			if not is_instance_valid(x):
				continue
			_leave_tokens(x)
			if x.alive:
				_place(x, Vector2.ZERO)
				if x.state == &"engage":
					x.machine.change(&"idle")
	pairs.clear()
	_tokens.clear()
	_reform_cd.clear()


func stats() -> Dictionary:
	var mean := _s_ended_age / float(_s_ended) if _s_ended > 0 else 0.0
	return {
		"pairs_formed": _s_pairs,
		"exchanges": _s_exch,
		"clashes": _s_clash,
		"ar": _s_ar,
		"draws": _s_draw,
		"swing_overflow_total": _s_overflow,
		"sp_from_clash": _s_sp.duplicate(),
		"mean_engaged_time": mean,
		"pair_seconds": _s_pair_seconds,
		"active_pairs": pairs.size(),
	}


# ---------------------------------------------------------------- 짝짓기 · 해제 (§1.2–1.3)

func _form_pairs() -> void:
	for u in _spawn_order():
		if not _eligible(u):
			continue
		var v = u.target
		if not _alive(v) or v.team == u.team or not _eligible(v):
			continue
		var kind: StringName = EngageRules.engage_kind(u.cell, v.cell)
		if kind == &"":
			continue
		var d := BoardGrid.chebyshev(u.cell, v.cell)
		if d > mini(int(u.attack_range), 2) or d > int(v.attack_range):
			continue
		if float(_reform_cd.get(_pair_key(u, v), 0.0)) > 0.0:
			continue
		if v.target != u:
			# 도전 수락: v의 타겟이 없거나, 사거리 밖이거나, 교전 중이 아니면 u로 바꾼다.
			if not _can_challenge(v):
				continue
			v.target = u
		_form(u, v, kind)


func _form(u, v, kind: StringName) -> void:
	var p := EngagePair.new()
	p.kind = kind
	p.a = u
	p.b = v
	p.key = _pair_key(u, v)
	var wa: float = u.contact_width() if u.has_method("contact_width") else 0.0
	var wb: float = v.contact_width() if v.has_method("contact_width") else 0.0
	var offs: Array = EngageRules.contact_offsets_w(u.cell, v.cell, int(u.team), wa, wb)
	p.off_a = offs[0]
	p.off_b = offs[1]
	p.meter = 1.0
	p.last = -1
	pairs.append(p)
	_s_pairs += 1
	for x in [u, v]:
		_ensure_state(x)
		_enter_tokens(x)
	u.machine.change(&"engage")
	v.machine.change(&"engage")
	EventBus.engage_started.emit(u, v)
	fx_event.emit(&"engage", {"a": u, "b": v, "kind": kind})


func _can_challenge(v) -> bool:
	var t = v.target
	if not _alive(t):
		return true
	if BoardGrid.chebyshev(v.cell, t.cell) > int(v.attack_range):
		return true
	return pair_of(t) == null


## 해제 사유(없으면 &""). 사망 > 타겟 변경(도발 등) > 거리(넉백·순간이동).
func _release_reason(p) -> StringName:
	if not _alive(p.a) or not _alive(p.b):
		return &"dead"
	if p.a.target != p.b or p.b.target != p.a:
		return &"taunt"
	var d := BoardGrid.chebyshev(p.a.cell, p.b.cell)
	var lim := 1 if p.kind == &"melee" else 2
	if d > lim or d < 1:
		return &"range"
	return &""


## 쌍을 복귀 상태로 만든다. 교환은 즉시 취소(남은 타격 없음). 복귀가 끝나면 쌍이 사라진다.
func dissolve_pair(p, reason: StringName) -> void:
	if p == null or bool(p.returning):
		return
	p.returning = true
	p.reason = reason
	p.ex = {}
	p.gap = 0.0
	_reform_cd[p.key] = EngageRules.PAIR_REFORM_CD
	_s_ended += 1
	_s_ended_age += float(p.age)
	EventBus.engage_ended.emit(p.a, p.b, reason)
	fx_event.emit(&"release", {"a": p.a, "b": p.b, "reason": reason})


func _advance_return(p, dt: float) -> void:
	p.vis = maxf(0.0, float(p.vis) - dt / EngageRules.ENGAGE_OUT)
	if float(p.vis) <= 0.0:
		_finish_pair(p)


func _finish_pair(p) -> void:
	pairs.erase(p)
	for x in [p.a, p.b]:
		if not is_instance_valid(x):
			continue
		_leave_tokens(x)
		if x.alive:
			_place(x, Vector2.ZERO)
			if x.state == &"engage":
				x.machine.change(&"idle")


# ---------------------------------------------------------------- 접촉 위치 (§1.5)

## 쌍 연출 위치. vis는 진입(ease-out quad)과 복귀(ease-in-out sine)에 따라 오프셋 배율을 준다.
func _apply_visual(p) -> void:
	var t := clampf(float(p.vis), 0.0, 1.0)
	var e := 0.5 - 0.5 * cos(PI * t) if bool(p.returning) else 1.0 - (1.0 - t) * (1.0 - t)
	for x in [p.a, p.b]:
		if _alive(x):
			_place(x, p.off_of(x) * e)


## 유닛 위치 설정. CV-3의 set_engage_offset(v)가 있으면 그것을, 없으면 칸 중심 + v 를 직접 쓴다.
func _place(x, off: Vector2) -> void:
	if x.has_method("set_engage_offset"):
		x.set_engage_offset(off)
	elif board != null and board.grid != null:
		x.position = board.grid.cell_to_world(x.cell) + off


# ---------------------------------------------------------------- 쌍 구동 · 토큰 (§2)

func _drive(p, dt: float) -> void:
	p.vis = minf(1.0, float(p.vis) + dt / EngageRules.ENGAGE_IN)
	var a = p.a
	var b = p.b
	# 중합 진행 중(clash 상태)에는 쌍이 교환을 시작하지 않는다. 쌍은 접촉 위치에서 붙잡혀 있다.
	if a.state == &"clash" or b.state == &"clash":
		return
	for x in [a, b]:
		# 교전 중 idle은 engage로 되돌린다(decide 우회: 교전 유닛은 스스로 목표를 바꾸지 않는다).
		if x.state == &"idle":
			x.machine.change(&"engage")
		_accumulate(x, dt)
	if not (p.ex as Dictionary).is_empty():
		_step_exchange(p, dt)
		return
	if float(p.gap) > 0.0:
		p.gap = maxf(0.0, float(p.gap) - dt)
		return
	if _busy(p):
		return
	if float(a.mana) >= float(a.max_mana) or float(b.mana) >= float(b.max_mana):
		return  # 마나 100은 EngageState가 스킬로 넘긴다
	_try_start(p)


func _busy(p) -> bool:
	return p.a.state in [&"skill", &"clash"] or p.b.state in [&"skill", &"clash"]


## 토큰 축적(§2.1): engage 상태만 쌓는다(경직·스킬·합 중 제외). 상한 SWING_CAP, 넘친 양은 기록.
func _accumulate(x, dt: float) -> void:
	if x.state != &"engage":
		return
	var iid: int = x.get_instance_id()
	var sw := float(_tokens.get(iid, 0.0)) + float(x.attack_speed()) * dt
	if sw > EngageRules.SWING_CAP:
		_s_overflow += sw - EngageRules.SWING_CAP
		sw = EngageRules.SWING_CAP
	_tokens[iid] = sw


func _try_start(p) -> void:
	var a = p.a
	var b = p.b
	var first: bool = int(p.exchanges) == 0
	var sa := _swing(a)
	var sb := _swing(b)
	if not first and sa < 1.0 and sb < 1.0:
		return
	var window: bool = float(a.mana) >= 0.75 * float(a.max_mana) or float(b.mana) >= 0.75 * float(b.max_mana)
	var s := {
		"meter": p.meter, "swing_a": sa, "swing_b": sb,
		"stun_a": a.state == &"stagger", "stun_b": b.state == &"stagger",
		"last": p.last, "window": window, "kind": p.kind, "first": first,
	}
	var r: Dictionary = EngageRules.pick_kind(s, rng)
	p.meter = float(r["meter"])
	var kind: StringName = r["kind"]
	if kind == &"clash":
		_start_clash(p, sa, sb)
	elif kind == &"ar":
		_start_ar(p, int(r["attacker"]))


func _swing(x) -> float:
	return float(_tokens.get(x.get_instance_id(), 0.0))


func _spend(x, amount: float) -> void:
	var iid: int = x.get_instance_id()
	_tokens[iid] = maxf(EngageRules.SWING_MIN, float(_tokens.get(iid, 0.0)) - amount)


func _enter_tokens(x) -> void:
	# 남은 쿨다운을 토큰으로 승계: swing = 1 − atk_cd × 공속
	var iid: int = x.get_instance_id()
	_tokens[iid] = clampf(1.0 - float(x.atk_cd) * float(x.attack_speed()), 0.0, 1.0)


func _leave_tokens(x) -> void:
	var iid: int = x.get_instance_id()
	if not _tokens.has(iid):
		return
	if x.alive:
		var sw := float(_tokens[iid])
		x.atk_cd = maxf(0.0, (1.0 - sw) / maxf(0.2, float(x.attack_speed())))
	_tokens.erase(iid)


# ---------------------------------------------------------------- 교환 · AR (§2.3, §3.2, §5.3)

func _start_ar(p, att_idx: int) -> void:
	var att = p.a if att_idx == 0 else p.b
	var dfn = p.b if att_idx == 0 else p.a
	_spend(att, 1.0)
	var pace := clampf(float(att.attack_speed()), 1.0, 2.0)
	var skill: SkillData = att.basic_skill()
	var n := maxi(1, int(skill.coin_count))
	att.begin_action(1)
	att.gain_mana(10.0)
	att.basic_hits += 1
	var burst := _want_burst(att)
	var heads: Array = []
	for i in n:
		heads.append(att.roll_one())
	var react: StringName = &"evade" if not heads.has(true) else &"guard"
	var end_t := maxf(EngageRules.AR_DUR, AR_HIT0 + AR_HIT_STEP * float(n - 1) + 0.02)
	var ops: Array = []
	for i in n:
		ops.append({
			"t": pace * (AR_HIT0 + AR_HIT_STEP * float(i)), "op": &"strike",
			"att": att, "dfn": dfn, "skill": skill, "heads": bool(heads[i]), "power": 1.0,
			"i": i, "n": n, "kw": 1, "first": i == 0, "burst": burst and i == n - 1,
			"react": react if i == 0 else &"",
		})
	p.ex = {
		"kind": &"ar", "att": att, "dfn": dfn, "pace": pace, "t": 0.0,
		"dur": pace * end_t, "ops": ops, "k": 0,
	}
	p.last = att_idx
	_s_ar += 1
	_anim(att, &"ar", &"windup", pace * end_t)
	_anim(dfn, &"ar", &"hold", pace * end_t)


# ---------------------------------------------------------------- 교환 · CLASH (§3.1–3.3)

func _start_clash(p, _sa: float, _sb: float) -> void:
	var a = p.a
	var b = p.b
	_spend(a, 1.0)
	_spend(b, 1.0)
	var pace := clampf(maxf(float(a.attack_speed()), float(b.attack_speed())), 1.0, 2.0)
	a.begin_action(1)
	b.begin_action(1)
	a.gain_mana(10.0)
	b.gain_mana(10.0)
	a.basic_hits += 1
	b.basic_hits += 1
	_anim(a, &"clash", &"windup", pace * EngageRules.CLASH_DUR)
	_anim(b, &"clash", &"windup", pace * EngageRules.CLASH_DUR)
	p.ex = {
		"kind": &"clash", "att": a, "dfn": b, "pace": pace, "t": 0.0,
		"dur": pace * EngageRules.CLASH_DUR,
		"ops": [{"t": pace * CLASH_RES_T, "op": &"resolve"}], "k": 0,
		"sp_a": int(a.sp), "sp_b": int(b.sp), "winner": "",
	}
	p.last = -1
	_s_clash += 1


## 결과 확정. 교환 도중 경직이 들어왔거나 한쪽이 죽었으면 결과 생략(피해·SP 없음).
func _clash_resolve(p) -> void:
	var ex: Dictionary = p.ex
	var a = p.a
	var b = p.b
	if not _alive(a) or not _alive(b) or a.state == &"stagger" or b.state == &"stagger":
		_cut(ex)
		return
	var ka: SkillData = a.basic_skill()
	var kb: SkillData = b.basic_skill()
	var ra := {
		"base": int(ka.base_power), "coin_power": int(ka.coin_power),
		"coins": maxi(1, int(ka.coin_count)), "sp": int(ex["sp_a"]),
		"mult": float(a.compute_power(ka, b, true, false)),
	}
	var rb := {
		"base": int(kb.base_power), "coin_power": int(kb.coin_power),
		"coins": maxi(1, int(kb.coin_count)), "sp": int(ex["sp_b"]),
		"mult": float(b.compute_power(kb, a, true, false)),
	}
	var res: Dictionary = ClashResolver.resolve(ra, rb, rng, 6, "")
	var winner: String = str(res["winner"])
	var left_a := int(res["a_coins_left"])
	var left_b := int(res["b_coins_left"])
	ex["winner"] = winner
	var sink_a := _sinking(a)
	var sink_b := _sinking(b)
	if winner == "draw":
		_s_draw += 1
		_add_clash_sp(a, EngageRules.sp_gain_light(int(ex["sp_a"]), &"draw", sink_a), LimbusTheme.GOLD.darkened(0.4))
		_add_clash_sp(b, EngageRules.sp_gain_light(int(ex["sp_b"]), &"draw", sink_b), LimbusTheme.GOLD.darkened(0.4))
	else:
		var a_wins := winner == "a"
		var w = a if a_wins else b
		var l = b if a_wins else a
		var w_sp := int(ex["sp_a"]) if a_wins else int(ex["sp_b"])
		var l_sp := int(ex["sp_b"]) if a_wins else int(ex["sp_a"])
		var w_left := left_a if a_wins else left_b
		var n_orig := maxi(1, int(w.basic_skill().coin_count))
		_add_clash_sp(w, EngageRules.sp_gain_light(w_sp, &"win", _sinking(w)), LimbusTheme.GOLD)
		if w.has_method("win_burst") and _alive(w):
			w.win_burst()   # 승리 합 라운드: 밝고 큰 스파크 한 번(획 12개, 상한 SPARK_CAP)
		_add_clash_sp(l, EngageRules.sp_gain_light(l_sp, &"lose", _sinking(l)), LimbusTheme.GOLD.darkened(0.4))
		# 진 쪽의 3회째 평타는 다음 착탄 평타로 이월(진동 T1, §3.3 row 7)
		if _tremor_ready(l) and int(l.basic_hits) % 3 == 0:
			_burst_carry[l.get_instance_id()] = true
		# 승자: 남은 코인만큼 타격. 위력 = CLASH_HIT_MULT[n_orig - 1], 키워드 2회(§2.5)
		var burst := _want_burst(w)
		var now := float(ex["t"])
		var new_ops: Array = []
		for i in maxi(0, w_left):
			new_ops.append({
				"t": now + pace_of(ex) * CLASH_HIT_STEP * float(i), "op": &"strike",
				"att": w, "dfn": l, "skill": w.basic_skill(), "heads": null,
				"power": EngageRules.clash_hit_mult(n_orig), "i": i, "n": w_left,
				"kw": EngageRules.KW_MULT_CLASH, "first": false,
				"burst": burst and i == w_left - 1,
				"react": &"hurt" if i == 0 else &"",
			})
		_insert_ops(ex, new_ops)
		ex["winner_unit"] = w
		ex["loser_unit"] = l
	EventBus.clash_resolved.emit({
		"winner": winner, "a": a, "b": b, "coins_a": left_a, "coins_b": left_b,
	})
	fx_event.emit(&"clash", {"winner": winner, "a": a, "b": b})


func pace_of(ex: Dictionary) -> float:
	return float(ex["pace"])


## 남은 교환 타임라인 뒤에 op를 끼운다. 이미 처리된 앞부분(k 미만)은 건드리지 않는다.
func _insert_ops(ex: Dictionary, new_ops: Array) -> void:
	if new_ops.is_empty():
		return
	var ops: Array = ex["ops"]
	var k := int(ex["k"])
	var head: Array = ops.slice(0, k)
	var tail: Array = ops.slice(k)
	tail.append_array(new_ops)
	tail.sort_custom(func(x, y): return float(x["t"]) < float(y["t"]))
	ex["ops"] = head + tail
	var last_t := 0.0
	for op in tail:
		last_t = maxf(last_t, float(op["t"]))
	ex["dur"] = maxf(float(ex["dur"]), last_t + 0.02)


# ---------------------------------------------------------------- 교환 실행

func _step_exchange(p, dt: float) -> void:
	var ex: Dictionary = p.ex
	ex["t"] = float(ex["t"]) + dt
	var ops: Array = ex["ops"]
	while int(ex["k"]) < ops.size() and float(ops[int(ex["k"])]["t"]) <= float(ex["t"]):
		var op: Dictionary = ops[int(ex["k"])]
		ex["k"] = int(ex["k"]) + 1
		if op["op"] == &"strike":
			if not _exec_strike(p, op):
				_cut(ex)
				break
		elif op["op"] == &"resolve":
			_clash_resolve(p)
		if (p.ex as Dictionary).is_empty():
			return
		ops = ex["ops"]
	if int(ex["k"]) >= ops.size() and float(ex["t"]) >= float(ex["dur"]):
		_end_exchange(p)


func _exec_strike(p, op: Dictionary) -> bool:
	var att = op["att"]
	var dfn = op["dfn"]
	if not _alive(att) or not _alive(dfn):
		return false
	if bool(op["first"]):
		dfn.gain_mana(5.0)   # AttackState와 같은 첫 타 마나
	var heads = op["heads"]
	if heads == null:
		heads = att.roll_one()
	if op["react"] != &"":
		_anim(dfn, p.ex["kind"], op["react"], HIT_REACT_DUR)
	_strike(att, dfn, op["skill"], bool(heads), float(op["power"]), int(op["i"]), int(op["n"]), int(op["kw"]))
	if bool(op["burst"]) and _alive(dfn):
		dfn.status.tremor_burst(att)
	fx_event.emit(&"strike", {"attacker": att, "target": dfn, "i": int(op["i"]), "heads": bool(heads)})
	return true


## strike()에 kw_mult 인자가 있으면(CV-3) 넘기고, 없으면 기존 7인자 시그니처로 호출한다.
func _strike(att, dfn, skill: SkillData, heads: bool, power: float, i: int, n: int, kw: int) -> void:
	if _strike_takes_kw(att):
		att.strike(dfn, skill, heads, power, true, i, n, kw)
	else:
		att.strike(dfn, skill, heads, power, true, i, n)


func _strike_takes_kw(att) -> bool:
	if _strike_argc < 0:
		_strike_argc = 0
		for m in att.get_method_list():
			if String(m.get("name", "")) == "strike":
				_strike_argc = (m.get("args", []) as Array).size()
				break
	return _strike_argc >= 8


func _cut(ex: Dictionary) -> void:
	ex["k"] = (ex["ops"] as Array).size()
	ex["dur"] = float(ex["t"])


func _end_exchange(p) -> void:
	var ex: Dictionary = p.ex
	var pace := float(ex["pace"])
	p.ex = {}
	p.gap = EngageRules.GAP / pace
	p.exchanges = int(p.exchanges) + 1
	_s_exch += 1
	EventBus.exchange_resolved.emit({
		"kind": ex["kind"], "pair": p.key, "attacker": ex["att"], "defender": ex["dfn"],
		"winner": ex.get("winner", ""), "t": float(p.age),
	})


func _add_clash_sp(x, gain: int, color: Color) -> void:
	if gain == 0 or not _alive(x):
		return
	if board != null:
		var mods = board.get("modifiers")
		if mods is Dictionary and bool(mods.get("sp_freeze", false)):
			return   # 디버그: DPS 중립 검증 때 SP를 고정(§6.1)
	x.add_sp(gain)
	_s_sp[int(x.team)] += gain
	if board != null and board.has_method("popup_unit") and x.has_method("popup_anchor"):
		board.popup_unit(x, x.popup_anchor(), "SP +", gain, color)
	fx_event.emit(&"sp", {"unit": x, "gain": gain})


# ---------------------------------------------------------------- 진동 · 키워드 보조

func _tremor_ready(att) -> bool:
	return att.syn != null and int(att.syn.kw(Enums.Keyword.TREMOR)) >= 1 and bool(att._has_kw(Enums.Keyword.TREMOR))


## 이번 평타의 마지막 코인 뒤 진동 폭발 여부. 이월이 있으면 소비한다(AttackState의 3회째 규칙과 같다).
func _want_burst(att) -> bool:
	var iid: int = att.get_instance_id()
	var ready := _tremor_ready(att)
	if _burst_carry.has(iid):
		_burst_carry.erase(iid)
		return ready
	return ready and int(att.basic_hits) % 3 == 0


func _sinking(x) -> bool:
	return x.status != null and int(x.status.get_potency(Enums.Keyword.SINKING)) > 0


func _anim(x, kind: StringName, phase: StringName, dur: float) -> void:
	if _alive(x) and x.has_method("play_exchange_anim"):
		x.play_exchange_anim(kind, phase, dur)


# ---------------------------------------------------------------- 공용 보조

## 짝짓기 자격(CLASH_V3 §1.2 조건 1): 대기(idle) 상태이고 쌍이 없어야 한다. 평타 도중에는 끊지 않는다.
func _eligible(x) -> bool:
	return _alive(x) and not bool(x.is_passing()) and x.state == &"idle" and pair_of(x) == null


## 짝짓기 대기 판정(Unit.decide가 쿨다운이 끝났을 때 묻는다). 상호 조준한 근접 적이 쌍이 없고 쌍이 성립할 수 있으면
## 평타 대신 idle로 기다린다. 평타 경계(공격 끝 → idle)에서 양쪽이 idle이 되면 다음 스텝 _form_pairs가 쌍을 만든다.
## 스킨 유닛은 평타 길이가 쿨다운과 같아 idle 틈이 없으므로 이 대기가 필요하다(실측: 1v1 쌍 성립 1.72 s → 대기 없이는 끝나지 않음).
func should_wait_for_pair(u) -> bool:
	if not enabled or not _alive(u) or pair_of(u) != null:
		return false
	var v = u.target
	if not _alive(v) or v.team == u.team or pair_of(v) != null or v.target != u:
		return false
	if not (v.state in [&"idle", &"attack"]):
		return false
	var d := BoardGrid.chebyshev(u.cell, v.cell)
	if d < 1 or d > mini(int(u.attack_range), 2) or d > int(v.attack_range):
		return false
	return EngageRules.engage_kind(u.cell, v.cell) != &""


func _alive(x) -> bool:
	return is_instance_valid(x) and bool(x.alive)


func _spawn_order() -> Array:
	var out: Array = []
	for u in board.all_units:
		if _alive(u):
			out.append(u)
	return out


func _ensure_state(x) -> void:
	if x.machine != null and not x.machine.states.has(&"engage"):
		x.machine.add(&"engage", EngageState.new(x, x.machine))


func _pair_key(u, v) -> String:
	var ia: int = u.get_instance_id()
	var ib: int = v.get_instance_id()
	return "%d:%d" % [mini(ia, ib), maxi(ia, ib)]
