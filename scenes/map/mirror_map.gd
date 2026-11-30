class_name MirrorMap
extends Control
## 던전 맵 화면 (8열 x 3줄). 이동 가능한 노드 클릭 시 EventBus.node_chosen(c, r)를 방출한다.
## 좌상단 HUD(단테 HP/엔케팔린/연승/층), 좌측 하단 거울 굴절 패널(노드 치환, 경로 연결; 거울 조각 소모).

enum Mode { NORMAL, REPLACE, LINK }

const COLS: int = 8
const ROWS: int = 3
const NODE_R: float = 22.0
const BOSS_R: float = 34.0
const PANEL_W: float = 260.0
const EDGE_DIM: Color = Color(0.26, 0.25, 0.23)

var _mode: int = Mode.NORMAL
var _hover: Vector2i = Vector2i(-1, -1)
var _pending: Vector2i = Vector2i(-1, -1)
var _time: float = 0.0
var _hud: HBoxContainer
var _title: VBoxContainer
var _panel: VBoxContainer
var _shard_label: Label
var _mode_label: Label
var _msg_label: Label
var _btn_replace: Button
var _btn_link: Button
var _btn_cancel: Button
var _picker: HBoxContainer
var _tooltip: Label


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_STOP
	if GameState.map_data.is_empty():
		GameState.map_data = MapGenerator.generate(randi())
	_build_ui()
	resized.connect(_relayout)
	EventBus.gold_changed.connect(_on_stat_signal)
	EventBus.hp_changed.connect(_on_stat_signal)
	_refresh()


func _on_stat_signal(_value: int) -> void:
	_refresh()


# ---------- UI 구성 ----------

func _build_ui() -> void:
	_hud = HBoxContainer.new()
	_hud.add_theme_constant_override("separation", 12)
	add_child(_hud)

	_title = LimbusWidgets.make_title("MIRROR DUNGEON", "거울 던전")
	add_child(_title)

	_panel = VBoxContainer.new()
	_panel.custom_minimum_size = Vector2(PANEL_W, 0)
	_panel.add_theme_constant_override("separation", 6)
	add_child(_panel)

	_panel.add_child(LimbusWidgets.make_title("MIRROR REFRACTION", "거울 굴절"))

	_shard_label = LimbusTheme.make_label("", 16, LimbusTheme.GOLD)
	_panel.add_child(_shard_label)

	_btn_replace = LimbusTheme.make_button("노드 치환  (조각 1)")
	_btn_replace.pressed.connect(_on_replace_pressed)
	_panel.add_child(_btn_replace)

	_btn_link = LimbusTheme.make_button("경로 연결  (조각 1)")
	_btn_link.pressed.connect(_on_link_pressed)
	_panel.add_child(_btn_link)

	_picker = HBoxContainer.new()
	_picker.add_theme_constant_override("separation", 4)
	_panel.add_child(_picker)
	var picks: Array = [
		[Enums.NodeType.BATTLE, "전투"],
		[Enums.NodeType.ELITE, "위험 조우"],
		[Enums.NodeType.EVENT, "사건"],
	]
	for pair in picks:
		var b: Button = LimbusTheme.make_button(pair[1])
		b.pressed.connect(_on_pick_type.bind(int(pair[0])))
		_picker.add_child(b)
	_picker.visible = false

	_mode_label = LimbusTheme.make_label("", 13, LimbusTheme.DIM)
	_mode_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_panel.add_child(_mode_label)

	_btn_cancel = LimbusTheme.make_button("취소", LimbusTheme.CRIMSON)
	_btn_cancel.pressed.connect(_exit_mode)
	_panel.add_child(_btn_cancel)

	_msg_label = LimbusTheme.make_label("", 13, LimbusTheme.BONE)
	_msg_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_panel.add_child(_msg_label)

	_tooltip = LimbusTheme.make_label("", 14, LimbusTheme.BONE)
	_tooltip.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_tooltip.visible = false
	_tooltip.z_index = 10
	add_child(_tooltip)


func _refresh() -> void:
	_refresh_hud()
	_shard_label.text = "거울 조각  %d" % GameState.mirror_shards
	var can_link: bool = GameState.node_col >= 0 and GameState.node_col + 1 < COLS
	_btn_link.disabled = not can_link
	_btn_cancel.visible = _mode != Mode.NORMAL
	_picker.visible = _mode == Mode.REPLACE and _pending.x >= 0
	if _mode == Mode.REPLACE:
		if _pending.x >= 0:
			_mode_label.text = "치환할 노드 유형을 고르세요."
		else:
			_mode_label.text = "치환할 노드를 고르세요 (1~2열, 앞쪽 노드)."
	elif _mode == Mode.LINK:
		_mode_label.text = "현재 노드에서 이어질 다음 열 노드를 고르세요."
	elif not can_link:
		_mode_label.text = "지도에 진입하면 경로를 연결할 수 있다."
	else:
		_mode_label.text = ""
	_relayout()
	queue_redraw()


func _refresh_hud() -> void:
	for child in _hud.get_children():
		_hud.remove_child(child)
		child.queue_free()
	_hud.add_child(LimbusWidgets.make_stat_chip("HP", "%d / %d" % [GameState.dante_hp, GameState.dante_max_hp], LimbusTheme.HP_GREEN))
	_hud.add_child(LimbusWidgets.make_stat_chip("⟡", str(GameState.gold), LimbusTheme.ENCEPHALIN))
	_hud.add_child(LimbusWidgets.make_stat_chip("연승", str(GameState.win_streak), LimbusTheme.GOLD))
	_hud.add_child(LimbusWidgets.make_stat_chip("층", str(GameState.floor_index), LimbusTheme.BONE))


func _relayout() -> void:
	if _panel == null:
		return
	_hud.position = Vector2(16.0, 12.0)
	_title.position = Vector2(size.x - 300.0, 12.0)
	var ph: float = _panel.get_combined_minimum_size().y
	_panel.position = Vector2(16.0, size.y - ph - 16.0)


func _process(delta: float) -> void:
	_time += delta
	queue_redraw()


# ---------- 데이터 접근 ----------

func _node(c: int, r: int) -> Dictionary:
	var nodes: Array = GameState.map_data["nodes"]
	return nodes[c][r]


func _targets_from(c: int, r: int) -> Array:
	var edges: Dictionary = GameState.map_data["edges"]
	return edges.get("%d,%d" % [c, r], [])


func _is_visited(c: int, r: int) -> bool:
	var n: Dictionary = _node(c, r)
	return bool(n["visited"])


func _is_current(c: int, r: int) -> bool:
	return GameState.node_col == c and GameState.node_row == r


func _is_reachable(c: int, r: int) -> bool:
	if c < 0 or c >= COLS or r < 0 or r >= ROWS:
		return false
	if _is_visited(c, r):
		return false
	if GameState.node_col < 0:
		return c == 0
	if c != GameState.node_col + 1:
		return false
	var targets: Array = _targets_from(GameState.node_col, GameState.node_row)
	return targets.has(Vector2i(c, r))


func _can_replace(c: int, r: int) -> bool:
	return c >= 0 and c <= 1 and c > GameState.node_col and not _is_visited(c, r) and not _is_current(c, r)


func _can_link(c: int, r: int) -> bool:
	if GameState.node_col < 0 or c >= COLS:
		return false
	if c != GameState.node_col + 1:
		return false
	if absi(r - GameState.node_row) != 1:
		return false
	var targets: Array = _targets_from(GameState.node_col, GameState.node_row)
	return not targets.has(Vector2i(c, r))


# ---------- 그리기 ----------

func _node_pos(c: int, r: int) -> Vector2:
	var left: float = size.x * 0.24
	var right: float = size.x * 0.94
	var step: float = (right - left) / float(COLS - 1)
	var x: float = left + step * float(c)
	var y: float = size.y * 0.36 + float(r - 1) * size.y * 0.18
	return Vector2(x, y)


func _draw() -> void:
	draw_rect(Rect2(Vector2.ZERO, size), LimbusTheme.BG)
	if _panel != null:
		var pr := Rect2(_panel.position - Vector2(10, 10), _panel.size + Vector2(20, 20))
		LimbusTheme.draw_slanted_rect(self, pr, LimbusTheme.PANEL, LimbusTheme.GOLD, 12.0)
	if GameState.map_data.is_empty():
		return
	_draw_edges()
	for c in range(COLS):
		for r in range(ROWS):
			_draw_node(c, r)


func _draw_edges() -> void:
	var edges: Dictionary = GameState.map_data["edges"]
	for key in edges.keys():
		var k: String = key
		var parts: PackedStringArray = k.split(",")
		var c: int = int(parts[0])
		var r: int = int(parts[1])
		var from_pos: Vector2 = _node_pos(c, r)
		var targets: Array = edges[k]
		for t in targets:
			var tv: Vector2i = t
			var to_pos: Vector2 = _node_pos(tv.x, tv.y)
			var col: Color = EDGE_DIM
			var w: float = 1.0
			if _is_current(c, r) and _is_reachable(tv.x, tv.y):
				col = LimbusTheme.GOLD
				w = 2.0
			elif _is_visited(c, r) and (_is_visited(tv.x, tv.y) or _is_current(tv.x, tv.y)):
				col = LimbusTheme.GOLD
				w = 2.0
			draw_line(from_pos, to_pos, col, w, true)


func _draw_node(c: int, r: int) -> void:
	var n: Dictionary = _node(c, r)
	var t: int = n["type"]
	var p: Vector2 = _node_pos(c, r)
	var visited: bool = n["visited"]
	var cur: bool = _is_current(c, r)
	var reach: bool = _is_reachable(c, r)
	var rad: float = BOSS_R if t == Enums.NodeType.BOSS else NODE_R
	var base: Color = _type_color(t)
	var alpha: float = 1.0
	if visited and not cur:
		alpha = 0.4
	elif not reach and not cur:
		alpha = 0.55
	var hot: bool = _hover == Vector2i(c, r)

	var pts: PackedVector2Array = _diamond(p, rad)
	draw_colored_polygon(pts, Color(0.07, 0.07, 0.07, 1.0))
	var line_col := Color(base.r, base.g, base.b, alpha)
	draw_polyline(_closed(pts), line_col, 3.0 if hot else 1.6, true)
	if t == Enums.NodeType.ELITE:
		draw_polyline(_closed(_diamond(p, rad - 6.0)), line_col, 1.2, true)

	var icon: String = _icon(t)
	if icon != "":
		var fs: int = 26 if t == Enums.NodeType.BOSS else 18
		draw_string(ThemeDB.fallback_font, p + Vector2(-rad, fs * 0.35), icon, HORIZONTAL_ALIGNMENT_CENTER, rad * 2.0, fs, line_col)

	if reach:
		var pulse: float = 0.5 + 0.5 * sin(_time * 4.0)
		var ring := Color(LimbusTheme.GOLD.r, LimbusTheme.GOLD.g, LimbusTheme.GOLD.b, 0.35 + 0.6 * pulse)
		draw_arc(p, rad + 6.0 + 3.0 * pulse, 0.0, TAU, 40, ring, 2.0, true)
	if cur:
		draw_arc(p, rad + 3.0, 0.0, TAU, 40, LimbusTheme.GOLD, 1.5, true)


func _diamond(p: Vector2, r: float) -> PackedVector2Array:
	return PackedVector2Array([p + Vector2(0, -r), p + Vector2(r, 0), p + Vector2(0, r), p + Vector2(-r, 0)])


func _closed(pts: PackedVector2Array) -> PackedVector2Array:
	var out: PackedVector2Array = pts.duplicate()
	out.append(pts[0])
	return out


func _type_color(t: int) -> Color:
	if t == Enums.NodeType.EVENT or t == Enums.NodeType.ELITE:
		return LimbusTheme.GOLD
	if t == Enums.NodeType.REST:
		return LimbusTheme.BONE
	return LimbusTheme.CRIMSON


func _icon(t: int) -> String:
	if t == Enums.NodeType.BATTLE or t == Enums.NodeType.BOSS:
		return "☠"
	if t == Enums.NodeType.EVENT:
		return "?"
	if t == Enums.NodeType.REST:
		return "+"
	return ""


func _type_name(t: int) -> String:
	if t == Enums.NodeType.BATTLE:
		return "전투"
	if t == Enums.NodeType.ELITE:
		return "위험 조우"
	if t == Enums.NodeType.EVENT:
		return "사건"
	if t == Enums.NodeType.REST:
		return "정비소"
	return "보스"


# ---------- 입력 ----------

func _node_at(pt: Vector2) -> Vector2i:
	for c in range(COLS):
		for r in range(ROWS):
			var n: Dictionary = _node(c, r)
			var t: int = n["type"]
			var rad: float = BOSS_R if t == Enums.NodeType.BOSS else NODE_R
			if pt.distance_to(_node_pos(c, r)) <= rad + 4.0:
				return Vector2i(c, r)
	return Vector2i(-1, -1)


func _gui_input(event: InputEvent) -> void:
	if event is InputEventMouseMotion:
		var mm := event as InputEventMouseMotion
		var h: Vector2i = _node_at(mm.position)
		if h != _hover:
			_hover = h
			queue_redraw()
		_update_tooltip(h, mm.position)
	elif event is InputEventMouseButton:
		var mb := event as InputEventMouseButton
		if mb.pressed and mb.button_index == MOUSE_BUTTON_LEFT:
			var hit: Vector2i = _node_at(mb.position)
			if hit.x >= 0:
				accept_event()
				_on_node_clicked(hit.x, hit.y)


func _update_tooltip(hit: Vector2i, pos: Vector2) -> void:
	if hit.x < 0:
		_tooltip.visible = false
		return
	var n: Dictionary = _node(hit.x, hit.y)
	var t: int = n["type"]
	var txt: String = _type_name(t)
	if _is_reachable(hit.x, hit.y):
		txt += "  (이동 가능)"
	elif _is_visited(hit.x, hit.y):
		txt += "  (지나감)"
	_tooltip.text = txt
	_tooltip.position = pos + Vector2(18, -34)
	_tooltip.visible = true


func _on_node_clicked(c: int, r: int) -> void:
	if _mode == Mode.REPLACE:
		if _can_replace(c, r):
			_pending = Vector2i(c, r)
			_msg_label.text = ""
			_refresh()
		else:
			_msg_label.text = "치환할 수 없는 노드다."
	elif _mode == Mode.LINK:
		if _can_link(c, r):
			_link_to(c, r)
		else:
			_msg_label.text = "연결할 수 없는 노드다."
	elif _is_reachable(c, r):
		EventBus.node_chosen.emit(c, r)


# ---------- 거울 굴절 동작 ----------

func _exit_mode() -> void:
	_mode = Mode.NORMAL
	_pending = Vector2i(-1, -1)
	_refresh()


func _on_replace_pressed() -> void:
	if GameState.mirror_shards < 1:
		_msg_label.text = "거울 조각이 부족하다."
		return
	_mode = Mode.REPLACE
	_pending = Vector2i(-1, -1)
	_msg_label.text = ""
	_refresh()


func _on_pick_type(t: int) -> void:
	if _mode != Mode.REPLACE or _pending.x < 0:
		return
	var n: Dictionary = _node(_pending.x, _pending.y)
	n["type"] = t
	if t == Enums.NodeType.EVENT:
		n["event_id"] = MapGenerator.EVENT_IDS[randi() % MapGenerator.EVENT_IDS.size()]
	else:
		n["event_id"] = ""
	GameState.mirror_shards -= 1
	_msg_label.text = "%d열 노드를 %s(으)로 치환했다." % [_pending.x + 1, _type_name(t)]
	_mode = Mode.NORMAL
	_pending = Vector2i(-1, -1)
	_refresh()


func _on_link_pressed() -> void:
	if GameState.node_col < 0 or GameState.node_col + 1 >= COLS:
		_msg_label.text = "지도에 진입한 뒤 사용할 수 있다."
		return
	if GameState.mirror_shards < 1:
		_msg_label.text = "거울 조각이 부족하다."
		return
	_mode = Mode.LINK
	_msg_label.text = ""
	_refresh()


func _link_to(c: int, r: int) -> void:
	var key: String = "%d,%d" % [GameState.node_col, GameState.node_row]
	var edges: Dictionary = GameState.map_data["edges"]
	var arr: Array = edges.get(key, [])
	arr.append(Vector2i(c, r))
	edges[key] = arr
	GameState.mirror_shards -= 1
	_msg_label.text = "임시 통로를 개통했다 (%d열 %d줄)." % [c + 1, r + 1]
	_mode = Mode.NORMAL
	_refresh()
