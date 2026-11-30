class_name PrepScreen
extends Control
## 전투 전 준비 화면: 4x4 아군 배치, 9칸 벤치, 상점, 시너지, 적 미리보기.
## 드래그 앤 드롭은 Godot 내장 DnD(_get_drag_data / _can_drop_data / _drop_data)를 사용한다.

const BOARD_COLS: int = 4
const BOARD_ROWS: int = 4
const BENCH_SIZE: int = 9
const BOARD_SLOT_SIZE: Vector2 = Vector2(76, 76)
const BENCH_SLOT_SIZE: Vector2 = Vector2(80, 80)
const REROLL_COST_TEXT: int = 2
const XP_BUY_COST: int = 4
const MAX_BUS_LEVEL: int = 9
## 버스 레벨별 누적 XP 임계값 (인덱스 = 현재 레벨). 표시용.
const XP_THRESHOLDS: Array = [0, 0, 2, 6, 10, 20, 36, 56, 80]

var _node_type: int = Enums.NodeType.BATTLE
var _enemy_setup: Array = []
var _opened: bool = false
var _built: bool = false

var _hud_box: HBoxContainer = null
var _synergy: SynergyHUD = null
var _shop: ShopPanel = null
var _sell_zone: SellZone = null
var _enemy_box: VBoxContainer = null
var _reroll_btn: Button = null
var _xp_btn: Button = null
var _start_btn: Button = null
var _msg: Label = null
var _board_slots: Array[SlotView] = []
var _bench_slots: Array[SlotView] = []
var _enemy_side: Control = null
var _gift_panel: GiftPanel = null
var _gift_btn: Button = null


## 준비 화면 열기. node_type = Enums.NodeType, enemy_setup = EnemyBuilder.build() 결과.
func open(node_type: int, enemy_setup: Array) -> void:
	_node_type = node_type
	_enemy_setup = enemy_setup.duplicate(true)
	_opened = true
	if _built:
		_start_round()


func _ready() -> void:
	_build_ui()
	_built = true
	EventBus.gold_changed.connect(_on_value_changed)
	EventBus.hp_changed.connect(_on_value_changed)
	EventBus.bench_changed.connect(_refresh_all)
	EventBus.board_changed.connect(_refresh_all)
	EventBus.shop_changed.connect(_refresh_all)
	EventBus.synergy_changed.connect(_refresh_all)
	EventBus.gifts_changed.connect(_refresh_all)
	EventBus.gifts_changed.connect(_gift_panel.refresh)
	if _opened:
		_start_round()


func _start_round() -> void:
	ShopLogic.roll_shop(GameState.bus_level)
	_refresh_enemy_preview()
	_refresh_all()


func _on_value_changed(_v: int) -> void:
	_refresh_all()


# ---------------------------------------------------------------- UI 구성

func _build_ui() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)

	var bg := ColorRect.new()
	bg.color = LimbusTheme.BG
	bg.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	bg.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(bg)

	var margin := MarginContainer.new()
	margin.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	margin.add_theme_constant_override("margin_left", 14)
	margin.add_theme_constant_override("margin_right", 14)
	margin.add_theme_constant_override("margin_top", 10)
	margin.add_theme_constant_override("margin_bottom", 10)
	add_child(margin)

	var root := VBoxContainer.new()
	root.add_theme_constant_override("separation", 6)
	margin.add_child(root)

	root.add_child(_build_hud())

	var mid := HBoxContainer.new()
	mid.size_flags_vertical = Control.SIZE_EXPAND_FILL
	mid.add_theme_constant_override("separation", 14)
	root.add_child(mid)
	mid.add_child(_build_left())
	mid.add_child(_build_center())
	mid.add_child(_build_right())

	root.add_child(_build_shop_row())
	root.add_child(_build_bench_row())


func _build_hud() -> Control:
	var panel := PanelContainer.new()
	panel.add_theme_stylebox_override("panel", LimbusTheme.panel_style(LimbusTheme.GOLD, LimbusTheme.PANEL))
	var h := HBoxContainer.new()
	h.add_theme_constant_override("separation", 18)
	panel.add_child(h)
	h.add_child(LimbusWidgets.make_title("PREPARATION", "전투 준비"))
	_hud_box = HBoxContainer.new()
	_hud_box.add_theme_constant_override("separation", 18)
	_hud_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	h.add_child(_hud_box)
	return panel


## 시너지 목록은 길어질 수 있으므로 스크롤 영역에 넣어 준비 화면 세로 높이를 넘기지 않게 한다.
func _build_left() -> Control:
	_synergy = SynergyHUD.new()
	_synergy.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var scroll := ScrollContainer.new()
	scroll.custom_minimum_size = Vector2(250, 0)
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.add_child(_synergy)
	return scroll


func _build_center() -> Control:
	var box := VBoxContainer.new()
	box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	box.add_theme_constant_override("separation", 4)
	box.add_child(LimbusWidgets.make_title("ARRANGEMENT", "아군 배치 4×4"))

	var grid := GridContainer.new()
	grid.columns = BOARD_COLS
	grid.add_theme_constant_override("h_separation", 6)
	grid.add_theme_constant_override("v_separation", 6)
	grid.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	box.add_child(grid)
	# 인덱스 = row * 4 + col (GridContainer는 행 우선 배치)
	for i in range(BOARD_COLS * BOARD_ROWS):
		var s := SlotView.new()
		s.setup_slot(self, "board", i, BOARD_SLOT_SIZE)
		grid.add_child(s)
		_board_slots.append(s)

	_msg = LimbusTheme.make_label("", 15, LimbusTheme.GOLD)
	_msg.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_msg.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	box.add_child(_msg)
	return box


func _build_right() -> Control:
	var box := VBoxContainer.new()
	box.custom_minimum_size = Vector2(300, 0)
	box.add_theme_constant_override("separation", 8)

	# 적 미리보기와 기프트 보관함은 같은 자리에서 번갈아 보인다 ('E.G.O 기프트' 버튼).
	_enemy_side = VBoxContainer.new()
	_enemy_side.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_enemy_side.add_theme_constant_override("separation", 8)
	_enemy_side.add_child(LimbusWidgets.make_title("ENEMY PREVIEW", "적 미리보기"))
	var panel := PanelContainer.new()
	panel.size_flags_vertical = Control.SIZE_EXPAND_FILL
	panel.add_theme_stylebox_override("panel", LimbusTheme.panel_style(LimbusTheme.CRIMSON, LimbusTheme.PANEL))
	_enemy_box = VBoxContainer.new()
	_enemy_box.add_theme_constant_override("separation", 4)
	panel.add_child(_enemy_box)
	_enemy_side.add_child(panel)
	box.add_child(_enemy_side)

	_gift_panel = GiftPanel.new()
	_gift_panel.screen = self
	_gift_panel.visible = false
	box.add_child(_gift_panel)

	var btns := VBoxContainer.new()
	btns.add_theme_constant_override("separation", 6)
	_gift_btn = LimbusTheme.make_button("E.G.O 기프트 (0)", LimbusTheme.GOLD)
	_gift_btn.pressed.connect(_on_gift_toggle)
	btns.add_child(_gift_btn)
	_reroll_btn = LimbusTheme.make_button("리롤 (%d)" % REROLL_COST_TEXT, LimbusTheme.GOLD)
	_reroll_btn.pressed.connect(_on_reroll_pressed)
	btns.add_child(_reroll_btn)
	_xp_btn = LimbusTheme.make_button("경험치 구매 (%d)" % XP_BUY_COST, LimbusTheme.GOLD)
	_xp_btn.pressed.connect(_on_xp_pressed)
	btns.add_child(_xp_btn)
	_start_btn = LimbusTheme.make_button("전투 개시", LimbusTheme.CRIMSON)
	_start_btn.pressed.connect(_on_start_pressed)
	btns.add_child(_start_btn)
	box.add_child(btns)
	return box


func _build_shop_row() -> Control:
	var col := VBoxContainer.new()
	col.add_theme_constant_override("separation", 4)
	col.size_flags_horizontal = Control.SIZE_EXPAND_FILL

	_sell_zone = SellZone.new()
	_sell_zone.screen = self
	_sell_zone.custom_minimum_size = Vector2(0, 30)
	_sell_zone.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	col.add_child(_sell_zone)

	_shop = ShopPanel.new()
	_shop.purchased.connect(_on_purchased)
	_shop.purchase_failed.connect(_flash)
	col.add_child(_shop)
	return col


func _build_bench_row() -> Control:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 12)
	row.add_child(LimbusTheme.make_label("벤치\nBENCH", 13, LimbusTheme.DIM))

	var grid := GridContainer.new()
	grid.columns = BENCH_SIZE
	grid.add_theme_constant_override("h_separation", 8)
	grid.add_theme_constant_override("v_separation", 0)
	row.add_child(grid)
	for i in range(BENCH_SIZE):
		var s := SlotView.new()
		s.setup_slot(self, "bench", i, BENCH_SLOT_SIZE)
		grid.add_child(s)
		_bench_slots.append(s)
	return row


# ---------------------------------------------------------------- 갱신

func _refresh_all() -> void:
	if not _built:
		return
	_refresh_hud()
	_refresh_slots()
	_refresh_buttons()


func _refresh_hud() -> void:
	if _hud_box == null:
		return
	for c in _hud_box.get_children():
		_hud_box.remove_child(c)
		c.queue_free()
	_hud_box.add_child(LimbusWidgets.make_stat_chip("♥ 단테 HP", "%d / %d" % [GameState.dante_hp, GameState.dante_max_hp], LimbusTheme.HP_GREEN))
	_hud_box.add_child(LimbusWidgets.make_stat_chip("⟡ 엔케팔린", str(GameState.gold), LimbusTheme.ENCEPHALIN))
	_hud_box.add_child(LimbusWidgets.make_stat_chip("연승", str(GameState.win_streak), LimbusTheme.GOLD))
	_hud_box.add_child(LimbusWidgets.make_stat_chip("층 · 노드", "%d층 · %s" % [GameState.floor_index, _node_name(_node_type)], LimbusTheme.BONE))
	_hud_box.add_child(LimbusWidgets.make_stat_chip("버스 Lv", "%d / %d" % [GameState.bus_level, MAX_BUS_LEVEL], LimbusTheme.MANA))
	_hud_box.add_child(_build_xp_block())


func _build_xp_block() -> Control:
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 2)
	box.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	var lvl: int = GameState.bus_level
	var need: int = 0
	if lvl < MAX_BUS_LEVEL and lvl < XP_THRESHOLDS.size():
		need = int(XP_THRESHOLDS[lvl])
	var txt: String = "XP %d / %d" % [GameState.bus_xp, need] if need > 0 else "XP MAX"
	box.add_child(LimbusTheme.make_label(txt, 12, LimbusTheme.DIM))
	var bar: ProgressBar = LimbusWidgets.make_bar(LimbusTheme.MANA, Vector2(150, 10))
	bar.show_percentage = false
	bar.max_value = maxf(float(need), 1.0)
	bar.value = float(GameState.bus_xp) if need > 0 else bar.max_value
	box.add_child(bar)
	return box


func _refresh_slots() -> void:
	for i in range(_board_slots.size()):
		var d: Dictionary = _state_unit(GameState.board, i)
		var g: Array = d.get("gifts", [])
		_board_slots[i].set_unit(String(d.get("unit_id", "")), int(d.get("star", 1)), g)
	for i in range(_bench_slots.size()):
		var d: Dictionary = _state_unit(GameState.bench, i)
		var g: Array = d.get("gifts", [])
		_bench_slots[i].set_unit(String(d.get("unit_id", "")), int(d.get("star", 1)), g)


func _on_gift_toggle() -> void:
	var show_gifts := not _gift_panel.visible
	_gift_panel.visible = show_gifts
	_enemy_side.visible = not show_gifts
	_refresh_all()


func _state_unit(arr: Array, i: int) -> Dictionary:
	if i < 0 or i >= arr.size():
		return {}
	var v: Variant = arr[i]
	if v == null:
		return {}
	return v as Dictionary


func _refresh_buttons() -> void:
	if _gift_btn != null:
		var n: int = GameState.owned_gifts.size()
		_gift_btn.text = "← 적 미리보기" if _gift_panel.visible else ("E.G.O 기프트 (%d)" % n)
	if _reroll_btn == null:
		return
	var free_n: int = GameState.free_rerolls
	var rc: int = GameState.reroll_cost()
	if free_n > 0:
		_reroll_btn.text = "리롤 (무료 %d)" % free_n
	else:
		_reroll_btn.text = "리롤 (%d)" % rc
	_reroll_btn.disabled = free_n <= 0 and GameState.gold < rc
	_xp_btn.disabled = GameState.bus_level >= MAX_BUS_LEVEL or GameState.gold < XP_BUY_COST


func _refresh_enemy_preview() -> void:
	if _enemy_box == null:
		return
	for c in _enemy_box.get_children():
		_enemy_box.remove_child(c)
		c.queue_free()
	_enemy_box.add_child(LimbusTheme.make_label("%s · 적 %d체" % [_node_name(_node_type), _enemy_setup.size()], 15, LimbusTheme.CRIMSON))
	for e in _enemy_setup:
		var ed: Dictionary = e
		var uid: String = String(ed.get("unit_id", ""))
		var star: int = int(ed.get("star", 1))
		var d: UnitData = DataRegistry.get_unit(uid)
		var disp: String = uid
		var cost: int = 0
		if d != null:
			disp = d.display_name
			cost = d.cost
		var stars: String = ""
		for _s in range(star):
			stars += "★"
		var lbl: Label = LimbusTheme.make_label("%s %s   C%d" % [disp, stars, cost], 15, LimbusTheme.BONE)
		lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		_enemy_box.add_child(lbl)


static func _node_name(t: int) -> String:
	if t == Enums.NodeType.BOSS:
		return "보스"
	if t == Enums.NodeType.ELITE:
		return "정예 전투"
	if t == Enums.NodeType.EVENT:
		return "사건"
	if t == Enums.NodeType.REST:
		return "정비소"
	return "전투"


static func _unit_name(uid: String) -> String:
	var d: UnitData = DataRegistry.get_unit(uid)
	if d == null:
		return uid
	return d.display_name


func _flash(text: String) -> void:
	if _msg == null:
		return
	_msg.text = text
	_msg.modulate = Color(1, 1, 1, 1)
	var tw := create_tween()
	tw.tween_interval(1.6)
	tw.tween_property(_msg, "modulate:a", 0.0, 0.6)


# ---------------------------------------------------------------- 동작

## 드래그 드롭 결과 처리 (zone: "board" | "bench")
func handle_move(from_zone: String, from_idx: int, to_zone: String, to_idx: int) -> void:
	if from_zone == to_zone and from_idx == to_idx:
		return
	var ok: bool = GameState.move_unit(from_zone, from_idx, to_zone, to_idx)
	if not ok:
		if to_zone == "board" and GameState.count_board_units() >= GameState.get_max_units_on_board():
			_flash("버스 레벨 %d: 배치 가능한 아군 수를 초과했다" % GameState.bus_level)
		else:
			_flash("이동할 수 없다")
	_emit_board_changes()
	_refresh_all()


## 판매 영역 드롭 처리 (data = {"zone", "index"})
func handle_sell(data: Dictionary) -> void:
	var from_board: bool = String(data.get("zone", "")) == "board"
	var idx: int = int(data.get("index", -1))
	if idx < 0:
		return
	var arr: Array = GameState.board if from_board else GameState.bench
	var d: Dictionary = _state_unit(arr, idx)
	if d.is_empty():
		return
	var uname: String = _unit_name(String(d.get("unit_id", "")))
	GameState.sell_unit(from_board, idx)
	_flash("%s 판매" % uname)
	_emit_board_changes()
	_refresh_all()


func _zone_arr(zone: String) -> Array:
	return GameState.board if zone == "board" else GameState.bench


## 보관함 기프트 카드를 유닛 칸에 드롭 → 장착. data = {"kind":"gift","gift_id",...}
func handle_gift_drop(data: Dictionary, zone: String, idx: int) -> void:
	var gid: String = String(data.get("gift_id", ""))
	var target: Dictionary = _state_unit(_zone_arr(zone), idx)
	if target.is_empty():
		_flash("기프트를 장착할 유닛이 없다")
	elif GameState.equip_gift(gid, zone, idx):
		_flash("%s 장착" % GameState.gift_name(gid))
	else:
		_flash("유닛당 기프트는 최대 %d개" % GameState.MAX_GIFTS_PER_UNIT)
	_refresh_all()


## 장착된 기프트를 다른 유닛 칸에 드롭 → 이동. data = {"kind":"gift_equipped","zone","index","slot",...}
func handle_gift_move(data: Dictionary, zone: String, idx: int) -> void:
	var ok: bool = GameState.move_gift(String(data.get("zone", "")), int(data.get("index", -1)),
		int(data.get("slot", -1)), zone, idx)
	if ok:
		_flash("기프트 이동")
	else:
		_flash("이동할 수 없다 (대상 유닛 기프트가 가득 찼거나 같은 칸)")
	_refresh_all()


## 장착된 기프트를 기프트 패널에 드롭 → 해제.
func handle_gift_return(data: Dictionary) -> void:
	handle_unequip(String(data.get("zone", "")), int(data.get("index", -1)), int(data.get("slot", -1)))


## 장착 기프트 칸 클릭 → 해제.
func handle_unequip(zone: String, idx: int, slot: int) -> void:
	var gid: String = ""
	var target: Dictionary = _state_unit(_zone_arr(zone), idx)
	if target.has("gifts") and slot >= 0 and slot < (target["gifts"] as Array).size():
		gid = String(target["gifts"][slot])
	if GameState.unequip_gift(zone, idx, slot) and gid != "":
		_flash("%s 해제 (보관함으로)" % GameState.gift_name(gid))
	_refresh_all()


func _emit_board_changes() -> void:
	EventBus.board_changed.emit()
	EventBus.bench_changed.emit()
	EventBus.synergy_changed.emit()


func _on_purchased(uid: String) -> void:
	_flash("%s 영입 (벤치)" % _unit_name(uid))
	_refresh_all()


func _on_reroll_pressed() -> void:
	if not ShopLogic.reroll():
		_flash("엔케팔린이 부족하다")
	_refresh_all()


func _on_xp_pressed() -> void:
	if GameState.xp_buy():
		_flash("버스 경험치 +4")
	else:
		_flash("엔케팔린이 부족하거나 최대 레벨이다")
	_refresh_all()


func _on_start_pressed() -> void:
	var player_setup: Array = []
	for i in range(GameState.board.size()):
		var v: Variant = GameState.board[i]
		if v == null:
			continue
		var d: Dictionary = v
		var gifts: Array = []
		if d.has("gifts"):
			gifts = (d["gifts"] as Array).duplicate()
		player_setup.append({
			"unit_id": String(d.get("unit_id", "")),
			"star": int(d.get("star", 1)),
			"gifts": gifts,
			"cell": Vector2i(i % BOARD_COLS, i / BOARD_COLS),
		})
	if player_setup.is_empty():
		_flash("배치된 아군이 없다")
		return
	EventBus.request_scene.emit("battle", {"player_setup": player_setup, "enemy_setup": _enemy_setup})


# ---------------------------------------------------------------- 드래그 슬롯

## 보드/벤치 칸. _draw로 유닛 카드를 그린다.
class SlotView extends Control:
	var screen: PrepScreen = null
	var zone: String = ""
	var index: int = 0
	var preview_only: bool = false
	var uid: String = ""
	var star: int = 1
	var gifts: Array = []
	var _hovered: bool = false

	func _init() -> void:
		mouse_entered.connect(_set_hover.bind(true))
		mouse_exited.connect(_set_hover.bind(false))

	func setup_slot(owner_screen: PrepScreen, z: String, i: int, slot_size: Vector2) -> void:
		screen = owner_screen
		zone = z
		index = i
		custom_minimum_size = slot_size
		mouse_filter = Control.MOUSE_FILTER_STOP

	func set_unit(new_uid: String, new_star: int, new_gifts: Array = []) -> void:
		uid = new_uid
		star = new_star
		gifts = new_gifts.duplicate()
		tooltip_text = _make_tooltip()
		queue_redraw()

	func _set_hover(v: bool) -> void:
		_hovered = v
		queue_redraw()

	## 유닛 정보 툴팁: 이름/성급/코스트/체력·공격력, 장착 기프트 목록.
	func _make_tooltip() -> String:
		if uid == "":
			return ""
		var d: UnitData = DataRegistry.get_unit(uid)
		var lines := PackedStringArray()
		if d == null:
			lines.append(uid)
		else:
			var sm: float = Unit.STAR_MULT[clampi(star, 1, 3) - 1]
			lines.append("%s  %s  (C%d)" % [d.display_name, _stars_text(star), d.cost])
			lines.append("체력 %d · 공격 %d" % [roundi(float(d.base_hp) * sm), roundi(float(d.base_atk) * sm)])
		lines.append("기프트 %d/%d" % [gifts.size(), GameState.MAX_GIFTS_PER_UNIT])
		for g in gifts:
			var gd: GiftData = DataRegistry.get_gift(String(g))
			var desc := "" if gd == null else gd.description
			lines.append("  · %s  %s" % [GameState.gift_name(String(g)), desc])
		return "\n".join(lines)

	## 칸 안의 기프트 다이아몬드 중심 좌표 (i = 0..2). 유닛 플레이트 아래 줄.
	func _diamond_center(i: int) -> Vector2:
		return Vector2(size.x * 0.5 + float(i - 1) * 12.0, size.y - 22.0)

	## 좌표가 몇 번째 다이아몬드 위인지 (-1 = 없음).
	func _diamond_at(p: Vector2) -> int:
		for i in range(GameState.MAX_GIFTS_PER_UNIT):
			if p.distance_to(_diamond_center(i)) <= 7.0:
				return i
		return -1

	func _get_drag_data(at_position: Vector2) -> Variant:
		if preview_only or screen == null:
			return null
		# 장착 기프트 다이아몬드를 끌면 기프트 이동/해제 드래그
		var slot := _diamond_at(at_position)
		if uid != "" and slot >= 0 and slot < gifts.size():
			var gid := String(gifts[slot])
			set_drag_preview(LimbusTheme.make_label(GameState.gift_name(gid), 14, LimbusTheme.GOLD))
			return {"kind": "gift_equipped", "zone": zone, "index": index, "slot": slot, "gift_id": gid}
		if uid == "":
			return null
		var preview := SlotView.new()
		preview.preview_only = true
		preview.mouse_filter = Control.MOUSE_FILTER_IGNORE
		preview.custom_minimum_size = size
		preview.size = size
		preview.set_unit(uid, star, gifts)
		set_drag_preview(preview)
		return {"zone": zone, "index": index}

	func _gui_input(event: InputEvent) -> void:
		# 다이아몬드 클릭(버튼 떼기) = 해제
		if preview_only or screen == null or uid == "":
			return
		if event is InputEventMouseButton:
			var mb := event as InputEventMouseButton
			if mb.button_index == MOUSE_BUTTON_LEFT and not mb.pressed:
				var slot := _diamond_at(mb.position)
				if slot >= 0 and slot < gifts.size():
					accept_event()
					screen.handle_unequip(zone, index, slot)

	func _can_drop_data(at_position: Vector2, data: Variant) -> bool:
		if preview_only or screen == null or not (data is Dictionary):
			return false
		var dd: Dictionary = data as Dictionary
		var kind: String = String(dd.get("kind", "unit"))
		if kind == "gift":
			return uid != ""
		if kind == "gift_equipped":
			return uid != ""
		return dd.has("zone")

	func _drop_data(_at_position: Vector2, data: Variant) -> void:
		var dd: Dictionary = data as Dictionary
		var kind: String = String(dd.get("kind", "unit"))
		if kind == "gift":
			screen.handle_gift_drop(dd, zone, index)
		elif kind == "gift_equipped":
			screen.handle_gift_move(dd, zone, index)
		else:
			screen.handle_move(String(dd.get("zone", "")), int(dd.get("index", -1)), zone, index)

	static func _stars_text(n: int) -> String:
		var s := ""
		for _i in range(n):
			s += "★"
		return s

	func _draw() -> void:
		var r := Rect2(Vector2.ZERO, size)
		var font: Font = get_theme_default_font()
		if uid == "":
			var empty_border: Color = LimbusTheme.GOLD if _hovered else Color("#3a3731")
			LimbusTheme.draw_slanted_rect(self, r, Color("#101010"), empty_border, 8.0)
			return
		var d: UnitData = DataRegistry.get_unit(uid)
		var col: Color = Color("#888888")
		var disp: String = uid
		var cost: int = 0
		if d != null:
			col = d.placeholder_color
			disp = d.display_name
			cost = d.cost
		var border: Color = col
		if _hovered or star >= 2:
			border = LimbusTheme.GOLD
		LimbusTheme.draw_slanted_rect(self, r, LimbusTheme.PANEL, border, 8.0)
		var plate := Rect2(Vector2(6, 6), Vector2(size.x - 12, size.y * 0.5))
		LimbusTheme.draw_slanted_rect(self, plate, col.darkened(0.5), col, 6.0)
		var card_tex: Texture2D = Unit.card_texture(uid, star)
		if card_tex != null:
			# 스킨이 있으면 아이들 첫 프레임을 플레이트 안에 맞춰 그린다.
			var pr := plate.grow(-2.0)
			var ts := Vector2(card_tex.get_size())
			var k := minf(pr.size.x / ts.x, pr.size.y / ts.y)
			draw_texture_rect(card_tex, Rect2(pr.get_center() - ts * k * 0.5, ts * k), false)
		else:
			draw_string(font, Vector2(0, size.y * 0.42), disp.substr(0, 1), HORIZONTAL_ALIGNMENT_CENTER, size.x, 28, col.lightened(0.35))
		draw_string(font, Vector2(0, size.y - 6), disp, HORIZONTAL_ALIGNMENT_CENTER, size.x, 12, LimbusTheme.BONE)
		var stars: String = _stars_text(star)
		draw_string(font, Vector2(6, 18), stars, HORIZONTAL_ALIGNMENT_LEFT, -1, 13, LimbusTheme.GOLD)
		draw_string(font, Vector2(size.x - 38, 18), "C%d" % cost, HORIZONTAL_ALIGNMENT_RIGHT, 32, 12, LimbusTheme.DIM)
		# 기프트 슬롯 3개: 장착분은 금색 다이아몬드, 빈 칸은 어두운 외곽선.
		for i in range(GameState.MAX_GIFTS_PER_UNIT):
			var c := _diamond_center(i)
			var pts := PackedVector2Array([
				c + Vector2(0, -4.5), c + Vector2(4.5, 0), c + Vector2(0, 4.5), c + Vector2(-4.5, 0),
			])
			if i < gifts.size():
				draw_colored_polygon(pts, LimbusTheme.GOLD)
			else:
				var outline := PackedVector2Array(pts)
				outline.append(pts[0])
				draw_polyline(outline, Color("#5a5447"), 1.0, true)


## 상점 위 판매 영역. 보드/벤치 유닛을 드롭하면 판매.
class SellZone extends Control:
	var screen: PrepScreen = null
	var _hot: bool = false

	func _init() -> void:
		mouse_filter = Control.MOUSE_FILTER_STOP

	func _draw() -> void:
		var r := Rect2(Vector2.ZERO, size)
		var fill: Color = Color(0.45, 0.03, 0.06) if _hot else Color(0.22, 0.02, 0.04)
		LimbusTheme.draw_slanted_rect(self, r, fill, LimbusTheme.CRIMSON, 8.0)
		draw_string(get_theme_default_font(), Vector2(0, size.y * 0.5 + 6), "판매 · SELL (여기로 드롭)", HORIZONTAL_ALIGNMENT_CENTER, size.x, 14, LimbusTheme.BONE)

	func _can_drop_data(_at_position: Vector2, data: Variant) -> bool:
		var ok: bool = data is Dictionary and (data as Dictionary).has("zone")
		if ok != _hot:
			_hot = ok
			queue_redraw()
		return ok

	func _drop_data(_at_position: Vector2, data: Variant) -> void:
		_hot = false
		queue_redraw()
		if screen != null:
			screen.handle_sell(data as Dictionary)

	func _notification(what: int) -> void:
		if what == NOTIFICATION_DRAG_END and _hot:
			_hot = false
			queue_redraw()
