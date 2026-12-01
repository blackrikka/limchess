extends Node
## FR-B 라이벌·조우 빌더 테스트 (FORMAT_REDESIGN §5.5 B ①~⑦ + 보조 수치 검증). 헤드리스.
## 실행: godot --headless --path <repo> res://scripts/dev/test_rivals.tscn
## 종료 코드: 실패가 없으면 0, 있으면 1.

const VS_LABELS: Array[String] = ["1-5", "1-7", "1-8", "2-1", "2-2", "2-4", "2-6", "3-1", "3-2", "3-4", "3-6"]
const ALL_LABELS_EVOLVE: Array[String] = ["1-5", "1-8", "2-1", "2-4", "2-6", "3-1", "3-4", "3-6"]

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
	print("== FR-B rivals test start")
	_test_index_and_targets()
	_test_roster_shape()
	_test_determinism()
	_test_evolve_limits()
	_test_pi_monotone()
	_test_pick_opponent()
	_test_simulation_and_elimination()
	_test_holdings_release()
	_test_standings_and_echo()
	_test_vs_builder()
	_test_creep_builder()
	_test_rewards()
	_test_power_and_formulas()
	_test_serialization()
	print("== result: %d passed, %d failed" % [_passes, _fails])
	get_tree().quit(1 if _fails > 0 else 0)


# ---------- helpers ----------

func _roster(seed_v: int = 4242) -> RivalRoster:
	return RivalRoster.new(seed_v, RivalRoster.DEFAULT_COUNT)


## 플레이어가 이기고 강한 생존체 25명(별 3, 4코)으로 주면 한 번에 탈락 수준의 피해.
func _crush_survivors() -> Array:
	var out: Array = []
	for i in range(25):
		out.append({"unit_id": "liu_roja", "star": 3})
	return out


func _three_survivors() -> Array:
	return [{"unit_id": "liu_roja", "star": 2}, {"unit_id": "liu_gregor", "star": 2}, {"unit_id": "lcb_meursault", "star": 1}]


func _avg_power(ro: RivalRoster) -> float:
	var alive := ro.alive_rivals()
	if alive.is_empty():
		return 0.0
	var s := 0.0
	for r in alive:
		s += r.power_score()
	return s / float(alive.size())


## 한 편성 안에서 셀이 적 진영(x 4..7, y 0..3) 안이고 중복이 없는지.
func _zone_ok(setup: Array) -> bool:
	var seen: Dictionary = {}
	for e in setup:
		var c: Vector2i = e["cell"]
		if c.x < 4 or c.x > 7 or c.y < 0 or c.y > 3 or seen.has(c):
			return false
		seen[c] = true
	return true


# ---------- tests ----------

func _test_index_and_targets() -> void:
	print("[index / targets]")
	check(RivalAI.index_of("1-1") == 0, "index_of(1-1) = 0")
	check(RivalAI.index_of("1-9") == 8, "index_of(1-9) = 8 (stage 1 has 9 rounds)")
	check(RivalAI.index_of("2-1") == 9, "index_of(2-1) = 9")
	check(RivalAI.index_of("3-8") == 24, "index_of(3-8) = 24 (25 rounds total)")
	check(RivalAI.index_of("3-9") == -1 and RivalAI.index_of("4-1") == -1, "invalid labels map to -1")
	check(RivalAI.target_level("1-4") == 3 and RivalAI.target_level("1-5") == 4, "target level 1-4=3, 1-5=4")
	check(RivalAI.target_level("3-6") == 8, "target level 3-6 = 8")
	check(is_equal_approx(RivalAI.target_pi("1-5"), 6.0), "target PI 1-5 = 6")
	check(is_equal_approx(RivalAI.target_pi("3-6"), 25.0), "target PI 3-6 = 25")
	check(is_equal_approx(RivalAI.target_pi("2-3"), 11.0), "target PI holds between keys (2-3 = 2-2 value 11)")


func _test_roster_shape() -> void:
	print("[B1 roster shape]")
	var ro := _roster()
	check(ro.rivals.size() == 7, "7 rivals created")
	var ids: Dictionary = {}
	var kws: Dictionary = {}
	var all_alive := true
	for r in ro.rivals:
		ids[r.id] = true
		kws[r.keyword] = true
		all_alive = all_alive and r.alive and r.hp == 100
	check(ids.size() == 7, "rival ids are unique")
	check(kws.size() == 7, "each rival prefers a different keyword (7 keywords)")
	check(all_alive, "all rivals start alive with HP 100")
	check(ro.alive_by_kw().size() == 7 and bool(ro.alive_by_kw()[Enums.Keyword.BURN]), "alive_by_kw has 7 keys, all true at start")
	var rng_ok := true
	for r in ro.rivals:
		rng_ok = rng_ok and r.unit_count() >= 1 and r.unit_count() <= r.level
	check(rng_ok, "initial boards have 1..level units")
	check(RivalRoster.new(1, 3).rivals.size() == 3, "rival_count 3 supported (3~7 setting)")


func _test_determinism() -> void:
	print("[B1 determinism]")
	var a := _roster(9001)
	var b := _roster(9001)
	var c := _roster(9002)
	for lab in ALL_LABELS_EVOLVE:
		a.evolve_all(lab)
		b.evolve_all(lab)
		c.evolve_all(lab)
	check(a.to_dict() == b.to_dict(), "same seed -> identical rosters after evolve_all over all keyframes")
	check(a.to_dict() != c.to_dict(), "different seed -> different rosters (sanity)")
	var p1 := a.pick_opponent("1-5", 100).id
	var p2 := b.pick_opponent("1-5", 100).id
	check(p1 == p2, "pick_opponent deterministic for same seed/label")


func _test_evolve_limits() -> void:
	print("[evolve limits / free copies]")
	var ro := _roster(77)
	for lab in ALL_LABELS_EVOLVE:
		ro.evolve_all(lab)
	var over_level := true
	for r in ro.rivals:
		if r.unit_count() > mini(r.level, RivalAI.MAX_UNITS):
			over_level = false
	check(over_level, "unit count never exceeds min(level, 10)")
	var over_cap := false
	var hold := ro.holdings()
	for id in hold:
		var bag := UnitPool.bag_of(String(id))
		if bag > 0 and int(hold[id]) > floori(UnitPool.RIVAL_CAP_RATIO * float(bag)):
			over_cap = true
		if bag > 0 and int(hold[id]) > bag:
			over_cap = true
	check(not over_cap, "rival holdings stay within BAG and 0.6×BAG per unit")
	var ok_level := true
	for r in ro.rivals:
		if r.level != RivalAI.target_level("3-6"):
			ok_level = false
	check(ok_level, "after 3-6 every rival reaches target level 8")
	# idempotent: 같은 라벨 재호출은 무시
	var r0 := _roster(5).rivals[0]
	var st1: Dictionary = RivalAI.evolve(r0, "2-1", 5, {})
	var snap := r0.to_dict()
	var st2: Dictionary = RivalAI.evolve(r0, "2-1", 5, {})
	check(bool(st2.get("skipped", false)) and not bool(st1.get("skipped", false)), "evolve at the same label is skipped the second time")
	check(r0.to_dict() == snap, "skipped evolve leaves the board unchanged")
	# 사본 부족: free 0이면 어떤 성장도 하지 않는다(대체 불가 시 빈 보드 유지)
	var r1 := RivalState.new()
	r1.id = "t_zero"
	r1.keyword = Enums.Keyword.BURN
	var zero: Dictionary = {}
	for id in UnitPool.pool_ids():
		zero[id] = 0
	var st3: Dictionary = RivalAI.evolve(r1, "1-5", 3, zero)
	var pooled_units := 0
	for u in r1.units():
		if UnitPool.is_pool_unit(DataRegistry.get_unit(u["unit_id"])):
			pooled_units += 1
	check(pooled_units == 0 and int(st3["added"]) == 0, "zero free copies: no pooled unit is added (no free copies -> empty)")
	# 키워드 선호: 로스터에 해당 키워드 유닛이 있는 라이벌은 전 구간 후 최소 1체 이상 그 키워드를 가진다
	var kw_ok := true
	for r in ro.rivals:
		var has_kw_roster := false
		for u in DataRegistry.all_units():
			if u.keyword_tags.has(r.keyword):
				has_kw_roster = true
		if not has_kw_roster:
			continue
		var n_kw := 0
		for u in r.units():
			if DataRegistry.get_unit(u["unit_id"]).keyword_tags.has(r.keyword):
				n_kw += 1
		if n_kw < 1:
			kw_ok = false
			var names := ""
			for u in r.units():
				names += "%s(c%d,s%d) " % [u["unit_id"], int(u["cost"]), int(u["star"])]
			print("    no keyword unit: %s lvl %d power %.2f : %s" % [r.id, r.level, r.power_score(), names])
	check(kw_ok, "each rival with roster units of its keyword holds at least one of them after evolution")
	var sheath := ro.get_rival("rival_sheath")
	var sheath_pool := true
	for u in sheath.units():
		if not UnitPool.is_pool_unit(DataRegistry.get_unit(u["unit_id"])):
			sheath_pool = false
	check(sheath.unit_count() >= 1 and sheath_pool, "POISE rival (no roster POISE unit) falls back to roster pool units")


func _test_pi_monotone() -> void:
	print("[B6 PI monotone]")
	var ro := _roster(31337)
	var prev := _avg_power(ro)
	var first := prev
	var monotone := true
	var reached := true
	for lab in VS_LABELS:
		ro.evolve_all(lab)
		var now := _avg_power(ro)
		if now < prev * 0.85:
			monotone = false
		prev = now
		if now < RivalAI.target_pi(lab) * 0.6:
			reached = false
		print("    %s  avg PI %.2f  target %.1f" % [lab, now, RivalAI.target_pi(lab)])
	check(monotone, "average rival PI never drops more than 15% between VS rounds")
	check(prev > first * 2.0, "average rival PI grows over the run (%.2f -> %.2f)" % [first, prev])
	check(reached, "average PI stays at or above 60 percent of the target at every VS round")


func _test_pick_opponent() -> void:
	print("[B2 pick_opponent excludes last 2]")
	var ro := _roster(606)
	var ok := true
	var count_ok := true
	for lab in VS_LABELS:
		ro.evolve_all(lab)
		var pick: RivalState = ro.pick_opponent(lab, 100)
		var recent_ok := true
		if ro.alive_count() > 2:
			recent_ok = not ro.player_recent.has(pick.id)
		if not recent_ok:
			ok = false
		ro.record_opponent(pick.id)
		if ro.player_recent.size() > 2:
			count_ok = false
	check(ok, "chosen opponent is never one of the previous 2 (while >2 alive)")
	check(count_ok, "player_recent keeps at most 2 entries")
	# HP가 가까운 라이벌 쪽으로 쏠리는지: 한 명만 HP 50, 나머지 100 → 플레이어 HP 50이면 그 라이벌이 자주 뽑힌다.
	# 라벨당 롤이 고정이므로 시드(로스터)를 바꿔 40개 독립 표본을 만든다. 기대 승률 ≈ 1/(1+6/6) = 0.5
	var near := 0
	for s in range(40):
		var ro2 := _roster(1000 + s)
		ro2.rivals[0].hp = 50
		var p := ro2.pick_opponent("1-5", 50)
		if p.id == ro2.rivals[0].id:
			near += 1
	check(near >= 12, "HP-proximity weight: the HP-50 rival is picked ~50%% vs HP-100 player 50 (%d/40)" % near)


func _test_simulation_and_elimination() -> void:
	print("[B3 others simulation / elimination]")
	var ro := _roster(2024)
	var losers_ok := true
	var hp_ok := true
	var placements_ok := true
	var dup_ok := true
	var duel_count_ok := true
	var last_alive := ro.alive_count()
	var alive_monotone := true
	for lab in VS_LABELS:
		ro.evolve_all(lab)
		var opp: RivalState = ro.pick_opponent(lab, 100)
		var others_before := ro.alive_count() - (1 if not opp.is_echo else 0)
		var summary := ro.resolve_vs_round(lab, opp.id, true, _three_survivors())
		var duels: Array = summary["others"]
		var expect_duels := (others_before + 1) / 2
		if duels.size() != expect_duels:
			duel_count_ok = false
		var seen: Dictionary = {}
		for d in duels:
			if seen.has(d["loser"]) or seen.has(d["winner"]):
				losers_ok = false
			seen[d["loser"]] = true
			seen[d["winner"]] = true
		if ro.alive_count() > last_alive:
			alive_monotone = false
		last_alive = ro.alive_count()
	for r in ro.rivals:
		if r.hp < 0 or r.hp > 100:
			hp_ok = false
		if not r.alive and (r.hp != 0 or r.placement < 2 or r.placement > 8):
			placements_ok = false
	# 탈락 순위 중복 없음
	var dead_places: Dictionary = {}
	for r in ro.rivals:
		if not r.alive:
			if dead_places.has(r.placement):
				dup_ok = false
			dead_places[r.placement] = true
	check(duel_count_ok, "each VS round: others duel count = ceil((alive-1)/2) (pairs + echo for odd)")
	check(losers_ok, "no rival plays twice in one round")
	check(hp_ok, "rival HP stays within 0..100")
	check(alive_monotone, "alive count never increases")
	check(placements_ok, "eliminated rivals have HP 0 and placement 2..8")
	check(dup_ok, "elimination placements are unique")
	var hp_list := ""
	var total_loss := 0
	for r in ro.rivals:
		hp_list += "%d%s " % [r.hp, "" if r.alive else "x"]
		total_loss += 100 - r.hp
	print("    final rival HP (x = eliminated): %s| total loss %d" % [hp_list, total_loss])
	check(total_loss > 0, "others duels and VS wins deal rival HP loss over the run (total %d)" % total_loss)
	# 보조: 1회 판정 기대 수식 확인
	check(is_equal_approx(RivalRoster.win_prob(10.0, 10.0), 0.5), "win_prob equal power = 0.5")
	check(RivalRoster.win_prob(20.0, 10.0) > 0.9 and RivalRoster.win_prob(10.0, 20.0) < 0.1, "win_prob is strongly monotone")


func _test_holdings_release() -> void:
	print("[B3/B-elim holdings release]")
	var ro := _roster(88)
	for lab in ALL_LABELS_EVOLVE:
		ro.evolve_all(lab)
	var target: RivalState = ro.rivals[2]
	var before := ro.holdings()
	var own := target.copies()
	var alive_flag_before := bool(ro.alive_by_kw()[target.keyword])
	ro.apply_vs_loss("3-6", target.id, true, _crush_survivors())
	var after := ro.holdings()
	var released_ok := true
	for uid in own:
		var d := int(before.get(uid, 0)) - int(after.get(uid, 0))
		if d < int(own[uid]):
			released_ok = false
	check(alive_flag_before and not target.alive, "rival eliminated by crushing VS damage")
	check(not bool(ro.alive_by_kw()[target.keyword]), "alive_by_kw flips to false for the eliminated keyword")
	check(released_ok, "eliminated rival releases its copies from holdings")
	check(target.placement == 8, "first elimination gets placement 8 (of 8 incl. player)")
	var sim := UnitPool.simulated_rival_holdings(20, ro.alive_by_kw())
	check(sim.size() > 0, "UnitPool accepts roster.alive_by_kw() as its alive_by_kw input")


func _test_standings_and_echo() -> void:
	print("[standings / placement / mirror echo]")
	var ro := _roster(12)
	for lab in ALL_LABELS_EVOLVE:
		ro.evolve_all(lab)
	# 3명 탈락 → 순위 중복 없이 1..8
	for i in range(3):
		ro.apply_vs_loss("2-4", ro.rivals[i].id, true, _crush_survivors())
	var st := ro.standings(60, true)
	var ranks: Dictionary = {}
	for e in st:
		ranks[int(e["rank"])] = true
	check(st.size() == 8 and ranks.size() == 8, "standings lists 8 participants with unique ranks")
	var covers := true
	for k in range(1, 9):
		if not ranks.has(k):
			covers = false
	check(covers, "standings ranks cover 1..8")
	check(ro.player_placement(60) == 1 + _count_hp_at_least(ro, 61), "player placement (clear) = 1 + alive rivals with HP above 60")
	check(ro.player_placement(0) == ro.alive_count() + 1, "player death placement = alive rivals + 1")
	# 전원 탈락 → Mirror Echo
	for r in ro.rivals:
		if r.alive:
			ro.apply_vs_loss("3-6", r.id, true, _crush_survivors())
	check(ro.alive_count() == 0, "all rivals eliminated in this scenario")
	var echo: RivalState = ro.pick_opponent("3-2", 50)
	check(echo.id == RivalState.ECHO_ID and echo.is_echo, "all eliminated: opponent is Mirror Echo")
	check(echo.unit_count() >= 1, "echo has a board")
	var best_dead := -1.0
	var strongest := ""
	for r in ro.rivals:
		if r.power_score() > best_dead:
			best_dead = r.power_score()
			strongest = r.id
	check(echo.power_score() > best_dead - 0.0001, "echo is at least as strong as the strongest eliminated board (+1 star)")
	check(ro.standings(50, true)[0]["id"] == "player", "with no rivals alive, player is rank 1")
	# Mirror Echo 기본(탈락자 없음)
	var fresh := _roster(99)
	var echo2 := fresh.mirror_echo("1-5")
	check(echo2.is_echo and echo2.unit_count() >= 1 and echo2.level == RivalAI.target_level("1-5"), "fallback echo (no eliminations) builds a board at target level")
	var resolved := ro.resolve_vs_round("3-2", echo.id, true, _three_survivors())
	check(int(resolved["rival_damage"]) == 0 and (resolved["others"] as Array).is_empty(), "echo opponent: no rival damage and no others to simulate")


func _count_hp_at_least(ro: RivalRoster, hp: int) -> int:
	var n := 0
	for r in ro.alive_rivals():
		if r.hp >= hp:
			n += 1
	return n


func _test_vs_builder() -> void:
	print("[B4 VsBuilder mirror]")
	var ro := _roster(404)
	for lab in ALL_LABELS_EVOLVE:
		ro.evolve_all(lab)
	var all_inside := true
	var mirror_ok := true
	var cap_ok := true
	for r in ro.rivals:
		var setup := VsBuilder.build(r)
		if not VsBuilder.cells_valid(setup):
			all_inside = false
		for e in setup:
			var c: Vector2i = e["cell"]
			if c.x < 4 or c.x > 7:
				all_inside = false
		if setup.size() > mini(r.level, RivalAI.MAX_UNITS):
			cap_ok = false
		# 각 원래 칸 (col,row) → (7-col,row) 에 같은 유닛이 있어야 한다
		for i in range(16):
			var inst = r.board[i]
			if not (inst is Dictionary):
				continue
			var want := Vector2i(7 - (i % 4), i / 4)
			var found := false
			for e in setup:
				if e["cell"] == want and String(e["unit_id"]) == String(inst["unit_id"]) and int(e["star"]) == int(inst["star"]):
					found = true
			if not found and setup.size() == r.unit_count():
				mirror_ok = false
	check(all_inside, "every VS enemy cell is in x 4..7 and unique")
	check(cap_ok, "VS setup size <= min(level, 10) for every rival")
	check(mirror_ok, "VS setup mirrors each rival board cell (col,row) -> (7-col,row)")
	check(VsBuilder.mirror_cell(Vector2i(0, 2)) == Vector2i(7, 2) and VsBuilder.mirror_cell(Vector2i(3, 0)) == Vector2i(4, 0), "mirror_cell: col 0 -> x 7, col 3 -> x 4")
	# 레벨 상한 적용: 레벨 3, 보드 6체 → 강한 3체(liu_roja 4코)만 남는다
	var t := RivalState.new()
	t.id = "t_cap"
	t.level = 3
	for i in range(3):
		t.board[i] = {"unit_id": "lcb_meursault", "star": 1, "gifts": []}
	for i in range(3, 6):
		t.board[i] = {"unit_id": "liu_roja", "star": 1, "gifts": []}
	var trimmed := VsBuilder.build(t)
	check(trimmed.size() == 3, "level 3 with 6 units keeps only 3 in the VS setup")
	var all_roja := true
	for e in trimmed:
		if String(e["unit_id"]) != "liu_roja":
			all_roja = false
	check(all_roja, "the kept units are the strongest by cost x star")
	check(VsBuilder.modifiers(1).get("enemy_kw_tier_cap", -1) == 1 and VsBuilder.modifiers(2).is_empty(), "VS modifiers: enemy_kw_tier_cap = 1 on stage 1 only")


func _test_creep_builder() -> void:
	print("[B5 CreepBuilder encounters]")
	var c12 := CreepBuilder.build("creep_1_2", 0)
	check(c12.size() == 2 and String(c12[0]["unit_id"]) == "monster_hound" and String(c12[1]["unit_id"]) == "monster_hound", "creep_1_2 = hound x2")
	var c13 := CreepBuilder.build("creep_1_3", 0)
	var hounds := 0
	var thugs := 0
	for e in c13:
		if e["unit_id"] == "monster_hound":
			hounds += 1
		if e["unit_id"] == "monster_thug":
			thugs += 1
	check(c13.size() == 3 and hounds == 2 and thugs == 1, "creep_1_3 = hound x2 + thug x1")
	var b1 := CreepBuilder.build("boss_f1", 0)
	var boss_ok := false
	for e in b1:
		if e["unit_id"] == "boss_nchromer" and e["cell"] == Vector2i(6, 1):
			boss_ok = true
	check(boss_ok, "boss_f1 includes N사 크로머 at the centre-front cell (6,1)")
	check(b1.size() == 1 + CreepTable.escort_count(1), "boss_f1 has 1 boss + 2 escorts")
	var b3 := CreepBuilder.build("boss_f3", 0)
	check(b3.size() == 5 and int(b3[0]["star"]) == 3, "boss_f3 = 3-star boss + 4 escorts")
	var in_zone := _zone_ok(b3) and _zone_ok(b1) and _zone_ok(c13) and _zone_ok(CreepBuilder.build("elite_3", 1))
	check(in_zone, "every encounter: cells unique and inside x 4..7, y 0..3")
	var same_a := CreepBuilder.build("creep_1_3", 55)
	var same_b := CreepBuilder.build("creep_1_3", 55)
	check(same_a == same_b, "encounter placement deterministic for the same run seed")
	check(CreepBuilder.build("no_such_encounter", 0).is_empty(), "unknown encounter id -> empty setup")
	# 일반 조우 난이도 (EnemyBuilder 수치와 같은 범위)
	var f1 := CreepBuilder.build("creep_flex_1", 3)
	check(f1.size() >= 2 and f1.size() <= 3, "creep_flex_1 has 2..3 units (EnemyBuilder band)")
	var f3 := CreepBuilder.build("creep_flex_3", 3)
	check(f3.size() >= 4 and f3.size() <= 5, "creep_flex_3 has 4..5 units")
	var el := CreepBuilder.build("elite_2", 3)
	check(el.size() == 3 and DataRegistry.enemy_elite_ids().has(String(el[0]["unit_id"])), "elite_2: first unit is an elite enemy persona (3 units)")
	check(CreepBuilder.modifiers(1).get("enemy_kw_tier_cap", -1) == 1, "creep modifiers: enemy_kw_tier_cap = 1 on stage 1")
	check(CreepBuilder.encounter_info("boss_f2")["stage"] == 2 and CreepBuilder.encounter_info("boss_f2")["kind"] == "boss", "encounter_info boss_f2 = stage 2 boss")


func _test_rewards() -> void:
	print("[B5 rewards]")
	var won := CreepBuilder.rewards("creep_1_2", true, 1)
	check(won.size() == 1 and String(won[0]["type"]) == "encephalin" and int(won[0]["amount"]) == 3, "creep_1_2 win: 3 encephalin")
	var lost := CreepBuilder.rewards("creep_1_2", false, 1)
	check(lost.size() == 1 and int(lost[0]["amount"]) == 1, "creep_1_2 loss: half encephalin (3 -> 1), no cards")
	var l13 := CreepBuilder.rewards("creep_1_3", false, 1)
	check(l13.size() == 1 and String(l13[0]["type"]) == "encephalin", "creep_1_3 loss: encephalin only")
	var w13 := CreepBuilder.rewards("creep_1_3", true, 1)
	var unit_ok := false
	for it in w13:
		if String(it["type"]) == "unit" and int(it["cost"]) == 1 and DataRegistry.get_unit(String(it["unit_id"])) != null:
			unit_ok = true
	check(unit_ok, "creep_1_3 win: a 1-cost roster unit card")
	var wb1 := CreepBuilder.rewards("boss_f1", true, 1)
	var gift_ok := false
	var shards := 0
	for it in wb1:
		if String(it["type"]) == "gift_choice":
			var opts: Array = it["options"]
			gift_ok = int(it["tier"]) == 2 and opts.size() == 3
			var uniq: Dictionary = {}
			for o in opts:
				uniq[o] = true
				if DataRegistry.get_gift(String(o)).tier != 2:
					gift_ok = false
			if uniq.size() != 3:
				gift_ok = false
		if String(it["type"]) == "mirror_shards":
			shards = int(it["amount"])
	check(gift_ok, "boss_f1 win: T2 gift 3-choice with 3 distinct T2 options")
	check(shards == 2, "boss_f1 win: 2 mirror shards")
	var lb1 := CreepBuilder.rewards("boss_f1", false, 1)
	check(lb1.size() == 1 and int(lb1[0]["amount"]) == 3, "boss_f1 loss: only half encephalin (6 -> 3)")
	var a1 := CreepBuilder.rewards("boss_f1", true, 9)
	var b1 := CreepBuilder.rewards("boss_f1", true, 9)
	check(a1 == b1, "rewards deterministic for the same seed")
	var elite := CreepBuilder.rewards("elite_2", true, 2)
	var has_shard := false
	for it in elite:
		if String(it["type"]) == "mirror_shards" and int(it["amount"]) == 1:
			has_shard = true
	check(has_shard, "elite encounter win: +1 mirror shard")


func _test_power_and_formulas() -> void:
	print("[power / damage formulas]")
	var r := RivalState.new()
	r.id = "t_power"
	r.board[0] = {"unit_id": "lcb_meursault", "star": 1, "gifts": []}
	r.board[1] = {"unit_id": "liu_roja", "star": 2, "gifts": ["gift_ember_wing"]}
	# 1×1×1 + 4×2.5×(1+0.05) = 1 + 10.5 = 11.5
	check(is_equal_approx(r.power_score(), 11.5), "power_score = Σ cost×STAR_MULT×(1+0.05×gifts) = 11.5")
	var cp := r.copies()
	check(int(cp["liu_roja"]) == 3 and int(cp["lcb_meursault"]) == 1, "copies weighted by star (2★ = 3 copies)")
	var dmg := RivalRoster.loss_damage(2, [
		{"unit_id": "liu_gregor", "star": 2},
		{"unit_id": "lcb_meursault", "star": 1},
		{"unit_id": "liu_roja", "star": 1}])
	check(dmg == 10, "loss_damage example (FORMAT §5.5 A②: stage 2, [2★,1★,4코1★]) = 10")
	check(RivalRoster.loss_damage(1, []) == 2 and RivalRoster.loss_damage(3, []) == 8, "loss_damage base: stage 1 = 2, stage 3 = 8")
	check(RivalAI.cost_cap("1-5") == 2 and RivalAI.cost_cap("3-1") == 4, "cost cap grows per stage (2 / 4)")


func _test_serialization() -> void:
	print("[save / load]")
	var ro := _roster(2468)
	for lab in ALL_LABELS_EVOLVE:
		ro.evolve_all(lab)
	ro.resolve_vs_round("2-4", ro.rivals[0].id, true, _three_survivors())
	var d := ro.to_dict()
	var back := RivalRoster.from_dict(d)
	check(back.to_dict() == d, "roster to_dict -> from_dict round trip is identical")
	check(back.pick_opponent("3-1", 80).id == ro.pick_opponent("3-1", 80).id, "restored roster picks the same opponent")
	var rs := RivalState.from_dict(ro.rivals[1].to_dict())
	check(rs.to_dict() == ro.rivals[1].to_dict(), "RivalState round trip preserves board, gifts and hp")
