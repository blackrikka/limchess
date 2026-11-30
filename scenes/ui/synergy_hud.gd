class_name SynergyHUD
extends VBoxContainer
## 시너지 목록 HUD. GameState.compute_synergies() 결과를 활성(금색)/비활성(DIM)으로 표시.
## 활성 판정은 GameState.compute_synergies()의 "count"와 SynergyData.thresholds에서 직접 계산한다.
## (compute_synergies()의 "tier"는 도달한 가장 높은 임계값 자체이므로 인덱스로 쓰지 않는다.)

var _rows: VBoxContainer = null


func _ready() -> void:
	custom_minimum_size = Vector2(250, 0)
	add_theme_constant_override("separation", 6)
	add_child(LimbusWidgets.make_title("SYNERGY", "시너지"))
	_rows = VBoxContainer.new()
	_rows.add_theme_constant_override("separation", 5)
	_rows.size_flags_vertical = Control.SIZE_EXPAND_FILL
	add_child(_rows)
	EventBus.synergy_changed.connect(refresh)
	EventBus.board_changed.connect(refresh)
	EventBus.bench_changed.connect(refresh)
	refresh()


func refresh() -> void:
	if _rows == null:
		return
	for c in _rows.get_children():
		_rows.remove_child(c)
		c.queue_free()
	var syn: Dictionary = GameState.compute_synergies()
	var all: Array[SynergyData] = DataRegistry.all_synergies()
	var active: Array = []
	var inactive: Array = []
	for d in all:
		var sd: SynergyData = d
		var info: Dictionary = syn.get(sd.synergy_id, {"count": 0, "tier": 0})
		var count: int = int(info.get("count", 0))
		var reached: int = _reached_count(sd, count)
		var entry: Dictionary = {"data": sd, "count": count, "tier": reached}
		if reached > 0:
			active.append(entry)
		else:
			inactive.append(entry)

	_rows.add_child(LimbusTheme.make_label("활성 %d / %d" % [active.size(), all.size()], 13, LimbusTheme.DIM))
	for e in active:
		_rows.add_child(_make_row(e))
	for e in inactive:
		_rows.add_child(_make_row(e))


func _make_row(e: Dictionary) -> Control:
	var sd: SynergyData = e["data"]
	var count: int = int(e["count"])
	var tier: int = int(e["tier"])
	var is_active: bool = tier > 0
	var border: Color = LimbusTheme.GOLD if is_active else LimbusTheme.DIM
	var text_col: Color = LimbusTheme.BONE if is_active else LimbusTheme.DIM

	var panel := PanelContainer.new()
	panel.add_theme_stylebox_override("panel", LimbusTheme.panel_style(border, LimbusTheme.PANEL))
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 2)
	panel.add_child(box)

	# 다음 임계값 표시 (모두 달성 시 현재 수만)
	var next_thr: int = -1
	for t in sd.thresholds:
		if int(t) > count:
			next_thr = int(t)
			break
	var count_text: String = "%d명" % count if next_thr < 0 else "%d / %d" % [count, next_thr]
	var head: String = "%s  %s  [%s]" % [_kind_tag(sd.kind), sd.display_name, count_text]
	box.add_child(LimbusTheme.make_label(head, 14, LimbusTheme.GOLD if is_active else text_col))

	var desc: String = ""
	if is_active and tier <= sd.tier_descriptions.size():
		desc = sd.tier_descriptions[tier - 1]
	elif not sd.tier_descriptions.is_empty():
		desc = sd.tier_descriptions[0]
	if desc != "":
		var dl: Label = LimbusTheme.make_label(desc, 12, text_col)
		dl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		box.add_child(dl)
	return panel


## 달성한 임계값 개수(0..n). tier_descriptions[k-1]이 k개 달성 시 효과 설명에 대응한다.
static func _reached_count(sd: SynergyData, count: int) -> int:
	var reached := 0
	for t in sd.thresholds:
		if count >= int(t):
			reached += 1
	return reached


static func _kind_tag(kind: int) -> String:
	if kind == 0:
		return "[LCB]"
	if kind == 1:
		return "[키워드]"
	return "[테마]"
