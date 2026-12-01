extends Node
## 헤드리스 스모크 테스트.
## 실행: godot --headless --path /home/user/limchess res://scripts/dev/smoke_test.tscn
## 검증: 런 시작 → 벤치/3합성 → 상점/리롤/구매 → 라운드 수입 → 시너지 계산 → 적 생성
##       → 전투(3배속, battle_finished까지) → 무작위 4v4 전투 20회(매 틱 점유 불변식 검사)
##       → 키워드 회귀(화상 상한, 합 충전 소모, 시너지 켬/끔 전투 종료, WP-F)
##       → 경로 계획기 → 일시정지/배속 키/디버그 치트 → 맵 생성/경로 걷기 → 사건 결과 → Main 전체 흐름.
## 종료 코드: 실패가 하나도 없으면 0, 있으면 1.

const BATTLE_TIMEOUT_SEC = 120.0

var _passes = 0
var _fails = 0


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
	print("== smoke test start")
	_test_run_and_economy()
	_test_synergy()
	_test_enemy_builder()
	_test_events_and_gifts()
	_test_gifts()
	await _test_gift_ui()
	_test_map_walk()
	await _test_battle([], [], 0)
	await _test_battle_setup()
	await _test_random_battles()
	_test_keyword_regressions()
	_test_planner()
	_test_skins()
	await _test_playtest_aids()
	await _test_main_flow()
	print("== result: %d passed, %d failed" % [_passes, _fails])
	get_tree().quit(1 if _fails > 0 else 0)


# ---------------------------------------------------------------- 런 / 경제

func _test_run_and_economy() -> void:
	print("[run / economy]")
	_gs().new_run()
	check(_gs().gold == 5 and _gs().dante_hp == 100, "new_run resets gold and dante hp")
	check(_gs().bench.size() == 9 and _gs().board.size() == 16, "slot arrays sized 9 bench / 16 board")

	for i in range(3):
		_gs().add_unit_to_bench("liu_gregor", 1)
	var stars: Array = []
	for inst in _gs().bench:
		if inst != null and inst["unit_id"] == "liu_gregor":
			stars.append(inst["star"])
	check(stars == [2], "3x liu_gregor auto-merged into one star-2 unit")

	_gs().add_gold(30)
	var shop: Array = ShopLogic.roll_shop(_gs().bus_level)
	check(shop.size() == 5, "shop rolls 5 slots")

	var before_gold = _gs().gold
	check(ShopLogic.reroll() and _gs().gold == before_gold - 2, "paid reroll costs 2 gold")
	_gs().free_rerolls = 1
	before_gold = _gs().gold
	check(ShopLogic.reroll() and _gs().gold == before_gold and _gs().free_rerolls == 0,
		"free reroll costs 0 and decrements free_rerolls")

	_gs().shop[0] = "w_faust"
	var bench_before = _gs().bench.filter(func(x): return x != null).size()
	check(ShopLogic.buy(0), "buy shop slot 0 succeeds")
	check(_gs().bench.filter(func(x): return x != null).size() == bench_before + 1,
		"bought unit lands on bench")
	check(_gs().shop[0] == null, "bought shop slot is emptied")

	var gold_before_income = _gs().gold
	var rerolls_before = _gs().free_rerolls
	var inc: Dictionary = _gs().end_round_income()
	check(_gs().gold == gold_before_income + int(inc["total"]), "end_round_income applies total to gold")
	check(int(inc["total"]) == int(inc["base"]) + int(inc["interest"]) + int(inc["streak"]) + int(inc["synergy"]),
		"income breakdown sums to total")
	# 무료 리롤: 기본 +1, LCB 4(T2) 이상이면 추가 보너스(lcb_reroll). 이 보드는 LCB<4라 보너스 0.
	check(_gs().free_rerolls == rerolls_before + 1 + int(inc["lcb_reroll"]) and int(inc["lcb_reroll"]) == 0,
		"end_round_income grants one free reroll (LCB<4: no extra reroll)")

	_gs().record_battle(true)
	_gs().record_battle(true)
	check(_gs().win_streak == 2, "record_battle win increments streak")
	_gs().record_battle(false)
	check(_gs().win_streak == 0 and _gs().lose_streak == 1, "record_battle loss resets win streak")

	var xp_ok = _gs().xp_buy()
	check(xp_ok and _gs().bus_xp > 0 or _gs().bus_level > 3, "xp_buy adds experience")

	# LCB 경제 (WP-F 보강): LCB 2 → 수입 +1, 리롤 +1 / LCB 4 → 수입 +2, 리롤 +2(기본 1 + T2 보너스 1)
	_gs().new_run()
	_gs().board[0] = {"unit_id": "lcb_meursault", "star": 1, "gifts": []}
	_gs().board[1] = {"unit_id": "lcb_donquixote", "star": 1, "gifts": []}
	var r_lcb2: int = _gs().free_rerolls
	var inc_lcb2: Dictionary = _gs().end_round_income()
	check(int(inc_lcb2["synergy"]) == 1 and _gs().free_rerolls - r_lcb2 == 1 and int(inc_lcb2["lcb_reroll"]) == 0,
		"LCB 2 -> income +1, free reroll +1 (no LCB reroll bonus)")
	_gs().new_run()
	var lcb4: Array = ["lcb_meursault", "lcb_donquixote", "lcb_heathcliff", "lcb_gregor"]
	for i in range(lcb4.size()):
		_gs().board[i] = {"unit_id": lcb4[i], "star": 1, "gifts": []}
	var r_lcb4: int = _gs().free_rerolls
	var inc_lcb4: Dictionary = _gs().end_round_income()
	check(int(inc_lcb4["synergy"]) == 2 and _gs().free_rerolls - r_lcb4 == 2 and int(inc_lcb4["lcb_reroll"]) == 1,
		"LCB 4 -> income +2, free reroll +2 (base 1 + T2 bonus 1)")
	_gs().new_run()


# ---------------------------------------------------------------- 시너지

func _test_synergy() -> void:
	print("[synergy]")
	_gs().new_run()
	var ids = ["lcb_meursault", "liu_gregor", "liu_ishmael", "liu_roja"]
	for i in range(ids.size()):
		_gs().board[i] = {"unit_id": ids[i], "star": 1, "gifts": []}
	var syn: Dictionary = _gs().compute_synergies()
	check(syn["BURN"]["count"] == 4 and syn["BURN"]["tier"] == 4, "4 burn units -> BURN count 4 tier 4")
	check(syn["THEME_LIU"]["count"] == 3 and syn["THEME_LIU"]["tier"] == 3, "3 LIU units -> THEME_LIU tier 3")
	check(syn["LCB"]["count"] == 1 and syn["LCB"]["tier"] == 0, "1 LCB -> inactive")

	var hud = SynergyHUD.new()
	get_tree().root.add_child(hud)
	hud.refresh()
	check(SynergyHUD._reached_count(_dr().get_synergy("BURN"), 4) == 2, "HUD reached count for 4 burn = 2 thresholds")
	check(hud.get_child_count() >= 2, "SynergyHUD builds rows without error")
	hud.queue_free()

	# 충전 상한: 기본 10, 충전 4 이상이면 20
	var su = Unit.new()
	su.status = StatusComponent.new(su)
	check(su.status.charge_cap == 10, "charge cap base is 10")
	su.free()


# ---------------------------------------------------------------- 적 구성

func _test_enemy_builder() -> void:
	print("[enemy builder]")
	var e1: Array = EnemyBuilder.build(1, 0, Enums.NodeType.BATTLE)
	var ok_units = true
	var ok_cells = true
	for e in e1:
		if _dr().get_unit(e["unit_id"]) == null:
			ok_units = false
		var cell: Vector2i = e["cell"]
		if cell.x < 4 or cell.x > 7 or cell.y < 0 or cell.y > 3:
			ok_cells = false
	check(e1.size() >= 2 and ok_units, "battle enemy setup has valid unit ids (%d units)" % e1.size())
	check(ok_cells, "battle enemy cells are in enemy zone x 4..7")
	var boss_setup: Array = EnemyBuilder.build(3, 7, Enums.NodeType.BOSS)
	var has_boss = false
	for e in boss_setup:
		if e["unit_id"] == "boss_nchromer":
			has_boss = true
	check(has_boss and boss_setup.size() == 3, "boss setup = boss + 2 minions")
	var elite: Array = EnemyBuilder.build(2, 4, Enums.NodeType.ELITE)
	check(elite.size() >= 3, "elite setup has enough units")


# ---------------------------------------------------------------- 사건 / 기프트

func _test_events_and_gifts() -> void:
	print("[events / gifts]")
	_gs().new_run()
	for eid in ["event_altar", "event_broken_mirror", "event_sword_grave"]:
		var ev: EventData = _dr().get_event(eid)
		check(ev != null and ev.choices.size() == 2, "event %s loads with 2 choices" % eid)
		if ev == null:
			continue
		_gs().add_unit_to_bench("liu_gregor", 1)
		for ch in ev.choices:
			_gs().gold = 50
			_gs().dante_hp = 100
			var msg: String = EventResolver.resolve(ch.result_id)
			check(msg != "" and msg != "아무 일도 일어나지 않았다.", "resolve %s -> '%s'" % [ch.result_id, msg])
	for rid in ["pass_gold2", "pass_free_reroll"]:
		var msg2: String = EventResolver.resolve(rid)
		check(msg2 != "", "pass result %s resolves" % rid)

	_gs().owned_gifts.clear()
	EventResolver.resolve("altar_burn_gift")
	check(_gs().owned_gifts.size() == 1, "altar grants a burn gift to owned_gifts")
	var gid: String = _gs().owned_gifts[0]
	_gs().owned_gifts[0] = gid + "+"
	check(_dr().get_gift(_gs().owned_gifts[0]) != null, "enhanced gift id ('+') resolves via get_gift")
	check(_dr().get_gift("gift_missing+") == null, "unknown gift with '+' returns null without crashing")


# ---------------------------------------------------------------- 기프트 (장착 / 합성 / 판매 / 스탯 / 강화)

func _test_gifts() -> void:
	print("[gifts: equip / merge / sell]")
	_gs().new_run()
	_gs().add_unit_to_bench("liu_gregor", 1)
	_gs().owned_gifts.assign(["gift_hp_plate", "gift_atk_blade", "gift_crit_lens", "gift_speed_boots"])
	check(_gs().equip_gift("gift_hp_plate", "bench", 0), "equip gift 1 onto bench unit")
	check(_gs().equip_gift("gift_atk_blade", "bench", 0), "equip gift 2 onto bench unit")
	check(_gs().equip_gift("gift_crit_lens", "bench", 0), "equip gift 3 onto bench unit (max 3)")
	check(not _gs().equip_gift("gift_speed_boots", "bench", 0), "4th gift rejected (max 3 per unit)")
	check(_gs().owned_gifts == ["gift_speed_boots"], "rejected gift stays in owned_gifts")
	check(not _gs().equip_gift("gift_missing", "bench", 0), "equip of a gift not owned fails")
	check(not _gs().equip_gift("gift_speed_boots", "bench", 5), "equip onto an empty slot fails")
	check(_gs().unequip_gift("bench", 0, 0), "unequip succeeds")
	check(_gs().owned_gifts.size() == 2 and _gs().owned_gifts.has("gift_hp_plate"), "unequipped gift returns to owned_gifts")
	check((_gs().bench[0]["gifts"] as Array).size() == 2, "unit keeps the other 2 gifts after unequip")
	check(not _gs().unequip_gift("bench", 0, 7), "unequip with out-of-range slot fails")
	check(_gs().move_gift("bench", 0, 0, "board", 0) == false, "move_gift to empty board slot fails")
	_gs().move_unit("bench", 0, "board", 0)
	_gs().bench[1] = {"unit_id": "liu_ishmael", "star": 1, "gifts": []}
	check(_gs().move_gift("board", 0, 0, "bench", 1), "move_gift moves one gift to another unit")
	check((_gs().bench[1]["gifts"] as Array).size() == 1 and (_gs().board[0]["gifts"] as Array).size() == 1,
		"move_gift transfers exactly one gift")

	# 합성: 기프트 유지, 최대 3개, 넘치면 보관함
	_gs().new_run()
	_gs().bench[0] = {"unit_id": "liu_gregor", "star": 1, "gifts": ["gift_hp_plate", "gift_atk_blade"]}
	_gs().bench[1] = {"unit_id": "liu_gregor", "star": 1, "gifts": ["gift_hp_plate"]}
	_gs().bench[2] = {"unit_id": "liu_gregor", "star": 1, "gifts": ["gift_crit_lens", "gift_speed_boots"]}
	_gs().owned_gifts.clear()
	_gs().try_merge()
	var merged: Dictionary = _gs().bench[0] if _gs().bench[0] != null else {}
	check(merged.get("star", 0) == 2, "3 liu_gregor merged into a star-2 unit")
	check(_gs().bench[1] == null and _gs().bench[2] == null, "merged source slots are emptied")
	check((merged.get("gifts", []) as Array) == ["gift_hp_plate", "gift_atk_blade", "gift_hp_plate"],
		"merge keeps the target's gifts first and up to 3 total (duplicates kept)")
	check(_gs().owned_gifts == ["gift_crit_lens", "gift_speed_boots"], "merge overflow gifts return to owned_gifts")

	# 판매: 장착 기프트는 보관함으로 돌아간다
	_gs().new_run()
	_gs().bench[0] = {"unit_id": "liu_gregor", "star": 1, "gifts": ["gift_hp_plate", "gift_mana_seed"]}
	var refund: int = _gs().sell_unit(false, 0)
	check(refund > 0 and _gs().bench[0] == null, "sell removes the unit and refunds gold")
	check(_gs().owned_gifts == ["gift_hp_plate", "gift_mana_seed"], "sold unit's gifts return to owned_gifts")

	# 기프트 효과는 적에게 붙지 않는다 (적 구성은 gifts 비어 있음)
	var enemies: Array = EnemyBuilder.build(3, 5, Enums.NodeType.ELITE)
	var enemy_gift_free := true
	for e in enemies:
		if not (e["gifts"] as Array).is_empty():
			enemy_gift_free = false
	check(enemy_gift_free, "enemy setup never carries gifts")


func _test_gift_ui() -> void:
	print("[gifts: unit stats / rest enhancement / prep UI]")
	_gs().new_run()
	var d: UnitData = _dr().get_unit("liu_gregor")
	var base := Unit.new()
	base.setup(d, 1, 0, [], {})
	var geared := Unit.new()
	geared.setup(d, 1, 0, ["gift_hp_plate", "gift_atk_blade"], {})
	check(is_equal_approx(geared.max_hp / base.max_hp, 1.1), "gift hp_plate (+10%) raises unit max hp by 10%")
	check(is_equal_approx(geared.current_atk() / base.current_atk(), 1.1), "gift atk_blade (+10%) raises unit attack by 10%")
	check(is_equal_approx(geared.hp, geared.max_hp), "unit starts at full hp with gifts")
	var plus := Unit.new()
	plus.setup(d, 1, 0, ["gift_hp_plate+"], {})
	check(is_equal_approx(plus.max_hp / base.max_hp, 1.15), "'+' rank scales hp_plate x1.5 (10% -> 15%)")
	var pp := Unit.new()
	pp.setup(d, 1, 0, ["gift_hp_plate++"], {})
	check(is_equal_approx(pp.max_hp / base.max_hp, 1.2), "'++' rank scales hp_plate x2.0 (10% -> 20%)")
	var seed_u := Unit.new()
	seed_u.setup(d, 1, 0, ["gift_mana_seed"], {})
	check(is_equal_approx(seed_u.mana, 20.0), "gift mana_seed gives 20 starting mana")
	var wing := Unit.new()
	wing.setup(d, 1, 0, ["gift_ember_wing"], {})
	check(wing.burn_bonus == 1, "gift ember_wing adds +1 burn potency on application")
	var wing2 := Unit.new()
	wing2.setup(d, 1, 0, ["gift_ember_wing++"], {})
	check(wing2.burn_bonus == 2, "'++' ember_wing scales burn bonus to 2")
	var spd := Unit.new()
	spd.setup(d, 1, 0, ["gift_speed_boots"], {})
	check(is_equal_approx(spd.atk_speed_mult, 1.08), "gift speed_boots (+8%) raises attack speed")
	var crit := Unit.new()
	crit.setup(d, 1, 0, ["gift_crit_lens"], {})
	check(is_equal_approx(crit.crit_pct, 8.0), "gift crit_lens adds 8% crit chance")
	var eff: Dictionary = _gs().gift_effective_mods(["gift_hp_plate", "gift_hp_plate+"])
	check(is_equal_approx(float(eff.get("hp_pct", 0.0)), 25.0), "gift_effective_mods sums values (10 + 15)")
	for u in [base, geared, plus, pp, seed_u, wing, wing2, spd, crit]:
		u.free()

	# 정비소 강화: 보관함 기프트 '+' -> '++' -> 최대, 장착 기프트도 대상
	_gs().new_run()
	_gs().owned_gifts.assign(["gift_hp_plate"])
	var rm := RestModal.new()
	get_tree().root.add_child(rm)
	rm.open()
	var cands: Array[Dictionary] = _gs().enhance_candidates()
	check(cands.size() == 1, "rest enhance lists owned gifts as candidates")
	rm._on_enhance_pick(cands[0])
	check(_gs().owned_gifts[0] == "gift_hp_plate+", "rest enhance adds '+' to the chosen owned gift")
	rm._on_enhance_pick(_gs().enhance_candidates()[0])
	check(_gs().owned_gifts[0] == "gift_hp_plate++", "second enhance reaches '++'")
	check(not _gs().enhance_gift_ref({"where": "owned", "index": 0}), "'++' gift cannot be enhanced further")
	_gs().bench[0] = {"unit_id": "liu_gregor", "star": 1, "gifts": ["gift_atk_blade"]}
	check(_gs().enhance_gift_ref({"where": "unit", "index": 0, "zone": "bench", "slot": 0}),
		"rest enhance can target an equipped gift")
	check((_gs().bench[0]["gifts"] as Array)[0] == "gift_atk_blade+", "equipped gift gains '+' after enhance")
	rm.queue_free()

	# 준비 화면: 기프트 패널 / 드롭 장착 / 클릭 해제 / 토글
	_gs().new_run()
	_gs().add_unit_to_bench("liu_gregor", 1)
	_gs().owned_gifts.assign(["gift_hp_plate", "gift_atk_blade"])
	var prep := PrepScreen.new()
	get_tree().root.add_child(prep)
	prep.open(Enums.NodeType.BATTLE, [])
	await get_tree().process_frame
	var panel: GiftPanel = prep.get("_gift_panel")
	check(panel != null and panel.get_child_count() > 0, "prep screen builds the gift panel")
	prep.handle_gift_drop({"kind": "gift", "gift_id": "gift_hp_plate"}, "bench", 0)
	check((_gs().bench[0]["gifts"] as Array).size() == 1 and _gs().owned_gifts.size() == 1,
		"dropping a gift card on a unit equips it")
	prep.handle_gift_drop({"kind": "gift", "gift_id": "gift_atk_blade"}, "board", 0)
	check(_gs().owned_gifts.size() == 1, "dropping on an empty board slot does not equip")
	prep.handle_unequip("bench", 0, 0)
	check((_gs().bench[0]["gifts"] as Array).is_empty() and _gs().owned_gifts.size() == 2,
		"clicking an equipped diamond returns the gift to owned_gifts")
	prep.handle_gift_drop({"kind": "gift", "gift_id": "gift_hp_plate"}, "bench", 0)
	prep.handle_gift_drop({"kind": "gift", "gift_id": "gift_atk_blade"}, "bench", 0)
	prep.handle_gift_drop({"kind": "gift", "gift_id": "gift_crit_lens"}, "bench", 0)
	check((_gs().bench[0]["gifts"] as Array).size() == 2 and _gs().owned_gifts.is_empty(),
		"drop equips up to 3 (2 here); a gift not in inventory is rejected")
	prep.handle_gift_return({"kind": "gift_equipped", "zone": "bench", "index": 0, "slot": 0})
	check(_gs().owned_gifts.size() == 1, "dragging an equipped gift onto the panel returns it to inventory")
	_gs().owned_gifts.assign(["gift_hp_plate++", "gift_bleed_fang+"])
	panel.refresh()
	check(panel.get_child_count() >= 1 and (panel._list as VBoxContainer).get_child_count() == 2,
		"gift panel lists enhanced gifts ('+' / '++') without errors")
	prep._on_gift_toggle()
	check(panel.visible and not (prep.get("_enemy_side") as Control).visible, "gift toggle shows the gift panel and hides enemy preview")
	prep._on_gift_toggle()
	check(not panel.visible and (prep.get("_enemy_side") as Control).visible, "gift toggle switches back to enemy preview")
	prep.queue_free()
	await get_tree().process_frame


# ---------------------------------------------------------------- 맵

func _test_map_walk() -> void:
	print("[map]")
	_gs().new_run()
	_gs().map_data = MapGenerator.generate(12345)
	var nodes: Array = _gs().map_data["nodes"]
	var edges: Dictionary = _gs().map_data["edges"]
	check(nodes.size() == 8 and (nodes[0] as Array).size() == 3, "map is 8 columns x 3 rows")
	var all_boss = true
	for r in range(3):
		if nodes[7][r]["type"] != Enums.NodeType.BOSS:
			all_boss = false
	check(all_boss, "last column is all BOSS")

	var inbound_ok = true
	for c in range(1, 8):
		for r in range(3):
			var has_in = false
			for pr in range(3):
				var targets: Array = edges.get("%d,%d" % [c - 1, pr], [])
				if targets.has(Vector2i(c, r)):
					has_in = true
			if not has_in:
				inbound_ok = false
	check(inbound_ok, "every node beyond column 0 has an inbound edge")

	# 경로 걷기: 0열 아무 줄에서 시작해 간선을 따라 끝까지
	var r0 = 0
	var walk_ok = true
	var c = 0
	var visited_types: Array = []
	while c < 7:
		var targets: Array = edges.get("%d,%d" % [c, r0], [])
		if targets.is_empty():
			walk_ok = false
			break
		var nxt: Vector2i = targets[randi() % targets.size()]
		c = nxt.x
		r0 = nxt.y
		visited_types.append(nodes[c][r0]["type"])
	check(walk_ok and c == 7, "walk along edges reaches the boss column (%d steps)" % visited_types.size())
	_gs().map_data.clear()


# ---------------------------------------------------------------- 전투

func _test_battle(player_setup: Array, enemy_setup: Array, boss_floor: int) -> void:
	print("[battle] enemies=%d" % enemy_setup.size())
	var ps = player_setup
	var es = enemy_setup
	if ps.is_empty():
		ps = [
			{"unit_id": "lcb_meursault", "star": 1, "gifts": ["gift_ember_wing"], "cell": Vector2i(0, 0)},
			{"unit_id": "liu_gregor", "star": 2, "gifts": [], "cell": Vector2i(0, 1)},
			{"unit_id": "otis_barber", "star": 1, "gifts": ["gift_bleed_fang"], "cell": Vector2i(0, 2)},
			{"unit_id": "w_faust", "star": 1, "gifts": [], "cell": Vector2i(0, 3)},
			{"unit_id": "liu_roja", "star": 1, "gifts": [], "cell": Vector2i(1, 0)},
			{"unit_id": "roja_princess", "star": 1, "gifts": [], "cell": Vector2i(1, 1)},
		]
	if es.is_empty():
		es = EnemyBuilder.build(2, 4, Enums.NodeType.ELITE)
	await _run_battle(ps, es, {"start_team_sp": 10})


func _test_battle_setup() -> void:
	# 보스전: 졸개+보스. 제한 시간(60초 게임 시간) 안에 반드시 종료되어야 한다.
	var boss_es: Array = EnemyBuilder.build(3, 7, Enums.NodeType.BOSS)
	var ps = [
		{"unit_id": "lcb_donquixote", "star": 2, "gifts": [], "cell": Vector2i(0, 0)},
		{"unit_id": "w_donquixote", "star": 1, "gifts": [], "cell": Vector2i(0, 1)},
		{"unit_id": "liu_ishmael", "star": 1, "gifts": [], "cell": Vector2i(1, 1)},
		{"unit_id": "gregor_priest", "star": 1, "gifts": [], "cell": Vector2i(1, 2)},
	]
	await _run_battle(ps, boss_es, {"first_battle_atk_speed_mult": 1.2})


func _run_battle(ps: Array, es: Array, mods: Dictionary) -> void:
	var board = BattleBoard.new()
	get_tree().root.add_child(board)
	board.speed_scale = 3.0
	var result = {"done": false, "won": false}
	board.battle_finished.connect(func(won: bool) -> void:
		result["done"] = true
		result["won"] = won)
	board.start(ps, es, mods)

	var t0 = Time.get_ticks_msec()
	while not bool(result["done"]) and Time.get_ticks_msec() - t0 < int(BATTLE_TIMEOUT_SEC * 1000.0):
		await get_tree().process_frame
	check(bool(result["done"]), "battle_finished fired (real %.1fs, game %.1fs, won=%s)" % [
		float(Time.get_ticks_msec() - t0) / 1000.0, board.elapsed, str(result["won"])])
	check(board.elapsed > 0.0 and board.elapsed <= BattleBoard.TIMEOUT + 1.0,
		"battle elapsed within timeout bound")
	board.queue_free()
	await get_tree().process_frame


# ---------------------------------------------------------------- 무작위 전투 (불변식 검사)

## 4v4 무작위 구성. team 0은 x 0..3, team 1은 x 4..7 칸에 배치한다.
func _random_setup(team: int, n: int) -> Array:
	var pool: Array[String] = []
	for ud in _dr().all_units():
		pool.append(ud.unit_id)
	if team == 1:
		pool.append("monster_hound")
		pool.append("monster_thug")
	var cells: Array[Vector2i] = []
	for x in range(4):
		for y in range(4):
			cells.append(Vector2i(x + (4 if team == 1 else 0), y))
	cells.shuffle()
	var out: Array = []
	for i in range(n):
		out.append({"unit_id": pool.pick_random(), "star": 1 + randi() % 2, "gifts": [], "cell": cells[i]})
	return out


## 전투를 프레임 대기 없이 step()으로 끝까지 진행하며 매 틱 불변식을 검사한다.
## 불변식: (1) 살아있는 두 유닛이 같은 논리 칸을 점유하지 않는다, (2) 각 유닛은 자기 칸에 등록되어 있다.
func _test_random_battles() -> void:
	print("[battle: 20 random 4v4, per-tick occupancy invariant]")
	var battles := 20
	var max_ticks := 20000
	var finished_count := 0
	var overlap_ticks := 0
	var reg_errors := 0
	var passing_ticks := 0
	var max_elapsed := 0.0
	var total_ticks := 0
	var wins := 0
	for i in range(battles):
		seed(7000 + i)
		var board := BattleBoard.new()
		get_tree().root.add_child(board)
		board.speed_scale = 3.0
		var counters := {"overlap": 0, "reg": 0, "passing": 0}
		board.tick_hook = func() -> void:
			var g: BoardGrid = board.grid
			if not g.overlapping_cells().is_empty():
				counters["overlap"] = int(counters["overlap"]) + 1
			for u in board.units:
				if is_instance_valid(u) and u.alive:
					if not g.units_at(u.cell).has(u):
						counters["reg"] = int(counters["reg"]) + 1
					if u.is_passing():
						counters["passing"] = int(counters["passing"]) + 1
		board.start(_random_setup(0, 4), _random_setup(1, 4), {})
		var ticks := 0
		while board.running and ticks < max_ticks:
			# 청크 단위 dt: 합(Clash) 중에는 Engine.time_scale이 0.4이므로 그 값을 곱해 실시간과 맞춘다.
			board.step((1.0 / 60.0) * Engine.time_scale)
			ticks += 1
		total_ticks += ticks
		overlap_ticks += int(counters["overlap"])
		reg_errors += int(counters["reg"])
		passing_ticks += int(counters["passing"])
		if board.is_finished():
			finished_count += 1
		if board.result_won:
			wins += 1
		max_elapsed = maxf(max_elapsed, board.elapsed)
		board.queue_free()
		await get_tree().process_frame
	Engine.time_scale = 1.0
	check(finished_count == battles, "all %d random battles terminate (finished %d)" % [battles, finished_count])
	check(max_elapsed <= BattleBoard.TIMEOUT + 0.5, "no random battle exceeds the %.0fs timeout (max %.1fs)" % [BattleBoard.TIMEOUT, max_elapsed])
	check(overlap_ticks == 0, "no two alive units share a cell at any tick (%d ticks over %d battles)" % [total_ticks, battles])
	check(reg_errors == 0, "every alive unit is registered on its own cell at every tick")
	print("  info  total ticks %d, passing-through-ally ticks %d, player wins %d/%d" % [total_ticks, passing_ticks, wins, battles])


# ---------------------------------------------------------------- 키워드 회귀 (WP-F)

func _test_keyword_regressions() -> void:
	print("[keyword regressions: burn cap / clash charge / synergy on-off finish]")
	_test_burn_cap_unit()
	_test_burn_cap_battle()
	_test_clash_charge_consumption()
	_test_synergy_on_off_finish()


## 화상 상한(P1 회귀): 기본 p 10 · c 10, 화상 T2면 p 15, 틱 주기 0.5초.
func _test_burn_cap_unit() -> void:
	var u := Unit.new()
	u.setup(_dr().get_unit("lcb_meursault"), 1, 1, [], {})
	u.status.apply(Enums.Keyword.BURN, 50, 50)
	check(u.status.get_potency(Enums.Keyword.BURN) == 10 and u.status.get_count(Enums.Keyword.BURN) == 10,
		"burn cap: p 50 / c 50 applied -> p 10 / c 10 (no synergy)")
	u.status.clear(Enums.Keyword.BURN)
	var ctx := TeamSynergy.neutral(0)
	ctx.kw_tier[Enums.Keyword.BURN] = 2
	u.status.foe_ctx = ctx
	u.status.apply(Enums.Keyword.BURN, 50, 50)
	check(u.status.get_potency(Enums.Keyword.BURN) == 15 and is_equal_approx(ctx.burn_interval(), 0.5),
		"burn cap: burn T2 -> p cap 15, tick interval 0.5s")
	u.free()


## 화상 상한을 실제 전투 30초 동안 매 틱 검사한다(시너지 켬: 상한 15, 끔: 상한 10).
func _test_burn_cap_battle() -> void:
	for synergy_on in [true, false]:
		var ps := [
			{"unit_id": "lcb_meursault", "star": 1, "gifts": [], "cell": Vector2i(2, 0)},
			{"unit_id": "liu_gregor", "star": 1, "gifts": [], "cell": Vector2i(2, 1)},
			{"unit_id": "liu_ishmael", "star": 1, "gifts": [], "cell": Vector2i(2, 2)},
			{"unit_id": "liu_roja", "star": 1, "gifts": [], "cell": Vector2i(1, 1)},
		]
		var es := [
			{"unit_id": "monster_thug", "star": 1, "gifts": [], "cell": Vector2i(5, 0)},
			{"unit_id": "monster_thug", "star": 1, "gifts": [], "cell": Vector2i(5, 1)},
			{"unit_id": "monster_thug", "star": 1, "gifts": [], "cell": Vector2i(5, 2)},
			{"unit_id": "monster_thug", "star": 1, "gifts": [], "cell": Vector2i(6, 1)},
		]
		var mods: Dictionary = {} if synergy_on else {"synergy_disable": true}
		var board := BattleBoard.new()
		get_tree().root.add_child(board)
		var seen := {"over": 0, "max_p": 0}
		board.tick_hook = func() -> void:
			for e in board.units:
				if not is_instance_valid(e) or not e.alive or e.team != 1:
					continue
				var p: int = e.status.get_potency(Enums.Keyword.BURN)
				var cap: int = e.status.foe_ctx.p_cap(Enums.Keyword.BURN)
				seen["max_p"] = maxi(int(seen["max_p"]), p)
				if p > cap:
					seen["over"] = int(seen["over"]) + 1
		seed(5150)
		board.start(ps, es, mods)
		while board.running and board.elapsed < 30.0:
			board.step((1.0 / 30.0) * Engine.time_scale)
		var label := "synergy on (cap 15)" if synergy_on else "synergy off (cap 10)"
		var cap_limit := 15 if synergy_on else 10
		check(int(seen["over"]) == 0 and int(seen["max_p"]) > 0 and int(seen["max_p"]) <= cap_limit,
			"burn p never exceeds cap over 30s, %s (max p seen %d)" % [label, int(seen["max_p"])])
		board.debug_force_result(false)
		board.queue_free()


## 합 승자만 충전을 소모해 위력에 반영하고(×1.30 @10), 패자는 충전을 보존한다(P4 회귀).
func _test_clash_charge_consumption() -> void:
	for winner_is_a in [true, false]:
		var board := BattleBoard.new()
		get_tree().root.add_child(board)
		board.start([{"unit_id": "lcb_heathcliff", "star": 1, "gifts": [], "cell": Vector2i(2, 1)}],
			[{"unit_id": "monster_thug", "star": 1, "gifts": [], "cell": Vector2i(5, 1)}],
			{"synergy_disable": true})
		var a: Unit = board.units[0]
		var b: Unit = board.units[1]
		a.status.apply(Enums.Keyword.CHARGE, 10, 0)
		var cm: ClashManager = board.clash
		cm._start(a, b)
		cm._sum_a = 1e9 if winner_is_a else 0.0
		cm._sum_b = 0.0 if winner_is_a else 1e9
		cm._resolve()
		if winner_is_a:
			var st: SkillState = a.machine.states[&"skill"]
			check(a.status.charge() == 0 and a.last_charge_used == 10,
				"clash win: winner consumes its 10 charge on resolve")
			check(is_equal_approx(st._power, 1.3), "clash win: winner skill power x1.30 from consumed charge (got %.3f)" % st._power)
		else:
			check(a.status.charge() == 10 and a.last_charge_used == 0,
				"clash loss: loser keeps its charge (no consumption)")
		board.debug_force_result(false)
		board.queue_free()


## 시너지 켬/끔 무작위 4v4가 모두 제한 시간 안에 끝난다(같은 편성·같은 시드, 8쌍).
func _test_synergy_on_off_finish() -> void:
	var pairs := 8
	var ok := {"on": 0, "off": 0}
	var worst := 0.0
	for i in range(pairs):
		seed(8800 + i)
		var ps := _random_setup(0, 4)
		var es := _random_setup(1, 4)
		for mode in ["on", "off"]:
			seed(8800 + i + 500)
			var board := BattleBoard.new()
			get_tree().root.add_child(board)
			var mods: Dictionary = {"synergy_disable": true} if mode == "off" else {}
			board.start(ps, es, mods)
			var ticks := 0
			while board.running and ticks < 6000:
				board.step((1.0 / 60.0) * Engine.time_scale)
				ticks += 1
			if board.is_finished() and board.elapsed <= BattleBoard.TIMEOUT + 0.5:
				ok[mode] = int(ok[mode]) + 1
			worst = maxf(worst, board.elapsed)
			board.debug_force_result(false)
			board.queue_free()
	Engine.time_scale = 1.0
	check(int(ok["on"]) == pairs, "synergy on: %d/%d random 4v4 battles finish within timeout" % [int(ok["on"]), pairs])
	check(int(ok["off"]) == pairs, "synergy off: %d/%d random 4v4 battles finish within timeout" % [int(ok["off"]), pairs])
	check(worst <= BattleBoard.TIMEOUT + 0.5, "all on/off battles end by %.0fs (worst %.1fs)" % [BattleBoard.TIMEOUT, worst])


# ---------------------------------------------------------------- 경로 계획 / 플레이테스트 보조

## BoardGrid.plan_approach: 아군은 통과하되 정지하지 않고, 사거리 밖/점유 칸에는 서지 않는다.
func _test_planner() -> void:
	print("[board grid planner]")
	var g := BoardGrid.new()
	g.setup(Vector2.ZERO)
	# 배치: 아군 (1,0)·(2,0), 이동자 (0,0), 적 (3,0). 아군 칸은 통과만 가능해야 한다.
	var ally_b := _fake_unit(0, Vector2i(1, 0), g)
	var ally_c := _fake_unit(0, Vector2i(2, 0), g)
	var mover := _fake_unit(0, Vector2i(0, 0), g)
	var foe := _fake_unit(1, Vector2i(3, 0), g)
	var plan: Dictionary = g.plan_approach(mover, foe.cell, 1)
	check(not plan.is_empty(), "planner finds a stop cell in range of the enemy")
	if not plan.is_empty():
		var goal: Vector2i = plan["goal"]
		check(g.can_stop(goal, mover) and BoardGrid.chebyshev(goal, foe.cell) <= 1,
			"planner goal is free and within range (goal %s)" % str(goal))
		check(goal != Vector2i(1, 0) and goal != Vector2i(2, 0), "planner never picks an ally-occupied cell as the stop")
		var path: PackedVector2Array = plan["path"]
		check(path.size() >= 1 and Vector2i(path[path.size() - 1]) == goal, "planner path ends at the goal")
	var none: Dictionary = g.plan_approach(mover, foe.cell, 0)
	check(none.is_empty(), "no reachable stop cell -> planner returns empty (unit waits, no overlap)")
	var enemy_wall := Unit.new()
	enemy_wall.team = 1
	enemy_wall.cell = Vector2i(1, 1)
	g.occupy(enemy_wall.cell, enemy_wall)
	check(not g.passable_for(Vector2i(1, 1), 0), "enemy-occupied cell is solid for allies")
	check(g.passable_for(Vector2i(1, 0), 0), "ally-occupied cell is passable (ghosting)")
	g.vacate(Vector2i(1, 1), enemy_wall)
	for u in [ally_b, ally_c, mover, foe, enemy_wall]:
		u.free()


## 격자 테스트용 최소 유닛(Unit 노드). 팀/칸을 설정하고 격자에 등록한다.
func _fake_unit(team: int, c: Vector2i, g: BoardGrid) -> Unit:
	var u := Unit.new()
	u.team = team
	u.cell = c
	g.occupy(c, u)
	return u


# ---------------------------------------------------------------- 스프라이트 스킨

## 오버라이드 페르소나를 설정한다(빈 문자열이면 해제). sprite_library.gd 는 건드리지 않는다.
func _set_skin_override(persona: String) -> void:
	Unit._skin_args_ready = true
	Unit._sprites_disabled = false
	Unit._skin_override = persona
	if not persona.is_empty():
		SpriteLibrary._ensure_skins()
		SpriteLibrary._skins[Unit.SKIN_OVERRIDE_KEY] = persona


func _make_skin_unit(team: int, star_level: int = 1, data: UnitData = null) -> Unit:
	var u := Unit.new()
	u.setup(data if data != null else _dr().get_unit("lcb_meursault"), star_level, team, [], {})
	get_tree().root.add_child(u)
	return u


func _test_skins() -> void:
	print("-- sprite skins")
	var saved_override: String = Unit._skin_override
	var saved_disabled: bool = Unit._sprites_disabled
	var saved_ready: bool = Unit._skin_args_ready
	# 스킨 없음(placeholder 경로): 어떤 unit_id도 스프라이트를 만들지 않고 예외가 없어야 한다.
	_set_skin_override("")
	# 스킨 유무와 무관하게 항상 스킨 없는 unit_id를 쓴다(에셋이 있으면 lcb_meursault에도 스킨이 생긴다).
	var probe: UnitData = _dr().get_unit("lcb_meursault").duplicate()
	probe.unit_id = "zz_no_skin_probe"
	var plain := _make_skin_unit(0, 1, probe)
	check(not plain.has_skin_sprite(), "no skin: unit has no sprite (placeholder path)")
	check(not SpriteLibrary.has_skin("no_such_unit_xyz"), "unknown unit_id: has_skin is false-safe")
	plain.queue_free()
	# --no-sprites: 오버라이드가 있어도 스킨을 끈다.
	_set_skin_override("lcb_gregor")
	Unit._sprites_disabled = true
	var off := _make_skin_unit(0)
	check(not off.has_skin_sprite() and Unit.resolve_skin_id("lcb_meursault") == "",
		"--no-sprites disables skins even with an override")
	off.queue_free()
	if SpriteLibrary.has_skin(Unit.SKIN_OVERRIDE_KEY):
		_test_skin_states()
		_test_skin_board_rate()
		_test_skin_sweep()
	else:
		print("  SKIP  skin state checks (no assets/sprites present)")
	Unit._skin_override = saved_override
	Unit._sprites_disabled = saved_disabled
	Unit._skin_args_ready = saved_ready


func _test_skin_states() -> void:
	_set_skin_override("lcb_gregor")
	var u := _make_skin_unit(0)
	check(u.has_skin_sprite() and u.sprite is AnimatedSprite2D, "skinned unit builds an AnimatedSprite2D")
	check(u.sprite.animation == "idle", "skinned unit starts in idle")
	check(is_equal_approx(u.sprite.scale.x, SpriteLibrary.get_frame_scale_px(Unit.SKIN_OVERRIDE_KEY, "idle", 0, Unit.SKIN_HEIGHT_PX)),
		"skin scale matches the uniform-body frame scale (idle frame 0)")
	check(not u.sprite.flip_h, "ally sprite is not mirrored")
	var e := _make_skin_unit(1)
	check(e.sprite.flip_h, "enemy sprite is mirrored")
	# 평타: skill_1로 재생 후 대기 복귀
	u.machine.change(&"attack")
	check(u.sprite.animation == "skill_1", "attack plays skill_1")
	u.machine.change(&"idle")
	u._sync_skin(0.0)
	check(u.sprite.animation == "idle", "attack ends back in idle")
	# 마나 스킨: star 1은 skill_2 (gif가 있을 때)
	u.machine.change(&"skill")
	var want := u.skill_anim_name(u.pick_skill())
	check(u.sprite.animation == want and SpriteLibrary.has_real_state(Unit.SKIN_OVERRIDE_KEY, want),
		"skill state plays %s (real gif)" % want)
	u.machine.change(&"idle")
	u._sync_skin(0.0)
	check(u.sprite.animation == "idle", "skill ends back in idle")
	# 피격: hurt 0.2초 후 대기
	u.take_damage(5.0, null)
	u._sync_skin(0.0)
	check(u.sprite.animation == "hurt", "damage plays hurt pose")
	u._sync_skin(0.3)
	check(u.sprite.animation == "idle", "hurt returns to idle after 0.2s")
	# 경직: hurt 유지
	u.machine.change(&"stagger")
	u._sync_skin(0.0)
	check(u.sprite.animation == "hurt", "stagger holds hurt pose")
	u.machine.change(&"idle")
	u._sync_skin(0.0)
	# 사망: dead (또는 hurt 대체)
	u.die(null)
	check(not u.alive and (u.sprite.animation == "dead" or u.sprite.animation == "hurt"),
		"death plays dead (or hurt fallback)")
	u.queue_free()
	e.queue_free()
	# 스킬 gif가 없는 페르소나: 절차적 돌진(이동 포즈)으로 대체, 기본 길이 유지
	_set_skin_override("tarae_nest_b2f_gregor")
	var t := _make_skin_unit(0)
	if not SpriteLibrary.has_real_state(Unit.SKIN_OVERRIDE_KEY, "skill_1"):
		t.start_action("skill_1", 0.9)
		check(t._lunge_proc and t.sprite.animation == "move", "missing skill_1 gif: procedural lunge on move pose")
		check(t.skill_duration(t.pick_skill()) == SkillState.DURATION, "missing skill gif keeps default skill duration")
		check(t.basic_duration() == AttackState.DURATION, "missing skill_1 gif keeps default attack duration")
	t.machine.change(&"idle")
	t._sync_skin(0.0)
	check(t.sprite.animation == "idle" and not t._lunge_proc, "after lunge, unit returns to idle")
	t.queue_free()


func _test_skin_board_rate() -> void:
	_set_skin_override("lcb_gregor")
	var board := BattleBoard.new()
	get_tree().root.add_child(board)
	board.start([{"unit_id": "lcb_meursault", "star": 1, "gifts": [], "cell": Vector2i(1, 1)}],
		[{"unit_id": "lcb_meursault", "star": 1, "gifts": [], "cell": Vector2i(6, 1)}], {})
	var bu: Unit = board.units[0]
	board.speed_scale = 2.0
	board.paused = true
	bu._sync_skin(0.0)
	check(is_equal_approx(bu.sprite.speed_scale, 0.0), "paused board freezes the sprite")
	board.paused = false
	bu._sync_skin(0.0)
	check(is_equal_approx(bu.sprite.speed_scale, 2.0), "sprite speed follows battle speed (2x)")
	board.queue_free()


## 모든 페르소나(폴더)를 한 번씩 만들고 평타/스킬/피격/사망을 돌려 예외가 없는지 본다.
func _test_skin_sweep() -> void:
	var root := SpriteLibrary._root_dir()
	var built := 0
	var total := 0
	# 페르소나 키 = skins.json의 unit_id -> persona_key 값(고유). 폼/변형 폴더(_ii, __masked 등)는 루트 페르소나를 통해서만 쓰이므로 따로 세지 않는다.
	SpriteLibrary._ensure_skins()
	var persona_keys := {}
	for uid in SpriteLibrary._skins:
		if String(uid) != Unit.SKIN_OVERRIDE_KEY:
			persona_keys[String(SpriteLibrary._skins[uid])] = true
	for d in persona_keys.keys():
		if not FileAccess.file_exists(root + "/" + d + "/meta.json"):
			continue
		total += 1
		_set_skin_override(d)
		for star_level in [1, 2, 3]:
			var u := _make_skin_unit(0, star_level)
			if u.has_skin_sprite():
				built += 1
				for sk in [u.basic_skill(), u.data.skill_2, u.data.skill_3]:
					if sk != null:
						u.start_action(u.skill_anim_name(sk), 0.9)
						u._sync_skin(0.05)
				u.take_damage(3.0, null)
				u._sync_skin(0.05)
				u.die(null)
			u.queue_free()
	check(total > 0 and built == total * 3, "all %d personas build sprites for stars 1-3 (%d built)" % [total, built])


## 일시정지 / 배속 키 / 디버그 치트 (F2~F8)
func _test_playtest_aids() -> void:
	print("[playtest aids: pause / speed keys / debug cheats]")
	seed(4242)
	var board := BattleBoard.new()
	get_tree().root.add_child(board)
	board.start(_random_setup(0, 2), _random_setup(1, 2), {})
	board.step(1.0 / 60.0)
	var e0 := board.elapsed
	check(e0 > 0.0, "battle advances while running")
	board.toggle_pause()
	board.step(0.5)
	check(board.paused and is_equal_approx(board.elapsed, e0), "Space pause freezes battle time")
	board.toggle_pause()
	board.step(1.0 / 60.0)
	check(not board.paused and board.elapsed > e0, "resume continues battle time")
	var ev := InputEventKey.new()
	ev.pressed = true
	ev.keycode = KEY_2
	board._unhandled_input(ev)
	check(is_equal_approx(board.speed_scale, 2.0), "key 2 sets 2x speed")
	ev.keycode = KEY_3
	board._unhandled_input(ev)
	check(is_equal_approx(board.speed_scale, 3.0), "key 3 sets 3x speed")
	ev.keycode = KEY_1
	board._unhandled_input(ev)
	check(is_equal_approx(board.speed_scale, 1.0), "key 1 sets 1x speed")
	ev.keycode = KEY_SPACE
	board._unhandled_input(ev)
	check(board.paused, "Space key toggles pause")
	board.debug_force_result(true)
	check(board.is_finished() and board.result_won, "debug force-win finishes the battle as a win")
	board.queue_free()
	await get_tree().process_frame

	_gs().new_run()
	var ov := DebugOverlay.new(null)
	get_tree().root.add_child(ov)
	await get_tree().process_frame
	_send_key(ov, KEY_F1)
	check(ov._help.visible, "F1 opens the debug help panel")
	_send_key(ov, KEY_F1)
	check(not ov._help.visible, "F1 closes the debug help panel")
	var gold0: int = _gs().gold
	_send_key(ov, KEY_F2)
	check(_gs().gold == gold0 + 20, "F2 adds 20 encephalin")
	_send_key(ov, KEY_F3)
	check(_gs().bench.filter(func(x): return x != null).size() >= 1, "F3 adds random units to the bench")
	var gifts0: int = _gs().owned_gifts.size()
	_send_key(ov, KEY_F4)
	check(_gs().owned_gifts.size() == gifts0 + 3, "F4 adds 3 random gifts to the inventory")
	_gs().damage_dante(40)
	_send_key(ov, KEY_F5)
	check(_gs().dante_hp == _gs().dante_max_hp, "F5 heals Dante to full")
	var shards0: int = _gs().mirror_shards
	_send_key(ov, KEY_F7)
	check(_gs().mirror_shards == shards0 + 2, "F7 adds 2 mirror shards")
	var lv0: int = _gs().bus_level
	_send_key(ov, KEY_F8)
	check(_gs().bus_level > lv0, "F8 adds bus xp and levels up (%d -> %d)" % [lv0, _gs().bus_level])
	ov.queue_free()
	await get_tree().process_frame


func _send_key(target: Node, keycode: int) -> void:
	var ev := InputEventKey.new()
	ev.pressed = true
	ev.keycode = keycode as Key
	target._unhandled_input(ev)


# ---------------------------------------------------------------- Main 전체 흐름

func _test_main_flow() -> void:
	print("[main flow]")
	var scene: PackedScene = load("res://scenes/main/Main.tscn")
	var main = scene.instantiate()
	get_tree().root.add_child(main)
	await get_tree().process_frame
	check(main.get("_screen") != null, "title screen is shown")

	main._start_new_run()
	await get_tree().process_frame
	check(main.get("_screen") is MirrorMap, "new game opens the map")
	var starters = 0
	for inst in _gs().bench:
		if inst != null:
			starters += 1
	check(starters == 2, "new game gives 2 starter units on the bench")

	# 준비 화면을 위해 벤치 유닛 하나를 보드로 옮긴다.
	for i in range(_gs().bench.size()):
		if _gs().bench[i] != null:
			_gs().move_unit("bench", i, "board", 0)
			break

	var map_nodes: Array = _gs().map_data["nodes"]
	var battle_r = -1
	var event_c = -1
	var event_r = -1
	for r in range(3):
		if map_nodes[0][r]["type"] != Enums.NodeType.EVENT and battle_r < 0:
			battle_r = r
	for c in range(8):
		for r in range(3):
			if map_nodes[c][r]["type"] == Enums.NodeType.EVENT and event_c < 0 and c > 0:
				event_c = c
				event_r = r
	check(battle_r >= 0, "column 0 has a combat node")

	# 1) 전투 노드 -> 준비 -> 전투 -> 결과
	_eb().node_chosen.emit(0, battle_r)
	await get_tree().process_frame
	check(main.get("_screen") is PrepScreen, "combat node opens prep screen")
	var prep: PrepScreen = main.get("_screen")
	prep._on_start_pressed()
	await get_tree().process_frame
	check(main.get("_screen") is BattleBoard, "prep 'start battle' launches battle")
	var board: BattleBoard = main.get("_screen")
	board.speed_scale = 3.0
	var t0 = Time.get_ticks_msec()
	while main.get("_overlay") == null and main.get("_screen") is BattleBoard \
			and Time.get_ticks_msec() - t0 < int(BATTLE_TIMEOUT_SEC * 1000.0):
		await get_tree().process_frame
	await get_tree().process_frame
	var overlay: Node = main.get("_overlay")
	check(overlay != null or _gs().dante_hp <= 0, "battle result shows income overlay (or game over)")
	if overlay != null:
		check(_gs().map_data["nodes"][0][battle_r]["visited"] == true, "combat node marked visited after battle")
		check(_gs().node_col == 0 and _gs().node_row == battle_r, "node_col/row updated after battle")
		main._go_map()
		await get_tree().process_frame
		check(main.get("_screen") is MirrorMap, "income continue returns to the map")
	else:
		main._show_gameover()
		await get_tree().process_frame

	# 2) 사건 노드 -> 모달 -> 선택 -> 확인 -> 수입
	_gs().dante_hp = 100
	_gs().gold = 20
	if event_c >= 0:
		main._go_map()
		await get_tree().process_frame
		_eb().node_chosen.emit(event_c, event_r)
		await get_tree().process_frame
		var modal = main.get("_overlay")
		check(modal is EventModal, "event node opens EventModal over the map")
		if modal is EventModal:
			modal._on_pass()
			modal._on_confirm()
			await get_tree().process_frame
			var after: Node = main.get("_overlay")
			check(after != null and not (after is EventModal), "closing event shows income overlay")
			check(_gs().map_data["nodes"][event_c][event_r]["visited"] == true, "event node marked visited")
			main._go_map()
			await get_tree().process_frame

	# 3) 정비소 모달
	_gs().dante_hp = 50
	main._open_rest()
	await get_tree().process_frame
	var rest = main.get("_overlay")
	check(rest is RestModal, "rest opens RestModal overlay")
	if rest is RestModal:
		rest._on_heal()
		check(_gs().dante_hp == 70, "rest heal restores 20 hp")
		rest._on_confirm()
		await get_tree().process_frame
		check(main.get("_overlay") != null, "closing rest shows income overlay")
	main._go_map()
	await get_tree().process_frame

	# 4) 게임오버 -> 다시 시작 / 5) 승리 화면
	_gs().dante_hp = 0
	main._show_gameover()
	await get_tree().process_frame
	check(main.get("_screen") != null and not (main.get("_screen") is MirrorMap), "game over screen shown")
	main._start_new_run()
	await get_tree().process_frame
	check(main.get("_screen") is MirrorMap and _gs().dante_hp == 100, "restart begins a fresh run")
	main._show_victory()
	await get_tree().process_frame
	main._start_new_run()
	await get_tree().process_frame
	check(main.get("_screen") is MirrorMap, "victory screen restart works")


# ---------------------------------------------------------------- 오토로드 접근자
## -s 로 실행하면 파서가 오토로드 이름을 모르므로 루트 노드에서 런타임에 가져온다.
func _gs():
	return get_tree().root.get_node("/root/GameState")


func _dr():
	return get_tree().root.get_node("/root/DataRegistry")


func _eb():
	return get_tree().root.get_node("/root/EventBus")
