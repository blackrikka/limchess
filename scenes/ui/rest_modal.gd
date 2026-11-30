class_name RestModal
extends Control
## 정비소 모달. 선택지 중 하나를 고르면 결과를 보여 주고, 확인 시 closed를 방출한다.
## 선택지: 체력 회복(단테 +20) / 기프트 강화(보관함 또는 장착 기프트 1개를 '+' → '++', 최대 2단계) / 지나간다(+2 엔케팔린).

signal closed

var _choice_box: VBoxContainer
var _result_box: VBoxContainer
var _result_label: Label


func _init() -> void:
	# 트리에 붙기 전에 전체 화면 앵커를 잡아야 오버레이 크기가 0이 되지 않는다.
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)


func open() -> void:
	_build()


func _build() -> void:
	for child in get_children():
		remove_child(child)
		child.queue_free()

	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_STOP

	var dim := ColorRect.new()
	dim.color = Color(0, 0, 0, 0.8)
	dim.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	dim.mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(dim)

	var center := CenterContainer.new()
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(center)

	var card := PanelContainer.new()
	card.custom_minimum_size = Vector2(720, 0)
	card.add_theme_stylebox_override("panel", LimbusTheme.panel_style())
	center.add_child(card)

	var margin := MarginContainer.new()
	for side in ["margin_left", "margin_top", "margin_right", "margin_bottom"]:
		margin.add_theme_constant_override(side, 24)
	card.add_child(margin)

	var vb := VBoxContainer.new()
	vb.add_theme_constant_override("separation", 14)
	margin.add_child(vb)

	vb.add_child(LimbusWidgets.make_title("REST", "정비소"))
	var body: Label = LimbusTheme.make_label("잠시 멈춰 숨을 고른다. 무엇을 하겠는가?", 16, LimbusTheme.BONE)
	body.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	vb.add_child(body)

	_choice_box = VBoxContainer.new()
	_choice_box.add_theme_constant_override("separation", 8)
	vb.add_child(_choice_box)
	_populate_main_choices()

	_result_box = VBoxContainer.new()
	_result_box.add_theme_constant_override("separation", 12)
	_result_box.visible = false
	vb.add_child(_result_box)

	_result_label = LimbusTheme.make_label("", 16, LimbusTheme.BONE)
	_result_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_result_box.add_child(_result_label)

	var confirm_btn: Button = LimbusTheme.make_button("확인")
	confirm_btn.pressed.connect(_on_confirm)
	_result_box.add_child(confirm_btn)


## 최상위 선택지 목록을 다시 채운다.
func _populate_main_choices() -> void:
	_clear(_choice_box)

	var heal_reason: String = ""
	if GameState.dante_hp >= GameState.dante_max_hp:
		heal_reason = "체력이 이미 가득하다"
	_add_option("체력 회복  (단테 +20)", heal_reason, _on_heal)

	var enhance_reason: String = ""
	if _enhanceable_count() == 0:
		enhance_reason = "강화할 기프트가 없다 (모두 '++' 최대)"
	_add_option("기프트 강화  (기프트 1개를 '+' → '++'로)", enhance_reason, _show_enhance_list)

	_add_option("지나간다  (+2 엔케팔린)", "", _on_pass)


## 강화 대상 고르기 목록. 보관함 기프트 + 장착 기프트 전부. 최대 단계는 비활성.
func _show_enhance_list() -> void:
	_clear(_choice_box)
	_choice_box.add_child(LimbusTheme.make_label("강화할 기프트를 고른다.  '+' 효과 ×1.5 · '++' 효과 ×2.0", 14, LimbusTheme.GOLD))

	var cands: Array[Dictionary] = GameState.enhance_candidates()
	if cands.is_empty():
		_choice_box.add_child(LimbusTheme.make_label("보관함과 장착 기프트가 모두 비어 있다.", 13, LimbusTheme.DIM))
	for c in cands:
		var gid := String(c["gift_id"])
		var lvl := GameState.gift_plus_level(gid)
		var where_txt := "보관함"
		if String(c["where"]) == "unit":
			where_txt = "%s 장착" % String(c["unit_name"])
		var btn: Button = LimbusTheme.make_button("%s  [%s]" % [GameState.gift_name(gid), where_txt], LimbusTheme.GOLD)
		btn.disabled = lvl >= GameState.MAX_GIFT_PLUS
		btn.pressed.connect(_on_enhance_pick.bind(c))
		_choice_box.add_child(btn)

	var back: Button = LimbusTheme.make_button("뒤로", LimbusTheme.DIM)
	back.pressed.connect(_populate_main_choices)
	_choice_box.add_child(back)


func _add_option(text: String, reason: String, cb: Callable) -> void:
	var btn: Button = LimbusTheme.make_button(text, LimbusTheme.GOLD)
	btn.disabled = reason != ""
	btn.pressed.connect(cb)
	_choice_box.add_child(btn)
	if reason != "":
		_choice_box.add_child(LimbusTheme.make_label(reason, 13, LimbusTheme.DIM))


func _enhanceable_count() -> int:
	var n := 0
	for c in GameState.enhance_candidates():
		if GameState.gift_plus_level(String(c["gift_id"])) < GameState.MAX_GIFT_PLUS:
			n += 1
	return n


func _on_heal() -> void:
	GameState.heal_dante(20)
	_show_result("단테의 체력을 20 회복했다.")


## 선택한 기프트 1단계 강화. c = GameState.enhance_candidates() 항목.
func _on_enhance_pick(c: Dictionary) -> void:
	var old_id := String(c["gift_id"])
	var base_name := GameState.gift_name(GameState.gift_base_id(old_id))
	if not GameState.enhance_gift_ref(c):
		_show_result("이 기프트는 더 강화할 수 없다.")
		return
	var new_lvl := GameState.gift_plus_level(old_id) + 1
	var mult: float = float(GameState.GIFT_PLUS_FACTOR[new_lvl])
	_show_result("기프트 '%s%s'를 강화했다. (효과 ×%.1f)" % [base_name, GameState.plus_marks(new_lvl), mult])


func _on_pass() -> void:
	GameState.add_gold(2)
	_show_result("엔케팔린 +2를 얻었다.")


func _show_result(text: String) -> void:
	_result_label.text = text
	_choice_box.visible = false
	_result_box.visible = true


func _on_confirm() -> void:
	closed.emit()
	if is_instance_valid(self):
		queue_free()


static func _clear(box: Node) -> void:
	for c in box.get_children():
		box.remove_child(c)
		c.queue_free()
