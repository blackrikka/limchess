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
		var hp0 := thug.hp
		thug.status.apply(Enums.Keyword.RUPTURE, 3, 2)
		check(is_equal_approx(thug.hp, hp0), "first rupture application does not burst (no stacks yet)")
		thug.status.apply(Enums.Keyword.RUPTURE, 3, 1)
		# 폭발: 저장 potency 3 + 아군 파열 보너스 3 = 6, count 2 -> 1 후 +1 = 2
		check(is_equal_approx(thug.hp, hp0 - 6.0), "rupture burst = potency + team bonus (hp %.1f -> %.1f)" % [hp0, thug.hp])
		check(thug.status.count.get(Enums.Keyword.RUPTURE, 0) == 2, "rupture count: 2 -> 1 (burst) -> 2 (new stacks)")

		var hp1 := thug.hp
		# 팀 진동 보너스 +1로 타격당 스택 2 -> 3타 만에 5 이상이 되어 폭발
		for i in range(3):
			thug.status.apply(Enums.Keyword.TREMOR, 2, 1)
		check(thug.state == &"stagger", "TREMOR reaching 5 stacks stuns (state %s)" % str(thug.state))
		check(thug.hp < hp1, "TREMOR burst deals damage")
		check(not thug.status.has(Enums.Keyword.TREMOR), "TREMOR stacks reset after burst")

		thug.sp = 0
		thug.mana = 10.0
		thug.status.apply(Enums.Keyword.SINKING, 4, 0)
		check(thug.sp == -4 - 0, "SINKING reduces target SP by potency (sp %d)" % thug.sp)
		check(is_equal_approx(thug.mana, 7.0), "SINKING reduces mana by 3 (mana %.1f)" % thug.mana)
		thug.sp = -28
		var hp2 := thug.hp
		thug.status.apply(Enums.Keyword.SINKING, 4, 0)
		check(thug.sp <= -30 and thug.hp < hp2, "SINKING at SP <= -30 adds extra damage (sp %d)" % thug.sp)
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
