extends Node
## 합 폴리시 수용 테스트 (CLASH_V3 §1.2 짝짓기 경계 · §2.6 중합 쌍 유지 · §5.5 승리 스파크 · §1.5 4v4 간격).
## 실행: godot --headless --path <repo> res://scripts/dev/test_clash_polish.tscn [-- --no-sprites]
## 종료 코드: 실패가 없으면 0, 있으면 1. 스킨이 없으면 실측 1v1 접촉 시간은 SKIP(실패 아님).

const STEP := 1.0 / 60.0
const CONTACT_LIMIT := 3.0        ## 실스킨 1v1: 시작에서 쌍 성립까지 최대 시간(전투 시간, s)
const SEP_PX := 40.0              ## 비파트너 시각 간격 하한(px)
const SEP_OK_RATIO := 0.98        ## 간격 하한을 지킨 스텝 비율 하한

var _passes := 0
var _fails := 0
var _ended: Array = []            ## [a, b, reason] (EventBus.engage_ended)
var _started: Array = []          ## [a, b] (EventBus.engage_started)
var _report: Dictionary = {}      ## 수치 보고용


func _ready() -> void:
	call_deferred("_run")


func check(cond: bool, msg: String) -> void:
	if cond:
		_passes += 1
		print("  PASS  %s" % msg)
	else:
		_fails += 1
		print("  FAIL  %s" % msg)


func skip(msg: String) -> void:
	print("  SKIP  %s" % msg)


func _run() -> void:
	await get_tree().process_frame
	print("== test_clash_polish start")
	Engine.time_scale = 1.0
	EventBus.engage_ended.connect(_on_ended)
	EventBus.engage_started.connect(_on_started)
	_p1_heavy_holds_pair()
	_p2_loser_knocked_back_and_released()
	_p3_win_burst_strokes()
	_p4_skinned_1v1_contact_time()
	_p5_4v4_separation_scan()
	EventBus.engage_ended.disconnect(_on_ended)
	EventBus.engage_started.disconnect(_on_started)
	print("== result: %d passed, %d failed" % [_passes, _fails])
	print("== report: %s" % str(_report))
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


func _on_ended(a: Variant, b: Variant, reason: StringName) -> void:
	_ended.append([a, b, reason])


func _on_started(a: Variant, b: Variant) -> void:
	_started.append([a, b])


func _pair_key_of(a: Unit, b: Unit) -> String:
	return "%d:%d" % [mini(a.get_instance_id(), b.get_instance_id()), maxi(a.get_instance_id(), b.get_instance_id())]


## 1v1 쌍이 성립할 때까지 돌린다(실제 짝짓기 경로). 성공하면 true.
func _form_natural(b: BattleBoard, limit_s := 8.0) -> bool:
	var t := 0.0
	while t < limit_s and b.running:
		if b.engage.pairs.size() > 0 and float(b.engage.pairs[0].vis) >= 0.999:
			return true
		b.step(STEP)
		t += STEP
	return b.engage.pairs.size() > 0


# ---------------------------------------------------------------- P1 중합: 쌍 유지 · 뒤로 물러남 없음

func _p1_heavy_holds_pair() -> void:
	print("[P1 heavy clash keeps the engaged pair: no dissolve at start, offsets stay at contact]")
	var b := _board([_entry("lcb_meursault", Vector2i(2, 1))], [_entry("monster_thug", Vector2i(3, 1))])
	var a: Unit = b.units[0] if b.units[0].team == 0 else b.units[1]
	var d: Unit = b.units[1] if b.units[0].team == 0 else b.units[0]
	var formed := _form_natural(b)
	check(formed, "natural pair formed before the heavy clash")
	if not formed:
		_free_board(b)
		return
	var pair = b.engage.pair_of(a)
	var off_a: Vector2 = pair.off_a
	var pos0: Vector2 = a.position
	var ex0: int = int(b.engage.stats()["exchanges"])
	_ended.clear()
	var c = b.clash._start(a, d)
	c.sum_a = 1e9
	c.sum_b = 0.0
	check(b.engage.pair_of(a) == pair and b.engage.pair_of(d) == pair, "pair object kept at clash start (no dissolve)")
	check(not bool(pair.returning), "pair is not returning at clash start")
	var no_heavy_start := true
	var max_dev := 0.0
	for i in 10:   # 약 0.16 s: 예전 뒤로 물러남 구간
		b.step(STEP)
		max_dev = maxf(max_dev, a.position.distance_to(pos0))
		for e in _ended:
			if e[2] == &"heavy_start":
				no_heavy_start = false
	check(no_heavy_start, "no heavy_start release in the first 0.16 s")
	check(max_dev < 1.0, "no step-back: winner position moved %.2f px in 0.16 s (want < 1)" % max_dev)
	check(is_equal_approx(pair.off_a.x, off_a.x) and is_equal_approx(pair.off_a.y, off_a.y), "contact offset unchanged during hold")
	var ex_during := int(b.engage.stats()["exchanges"])
	var steps := 0
	while b.clash.active and steps < 1200:
		b.step(STEP)
		steps += 1
		if b.clash.active and b.engage.pair_of(a) == null:
			check(false, "pair lost while heavy clash still running")
			break
	check(int(b.engage.stats()["exchanges"]) == ex0, "no exchange was scheduled for the pair during the heavy clash (exch %d -> %d)" % [ex0, int(b.engage.stats()["exchanges"])])
	check(ex_during == ex0, "no exchange completed during the hold")
	_free_board(b)


# ---------------------------------------------------------------- P2 패자 넉백 · 해제 · 승자 스킬 · 마나 · 재성립 쿨다운

func _p2_loser_knocked_back_and_released() -> void:
	print("[P2 loser knocked back and released (heavy_loss), winner plays skill, mana 35%, reform cooldown]")
	for case_i in 2:
		var b := _board([_entry("lcb_meursault", Vector2i(2, 1))], [_entry("monster_thug", Vector2i(3, 1))])
		var a: Unit = b.units[0] if b.units[0].team == 0 else b.units[1]
		var d: Unit = b.units[1] if b.units[0].team == 0 else b.units[0]
		var formed := _form_natural(b)
		check(formed, "[case %d] pair formed" % case_i)
		if not formed:
			_free_board(b)
			continue
		var winner: Unit = a if case_i == 0 else d
		var loser: Unit = d if case_i == 0 else a
		var loser_cell0 := loser.cell
		_ended.clear()
		var c = b.clash._start(a, d)
		c.sum_a = 1e9 if case_i == 0 else 0.0
		c.sum_b = 0.0 if case_i == 0 else 1e9
		var t := 0.0
		while b.clash.active and t < 4.0:
			b.step(STEP)
			t += STEP
		check(not b.clash.active, "[case %d] clash resolved" % case_i)
		var heavy_loss := false
		for e in _ended:
			if e[2] == &"heavy_loss" and e[0] == loser or e[1] == loser and e[2] == &"heavy_loss":
				heavy_loss = true
		check(heavy_loss, "[case %d] pair released with reason heavy_loss" % case_i)
		check(loser.cell != loser_cell0, "[case %d] loser knocked back (cell %s -> %s)" % [case_i, str(loser_cell0), str(loser.cell)])
		check(is_equal_approx(loser.mana, loser.max_mana * 0.35), "[case %d] loser mana refunded to 35%% (%.1f)" % [case_i, loser.mana])
		check(winner.machine.current_name == &"skill", "[case %d] winner plays its skill" % case_i)
		var key := _pair_key_of(a, d)
		var cd: float = float(b.engage._reform_cd.get(key, 0.0))
		check(cd > 0.4, "[case %d] reform cooldown armed after release (%.2f s)" % [case_i, cd])
		var reformed := 0
		var t2 := 0.0
		_started.clear()
		while t2 < EngageRules.PAIR_REFORM_CD - 0.05:
			b.step(STEP)
			t2 += STEP
			reformed += _started.size()
			_started.clear()
		check(reformed == 0, "[case %d] no pair re-formed within the reform cooldown" % case_i)
		_free_board(b)


# ---------------------------------------------------------------- P3 승리 스파크 획 수 · 상한

func _p3_win_burst_strokes() -> void:
	print("[P3 win spark burst on the winning CLASH round: 12 strokes, longer, capped]")
	var b := _board([_entry("lcb_meursault", Vector2i(2, 1))], [_entry("monster_thug", Vector2i(3, 1))])
	var a: Unit = b.units[0] if b.units[0].team == 0 else b.units[1]
	var d: Unit = b.units[1] if b.units[0].team == 0 else b.units[0]
	var formed := _form_natural(b)
	check(formed, "pair formed for a light CLASH round")
	if not formed:
		_free_board(b)
		return
	var winner_tag := [""]
	var on_res := func(res: Dictionary) -> void:
		winner_tag[0] = str(res.get("winner", ""))
	EventBus.clash_resolved.connect(on_res)
	b.engage._start_clash(b.engage.pairs[0], 1.0, 1.0)
	var t := 0.0
	while b.engage.pairs.size() > 0 and not b.engage.pairs[0].ex.is_empty() and t < 4.0:
		b.step(STEP)
		t += STEP
	EventBus.clash_resolved.disconnect(on_res)
	var winner: Unit = a if winner_tag[0] == "a" else (d if winner_tag[0] == "b" else null)
	var loser: Unit = d if winner == a else a
	if winner == null:
		check(loser != null and loser.sp >= 0, "draw: no win burst expected")
		_free_board(b)
		return
	var wins := 0
	var strokes := 0
	for s in winner._sparks:
		if bool(s.get("win", false)):
			wins += 1
			strokes = (s.angs as Array).size()
	var loser_wins := 0
	for s in loser._sparks:
		if bool(s.get("win", false)):
			loser_wins += 1
	check(wins == 1 and loser_wins == 0, "one win burst on the winner only (winner %d, loser %d)" % [wins, loser_wins])
	check(strokes == Unit.SPARK_WIN_STROKES and strokes > 8, "win burst has %d strokes, more than the 8 of a big spark" % strokes)
	check(winner._sparks.size() <= Unit.SPARK_CAP, "spark list stays capped (%d <= %d)" % [winner._sparks.size(), Unit.SPARK_CAP])
	check(Unit.SPARK_WIN_LIFE > Unit.SPARK_BIG_LIFE, "win burst lives longer than a normal big spark")
	_report["win_strokes"] = strokes
	_free_board(b)


# ---------------------------------------------------------------- P4 실스킨 1v1: 쌍 성립까지 시간

func _p4_skinned_1v1_contact_time() -> void:
	print("[P4 real skinned 1v1: time from start to pair formation <= 3 s]")
	var b0 := _board([_entry("liu_gregor", Vector2i(1, 1))], [_entry("monster_g_chief_gregor", Vector2i(4, 1))])
	var skinned: bool = _first_unit(b0, 0).has_skin_sprite()
	_free_board(b0)
	if not skinned:
		skip("no skins (no assets or --no-sprites): real-skin contact time not measured")
		return
	var times: Array = []
	var adj_waits: Array = []
	for s in 6:
		seed(900 + s)
		var b := _board([_entry("liu_gregor", Vector2i(1, 1))], [_entry("monster_g_chief_gregor", Vector2i(4, 1))])
		var a: Unit = _first_unit(b, 0)
		var d: Unit = _first_unit(b, 1)
		var t_adj := -1.0
		var t_pair := -1.0
		var steps := 0
		while b.running and steps < 60 * 12:
			b.step(STEP)
			steps += 1
			if t_adj < 0.0 and a.alive and d.alive and a.target == d and d.target == a \
					and BoardGrid.chebyshev(a.cell, d.cell) <= mini(a.attack_range, 2):
				t_adj = b.elapsed
			if b.engage.pairs.size() > 0:
				t_pair = b.elapsed
				break
		times.append(snappedf(t_pair, 0.01))
		adj_waits.append(snappedf(t_pair - t_adj, 0.01) if t_adj >= 0.0 and t_pair >= 0.0 else -1.0)
		_free_board(b)
	var worst := 0.0
	for t in times:
		worst = maxf(worst, float(t))
	check(worst > 0.0 and worst <= CONTACT_LIMIT, "pair formed by %.2f s from start (worst of 6, want <= %.1f)" % [worst, CONTACT_LIMIT])
	_report["pair_time_s"] = times
	_report["adjacent_to_pair_s"] = adj_waits


func _first_unit(b: BattleBoard, team: int) -> Unit:
	for u in b.units:
		if u.team == team:
			return u
	return null


# ---------------------------------------------------------------- P5 4v4 시각 간격 스캔(20 시드 × 20 s)

func _p5_4v4_separation_scan() -> void:
	print("[P5 4v4 crowding: non-partner visual separation >= 40 px for >= 98%% of steps (20 seeds x 20 s)]")
	var ref_w: Array = ["lcb_heathcliff", "w_faust", "w_ryoshu", "w_donquixote"]
	var ref_b: Array = ["lcb_meursault", "liu_gregor", "liu_ishmael", "liu_roja"]
	var ally4: Array = [_entry(ref_w[0], Vector2i(2, 0)), _entry(ref_w[1], Vector2i(2, 2)),
		_entry(ref_w[2], Vector2i(1, 1)), _entry(ref_w[3], Vector2i(1, 3))]
	var enemy4: Array = [_entry(ref_b[0], Vector2i(5, 0)), _entry(ref_b[1], Vector2i(5, 2)),
		_entry(ref_b[2], Vector2i(6, 1)), _entry(ref_b[3], Vector2i(6, 3))]
	var total_steps := 0
	var ok_steps := 0
	var diag_n := 0
	var worst := 1e9
	for s in 20:
		seed(7700 + s)
		var b := _board(ally4, enemy4)
		var n := int(round(20.0 / STEP))
		for i in n:
			if not b.running:
				break
			b.step(STEP)
			var live: Array = []
			for u in b.units:
				if is_instance_valid(u) and u.alive:
					live.append(u)
			var step_min := 1e9
			for i1 in live.size():
				for j1 in range(i1 + 1, live.size()):
					var x: Unit = live[i1]
					var y: Unit = live[j1]
					if b.engage != null and b.engage.partner_of(x) == y:
						continue
					var dd: float = x.position.distance_to(y.position)
					if dd < SEP_PX and diag_n < 6:
						diag_n += 1
						print("  diag  t=%.2f %s(t%d %s cell%s pos%s pass%s) vs %s(t%d %s cell%s pos%s pass%s) d=%.1f" % [b.elapsed,
							x.unit_id if "unit_id" in x else "?", x.team, x.state, str(x.cell), str(x.position), str(x.is_passing()),
							y.unit_id if "unit_id" in y else "?", y.team, y.state, str(y.cell), str(y.position), str(y.is_passing()), dd])
					step_min = minf(step_min, dd)
			total_steps += 1
			worst = minf(worst, step_min)
			if step_min >= SEP_PX:
				ok_steps += 1
		_free_board(b)
	var ratio := float(ok_steps) / maxf(1.0, float(total_steps))
	print("  info  4v4 scan: steps %d, steps with all non-partner gaps >= %.0f px: %d (%.2f%%), worst gap %.1f px"
		% [total_steps, SEP_PX, ok_steps, ratio * 100.0, worst])
	_report["sep_ok_ratio"] = snappedf(ratio, 0.0001)
	_report["sep_worst_px"] = snappedf(worst, 0.1)
	check(ratio >= SEP_OK_RATIO, "non-partner separation >= 40 px on %.2f%% of steps (want >= 98%%)" % (ratio * 100.0))
