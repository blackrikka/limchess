class_name DraftModal
extends Control
## 거울 선택 드래프트 모달 (FORMAT_REDESIGN §1.1): OPENING(1-1) / CAROUSEL(2-5, 3-5). N장 중 1장을 고른다.
## open(payload): payload = {"kind": "opening" | "carousel", "cards": [ {"unit_id","gift_id","name?","tier?"} ... ]}
## pick(i): 카드 적용(apply_card: 인격 → 벤치, 기프트 → gain_gift) 후 director.report_choice({...}) 호출, closed 방출.
## 벤치가 가득 차 인격을 못 넣으면 엔케팔린 = 코스트로 대체(TFT식 fallback, FORMAT §2.8).

signal picked(index: int, card: Dictionary)
signal closed

const MAX_COLUMNS: int = 5
const CARD_W: float = 168.0
const CARD_H: float = 176.0

var kind: String = ""
var cards: Array[Dictionary] = []
var picked_index: int = -1
var last_apply: Dictionary = {}

var _director: Node = null
var _grid: GridContainer = null
var _title: VBoxContainer = null
var _card_nodes: Array[Control] = []


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_STOP
	visible = false

	var shade := ColorRect.new()
	shade.color = Color(0, 0, 0, 0.74)
	shade.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	shade.mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(shade)

	var panel := PanelContainer.new()
	panel.add_theme_stylebox_override("panel", LimbusTheme.panel_style(LimbusTheme.GOLD, LimbusTheme.PANEL))
	panel.position = Vector2(120, 90)
	panel.size = Vector2(1040, 500)
	add_child(panel)

	var vb := VBoxContainer.new()
	vb.add_theme_constant_override("separation", 14)
	panel.add_child(vb)

	_title = LimbusWidgets.make_title("MIRROR DRAFT", "거울 선택")
	vb.add_child(_title)

	var center := CenterContainer.new()
	center.size_flags_vertical = Control.SIZE_EXPAND_FILL
	vb.add_child(center)
	_grid = GridContainer.new()
	_grid.add_theme_constant_override("h_separation", 12)
	_grid.add_theme_constant_override("v_separation", 12)
	center.add_child(_grid)


## 드래프트 열기. 이전 카드는 버린다.
func open(payload: Dictionary) -> void:
	kind = String(payload.get("kind", "opening"))
	cards.clear()
	var raw: Array = payload.get("cards", [])
	for c in raw:
		if c is Dictionary:
			cards.append((c as Dictionary).duplicate(true))
	picked_index = -1
	last_apply = {}
	(_title.get_child(0) as Label).text = "OPENING DRAFT" if kind == "opening" else "CAROUSEL DRAFT"
	(_title.get_child(1) as Label).text = "개막 거울 선택" if kind == "opening" else "공유 거울 선택"
	_rebuild_cards()
	visible = true


func bind_director(d: Node) -> void:
	_director = d


func card_count() -> int:
	return cards.size()


## index번째 카드를 고른다. 성공 시 true. 이미 골랐거나 범위 밖이면 false.
func pick(index: int) -> bool:
	if picked_index >= 0 or index < 0 or index >= cards.size():
		return false
	picked_index = index
	var card: Dictionary = cards[index]
	last_apply = apply_card(card)
	var result: Dictionary = {"kind": kind, "picked": index, "card": card.duplicate(true), "applied": last_apply}
	if _director != null and _director.has_method("report_choice"):
		_director.report_choice(result)
	visible = false
	picked.emit(index, card)
	closed.emit()
	return true


## 카드 적용. 반환: {"unit_added": bool, "gold": int, "gift_result": String}
static func apply_card(card: Dictionary) -> Dictionary:
	var out: Dictionary = {"unit_added": false, "gold": 0, "gift_result": ""}
	var uid: String = String(card.get("unit_id", ""))
	var gid: String = String(card.get("gift_id", ""))
	if uid != "":
		if GameState.add_unit_to_bench(uid, 1):
			out["unit_added"] = true
		else:
			var d: UnitData = DataRegistry.get_unit(uid)
			var refund: int = d.cost if d != null else 1
			GameState.add_gold(refund)
			out["gold"] = refund
	if gid != "":
		out["gift_result"] = GameState.gain_gift(gid)
	return out


## 카드 생성 헬퍼(결정적 seed). FR-A의 choice_requested(kind = "opening" | "carousel") 에 맞춰 open()에 넘길 cards를 만든다.
## OPENING: 1코 인격 + T1 기프트 5장 / CAROUSEL: 2~3코 인격 + T2 기프트 8장(FORMAT §1.1, TFT_APPLICATION §2.8).
## 풀 대상이 아닌 유닛·기프트 부족 시 가능한 만큼만 만든다(중복 인격 없음).
static func make_cards(kind: String, seed_value: int, count: int = -1) -> Array:
	var is_opening: bool = kind == "opening"
	var n: int = count if count > 0 else (5 if is_opening else 8)
	var cost_lo: int = 1
	var cost_hi: int = 1 if is_opening else 3
	if not is_opening:
		cost_lo = 2
	var tier: int = 1 if is_opening else 2
	var units: Array[String] = []
	for u in DataRegistry.all_units():
		if UnitPool.is_pool_unit(u) and u.cost >= cost_lo and u.cost <= cost_hi:
			units.append(u.unit_id)
	var gifts: Array[String] = []
	for g in DataRegistry.all_gifts():
		if g.tier == tier:
			gifts.append(g.gift_id)
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_value
	# 결정적 셔플(Fisher-Yates, 전역 난수 미사용)
	for i in range(units.size() - 1, 0, -1):
		var j: int = rng.randi_range(0, i)
		var tmp: String = units[i]
		units[i] = units[j]
		units[j] = tmp
	var out: Array = []
	for i in range(mini(n, units.size())):
		var gid: String = gifts[rng.randi_range(0, gifts.size() - 1)] if not gifts.is_empty() else ""
		out.append({"unit_id": units[i], "gift_id": gid, "tier": tier})
	return out


func _rebuild_cards() -> void:
	for c in _grid.get_children():
		_grid.remove_child(c)
		c.queue_free()
	_card_nodes.clear()
	_grid.columns = clampi(cards.size(), 1, MAX_COLUMNS)
	for i in range(cards.size()):
		var node := DraftCard.new()
		node.index = i
		node.modal = self
		node.data = cards[i]
		node.custom_minimum_size = Vector2(CARD_W, CARD_H)
		_grid.add_child(node)
		_card_nodes.append(node)


## 카드 한 장(직접 그리기). 클릭 = 선택.
class DraftCard extends Control:
	var index: int = 0
	var modal: DraftModal = null
	var data: Dictionary = {}
	var _hovered: bool = false

	func _init() -> void:
		mouse_filter = Control.MOUSE_FILTER_STOP
		mouse_entered.connect(func() -> void:
			_hovered = true
			queue_redraw())
		mouse_exited.connect(func() -> void:
			_hovered = false
			queue_redraw())

	func _gui_input(event: InputEvent) -> void:
		var mb: InputEventMouseButton = event as InputEventMouseButton
		if mb != null and mb.pressed and mb.button_index == MOUSE_BUTTON_LEFT and modal != null:
			accept_event()
			modal.pick(index)

	func _draw() -> void:
		var r := Rect2(Vector2.ZERO, size)
		var font: Font = get_theme_default_font()
		var uid: String = String(data.get("unit_id", ""))
		var ud: UnitData = DataRegistry.get_unit(uid)
		var disp: String = String(data.get("name", uid))
		if ud != null:
			disp = ud.display_name
		var cost: int = ud.cost if ud != null else 0
		var plate_col: Color = ud.placeholder_color if ud != null else Color("#666666")
		var border: Color = LimbusTheme.GOLD if _hovered else plate_col
		LimbusTheme.draw_slanted_rect(self, r, LimbusTheme.PANEL, border, 10.0)
		var plate := Rect2(Vector2(10, 10), Vector2(size.x - 20, size.y * 0.42))
		LimbusTheme.draw_slanted_rect(self, plate, plate_col.darkened(0.55), plate_col, 8.0)
		draw_string(font, Vector2(0, plate.position.y + plate.size.y * 0.7), disp.substr(0, 1),
			HORIZONTAL_ALIGNMENT_CENTER, size.x, 34, plate_col.lightened(0.35))
		draw_string(font, Vector2(12, size.y * 0.5 + 18), disp, HORIZONTAL_ALIGNMENT_LEFT, size.x - 24, 15, LimbusTheme.BONE)
		draw_string(font, Vector2(12, size.y * 0.5 + 36), "COST %d  ·  1★" % cost, HORIZONTAL_ALIGNMENT_LEFT, size.x - 24, 12, LimbusTheme.GOLD)
		var gid: String = String(data.get("gift_id", ""))
		var gname: String = GameState.gift_name(gid) if gid != "" else "기프트 없음"
		var tier: int = int(data.get("tier", 1))
		draw_string(font, Vector2(12, size.y - 42), "E.G.O  T%d" % tier, HORIZONTAL_ALIGNMENT_LEFT, size.x - 24, 11, LimbusTheme.DIM)
		draw_string(font, Vector2(12, size.y - 20), gname, HORIZONTAL_ALIGNMENT_LEFT, size.x - 24, 13, LimbusTheme.GOLD)
