class_name DebugOverlay
extends CanvasLayer
## 플레이테스트 디버그 오버레이. 디버그 빌드(OS.is_debug_build())에서만 Main이 붙인다.
## F1: 도움말 패널 토글. F2~F8: 치트. 1/2/3·Space(전투 배속/일시정지)는 BattleBoard가 처리한다.
## 치트 동작 후 화면 하단에 짧은 안내 문구를 띄운다.

const TOAST_LIFE := 2.4
const HOTKEYS := [
	["F1", "도움말 열기 / 닫기"],
	["F2", "엔케팔린 +20"],
	["F3", "무작위 유닛 3명을 벤치에 추가"],
	["F4", "무작위 기프트 3개를 보관함에 추가"],
	["F5", "단테 체력 전부 회복"],
	["F6", "진행 중인 전투 즉시 승리"],
	["F7", "거울 조각 +2"],
	["F8", "버스 경험치 +8 (레벨업 시도)"],
	["1 / 2 / 3", "전투 배속 1x / 2x / 3x"],
	["Space", "전투 일시정지 / 재개"],
]

var _main: Node = null
var _help: PanelContainer = null
var _toast: Label = null
var _toast_t := 0.0


func _init(main: Node = null) -> void:
	_main = main
	layer = 100


func _ready() -> void:
	_build()
	_toast.visible = false


func _build() -> void:
	var hint := LimbusTheme.make_label("DEBUG BUILD  ·  F1 도움말", 12, LimbusTheme.DIM)
	# 준비/전투 화면의 벤치·버튼과 겹치지 않도록 오른쪽 아래 빈 공간에 둔다.
	hint.position = Vector2(930, 694)
	hint.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(hint)

	_help = PanelContainer.new()
	_help.add_theme_stylebox_override("panel", LimbusTheme.panel_style())
	_help.position = Vector2(16, 40)
	_help.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_help.visible = false
	add_child(_help)
	var margin := MarginContainer.new()
	for side in ["margin_left", "margin_top", "margin_right", "margin_bottom"]:
		margin.add_theme_constant_override(side, 14)
	margin.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_help.add_child(margin)
	var vb := VBoxContainer.new()
	vb.add_theme_constant_override("separation", 6)
	vb.mouse_filter = Control.MOUSE_FILTER_IGNORE
	margin.add_child(vb)
	vb.add_child(LimbusTheme.make_label("DEBUG  ·  치트 / 단축키", 16, LimbusTheme.GOLD))
	for row in HOTKEYS:
		var line := HBoxContainer.new()
		line.add_theme_constant_override("separation", 14)
		line.mouse_filter = Control.MOUSE_FILTER_IGNORE
		vb.add_child(line)
		var key := LimbusTheme.make_label(String(row[0]), 13, LimbusTheme.GOLD)
		key.custom_minimum_size = Vector2(96, 0)
		key.mouse_filter = Control.MOUSE_FILTER_IGNORE
		line.add_child(key)
		var desc := LimbusTheme.make_label(String(row[1]), 13, LimbusTheme.BONE)
		desc.mouse_filter = Control.MOUSE_FILTER_IGNORE
		line.add_child(desc)

	_toast = LimbusTheme.make_label("", 18, LimbusTheme.GOLD)
	_toast.set_anchors_and_offsets_preset(Control.PRESET_CENTER_BOTTOM)
	_toast.grow_horizontal = Control.GROW_DIRECTION_BOTH
	_toast.position.y = -70
	_toast.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_toast)


func _process(delta: float) -> void:
	if _toast.visible:
		_toast_t -= delta
		if _toast_t <= 0.0:
			_toast.visible = false


func _unhandled_input(event: InputEvent) -> void:
	if not (event is InputEventKey) or not event.pressed or event.echo:
		return
	match event.keycode:
		KEY_F1:
			_help.visible = not _help.visible
		KEY_F2:
			GameState.add_gold(20)
			_say("엔케팔린 +20")
		KEY_F3:
			_cheat_bench()
		KEY_F4:
			_cheat_gifts()
		KEY_F5:
			GameState.heal_dante(GameState.dante_max_hp)
			_say("단테 체력 전부 회복")
		KEY_F6:
			_cheat_win_battle()
		KEY_F7:
			GameState.mirror_shards += 2
			EventBus.gold_changed.emit(GameState.gold)
			_say("거울 조각 +2 (현재 %d)" % GameState.mirror_shards)
		KEY_F8:
			GameState.add_bus_xp(8)
			_say("버스 XP +8 (레벨 %d)" % GameState.bus_level)
		_:
			return
	get_viewport().set_input_as_handled()


func _cheat_bench() -> void:
	var pool := DataRegistry.all_units()
	var added := 0
	for i in range(3):
		if GameState.add_unit_to_bench(pool.pick_random().unit_id, 1):
			added += 1
	_say("벤치에 유닛 %d명 추가" % added if added > 0 else "벤치가 가득 찼다")


func _cheat_gifts() -> void:
	var pool := DataRegistry.all_gifts()
	if pool.is_empty():
		return
	for i in range(3):
		GameState.owned_gifts.append(pool.pick_random().gift_id)
	EventBus.gifts_changed.emit()
	_say("기프트 3개를 보관함에 추가")


func _cheat_win_battle() -> void:
	var board = _main.get("_battle") if _main != null else null
	if board is BattleBoard and board.is_active():
		board.debug_force_result(true)
		_say("전투 즉시 승리 (치트)")
	else:
		_say("진행 중인 전투가 없다")


func _say(msg: String) -> void:
	_toast.text = msg
	_toast.visible = true
	_toast_t = TOAST_LIFE
