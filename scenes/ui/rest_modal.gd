class_name RestModal
extends Control
## 정비소 모달. 선택지 중 하나를 고르면 결과를 보여 주고, 확인 시 closed를 방출한다.
## 선택지: 체력 회복(단테 +20) / 기프트 강화(미강화 기프트 1개에 '+') / 지나간다(+2 엔케팔린).

signal closed

var _choice_box: VBoxContainer
var _result_box: VBoxContainer
var _result_label: Label


func open() -> void:
	_build()


func _build() -> void:
	for child in get_children():
		remove_child(child)
		child.queue_free()

	set_anchors_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_STOP

	var dim := ColorRect.new()
	dim.color = Color(0, 0, 0, 0.8)
	dim.set_anchors_preset(Control.PRESET_FULL_RECT)
	dim.mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(dim)

	var center := CenterContainer.new()
	center.set_anchors_preset(Control.PRESET_FULL_RECT)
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

	var heal_reason: String = ""
	if GameState.dante_hp >= GameState.dante_max_hp:
		heal_reason = "체력이 이미 가득하다"
	_add_option("체력 회복  (단테 +20)", heal_reason, _on_heal)

	var enhance_reason: String = ""
	if _first_unenhanced_gift() < 0:
		enhance_reason = "강화할 기프트가 없다"
	_add_option("기프트 강화  (미강화 기프트 1개에 '+')", enhance_reason, _on_enhance)

	_add_option("지나간다  (+2 엔케팔린)", "", _on_pass)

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


func _add_option(text: String, reason: String, cb: Callable) -> void:
	var btn: Button = LimbusTheme.make_button(text, LimbusTheme.GOLD)
	btn.disabled = reason != ""
	btn.pressed.connect(cb)
	_choice_box.add_child(btn)
	if reason != "":
		_choice_box.add_child(LimbusTheme.make_label(reason, 13, LimbusTheme.DIM))


func _first_unenhanced_gift() -> int:
	for i in range(GameState.owned_gifts.size()):
		var g: String = GameState.owned_gifts[i]
		if not g.ends_with("+"):
			return i
	return -1


func _on_heal() -> void:
	GameState.heal_dante(20)
	_show_result("단테의 체력을 20 회복했다.")


func _on_enhance() -> void:
	var idx: int = _first_unenhanced_gift()
	if idx < 0:
		return
	var gid: String = GameState.owned_gifts[idx]
	GameState.owned_gifts[idx] = gid + "+"
	var gd: GiftData = DataRegistry.get_gift(gid)
	var nm: String = gid
	if gd != null:
		nm = gd.display_name
	_show_result("기프트 '%s'를 강화했다." % nm)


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
