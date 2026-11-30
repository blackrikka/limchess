class_name ShopPanel
extends HBoxContainer
## 상점 5슬롯 카드. 클릭 = 구매 (ShopLogic.buy -> 벤치).

signal purchased(unit_id: String)
signal purchase_failed(reason: String)

var CARD_SIZE: Vector2 = Vector2(150, 112)

var _cards: Array[ShopCard] = []


## 코스트별 테두리 색 (1=회색 2=초록 3=파랑 4=보라)
static func border_for_cost(cost: int) -> Color:
	if cost <= 1:
		return Color("#9a9a9a")
	if cost == 2:
		return LimbusTheme.HP_GREEN
	if cost == 3:
		return LimbusTheme.SP_BLUE
	return LimbusTheme.MANA


func _ready() -> void:
	add_theme_constant_override("separation", 10)
	size_flags_horizontal = Control.SIZE_EXPAND_FILL
	for i in range(ShopLogic.SHOP_SLOTS):
		var c := ShopCard.new()
		c.index = i
		c.panel = self
		c.custom_minimum_size = CARD_SIZE
		c.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		add_child(c)
		_cards.append(c)
	EventBus.shop_changed.connect(refresh)
	EventBus.bench_changed.connect(refresh)
	EventBus.gold_changed.connect(_on_gold_changed)
	refresh()


func _on_gold_changed(_v: int) -> void:
	refresh()


func refresh() -> void:
	for i in range(_cards.size()):
		var c: ShopCard = _cards[i]
		var raw: Variant = null
		if i < GameState.shop.size():
			raw = GameState.shop[i]
		c.set_unit("" if raw == null else str(raw))


## 카드 클릭 처리 (ShopCard에서 호출)
func on_card_pressed(i: int) -> void:
	if i < 0 or i >= GameState.shop.size():
		return
	var raw: Variant = GameState.shop[i]
	if raw == null:
		return
	var uid: String = str(raw)
	if not ShopLogic.buy(i):
		if GameState.gold < ShopLogic.unit_price(uid):
			purchase_failed.emit("엔케팔린이 부족하다")
		else:
			purchase_failed.emit("벤치가 가득 찼다")
		return
	purchased.emit(uid)


## 개별 상점 카드 (직접 _draw)
class ShopCard extends Control:
	var index: int = 0
	var panel: ShopPanel = null
	var unit_id: String = ""
	var cost: int = 0
	var name_text: String = ""
	var plate_color: Color = Color("#666666")
	var affordable: bool = true
	var _hovered: bool = false

	func _init() -> void:
		mouse_entered.connect(_set_hover.bind(true))
		mouse_exited.connect(_set_hover.bind(false))

	func set_unit(uid: String) -> void:
		unit_id = uid
		if uid == "":
			name_text = ""
			cost = 0
			affordable = false
			queue_redraw()
			return
		var d: UnitData = DataRegistry.get_unit(uid)
		if d == null:
			name_text = uid
			cost = 0
			plate_color = Color("#666666")
		else:
			name_text = d.display_name
			cost = d.cost
			plate_color = d.placeholder_color
		affordable = GameState.gold >= ShopLogic.unit_price(uid)
		queue_redraw()

	func _set_hover(v: bool) -> void:
		_hovered = v
		queue_redraw()

	func gui_input_pressed() -> void:
		if panel != null:
			panel.on_card_pressed(index)

	func _gui_input(event: InputEvent) -> void:
		var mb: InputEventMouseButton = event as InputEventMouseButton
		if mb != null and mb.pressed and mb.button_index == MOUSE_BUTTON_LEFT:
			gui_input_pressed()
			accept_event()

	func _draw() -> void:
		var r := Rect2(Vector2.ZERO, size)
		var font: Font = get_theme_default_font()
		if unit_id == "":
			LimbusTheme.draw_slanted_rect(self, r, Color("#0e0e0e"), Color("#3a3731"), 8.0)
			draw_string(font, Vector2(0, size.y * 0.5 + 6), "SOLD", HORIZONTAL_ALIGNMENT_CENTER, size.x, 14, LimbusTheme.DIM)
			return
		var border: Color = ShopPanel.border_for_cost(cost)
		if _hovered:
			border = LimbusTheme.GOLD
		LimbusTheme.draw_slanted_rect(self, r, LimbusTheme.PANEL, border, 8.0)
		var plate := Rect2(Vector2(8, 8), Vector2(size.x - 16, size.y * 0.55))
		LimbusTheme.draw_slanted_rect(self, plate, plate_color.darkened(0.5), plate_color, 6.0)
		var card_tex: Texture2D = Unit.card_texture(unit_id, 1)
		if card_tex != null:
			# 스킨이 있으면 아이들 첫 프레임을 플레이트 안에 맞춘다(별도 텍스처 캐시 사용).
			var pr := plate.grow(-2.0)
			var ts := Vector2(card_tex.get_size())
			var k := minf(pr.size.x / ts.x, pr.size.y / ts.y)
			draw_texture_rect(card_tex, Rect2(pr.get_center() - ts * k * 0.5, ts * k), false)
		else:
			var initial: String = name_text.substr(0, 1)
			draw_string(font, Vector2(0, plate.position.y + plate.size.y * 0.72), initial, HORIZONTAL_ALIGNMENT_CENTER, size.x, 28, plate_color.lightened(0.35))
		draw_string(font, Vector2(10, size.y - 30), name_text, HORIZONTAL_ALIGNMENT_LEFT, size.x - 20, 14, LimbusTheme.BONE)
		draw_string(font, Vector2(10, size.y - 10), "COST %d" % cost, HORIZONTAL_ALIGNMENT_LEFT, size.x - 20, 13, LimbusTheme.GOLD)
		if not affordable:
			draw_rect(r, Color(0, 0, 0, 0.55))
