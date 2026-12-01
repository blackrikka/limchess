extends Node
## CV-1 수용 테스트 (docs/CLASH_V3.md §6.3 E1~E5 + pick_kind 단위 단언). 순수 함수만 호출.
## 실행: godot --headless --path /home/user/limchess res://scripts/dev/test_engage_rules.tscn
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


func _v_eq(v: Vector2, x: float, y: float) -> bool:
	return v.distance_to(Vector2(x, y)) < 0.001


func _run() -> void:
	await get_tree().process_frame
	print("== test_engage_rules start")
	_e1_contact_offsets()
	_e2_sp_table()
	_e3_hit_mult()
	_e4_resolver()
	_e5_symmetric_duel()
	_pick_kind_units()
	print("== test_engage_rules: %d passed, %d failed" % [_passes, _fails])
	get_tree().quit(1 if _fails > 0 else 0)


# E1: 접촉 오프셋 (rules)
func _e1_contact_offsets() -> void:
	print("[E1 contact offsets]")
	var r: Array
	r = EngageRules.contact_offsets(Vector2i(2, 1), Vector2i(3, 1), 0)
	check(_v_eq(r[0], 28, 0) and _v_eq(r[1], -28, 0), "horizontal (2,1)-(3,1) = (+28,0)/(-28,0)")
	r = EngageRules.contact_offsets(Vector2i(2, 1), Vector2i(3, 2), 0)
	check(_v_eq(r[0], 28, 22) and _v_eq(r[1], -28, -22), "diagonal (2,1)-(3,2) = (+28,+22)/(-28,-22)")
	r = EngageRules.contact_offsets(Vector2i(2, 1), Vector2i(2, 2), 0)
	check(_v_eq(r[0], -10, 22) and _v_eq(r[1], 10, -22), "same column (2,1)-(2,2) team0 = (-10,+22)/(+10,-22)")
	r = EngageRules.contact_offsets(Vector2i(2, 1), Vector2i(2, 2), 1)
	check(_v_eq(r[0], 10, 22) and _v_eq(r[1], -10, -22), "same column team1 mirrors sidestep")
	r = EngageRules.contact_offsets(Vector2i(2, 1), Vector2i(4, 1), 0)
	check(_v_eq(r[0], 0, 0) and _v_eq(r[1], 0, 0), "REACH distance 2 has zero slide")
	check(EngageRules.engage_kind(Vector2i(0, 0), Vector2i(1, 1)) == &"melee", "engage_kind d=1 melee")
	check(EngageRules.engage_kind(Vector2i(0, 0), Vector2i(2, 0)) == &"reach", "engage_kind d=2 reach")
	check(EngageRules.engage_kind(Vector2i(0, 0), Vector2i(3, 0)) == &"", "engage_kind d=3 none")


# E2: 경합 합 SP 구간표 (rules)
func _e2_sp_table() -> void:
	print("[E2 sp_gain_light]")
	var w := &"win"
	var l := &"lose"
	check(EngageRules.sp_gain_light(0, w, false) == 3 and EngageRules.sp_gain_light(0, l, false) == 2, "SP 0 win/lose 3/2")
	check(EngageRules.sp_gain_light(19, w, false) == 3 and EngageRules.sp_gain_light(19, l, false) == 2, "SP 19 win/lose 3/2")
	check(EngageRules.sp_gain_light(20, w, false) == 2 and EngageRules.sp_gain_light(20, l, false) == 1, "SP 20 win/lose 2/1")
	check(EngageRules.sp_gain_light(29, w, false) == 1 and EngageRules.sp_gain_light(29, l, false) == 1, "SP 29 win/lose 1(capped)/1")
	check(EngageRules.sp_gain_light(30, w, false) == 0 and EngageRules.sp_gain_light(30, l, false) == 0, "SP 30 win/lose 0/0")
	check(EngageRules.sp_gain_light(-10, w, false) == 4 and EngageRules.sp_gain_light(-10, l, false) == 3, "SP -10 win/lose 4/3")
	check(EngageRules.sp_gain_light(0, w, true) == 1 and EngageRules.sp_gain_light(0, l, true) == 1, "sinking SP 0 win/lose 1/1")
	check(EngageRules.sp_gain_light(0, &"draw", false) == 2, "draw uses loser column (2)")
	check(EngageRules.sp_gain_light(-10, w, true) == 1 and EngageRules.sp_gain_light(-10, l, true) == 1, "sinking negative band has no rubber band (+1/+1)")


# E3: 승자 타격 배율
func _e3_hit_mult() -> void:
	print("[E3 clash_hit_mult]")
	var expect := [2.0, 2.25, 2.35, 2.4]
	var ok := true
	for i in 4:
		if absf(EngageRules.clash_hit_mult(i + 1) - float(expect[i])) > 0.0001:
			ok = false
	check(ok, "CLASH_HIT_MULT coins 1..4 = [2.0, 2.25, 2.35, 2.4]")
	check(absf(EngageRules.clash_hit_mult(7) - 2.4) < 0.0001, "coins 7 -> 2.4")


# E4: ClashResolver 결정성 · 동점 · 6라운드 종결
func _e4_resolver() -> void:
	print("[E4 ClashResolver]")
	var a := {"base": 1, "coin_power": 2, "coins": 3, "sp": 10, "mult": 1.5}
	var b := {"base": 1, "coin_power": 2, "coins": 3, "sp": -5, "mult": 1.2}
	var r1 := ClashResolver.resolve(a, b, _rng(777))
	var r2 := ClashResolver.resolve(a, b, _rng(777))
	check(var_to_str(r1) == var_to_str(r2), "same seed reproduces identical result")

	var tie_ok := true
	var res := ClashResolver.resolve({"base": 0, "coin_power": 0, "coins": 3, "sp": 0, "mult": 1.0},
			{"base": 0, "coin_power": 0, "coins": 3, "sp": 0, "mult": 1.0}, _rng(1))
	for rd in res["rounds"]:
		if String(rd["lost"]) != "tie":
			tie_ok = false
	check(tie_ok and (res["rounds"] as Array).size() == 6, "all-tie rounds: 6 rounds, every round lost=tie")
	check(int(res["a_coins_left"]) == 3 and int(res["b_coins_left"]) == 3, "tie rounds leave coins unchanged")
	check(res["winner"] == "draw", "6 equal rounds, light (tie_winner \"\") -> draw")
	var hres := ClashResolver.resolve({"base": 0, "coin_power": 0, "coins": 3, "sp": 0, "mult": 1.0},
			{"base": 0, "coin_power": 0, "coins": 3, "sp": 0, "mult": 1.0}, _rng(1), 6, "a")
	check(hres["winner"] == "a", "6 equal rounds, heavy (tie_winner a) -> a")

	var dom := ClashResolver.resolve({"base": 10, "coin_power": 0, "coins": 2, "sp": 0, "mult": 1.0},
			{"base": 0, "coin_power": 0, "coins": 3, "sp": 0, "mult": 1.0}, _rng(5))
	check(dom["winner"] == "a" and int(dom["a_coins_left"]) == 2 and int(dom["b_coins_left"]) == 0,
			"dominant side wins when opponent reaches 0 coins (b loses 1 per round)")
	check((dom["rounds"] as Array).size() == 3, "b coin count 3 -> 3 rounds")
	var rd0: Dictionary = (dom["rounds"] as Array)[0]
	check(String(rd0["lost"]) == "b" and absf(float(rd0["a_power"]) - 10.0) < 0.0001, "round power = (base + heads*cp) * mult")


# E5: 대칭 2코인 몬테카를로 (20000회)
func _e5_symmetric_duel() -> void:
	print("[E5 symmetric 2-coin duel]")
	var rng := _rng(20260101)
	var n := 20000
	var wa := 0
	var wb := 0
	var draws := 0
	var k_sum := 0.0
	var k_n := 0
	var side := {"base": 0, "coin_power": 1, "coins": 2, "sp": 0, "mult": 1.0}
	for i in n:
		var r := ClashResolver.resolve(side, side, rng)
		match String(r["winner"]):
			"a":
				wa += 1
				k_sum += int(r["a_coins_left"])
				k_n += 1
			"b":
				wb += 1
				k_sum += int(r["b_coins_left"])
				k_n += 1
			_:
				draws += 1
	var p_win := float(wa) / n
	var p_draw := float(draws) / n
	var ek := k_sum / maxi(k_n, 1)
	print("    P(win side a)=%.4f P(draw)=%.4f E[k|win]=%.3f" % [p_win, p_draw, ek])
	check(p_win >= 0.47 and p_win <= 0.50, "P(win) per side in [0.47, 0.50] (got %.4f)" % p_win)
	check(p_draw >= 0.02 and p_draw <= 0.06, "P(draw) in [0.02, 0.06] (got %.4f)" % p_draw)
	check(ek >= 1.78 and ek <= 1.88, "E[k|win] in [1.78, 1.88] (got %.3f)" % ek)
	check(wa + wb + draws == n, "outcomes partition all runs")


# pick_kind 단위 단언 (§2.2)
func _pick_kind_units() -> void:
	print("[pick_kind]")
	var rng := _rng(42)
	var base := {"meter": 0.5, "swing_a": 1.0, "swing_b": 0.6, "stun_a": false, "stun_b": false,
			"last": -1, "window": false, "kind": &"melee"}

	var r := EngageRules.pick_kind(base, rng)
	check(r["kind"] == &"ar" and int(r["attacker"]) == 0, "ready a (1.0) vs b (0.6) -> AR attacker 0")
	check(absf(float(r["meter"]) - (0.5 + 0.34)) <= 0.08 + 0.0001, "AR adds melee step within jitter")

	var d := base.duplicate()
	d["swing_a"] = 0.6; d["swing_b"] = 1.0
	r = EngageRules.pick_kind(d, rng)
	check(r["kind"] == &"ar" and int(r["attacker"]) == 1, "bigger ready swing (b) attacks")

	d = base.duplicate()
	d["swing_a"] = 1.0; d["swing_b"] = 1.0; d["last"] = 0
	r = EngageRules.pick_kind(d, rng)
	check(r["kind"] == &"ar" and int(r["attacker"]) == 1, "equal swings: not last attacker (0) -> 1")

	d = base.duplicate()
	d["swing_a"] = 1.0; d["swing_b"] = 1.0; d["last"] = 1
	r = EngageRules.pick_kind(d, rng)
	check(int(r["attacker"]) == 0, "equal swings: last 1 -> attacker 0")

	d = base.duplicate()
	d["meter"] = 1.0; d["swing_a"] = 0.6; d["swing_b"] = 0.6
	r = EngageRules.pick_kind(d, rng)
	check(r["kind"] == &"clash" and int(r["attacker"]) == -1, "meter 1.0, both swing >= 0.5 -> CLASH")
	check(absf(float(r["meter"]) - 0.34) <= 0.08 + 0.0001, "CLASH meter = 1.0 - 1.0 + melee step (+jitter)")

	d = base.duplicate()
	d["meter"] = 1.0; d["swing_a"] = 0.4; d["swing_b"] = 1.0
	r = EngageRules.pick_kind(d, rng)
	check(r["kind"] == &"ar" and int(r["attacker"]) == 1, "meter ready but a below CLASH_JOIN -> AR")

	d = base.duplicate()
	d["meter"] = 0.3; d["swing_a"] = 1.0; d["swing_b"] = 0.6; d["window"] = true
	r = EngageRules.pick_kind(d, rng)
	var expect_lo := 0.3 + 0.34 + 0.12 - 0.08
	var expect_hi := 0.3 + 0.34 + 0.12 + 0.08
	check(r["kind"] == &"ar" and float(r["meter"]) >= expect_lo - 0.0001 and float(r["meter"]) <= expect_hi + 0.0001,
			"window bonus +0.12 applied on AR")

	d = base.duplicate()
	d["meter"] = 0.2; d["swing_a"] = 0.5; d["swing_b"] = 0.5
	r = EngageRules.pick_kind(d, rng)
	check(r["kind"] == &"none" and absf(float(r["meter"]) - 0.2) < 0.0001, "no one ready -> none, meter unchanged")

	d = base.duplicate()
	d["stun_a"] = true; d["swing_a"] = 1.0; d["meter"] = 1.0; d["swing_b"] = 1.0
	r = EngageRules.pick_kind(d, rng)
	check(r["kind"] == &"ar" and int(r["attacker"]) == 1, "stunned a never clashes or attacks; b does AR")

	d = base.duplicate()
	d["first"] = true; d["meter"] = 1.0; d["swing_a"] = 0.0; d["swing_b"] = 0.0
	r = EngageRules.pick_kind(d, rng)
	check(r["kind"] == &"clash", "first exchange of an engagement is always CLASH")

	d = base.duplicate()
	d["kind"] = &"reach"; d["meter"] = 0.0; d["swing_a"] = 1.0; d["swing_b"] = 0.0
	r = EngageRules.pick_kind(d, rng)
	check(absf(float(r["meter"]) - 0.25) <= 0.08 + 0.0001, "REACH uses 0.25 meter step")


func _rng(seed_v: int) -> RandomNumberGenerator:
	var g := RandomNumberGenerator.new()
	g.seed = seed_v
	return g
