class_name RouteModal
extends Control
## 분기 라운드(FLEX) 모달 + 거울 굴절 UI (FORMAT_REDESIGN §1.7).
## 규칙과 상태는 FR-A의 RouteGenerator(static)가 소유한다. 이 모달은 조작 UI만 제공한다.
##  - 레인 선택: RouteGenerator.options(route). 확정 시 director.report_choice({"lane": L}) 로 보고한다.
##    director가 없으면 RouteGenerator.choose_lane(route, L) 을 직접 부른다.
##  - 치환(replace): 아직 오지 않은 칸 1개를 ELITE/EVENT/REST/CREEP 중 하나로 덮는다. RouteGenerator.replace_slot. 조각 1.
##  - 점프(jump): 확정 후 RouteGenerator.buy_jump. 다음 FLEX에서 |Δ|=2 레인 허용. 조각 1.
## route 는 디렉터의 route 와 같은 Dictionary 참조로 받는다(open(director.route, ...)).
## confirmed(result): {"lane","resolved_type","replaced":{}|{"slot","type"},"jump_banked":bool,"shards_left":int}

signal confirmed(result: Dictionary)
signal closed

const SHARD_COST: int = 1

var route: Dictionary = {}
var sel_lane: int = -1
var sel_replace_slot: int = -1
var sel_replace_type: int = -1
var sel_jump: bool = false

var _director: Node = null
var _floor_label: Label = null
var _lane_buttons: Array[Button] = []
var _shard_label: Label = null
var _slot_opt: OptionButton = null
var _type_opt: OptionButton = null
var _jump_btn: Button = null
var _confirm_btn: Button = null
var _msg: Label = null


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
	panel.add_theme_stylebox_override("panel", LimbusTheme.panel_style(LimbusTheme.CRIMSON, LimbusTheme.PANEL))
	panel.position = Vector2(180, 110)
	panel.size = Vector2(920, 480)
	add_child(panel)

	var vb := VBoxContainer.new()
	vb.add_theme_constant_override("separation", 12)
	panel.add_child(vb)
	vb.add_child(LimbusWidgets.make_title("FORK · MIRROR REFRACTION", "분기 · 거울 굴절"))

	_floor_label = LimbusTheme.make_label("", 15, LimbusTheme.BONE)
	vb.add_child(_floor_label)

	var lane_row := HBoxContainer.new()
	lane_row.add_theme_constant_override("separation", 14)
	lane_row.size_flags_vertical = Control.SIZE_EXPAND_FILL
	vb.add_child(lane_row)
	for i in range(RouteGenerator.LANE_COUNT):
		var b := LimbusTheme.make_button("", LimbusTheme.GOLD)
		b.custom_minimum_size = Vector2(270, 120)
		var lane_idx: int = i
		b.pressed.connect(func() -> void: select_lane(lane_idx))
		lane_row.add_child(b)
		_lane_buttons.append(b)

	var refr := HBoxContainer.new()
	refr.add_theme_constant_override("separation", 10)
	vb.add_child(refr)
	_shard_label = LimbusTheme.make_label("", 15, LimbusTheme.ENCEPHALIN)
	refr.add_child(_shard_label)
	_slot_opt = OptionButton.new()
	_slot_opt.custom_minimum_size = Vector2(190, 36)
	_slot_opt.item_selected.connect(func(_i: int) -> void: _on_replace_changed())
	refr.add_child(_slot_opt)
	_type_opt = OptionButton.new()
	_type_opt.custom_minimum_size = Vector2(170, 36)
	for t in RouteGenerator.REPLACEABLE_TYPES:
		_type_opt.add_item(RoundTrackHud.tag_for_type(int(t)))
	_type_opt.item_selected.connect(func(_i: int) -> void: _on_replace_changed())
	refr.add_child(_type_opt)
	_jump_btn = LimbusTheme.make_button("점프 JUMP (다음 분기 |Δ|=2)", LimbusTheme.MANA)
	_jump_btn.toggle_mode = true
	_jump_btn.custom_minimum_size = Vector2(260, 36)
	_jump_btn.toggled.connect(func(on: bool) -> void: set_jump(on))
	refr.add_child(_jump_btn)

	_msg = LimbusTheme.make_label("", 13, LimbusTheme.DIM)
	vb.add_child(_msg)

	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 14)
	vb.add_child(row)
	var cancel := LimbusTheme.make_button("취소 (CANCEL)", LimbusTheme.DIM)
	cancel.custom_minimum_size = Vector2(200, 40)
	cancel.pressed.connect(close)
	row.add_child(cancel)
	_confirm_btn = LimbusTheme.make_button("확정 (CONFIRM)", LimbusTheme.CRIMSON)
	_confirm_btn.custom_minimum_size = Vector2(260, 40)
	_confirm_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_confirm_btn.pressed.connect(func() -> void: confirm())
	row.add_child(_confirm_btn)


## route: FR-A 루트(디렉터의 route 참조 권장). director: 있으면 레인 보고를 디렉터에 맡긴다.
func open(route_ref: Dictionary, director: Node = null) -> void:
	route = route_ref
	_director = director
	sel_lane = -1
	sel_replace_slot = -1
	sel_replace_type = -1
	sel_jump = false
	_jump_btn.set_pressed_no_signal(false)
	_fill_replace_options()
	visible = true
	_refresh()


func bind_director(d: Node) -> void:
	_director = d


func shards() -> int:
	return int(route.get("shards", 0))


## 현재 선택 가능한 레인 목록(RouteGenerator.options 기반).
func lane_choices() -> Array[int]:
	var out: Array[int] = []
	for o in RouteGenerator.options(route):
		out.append(int(o["lane"]))
	return out


## 치환 가능한 칸 = 현재 칸 다음(아직 오지 않은 칸) 중 미치환.
func replace_candidates() -> Array[int]:
	var out: Array[int] = []
	var slots: Array = route.get("slots", [])
	var cur: int = int(route.get("cursor", 0))
	for i in range(cur + 1, slots.size()):
		if not bool((slots[i] as Dictionary).get("replaced", false)):
			out.append(i)
	return out


func select_lane(lane: int) -> bool:
	if not lane_choices().has(lane):
		return false
	sel_lane = lane
	_refresh()
	return true


## slot < 0 이면 치환 취소.
func set_replace(slot: int, type: int) -> bool:
	if slot < 0:
		sel_replace_slot = -1
		sel_replace_type = -1
		_refresh()
		return true
	if not replace_candidates().has(slot) or not RouteGenerator.REPLACEABLE_TYPES.has(type):
		return false
	sel_replace_slot = slot
	sel_replace_type = type
	_refresh()
	return true


func set_jump(on: bool) -> void:
	sel_jump = on
	_refresh()


## 확정. 조각 부족·잘못된 선택이면 false(상태 변경 없음).
func confirm() -> bool:
	if sel_lane < 0:
		_msg.text = "레인을 먼저 고른다"
		return false
	var need: int = (SHARD_COST if sel_replace_slot >= 0 else 0) + (SHARD_COST if sel_jump else 0)
	if need > shards():
		_msg.text = "거울 조각이 부족하다 (%d 필요, %d 보유)" % [need, shards()]
		return false
	if sel_jump and bool(route.get("jump_ready", false)):
		_msg.text = "점프가 이미 준비되어 있다"
		return false
	var resolved: int = -1
	for o in RouteGenerator.options(route):
		if int(o["lane"]) == sel_lane:
			resolved = int(o["type"])
	var replaced: Dictionary = {}
	if sel_replace_slot >= 0:
		if not RouteGenerator.replace_slot(route, sel_replace_slot, sel_replace_type):
			_msg.text = "치환에 실패했다"
			return false
		replaced = {"slot": sel_replace_slot, "type": sel_replace_type}
	if _director != null and _director.has_method("report_choice"):
		_director.report_choice({"lane": sel_lane})
	else:
		RouteGenerator.choose_lane(route, sel_lane)
	var jumped: bool = false
	if sel_jump:
		jumped = RouteGenerator.buy_jump(route)
	var result: Dictionary = {
		"lane": sel_lane, "resolved_type": resolved, "replaced": replaced,
		"jump_banked": jumped, "shards_left": shards(),
	}
	visible = false
	confirmed.emit(result)
	closed.emit()
	return true


func close() -> void:
	visible = false
	closed.emit()


func _fill_replace_options() -> void:
	_slot_opt.clear()
	var slots: Array = route.get("slots", [])
	for i in replace_candidates():
		_slot_opt.add_item(String((slots[i] as Dictionary).get("round_label", "?")), i)
	_slot_opt.add_item("(치환 안 함)", -1)
	_slot_opt.select(_slot_opt.item_count - 1)
	_on_replace_changed()


func _on_replace_changed() -> void:
	var idx: int = _slot_opt.get_selected_id()
	if idx < 0 or _type_opt.selected < 0:
		set_replace(-1, -1)
		return
	set_replace(idx, int(RouteGenerator.REPLACEABLE_TYPES[_type_opt.selected]))


func _refresh() -> void:
	if not is_inside_tree():
		return
	var slots: Array = route.get("slots", [])
	var cur: int = int(route.get("cursor", 0))
	var cur_label: String = String((slots[cur] as Dictionary).get("round_label", "-")) if cur < slots.size() else "-"
	_floor_label.text = "%d층 · 다음 분기 %s · 현재 레인 %d" % [int(route.get("floor", 1)), cur_label, int(route.get("lane", 1)) + 1]
	var reach: Array[int] = lane_choices()
	var lanes: Array = (slots[cur] as Dictionary).get("lanes", []) if cur < slots.size() else []
	for i in range(_lane_buttons.size()):
		var b: Button = _lane_buttons[i]
		var t: int = int((lanes[i] as Dictionary).get("type", -1)) if i < lanes.size() else -1
		var mark: String = "  [선택]" if sel_lane == i else ""
		b.text = "레인 %d · %s %s%s\n%s" % [i + 1, RoundTrackHud.tag_for_type(t), _ko_name(t), mark,
			"이동 가능" if reach.has(i) else "도달 불가"]
		b.disabled = not reach.has(i)
	_shard_label.text = "거울 조각 %d  (치환 %d · 점프 %d)" % [shards(), SHARD_COST, SHARD_COST]
	_jump_btn.disabled = shards() < SHARD_COST or bool(route.get("jump_ready", false))
	_confirm_btn.disabled = sel_lane < 0
	_slot_opt.disabled = replace_candidates().is_empty()
	_type_opt.disabled = _slot_opt.disabled
	if sel_lane < 0:
		_msg.text = "레인을 고른다. 도달 가능한 레인만 선택된다."
	else:
		_msg.text = "확정하면 레인이 고정된다. 치환·점프는 조각을 소모한다."


static func _ko_name(t: int) -> String:
	match t:
		RoundTrackHud.TYPE_CREEP: return "크립"
		RoundTrackHud.TYPE_ELITE: return "위험 조우"
		RoundTrackHud.TYPE_EVENT: return "사건"
		RoundTrackHud.TYPE_REST: return "정비소"
		RoundTrackHud.TYPE_VS: return "대결"
		RoundTrackHud.TYPE_BOSS: return "보스"
	return "?"
