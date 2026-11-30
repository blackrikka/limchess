extends Node
## WP-E 경제 · HUD 테스트 (헤드리스).
## 실행: godot --headless --path /home/user/limchess res://scripts/dev/test_economy.tscn
## 검증: LCB 수입/무료 리롤, 히든 DANTE_CLOCK 카운트(고유 sinner_id), HUD 히든 표시 규칙, 툴팁.
## DANTE_CLOCK 데이터(WP-D)가 없으면 레지스트리 의존 검사는 PENDING으로 건너뛴다.
## 종료 코드: 실패가 하나도 없으면 0, 있으면 1.

var _passes := 0
var _fails := 0
var _pending := 0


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
	print("== economy test start")
	_test_lcb_income()
	_test_lcb_tier_mapping()
	_test_hidden_count()
	_test_hud_rules()
	_test_hud_integration()
	print("== economy test: %d pass, %d fail, %d pending" % [_passes, _fails, _pending])
	get_tree().quit(1 if _fails > 0 else 0)


# ---------------------------------------------------------------- 오토로드 접근자
func _gs():
	return get_tree().root.get_node("/root/GameState")


func _dr():
	return get_tree().root.get_node("/root/DataRegistry")


## 보드 칸에 유닛 배치(1성, 기프트 없음). 보드를 비운 뒤 ids를 앞칸부터 채운다.
func _set_board(ids: Array) -> void:
	var gs = _gs()
	gs.new_run()
	for i in range(ids.size()):
		gs.board[i] = {"unit_id": ids[i], "star": 1, "gifts": []}


func _make_syn(kind: int, thresholds: Array, descs: Array) -> SynergyData:
	var s := SynergyData.new()
	s.synergy_id = "TEST_%d" % kind
	s.display_name = "테스트"
	s.kind = kind
	s.thresholds.assign(thresholds)
	s.tier_descriptions.assign(descs)
	return s


# ---------------------------------------------------------------- LCB 수입 · 리롤

func _test_lcb_income() -> void:
	print("[lcb income]")
	# LCB 4종: lcb_meursault, lcb_donquixote, lcb_heathcliff, lcb_gregor -> T2
	_set_board(["lcb_meursault", "lcb_donquixote", "lcb_heathcliff", "lcb_gregor"])
	var gs = _gs()
	var rerolls_before: int = gs.free_rerolls
	var gold_before: int = gs.gold
	var inc: Dictionary = gs.end_round_income()
	check(int(inc["synergy"]) == 2, "LCB 4 -> income synergy bonus +2")
	check(int(inc["lcb_reroll"]) == 1, "LCB 4 -> lcb_reroll 1")
	check(gs.free_rerolls == rerolls_before + 2, "LCB 4 -> free rerolls +2 (base 1 + lcb 1)")
	check(gs.gold == gold_before + int(inc["total"]), "LCB 4 -> total applied to gold")
	check(int(inc["total"]) == int(inc["base"]) + int(inc["interest"]) + int(inc["streak"]) + int(inc["synergy"]),
		"LCB 4 -> income breakdown sums to total")

	# LCB 2종 -> T1: 수입 +1, 리롤 기본 +1만
	_set_board(["lcb_meursault", "lcb_donquixote"])
	rerolls_before = gs.free_rerolls
	inc = gs.end_round_income()
	check(int(inc["synergy"]) == 1, "LCB 2 -> income synergy bonus +1")
	check(int(inc["lcb_reroll"]) == 0, "LCB 2 -> lcb_reroll 0")
	check(gs.free_rerolls == rerolls_before + 1, "LCB 2 -> free rerolls +1")

	# LCB 1종 -> 보너스 없음
	_set_board(["lcb_meursault"])
	inc = gs.end_round_income()
	check(int(inc["synergy"]) == 0 and int(inc["lcb_reroll"]) == 0, "LCB 1 -> no LCB bonus")


func _test_lcb_tier_mapping() -> void:
	print("[lcb tier mapping]")
	var gs = _gs()
	# 실제 도달 불가(LCB 4종뿐)하므로 T3는 함수 직접 호출로 검증.
	check(gs._synergy_income_bonus({"LCB": {"tier": 6}}) == 4, "LCB T3 (6) -> income +4")
	check(gs._synergy_income_bonus({"LCB": {"tier": 4}}) == 2, "LCB T2 (4) -> income +2")
	check(gs._synergy_income_bonus({"LCB": {"tier": 2}}) == 1, "LCB T1 (2) -> income +1")
	check(gs._synergy_income_bonus({"LCB": {"tier": 0}}) == 0, "LCB none -> income 0")
	check(gs._lcb_reroll_bonus({"LCB": {"tier": 2}}) == 0, "LCB T1 -> reroll bonus 0")
	check(gs._lcb_reroll_bonus({"LCB": {"tier": 4}}) == 1, "LCB T2 -> reroll bonus 1")
	check(gs._lcb_reroll_bonus({"LCB": {"tier": 6}}) == 1, "LCB T3 -> reroll bonus 1 (non-cumulative, same as T2)")
	check(gs._lcb_reroll_bonus({}) == 0, "no LCB key -> reroll bonus 0")


# ---------------------------------------------------------------- 히든 카운트

func _test_hidden_count() -> void:
	print("[hidden DANTE_CLOCK count]")
	var gs = _gs()
	var dr = _dr()
	var clock := _make_syn(3, [6, 9], ["h6", "h9"])
	# 같은 그레고르 3명 + 메르소 = 고유 sinner 2
	_set_board(["liu_gregor", "gregor_priest", "zwei_gregor", "lcb_meursault"])
	var datas: Array[UnitData] = []
	for i in range(4):
		datas.append(dr.get_unit(String(gs.board[i]["unit_id"])))
	check(gs._synergy_count(clock, datas) == 2, "same sinner x3 + 1 other -> hidden count 2")

	# 같은 그레고르 3명만 -> 1
	var g_only: Array[UnitData] = [dr.get_unit("liu_gregor"), dr.get_unit("gregor_priest"), dr.get_unit("zwei_gregor")]
	check(gs._synergy_count(clock, g_only) == 1, "three gregors -> hidden count 1")

	# 적 전용(sinner -1) 제외
	var with_enemy: Array[UnitData] = [dr.get_unit("monster_hound"), dr.get_unit("lcb_meursault")]
	check(gs._synergy_count(clock, with_enemy) == 1, "enemy sinner -1 excluded from hidden count")

	# 6명 고유 수감자
	_set_board(["liu_gregor", "lcb_meursault", "liu_ishmael", "liu_roja", "otis_barber", "w_faust"])
	var six: Array[UnitData] = []
	for i in range(6):
		six.append(dr.get_unit(String(gs.board[i]["unit_id"])))
	check(gs._synergy_count(clock, six) == 6, "six distinct sinners -> hidden count 6")

	# 키워드 시너지 카운트는 기존 방식 유지: 화상 4명 -> 4
	var burn := _make_syn(1, [2, 4, 6], ["a", "b", "c"])
	burn.keyword = Enums.Keyword.BURN
	var liu4: Array[UnitData] = [dr.get_unit("liu_gregor"), dr.get_unit("liu_ishmael"),
		dr.get_unit("liu_roja"), dr.get_unit("lcb_meursault")]
	check(gs._synergy_count(burn, liu4) == 4, "keyword count unchanged (4 BURN-tagged units -> 4)")


# ---------------------------------------------------------------- HUD 규칙 (로컬 데이터)

func _test_hud_rules() -> void:
	print("[HUD hidden rules]")
	var clock := _make_syn(3, [6, 9], ["h6", "h9"])
	check(SynergyHUD.row_visibility(clock, 3) == SynergyHUD.ROW_SKIP, "hidden count 3 -> no row")
	check(SynergyHUD.row_visibility(clock, 4) == SynergyHUD.ROW_HIDDEN, "hidden count 4 -> ??? row")
	check(SynergyHUD.row_visibility(clock, 5) == SynergyHUD.ROW_HIDDEN, "hidden count 5 -> ??? row")
	check(SynergyHUD.row_visibility(clock, 6) == SynergyHUD.ROW_SHOWN, "hidden count 6 -> revealed")
	check(SynergyHUD.row_visibility(clock, 9) == SynergyHUD.ROW_SHOWN, "hidden count 9 -> revealed")
	check(SynergyHUD.tooltip_for(clock, SynergyHUD.ROW_HIDDEN).find("h6") == -1,
		"??? row tooltip hides descriptions")

	var kw := _make_syn(1, [2, 4, 6], ["d2", "d4", "d6"])
	check(SynergyHUD.row_visibility(kw, 0) == SynergyHUD.ROW_SHOWN, "non-hidden synergy always shown")
	var tip := SynergyHUD.tooltip_for(kw, SynergyHUD.ROW_SHOWN)
	check(tip.find("d2") >= 0 and tip.find("d4") >= 0 and tip.find("d6") >= 0,
		"row tooltip lists all tier descriptions")


# ---------------------------------------------------------------- HUD 통합 (DANTE_CLOCK 데이터 필요)

func _test_hud_integration() -> void:
	print("[HUD integration]")
	if _dr().get_synergy("DANTE_CLOCK") == null:
		_pending += 1
		print("  PENDING WP-D  DANTE_CLOCK not in DataRegistry yet: integration checks skipped")
		return

	var hud := SynergyHUD.new()
	get_tree().root.add_child(hud)

	_set_board(["liu_gregor", "lcb_meursault", "liu_ishmael"])
	hud.refresh()
	check(_find_label_prefix(hud, "???") == "", "3 distinct sinners -> no ??? row")

	_set_board(["liu_gregor", "lcb_meursault", "liu_ishmael", "liu_roja"])
	hud.refresh()
	check(_find_label_prefix(hud, "???") != "", "4 distinct sinners -> ??? row shown")

	_set_board(["liu_gregor", "lcb_meursault", "liu_ishmael", "liu_roja", "otis_barber", "w_faust"])
	hud.refresh()
	check(_find_label_prefix(hud, "???") == "", "6 distinct sinners -> revealed (no ??? row)")
	check(_find_label_contains(hud, "단테의 시계 공명") != "" or _find_label_contains(hud, "시계 공명") != "",
		"6 distinct sinners -> revealed name shown")

	hud.queue_free()


func _find_label_prefix(node: Node, prefix: String) -> String:
	var s := _find_label_contains(node, prefix)
	return s if s.begins_with(prefix) else ""


func _find_label_contains(node: Node, needle: String) -> String:
	if node is Label and String((node as Label).text).find(needle) >= 0:
		return (node as Label).text
	for c in node.get_children():
		var r := _find_label_contains(c, needle)
		if r != "":
			return r
	return ""
