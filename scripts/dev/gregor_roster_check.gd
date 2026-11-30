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
	check(m.size() == 17, "persona map has 17 folders (%d)" % m.size())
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
	check(ids.size() == 17, "one persona per unit id (%d unique)" % ids.size())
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
	for uid in _dr().normal_gregor_ids():
		normal_ids[uid] = true
	var elite_ids := {}
	for uid in _dr().elite_gregor_ids():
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

class _GaugeHost extends RefCounted:
	## 진동 게이지·기절 호스트 최소 구현 (실제 Unit에는 아직 없음, WP-B 전). test_status.gd FakeHost와 동일 프로토콜.
	var alive := true
	var team := 1
	var star := 1
	var hp := 100.0
	var sp := 0
	var mana := 10.0
	var gauge := 0.0
	var stun_calls := 0

	func take_damage(amount: float, _source, _info: Dictionary = {}) -> void:
		hp -= amount

	func stun(_dur: float, _src = null) -> bool:
		stun_calls += 1
		return true

	func add_tremor_gauge(frac: float) -> void:
		gauge += frac
		if gauge >= 1.0:
			gauge = 0.0
			stun(1.2)



func _find(board: BattleBoard, uid: String, team: int) -> Unit:
	for u in board.units:
		if is_instance_valid(u) and u.alive and u.team == team and u.data.unit_id == uid:
			return u
	return null


func _test_keyword_effects() -> void:
	print("[keyword effects]")
	var board := BattleBoard.new()
	get_tree().root.add_child(board)
	# 파열 팀 보너스: 아군(team 0) 파열 유닛 2종 -> 파열 2 => +3
	board.start(
		[{"unit_id": "lcb_gregor", "star": 1, "gifts": [], "cell": Vector2i(0, 0)},
		 {"unit_id": "monster_dawn_office_head_gregor", "star": 1, "gifts": [], "cell": Vector2i(1, 0)},
		 {"unit_id": "zwei_gregor", "star": 1, "gifts": [], "cell": Vector2i(1, 1)},
		 {"unit_id": "monster_lobotomy_lamp_ego_gregor", "star": 1, "gifts": [], "cell": Vector2i(2, 0)},
		 {"unit_id": "edgar_heir_gregor", "star": 1, "gifts": [], "cell": Vector2i(0, 1)}],
		[{"unit_id": "monster_thug", "star": 1, "gifts": [], "cell": Vector2i(5, 0)}],
		{})
	check(SynergyEffects.kw_bonus_for(0, "rupture") == 3, "2 rupture units on a team -> rupture bonus 3 (got %d)" % SynergyEffects.kw_bonus_for(0, "rupture"))
	check(SynergyEffects.kw_bonus_for(0, "tremor") == 1, "2 tremor units -> tremor bonus 1 (got %d)" % SynergyEffects.kw_bonus_for(0, "tremor"))
	check(SynergyEffects.kw_bonus_for(0, "sink") == 0, "1 sinking unit -> no sink bonus")
	var thug := _find(board, "monster_thug", 1)
	check(thug != null, "enemy thug spawned")
	if thug != null:
		var st: StatusComponent = thug.status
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

		# 진동 폭발(§2.3): HP 피해 p×1.5, c −1, p 유지. 실제 Unit은 아직 게이지/기절 호스트 메서드가 없어 HP만 검사.
		st.clear_all()
		hp0 = thug.hp
		st.apply(Enums.Keyword.TREMOR, 10, 3)
		st.tremor_burst(null)
		check(is_equal_approx(thug.hp, hp0 - 15.0), "TREMOR burst = p10 x 1.5 = 15 damage (hp %.1f -> %.1f)" % [hp0, thug.hp])
		check(st.get_count(Enums.Keyword.TREMOR) == 2, "TREMOR burst consumes c -1 (3 -> 2)")
		check(st.get_potency(Enums.Keyword.TREMOR) == 10, "TREMOR potency kept after burst (p 10)")

		# 진동 게이지(§2.3): 폭발당 p×0.03 = 0.30 → 4번째 폭발에서 1.0 도달 → stun 1회. 기절 훅은 가짜 호스트로 검증.
		var gh := _GaugeHost.new()
		var gst := StatusComponent.new(gh)
		gst.apply(Enums.Keyword.TREMOR, 10, 5)
		for i in range(3):
			gst.tremor_burst(null)
		check(gh.stun_calls == 0 and is_equal_approx(gh.gauge, 0.9),
			"TREMOR gauge 0.90 after 3 bursts, no stun yet (stun %d, gauge %.2f)" % [gh.stun_calls, gh.gauge])
		gst.tremor_burst(null)
		check(gh.stun_calls == 1, "TREMOR gauge reaches 1.0 on 4th burst -> stun once (got %d)" % gh.stun_calls)

		# 침잠(§2.5): SP > -45 → SP −ceil(p/2), 마나 −2, c −1 (행동당 1회).
		st.clear_all()
		thug.sp = 0
		thug.mana = 10.0
		st.apply(Enums.Keyword.SINKING, 4, 3)
		st.on_coin_received(attacker, 1)
		check(thug.sp == -2, "SINKING above threshold: SP -ceil(4/2) = -2 (sp %d)" % thug.sp)
		check(is_equal_approx(thug.mana, 8.0), "SINKING reduces mana by 2 (mana %.1f)" % thug.mana)
		check(st.get_count(Enums.Keyword.SINKING) == 2, "SINKING c -1 per action (3 -> 2)")
		# 우울(§2.5): SP ≤ -45 → SP 대신 p×1.0 피해. (실제 Unit.take_damage의 SP −2 부작용은 WP-B 전까지 검사하지 않음)
		st.clear_all()
		thug.sp = -45
		var hp2: float = thug.hp
		st.apply(Enums.Keyword.SINKING, 4, 3)
		st.on_coin_received(attacker, 1)
		check(is_equal_approx(thug.hp, hp2 - 4.0), "SINKING at SP <= -45 deals depression damage p4 x1.0 = 4.0 (hp %.1f -> %.1f)" % [hp2, thug.hp])
		st.clear_all()
	board.queue_free()
	SynergyEffects.kw_bonus = [{}, {}]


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
