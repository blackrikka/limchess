extends Node
## CV-2 교전 관리자 수용 테스트 (docs/CLASH_V3.md §6.3 E6·E8·E11·E12·E13, §7.4 CV-2). 헤드리스, 프레임 대기 없음.
## 실행: godot --headless --path <repo> res://scripts/dev/test_engagement.tscn -- [--seeds=N]
## 기본 시드 수는 E8 용 20. 종료 코드: 실패가 없으면 0, 있으면 1.

const STEP := 1.0 / 60.0
const MIRROR := "lcb_heathcliff"
const E8_SECONDS := 30.0
const REF_W: Array = ["lcb_heathcliff", "w_faust", "w_ryoshu", "w_donquixote"]
const REF_B: Array = ["lcb_meursault", "liu_gregor", "liu_ishmael", "liu_roja"]

var _passes := 0
var _fails := 0
var _seeds := 20
var _log: Array = []        # exchange_resolved 결과 사본
var _deaths: Array = []     # [elapsed, unit] 순서대로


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
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--seeds="):
			_seeds = maxi(1, a.substr(8).to_int())
	EventBus.exchange_resolved.connect(_on_exchange)
	EventBus.unit_died.connect(_on_died)
	_e6_contact_geometry()
	_e8_mirror_cadence()
	_e11_three_to_one()
	_e12_death_and_reform()
	_e13_determinism()
	_engage_off_flag()
	_e7_separation_info()
	EventBus.exchange_resolved.disconnect(_on_exchange)
	EventBus.unit_died.disconnect(_on_died)
	print("== result: %d passed, %d failed" % [_passes, _fails])
	get_tree().quit(1 if _fails > 0 else 0)


# ---------------------------------------------------------------- 헬퍼

func _unit(id: String, c: Vector2i) -> Dictionary:
	return {"unit_id": id, "star": 1, "gifts": [], "cell": c}


func _board(ally: Array, enemy: Array, mods: Dictionary) -> BattleBoard:
	var b := BattleBoard.new()
	add_child(b)
	b.start(ally, enemy, mods)
	return b


func _free_board(b: BattleBoard) -> void:
	remove_child(b)
	b.free()


func _run_for(b: BattleBoard, seconds: float) -> void:
	var n := int(round(seconds / STEP))
	for i in n:
		if not b.running:
			break
		b.step(STEP)


func _run_until(b: BattleBoard, max_s: float, cond: Callable) -> bool:
	var t := 0.0
	while t < max_s and b.running:
		if cond.call():
			return true
		b.step(STEP)
		t += STEP
	return cond.call()


func _on_exchange(res: Dictionary) -> void:
	_log.append(res)


func _on_died(u: Variant) -> void:
	_deaths.append([_last_elapsed(), u])


var _board_ref: BattleBoard = null


func _last_elapsed() -> float:
	return _board_ref.elapsed if _board_ref != null and is_instance_valid(_board_ref) else -1.0


# ---------------------------------------------------------------- E6 접촉 기하 · 진입 · 복귀

func _e6_contact_geometry() -> void:
	print("[E6 가로 1:1 접촉 기하 · 진입 · 복귀]")
	seed(6001)
	var b := _board([_unit(MIRROR, Vector2i(3, 1))], [_unit(MIRROR, Vector2i(4, 1))], {})
	_board_ref = b
	var formed := _run_until(b, 3.0, func(): return b.engage != null and b.engage.pairs.size() == 1)
	check(formed, "가로 인접 1:1 쌍이 3 s 안에 성립한다")
	if not formed:
		_free_board(b)
		return
	var p = b.engage.pairs[0]
	_run_for(b, 0.2)
	var ua = p.a
	var ub = p.b
	var d: float = ua.position.distance_to(ub.position)
	# 기대값은 몸 폭에서 도출한다(스킨 없으면 폭 0 → 고정 28 px 미끄러짐 = 거리 64; 스킨 있으면 몸 간격 BODY_GAP 기준).
	var offs_w: Array = EngageRules.contact_offsets_w(ua.cell, ub.cell, int(ua.team), ua.contact_width(), ub.contact_width())
	var want_d: float = EngageRules.CELL_W - 2.0 * float(offs_w[0].x)
	check(absf(d - want_d) <= 1.0, "진입 후 200 ms 시각 거리 %.1f ± 1 px (측정 %.2f, 몸 폭 %.1f/%.1f)" % [want_d, d, ua.contact_width(), ub.contact_width()])
	check(b.engage.is_engaged(ua) and b.engage.is_engaged(ub), "진입 후 200 ms에도 교전 유지")
	b.engage.dissolve_pair(p, &"end")
	_run_for(b, 0.18)
	var gap_a: float = ua.position.distance_to(b.grid.cell_to_world(ua.cell))
	var gap_b: float = ub.position.distance_to(b.grid.cell_to_world(ub.cell))
	check(gap_a < 0.5 and gap_b < 0.5, "해제 후 180 ms 안에 칸 중심으로 복귀 (오차 %.3f / %.3f px)" % [gap_a, gap_b])
	check(b.engage.pairs.is_empty(), "복귀가 끝나면 쌍이 제거된다")
	_free_board(b)


# ---------------------------------------------------------------- E8 거울 1:1 리듬

func _e8_mirror_cadence() -> void:
	print("[E8 거울 1:1 — CLASH 비율 · 첫 교환 · 연속 AR · 10 s당 합 수, %d시드 x %.0f s]" % [_seeds, E8_SECONDS])
	var total_ex := 0
	var total_clash := 0
	var first_n := 0
	var first_clash := 0
	var max_ar_run := 0
	var pair_s := 0.0
	var clashes_all := 0
	var rates: Array = []
	for s in _seeds:
		seed(8000 + s)
		_log.clear()
		var b := _board([_unit(MIRROR, Vector2i(3, 1))], [_unit(MIRROR, Vector2i(4, 1))], {})
		_board_ref = b
		_run_for(b, E8_SECONDS)
		var st: Dictionary = b.engage.stats()
		pair_s += float(st["pair_seconds"])
		var run := 0
		var prev: Variant = null
		var clashes := 0
		for i in _log.size():
			var r: Dictionary = _log[i]
			var is_clash: bool = r["kind"] == &"clash"
			if i == 0:
				first_n += 1
				if is_clash:
					first_clash += 1
			total_ex += 1
			if is_clash:
				total_clash += 1
				clashes += 1
				run = 0
				prev = null
			else:
				var att: Variant = r["attacker"]
				run = run + 1 if (prev != null and prev == att) else 1
				prev = att
				max_ar_run = maxi(max_ar_run, run)
		clashes_all += clashes
		var ps := float(st["pair_seconds"])
		if ps >= 5.0:
			rates.append(float(clashes) / (ps / 10.0))
		_free_board(b)
	var ratio := float(total_clash) / float(maxi(1, total_ex))
	check(first_n > 0 and first_clash == first_n, "첫 교환은 전부 CLASH (%d/%d)" % [first_clash, first_n])
	check(ratio >= 0.28 and ratio <= 0.40, "CLASH 비율 %.3f in [0.28, 0.40] (교환 %d회)" % [ratio, total_ex])
	check(max_ar_run <= 3, "같은 공격자 연속 AR 최대 %d회 (<= 3)" % max_ar_run)
	var mean_rate := 0.0
	for x in rates:
		mean_rate += float(x)
	mean_rate = mean_rate / float(maxi(1, rates.size()))
	check(rates.is_empty() or (mean_rate >= 4.0 and mean_rate <= 6.0),
		"교전 10 s당 합 %.2f회 in [4, 6] (쌍 시간 %.1f s, 표본 %d)" % [mean_rate, pair_s, rates.size()])
	print("  info  합 수 %d, 시간 %.1f 쌍·s" % [clashes_all, pair_s])


# ---------------------------------------------------------------- E11 3:1 측면

func _e11_three_to_one() -> void:
	print("[E11 3:1 혼잡: 교전 쌍 1개, 측면 2명은 교전 밖]")
	seed(11001)
	# 아군 3명이 적 1명을 노린다. 적은 한 명과만 짝이 된다.
	var b := _board([_unit(MIRROR, Vector2i(3, 1)), _unit(MIRROR, Vector2i(3, 0)), _unit(MIRROR, Vector2i(3, 2))],
		[_unit(MIRROR, Vector2i(4, 1))], {})
	_board_ref = b
	var formed := _run_until(b, 3.0, func(): return b.engage.pairs.size() == 1)
	check(formed, "3:1에서 쌍이 1개 성립")
	var flank_ok := true
	var flank_sp := 0
	var max_pairs := 0
	var flank_attacking := false
	var ticks := int(round(8.0 / STEP))
	for i in ticks:
		if not b.running:
			break
		b.step(STEP)
		max_pairs = maxi(max_pairs, b.engage.pairs.size())
		for u in b.units:
			if not is_instance_valid(u) or not u.alive or u.team != 0:
				continue
			if b.engage.is_engaged(u):
				continue
			if u.state == &"attack":
				flank_attacking = true
		if b.engage.pairs.size() > 1:
			flank_ok = false
	check(max_pairs == 1 and flank_ok, "3:1 동안 쌍은 최대 1개 (최대 %d)" % max_pairs)
	check(flank_attacking, "측면 아군이 평타 상태(attack)로 교전 밖에서 공격한다")
	for u in b.units:
		if is_instance_valid(u) and u.alive and u.team == 0 and not b.engage.is_engaged(u):
			flank_sp += int(u.sp)
	print("  info  측면 아군 SP 합 %d (SP 페널티·처치 포함, 합 획득은 0이어야 한다는 단언은 CV-3 피해 규칙 이후)" % flank_sp)
	_free_board(b)


# ---------------------------------------------------------------- E12 사망 · 재성립 쿨다운

func _e12_death_and_reform() -> void:
	print("[E12 사망 · 해제 후 재성립 쿨다운]")
	seed(12001)
	_deaths.clear()
	_log.clear()
	var b := _board([_unit(MIRROR, Vector2i(3, 1))], [_unit(MIRROR, Vector2i(4, 1))], {"start_team_sp": 0})
	_board_ref = b
	var n := int(round(40.0 / STEP))
	var death_t := -1.0
	var ex_after_death := 0
	var pairs_after_death := -1
	for i in n:
		if not b.running:
			break
		var before := _log.size()
		b.step(STEP)
		if not _deaths.is_empty() and death_t < 0.0:
			death_t = float(_deaths[0][0])
		if death_t >= 0.0 and _log.size() > before:
			# 사망 시점 이후 새 교환이 생겼다면 죽은 쪽이 참여했는지 확인
			for k in range(before, _log.size()):
				var r: Dictionary = _log[k]
				if not (r["attacker"].alive and r["defender"].alive):
					ex_after_death += 1
		if death_t >= 0.0 and float(b.elapsed) > death_t + 0.2:
			pairs_after_death = b.engage.pairs.size()
			break
	if pairs_after_death < 0 and death_t >= 0.0:
		# 1:1이면 사망 직후 전투가 끝나고(finish → cancel_all) 쌍이 비워진다.
		pairs_after_death = b.engage.pairs.size()
	check(death_t >= 0.0, "전투 중 사망 발생 (t=%.2f s)" % death_t)
	check(ex_after_death == 0, "사망한 쪽이 낀 교환이 사망 후 추가로 일어나지 않음 (%d건)" % ex_after_death)
	check(pairs_after_death == 0, "사망 0.2 s 뒤 쌍 0개 (%d)" % pairs_after_death)
	_free_board(b)

	# 해제 후 재성립 쿨다운: range 해제 직후 0.55 s 동안 같은 쌍이 다시 서지 않는다.
	seed(12002)
	var b2 := _board([_unit(MIRROR, Vector2i(3, 1))], [_unit(MIRROR, Vector2i(4, 1))], {})
	_board_ref = b2
	_run_until(b2, 3.0, func(): return b2.engage.pairs.size() == 1)
	var p = b2.engage.pairs[0]
	b2.engage.dissolve_pair(p, &"range")
	var reformed_early := false
	var t := 0.0
	while t < 0.55 and b2.running:
		b2.step(STEP)
		t += STEP
		if b2.engage.pairs.size() > 0 and not b2.engage.pairs[0].returning:
			reformed_early = true
	check(not reformed_early, "해제 후 0.55 s 안에는 같은 쌍이 재성립하지 않는다")
	_free_board(b2)


# ---------------------------------------------------------------- E13 결정성

func _e13_determinism() -> void:
	print("[E13 결정성: 같은 시드 2회 → 교환 로그 동일]")
	var h1 := _exchange_hash(4242)
	var h2 := _exchange_hash(4242)
	check(h1 == h2 and h1 != "", "같은 시드 2회의 교환 로그 해시 동일 (%s)" % h1.left(12))


func _tag(u: Variant) -> String:
	return "%d:%d,%d" % [int(u.team), int(u.cell.x), int(u.cell.y)]


func _exchange_hash(seed_v: int) -> String:
	seed(seed_v)
	_log.clear()
	var b := _board([_unit(REF_W[0], Vector2i(2, 0)), _unit(REF_W[1], Vector2i(2, 2)), _unit(REF_W[2], Vector2i(1, 1))],
		[_unit(REF_B[0], Vector2i(5, 0)), _unit(REF_B[1], Vector2i(5, 2)), _unit(REF_B[2], Vector2i(6, 1))], {})
	_board_ref = b
	_run_for(b, 20.0)
	var parts: Array = []
	for r in _log:
		# 인스턴스 id는 실행마다 달라지므로 칸·진영으로 식별한다.
		parts.append("%s|%s>%s|%s|%.4f" % [r["kind"], _tag(r["attacker"]), _tag(r["defender"]), str(r["winner"]), float(r["t"])])
	var text := "\n".join(parts)
	_free_board(b)
	return text.md5_text()


# ---------------------------------------------------------------- engage_off 플래그

func _engage_off_flag() -> void:
	print("[engage_off: 쌍을 만들지 않는다(v2 기준선 경로)]")
	seed(13001)
	var b := _board([_unit(MIRROR, Vector2i(3, 1))], [_unit(MIRROR, Vector2i(4, 1))], {"engage_off": true})
	_board_ref = b
	_run_for(b, 10.0)
	var st: Dictionary = b.engage.stats()
	check(int(st["pairs_formed"]) == 0 and int(st["exchanges"]) == 0, "engage_off면 쌍·교환 0")
	check(b.is_finished() or b.elapsed >= 9.9, "engage_off 전투도 정상 진행")
	_free_board(b)


# ---------------------------------------------------------------- E7 정보: 4v4 시각 간격 (CV-5 수용 기준의 사전 측정, 단언 없음)

func _e7_separation_info() -> void:
	print("[E7 정보: 4v4 시각 간격. MIN_SEP 56 px(쌍 사이 48 px), 단언 없이 수치만 보고]")
	var ally4: Array = [_unit(REF_W[0], Vector2i(2, 0)), _unit(REF_W[1], Vector2i(2, 2)),
		_unit(REF_W[2], Vector2i(1, 1)), _unit(REF_W[3], Vector2i(1, 3))]
	var enemy4: Array = [_unit(REF_B[0], Vector2i(5, 0)), _unit(REF_B[1], Vector2i(5, 2)),
		_unit(REF_B[2], Vector2i(6, 1)), _unit(REF_B[3], Vector2i(6, 3))]
	var worst := 1.0e9
	var viol := 0
	var samples := 0
	for s in 6:
		seed(7700 + s)
		var b := _board(ally4, enemy4, {})
		_board_ref = b
		var n := int(round(20.0 / STEP))
		for i in n:
			if not b.running:
				break
			b.step(STEP)
			var live: Array = []
			for u in b.units:
				if is_instance_valid(u) and u.alive and not u.is_passing():
					live.append(u)
			for i1 in live.size():
				for j1 in range(i1 + 1, live.size()):
					var x = live[i1]
					var y = live[j1]
					var d: float = x.position.distance_to(y.position)
					var partner: bool = b.engage != null and b.engage.partner_of(x) == y
					samples += 1
					worst = minf(worst, d)
					if d < (48.0 if partner else 56.0):
						viol += 1
		_free_board(b)
	print("  info  최소 간격 %.1f px, 위반 %d / 표본 %d (6 battles x 20 s)" % [worst, viol, samples])
