extends Node
## TA-2 경제 규칙 테스트 (TFT_APPLICATION §6.2, 헤드리스).
## 실행: godot --headless --path /home/user/limchess res://scripts/dev/test_economy_tft.tscn
## 검증: 판매 환급, 벤치 가득 찬 합성 구매, 상점 잠금, 자동 배치, 기프트 강화 획득, 증강 훅,
##       키워드 시너지 보정(crown), 전투 payload, XP 곡선 v2(플래그 OFF 기본), 저장 왕복.
## 종료 코드: 실패가 하나도 없으면 0, 있으면 1.

const GS_SCRIPT := preload("res://autoload/game_state.gd")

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
	print("== TA-2 economy test start")
	_test_sell_refund()
	_test_merge_purchase()
	_test_shop_lock()
	_test_auto_fill()
	_test_gain_gift()
	_test_augment_hooks()
	_test_synergy_bonus()
	_test_battle_payload()
	_test_xp_curve()
	_test_save_roundtrip()
	print("== result: %d passed, %d failed" % [_passes, _fails])
	get_tree().quit(1 if _fails > 0 else 0)


func _gs():
	return get_tree().root.get_node("/root/GameState")


func _inst(uid: String, star: int = 1, gifts: Array = []) -> Dictionary:
	var g: Array[String] = []
	for x in gifts:
		g.append(String(x))
	return {"unit_id": uid, "star": star, "gifts": g}


## exclude에 없는 유닛 id를 n개 고른다(등록 순서).
func _others(exclude: Array, n: int) -> Array:
	var out: Array = []
	for ud in DataRegistry.all_units():
		if out.size() >= n:
			break
		if exclude.has(ud.unit_id):
			continue
		out.append(ud.unit_id)
	return out


func _count_unit(gs, uid: String) -> int:
	var n := 0
	for arr in [gs.board, gs.bench]:
		for inst in arr:
			if inst != null and String(inst["unit_id"]) == uid:
				n += 1
	return n


func _stars_of(gs, uid: String) -> Array:
	var out: Array = []
	for arr in [gs.board, gs.bench]:
		for inst in arr:
			if inst != null and String(inst["unit_id"]) == uid:
				out.append(int(inst["star"]))
	out.sort()
	return out


# ---------------------------------------------------------------- 판매 환급

func _test_sell_refund() -> void:
	print("[sell refund]")
	var gs = _gs()
	var cases := [
		["liu_gregor", 1, 2],
		["liu_roja", 2, 11],
		["lcb_meursault", 2, 3],
		["liu_gregor", 3, 17],
		["lcb_meursault", 3, 9],
	]
	for c in cases:
		gs.new_run()
		gs.bench[0] = _inst(String(c[0]), int(c[1]))
		var preview: int = gs.sell_preview(false, 0)
		var got: int = gs.sell_unit(false, 0)
		check(got == int(c[2]), "sell %s %d★ refunds %d (got %d)" % [c[0], c[1], c[2], got])
		check(preview == got, "sell_preview matches the actual refund for %s %d★" % [c[0], c[1]])


# ---------------------------------------------------------------- 벤치 가득 찬 합성 구매

func _test_merge_purchase() -> void:
	print("[merge-on-full-bench purchase]")
	var gs = _gs()
	var others := _others(["liu_gregor"], 8)

	gs.new_run()
	gs.board[0] = _inst("liu_gregor", 1)
	gs.bench[0] = _inst("liu_gregor", 1)
	for i in range(8):
		gs.bench[i + 1] = _inst(String(others[i]), 1)
	check(gs.can_accept_unit("liu_gregor"), "bench full + 2 copies of 1★: can_accept_unit true")
	check(gs.add_unit_to_bench("liu_gregor", 1), "bench full + 2 copies of 1★: add_unit_to_bench succeeds")
	check(gs.board[0] != null and int(gs.board[0]["star"]) == 2, "purchase merges into a 2★ on the board slot")
	check(gs.bench[0] == null, "merged bench copy frees one bench slot")
	check(_count_unit(gs, "liu_gregor") == 1, "liu_gregor instance count is 1 after purchase (got %d)" % _count_unit(gs, "liu_gregor"))

	var others9 := _others(["liu_gregor"], 9)
	gs.new_run()
	gs.board[0] = _inst("liu_gregor", 1)
	for i in range(9):
		gs.bench[i] = _inst(String(others9[i]), 1)
	var before := str(gs.board) + str(gs.bench) + str(gs.owned_gifts)
	check(not gs.can_accept_unit("liu_gregor"), "bench full + only one 1★ copy: can_accept_unit false")
	check(not gs.add_unit_to_bench("liu_gregor", 1), "bench full + only one 1★ copy: add_unit_to_bench false")
	check((str(gs.board) + str(gs.bench) + str(gs.owned_gifts)) == before, "failed purchase leaves state unchanged")

	gs.new_run()
	gs.bench[0] = _inst("liu_gregor", 2)
	gs.bench[1] = _inst("liu_gregor", 2)
	gs.bench[2] = _inst("liu_gregor", 1)
	gs.bench[3] = _inst("liu_gregor", 1)
	check(gs.add_unit_to_bench("liu_gregor", 1), "chain: add 1★ into an empty bench slot")
	check(_stars_of(gs, "liu_gregor") == [3], "chain: 2★×2 + 1★×3 cascades into one 3★ (got %s)" % str(_stars_of(gs, "liu_gregor")))

	gs.new_run()
	gs.board[0] = _inst("liu_gregor", 1, ["gift_hp_plate"])
	gs.bench[0] = _inst("liu_gregor", 1, ["gift_atk_blade"])
	for i in range(8):
		gs.bench[i + 1] = _inst(String(others[i]), 1)
	check(gs.add_unit_to_bench("liu_gregor", 1), "purchase merge with gifts succeeds")
	var g: Array = gs.board[0]["gifts"]
	check(g.size() == 2 and g.has("gift_hp_plate") and g.has("gift_atk_blade"),
		"purchase merge keeps the union of both copies' gifts on the target")


# ---------------------------------------------------------------- 상점 잠금

func _test_shop_lock() -> void:
	print("[shop lock]")
	var gs = _gs()
	gs.new_run()
	check(gs.toggle_shop_lock() == true and gs.shop_locked, "toggle_shop_lock turns the lock on and returns true")
	check(gs.consume_shop_lock() == true, "consume_shop_lock returns true while locked")
	check(gs.consume_shop_lock() == false and not gs.shop_locked, "lock is released after one round (second consume false)")


# ---------------------------------------------------------------- 자동 배치

func _test_auto_fill() -> void:
	print("[auto fill]")
	var gs = _gs()
	gs.new_run()
	gs.bus_level = 5
	gs.board[3] = _inst("w_faust", 1)
	gs.board[7] = _inst("liu_gregor", 1)
	gs.bench[0] = _inst("lcb_meursault", 1)
	gs.bench[1] = _inst("liu_roja", 1)
	gs.bench[2] = _inst("otis_barber", 1)
	gs.bench[3] = _inst("liu_ishmael", 1)
	var placed: int = gs.auto_fill_board()
	check(placed == 3, "auto fill places up to the board limit (3 free slots) (got %d)" % placed)
	check(gs.board[4] != null and String(gs.board[4]["unit_id"]) == "liu_roja", "liu_roja (range 3) goes to col 0 first")
	check(gs.board[6] != null and String(gs.board[6]["unit_id"]) == "liu_ishmael", "liu_ishmael (range 2) goes to col 2")
	check(gs.board[11] != null and String(gs.board[11]["unit_id"]) == "otis_barber", "otis_barber (range 1) goes to col 3, row 2")
	check(gs.count_board_units() == 5, "board holds 5 units after auto fill")
	check(gs.bench[0] != null and String(gs.bench[0]["unit_id"]) == "lcb_meursault" and gs.bench[1] == null and gs.bench[2] == null and gs.bench[3] == null,
		"only the cheapest unit (lcb_meursault) stays on the bench")

	gs.new_run()
	gs.bus_level = 5
	gs.board_auto_fill = false
	gs.bench[0] = _inst("liu_roja", 1)
	check(gs.auto_fill_board() == 0 and gs.bench[0] != null, "board_auto_fill=false: auto fill does nothing")
	gs.board_auto_fill = true


# ---------------------------------------------------------------- 기프트 획득 (강화)

func _test_gain_gift() -> void:
	print("[gain_gift]")
	var gs = _gs()

	gs.new_run()
	gs.owned_gifts.clear()
	gs.owned_gifts.append("gift_hp_plate")
	var r1: String = gs.gain_gift("gift_hp_plate")
	check(r1 == "gift_hp_plate+" and gs.owned_gifts == ["gift_hp_plate+"],
		"owned gift_hp_plate + gain → owned becomes gift_hp_plate+ (got %s)" % r1)

	gs.new_run()
	gs.board[0] = _inst("liu_gregor", 1, ["gift_hp_plate+"])
	gs.owned_gifts.clear()
	gs.owned_gifts.append("gift_hp_plate")
	var r2: String = gs.gain_gift("gift_hp_plate")
	check(r2 == "gift_hp_plate++" and (gs.board[0]["gifts"] as Array) == ["gift_hp_plate++"],
		"equipped gift_hp_plate+ is preferred and becomes ++ (got %s)" % r2)
	check(gs.owned_gifts == ["gift_hp_plate"], "owned copy is untouched when an equipped copy is enhanced")

	gs.new_run()
	gs.owned_gifts.clear()
	gs.owned_gifts.append("gift_hp_plate++")
	var r3: String = gs.gain_gift("gift_hp_plate")
	check(r3 == "gift_hp_plate" and gs.owned_gifts == ["gift_hp_plate++", "gift_hp_plate"],
		"all copies at ++: the gift is added to owned_gifts as a new base copy")


# ---------------------------------------------------------------- 증강 훅

func _test_augment_hooks() -> void:
	print("[augment hooks]")
	var gs = _gs()

	gs.new_run()
	gs.augment_mods = {"interest_cap": 2}
	gs.gold = 70
	var inc: Dictionary = gs.end_round_income()
	check(int(inc["interest"]) == 7, "interest cap 5 + 2: 70 gold gives interest 7 (got %d)" % int(inc["interest"]))

	gs.new_run()
	gs.augment_mods = {"flat_income": 3}
	gs.gold = 0
	inc = gs.end_round_income()
	check(int(inc["total"]) == 8, "flat_income +3 adds to base 5 → total 8 (got %d)" % int(inc["total"]))

	gs.new_run()
	gs.augment_mods = {"free_reroll": 1}
	gs.free_rerolls = 0
	gs.end_round_income()
	check(gs.free_rerolls == 2, "free_reroll +1 adds to the base reroll (1 + 1 = 2) (got %d)" % gs.free_rerolls)

	gs.new_run()
	gs.round_no = 0
	gs.end_round_income()
	gs.end_round_income()
	gs.end_round_income()
	check(gs.round_no == 3, "round_no increments once per end_round_income (got %d)" % gs.round_no)

	gs.new_run()
	gs.bus_level = 9
	check(gs.get_max_units_on_board() == 9, "bus 9 without board_slots: limit 9")
	gs.augment_mods = {"board_slots": 1}
	check(gs.get_max_units_on_board() == 10, "bus 9 + board_slots 1: limit 10 (cap)")
	gs.bus_level = 3
	check(gs.get_max_units_on_board() == 4, "bus 3 + board_slots 1: limit 4")


# ---------------------------------------------------------------- 키워드 시너지 보정

func _test_synergy_bonus() -> void:
	print("[synergy bonus / crown]")
	var gs = _gs()

	gs.new_run()
	gs.board[0] = _inst("liu_gregor", 1)
	gs.augment_mods = {"synergy_bonus": {"BURN": 1}}
	var syn: Dictionary = gs.compute_synergies()
	check(int(syn["BURN"]["count"]) == 2 and int(syn["BURN"]["tier"]) == 2,
		"synergy_bonus BURN +1 on one BURN unit: count 2, tier 2 (got %s)" % str(syn["BURN"]))

	gs.new_run()
	gs.board[0] = _inst("liu_gregor", 1)
	gs.board[1] = _inst("liu_ishmael", 1)
	gs.board[2] = _inst("otis_barber", 1)
	gs.augment_mods = {"crown": 1}
	syn = gs.compute_synergies()
	check(int(syn["BURN"]["count"]) == 4, "crown on top BURN (2 units): BURN count 4 (got %d)" % int(syn["BURN"]["count"]))
	check(int(syn["BLEED"]["count"]) == 1, "crown does not touch other keywords (BLEED stays 1)")
	check(gs.effective_synergy_bonus() == {"BURN": 2}, "effective_synergy_bonus reports crown as {BURN: 2}")


# ---------------------------------------------------------------- 전투 payload

func _test_battle_payload() -> void:
	print("[battle payload]")
	var gs = _gs()
	gs.new_run()
	gs.battle_modifiers = {"start_team_sp": 10}
	gs.augment_mods = {"start_team_sp": 5, "synergy_bonus": {"BURN": 1}, "clash_loss_half_power": true}
	var p: Dictionary = gs.battle_payload_modifiers()
	check(int(p["start_team_sp"]) == 15, "start_team_sp adds battle (10) + augment (5) = 15 (got %s)" % str(p["start_team_sp"]))
	check((p["synergy_bonus"] as Dictionary)[0] == {"BURN": 1}, "payload synergy_bonus is {0: effective bonus}")
	check(bool(p["clash_loss_half_power"]), "clash_loss_half_power is ORed into the payload")
	check(int(gs.battle_modifiers["start_team_sp"]) == 10 and not gs.battle_modifiers.has("synergy_bonus"),
		"battle_modifiers original is not modified by the payload build")


# ---------------------------------------------------------------- XP 곡선

func _test_xp_curve() -> void:
	print("[xp curve]")
	var gs = _gs()
	check(GS_SCRIPT.XP_CURVE_V2 == false, "XP_CURVE_V2 flag is OFF by default")
	check(gs.xp_to_next_level(3) == 4 and gs.xp_to_next_level(4) == 4, "v1 table: 3→4 = 4, 4→5 = 4")
	check(gs.xp_to_next_level(3, true) == 4 and gs.xp_to_next_level(4, true) == 6 and gs.xp_to_next_level(5, true) == 10,
		"v2 table: 3→4 = 4, 4→5 = 6, 5→6 = 10")
	var total := 0
	for l in range(3, 9):
		total += gs.xp_to_next_level(l, true)
	check(total == 94, "v2 table: L3→L9 total XP = 94 (got %d)" % total)

	gs.new_run()
	gs.bus_level = 3
	gs.bus_xp = 0
	gs.add_bus_xp(4)
	check(gs.bus_level == 4, "v1 (flag off): 4 XP at L3 levels up to L4")


# ---------------------------------------------------------------- 저장 왕복

func _test_save_roundtrip() -> void:
	print("[save roundtrip]")
	var gs = _gs()
	gs.new_run()
	gs.shop_locked = true
	gs.rival_holdings = {"liu_gregor": 2}
	gs.augments.append("aug_lcb_accounting")
	gs.augment_mods = {"interest_cap": 2}
	gs.board_auto_fill = false
	gs.run_seed = 42
	var d: Dictionary = gs.save_to_dict()
	gs.new_run()
	gs.load_from_dict(d)
	check(gs.shop_locked == true, "shop_locked survives save/load")
	check(gs.rival_holdings == {"liu_gregor": 2}, "rival_holdings survives save/load")
	check(gs.augments == ["aug_lcb_accounting"], "augments survives save/load")
	check(gs.augment_mods == {"interest_cap": 2}, "augment_mods survives save/load")
	check(gs.board_auto_fill == false and gs.run_seed == 42, "board_auto_fill and run_seed survive save/load")
	gs.board_auto_fill = true
	gs.new_run()
