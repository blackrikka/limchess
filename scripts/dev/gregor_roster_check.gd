extends Node
## 그레고르 로스터 검사 (헤드리스).
## 실행: godot --headless --path /home/user/limchess res://scripts/dev/gregor_roster_check.tscn
## 검증: (1) persona_map.json의 17개 unit_id가 모두 조회됨 (2) 상점 풀에 신규 플레이어 3종 포함, monster_ 제외
##       (3) 적 구성(일반/엘리트/보스 × 층 × 열) 유효성 (4) 신규 키워드/테마 시너지 계산과 HUD 갱신
##       (5) 키워드 효과 단위 검사 (파열/진동/침잠, 팀 보너스) (6) 2v2 무작위가 아닌 고정 전투를 step()으로 끝까지 진행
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


func _run() -> void:
	await get_tree().process_frame
	print("== gregor roster check start")
	_test_persona_ids()
	_test_shop_pool()
	_test_enemy_builder()
	_test_synergies()
	_test_keyword_effects()
	await _test_small_battle()
	print("== result: %d passed, %d failed" % [_passes, _fails])
	get_tree().quit(1 if _fails > 0 else 0)


func _gs():
	return get_tree().root.get_node("/root/GameState")


func _dr():
	return get_tree().root.get_node("/root/DataRegistry")


# ---------------------------------------------------------------- 1) 페르소나 ID

func _test_persona_ids() -> void:
	print("[persona ids]")
	var f := FileAccess.open("res://tools/persona_map.json", FileAccess.READ)
	check(f != null, "persona_map.json opens")
	if f == null:
		return
	var m: Dictionary = JSON.parse_string(f.get_as_text())
	check(m.size() == PersonaUnits.rows().size(), "persona map has one folder per PersonaUnits row (%d)" % m.size())
	var missing := []
	var ids := {}
	for k in m:
		var raw = (m[k] as Dictionary).get("unit_id", null)
		var uid := "" if raw == null else str(raw)
		if uid == "" or _dr().get_unit(uid) == null:
			missing.append(uid)
		else:
			ids[uid] = true
	check(missing.is_empty(), "all persona unit_ids resolve via get_unit (missing: %s)" % str(missing))
	check(ids.size() == m.size(), "one persona per unit id (%d unique)" % ids.size())
	check(_dr().all_units().size() == 15, "player roster has 15 units (%d)" % _dr().all_units().size())


# ---------------------------------------------------------------- 2) 상점 풀

func _test_shop_pool() -> void:
	print("[shop pool]")
	var by_cost := {}
	for c in [1, 2, 3, 4]:
		by_cost[c] = []
		for u in _dr().units_of_cost(c):
			(by_cost[c] as Array).append(u.unit_id)
	check("lcb_gregor" in by_cost[1], "lcb_gregor is in the 1-cost shop pool")
	check("zwei_gregor" in by_cost[3], "zwei_gregor is in the 3-cost shop pool")
	check("edgar_heir_gregor" in by_cost[4], "edgar_heir_gregor is in the 4-cost shop pool")
	var monsters_in_pool := []
	for c in by_cost:
		for uid in by_cost[c]:
			if String(uid).begins_with("monster_") or String(uid).begins_with("boss_"):
				monsters_in_pool.append(uid)
	check(monsters_in_pool.is_empty(), "no monster_/boss_ units in cost pools")
	var monster_in_all := false
	for ud in _dr().all_units():
		if ud.unit_id.begins_with("monster_") or ud.unit_id.begins_with("boss_"):
			monster_in_all = true
	check(not monster_in_all, "all_units() has no monster_/boss_ units")
	var bad_rolls := 0
	_gs().new_run()
	for i in range(40):
		for uid in ShopLogic.roll_shop(9):
			if uid != null and (String(uid).begins_with("monster_") or String(uid).begins_with("boss_")):
				bad_rolls += 1
	check(bad_rolls == 0, "shop rolls (level 9, 40 rolls) never offer monster_/boss_ units")
	check(_dr().get_unit("monster_g_chief_gregor") != null, "monster_g_chief_gregor is resolvable via get_unit")


# ---------------------------------------------------------------- 3) 적 구성

func _test_enemy_builder() -> void:
	print("[enemy builder]")
	var normal_ids := {}
	for uid in _dr().enemy_normal_ids():
		normal_ids[uid] = true
	var elite_ids := {}
	for uid in _dr().enemy_elite_ids():
		elite_ids[uid] = true
	var invalid := 0
	var bad_cells := 0
	var dup_cells := 0
	var bad_count := 0
	var battle_elite := 0
	var battle_normal_seen := 0
	var elite_first_ok := 0
	var elite_nodes := 0
	var boss_ok := 0
	var boss_nodes := 0
	var boss_elite_seen := 0
	seed(4242)
	for floor_no in [1, 2, 3]:
		for col in range(8):
			for ntype in [Enums.NodeType.BATTLE, Enums.NodeType.ELITE, Enums.NodeType.BOSS]:
				for rep in range(12):
					var setup: Array = EnemyBuilder.build(floor_no, col, ntype)
					if setup.size() < 2 or setup.size() > 8 + 1:
						bad_count += 1
					var used := {}
					for e in setup:
						var uid := String(e["unit_id"])
						if _dr().get_unit(uid) == null:
							invalid += 1
						var c: Vector2i = e["cell"]
						if c.x < 4 or c.x > 7 or c.y < 0 or c.y > 3:
							bad_cells += 1
						if used.has(c):
							dup_cells += 1
						used[c] = true
						if ntype == Enums.NodeType.BATTLE and elite_ids.has(uid):
							battle_elite += 1
						if ntype == Enums.NodeType.BATTLE and normal_ids.has(uid):
							battle_normal_seen += 1
						if ntype == Enums.NodeType.BOSS and elite_ids.has(uid):
							boss_elite_seen += 1
					if ntype == Enums.NodeType.ELITE:
						elite_nodes += 1
						if elite_ids.has(String(setup[0]["unit_id"])):
							elite_first_ok += 1
					if ntype == Enums.NodeType.BOSS:
						boss_nodes += 1
						var has_boss := false
						for e in setup:
							if e["unit_id"] == "boss_nchromer":
								has_boss = true
						if has_boss and setup.size() == 3:
							boss_ok += 1
	check(invalid == 0, "all enemy unit ids resolve (invalid %d)" % invalid)
	check(bad_cells == 0 and dup_cells == 0, "enemy cells in x 4..7, y 0..3 and unique (bad %d, dup %d)" % [bad_cells, dup_cells])
	check(bad_count == 0, "enemy setup sizes are within 2..9")
	check(battle_elite == 0, "normal BATTLE nodes never use elite gregors")
	check(battle_normal_seen > 0, "normal BATTLE nodes mix in normal gregors (%d seen)" % battle_normal_seen)
	check(elite_first_ok == elite_nodes, "ELITE nodes start with an elite gregor (%d/%d)" % [elite_first_ok, elite_nodes])
	check(boss_ok == boss_nodes, "BOSS setup = boss + 2 escorts (%d/%d)" % [boss_ok, boss_nodes])
	check(boss_elite_seen > 0, "BOSS escorts sometimes use elite gregors (%d seen)" % boss_elite_seen)


# ---------------------------------------------------------------- 4) 시너지

func _test_synergies() -> void:
	print("[synergies]")
	_gs().new_run()
	_gs().board[0] = {"unit_id": "lcb_gregor", "star": 1, "gifts": []}
	_gs().board[1] = {"unit_id": "zwei_gregor", "star": 1, "gifts": []}
	_gs().board[2] = {"unit_id": "edgar_heir_gregor", "star": 1, "gifts": []}
	var syn: Dictionary = _gs().compute_synergies()
	check(int(syn["LCB"]["count"]) == 1 and int(syn["LCB"]["tier"]) == 0, "lcb_gregor counts toward LCB (count 1, inactive)")
	check(int(syn["RUPTURE"]["count"]) == 1 and int(syn["RUPTURE"]["tier"]) == 0, "RUPTURE count 1 -> inactive")
	check(int(syn["TREMOR"]["count"]) == 1 and int(syn["SINKING"]["count"]) == 1, "TREMOR/SINKING count 1 -> inactive")
	check(int(syn["THEME_ZWEI"]["count"]) == 1 and int(syn["THEME_WUTHERING"]["count"]) == 1, "ZWEI / WUTHERING theme counts 1")
	_gs().board[3] = null
	var hud := SynergyHUD.new()
	get_tree().root.add_child(hud)
	hud.refresh()
	check(true, "SynergyHUD refresh completes with new synergies at count 1")
	hud.queue_free()
	_gs().new_run()


# ---------------------------------------------------------------- 5) 키워드 효과 (단위)

func _find(board: BattleBoard, uid: String, team: int) -> Unit:
	for u in board.units:
		if is_instance_valid(u) and u.alive and u.team == team and u.data.unit_id == uid:
			return u
	return null


func _test_keyword_effects() -> void:
	print("[keyword effects]")
	var board := BattleBoard.new()
	get_tree().root.add_child(board)
	# 파열/진동/침잠 키워드 단계(보드 카운트 기준): 아군(team 0) 파열 유닛 2종 -> 파열 T1, 진동 2종 -> 진동 T1, 침잠 1종 -> 없음
	board.start(
		[{"unit_id": "lcb_gregor", "star": 1, "gifts": [], "cell": Vector2i(0, 0)},
		 {"unit_id": "monster_dawn_office_head_gregor", "star": 1, "gifts": [], "cell": Vector2i(1, 0)},
		 {"unit_id": "zwei_gregor", "star": 1, "gifts": [], "cell": Vector2i(1, 1)},
		 {"unit_id": "monster_lobotomy_lamp_ego_gregor", "star": 1, "gifts": [], "cell": Vector2i(2, 0)},
		 {"unit_id": "edgar_heir_gregor", "star": 1, "gifts": [], "cell": Vector2i(0, 1)}],
		[{"unit_id": "monster_thug", "star": 1, "gifts": [], "cell": Vector2i(5, 0)}],
		{})
	var team0: Array = []
	for u in board.units:
		if is_instance_valid(u) and u.alive and u.team == 0:
			team0.append(u)
	var ctx0 := SynergyEffects.build_team(team0, 0)
	check(ctx0.kw(Enums.Keyword.RUPTURE) == 1, "2 rupture units on a team -> rupture tier 1 (got %d)" % ctx0.kw(Enums.Keyword.RUPTURE))
	check(ctx0.kw(Enums.Keyword.TREMOR) == 1, "2 tremor units -> tremor tier 1 (got %d)" % ctx0.kw(Enums.Keyword.TREMOR))
	check(ctx0.kw(Enums.Keyword.SINKING) == 0, "1 sinking unit -> sinking tier 0 (got %d)" % ctx0.kw(Enums.Keyword.SINKING))

	var thug := _find(board, "monster_thug", 1)
	check(thug != null, "enemy thug spawned")
	if thug != null:
		var st: StatusComponent = thug.status
		# 단계 영향을 제거하고 기본 규칙만 검사한다(중립 팀 컨텍스트).
		st.foe_ctx = TeamSynergy.neutral(0)
		var attacker = null  # 코인 출처 키 0
		# 파열(§2.4): 부여만으로는 폭발 없음. 코인을 맞을 때마다 p×0.5 피해, c는 행동(seq)당 1 소모.
		thug.sp = 0
		var hp0: float = thug.hp
		st.apply(Enums.Keyword.RUPTURE, 3, 2)
		check(is_equal_approx(thug.hp, hp0), "first rupture application does not burst (no stacks yet)")
		st.on_coin_received(attacker, 1)
		check(is_equal_approx(thug.hp, hp0 - 1.5), "rupture per coin = p3 x 0.5 = 1.5 (hp %.1f -> %.1f)" % [hp0, thug.hp])
		st.on_coin_received(attacker, 1)
		check(st.get_count(Enums.Keyword.RUPTURE) == 1 and is_equal_approx(thug.hp, hp0 - 3.0),
			"same action seq: 2nd coin hits, c not consumed again (c %d)" % st.get_count(Enums.Keyword.RUPTURE))
		st.on_coin_received(attacker, 2)
		check(not st.has(Enums.Keyword.RUPTURE) and is_equal_approx(thug.hp, hp0 - 4.5),
			"new action seq consumes c: 1 -> 0 removes rupture (hp %.1f)" % thug.hp)

		# 진동 폭발(§2.3): HP 피해 p×1.5, c −1, p 유지.
		st.clear_all()
		hp0 = thug.hp
		st.apply(Enums.Keyword.TREMOR, 10, 3)
		st.tremor_burst(null)
		check(is_equal_approx(thug.hp, hp0 - 15.0), "TREMOR burst = p10 x 1.5 = 15 damage (hp %.1f -> %.1f)" % [hp0, thug.hp])
		check(st.get_count(Enums.Keyword.TREMOR) == 2, "TREMOR burst consumes c -1 (3 -> 2)")
		check(st.get_potency(Enums.Keyword.TREMOR) == 10, "TREMOR potency kept after burst (p 10)")

		# 진동 게이지(§2.3): 폭발당 p×0.03 = 0.30 → 4번째 폭발에서 1.0 도달 → stun(1.2) 후 게이지 0.
		st.clear_all()
		thug.tremor_gauge = 0.0
		thug.stun_immune_t = 0.0
		st.apply(Enums.Keyword.TREMOR, 10, 5)
		for i in range(3):
			st.tremor_burst(null)
		check(absf(thug.tremor_gauge - 0.9) < 0.001 and thug.state != &"stagger",
			"TREMOR gauge 0.90 after 3 bursts, no stun yet (gauge %.2f, state %s)" % [thug.tremor_gauge, str(thug.state)])
		st.tremor_burst(null)
		check(thug.state == &"stagger" and absf(thug.tremor_gauge) < 0.001,
			"TREMOR gauge reaches 1.0 on 4th burst -> stun (state %s, gauge %.2f)" % [str(thug.state), thug.tremor_gauge])

		# 침잠(§2.5): SP > -45 → SP −ceil(p/2), 마나 −2, c −1 (행동당 1회).
		st.clear_all()
		thug.sp = 0
		thug.mana = 10.0
		st.apply(Enums.Keyword.SINKING, 4, 3)
		st.on_coin_received(attacker, 1)
		check(thug.sp == -2, "SINKING above threshold: SP -ceil(4/2) = -2 (sp %d)" % thug.sp)
		check(is_equal_approx(thug.mana, 8.0), "SINKING reduces mana by 2 (mana %.1f)" % thug.mana)
		check(st.get_count(Enums.Keyword.SINKING) == 2, "SINKING c -1 per action (3 -> 2)")
		# 우울(§2.5): SP ≤ -45 → SP 변화 없이 p×1.0 피해(상태 피해는 SP를 깎지 않음).
		st.clear_all()
		thug.sp = -45
		var hp2: float = thug.hp
		st.apply(Enums.Keyword.SINKING, 4, 3)
		st.on_coin_received(attacker, 1)
		check(is_equal_approx(thug.hp, hp2 - 4.0), "SINKING at SP <= -45 deals depression damage p4 x1.0 = 4.0 (hp %.1f -> %.1f)" % [hp2, thug.hp])
		check(thug.sp == -45, "depression leaves SP unchanged (sp %d)" % thug.sp)
		st.clear_all()
	board.queue_free()


# ---------------------------------------------------------------- 6) 소규모 전투

func _test_small_battle() -> void:
	print("[small battle: 2v2, step() to end]")
	var board := BattleBoard.new()
	get_tree().root.add_child(board)
	board.speed_scale = 3.0
	board.start(
		[{"unit_id": "lcb_gregor", "star": 1, "gifts": [], "cell": Vector2i(0, 0)},
		 {"unit_id": "edgar_heir_gregor", "star": 1, "gifts": [], "cell": Vector2i(1, 1)}],
		[{"unit_id": "monster_firefist_survivor_gregor", "star": 1, "gifts": [], "cell": Vector2i(5, 0)},
		 {"unit_id": "monster_heuksu_sa_gregor", "star": 1, "gifts": [], "cell": Vector2i(6, 1)}],
		{})
	var ticks := 0
	var max_ticks := 20000
	while board.running and ticks < max_ticks:
		board.step((1.0 / 60.0) * Engine.time_scale)
		ticks += 1
	check(board.is_finished(), "2v2 battle with rupture/sinking/burn/bleed finishes (%d ticks, elapsed %.1f)" % [ticks, board.elapsed])
	check(board.elapsed <= BattleBoard.TIMEOUT + 1.0, "2v2 battle within timeout bound")
	Engine.time_scale = 1.0
	board.queue_free()
	await get_tree().process_frame
