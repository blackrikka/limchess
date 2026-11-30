class_name EventModal
extends Control
## 사건 모달. open(event_id)로 띄우고, 선택지를 고르면 결과를 보여 준 뒤 확인 시 closed를 방출한다.
## 최하단 "지나간다"는 항상 노출되며 보상(+2 엔케팔린 또는 무료 리롤 1회)은 열 때 무작위로 정한다.

signal closed

const REQ_LABELS: Dictionary = {
	"BURN": "화상", "BLEED": "출혈", "TREMOR": "진동", "RUPTURE": "파열",
	"SINKING": "침몰", "POISE": "평정", "CHARGE": "충전", "LCB": "LCB",
	"THEME_LIU": "리우 협회", "THEME_LAMANCHALAND": "라 만차랜드", "THEME_WSHIP": "W사",
}

var _event_id: String = ""
var _pass_result_id: String = "pass_gold2"
var _choice_box: VBoxContainer
var _result_box: VBoxContainer
var _result_label: Label
var _choice_buttons: Array[Button] = []


func open(event_id: String) -> void:
	_event_id = event_id
	_build()


func _build() -> void:
	for child in get_children():
		remove_child(child)
		child.queue_free()
	_choice_buttons.clear()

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

	var ev: EventData = DataRegistry.get_event(_event_id)
	var title_ko: String = "알 수 없는 사건"
	var desc: String = "길을 잃은 자리에 흔적만 남아 있다."
	var choices: Array = []
	if ev != null:
		title_ko = ev.title
		desc = ev.description
		choices = ev.choices

	vb.add_child(LimbusWidgets.make_title("EVENT", title_ko))

	var body: Label = LimbusTheme.make_label(desc, 16, LimbusTheme.BONE)
	body.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	vb.add_child(body)

	_choice_box = VBoxContainer.new()
	_choice_box.add_theme_constant_override("separation", 8)
	vb.add_child(_choice_box)

	for c in choices:
		var ch: EventChoiceData = c
		_add_choice(ch)

	# 고정 "지나간다" (최하단)
	var pass_pick: bool = randf() < 0.5
	_pass_result_id = "pass_gold2" if pass_pick else "pass_free_reroll"
	var reward_text: String = "+2 엔케팔린" if pass_pick else "무료 리롤 1회"
	var pass_btn: Button = LimbusTheme.make_button("지나간다  (보상: %s)" % reward_text, LimbusTheme.GOLD)
	pass_btn.pressed.connect(_on_pass)
	_choice_buttons.append(pass_btn)
	_choice_box.add_child(pass_btn)

	# 결과 영역 (선택 후 표시)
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


func _add_choice(ch: EventChoiceData) -> void:
	var reason: String = _unmet_reason(ch)
	var btn: Button = LimbusTheme.make_button(ch.text, LimbusTheme.GOLD)
	btn.disabled = reason != ""
	btn.pressed.connect(_on_choice.bind(ch))
	_choice_buttons.append(btn)
	_choice_box.add_child(btn)
	if reason != "":
		_choice_box.add_child(LimbusTheme.make_label(reason, 13, LimbusTheme.DIM))


## 조건/비용 미충족 사유를 반환. 가능하면 "".
func _unmet_reason(ch: EventChoiceData) -> String:
	if ch.requirement_id != "":
		var req_text: String = _requirement_text(ch.requirement_id)
		if req_text != "":
			return req_text
	if ch.cost_gold > GameState.gold:
		return "엔케팔린 부족 (필요 %d)" % ch.cost_gold
	if ch.cost_hp > 0 and ch.cost_hp >= GameState.dante_hp:
		return "체력이 부족하다"
	return ""


## "synergy:ID:N" 형식 판정. 충족이면 "", 미충족이면 사유 문구.
func _requirement_text(req: String) -> String:
	var parts: PackedStringArray = req.split(":")
	if parts.size() != 3 or parts[0] != "synergy":
		return ""
	var syn_id: String = parts[1]
	var need: int = int(parts[2])
	var counts: Dictionary = GameState.compute_synergies()
	var have: int = 0
	if counts.has(syn_id):
		have = int(counts[syn_id].get("count", 0))
	if have >= need:
		return ""
	var label: String = REQ_LABELS.get(syn_id, syn_id)
	return "조건: %s %d 이상 (현재 %d)" % [label, need, have]


func _on_choice(ch: EventChoiceData) -> void:
	if ch.cost_gold > 0:
		GameState.spend_gold(ch.cost_gold)
	if ch.cost_hp > 0:
		GameState.damage_dante(ch.cost_hp)
	var msg: String = EventResolver.resolve(ch.result_id)
	_show_result(ch.result_text, msg)


func _on_pass() -> void:
	var msg: String = EventResolver.resolve(_pass_result_id)
	_show_result("", msg)


func _show_result(first: String, second: String) -> void:
	var parts := PackedStringArray()
	for t in [first, second]:
		if t != "":
			parts.append(t)
	_result_label.text = "\n".join(parts)
	_choice_box.visible = false
	_result_box.visible = true


func _on_confirm() -> void:
	closed.emit()
	if is_instance_valid(self):
		queue_free()
