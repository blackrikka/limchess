extends Node
## FR-A 라운드 코어 테스트 (FORMAT_REDESIGN §5.5 A, 헤드리스).
## 실행: godot --headless --path <repo> res://scripts/dev/test_round_core.tscn
## 검증: 25라운드 일정, VS 11회, 손실 피해 표, 연승은 VS만, 기본 수입/패시브 XP, 무료 리롤,
##       FLEX 루트 결정성·레인 규칙·치환/점프, RoundDirector 흐름(재도전, 탈락, 저장 왕복).
## 종료 코드: 실패가 없으면 0, 있으면 1.

var _passes := 0
var _fails := 0


## 라이벌 로스터 목업: RoundDirector의 로스터 계약(FR-B RivalRoster와 같은 메서드 이름)을 구현한다.
class MockRoster extends RefCounted:
	var ids: Array = []
	var hp: Dictionary = {}
	var alive: Dictionary = {}
	var pick_log: Array = []
	var resolve_log: Array = []
	var sim_calls: int = 0
	var evolve_calls: int = 0
	var next_pick: int = 0

	func reset(_run_seed: int, count: int) -> void:
		ids = []
		hp = {}
		alive = {}
		for i in range(count):
			var id := "r%d" % i
			ids.append(id)
			hp[id] = 100
			alive[id] = true

	func pick_opponent(label: String, _player_hp: int) -> String:
		pick_log.append(label)
		for k in range(ids.size()):
			var id: String = ids[(next_pick + k) % ids.size()]
			if bool(alive[id]):
				next_pick += 1
				return id
		return RoundTypes.MIRROR_ECHO_ID

	func resolve_vs_round(label: String, opponent_id: String, player_won: bool, player_survivors: Array) -> Dictionary:
		sim_calls += 1
		var info := RoundInfo.new()
		info.stage = int(label.substr(0, 1))
		info.resolved_type = RoundTypes.RoundType.VS
		var dmg := 0
		var elim := false
		if player_won and hp.has(opponent_id) and bool(alive[opponent_id]):
			dmg = RoundRules.loss_damage(info, player_survivors)
			hp[opponent_id] = maxi(0, int(hp[opponent_id]) - dmg)
			if int(hp[opponent_id]) <= 0:
				alive[opponent_id] = false
				elim = true
		resolve_log.append([label, opponent_id, player_won, dmg])
		return {"rival_damage": dmg, "opponent_eliminated": elim, "others": [], "alive": alive_count()}

	func kill(id: String) -> void:
		alive[id] = false

	func alive_count() -> int:
		var n := 0
		for id in ids:
			if bool(alive[id]):
				n += 1
		return n

	func player_placement(player_hp: int) -> int:
		if player_hp <= 0:
			return alive_count() + 1
		var higher := 0
		for id in ids:
			if bool(alive[id]) and int(hp[id]) > player_hp:
				higher += 1
		return higher + 1

	func snapshot() -> Array:
		var out: Array = []
		for id in ids:
			out.append({"id": id, "hp": int(hp[id]), "alive": bool(alive[id])})
		return out

	func evolve_all(_label: String) -> void:
		evolve_calls += 1

	func board_of(_id: String) -> Array:
		return []

	func to_dict() -> Dictionary:
		return {"ids": ids.duplicate(), "hp": hp.duplicate(), "alive": alive.duplicate(), "next_pick": next_pick}

	func load_from_dict(d: Dictionary) -> void:
		ids = Array(d.get("ids", [])).duplicate()
		hp = {}
		for k in Dictionary(d.get("hp", {})):
			hp[k] = int(d["hp"][k])
		alive = {}
		for k in Dictionary(d.get("alive", {})):
			alive[k] = bool(d["alive"][k])
		next_pick = int(d.get("next_pick", 0))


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
	print("== FR-A round core test start")
	_test_schedule()
	_test_income_xp_streak()
	_test_loss_damage()
	_test_route()
	_test_director_basic()
	_test_director_autoplay()
	_test_director_retry_and_end()
	_test_director_flex_branches()
	_test_save_roundtrip()
	_test_real_roster()
	print("== result: %d passed, %d failed" % [_passes, _fails])
	get_tree().quit(1 if _fails > 0 else 0)


func _json(v: Variant) -> String:
	return JSON.stringify(v, "", true)


func _rounds() -> Array[RoundInfo]:
	return RoundSchedule.build_run()


func _count_type(rounds: Array, t: int) -> int:
	var n := 0
	for r in rounds:
		if (r as RoundInfo).type == t:
			n += 1
	return n


func _by_label(rounds: Array, label: String) -> RoundInfo:
	for r in rounds:
		if (r as RoundInfo).label == label:
			return r
	return null


func _surv(star: int, cost: int) -> Dictionary:
	return {"unit_id": "", "star": star, "cost": cost}


# ------------------------------------------------------------------ 1. 일정

func _test_schedule() -> void:
	print("-- schedule")
	var rounds := _rounds()
	check(rounds.size() == 25, "build_run() returns 25 rounds (got %d)" % rounds.size())

	var expected: Array = []
	for s in range(1, 4):
		var n: int = RoundTypes.STAGE_LENGTHS[s - 1]
		for i in range(1, n + 1):
			expected.append("%d-%d" % [s, i])
	var labels: Array = []
	for r in rounds:
		labels.append((r as RoundInfo).label)
	check(labels == expected, "labels are 1-1..1-9, 2-1..2-8, 3-1..3-8 in order")

	var idx_ok := true
	for i in range(rounds.size()):
		if (rounds[i] as RoundInfo).global_index != i:
			idx_ok = false
	check(idx_ok, "global_index is 0..24 sequential")

	var vs_labels: Array = []
	for r in rounds:
		if (r as RoundInfo).type == RoundTypes.RoundType.VS:
			vs_labels.append((r as RoundInfo).label)
	check(vs_labels.size() == 11, "VS rounds = 11 (got %d)" % vs_labels.size())
	check(vs_labels == ["1-5", "1-7", "1-8", "2-1", "2-2", "2-4", "2-6", "3-1", "3-2", "3-4", "3-6"],
		"VS rounds are the documented 11 labels")
	check(_count_type(rounds, RoundTypes.RoundType.CREEP) == 3, "CREEP rounds = 3")
	check(_count_type(rounds, RoundTypes.RoundType.FLEX) == 5, "FLEX rounds = 5")
	check(_count_type(rounds, RoundTypes.RoundType.BOSS) == 3, "BOSS rounds = 3")
	check(_count_type(rounds, RoundTypes.RoundType.CAROUSEL) == 2, "CAROUSEL rounds = 2")
	check(_count_type(rounds, RoundTypes.RoundType.OPENING) == 1, "OPENING round = 1")

	check(RoundSchedule.label_of(2, 4) == "2-4" and RoundSchedule.label_of(3, 8) == "3-8", "label_of(stage, idx)")
	var r12 := _by_label(rounds, "1-2")
	check(r12.prep_sec == 20.0 and r12.battle_cap == 30.0, "1-2 prep 20 s, cap 30 s")
	var r11 := _by_label(rounds, "1-1")
	check(r11.prep_sec == 20.0 and r11.battle_cap == 0.0, "1-1 prep 20 s, no battle cap")
	var r38 := _by_label(rounds, "3-8")
	check(r38.prep_sec == 45.0 and r38.battle_cap == 75.0, "3-8 prep 45 s, cap 75 s")
	var r19 := _by_label(rounds, "1-9")
	check(r19.prep_sec == 40.0 and r19.battle_cap == 60.0, "1-9 boss prep 40 s, cap 60 s")
	check(_by_label(rounds, "1-4").power_index == 4.5, "PI of 1-4 = 4.5")
	check(_by_label(rounds, "2-8").power_index == 17.0, "PI of 2-8 = 17")
	check(_by_label(rounds, "3-8").power_index == 28.0, "PI of 3-8 = 28")
	check(_by_label(rounds, "1-5").encounter_id == "" and _by_label(rounds, "1-2").encounter_id == "creep_1_2",
		"encounter ids: VS empty, creep_1_2")
	check(_by_label(rounds, "1-9").encounter_id == "boss_f1" and _by_label(rounds, "3-8").encounter_id == "boss_f3",
		"boss encounter ids boss_f1 / boss_f3")


# ------------------------------------------------------------------ 2. 수입 / XP / 연승 / 리롤

func _test_income_xp_streak() -> void:
	print("-- income / xp / streak / reroll")
	var rounds := _rounds()
	check(_by_label(rounds, "1-1").base_income == 0, "base income 1-1 = 0")
	check(_by_label(rounds, "1-2").base_income == 2, "base income 1-2 = 2")
	check(_by_label(rounds, "1-3").base_income == 2, "base income 1-3 = 2")
	check(_by_label(rounds, "1-4").base_income == 3, "base income 1-4 = 3")
	check(_by_label(rounds, "1-5").base_income == 5, "base income 1-5 = 5")
	check(_by_label(rounds, "2-1").base_income == 5, "base income 2-1 = 5")
	check(_by_label(rounds, "3-7").base_income == 5, "base income 3-7 = 5")

	var xp_ok := true
	var xp_sum := 0
	for r in rounds:
		var info: RoundInfo = r
		var want := 0 if info.global_index == 0 else 2
		if RoundRules.passive_xp(info) != want:
			xp_ok = false
		xp_sum += RoundRules.passive_xp(info)
	check(xp_ok, "passive_xp: 0 for 1-1, 2 for every other round")
	check(xp_sum == 48, "total passive XP over the run = 48 (got %d)" % xp_sum)

	var streak_ok := true
	var streak_n := 0
	for r in rounds:
		var info: RoundInfo = r
		var is_vs := info.type == RoundTypes.RoundType.VS
		if RoundRules.affects_streak(info) != is_vs:
			streak_ok = false
		if RoundRules.affects_streak(info):
			streak_n += 1
	check(streak_ok and streak_n == 11, "only VS rounds affect streak (count %d)" % streak_n)

	var reroll_n := 0
	for r in rounds:
		if RoundRules.grants_free_reroll(r):
			reroll_n += 1
	check(reroll_n == 8, "free reroll rounds = OPENING 1 + CAROUSEL 2 + FLEX 5 = 8 (got %d)" % reroll_n)
	check(RoundRules.grants_free_reroll(_by_label(rounds, "1-1")), "1-1 (OPENING) grants free reroll")
	check(not RoundRules.grants_free_reroll(_by_label(rounds, "1-5")), "VS grants no free reroll")


# ------------------------------------------------------------------ 3. 손실 피해

func _test_loss_damage() -> void:
	print("-- loss damage")
	var rounds := _rounds()
	var c1: Array = DataRegistry.units_of_cost(1)
	var c4: Array = DataRegistry.units_of_cost(4)
	check(not c1.is_empty() and not c4.is_empty(), "roster has cost-1 and cost-4 units for registry lookup")
	var uid1: String = c1[0].unit_id if not c1.is_empty() else "x"
	var uid4: String = c4[0].unit_id if not c4.is_empty() else "x"

	var vs24 := _by_label(rounds, "2-4")
	var doc_example := [{"unit_id": uid1, "star": 2}, {"unit_id": uid1, "star": 1}, {"unit_id": uid4, "star": 1}]
	check(RoundRules.loss_damage(vs24, doc_example) == 10,
		"VS 2층 [2★ 코1, 1★ 코1, 4코 1★] = 5+2+1+2 = 10 (registry cost)")
	var explicit := [{"star": 2, "cost": 1}, {"star": 1, "cost": 1}, {"star": 1, "cost": 4}]
	check(RoundRules.loss_damage(vs24, explicit) == 10, "same example with explicit cost keys = 10")

	check(RoundRules.loss_damage(_by_label(rounds, "1-5"), []) == 2, "VS 1층 no survivors = 2")
	check(RoundRules.loss_damage(_by_label(rounds, "3-1"), []) == 8, "VS 3층 no survivors = 8")
	check(RoundRules.loss_damage(_by_label(rounds, "3-1"), [{"star": 3, "cost": 5}]) == 12,
		"VS 3층 one 3★ cost5 survivor = 8 + 3 + 1 = 12")

	var c12 := _by_label(rounds, "1-2")
	check(RoundRules.loss_damage(c12, [_surv(1, 1), _surv(1, 1)]) == 4, "creep 1-2 two survivors = 1+1+2 = 4")
	check(RoundRules.loss_damage(_by_label(rounds, "1-3"), []) == 2, "creep 1-3 no survivors = 1+1 = 2")
	var c14 := _by_label(rounds, "1-4")
	check(RoundRules.loss_damage(c14, [_surv(1, 1), _surv(1, 1), _surv(1, 1)]) == 4,
		"creep 1-4 three survivors = 5 capped to 4")

	check(RoundRules.loss_damage(_by_label(rounds, "1-9"), [_surv(1, 1), _surv(1, 1)]) == 10,
		"boss 1층 two survivors = 8+2 = 10")
	check(RoundRules.loss_damage(_by_label(rounds, "2-8"), [_surv(1, 1), _surv(1, 1)]) == 14,
		"boss 2층 two survivors = 12+2 = 14")
	check(RoundRules.loss_damage(_by_label(rounds, "3-8"), []) == 15, "final boss no survivors = 15")
	check(RoundRules.loss_damage(_by_label(rounds, "3-8"), [_surv(1, 1), _surv(1, 1), _surv(1, 1), _surv(1, 1)]) == 19,
		"final boss four survivors = 19")

	# FLEX 해소 타입별 (원본 FLEX 칸 복사본 사용)
	var f16 := _by_label(rounds, "1-6")
	f16.resolved_type = RoundTypes.RoundType.ELITE
	check(RoundRules.loss_damage(f16, [_surv(1, 1)]) == 3, "resolved ELITE 1층 one survivor = 1+1+1 = 3 (no cap)")
	f16.resolved_type = RoundTypes.RoundType.CREEP
	check(RoundRules.loss_damage(f16, [_surv(1, 1), _surv(1, 1), _surv(1, 1), _surv(1, 1)]) == 4,
		"resolved CREEP on stage 1 four survivors = capped 4")
	var f23 := _by_label(rounds, "2-3")
	f23.resolved_type = RoundTypes.RoundType.CREEP
	check(RoundRules.loss_damage(f23, [_surv(1, 1), _surv(1, 1), _surv(1, 1)]) == 6,
		"resolved CREEP on stage 2 three survivors = 1+2+3 = 6 (no cap)")
	f16.resolved_type = RoundTypes.RoundType.FLEX
	check(RoundRules.loss_damage(_by_label(rounds, "2-5"), [_surv(1, 1)]) == 0, "CAROUSEL loss = 0 damage")

	check(RoundRules.reward_gold(c12, true) == 3 and RoundRules.reward_gold(c12, false) == 1,
		"creep 1-2 gold: win 3, loss 1 (half)")
	check(RoundRules.reward_gold(_by_label(rounds, "1-9"), true) == 6 and RoundRules.reward_gold(_by_label(rounds, "1-9"), false) == 3,
		"boss 1-9 gold: win 6, loss 3")
	check(RoundRules.reward_gold(_by_label(rounds, "1-5"), true) == 1 and RoundRules.reward_gold(_by_label(rounds, "1-5"), false) == 0,
		"VS gold: win 1 (fixed), loss 0")


# ------------------------------------------------------------------ 4. 루트

func _test_route() -> void:
	print("-- route")
	var a := RouteGenerator.generate(12345)
	var b := RouteGenerator.generate(12345)
	check(_json(a) == _json(b), "generate(seed) is deterministic")
	var differ := {}
	for s in range(1, 11):
		differ[_json(RouteGenerator.generate(s)["slots"][0]["lanes"])] = true
	check(differ.size() >= 2, "different seeds give different FLEX layouts (%d distinct of 10)" % differ.size())

	var slots: Array = a["slots"]
	check(slots.size() == 5, "route has 5 FLEX slots (got %d)" % slots.size())
	var labels_ok := true
	var sets_ok := true
	for s in slots:
		var label := String(s["round_label"])
		if label not in RouteGenerator.FLEX_ORDER:
			labels_ok = false
		var got: Array = []
		for ln in s["lanes"]:
			got.append(int(ln["type"]))
		var want: Array = (RouteGenerator.FLEX_LANE_SETS[label] as Array).duplicate()
		got.sort()
		want.sort()
		if got != want:
			sets_ok = false
	check(labels_ok, "slot labels follow FLEX order 1-6, 2-3, 2-7, 3-3, 3-7")
	check(sets_ok, "each slot's lane types match the documented set")
	check(int(a["cursor"]) == 0 and int(a["lane"]) == RouteGenerator.START_LANE, "starts at cursor 0, lane 1")

	var r := RouteGenerator.generate(777)
	check(RouteGenerator.options(r).size() == 3, "lane 1 from start: 3 selectable lanes")
	r["lane"] = 0
	check(RouteGenerator.options(r).size() == 2, "lane 0 without jump: 2 selectable lanes (|delta|<=1)")
	check(RouteGenerator.choose_lane(r, 2).is_empty() and int(r["lane"]) == 0 and int(r["cursor"]) == 0,
		"lane 2 from lane 0 rejected without jump; state unchanged")
	r["jump_ready"] = true
	check(RouteGenerator.options(r).size() == 3, "jump_ready from lane 0: 3 selectable lanes")

	# 랜덤 워크: 점프 없이 |Δ| <= 1 유지
	var walk_ok := true
	for s in range(1, 21):
		var w := RouteGenerator.generate(s)
		var rng := RandomNumberGenerator.new()
		rng.seed = s * 31
		for step in range(5):
			var opts: Array = RouteGenerator.options(w)
			var pick: int = int(opts[rng.randi() % opts.size()]["lane"])
			var prev := int(w["lane"])
			var res := RouteGenerator.choose_lane(w, pick)
			if res.is_empty() or absi(pick - prev) > 1:
				walk_ok = false
	check(walk_ok, "20 seeds x 5 FLEX random walk: every choice has |delta| <= 1")

	# 점프
	var j := RouteGenerator.generate(99)
	j["lane"] = 0
	j["shards"] = 0
	check(not RouteGenerator.buy_jump(j), "buy_jump fails with 0 shards")
	j["shards"] = 1
	check(RouteGenerator.buy_jump(j) and int(j["shards"]) == 0 and bool(j["jump_ready"]), "buy_jump costs 1 shard, sets jump_ready")
	check(not RouteGenerator.buy_jump(j), "buy_jump again while ready fails")
	var jumped := RouteGenerator.choose_lane(j, 2)
	check(not jumped.is_empty() and int(jumped["delta"]) == 2, "jump lets |delta|=2 lane be chosen")
	check(not bool(j["jump_ready"]) and int(j["lane"]) == 2 and int(j["cursor"]) == 1,
		"jump consumed on use; lane=2, cursor advances to 1")

	# 치환
	var p := RouteGenerator.generate(7)
	p["shards"] = 3
	RouteGenerator.choose_lane(p, RouteGenerator.options(p)[0]["lane"])
	RouteGenerator.choose_lane(p, RouteGenerator.options(p)[0]["lane"])
	check(int(p["cursor"]) == 2, "two FLEX resolved -> cursor 2")
	check(not RouteGenerator.replace_slot(p, 1, RoundTypes.RoundType.CREEP), "replace of an already-passed slot (1) rejected")
	check(not RouteGenerator.replace_slot(p, 3, RoundTypes.RoundType.VS), "VS is not a replaceable type")
	check(RouteGenerator.replace_slot(p, 4, RoundTypes.RoundType.CREEP), "replace future slot 4 with CREEP")
	var all_creep := true
	for ln in p["slots"][4]["lanes"]:
		if int(ln["type"]) != RoundTypes.RoundType.CREEP:
			all_creep = false
	check(all_creep and bool(p["slots"][4]["replaced"]) and int(p["shards"]) == 2,
		"replaced slot: all lanes CREEP, replaced flag set, shards 3 -> 2")
	check(RouteGenerator.replace_slot(p, 3, RoundTypes.RoundType.EVENT), "replace slot 3 with EVENT")
	var ev_ok := true
	for ln in p["slots"][3]["lanes"]:
		if String(ln["event_id"]) == "":
			ev_ok = false
	check(ev_ok, "EVENT replacement assigns event ids to every lane")
	p["shards"] = 0
	check(not RouteGenerator.replace_slot(p, 3, RoundTypes.RoundType.REST), "replace with 0 shards fails")

	var norm := RouteGenerator.normalize(JSON.parse_string(_json(p)))
	check(_json(norm) == _json(p), "normalize() after JSON round trip equals original route")


# ------------------------------------------------------------------ 5. 디렉터 기본

func _new_director(seed_value: int = 1234) -> RoundDirector:
	var d := RoundDirector.new()
	d.roster = MockRoster.new()
	d.start_run(seed_value, 7)
	return d


func _set_cursor(d: RoundDirector, label: String) -> void:
	for i in range(d.schedule.size()):
		if d.schedule[i].label == label:
			d.cursor = i
			return
	push_error("no round " + label)


func _test_director_basic() -> void:
	print("-- director basic")
	var d := _new_director()
	check(d.schedule.size() == 25 and d.phase == RoundTypes.Phase.NONE, "start_run: 25 rounds, phase NONE")
	check(d.current().label == "1-1", "start at 1-1")
	check(d.dante_hp == 100, "dante HP 100 at start")

	var choices: Array = []
	var resolved: Array = []
	var ended: Array = []
	d.choice_requested.connect(func(info, payload): choices.append([info.label, payload]))
	d.round_resolved.connect(func(info, s): resolved.append([info.label, s]))
	d.run_ended.connect(func(v, p): ended.append([v, p]))

	d.begin_round()
	check(d.phase == RoundTypes.Phase.CHOICE, "1-1 begin -> CHOICE")
	check(choices.size() == 1 and String(choices[0][1]["kind"]) == "opening", "1-1 emits choice kind opening")
	d.report_choice({"kind": "opening", "pick": "card_0"})
	check(d.phase == RoundTypes.Phase.RESULT, "1-1 report_choice -> RESULT")
	var s11: Dictionary = resolved[0][1]
	check(bool(s11["won"]) and int(s11["damage"]) == 0, "1-1 summary: won, 0 damage")
	check(int(s11["income"]["base"]) == 0 and int(s11["income"]["passive_xp"]) == 0 and int(s11["income"]["free_reroll"]) == 1,
		"1-1 income packet: base 0, passive XP 0, free reroll 1")
	var pk := d.advance()
	check(int(pk["base"]) == 0 and d.cursor == 1 and d.phase == RoundTypes.Phase.TRANSITION, "advance -> cursor 1, TRANSITION")

	d.begin_round()
	check(d.phase == RoundTypes.Phase.PREP and d.current().label == "1-2", "1-2 begin -> PREP")
	var ticks: Array = []
	d.prep_tick.connect(func(sec): ticks.append(sec))
	d.tick(10.0)
	check(not ticks.is_empty() and is_equal_approx(float(ticks.back()), 10.0), "PREP timer 20 s, after 10 s left 10.0")
	var requested: Array = []
	d.combat_requested.connect(func(info, setup, mods): requested.append([info, setup, mods]))
	d.tick(10.0)
	check(d.phase == RoundTypes.Phase.COMBAT and requested.size() == 1, "timer reaches 0 -> ready_up -> COMBAT")
	check(float(requested[0][2]["battle_cap"]) == 30.0, "combat modifiers battle_cap = 30")
	var s12 := d.report_combat(false, [_surv(1, 1), _surv(1, 1)])
	check(int(s12["damage"]) == 4 and d.dante_hp == 96, "creep 1-2 loss with 2 survivors: 4 damage, HP 96")
	check(int(s12["reward_gold"]) == 1, "creep 1-2 loss pays half gold (1)")
	check(d.lose_streak == 0 and d.win_streak == 0, "creep loss does not touch streak")
	d.advance()
	check(d.current().label == "1-3", "creep loss still advances to 1-3")

	# 타이머 OFF
	var d2 := _new_director()
	d2.timer_enabled = false
	d2.cursor = 1
	d2.begin_round()
	d2.tick(100.0)
	check(d2.phase == RoundTypes.Phase.PREP, "timer OFF: tick does not auto ready")
	d2.ready_up()
	check(d2.phase == RoundTypes.Phase.COMBAT, "manual ready_up starts combat")
	d2.free()
	d.free()


# ------------------------------------------------------------------ 6. 전체 자동 플레이

func _autoplay(d: RoundDirector, lose_label: String = "", lose_once: bool = false) -> Dictionary:
	var out := {"visits": [], "bases": {}, "ended": [], "resolved": 0, "lost": 0}
	d.round_started.connect(func(info): out["visits"].append(info.label))
	d.round_resolved.connect(func(info, s):
		out["resolved"] += 1
		out["bases"][info.label] = int(s["income"]["base"]))
	d.run_ended.connect(func(v, p): out["ended"].append([v, p]))
	var guard := 0
	var lost := false
	while guard < 500:
		guard += 1
		var ph := d.phase
		if ph == RoundTypes.Phase.GAME_OVER or ph == RoundTypes.Phase.VICTORY:
			break
		var info := d.current()
		if ph == RoundTypes.Phase.NONE or ph == RoundTypes.Phase.TRANSITION:
			d.begin_round()
		elif ph == RoundTypes.Phase.CHOICE:
			if info.type == RoundTypes.RoundType.FLEX and d.sub_step == 0:
				var opts: Array = RouteGenerator.options(d.route)
				d.report_choice({"kind": "flex", "lane": int(opts[0]["lane"])})
			else:
				d.report_choice({"kind": "done"})
		elif ph == RoundTypes.Phase.PREP:
			d.ready_up()
		elif ph == RoundTypes.Phase.COMBAT:
			var lose := lose_once and not lost and info.label == lose_label
			if lose:
				lost = true
				out["lost"] += 1
			var surv := [{"unit_id": "", "star": 1, "cost": 1}]
			d.report_combat(not lose, surv, surv)
		elif ph == RoundTypes.Phase.RESULT:
			d.advance()
		else:
			break
	out["guard"] = guard
	return out


func _test_director_autoplay() -> void:
	print("-- director full run (all wins)")
	var d := _new_director(2026)
	var r := _autoplay(d)
	check(d.phase == RoundTypes.Phase.VICTORY, "all-win run reaches VICTORY")
	check(r["ended"].size() == 1 and bool(r["ended"][0][0]) and int(r["ended"][0][1]) == 1,
		"run_ended(true, 1) with no rival above HP")
	var expected: Array = []
	for info in RoundSchedule.build_run():
		expected.append(info.label)
	check(r["visits"] == expected, "visited all 25 rounds once each, in order")
	check(int(r["resolved"]) == 25, "25 round_resolved emitted")
	check(d.win_streak == 11 and d.lose_streak == 0, "win streak counts VS only: 11 (got %d)" % d.win_streak)
	check(int(r["bases"]["1-1"]) == 0 and int(r["bases"]["1-2"]) == 2 and int(r["bases"]["1-4"]) == 3 and int(r["bases"]["1-5"]) == 5,
		"base income per resolved round: 1-1 0, 1-2 2, 1-4 3, 1-5 5")
	check(d.dante_hp == 100, "no damage taken on all-win run")
	check(d.roster.pick_log.size() == 11, "roster asked for an opponent exactly 11 times (VS)")
	check(int(d.roster.sim_calls) == 11, "resolve_vs_round called once per VS round (11)")
	check(d.roster.resolve_log[0][0] == "1-5" and int(d.roster.resolve_log[0][3]) == 3,
		"1-5 win with one 1-cost survivor: rival takes 2+1 = 3")
	check(d.roster.evolve_calls >= 24, "evolve called on each round advance (got %d)" % d.roster.evolve_calls)
	d.free()


# ------------------------------------------------------------------ 7. 재도전 / 탈락

func _test_director_retry_and_end() -> void:
	print("-- retry (3-8) / boss continue / HP<=0")
	var d := _new_director(5)
	var r := _autoplay(d, "3-8", true)
	check(d.phase == RoundTypes.Phase.VICTORY and int(r["lost"]) == 1, "3-8 lost once, then cleared")
	check(d.dante_hp == 84, "3-8 loss took 15+1 = 16 (HP 100 -> 84)")
	var count_38 := 0
	for v in r["visits"]:
		if v == "3-8":
			count_38 += 1
	check(count_38 == 2, "3-8 entered twice (retry re-enters same round, got %d)" % count_38)
	d.free()

	var d2 := _new_director(6)
	d2.cursor = 0
	_set_cursor(d2, "1-9")
	d2.begin_round()
	d2.ready_up()
	d2.report_combat(false, [_surv(1, 1), _surv(1, 1)])
	check(d2.dante_hp == 90, "boss 1-9 loss: 10 damage (HP 90)")
	d2.advance()
	check(d2.current().label == "2-1" and d2.phase == RoundTypes.Phase.TRANSITION,
		"boss 1-9 loss does not block progress (-> 2-1)")
	d2.free()

	var d3 := _new_director(8)
	var roster: MockRoster = d3.roster
	roster.kill("r0")
	roster.kill("r1")
	roster.kill("r2")
	_set_cursor(d3, "1-5")
	d3.dante_hp = 5
	var ended: Array = []
	d3.run_ended.connect(func(v, p): ended.append([v, p]))
	d3.begin_round()
	d3.ready_up()
	d3.report_combat(false, [{"unit_id": "", "star": 3, "cost": 5}, {"unit_id": "", "star": 3, "cost": 5}])
	check(d3.dante_hp == 0 and d3.phase == RoundTypes.Phase.RESULT, "HP 5 - 10 damage -> 0, RESULT first")
	var pk := d3.advance()
	check(d3.phase == RoundTypes.Phase.GAME_OVER, "HP <= 0 -> GAME_OVER")
	check(ended.size() == 1 and not bool(ended[0][0]), "run_ended(false, rank) emitted")
	check(int(ended[0][1]) == 5, "rank = 4 alive rivals + 1 = 5 (got %s)" % str(ended[0][1]))
	check(pk.has("base"), "advance() still returns the income packet on game over")
	d3.begin_round()
	check(d3.phase == RoundTypes.Phase.GAME_OVER, "begin_round after game over is a no-op")
	d3.free()

	# 라이벌 전원 탈락 -> Mirror Echo
	var d4 := _new_director(9)
	var roster4: MockRoster = d4.roster
	for id in roster4.ids:
		roster4.kill(id)
	_set_cursor(d4, "1-5")
	d4.begin_round()
	check(d4.current().opponent_id == RoundTypes.MIRROR_ECHO_ID, "all rivals out -> opponent is Mirror Echo")
	d4.ready_up()
	var s4 := d4.report_combat(true, [], [_surv(1, 1)])
	check(d4.phase == RoundTypes.Phase.RESULT and int(s4["rival"]["damage"]) == 0 and not bool(s4["rival"]["eliminated"]),
		"echo battle resolves without crash and deals no rival damage")
	check(d4.win_streak == 1, "streak keeps counting vs Mirror Echo")
	d4.free()


# ------------------------------------------------------------------ 8. FLEX 분기

func _test_director_flex_branches() -> void:
	print("-- FLEX branches")
	var d := _new_director(4242)
	_set_cursor(d, "1-6")
	var choice_payloads: Array = []
	d.choice_requested.connect(func(info, p): choice_payloads.append([info.label, p]))
	var resolved: Array = []
	d.round_resolved.connect(func(info, s): resolved.append([info.resolved_type, s]))
	d.begin_round()
	check(d.phase == RoundTypes.Phase.CHOICE and String(choice_payloads[0][1]["kind"]) == "flex",
		"FLEX begin -> CHOICE with flex payload")
	var opts: Array = choice_payloads[0][1]["options"]
	check(opts.size() == 3, "1-6 offers 3 lanes at start")

	var event_lane := -1
	var elite_lane := -1
	for o in opts:
		if int(o["type"]) == RoundTypes.RoundType.EVENT:
			event_lane = int(o["lane"])
		if int(o["type"]) == RoundTypes.RoundType.ELITE:
			elite_lane = int(o["lane"])
	check(event_lane >= 0 and elite_lane >= 0, "1-6 lanes include EVENT and ELITE")

	var shards_before := int(d.route["shards"])
	d.report_choice({"kind": "flex", "lane": event_lane})
	check(d.phase == RoundTypes.Phase.CHOICE and d.sub_step == 1, "EVENT lane -> still CHOICE, awaiting modal")
	var last_payload: Dictionary = choice_payloads.back()[1]
	check(String(last_payload["kind"]) == "event" and String(last_payload["event_id"]) != "",
		"EVENT lane emits event payload with a real event id")
	d.report_choice({"kind": "event_done"})
	check(d.phase == RoundTypes.Phase.RESULT and d.sub_step == 0, "event modal closed -> RESULT")
	check(int(resolved[0][0]) == RoundTypes.RoundType.EVENT, "resolved_type stored as EVENT")
	check(d.route["cursor"] == 1, "FLEX choice advances the route cursor")
	check(int(d.route["shards"]) == shards_before, "EVENT lane gives no shards")
	d.advance()

	# 2-3 크립 레인 / ELITE 레인
	d.begin_round()
	check(d.current().label == "1-7", "1-6 done -> 1-7 VS")
	_set_cursor(d, "2-3")
	d.route["lane"] = 1
	choice_payloads.clear()
	d.begin_round()
	var lane_opts: Array = RouteGenerator.options(d.route)
	var pick := -1
	for o in lane_opts:
		if int(o["type"]) == RoundTypes.RoundType.ELITE:
			pick = int(o["lane"])
	if pick >= 0:
		d.report_choice({"kind": "flex", "lane": pick})
		check(d.phase == RoundTypes.Phase.PREP and d.current().encounter_id.begins_with("elite_"),
			"ELITE lane -> PREP, encounter id elite_2_3")
		var shards_pre := int(d.route["shards"])
		d.ready_up()
		var res := d.report_combat(true, [], [_surv(1, 1)])
		check(int(res["shards_gained"]) == 1 and int(d.route["shards"]) == shards_pre + 1,
			"ELITE round completion grants +1 shard")
	else:
		check(false, "2-3 has an ELITE lane (route layout check)")
	d.free()


# ------------------------------------------------------------------ 9. 저장 / 불러오기

func _test_save_roundtrip() -> void:
	print("-- save / load")
	var d := _new_director(31337)
	_autoplay_until(d, "2-3")
	check(d.current().label == "2-3" and d.phase == RoundTypes.Phase.CHOICE, "stopped at FLEX 2-3 in CHOICE")
	var saved := d.save_to_dict()
	var text := JSON.stringify(saved)
	var d2 := RoundDirector.new()
	d2.roster = MockRoster.new()
	d2.load_from_dict(JSON.parse_string(text))
	check(d2.current().label == "2-3" and d2.phase == RoundTypes.Phase.CHOICE, "load restores label 2-3 and phase CHOICE")
	check(_json(RouteGenerator.options(d2.route)) == _json(RouteGenerator.options(d.route)),
		"load restores FLEX options exactly")
	check(_json(d2.save_to_dict()) == _json(saved), "save -> JSON -> load -> save is identical")
	check(d2.dante_hp == d.dante_hp and d2.win_streak == d.win_streak and d2.cursor == d.cursor,
		"HP, streak and cursor survive the round trip")
	d2.free()
	d.free()


func _autoplay_until(d: RoundDirector, stop_label: String) -> void:
	var guard := 0
	while guard < 300:
		guard += 1
		var ph := d.phase
		if ph == RoundTypes.Phase.GAME_OVER or ph == RoundTypes.Phase.VICTORY:
			return
		if ph == RoundTypes.Phase.CHOICE and d.current().label == stop_label:
			return
		var info := d.current()
		if ph == RoundTypes.Phase.NONE or ph == RoundTypes.Phase.TRANSITION:
			d.begin_round()
		elif ph == RoundTypes.Phase.CHOICE:
			if info.type == RoundTypes.RoundType.FLEX and d.sub_step == 0:
				var opts: Array = RouteGenerator.options(d.route)
				d.report_choice({"kind": "flex", "lane": int(opts[0]["lane"])})
			else:
				d.report_choice({"kind": "done"})
		elif ph == RoundTypes.Phase.PREP:
			d.ready_up()
		elif ph == RoundTypes.Phase.COMBAT:
			var surv := [{"unit_id": "", "star": 1, "cost": 1}]
			d.report_combat(true, surv, surv)
		elif ph == RoundTypes.Phase.RESULT:
			d.advance()


# ------------------------------------------------------------------ 10. 실제 RivalRoster (FR-B) 연동

func _test_real_roster() -> void:
	print("-- real RivalRoster (FR-B) integration")
	var d := RoundDirector.new()
	d.start_run(4242, 7)
	check(d.roster is RivalRoster, "start_run builds a RivalRoster when none is injected")
	check(d.roster.alive_count() == 7, "7 live rivals at start")
	var r := _autoplay(d)
	check(d.phase == RoundTypes.Phase.VICTORY, "all-win run against RivalRoster reaches VICTORY")
	var placement := int(r["ended"][0][1]) if not r["ended"].is_empty() else -1
	check(placement >= 1 and placement <= 8, "placement within 1..8 (got %d)" % placement)
	var hurt := 0
	for rv in d.roster.rivals:
		if int(rv.hp) < 100:
			hurt += 1
	check(hurt > 0, "VS wins damaged at least one rival (%d hurt)" % hurt)

	var d2 := RoundDirector.new()
	d2.start_run(777, 7)
	_autoplay_until(d2, "2-3")
	check(d2.current().label == "2-3" and d2.phase == RoundTypes.Phase.CHOICE, "mid-run stop at 2-3 for RivalRoster save test")
	var saved := d2.save_to_dict()
	var d3 := RoundDirector.new()
	d3.load_from_dict(JSON.parse_string(JSON.stringify(saved)))
	check(d3.roster is RivalRoster, "load rebuilds a RivalRoster from its to_dict()")
	check(_json(d3.save_to_dict()) == _json(saved), "RivalRoster save -> JSON -> load -> save is identical")
	d.free()
	d2.free()
	d3.free()
