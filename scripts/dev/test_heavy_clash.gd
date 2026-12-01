extends Node
## CV-4 수용 테스트 (docs/CLASH_V3.md §7.4 CV-4): 중합 재작성(ClashManager, 쌍 국소·비차단·SP 규칙·제약).
## 실행: godot --headless --path /home/user/limchess res://scripts/dev/test_heavy_clash.tscn
## 종료 코드: 실패가 없으면 0, 있으면 1. 보드 단위 비차단 확인(T8)은 CV-2 보드 훅 전까지 정보 출력만 한다.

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


func _run() -> void:
	await get_tree().process_frame
	print("== test_heavy_clash start")
	Engine.time_scale = 1.0
	_t1_pair_local_no_global_slowmo()
	_t2_result_sp_hp_mana_and_coins_left()
	_t3_seeded_duel_is_deterministic()
	_t4_forced_winner_consumes_charge()
	_t5_abort_on_death_and_stagger()
	_t6_max_active_and_cooldowns()
	_t7_timeline_bounds_and_events()
	_t8_board_level_nonblocking()
	_t9_source_has_no_global_slowmo()
	Engine.time_scale = 1.0
	print("== result: %d passed, %d failed" % [_passes, _fails])
	get_tree().quit(1 if _fails > 0 else 0)


# ---------------------------------------------------------------- 헬퍼

func _entry(uid: String, cell: Vector2i) -> Dictionary:
	return {"unit_id": uid, "star": 1, "gifts": [], "cell": cell}


func _board(player: Array, enemy: Array, mods: Dictionary = {}) -> BattleBoard:
	var b := BattleBoard.new()
	get_tree().root.add_child(b)
	b.set_process(false)
	b.start(player, enemy, mods)
	return b


func _free_board(b: BattleBoard) -> void:
	Engine.time_scale = 1.0
	b.running = false
	b.queue_free()


func _teams(b: BattleBoard) -> Array:
	var mine: Array = []
	var foe: Array = []
	for u in b.units:
		if u.team == 0:
			mine.append(u)
		else:
			foe.append(u)
	return [mine, foe]


## 시전 요청을 실제 경로로 흘린다: a는 스킬 상태, b는 a를 겨눔, b 마나 100%.
func _request(a: Unit, d: Unit) -> void:
	d.mana = d.max_mana
	d.target = a
	a.target = d
	a.mana = a.max_mana
	a.machine.change(&"skill")
	a.machine.update(0.0)


func _run_until_done(cm: ClashManager, dt := 0.05, limit := 80) -> int:
	var steps := 0
	while cm.active and steps < limit:
		cm.process(dt)
		steps += 1
	return steps


# ---------------------------------------------------------------- 1. 쌍 국소 · 전역 슬로모 없음

func _t1_pair_local_no_global_slowmo() -> void:
	print("[1 heavy clash: pair-local lock, no global slow-motion]")
	var b := _board([_entry("lcb_meursault", Vector2i(2, 1))],
		[_entry("monster_thug", Vector2i(3, 1)), _entry("monster_thug", Vector2i(5, 0))])
	var parts := _teams(b)
	var a: Unit = parts[0][0]
	var d: Unit = parts[1][0]
	var bystander: Unit = parts[1][1]
	_request(a, d)
	check(b.clash.active, "clash started from a skill request")
	check(Engine.time_scale == 1.0, "no global time scale during heavy clash (got %.2f)" % Engine.time_scale)
	check(a.state == &"clash" and d.state == &"clash", "both clash units locked in clash state")
	check(bystander.state != &"clash", "bystander is not pulled into the clash")
	b.clash.process(0.1)
	check(Engine.time_scale == 1.0, "time scale still 1.0 after processing")
	_run_until_done(b.clash)
	check(not b.clash.active, "clash resolves on its own timeline")
	check(Engine.time_scale == 1.0, "time scale 1.0 after resolve")
	_free_board(b)


# ---------------------------------------------------------------- 2. 결과 · SP · 마나 · 코인

func _t2_result_sp_hp_mana_and_coins_left() -> void:
	print("[2 heavy result: SP +15/+2, loser no damage, mana 35%, winner keeps coins left]")
	var b := _board([_entry("lcb_meursault", Vector2i(2, 1))], [_entry("monster_thug", Vector2i(3, 1))])
	var parts := _teams(b)
	var a: Unit = parts[0][0]
	var d: Unit = parts[1][0]
	_request(a, d)
	var c = b.clash._clashes[0]
	var r: Dictionary = c.result
	var a_won := String(r.get("winner", "a")) != "b"
	var w: Unit = a if a_won else d
	var l: Unit = d if a_won else a
	var coins_left := int(r.get("a_coins_left" if a_won else "b_coins_left", 1))
	var w_sp0 := w.sp
	var l_sp0 := l.sp
	var l_hp0 := l.hp
	_run_until_done(b.clash)
	check(w.sp == w_sp0 + 15, "winner SP +15 (%d -> %d)" % [w_sp0, w.sp])
	check(l.sp == l_sp0 + 2, "loser SP +2 (%d -> %d)" % [l_sp0, l.sp])
	check(is_equal_approx(l.hp, l_hp0), "heavy clash loser takes no damage (hp %.1f -> %.1f)" % [l_hp0, l.hp])
	check(is_equal_approx(l.mana, l.max_mana * 0.35), "loser mana set to 35%% (got %.1f)" % l.mana)
	check(w.machine.current_name == &"skill", "winner enters skill state")
	var st: SkillState = w.machine.current as SkillState
	var expect_hits := mini(coins_left, maxi(1, w.pick_skill().coin_count))
	check(st != null and st._hits.size() == expect_hits,
		"winner strikes only its %d coins left (hits %d)" % [coins_left, st._hits.size() if st != null else -1])
	check(st != null and st._heads.size() == coins_left, "winner heads drawn for remaining coins")
	_free_board(b)


# ---------------------------------------------------------------- 3. 같은 시드 → 같은 결과

func _t3_seeded_duel_is_deterministic() -> void:
	print("[3 heavy duel: same seed gives same result]")
	var outs: Array = []
	for run in 2:
		seed(4242)
		var b := _board([_entry("lcb_meursault", Vector2i(2, 1))], [_entry("lcb_donquixote", Vector2i(3, 1))])
		var parts := _teams(b)
		var c = b.clash._start(parts[0][0], parts[1][0])
		outs.append([c.result.get("winner"), c.result.get("a_coins_left"), c.result.get("b_coins_left"),
			(c.result.get("rounds", []) as Array).size(), c.dur])
		b.clash.cancel()
		_free_board(b)
	check(str(outs[0]) == str(outs[1]), "same seed -> same winner/coins/rounds/timeline (%s)" % str(outs[0]))


# ---------------------------------------------------------------- 4. 강제 승자: 충전은 승자만 소모

func _t4_forced_winner_consumes_charge() -> void:
	print("[4 forced winner (seam): charge consumed by winner only, power x1.30]")
	var b := _board([_entry("lcb_heathcliff", Vector2i(2, 1))], [_entry("monster_thug", Vector2i(3, 1))],
		{"synergy_disable": true})
	var parts := _teams(b)
	var a: Unit = parts[0][0]
	var d: Unit = parts[1][0]
	a.status.apply(Enums.Keyword.CHARGE, 10, 0)
	d.status.apply(Enums.Keyword.CHARGE, 10, 0)
	b.clash._start(a, d)
	b.clash._sum_a = 1e9
	b.clash._sum_b = 0.0
	b.clash._resolve()
	check(a.status.charge() == 0 and a.last_charge_used == 10, "winner consumed 10 charge on resolve")
	check(d.status.charge() == 10, "loser keeps its charge")
	var st: SkillState = a.machine.states[&"skill"]
	check(st != null and is_equal_approx(st._power, 1.3), "winner power x1.30 (got %s)" % str(st._power if st != null else -1.0))
	_free_board(b)


# ---------------------------------------------------------------- 5. 중단: 사망 · 경직

func _t5_abort_on_death_and_stagger() -> void:
	print("[5 abort: death or stagger ends the clash without result]")
	var b := _board([_entry("lcb_meursault", Vector2i(2, 1))], [_entry("monster_thug", Vector2i(3, 1))])
	var parts := _teams(b)
	var a: Unit = parts[0][0]
	var d: Unit = parts[1][0]
	b.clash._start(a, d)
	var d_sp0 := d.sp
	a.alive = false
	b.clash.process(0.05)
	check(not b.clash.active, "death of one side aborts the clash")
	check(d.state == &"idle", "survivor returns to idle")
	check(d.sp == d_sp0, "no SP change on abort")
	_free_board(b)

	b = _board([_entry("lcb_meursault", Vector2i(2, 1))], [_entry("monster_thug", Vector2i(3, 1))])
	parts = _teams(b)
	a = parts[0][0]
	d = parts[1][0]
	b.clash._start(a, d)
	d_sp0 = d.sp
	d.machine.change(&"stagger")
	b.clash.process(0.05)
	check(not b.clash.active, "stagger during clash aborts it")
	check(a.state == &"idle" and a.sp == 0, "caster idle, no SP from aborted clash")
	check(d_sp0 == d.sp, "stagger side SP unchanged")
	_free_board(b)


# ---------------------------------------------------------------- 6. 동시 2개 · 쿨다운

func _t6_max_active_and_cooldowns() -> void:
	print("[6 limits: max 2 concurrent, unit 4 s / pair 8 s cooldown]")
	var b := _board(
		[_entry("lcb_meursault", Vector2i(2, 0)), _entry("lcb_meursault", Vector2i(2, 1)), _entry("lcb_meursault", Vector2i(2, 2))],
		[_entry("monster_thug", Vector2i(3, 0)), _entry("monster_thug", Vector2i(3, 1)), _entry("monster_thug", Vector2i(3, 2))])
	var parts := _teams(b)
	var mine: Array = parts[0]
	var foe: Array = parts[1]
	var cm: ClashManager = b.clash
	for i in 3:
		foe[i].mana = foe[i].max_mana
		foe[i].target = mine[i]
		mine[i].machine.change(&"skill")
	check(cm.can_start(mine[0], foe[0]), "pair 1 may start")
	cm._start(mine[0], foe[0])
	cm._start(mine[1], foe[1])
	check(not cm.can_start(mine[2], foe[2]), "third simultaneous heavy clash refused (max 2)")
	check(not cm.can_start(mine[0], foe[0]), "a unit in a clash cannot start another")
	cm.cancel()
	# 쿨다운: 시작 시각 0에서 해소 → 유닛 4 s, 쌍 8 s
	b.elapsed = 0.0
	cm._start(mine[0], foe[0])
	cm._resolve()
	mine[0].machine.change(&"skill")
	foe[0].machine.change(&"idle")
	foe[0].mana = foe[0].max_mana
	foe[0].target = mine[0]
	b.elapsed = 3.9
	check(not cm.can_start(mine[0], foe[0]), "no new heavy clash within unit cooldown")
	b.elapsed = 5.0
	check(not cm.can_start(mine[0], foe[0]), "pair cooldown (8 s) still blocks at 5 s")
	b.elapsed = 8.1
	check(cm.can_start(mine[0], foe[0]), "clash allowed again after pair cooldown")
	_free_board(b)


# ---------------------------------------------------------------- 7. 연출 길이 · 이벤트

func _t7_timeline_bounds_and_events() -> void:
	print("[7 timeline: duration bounds and fx events]")
	var b := _board([_entry("lcb_meursault", Vector2i(2, 1))], [_entry("lcb_donquixote", Vector2i(3, 1))])
	var parts := _teams(b)
	var cm: ClashManager = b.clash
	var kinds: Array = []
	cm.fx_event.connect(func(kind: StringName, _data: Dictionary) -> void: kinds.append(String(kind)))
	var c = cm._start(parts[0][0], parts[1][0])
	var n := (c.result.get("rounds", []) as Array).size()
	check(c.dur <= 1.46 + 0.0001 and c.dur <= 2.0, "timeline <= 1.46 s and under 2.0 s watchdog (%.2f)" % c.dur)
	check(is_equal_approx(c.dur, minf(1.46, 0.18 + float(n) * 0.16 + 0.20)), "duration = 180 (contact hold) + rounds x 160 + 200 ms (rounds %d)" % n)
	_run_until_done(cm)
	check(kinds.count("contact") == 1, "one contact event")
	check(kinds.count("round") == n, "one round event per exchange (%d)" % n)
	check(kinds.count("result") == 1, "one result event")
	_free_board(b)


# ---------------------------------------------------------------- 8. 보드 단위 비차단 (CV-2 보드 훅 필요)

func _t8_board_level_nonblocking() -> void:
	print("[8 board: other battle time keeps running during heavy clash]")
	var b := _board([_entry("lcb_meursault", Vector2i(2, 1))],
		[_entry("monster_thug", Vector2i(3, 1)), _entry("monster_thug", Vector2i(5, 0))])
	var parts := _teams(b)
	_request(parts[0][0], parts[1][0])
	var e0: float = b.elapsed
	for i in 10:
		b.step(1.0 / 60.0)
	var moved: float = b.elapsed - e0
	print("  info  board elapsed advanced %.3f s during heavy clash (0 means the board still freezes; CV-2 hook)" % moved)
	_free_board(b)


# ---------------------------------------------------------------- 9. 전역 슬로모 참조 없음

func _t9_source_has_no_global_slowmo() -> void:
	print("[9 source: no global slow-motion reference in CV-4 files]")
	var needle := "Engine.time" + "_scale"
	for path in ["res://scripts/combat/clash_manager.gd", "res://scripts/fsm/clash_state.gd", "res://scripts/fsm/skill_state.gd"]:
		var f := FileAccess.open(path, FileAccess.READ)
		var text := f.get_as_text() if f != null else ""
		check(f != null and not text.contains(needle), "%s has no global time-scale reference" % path)
