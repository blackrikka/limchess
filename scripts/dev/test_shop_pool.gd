extends Node
## TA-1 공유 풀 · 2단계 상점 추첨 테스트 (헤드리스).
## 실행: godot --headless --path <repo> res://scripts/dev/test_shop_pool.tscn
## 검증: BAG/재계산식, 라이벌 임시 모델, 2단계 추첨 확률, 빈 코스트 재정규화(1코 편향 버그 수정),
##       사건 제외, 같은 굴림 점유, 결정성, 상점 잠금 연결(TA-2 병합 후 실행, 아니면 SKIP).
## 종료 코드: 실패가 하나도 없으면 0, 있으면 1.

var _passes := 0
var _fails := 0
var _skips := 0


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
	_skips += 1
	print("  SKIP  %s" % msg)


func _run() -> void:
	await get_tree().process_frame
	print("== shop pool test start")
	_test_odds_table()
	_test_copies_and_remaining()
	_test_exclusion()
	_test_two_step_distribution()
	_test_probabilities()
	_test_fallback_renormalize()
	_test_same_roll_occupancy()
	_test_rival_model()
	_test_determinism()
	_test_start_round_shop_lock()
	print("== shop pool test: %d pass, %d fail, %d skip" % [_passes, _fails, _skips])
	get_tree().quit(1 if _fails > 0 else 0)


# ---------------------------------------------------------------- 오토로드 접근자
func _gs():
	return get_tree().root.get_node("/root/GameState")


func _dr():
	return get_tree().root.get_node("/root/DataRegistry")


## 상태 초기화: 새 런 + 상점 비움 + 사건 제외 해제 + 라이벌 점유 필드 제거.
func _reset() -> void:
	var gs = _gs()
	gs.new_run()
	gs.shop = []
	gs.event_flags["excluded_units"] = []


## 보드/벤치 칸 채우기. 보드 칸은 앞에서부터 채운다.
func _put_board(i: int, uid: String, star: int) -> void:
	_gs().board[i] = _gs().call("_make_instance", uid, star)


func _put_bench(i: int, uid: String, star: int) -> void:
	_gs().bench[i] = _gs().call("_make_instance", uid, star)


## 전 풀 유닛을 BAG 수량으로 채운 Dictionary.
func _full_counts() -> Dictionary:
	var out: Dictionary = {}
	for id in UnitPool.pool_ids():
		out[id] = UnitPool.bag_of(id)
	return out


## 슬롯 1개를 독립적으로 뽑는다(매번 counts 복사).
func _one_slot(level: int, base: Dictionary, rng: RandomNumberGenerator) -> Variant:
	var c: Dictionary = base.duplicate()
	return ShopLogic.roll_slot(level, c, rng)


# ---------------------------------------------------------------- 1) 확률표
func _test_odds_table() -> void:
	print("[odds table]")
	var all_ok := true
	var five := true
	for lv in range(3, 10):
		var row: Array = ShopLogic.ODDS_TABLE[lv]
		var s := 0
		for w in row:
			s += int(w)
		if s != 100:
			all_ok = false
		if row.size() != 5:
			five = false
	check(all_ok, "ODDS 7 rows (L3..L9) each sum to 100")
	check(five, "ODDS rows have 5 cost columns (1..5)")
	check(int(ShopLogic.ODDS_TABLE[9][4]) == 8, "L9 5-cost weight is 8")


# ---------------------------------------------------------------- 2) 사본·잔여
func _test_copies_and_remaining() -> void:
	print("[copies / remaining]")
	check(UnitPool.copies_of_star(1) == 1 and UnitPool.copies_of_star(2) == 3 \
			and UnitPool.copies_of_star(3) == 9, "copies_of_star 1/3/9")
	check(UnitPool.bag_of("liu_roja") == 10, "liu_roja (4-cost) BAG = 10")
	check(UnitPool.bag_of("monster_hound") == 0, "monster_hound is not a pool unit (BAG 0)")
	_reset()
	_put_board(0, "liu_roja", 2)
	_put_bench(0, "liu_roja", 1)
	check(int(UnitPool.player_copies().get("liu_roja", 0)) == 4,
			"player_copies: 2-star (3) + 1-star (1) = 4")
	check(UnitPool.remaining("liu_roja") == 6, "remaining(liu_roja) = 10 - 4 = 6 (no rivals)")
	_gs().shop = ["liu_roja"]
	check(UnitPool.remaining("liu_roja") == 5, "shop copy reduces remaining by 1")
	check(int(UnitPool.remaining_all(false).get("liu_roja", -1)) == 6,
			"remaining_all(false) ignores shop copies")
	_reset()


# ---------------------------------------------------------------- 3) 사건 제외
func _test_exclusion() -> void:
	print("[mirror exclusion]")
	_reset()
	_gs().event_flags["excluded_units"] = ["otis_barber"]
	check(UnitPool.remaining("otis_barber") == 0, "excluded unit has remaining 0")
	var seen := false
	for _i in range(1000):
		for uid in ShopLogic.roll_shop(9):
			if uid != null and String(uid) == "otis_barber":
				seen = true
	check(not seen, "excluded unit never appears in 5000 slots at L9")
	_reset()


# ---------------------------------------------------------------- 4) 2단계 분포
func _test_two_step_distribution() -> void:
	print("[two-step distribution]")
	_reset()
	var rng := RandomNumberGenerator.new()
	rng.seed = 7
	var base: Dictionary = _full_counts()
	# 3코 수량: ishmael 12, priest 6, ryoshu 0, zwei 12 (로스터 3코 4종)
	base["liu_ishmael"] = 12
	base["gregor_priest"] = 6
	base["w_ryoshu"] = 0
	base["zwei_gregor"] = 12
	var n := 20000
	var hit3 := 0
	var ishm := 0
	var priest := 0
	var ryo := 0
	var c5 := 0
	for _i in range(n):
		var uid = _one_slot(9, base, rng)
		if uid == null:
			continue
		var d: UnitData = _dr().get_unit(String(uid))
		if d.cost == 3:
			hit3 += 1
			if String(uid) == "liu_ishmael":
				ishm += 1
			elif String(uid) == "gregor_priest":
				priest += 1
			elif String(uid) == "w_ryoshu":
				ryo += 1
		if d.cost == 5:
			c5 += 1
	# L9 weights 10/18/30/34/8, 5코 유닛 0 -> 3코 = 30/92
	var ratio3 := float(hit3) / float(n)
	check(absf(ratio3 - 30.0 / 92.0) < 0.015, "L9 3-cost share ~32.6%% (got %.2f%%)" % (ratio3 * 100.0))
	var share_i := float(ishm) / float(maxi(hit3, 1))
	var share_p := float(priest) / float(maxi(hit3, 1))
	check(absf(share_i - 0.40) < 0.02, "ishmael ~40%% of 3-cost hits (got %.2f%%)" % (share_i * 100.0))
	check(absf(share_p - 0.20) < 0.02, "priest ~20%% of 3-cost hits (got %.2f%%)" % (share_p * 100.0))
	check(ryo == 0, "ryoshu (remaining 0) never drawn")
	check(c5 == 0, "5-cost never drawn when no 5-cost units exist")


# ---------------------------------------------------------------- 5) 확률 검산
func _test_probabilities() -> void:
	print("[probability checks]")
	_reset()
	var full: Dictionary = _full_counts()
	check(absf(ShopLogic.prob_of("liu_roja", 7, full) - 0.025253) < 1e-5,
			"prob_of(liu_roja, L7, full) = 0.025253")
	var w := full.duplicate()
	w["w_donquixote"] = 7
	check(absf(ShopLogic.prob_of("liu_roja", 7, w) - 0.027300) < 1e-5,
			"prob_of(liu_roja, L7) with W donquixote 3 held = 0.027300")
	check(absf(ShopLogic.prob_of("liu_ishmael", 6, full) - 0.0625) < 1e-9,
			"prob_of(liu_ishmael, L6, full) = 0.0625")
	check(ShopLogic.prob_of("liu_roja", 3, full) == 0.0, "prob_of 4-cost at L3 = 0 (weight 0)")
	check(ShopLogic.prob_of("nobody", 7, full) == 0.0, "prob_of unknown id = 0")


# ---------------------------------------------------------------- 6) 빈 코스트 폴백
func _test_fallback_renormalize() -> void:
	print("[empty cost renormalize]")
	_reset()
	var rng := RandomNumberGenerator.new()
	rng.seed = 11
	# 2코 전부 제외 (수량 0). L3 = 1코 75 / 2코 25 -> 2코 후보 없음 -> 전부 1코
	var base: Dictionary = {}
	for id in UnitPool.pool_ids():
		if UnitPool.bag_of(id) > 0 and _dr().get_unit(id).cost != 2:
			base[id] = UnitPool.bag_of(id)
		else:
			base[id] = 0
	var null_n := 0
	var non_one := 0
	for _i in range(5000):
		var uid = _one_slot(3, base, rng)
		if uid == null:
			null_n += 1
		elif _dr().get_unit(String(uid)).cost != 1:
			non_one += 1
	check(null_n == 0, "L3 with 2-cost empty: 5000 slots, no null")
	check(non_one == 0, "L3 with 2-cost empty: all slots are 1-cost (no leak to other costs)")
	var none: Dictionary = {}
	check(ShopLogic.roll_slot(9, none, rng) == null, "all costs empty -> roll_slot null")


# ---------------------------------------------------------------- 7) 같은 굴림 점유
func _test_same_roll_occupancy() -> void:
	print("[same-roll occupancy]")
	_reset()
	var rng := RandomNumberGenerator.new()
	rng.seed = 3
	var counts: Dictionary = {"liu_roja": 1}
	var first = ShopLogic.roll_slot(9, counts, rng)
	var second = ShopLogic.roll_slot(9, counts, rng)
	check(String(first) == "liu_roja", "only liu_roja (1 left) is drawn first")
	check(second == null, "second slot in same roll cannot draw liu_roja again (0 left)")
	check(int(counts["liu_roja"]) == 0, "counts decremented by the drawn unit")


# ---------------------------------------------------------------- 8) 라이벌 임시 모델
func _test_rival_model() -> void:
	print("[rival model]")
	_reset()
	var alive := UnitPool.simulated_rival_holdings(20)
	var ok4 := true
	var ok1 := true
	var ok3 := true
	for id in ["liu_roja", "roja_princess", "w_donquixote", "edgar_heir_gregor"]:
		if int(alive[id]) != 4:
			ok4 = false
	for id in ["lcb_meursault", "lcb_donquixote", "lcb_heathcliff", "lcb_gregor"]:
		if int(alive[id]) != 7:
			ok1 = false
	for id in ["liu_ishmael", "gregor_priest", "w_ryoshu", "zwei_gregor"]:
		if int(alive[id]) != 5:
			ok3 = false
	check(ok4, "all rivals alive, round 20: each 4-cost holds 4")
	check(ok1, "all rivals alive, round 20: each 1-cost holds 7")
	check(ok3, "all rivals alive, round 20: each 3-cost holds 5")
	var burn_dead := UnitPool.simulated_rival_holdings(20, {Enums.Keyword.BURN: false})
	check(int(burn_dead["liu_roja"]) == 0, "BURN rival dead: liu_roja holds floor(10*0.1*6/7) = 0")
	check(int(burn_dead["roja_princess"]) == 3, "BURN rival dead: other 4-cost holds floor(10*(0.3+0.1*6/7)) = 3")
	var r0 := UnitPool.simulated_rival_holdings(0)
	var zero := true
	for id in r0.keys():
		if int(r0[id]) != 0:
			zero = false
	check(zero, "round 0: no rival holdings")
	# 상한: 4코 holdings <= floor(0.6 * 10) = 6
	var capped := true
	for id in alive.keys():
		var bag := UnitPool.bag_of(id)
		if int(alive[id]) > floori(0.6 * float(bag)):
			capped = false
	check(capped, "rival holdings never exceed 0.6 * BAG")
	# 필드가 없으면 refresh는 무시 (TA-2 병합 전 안전)
	if _gs().get("rival_holdings") == null:
		UnitPool.refresh_rival_holdings(20)
		check(_gs().get("rival_holdings") == null, "refresh_rival_holdings is a no-op without the field")
	else:
		skip("refresh_rival_holdings no-op check (rival_holdings field exists, TA-2 merged)")
	_reset()


# ---------------------------------------------------------------- 9) 결정성
func _test_determinism() -> void:
	print("[determinism]")
	_reset()
	var r1 := RandomNumberGenerator.new()
	r1.seed = 99
	var a: Array = ShopLogic.roll_shop(9, r1)
	var r2 := RandomNumberGenerator.new()
	r2.seed = 99
	var b: Array = ShopLogic.roll_shop(9, r2)
	check(a == b, "same seed -> identical roll_shop result")
	check(a.size() == ShopLogic.SHOP_SLOTS, "roll_shop returns 5 slots")
	_reset()


# ---------------------------------------------------------------- 10) 상점 잠금 연결
func _test_start_round_shop_lock() -> void:
	print("[start_round_shop / lock]")
	_reset()
	var gs = _gs()
	if not gs.has_method("consume_shop_lock"):
		skip("start_round_shop keeps locked shop (GameState.consume_shop_lock not merged yet)")
		var fresh: Array = ShopLogic.start_round_shop(9)
		check(fresh.size() == ShopLogic.SHOP_SLOTS, "start_round_shop without lock rolls 5 slots")
		_reset()
		return
	ShopLogic.roll_shop(9)
	var before: Array = gs.shop.duplicate()
	gs.set("shop_locked", true)
	var after: Array = ShopLogic.start_round_shop(9)
	check(after == before, "locked shop is kept by start_round_shop")
	check(not bool(gs.get("shop_locked")), "lock is consumed (released) after one round")
	_reset()
