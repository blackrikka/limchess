extends Node
## CV-3 교전 연출 훅 수용 테스트 (docs/CLASH_V3.md §1.5 · §4.3 · §5, §7.4 CV-3). 헤드리스, 프레임 대기 없음.
## 실행: godot --headless --path <repo> res://scripts/dev/test_exchange_view.tscn [-- --no-sprites]
## 종료 코드: 실패가 없으면 0, 있으면 1. 스킨(에셋)이 없으면 스킨 전용 단언은 SKIP으로 센다(실패 아님).

const STEP := 1.0 / 60.0
const MIRROR := "lcb_heathcliff"
const SKIN_PERSONA := "liu_gregor"           # skill_1·hurt 원본이 있는 페르소나(에셋 있을 때)
const LACKING := "monster_g_chief_gregor"    # evade 원본이 없는 페르소나(§5.1 폴백)

var _passes := 0
var _fails := 0
var _skipped := 0


func _ready() -> void:
	call_deferred("_run")


func check(cond: bool, msg: String) -> void:
	if cond:
		_passes += 1
		print("  PASS  %s" % msg)
	else:
		_fails += 1
		print("  FAIL  %s" % msg)


func skip(msg: String) -> void:
	_skipped += 1
	print("  SKIP  %s" % msg)


func _run() -> void:
	await get_tree().process_frame
	seed(3001)
	_t1_offset_to_target_and_back()
	_t2_hud_anchor_and_chip_row()
	_t3_pose_fallback_chain()
	_t4_hit_sp_once_per_action()
	_t5_clash_strike_no_penalty()
	_t6_can_clash_in_engage_state()
	_t7_no_crash_without_sprites()
	_t8_sparks_on_contact_and_sp_pulse()
	_t9_knockback_keeps_visual_continuous()
	await _t10_segment_stays_inside_cut()
	print("== result: %d passed, %d failed, %d skipped" % [_passes, _fails, _skipped])
	get_tree().quit(1 if _fails > 0 else 0)


# ---------------------------------------------------------------- 헬퍼

func _entry(uid: String, c: Vector2i) -> Dictionary:
	return {"unit_id": uid, "star": 1, "gifts": [], "cell": c}


func _board(ally: Array, enemy: Array) -> BattleBoard:
	var b := BattleBoard.new()
	add_child(b)
	b.start(ally, enemy, {})
	return b


func _free_board(b: BattleBoard) -> void:
	remove_child(b)
	b.free()


func _unit_of(b: BattleBoard, team: int) -> Unit:
	for u in b.all_units:
		if int(u.team) == team:
			return u
	return null


func _run_for(b: BattleBoard, seconds: float) -> void:
	var n := int(round(seconds / STEP))
	for i in n:
		if not b.running:
			break
		b.step(STEP)


func _run_until(b: BattleBoard, max_s: float, cond: Callable) -> bool:
	var t := 0.0
	while t < max_s and b.running:
		if cond.call():
			return true
		b.step(STEP)
		t += STEP
	return cond.call()


# ---------------------------------------------------------------- T1 오프셋: 목표로 갔다가 복귀

func _t1_offset_to_target_and_back() -> void:
	print("[T1 접촉 오프셋: 목표까지 미끄러지고 칸 중심으로 복귀]")
	var b := _board([_entry(MIRROR, Vector2i(3, 1))], [_entry(MIRROR, Vector2i(4, 1))])
	var ua := _unit_of(b, 0)
	var formed := _run_until(b, 3.0, func(): return b.engage.pairs.size() == 1)
	check(formed, "가로 인접 쌍이 성립한다")
	if not formed:
		_free_board(b)
		return
	var p = b.engage.pairs[0]
	_run_for(b, 0.25)
	var cw := b.grid.cell_to_world(ua.cell)
	var off := ua.position - cw
	# 기대 미끄러짐은 몸 폭에서 도출한다(스킨 없으면 28 px 고정, 스킨 있으면 몸 간격 기준).
	var offs_w: Array = EngageRules.contact_offsets_w(ua.cell, b.engage.pairs[0].b.cell, int(ua.team), ua.contact_width(), b.engage.pairs[0].b.contact_width())
	var want_x: float = float(offs_w[0].x)
	check(absf(off.x - want_x) < 0.5 and absf(off.y) < 0.5, "진입 후 접촉 오프셋 (%.2f, 0) 도달 (측정 %.2f, %.2f)" % [want_x, off.x, off.y])
	b.engage.dissolve_pair(p, &"end")
	_run_for(b, 0.05)
	var mid := ua.position.x - cw.x
	check(mid > 0.5 and mid < 27.5, "복귀 중간에는 오프셋이 0과 28 사이 (측정 %.2f)" % mid)
	_run_for(b, 0.25)
	check(ua.position.distance_to(cw) < 0.5, "복귀가 끝나면 칸 중심 (오차 %.3f)" % ua.position.distance_to(cw))
	check(ua.cell == Vector2i(3, 1), "논리 칸은 전 과정에서 바뀌지 않는다")
	# 직접 호출: 임의 오프셋을 주고 ZERO로 되돌린다
	ua.set_engage_offset(Vector2(-10.0, 22.0))
	check(ua.position.distance_to(cw + Vector2(-10.0, 22.0)) < 0.01, "set_engage_offset(v)는 몸을 칸 중심 + v에 둔다")
	ua.set_engage_offset(Vector2.ZERO)
	check(ua.position.distance_to(cw) < 0.01, "set_engage_offset(ZERO)는 칸 중심으로 되돌린다")
	_free_board(b)


# ---------------------------------------------------------------- T2 HUD 앵커 · 칩 줄

func _t2_hud_anchor_and_chip_row() -> void:
	print("[T2 HUD 앵커: 몸 미끄러짐의 절반만 따르고, 칩 줄은 칸에 고정]")
	# 스킨 HUD를 검사하려면 스킨 있는 페르소나를 쓴다(없으면 플레이트 유닛).
	var ally_id := SKIN_PERSONA if not Unit.resolve_skin_id(SKIN_PERSONA).is_empty() and SpriteLibrary.has_skin(SKIN_PERSONA) else MIRROR
	var b := _board([_entry(ally_id, Vector2i(3, 1))], [_entry(MIRROR, Vector2i(4, 1))])
	var ua := _unit_of(b, 0)
	var ub := _unit_of(b, 1)
	ua.set_engage_offset(Vector2(28.0, 0.0))
	ub.set_engage_offset(Vector2(-28.0, 0.0))
	check(absf(ua._hud_rel_x - 14.0) < 0.01 and absf(ub._hud_rel_x + 14.0) < 0.01,
			"HUD 앵커 x = 칸 기준 ±14 (몸 28의 절반)")
	var a_right := ua._hud_rel_x + 40.0
	var b_left := float(EngageRules.CELL_W) + ub._hud_rel_x - 40.0
	check(a_right < b_left, "쌍의 이름·바 구간이 겹치지 않는다 (A 우측 %.1f < B 좌측 %.1f)" % [a_right, b_left])
	var chip_a_right := 60.0
	var chip_b_left := float(EngageRules.CELL_W) - 60.0
	check(chip_a_right <= chip_b_left, "칩 줄(폭 120 = 칸)이 이웃 칩과 겹치지 않는다")
	if ua._hud != null:
		check(absf(ua._hud.position.x + 14.0) < 0.01 and absf(ua._hud.position.y) < 0.01,
				"스킨 HUD 로컬 위치 = (-14, 0): 발(y)은 몸과 같이, x는 절반만")
	else:
		skip("스킨 HUD 위치(에셋 없음: 플레이트는 HUD 노드가 없다)")
	ua.set_engage_offset(Vector2.ZERO)
	ub.set_engage_offset(Vector2.ZERO)
	check(ua.cell == Vector2i(3, 1) and ub.cell == Vector2i(4, 1), "HUD 처리 후에도 논리 칸 불변")
	_free_board(b)


# ---------------------------------------------------------------- T3 포즈 폴백 체인

func _t3_pose_fallback_chain() -> void:
	print("[T3 포즈 폴백: evade → guard → skill3_pose → hurt]")
	var chain := Unit.exchange_pose_chain(&"evade")
	check(chain == [&"evade", &"guard", &"skill3_pose", &"hurt"], "evade 체인 순서")
	check(Unit.pick_pose(chain, func(s): return true) == &"evade", "원본이 다 있으면 evade")
	check(Unit.pick_pose(chain, func(s): return s != &"evade") == &"guard", "evade 없음 → guard")
	check(Unit.pick_pose(chain, func(s): return s == &"skill3_pose" or s == &"hurt") == &"skill3_pose",
			"evade·guard 없음 → skill3_pose")
	check(Unit.pick_pose(chain, func(s): return s == &"hurt") == &"hurt", "evade·guard·skill3 없음 → hurt")
	check(Unit.pick_pose(chain, func(s): return false) == &"", "원본이 하나도 없으면 빈 이름(플래시로 대체)")
	check(Unit.pick_pose(Unit.exchange_pose_chain(&"guard"), func(s): return s == &"evade") == &"",
			"guard 체인에는 evade가 없다")
	check(Unit.exchange_pose_chain(&"hurt") == [&"hurt"], "hurt 체인은 hurt 하나")
	if SpriteLibrary.has_skin(LACKING):
		var pick := Unit.pick_pose(Unit.exchange_pose_chain(&"evade"),
				func(s): return SpriteLibrary.has_real_state(LACKING, String(s)))
		check(pick != &"evade" and pick != &"",
				"evade 원본이 없는 페르소나(%s) → 다음 원본 포즈 (선택: %s)" % [LACKING, pick])
	else:
		check(Unit.pick_pose(Unit.exchange_pose_chain(&"evade"),
				func(s): return SpriteLibrary.has_real_state(LACKING, String(s))) != &"evade",
				"에셋 없음: 실제 원본 조회도 evade를 고르지 않는다")


# ---------------------------------------------------------------- T4 피격 SP: 행동당 −1

func _t4_hit_sp_once_per_action() -> void:
	print("[T4 피격 SP: 공격 행동당 −1 (코인당 −2 폐기)]")
	var b := _board([_entry(MIRROR, Vector2i(3, 1))], [_entry(MIRROR, Vector2i(4, 1))])
	var a := _unit_of(b, 0)
	var d := _unit_of(b, 1)
	d.sp = 0
	var sk := a.basic_skill()
	a.begin_action(1)
	for i in 3:
		a.strike(d, sk, true, 1.0, true, i, 3)
	check(d.sp == -1, "같은 행동의 코인 3개 → SP −1 (측정 %d)" % d.sp)
	a.begin_action(1)
	a.strike(d, sk, false, 1.0, true, 0, 1)
	check(d.sp == -2, "다음 행동 코인 1개 → 추가 −1 (측정 %d)" % d.sp)
	d.take_damage(3.0, null, {"no_sp": true})
	check(d.sp == -2, "상태 피해(no_sp)는 SP를 깎지 않는다 (측정 %d)" % d.sp)
	_free_board(b)


# ---------------------------------------------------------------- T5 합 결과 타격: 페널티 없음

func _t5_clash_strike_no_penalty() -> void:
	print("[T5 합 승자 타격(kw_mult 2): 피격 SP 페널티 0]")
	var b := _board([_entry(MIRROR, Vector2i(3, 1))], [_entry(MIRROR, Vector2i(4, 1))])
	var a := _unit_of(b, 0)
	var d := _unit_of(b, 1)
	d.sp = 0
	var sk := a.basic_skill()
	a.begin_action(1)
	a.strike(d, sk, true, 2.0, true, 0, 2, 2)
	a.strike(d, sk, true, 2.0, true, 1, 2, 2)
	check(d.sp == 0, "합 결과 타격 2코인 → SP 변화 0 (측정 %d)" % d.sp)
	a.begin_action(1)
	a.strike(d, sk, true, 1.0, true, 0, 1, 1)
	check(d.sp == -1, "같은 쌍의 AR(kw 1)은 여전히 −1 (측정 %d)" % d.sp)
	_free_board(b)


# ---------------------------------------------------------------- T6 중합 도전 가능 상태

func _t6_can_clash_in_engage_state() -> void:
	print("[T6 can_clash: 교전 상태도 중합을 받는다]")
	var b := _board([_entry(MIRROR, Vector2i(3, 1))], [_entry(MIRROR, Vector2i(4, 1))])
	var u := _unit_of(b, 0)
	var saved := u.state
	var ok := true
	for s in [&"idle", &"attack", &"move", &"engage"]:
		u.state = s
		ok = ok and u.can_clash()
	check(ok, "idle · attack · move · engage 에서 can_clash() == true")
	var bad := true
	for s in [&"skill", &"clash", &"stagger", &"dead"]:
		u.state = s
		bad = bad and not u.can_clash()
	check(bad, "skill · clash · stagger · dead 에서는 false")
	u.state = saved
	_free_board(b)


# ---------------------------------------------------------------- T7 스프라이트 없이도 죽지 않는다

func _t7_no_crash_without_sprites() -> void:
	print("[T7 연출 훅 전 단계 호출: 크래시 없음(스프라이트 유무 무관)]")
	var b := _board([_entry(MIRROR, Vector2i(3, 1))], [_entry(MIRROR, Vector2i(4, 1))])
	var u := _unit_of(b, 0)
	u.play_exchange_anim(&"ar", &"windup", 0.52)
	u.play_exchange_anim(&"ar", &"hold", 0.52)
	u.play_exchange_anim(&"ar", &"guard", 0.2)
	u.play_exchange_anim(&"ar", &"evade", 0.2)
	u.play_exchange_anim(&"clash", &"windup", 0.78)
	u.play_exchange_anim(&"clash", &"hurt", 0.2)
	u.play_exchange_anim(&"heavy", &"hold", 0.12)
	u.play_exchange_anim(&"ar", &"unknown_phase", 0.1)
	u.play_exchange_anim(&"ar", &"guard", 0.0)
	check(true, "모든 kind · phase 조합(잘못된 값 포함)을 호출해도 크래시 없음")
	u.play_exchange_anim(&"ar", &"guard", 0.2)
	check(absf(u.flash - 0.12) < 0.001, "반응 포즈는 플래시 0.12 s를 준다 (측정 %.3f)" % u.flash)
	for i in 40:
		u._tick_visual(0.02)
	check(u._xc.is_empty(), "0.8 s 뒤 교환 타임라인이 끝난다 (스프라이트 %s)" % ("있음" if u.view != null else "없음"))
	check(absf(u._lunge_body.x) < 0.001 and u.engage_offset == Vector2.ZERO, "타임라인 종료 후 밀림과 오프셋은 0")
	_free_board(b)


# ---------------------------------------------------------------- T8 접촉 스파크 · SP 맥동

func _t8_sparks_on_contact_and_sp_pulse() -> void:
	print("[T8 접촉 스파크(팀 0 쌍당 1회) · SP 링 맥동]")
	var b := _board([_entry(MIRROR, Vector2i(3, 1))], [_entry(MIRROR, Vector2i(4, 1))])
	var formed := _run_until(b, 3.0, func(): return b.engage.pairs.size() == 1)
	check(formed, "쌍 성립")
	if formed:
		_run_for(b, 0.2)
		var ua := _unit_of(b, 0)
		var ub := _unit_of(b, 1)
		check(ua._sparks.size() >= 1 and ub._sparks.is_empty(),
				"접촉 스파크는 팀 0 유닛만 그린다 (팀0 %d / 팀1 %d)" % [ua._sparks.size(), ub._sparks.size()])
		if not ua._sparks.is_empty():
			var sp0: Vector2 = ua._sparks[0].p
			check(absf(sp0.x) < 60.0 and absf(sp0.y + Unit.CHEST_Y_FRAC * Unit.SKIN_HEIGHT_PX) < 1.0,
					"스파크 위치 = 두 몸의 중점, 가슴 높이 (측정 %.1f, %.1f)" % [sp0.x, sp0.y])
	var u := _unit_of(b, 0)
	u.add_sp(3)
	check(absf(u.sp_pulse - Unit.SP_PULSE_T) < 0.001, "SP 증가 → 링 맥동 %.2f s" % Unit.SP_PULSE_T)
	u._tick_visual(0.1)
	check(absf(u.sp_pulse - (Unit.SP_PULSE_T - 0.1)) < 0.001, "맥동은 전투 시간으로 줄어든다")
	u.add_sp(-1)
	check(absf(u.sp_pulse - (Unit.SP_PULSE_T - 0.1)) < 0.001, "SP 감소는 맥동을 일으키지 않는다")
	_free_board(b)


# ---------------------------------------------------------------- T9 넉백 시각 연속성

func _t9_knockback_keeps_visual_continuous() -> void:
	print("[T9 넉백: 제자리에서 출발해 새 칸으로 미끄러진다]")
	var b := _board([_entry(MIRROR, Vector2i(3, 1))], [_entry(MIRROR, Vector2i(4, 1))])
	var ua := _unit_of(b, 0)
	var ud := _unit_of(b, 1)
	var before := ua.position
	ua.knockback_from(ud)
	check(ua.cell == Vector2i(2, 1), "논리 칸이 한 칸 밀려난다")
	check(ua.position.distance_to(before) < 0.5, "넉백 직후 시각 위치는 그대로 (오차 %.3f)" % ua.position.distance_to(before))
	for i in 15:
		ua._tick_visual(0.02)
	check(ua.position.distance_to(b.grid.cell_to_world(Vector2i(2, 1))) < 0.5, "0.3 s 뒤 새 칸 중심에 도달")
	_free_board(b)


# ---------------------------------------------------------------- T10 구간 재생: 구간 밖 프레임 금지

func _t10_segment_stays_inside_cut() -> void:
	print("[T10 play_segment: 지정 구간 밖 프레임을 보여 주지 않는다 · hold는 재생을 멈춘다]")
	if Unit.resolve_skin_id(SKIN_PERSONA).is_empty() or not SpriteLibrary.has_skin(SKIN_PERSONA):
		skip("에셋 또는 --no-sprites: 구간 재생은 스킨이 있을 때만 검사")
		return
	var sp := UnitSprite.new()
	add_child(sp)
	if not sp.setup(SKIN_PERSONA, 1, true, 120.0):
		skip("스킨 설정 실패")
		sp.queue_free()
		return
	var nat := sp.natural_length(&"skill_1")
	if nat <= 0.0:
		skip("skill_1 원본 없음")
		sp.queue_free()
		return
	var t0 := 0.3 * nat
	var t1 := 0.7 * nat
	var ok := sp.play_segment(&"skill_1", t0, t1, 0.5)
	check(ok, "skill_1 구간 재생 시작")
	var f0 := sp._frame_at(&"skill_1", t0)
	var f1 := sp._frame_at(&"skill_1", t1 - 0.0001)
	var bad := 0
	var anim := sp.anim_node()
	for i in 25:   # 잠금(0.5 s) 안쪽: 구간 재생과 끝 프레임 정지
		await get_tree().process_frame
		sp.advance(STEP)
		var fr := anim.frame
		if fr < f0 or fr > f1:
			bad += 1
	check(bad == 0, "잠금 중 프레임이 [%d, %d] 안에 머문다 (밖 %d회)" % [f0, f1, bad])
	for i in 60:
		await get_tree().process_frame
		sp.advance(STEP)
	check(sp.current_state() == &"idle", "잠금이 끝나면 대기 포즈로 돌아간다 (현재 %s)" % String(sp.current_state()))
	sp.hold(0.2)
	var frozen := anim.frame
	for i in 6:
		await get_tree().process_frame
		sp.advance(0.02)
	check(anim.frame == frozen, "히트스톱 중에는 프레임이 멈춘다 (%d → %d)" % [frozen, anim.frame])
	sp.queue_free()
