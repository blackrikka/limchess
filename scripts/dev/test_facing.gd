extends Node
## 바라보기(facing) · 접촉 간격 · 스파크 테스트 (docs/CLASH_V3.md §1.5, §5.5). 헤드리스, 프레임 대기 없음.
## 실행: godot --headless --path <repo> res://scripts/dev/test_facing.tscn [-- --no-sprites]
## 종료 코드: 실패가 없으면 0, 있으면 1. 에셋이 없는 단언은 SKIP(실패 아님).
## (a) facing_step 순수 규칙: 좌/우, 데드존, 전환 잠금, 교전 잠금 없음
## (b) 시드 20개 1:1 · 4:4 주사: 교전 쌍은 항상 서로 마주 본다(위반 0), 사거리 3칸 안 타겟은 95% 이상 맞는다
## (c) 몸 간격 [4, 24] px (에셋 있는 페르소나만)
## (d) 스파크: 접촉 중 쌍 중점에 생기고 수명이 SPARK_*_LIFE 값이다

const STEP := 1.0 / 60.0
const SEEDS := 20
const SCAN_S := 10.0
const FACE_TARGET_RANGE := 3
const FACE_SETTLE := 0.25                 ## 방향 전환 후 이만큼(전투 시간) 지나야 타겟 방향 판정에 넣는다
const GAP_PERSONAS := ["lcb_gregor", "edgar_heir_gregor", "liu_gregor", "gregor_priest", "zwei_gregor"]

var _passes := 0
var _fails := 0
var _skipped := 0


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
	_skipped += 1
	print("  SKIP  %s" % msg)


func _run() -> void:
	await get_tree().process_frame
	_a_facing_rule()
	_c_contact_gap()
	_b_scan_battles()
	_d_sparks()
	print("== result: %d passed, %d failed, %d skipped" % [_passes, _fails, _skipped])
	get_tree().quit(1 if _fails > 0 else 0)


func _entry(uid: String, c: Vector2i) -> Dictionary:
	return {"unit_id": uid, "star": 1, "gifts": [], "cell": c}


func _board(ally: Array, enemy: Array) -> BattleBoard:
	var b := BattleBoard.new()
	add_child(b)
	b.start(ally, enemy, {})
	return b


func _free_board(b: BattleBoard) -> void:
	remove_child(b)
	b.free()


# ---------------------------------------------------------------- (a) 순수 규칙

func _a_facing_rule() -> void:
	print("== (a) facing_step")
	var r := Unit.facing_step(true, -50.0, 0.0, STEP, false)
	check(bool(r[0]) == false, "opponent 50 px left -> faces left")
	r = Unit.facing_step(false, 50.0, 0.0, STEP, false)
	check(bool(r[0]) == true, "opponent 50 px right -> faces right")
	r = Unit.facing_step(true, 5.0, 0.0, STEP, false)
	check(bool(r[0]) == true, "dead zone: |dx| 5 px keeps facing")
	r = Unit.facing_step(true, -Unit.FACE_DEAD, 0.0, STEP, false)
	check(bool(r[0]) == true, "dead zone edge (|dx| = FACE_DEAD) keeps facing")
	r = Unit.facing_step(true, -50.0, 0.0, STEP, false)
	check(bool(r[0]) == false and absf(float(r[1]) - Unit.FACE_LOCK) < 0.0001, "flip outside engagement sets the turn lock")
	r = Unit.facing_step(false, 50.0, 0.1, 0.02, false)
	check(bool(r[0]) == false, "turn lock: a flip inside the lock window is refused")
	check(absf(float(r[1]) - 0.08) < 0.0001, "turn lock counts down by dt")
	r = Unit.facing_step(false, 50.0, 0.0, STEP, false)
	check(bool(r[0]) == true, "after the lock expires the flip is allowed")
	r = Unit.facing_step(true, -50.0, 0.2, STEP, true)
	check(bool(r[0]) == false, "engaged pair: flips at once, lock ignored")
	r = Unit.facing_step(true, -2.0, 0.0, STEP, true)
	check(bool(r[0]) == false, "engaged pair: no dead zone (2 px to the left still flips)")


# ---------------------------------------------------------------- (c) 몸 간격

func _c_contact_gap() -> void:
	print("== (c) contact gap (body gap in px, want [4, 24])")
	var ok_any := false
	for uid in GAP_PERSONAS:
		var w := SpriteLibrary.get_figure_rect(uid, 120.0, 1).size.x
		if w <= 0.0:
			skip("no figure rect for %s (no assets)" % uid)
			continue
		ok_any = true
		var wo := 47.0
		var offs := EngageRules.contact_offsets_w(Vector2i(2, 1), Vector2i(3, 1), 0, w, wo)
		var sx: float = float(offs[0].x)
		var gap := EngageRules.body_gap(w, wo, sx)
		check(gap >= 4.0 and gap <= 24.0, "%s vs liu-width: body gap %.1f px in [4, 24] (width %.1f, slide %.1f)" % [uid, gap, w, sx])
	if not ok_any:
		skip("no sprite widths: contact gap not measured")
	var offs0 := EngageRules.contact_offsets_w(Vector2i(2, 1), Vector2i(3, 1), 0, 0.0, 0.0)
	check(absf(float(offs0[0].x) - EngageRules.SLIDE_X) < 0.001, "no widths: default slide unchanged (28 px)")


# ---------------------------------------------------------------- (b) 주사

func _battle_roster(mode: String) -> Array:
	if mode == "1v1":
		return [[_entry("liu_gregor", Vector2i(2, 1))], [_entry("monster_g_chief_gregor", Vector2i(5, 1))]]
	return [[
			_entry("liu_gregor", Vector2i(0, 1)),
			_entry("gregor_priest", Vector2i(2, 0)),
			_entry("lcb_gregor", Vector2i(1, 2)),
			_entry("zwei_gregor", Vector2i(3, 2)),
		], [
			_entry("monster_g_chief_gregor", Vector2i(5, 1)),
			_entry("monster_night_awl_capitano_gregor", Vector2i(6, 2)),
			_entry("monster_ryogopa_assistant_gregor", Vector2i(4, 0)),
			_entry("edgar_heir_gregor", Vector2i(7, 1)),
		]]


func _b_scan_battles() -> void:
	print("== (b) facing scan: %d seeds x (1v1, 4v4), %.0f s each" % [SEEDS, SCAN_S])
	var pair_steps := 0
	var pair_viol := 0
	var tgt_steps := 0
	var tgt_match := 0
	for mode in ["1v1", "4v4"]:
		for s in SEEDS:
			seed(7000 + s)
			var ros := _battle_roster(mode)
			var b := _board(ros[0], ros[1])
			var last_flip := {}
			var prev := {}
			var t := 0.0
			while t < SCAN_S and b.running:
				b.step(STEP)
				t += STEP
				for u in b.all_units:
					if not is_instance_valid(u) or not u.alive:
						continue
					var k: int = u.get_instance_id()
					if prev.has(k) and bool(prev[k]) != bool(u.face_right):
						last_flip[k] = t
					prev[k] = u.face_right
				if b.engage == null:
					continue
				for p in b.engage.pairs:
					if p.returning:
						continue
					var xa: float = float(p.a.position.x)
					var xb: float = float(p.b.position.x)
					if absf(xa - xb) <= 0.0001:
						continue
					pair_steps += 1
					var left = p.a if xa < xb else p.b
					var right = p.b if xa < xb else p.a
					if not (bool(left.face_right) and not bool(right.face_right)):
						pair_viol += 1
						if pair_viol <= 3:
							print("    viol mode=%s seed=%d t=%.2f L(team %d cell %s x %.1f face %s) R(team %d cell %s x %.1f face %s) kind=%s" % [mode, s, t, int(left.team), str(left.cell), float(left.position.x), str(left.face_right), int(right.team), str(right.cell), float(right.position.x), str(right.face_right), str(p.kind)])
				for u in b.all_units:
					if not is_instance_valid(u) or not u.alive or u.target == null or not is_instance_valid(u.target):
						continue
					if BoardGrid.chebyshev(u.cell, u.target.cell) > FACE_TARGET_RANGE:
						continue
					var dx: float = float(u.target.position.x) - float(u.position.x)
					if absf(dx) <= Unit.FACE_DEAD:
						continue
					if t - float(last_flip.get(u.get_instance_id(), -99.0)) < FACE_SETTLE:
						continue
					tgt_steps += 1
					if (dx > 0.0) == bool(u.face_right):
						tgt_match += 1
			_free_board(b)
	check(pair_steps > 0, "scan saw engaged pairs (%d pair-steps)" % pair_steps)
	check(pair_viol == 0, "engaged pairs face each other at every step (violations %d / %d)" % [pair_viol, pair_steps])
	var rate := float(tgt_match) / float(maxi(1, tgt_steps))
	check(tgt_steps > 0 and rate >= 0.95, "units face their target within %d cells: %.1f%% of %d steps (>= 95%%)" % [FACE_TARGET_RANGE, rate * 100.0, tgt_steps])


# ---------------------------------------------------------------- (d) 스파크

func _d_sparks() -> void:
	print("== (d) sparks at pair midpoint")
	seed(3101)
	var b := _board([_entry("liu_gregor", Vector2i(2, 1))], [_entry("monster_g_chief_gregor", Vector2i(3, 1))])
	var found := false
	var t := 0.0
	var seen_life_ok := true
	var mid_ok := true
	var n_checked := 0
	while t < 12.0 and b.running and not found:
		b.step(STEP)
		t += STEP
		for u in b.all_units:
			if not is_instance_valid(u) or u._sparks.is_empty():
				continue
			found = true
			var p = u._engage_partner()
			if p == null:
				continue
			var mid: Vector2 = (p.position - u.position) * 0.5 + Vector2(0.0, -Unit.CHEST_Y_FRAC * Unit.SKIN_HEIGHT_PX)
			for s in u._sparks:
				n_checked += 1
				var life := float(s.life)
				if absf(life - Unit.SPARK_BIG_LIFE) > 0.0001 and absf(life - Unit.SPARK_SMALL_LIFE) > 0.0001:
					seen_life_ok = false
				if (s.p as Vector2).distance_to(mid) > 0.5:
					mid_ok = false
	check(found, "a spark object is created during the duel")
	check(n_checked > 0 and mid_ok, "sparks sit at the pair midpoint (%d checked)" % n_checked)
	check(seen_life_ok, "spark life is SPARK_BIG_LIFE or SPARK_SMALL_LIFE (0.25-0.35 s band)")
	check(Unit.SPARK_BIG_LIFE >= 0.25 and Unit.SPARK_BIG_LIFE <= 0.35, "SPARK_BIG_LIFE in [0.25, 0.35] s")
	_free_board(b)
