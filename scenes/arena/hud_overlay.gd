class_name HudOverlay
extends CanvasLayer
## FR-C: 3D 아레나 위의 2D 오버레이(docs/FORMAT_REDESIGN.md §2.3 · §2.5). 레이어 10 (BattleBoard의 UI 레이어 20보다 아래).
## 매 프레임 BoardView3D 의 유닛 뷰를 Camera3D.unproject_position 으로 화면에 옮겨 그린다:
## 머리 위 이름·별·SP, 발 아래 HP/마나/보호막 바·키워드 칩, 교전 링, 플레이트 이니셜, 데미지/키워드 팝업, 합 스파크.
## 전투 로직은 읽기만 한다. 팝업과 스파크는 숨겨진 BattleBoard 의 _popups 와 Unit 의 _sparks 를 폴링해 다시 그린다.

const LAYER := 10
const NAME_PT := 10
const CHIP_W := 30.0
const CHIP_H := 11.0
const BAR_W := 80.0
const WORLD_POP_LIFE := 0.9
const SKIN_FEET := UnitView3D.SKIN_FEET
const SKIN_PX := UnitView3D.SKIN_PX
const POP_RISE := 14.0            ## BattleBoard.POP_RISE 와 같은 값(팝업이 떠오르는 px)
const CHIP_KWS := [1, 2, 3, 4, 5, 6, 7]
const CHIP_MAX := 4

var board: BoardView3D = null
var camera: ArenaCamera = null
var font: Font = null

var _canvas: Control = null
var _world_pops: Array = []
var _by_unit: Dictionary = {}     ## instance_id -> UnitView3D (그리기 중 임시)


func _ready() -> void:
	layer = LAYER
	font = ThemeDB.fallback_font   # 전투 보드(BattleBoard)와 같은 글꼴을 쓴다(한글 글꼴은 호출측이 정한다)
	_canvas = Control.new()
	_canvas.name = "Canvas"
	_canvas.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_canvas.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_canvas)
	_canvas.draw.connect(_draw_all)


func setup(b: BoardView3D, cam: ArenaCamera) -> void:
	board = b
	camera = cam


func _process(delta: float) -> void:
	for p in _world_pops:
		p["age"] = float(p["age"]) + delta
	_world_pops = _world_pops.filter(func(p): return float(p["age"]) < WORLD_POP_LIFE)
	if _canvas != null:
		_canvas.queue_redraw()


## 월드 점에 뜨는 텍스트(BoardView.popup_world 가 부른다).
func add_world_popup(world: Vector3, text: String, color: Color) -> void:
	_world_pops.append({"world": world, "text": text, "color": color, "age": 0.0})


func _draw_all() -> void:
	if board == null or camera == null or font == null:
		return
	_by_unit.clear()
	var views: Array = board.unit_views()
	for v in views:
		if v is UnitView3D and (v as UnitView3D).unit != null and is_instance_valid((v as UnitView3D).unit):
			_by_unit[(v as UnitView3D).unit.get_instance_id()] = v
	var sim := board.sim()
	# 1) 스파크(유닛 몸 위에 그려지도록 먼저)
	if sim != null and is_instance_valid(sim):
		for u in sim.all_units:
			if not is_instance_valid(u) or not _by_unit.has(u.get_instance_id()):
				continue
			_draw_sparks(_by_unit[u.get_instance_id()] as UnitView3D, u)
	# 2) 유닛 HUD
	for v in views:
		_draw_unit(v as UnitView3D)
	# 3) 전투 팝업(숨긴 BattleBoard 의 목록을 그대로 따른다)
	if sim != null and is_instance_valid(sim):
		_draw_sim_popups(sim)
	# 4) 월드 팝업
	for p in _world_pops:
		_draw_world_pop(p)


# ---------- 유닛 HUD ----------

func _draw_unit(v: UnitView3D) -> void:
	if v == null or not is_instance_valid(v):
		return
	var u: Unit = v.unit if (v.unit != null and is_instance_valid(v.unit)) else null
	var feet := camera.screen_of(v.position)
	if feet.x < 0.0:
		return
	var name_str := _short_name(v.uid)
	var top_m := UnitView3D.UNIT_HEIGHT_M if v.is_skinned() else 1.19
	var head := camera.screen_of(v.position + Vector3(0.0, top_m, 0.0))
	var star := v.star
	var team_col: Color = LimbusTheme.GOLD if v.team == 0 else LimbusTheme.CRIMSON
	if not v.is_skinned():
		# 플레이트: 이니셜을 플레이트 중앙에 그린다.
		var mid := camera.screen_of(v.position + Vector3(0.0, 0.6, 0.0))
		if mid.x >= 0.0:
			var initial := name_str.substr(0, 1) if name_str != "" else "?"
			_text_c(mid + Vector2(0.0, 10.0), initial, 30, team_col)
	# 이름(머리 위)과 별·SP
	if head.x >= 0.0:
		_text_c(head + Vector2(0.0, -6.0), name_str, NAME_PT, LimbusTheme.BONE, true)
		for i in star:
			_canvas.draw_circle(head + Vector2(-22.0 + float(i) * 6.0, -15.0), 2.4, LimbusTheme.GOLD)
	if u == null:
		return
	var alive := bool(u.alive)
	var fade := clampf(u.modulate.a, 0.0, 1.0)
	if fade <= 0.01:
		return
	var sp_c := head + Vector2(24.0, -15.0)
	# SP 원은 값이 0이 아니거나 막 오를 때만 그린다(머리 위 잡음 줄이기).
	if head.x >= 0.0 and (int(u.sp) != 0 or float(u.sp_pulse) > 0.0):
		var sp_col: Color = LimbusTheme.SP_BLUE if int(u.sp) >= 0 else LimbusTheme.CRIMSON
		_canvas.draw_circle(sp_c, 6.0, Color(sp_col.r, sp_col.g, sp_col.b, fade))
		_text_c(sp_c + Vector2(0.0, 3.5), str(int(u.sp)), 9, Color(LimbusTheme.BONE.r, LimbusTheme.BONE.g, LimbusTheme.BONE.b, fade))
	if alive:
		var bar_x := feet.x - BAR_W * 0.5
		var bar_y := feet.y + 4.0
		var hp_ratio := clampf(float(u.hp) / maxf(float(u.max_hp), 0.001), 0.0, 1.0)
		_canvas.draw_rect(Rect2(bar_x, bar_y, BAR_W, 4.0), Color(LimbusTheme.PANEL_LIGHT, fade))
		_canvas.draw_rect(Rect2(bar_x, bar_y, BAR_W * hp_ratio, 4.0), Color(LimbusTheme.HP_GREEN, fade))
		if float(u.shield) > 0.0 and float(u.max_hp) > 0.0:
			var x0 := bar_x + BAR_W * hp_ratio
			var w := minf(BAR_W * float(u.shield) / float(u.max_hp), bar_x + BAR_W - x0)
			if w > 0.0:
				_canvas.draw_rect(Rect2(x0, bar_y, w, 4.0), Color(1, 1, 1, 0.75 * fade))
		_canvas.draw_rect(Rect2(bar_x, bar_y + 6.0, BAR_W, 3.0), Color(LimbusTheme.PANEL_LIGHT, fade))
		var mana_ratio := clampf(float(u.mana) / maxf(float(u.max_mana), 0.001), 0.0, 1.0)
		_canvas.draw_rect(Rect2(bar_x, bar_y + 6.0, BAR_W * mana_ratio, 3.0), Color(LimbusTheme.MANA, fade))
		_draw_chips(u, Vector2(feet.x - 60.0, bar_y + 11.0), fade)
		if float(u.tremor_gauge) >= 0.7:
			_canvas.draw_rect(Rect2(bar_x, bar_y + 24.0, BAR_W * clampf(float(u.tremor_gauge), 0.0, 1.0), 2.0), LimbusTheme.GOLD)
	if u.state == &"clash":
		_canvas.draw_arc(feet + Vector2(0.0, -4.0), 34.0, 0.0, TAU, 32, LimbusTheme.GOLD, 2.0)
	elif u.state == &"stagger" and head.x >= 0.0:
		_text_c(head + Vector2(0.0, -20.0), "STAGGER", 9, LimbusTheme.GOLD)


func _draw_chips(u: Unit, origin: Vector2, fade: float) -> void:
	if u.status == null:
		return
	var kws: Array = []
	for k in CHIP_KWS:
		if u.status.has(k):
			kws.append(k)
	var n := kws.size()
	if n == 0:
		return
	var show := n if n <= CHIP_MAX else CHIP_MAX - 1
	for i in show:
		var kw: int = kws[i]
		var info: Array = KeywordRules.CHIP.get(kw, ["?", LimbusTheme.BONE])
		var col: Color = info[1]
		var pos := origin + Vector2(float(i) * CHIP_W, 0.0)
		_canvas.draw_rect(Rect2(pos, Vector2(CHIP_W - 1.0, CHIP_H)), Color(0, 0, 0, 0.7 * fade))
		var txt := "%s %d" % [String(info[0]), u.status.get_potency(kw)]
		if kw != Enums.Keyword.CHARGE:
			txt = "%s %d·%d" % [String(info[0]), u.status.get_potency(kw), u.status.get_count(kw)]
		_canvas.draw_string(font, pos + Vector2(2.0, 9.0), txt, HORIZONTAL_ALIGNMENT_LEFT, -1, 8, Color(col.r, col.g, col.b, fade))
	if n > CHIP_MAX:
		var pos2 := origin + Vector2(float(show) * CHIP_W, 0.0)
		_canvas.draw_rect(Rect2(pos2, Vector2(CHIP_W - 1.0, CHIP_H)), Color(0, 0, 0, 0.7 * fade))
		_canvas.draw_string(font, pos2 + Vector2(2.0, 9.0), "+%d" % (n - show), HORIZONTAL_ALIGNMENT_LEFT, -1, 8, Color(LimbusTheme.BONE.r, LimbusTheme.BONE.g, LimbusTheme.BONE.b, fade))


func _display_name(uid: String) -> String:
	var d: UnitData = DataRegistry.get_unit(uid)
	if d == null:
		return uid
	return d.display_name


## 머리 위 짧은 이름: 공통 접미 "그레고르"를 떼고 9글자 안으로 줄인다(겹침 방지).
func _short_name(uid: String) -> String:
	var n := _display_name(uid).replace("그레고르", "").strip_edges()
	if n == "":
		n = _display_name(uid)
	if n.length() > 9:
		n = n.substr(0, 8) + "…"
	return n


# ---------- 스파크 · 팝업 ----------

## BattleBoard 의 합 스파크(Unit._sparks)를 3D 몸 위치 기준 화면 선으로 다시 그린다. 2D _draw_fx 와 같은 길이·수명 규칙.
func _draw_sparks(v: UnitView3D, u: Unit) -> void:
	if u._sparks.is_empty():
		return
	for s in u._sparks:
		var k := clampf(float(s.age) / float(s.life), 0.0, 1.0)
		var world := v.px_local_to_world(s.p as Vector2)
		var sc := camera.screen_of(world)
		if sc.x < 0.0:
			continue
		var big: bool = bool(s.big)
		var win: bool = bool(s.get("win", false))
		var flash_k := clampf(1.0 - k * 2.5, 0.0, 1.0)
		if win:
			flash_k = clampf(1.0 - k * 1.6, 0.0, 1.0)
		if flash_k > 0.0:
			var fr := lerpf(14.0, 6.0, k) if big else lerpf(8.0, 4.0, k)
			var fa := 0.9
			if win:
				fr = lerpf(28.0, 10.0, k)
				fa = 1.0
			_canvas.draw_circle(sc, fr, Color(1.0, 0.97, 0.8, fa * flash_k))
		var l0 := 10.0 if big else 6.0
		var l1 := 40.0 if big else 22.0
		var w := (3.0 if big else 2.0) * (1.0 - k) + 0.6
		if win:
			l0 = 14.0
			l1 = 58.0
			w = 4.0 * (1.0 - k) + 0.8
		var angs: Array = s.angs
		for i in angs.size():
			var dir := Vector2(cos(float(angs[i])), sin(float(angs[i])))
			var base_col: Color = LimbusTheme.GOLD if (i % 2 == 0) else Color(1.0, 1.0, 1.0)
			var col := Color(base_col.r, base_col.g, base_col.b, 1.0 - k)
			var len := lerpf(l0, l1, k)
			_canvas.draw_line(sc + dir * len * 0.3, sc + dir * len, col, w)


func _draw_sim_popups(sim: BattleBoard) -> void:
	var pops: Array = sim.get("_popups") if sim.get("_popups") != null else []
	for p in pops:
		var f := clampf(float(p["age"]) / float(p["end"]), 0.0, 1.0)
		var a := 1.0 if f < 0.6 else clampf(1.0 - (f - 0.6) / 0.4, 0.0, 1.0)
		if a <= 0.0:
			continue
		var uw: Variant = p["unit"]
		var world: Vector3
		if uw != null and is_instance_valid(uw) and _by_unit.has((uw as Unit).get_instance_id()):
			var v: UnitView3D = _by_unit[(uw as Unit).get_instance_id()]
			var local: Vector2 = Vector2(p["pos"]) - (uw as Unit).position
			world = v.px_local_to_world(local + Vector2(0.0, SKIN_FEET))
		else:
			world = BoardLayout.sim_px_to_world(Vector2(p["pos"]))
		var sc := camera.screen_of(world)
		if sc.x < 0.0:
			continue
		var text: String = p["text"]
		var size := 18 if bool(p["big"]) else 15
		var c: Color = (p["color"] as Color).lerp(Color.WHITE, float(p["pulse"]) * 0.5)
		var w := font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, size).x
		var pos := sc + Vector2(float(p["jx"]), float(p["lift"]) - POP_RISE * f)
		var at := Vector2(pos.x - w * 0.5, pos.y)
		_canvas.draw_string(font, at + Vector2(1.5, 2.0), text, HORIZONTAL_ALIGNMENT_LEFT, -1, size, Color(0, 0, 0, 0.55 * a))
		_canvas.draw_string_outline(font, at, text, HORIZONTAL_ALIGNMENT_LEFT, -1, size, 4, Color(0, 0, 0, 0.9 * a))
		_canvas.draw_string(font, at, text, HORIZONTAL_ALIGNMENT_LEFT, -1, size, Color(c.r, c.g, c.b, a))


func _draw_world_pop(p: Dictionary) -> void:
	var sc := camera.screen_of(p["world"])
	if sc.x < 0.0:
		return
	var f := clampf(float(p["age"]) / WORLD_POP_LIFE, 0.0, 1.0)
	var a := 1.0 if f < 0.6 else clampf(1.0 - (f - 0.6) / 0.4, 0.0, 1.0)
	var text: String = p["text"]
	var w := font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, 16).x
	var at := Vector2(sc.x - w * 0.5, sc.y - POP_RISE * 2.0 * f)
	_canvas.draw_string_outline(font, at, text, HORIZONTAL_ALIGNMENT_LEFT, -1, 16, 4, Color(0, 0, 0, 0.9 * a))
	var c: Color = p["color"]
	_canvas.draw_string(font, at, text, HORIZONTAL_ALIGNMENT_LEFT, -1, 16, Color(c.r, c.g, c.b, a))


func _text_c(at: Vector2, text: String, size: int, col: Color, backing := false) -> void:
	if text == "":
		return
	var w := font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, size).x
	if backing:
		# 이름표 뒤 반투명 바탕: 겹치는 유닛 이름도 읽히게 한다.
		_canvas.draw_rect(Rect2(at.x - w * 0.5 - 3.0, at.y - float(size) - 2.0, w + 6.0, float(size) + 6.0), Color(0, 0, 0, 0.5))
	_canvas.draw_string_outline(font, Vector2(at.x - w * 0.5, at.y), text, HORIZONTAL_ALIGNMENT_LEFT, -1, size, 3, Color(0, 0, 0, 0.85))
	_canvas.draw_string(font, Vector2(at.x - w * 0.5, at.y), text, HORIZONTAL_ALIGNMENT_LEFT, -1, size, col)
