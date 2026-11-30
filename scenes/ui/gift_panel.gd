class_name GiftPanel
extends Control
## E.G.O 기프트 보관함 패널 (준비 화면 오른쪽 열).
## 보관 중인 기프트를 카드로 보여 준다.
##  - 카드를 유닛 칸(보드/벤치)에 드래그 → 장착 (유닛당 최대 3개)
##  - 유닛에 장착된 기프트를 이 패널로 드래그 → 해제 (보관함으로 복귀)
## 드롭 처리는 PrepScreen(screen)에 위임한다.

var screen: PrepScreen = null
var _list: VBoxContainer = null


## 목록 스크롤 영역. 스크롤 위에 드롭해도 패널이 받도록 전달한다.
class DropScroll extends ScrollContainer:
	var owner_panel: GiftPanel = null

	func _can_drop_data(_at_position: Vector2, data: Variant) -> bool:
		return owner_panel != null and owner_panel.can_return(data)

	func _drop_data(_at_position: Vector2, data: Variant) -> void:
		owner_panel.return_gift(data)


## 보관함 기프트 카드 한 장. 드래그 시작 = {"kind":"gift","gift_id","owned_index"}.
class GiftCard extends PanelContainer:
	var gift_id := ""
	var owned_index := -1
	var owner_panel: GiftPanel = null

	func setup(gid: String, idx: int, owner: GiftPanel) -> void:
		gift_id = gid
		owned_index = idx
		owner_panel = owner
		custom_minimum_size = Vector2(250, 0)
		mouse_filter = Control.MOUSE_FILTER_STOP

		var gd: GiftData = DataRegistry.get_gift(gid)
		var tier := 1
		var desc := ""
		if gd != null:
			tier = gd.tier
			desc = gd.description
		var lvl := GameState.gift_plus_level(gid)
		var tcol := GiftPanel.tier_color(tier)
		var border := LimbusTheme.GOLD if lvl > 0 else tcol
		add_theme_stylebox_override("panel", LimbusTheme.panel_style(border, LimbusTheme.PANEL_LIGHT))

		var vb := VBoxContainer.new()
		vb.add_theme_constant_override("separation", 2)
		add_child(vb)

		var head := HBoxContainer.new()
		vb.add_child(head)
		var nm := LimbusTheme.make_label(GameState.gift_name(gid), 15, tcol)
		nm.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		head.add_child(nm)
		head.add_child(LimbusTheme.make_label("T%d" % tier, 12, LimbusTheme.DIM))

		var body := LimbusTheme.make_label(desc, 13, LimbusTheme.BONE)
		body.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		vb.add_child(body)
		if lvl > 0:
			var mult: float = float(GameState.GIFT_PLUS_FACTOR[lvl])
			vb.add_child(LimbusTheme.make_label("강화 효과 ×%.1f" % mult, 12, LimbusTheme.GOLD))

	func _get_drag_data(_at_position: Vector2) -> Variant:
		set_drag_preview(LimbusTheme.make_label(GameState.gift_name(gift_id), 14, LimbusTheme.GOLD))
		return {"kind": "gift", "gift_id": gift_id, "owned_index": owned_index}

	func _can_drop_data(_at_position: Vector2, data: Variant) -> bool:
		return owner_panel != null and owner_panel.can_return(data)

	func _drop_data(_at_position: Vector2, data: Variant) -> void:
		owner_panel.return_gift(data)


func _ready() -> void:
	size_flags_horizontal = Control.SIZE_EXPAND_FILL
	size_flags_vertical = Control.SIZE_EXPAND_FILL
	mouse_filter = Control.MOUSE_FILTER_STOP

	var bg := PanelContainer.new()
	bg.add_theme_stylebox_override("panel", LimbusTheme.panel_style(LimbusTheme.GOLD, LimbusTheme.PANEL))
	bg.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	bg.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(bg)

	var vb := VBoxContainer.new()
	vb.add_theme_constant_override("separation", 6)
	vb.mouse_filter = Control.MOUSE_FILTER_IGNORE
	bg.add_child(vb)

	vb.add_child(LimbusWidgets.make_title("E.G.O GIFT", "기프트 보관함"))
	var hint := LimbusTheme.make_label("카드를 유닛에 끌어 장착 (유닛당 최대 3개)\n장착된 기프트를 여기로 끌면 해제", 12, LimbusTheme.DIM)
	hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	vb.add_child(hint)

	var scroll := DropScroll.new()
	scroll.owner_panel = self
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	vb.add_child(scroll)

	_list = VBoxContainer.new()
	_list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_list.add_theme_constant_override("separation", 6)
	scroll.add_child(_list)
	refresh()


## 보관함 목록을 다시 그린다.
func refresh() -> void:
	if _list == null:
		return
	for c in _list.get_children():
		_list.remove_child(c)
		c.queue_free()
	if GameState.owned_gifts.is_empty():
		var empty := LimbusTheme.make_label("보관 중인 기프트가 없다.\n전투 승리 보상(확률)이나 '화상 제단' 사건으로 얻을 수 있다.", 13, LimbusTheme.DIM)
		empty.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		_list.add_child(empty)
		return
	for i in range(GameState.owned_gifts.size()):
		var card := GiftCard.new()
		card.setup(String(GameState.owned_gifts[i]), i, self)
		_list.add_child(card)


func _can_drop_data(_at_position: Vector2, data: Variant) -> bool:
	return can_return(data)


func _drop_data(_at_position: Vector2, data: Variant) -> void:
	return_gift(data)


## 장착 기프트를 해제 대상으로 받아들일 수 있는지.
func can_return(data: Variant) -> bool:
	return data is Dictionary and String((data as Dictionary).get("kind", "")) == "gift_equipped"


func return_gift(data: Variant) -> void:
	if screen != null and data is Dictionary:
		screen.handle_gift_return(data as Dictionary)


static func tier_color(tier: int) -> Color:
	return LimbusTheme.GOLD if tier >= 2 else Color("#b5b0a0")
