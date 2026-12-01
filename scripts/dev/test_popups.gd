extends Node
## 전투 팝업 스택/병합 테스트. BattleBoard를 트리에 붙이지 않고 팝업 로직만 검사한다(드로잉 없음).
## 실행: godot --headless --path /home/user/limchess res://scripts/dev/test_popups.tscn
## 종료 코드: 실패가 없으면 0, 있으면 1.

const DMG := Color("#fff6e0")
const GOLD := Color("#ffe27a")

var _passes := 0
var _fails := 0


func _ready() -> void:
	_run()
	print("test_popups: %d passed, %d failed" % [_passes, _fails])
	get_tree().quit(1 if _fails > 0 else 0)


func _check(cond: bool, msg: String) -> void:
	if cond:
		_passes += 1
	else:
		_fails += 1
		print("FAIL: %s" % msg)


## 보드 하나와 유닛 8개(2행 4열, 트리 밖). 유닛 위치만 있으면 팝업 로직이 동작한다.
func _make_board() -> Array:
	var b := BattleBoard.new()
	var units: Array = []
	for i in range(8):
		var u := Node2D.new()
		u.position = Vector2(60.0 + 120.0 * float(i % 4), 110.0 * float(i / 4))
		b.units.append(u)
		units.append(u)
	return [b, units]


func _free_all(b: BattleBoard, units: Array) -> void:
	for u in units:
		u.free()
	b.free()


func _texts(b: BattleBoard) -> Array:
	var out: Array = []
	for p in b._popups:
		out.append(String(p["text"]))
	return out


func _run() -> void:
	var pair := _make_board()
	var b: BattleBoard = pair[0]
	var units: Array = pair[1]
	var u0: Node2D = units[0]
	var u1: Node2D = units[1]
	var anchor := Vector2(0.0, -50.0)

	# 1) 같은 유닛·같은 키워드 0.25초 안의 연속 틱은 하나로 합쳐진다.
	b.popup_unit(u0, anchor, "출혈 ", 12, GOLD)
	b.popup_unit(u0, anchor, "출혈 ", 12, GOLD)
	b.popup_unit(u0, anchor, "출혈 ", 12, GOLD)
	_check(b._popups.size() == 1, "병합: 세 틱이 한 팝업이어야 함 (got %d)" % b._popups.size())
	_check(_texts(b) == ["출혈 36"], "병합: 텍스트 '출혈 36' (got %s)" % str(_texts(b)))

	# 2) 다른 키워드는 합치지 않는다.
	b.popup_unit(u0, anchor, "화상 ", 5, GOLD)
	_check(b._popups.size() == 2, "키워드 분리: 2개여야 함")

	# 3) 다른 유닛은 합치지 않는다.
	b.popup_unit(u1, anchor, "출혈 ", 7, GOLD)
	_check(b._popups.size() == 3, "유닛 분리: 3개여야 함")

	# 4) 창(0.25초) 밖이면 새 팝업이다.
	b._update_popups(0.3)
	b.popup_unit(u0, anchor, "출혈 ", 4, GOLD)
	_check(_texts(b).has("출혈 4"), "창 밖: 새 팝업 '출혈 4'가 있어야 함 (got %s)" % str(_texts(b)))
	_check(_texts(b).has("출혈 36"), "창 밖: 기존 '출혈 36'은 그대로여야 함")

	# 5) 직접 피해: 치명(big)이 합쳐지면 큰 글씨·노란색으로 바뀐다.
	b.popup_unit(u0, anchor, "", 3, DMG)
	b.popup_unit(u0, anchor, "", 9, GOLD, true)
	var merged_ok := false
	for p in b._popups:
		if String(p["text"]) == "12" and bool(p["big"]) and p["color"] == GOLD:
			merged_ok = true
	_check(merged_ok, "치명 병합: '12' 큰 글씨·노란색 (got %s)" % str(_texts(b)))

	_free_all(b, units)

	# 6) 레인: 한 유닛에 이벤트 7개 → 최신이 레인 0, 이전일수록 18px 이상 위. 상한 5 초과분은 빨리 사라진다.
	pair = _make_board()
	b = pair[0]
	units = pair[1]
	u0 = units[0]
	for i in range(7):
		b.popup_unit(u0, anchor, "e%d" % i, -1, DMG)
	b._update_popups(0.0)
	var group: Array = []
	for p in b._popups:
		if p["unit"] == u0:
			group.append(p)
	_check(group.size() == 7, "레인: 7개 유지(수명 내) (got %d)" % group.size())
	var newest: Dictionary = group[group.size() - 1]
	_check(is_equal_approx(float(newest["lift"]), 0.0), "레인: 최신 레인 0")
	var short_cnt := 0
	for p in group:
		if float(p["end"]) < BattleBoard.POPUP_LIFE - 0.001:
			short_cnt += 1
	_check(short_cnt == 2, "상한: 6·7번째(오래된 쪽) 2개만 빨리 사라짐 (got %d)" % short_cnt)
	# 시간을 조금 흘린 뒤에도 간격(위치 = lift - RISE*f)이 18 이상이어야 한다.
	b._update_popups(0.35)
	group = []
	for p in b._popups:
		if p["unit"] == u0:
			group.append(p)
	var ys: Array = []
	for p in group:
		var f := clampf(float(p["age"]) / float(p["end"]), 0.0, 1.0)
		ys.append(float(p["lift"]) - BattleBoard.POPUP_RISE * f)
	var min_gap := INF
	for i in range(ys.size() - 1):
		# group은 생성 순서(오래된 것 먼저). 인접한 두 팝업의 y 차이.
		min_gap = minf(min_gap, absf(float(ys[i]) - float(ys[i + 1])))
	_check(min_gap >= BattleBoard.POPUP_LANE - 0.001, "레인 간격 ≥ %.0f (got %.2f)" % [BattleBoard.POPUP_LANE, min_gap])

	# 7) 팝업 수명이 지나면 사라진다.
	b._update_popups(2.0)
	_check(b._popups.is_empty(), "수명: 2초 뒤 모두 소멸")

	# 8) 보드 전체 상한: 대량 스팸해도 상한을 넘지 않는다.
	for i in range(400):
		b.popup_unit(units[i % 8], anchor, "x%d " % i, i, DMG)
		if i % 20 == 0:
			b._update_popups(0.1)
	_check(b._popups.size() <= BattleBoard.POPUP_MAX_TOTAL, "전체 상한 %d 이하 (got %d)" % [BattleBoard.POPUP_MAX_TOTAL, b._popups.size()])

	_free_all(b, units)

	# 9) 위치 전용 popup(호환): 유닛 팝업 기준점에 있으면 그 유닛에 붙고, 아니면 고정 위치 팝업이다.
	pair = _make_board()
	b = pair[0]
	units = pair[1]
	u0 = units[0]
	b.popup(u0.position + Vector2(0.0, -58.0), "혈찬", DMG)
	var attached := false
	for p in b._popups:
		if p["unit"] == u0 and is_equal_approx(Vector2(p["rel"]).y, -58.0):
			attached = true
	_check(attached, "호환 popup: 유닛 기준점이면 해당 유닛에 붙어야 함")
	b.popup(Vector2(-500.0, -500.0), "고정", DMG)
	var free_ok := false
	for p in b._popups:
		if String(p["text"]) == "고정" and p["unit"] == null:
			free_ok = true
	_check(free_ok, "호환 popup: 유닛이 없으면 고정 위치 팝업")
	_free_all(b, units)

	# 10) 3배속(speed_scale >= 2): 레인 14, 유닛당 상한 4, 수명 ×0.75. 1x 값은 위 검사들이 이미 고정한다.
	pair = _make_board()
	b = pair[0]
	units = pair[1]
	u0 = units[0]
	b.speed_scale = 3.0
	_check(is_equal_approx(b._popup_lane(), BattleBoard.POPUP_LANE_FAST), "3x: 레인 간격 %.0f" % BattleBoard.POPUP_LANE_FAST)
	_check(b._popup_cap() == BattleBoard.POPUP_CAP_FAST, "3x: 유닛당 상한 %d" % BattleBoard.POPUP_CAP_FAST)
	_check(is_equal_approx(b._popup_life(), BattleBoard.POPUP_LIFE_FAST), "3x: 수명 %.2f" % BattleBoard.POPUP_LIFE_FAST)
	for i in range(6):
		b.popup_unit(u0, anchor, "e%d" % i, -1, DMG)
	b._update_popups(0.0)
	group = []
	for p in b._popups:
		if p["unit"] == u0:
			group.append(p)
	_check(group.size() == 6, "3x: 6개 생성 (got %d)" % group.size())
	var capped := 0
	for p in group:
		if float(p["end"]) < BattleBoard.POPUP_LIFE_FAST - 0.001 and float(p["end"]) <= float(p["age"]) + 0.2 + 0.001:
			capped += 1
	_check(capped == 2, "3x: 5·6번째(오래된 쪽) 2개만 빨리 사라짐 (got %d)" % capped)
	_check(is_equal_approx(float(group[group.size() - 1]["end"]), BattleBoard.POPUP_LIFE_FAST), "3x: 새 팝업 수명 %.2f" % BattleBoard.POPUP_LIFE_FAST)
	b._update_popups(BattleBoard.POPUP_LIFE_FAST + 0.01)
	_check(b._popups.is_empty(), "3x: 수명 %.2f초 뒤 모두 소멸" % BattleBoard.POPUP_LIFE_FAST)
	_free_all(b, units)

