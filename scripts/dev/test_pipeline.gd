extends Node
## WP-B 유닛 전투 파이프라인 수용 테스트 (KEYWORD_DESIGN §10.2). 실제 BattleBoard 1v1/2v1 사용, BattleBoard.step으로 진행.
## 실행: godot --headless --path /home/user/limchess res://scripts/dev/test_pipeline.tscn
## 종료 코드: 실패가 없으면 0, 있으면 1.

var _passes := 0
var _fails := 0


func _ready() -> void:
	call_deferred("_run")


func check(cond: bool, msg: String) -> void:
	if cond:
		_passes += 1
		print("  PASS  %s" % msg)
	else:
		_fails += 1
		print("  FAIL  %s" % msg)


func _near(a: float, b: float, eps := 0.001) -> bool:
	return absf(a - b) <= eps


func _run() -> void:
	await get_tree().process_frame
	print("== test_pipeline start")
	Engine.time_scale = 1.0
	_t1_burn_tick_keeps_sp_and_coin_hits_it()
	_t2_shield_absorbs()
	_t3_stun_immunity()
	_t4_clash_charge_only_winner_consumes()
	_t5_stagger_forces_heads()
	_t6_poise_crit_rate()
	_t7_dealt_matches_hp_lost()
	_t8_burn_potency_capped_for_30s()
	_t9_tremor_gauge_stuns()
	Engine.time_scale = 1.0
	print("== result: %d passed, %d failed" % [_passes, _fails])
	get_tree().quit(1 if _fails > 0 else 0)


# ---------------------------------------------------------------- 헬퍼

func _setup_entry(uid: String, cell: Vector2i) -> Dictionary:
	return {"unit_id": uid, "star": 1, "gifts": [], "cell": cell}


## 1v1 보드(실제 BattleBoard). 프레임 처리에 맡기지 않고 테스트가 직접 step/tick을 호출한다.
func _board(player: Array, enemy: Array, mods: Dictionary = {}) -> BattleBoard:
	var b := BattleBoard.new()
	get_tree().root.add_child(b)
	b.set_process(false)
	b.start(player, enemy, mods)
	return b


func _skill(base: int, coin: int, count: int = 1) -> SkillData:
	var s := SkillData.new()
	s.base_power = base
	s.coin_power = coin
	s.coin_count = count
	return s


func _free_board(b: BattleBoard) -> void:
	Engine.time_scale = 1.0
	b.running = false
	b.queue_free()


# ---------------------------------------------------------------- 1. 상태 피해는 SP를 깎지 않고, 코인 피해는 SP −2

func _t1_burn_tick_keeps_sp_and_coin_hits_it() -> void:
	print("[1 status damage keeps SP, coin costs 1 per action (CLASH_V3 §4.3)]")
	var b := _board([_setup_entry("lcb_meursault", Vector2i(1, 1))], [_setup_entry("lcb_donquixote", Vector2i(6, 1))])
	var a: Unit = b.units[0]
	var d: Unit = b.units[1]
	d.sp = 0
	d.status.apply(Enums.Keyword.BURN, 3, 2, a)
	var hp0 := d.hp
	d.status.tick(1.0)
	check(d.sp == 0, "burn tick leaves target SP unchanged (sp %d)" % d.sp)
	check(d.hp < hp0, "burn tick dealt damage (hp %.2f -> %.2f)" % [hp0, d.hp])
	a.strike(d, _skill(3, 3), true, 1.0, true)
	check(d.sp == -1, "coin hit costs target 1 SP per attack action, CLASH_V3 §4.3 (sp %d)" % d.sp)
	a.strike(d, _skill(3, 3), true, 1.0, true, 1, 2)
	check(d.sp == -1, "second coin of the same action costs no extra SP (sp %d)" % d.sp)
	_free_board(b)


# ---------------------------------------------------------------- 2. 보호막

func _t2_shield_absorbs() -> void:
	print("[2 shield absorbs damage]")
	var b := _board([_setup_entry("lcb_meursault", Vector2i(1, 1))], [_setup_entry("lcb_donquixote", Vector2i(6, 1))])
	var a: Unit = b.units[0]
	var d: Unit = b.units[1]
	d.add_shield(100.0, 5.0)
	var hp0 := d.hp
	d.take_damage(60.0, a, {"coin": true})
	check(_near(d.hp, hp0), "shield 100 absorbs 60: hp unchanged (%.2f -> %.2f)" % [hp0, d.hp])
	check(_near(d.shield, 40.0), "shield left 40 (got %.2f)" % d.shield)
	_free_board(b)


# ---------------------------------------------------------------- 3. 흐트러짐 면역

func _t3_stun_immunity() -> void:
	print("[3 stun + 4s immunity]")
	var b := _board([_setup_entry("lcb_meursault", Vector2i(1, 1))], [_setup_entry("lcb_donquixote", Vector2i(6, 1))])
	var a: Unit = b.units[0]
	var d: Unit = b.units[1]
	check(d.stun(1.2, a), "first stun succeeds")
	check(d.is_stunned(), "unit is in stagger after stun")
	check(not d.stun(1.2, a), "second stun during immunity is refused")
	d.tick(3.0)
	check(not d.stun(1.2, a), "stun still refused at 3.0s")
	d.tick(1.0)
	check(d.stun(1.2, a), "stun allowed again after 4.0s")
	_free_board(b)


# ---------------------------------------------------------------- 4. 합: 충전은 승자만 소모

func _t4_clash_charge_only_winner_consumes() -> void:
	print("[4 clash: winner consumes charge, power x1.30 (T0)]")
	var b := _board([_setup_entry("lcb_meursault", Vector2i(2, 1))], [_setup_entry("lcb_donquixote", Vector2i(3, 1))])
	var a: Unit = b.units[0]
	var d: Unit = b.units[1]
	a.status.apply(Enums.Keyword.CHARGE, 10, 0)
	d.status.apply(Enums.Keyword.CHARGE, 10, 0)
	check(a.status.charge() == 10, "caster has charge 10 before clash")
	# 합 조건: 대상 마나 ≥ 75%, 대상이 시전자를 겨눔, 시전자 스킬 상태.
	d.mana = d.max_mana
	d.target = a
	a.target = d
	a.mana = a.max_mana
	a.machine.change(&"skill")
	a.machine.update(0.0)
	check(b.clash.active, "clash started from skill request")
	# 승패를 결정적으로 만든다(총합 강제). 승자 = a.
	b.clash._sum_a = 1000.0
	b.clash._sum_b = 0.0
	var guard := 0
	while b.clash.active and guard < 200:
		b.step(1.0 / 30.0)
		guard += 1
	check(not b.clash.active, "clash resolved")
	check(a.status.charge() == 0, "winner consumed charge (left %d)" % a.status.charge())
	check(d.status.charge() == 10, "loser keeps charge 10 (left %d)" % d.status.charge())
	check(a.machine.current_name == &"skill", "winner entered skill state")
	var st: SkillState = a.machine.current as SkillState
	check(st != null and _near(st._power, 1.30, 0.0001), "winner skill power 1.30 (got %s)" % str(st._power if st != null else -1.0))
	_free_board(b)


# ---------------------------------------------------------------- 5. 경직 대상 코인은 전부 앞면

func _t5_stagger_forces_heads() -> void:
	print("[5 staggered target: every coin heads]")
	seed(777)
	var b := _board([_setup_entry("lcb_meursault", Vector2i(1, 1))], [_setup_entry("lcb_donquixote", Vector2i(6, 1))])
	var a: Unit = b.units[0]
	var d: Unit = b.units[1]
	d.machine.change(&"stagger")
	var sk := _skill(5, 3)
	var ok := true
	var expected := (5.0 + 3.0) * a.current_atk() / 50.0 * 1.25   # 앞면 + 경직 취약 ×1.25
	for i in 50:
		d.hp = d.max_hp
		var before := d.hp
		a.strike(d, sk, false, 1.0, false)
		if not _near(before - d.hp, expected, 0.01):
			ok = false
	check(ok, "50 coins at stagger target all deal heads damage %.3f" % expected)
	_free_board(b)


# ---------------------------------------------------------------- 6. 호흡 p10 → 치명률 35~45%

func _t6_poise_crit_rate() -> void:
	print("[6 poise p10 crit rate over 1000 coins]")
	seed(1000)
	var b := _board([_setup_entry("lcb_meursault", Vector2i(1, 1))], [_setup_entry("lcb_donquixote", Vector2i(6, 1))])
	var a: Unit = b.units[0]
	var d: Unit = b.units[1]
	var crits := [0]
	var on_crit := func(_att, _tgt, _dmg) -> void:
		crits[0] += 1
	EventBus.crit_landed.connect(on_crit)
	var sk := _skill(3, 3)
	for i in 1000:
		a.status.clear(Enums.Keyword.POISE)
		a.status.apply(Enums.Keyword.POISE, 10, 10)
		d.hp = d.max_hp
		a.strike(d, sk, randf() < 0.5, 1.0, false)
	EventBus.crit_landed.disconnect(on_crit)
	var rate: float = float(crits[0]) / 1000.0
	check(rate >= 0.35 and rate <= 0.45, "crit rate in [35%%, 45%%] (got %.1f%%)" % (rate * 100.0))
	_free_board(b)


# ---------------------------------------------------------------- 7. Σ dealt == 상대 팀 잃은 HP

func _t7_dealt_matches_hp_lost() -> void:
	print("[7 sum of dealt == enemy HP lost after battle]")
	seed(4242)
	var ps := [_setup_entry("liu_gregor", Vector2i(1, 0)), _setup_entry("otis_barber", Vector2i(1, 2))]
	var es := [_setup_entry("lcb_meursault", Vector2i(6, 1))]
	var b := _board(ps, es, {})
	var team0: Array = b.units.filter(func(u): return u.team == 0)
	var team1: Array = b.units.filter(func(u): return u.team == 1)
	var steps := 0
	while b.is_active() and b.elapsed < 90.0 and steps < 20000:
		b.step(1.0 / 30.0)
		steps += 1
	var dealt := 0.0
	for u in team0:
		for v in u.dealt.values():
			dealt += float(v)
	var lost := 0.0
	for e in team1:
		lost += float(e.max_hp) - float(e.hp)
	check(lost > 0.0, "enemy lost HP during battle (%.2f)" % lost)
	check(absf(dealt - lost) <= maxf(0.01 * lost, 0.5), "dealt %.2f matches enemy HP lost %.2f (±1%%)" % [dealt, lost])
	_free_board(b)


# ---------------------------------------------------------------- 8. 화상 p 상한 (30초)

func _t8_burn_potency_capped_for_30s() -> void:
	print("[8 burn potency never exceeds cap over 30s]")
	seed(99)
	var ps := [_setup_entry("liu_gregor", Vector2i(1, 0)), _setup_entry("liu_ishmael", Vector2i(1, 2))]
	var es := [_setup_entry("lcb_meursault", Vector2i(6, 1)), _setup_entry("lcb_donquixote", Vector2i(6, 2))]
	var b := _board(ps, es, {})
	# 전투가 30초 안에 끝나지 않도록 체력을 크게 올린다(상태 피해 누적 관찰용).
	for u in b.units:
		u.max_hp = 99999.0
		u.hp = 99999.0
	var mx := [0, 0]   # [max p, max c] (람다는 값으로 캡처하므로 배열 사용)
	var over := [0]
	b.tick_hook = func() -> void:
		for u in b.units:
			if not is_instance_valid(u) or not u.alive:
				continue
			var p: int = u.status.get_potency(Enums.Keyword.BURN)
			var c: int = u.status.get_count(Enums.Keyword.BURN)
			mx[0] = maxi(mx[0], p)
			mx[1] = maxi(mx[1], c)
			if p > 15 or c > 10:
				over[0] += 1
	var steps := 0
	while b.elapsed < 30.0 and b.running and steps < 5000:
		b.step(1.0 / 30.0)
		steps += 1
	b.tick_hook = Callable()
	check(mx[0] > 0, "burn was applied during the 30s battle (max p %d)" % mx[0])
	check(over[0] == 0, "burn p <= 15 and c <= 10 at every tick (max p %d, max c %d, violations %d)" % [mx[0], mx[1], over[0]])
	check(b.elapsed >= 30.0 or not b.running, "battle ran through 30s (elapsed %.1f)" % b.elapsed)
	_free_board(b)


# ---------------------------------------------------------------- 9. 진동 게이지 → 흐트러짐

func _t9_tremor_gauge_stuns() -> void:
	print("[9 tremor gauge reaches 1.0 -> stun, reset]")
	var b := _board([_setup_entry("lcb_meursault", Vector2i(1, 1))], [_setup_entry("lcb_donquixote", Vector2i(6, 1))])
	var d: Unit = b.units[1]
	d.add_tremor_gauge(0.6)
	check(_near(d.tremor_gauge, 0.6), "gauge 0.6 after first add")
	check(not d.is_stunned(), "no stun below 1.0")
	d.add_tremor_gauge(0.5)
	check(d.is_stunned(), "gauge >= 1.0 stuns the unit")
	check(_near(d.tremor_gauge, 0.0), "gauge reset to 0 after stun (got %.3f)" % d.tremor_gauge)
	_free_board(b)
