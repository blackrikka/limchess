class_name Main
extends Node
## 통합 씬 컨트롤러 (계약 7절). 화면 전환, 노드 흐름(전투/사건/정비소), 결과 처리를 맡는다.
## 모든 화면은 스크립트로 만들어 _root 아래에 붙인다.
## _screen: 현재 화면 1개(시작/맵/준비/전투/게임오버/승리). _overlay: 위에 덧씌우는 패널 1개(사건/정비소/수입 요약).

const STARTER_LCB := ["lcb_meursault", "lcb_donquixote", "lcb_heathcliff"]
const STARTER_PICK := 2
const WIN_GOLD_MIN := 2
const WIN_GOLD_MAX := 4
const GIFT_CHANCE := 0.3
const LOSS_BASE_DAMAGE := 5
const LOSS_PER_ENEMY := 2

var _root: Control = null
var _bg: ColorRect = null
var _screen: Node = null
var _overlay: Node = null
var _battle: BattleBoard = null
## 현재 노드 선택 정보: {"col", "row", "type", "event_id"}. 완료 시 노드 방문 처리에 쓴다.
var _pending: Dictionary = {}


func _ready() -> void:
	_root = Control.new()
	_root.name = "Root"
	_root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_root.theme = LimbusTheme.build_theme()
	add_child(_root)

	_bg = ColorRect.new()
	_bg.color = LimbusTheme.BG
	_bg.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_bg.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_root.add_child(_bg)

	EventBus.request_scene.connect(_on_request_scene)
	EventBus.node_chosen.connect(_on_node_chosen)
	if OS.is_debug_build():
		add_child(DebugOverlay.new(self))
	_show_title()


# ---------------------------------------------------------------- 화면 전환

func _set_screen(node: Node) -> void:
	_clear_overlay()
	var old := _screen
	_screen = node
	_root.add_child(node)
	_root.move_child(node, 1)
	if is_instance_valid(old):
		old.queue_free()


func _show_overlay(node: Node) -> void:
	_clear_overlay()
	_overlay = node
	_root.add_child(node)


func _clear_overlay() -> void:
	if is_instance_valid(_overlay):
		_overlay.queue_free()
	_overlay = null


func _on_request_scene(scene_name: String, payload: Dictionary) -> void:
	match scene_name:
		"map":
			_go_map()
		"prep":
			_go_prep()
		"battle":
			_start_battle(payload)
		"event":
			_open_event(String(payload.get("event_id", _pending.get("event_id", ""))))
		"rest":
			_open_rest()
		"gameover":
			_show_gameover()
		"victory":
			_show_victory()
		_:
			push_warning("Main: unknown scene '%s'" % scene_name)


func _on_node_chosen(c: int, r: int) -> void:
	if not (_screen is MirrorMap):
		return
	var node := _map_node(c, r)
	if node.is_empty():
		return
	var t: int = int(node.get("type", Enums.NodeType.BATTLE))
	_pending = {"col": c, "row": r, "type": t, "event_id": String(node.get("event_id", ""))}
	if t == Enums.NodeType.EVENT:
		_open_event(String(_pending["event_id"]))
	elif t == Enums.NodeType.REST:
		_open_rest()
	else:
		_go_prep()


# ---------------------------------------------------------------- 시작 / 맵

func _show_title() -> void:
	var root := Control.new()
	root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	root.mouse_filter = Control.MOUSE_FILTER_IGNORE

	var center := CenterContainer.new()
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(center)

	var vb := VBoxContainer.new()
	vb.alignment = BoxContainer.ALIGNMENT_CENTER
	vb.add_theme_constant_override("separation", 10)
	center.add_child(vb)

	vb.add_child(LimbusTheme.make_label("LIMBUS", 80, LimbusTheme.GOLD))
	vb.add_child(LimbusTheme.make_label("MIRROR BOARD", 26, LimbusTheme.BONE))
	vb.add_child(LimbusTheme.make_label("림버스 거울 보드", 16, LimbusTheme.DIM))

	var gap := Control.new()
	gap.custom_minimum_size = Vector2(0, 40)
	vb.add_child(gap)

	var start_btn := LimbusTheme.make_button("새 게임", LimbusTheme.GOLD)
	start_btn.custom_minimum_size = Vector2(260, 56)
	start_btn.pressed.connect(_start_new_run)
	vb.add_child(start_btn)

	_set_screen(root)


func _start_new_run() -> void:
	GameState.new_run()
	var pool: Array[String] = []
	pool.append_array(STARTER_LCB)
	pool.shuffle()
	for i in range(STARTER_PICK):
		GameState.add_unit_to_bench(pool[i], 1)
	_pending = {}
	_go_map()


func _go_map() -> void:
	_pending = {}
	_set_screen(MirrorMap.new())


# ---------------------------------------------------------------- 전투 노드

func _go_prep() -> void:
	var t: int = int(_pending.get("type", Enums.NodeType.BATTLE))
	var col: int = int(_pending.get("col", 0))
	var enemies: Array = EnemyBuilder.build(GameState.floor_index, col, t)
	var prep := PrepScreen.new()
	_set_screen(prep)
	prep.open(t, enemies)


func _start_battle(payload: Dictionary) -> void:
	var board := BattleBoard.new()
	_battle = board
	_set_screen(board)
	board.battle_finished.connect(_on_battle_finished, CONNECT_ONE_SHOT)
	var player_setup: Array = payload.get("player_setup", [])
	var enemy_setup: Array = payload.get("enemy_setup", [])
	board.start(player_setup, enemy_setup, GameState.battle_modifiers.duplicate())


func _on_battle_finished(won: bool) -> void:
	var board := _battle
	var node_type: int = int(_pending.get("type", Enums.NodeType.BATTLE))
	var is_boss := node_type == Enums.NodeType.BOSS
	var survivors := _count_alive(board, 1)
	var lines: Array = []

	GameState.record_battle(won)
	# 사건 변조는 1회성: 이번 전투에 적용됐으므로 제거한다.
	GameState.battle_modifiers.clear()

	if won:
		var gold := randi_range(WIN_GOLD_MIN, WIN_GOLD_MAX)
		GameState.add_gold(gold)
		lines.append("전투 보상  +%d 엔케팔린" % gold)
		if randf() < GIFT_CHANCE:
			var gift := _random_gift()
			if gift != null:
				GameState.owned_gifts.append(gift.gift_id)
				lines.append("기프트 획득: %s" % gift.display_name)
	else:
		var dmg := LOSS_BASE_DAMAGE + LOSS_PER_ENEMY * survivors
		GameState.damage_dante(dmg)
		lines.append("단테 피해  -%d  (남은 적 %d체)" % [dmg, survivors])

	if GameState.dante_hp <= 0:
		_show_gameover()
		return
	# 전투 화면(배너 포함)을 걷어내고 맵으로 돌아간 뒤 결과 패널을 띄운다. 배너가 패널 위에 겹치지 않도록.
	_set_screen(MirrorMap.new())
	if is_boss:
		if won:
			_show_victory()
		else:
			# 보스 패배: 노드를 방문 처리하지 않아 다시 도전할 수 있다.
			_show_overlay(_card_panel("BOSS", "보스 패배", [
				"크로머에게 패했다. 단테의 체력은 %d / %d." % [GameState.dante_hp, GameState.dante_max_hp],
				"다시 도전할 수 있다.",
			], "다시 도전", _go_map))
		return

	_complete_node()
	var income: Dictionary = GameState.end_round_income()
	_show_income_panel(lines, income)


# ---------------------------------------------------------------- 사건 / 정비소

func _open_event(event_id: String) -> void:
	var modal := EventModal.new()
	_show_overlay(modal)
	modal.closed.connect(_on_event_closed, CONNECT_ONE_SHOT)
	modal.open(event_id)


func _on_event_closed() -> void:
	_finish_non_combat("사건을 지나갔다.")


func _open_rest() -> void:
	var modal := RestModal.new()
	_show_overlay(modal)
	modal.closed.connect(_on_rest_closed, CONNECT_ONE_SHOT)
	modal.open()


func _on_rest_closed() -> void:
	_finish_non_combat("정비소를 떠났다.")


## 사건/정비소 공통 마무리: 노드 방문, 수입 정산(연승 유지), 요약 표시.
func _finish_non_combat(summary: String) -> void:
	_complete_node()
	if GameState.dante_hp <= 0:
		_show_gameover()
		return
	var income: Dictionary = GameState.end_round_income()
	_show_income_panel([summary], income)


# ---------------------------------------------------------------- 공통 결과 처리

## 선택한 노드를 방문 처리하고 현재 위치를 갱신한다.
func _complete_node() -> void:
	var c: int = int(_pending.get("col", -1))
	var r: int = int(_pending.get("row", -1))
	if c >= 0 and r >= 0:
		GameState.node_col = c
		GameState.node_row = r
		var node := _map_node(c, r)
		if not node.is_empty():
			node["visited"] = true
	_pending = {}


func _show_income_panel(lines: Array, income: Dictionary) -> void:
	var all: Array = lines.duplicate()
	all.append("── 라운드 수입 ──")
	all.append("기본 수입  +%d" % int(income.get("base", 0)))
	all.append("이자  +%d  (엔케팔린 10당 1, 최대 5)" % int(income.get("interest", 0)))
	all.append("연승 보너스  +%d" % int(income.get("streak", 0)))
	all.append("LCB 시너지  +%d" % int(income.get("synergy", 0)))
	all.append("합계  +%d   (보유 엔케팔린 %d)" % [int(income.get("total", 0)), GameState.gold])
	_show_overlay(_card_panel("ROUND", "라운드 종료", all, "계속", _go_map))


func _show_gameover() -> void:
	_pending = {}
	_set_screen(_card_panel("GAME OVER", "패배", [
		"단테가 쓰러졌다.",
		"거울 속 길은 여기서 끊긴다.",
	], "다시 시작", _start_new_run))


func _show_victory() -> void:
	_pending = {}
	_set_screen(_card_panel("VICTORY", "승리", [
		"크로머 N사를 쓰러뜨렸다.",
		"남은 단테 체력  %d / %d" % [GameState.dante_hp, GameState.dante_max_hp],
	], "다시 시작", _start_new_run))


# ---------------------------------------------------------------- 헬퍼

func _map_node(c: int, r: int) -> Dictionary:
	var nodes: Array = GameState.map_data.get("nodes", [])
	if c < 0 or c >= nodes.size():
		return {}
	var col: Array = nodes[c]
	if r < 0 or r >= col.size():
		return {}
	return col[r]


func _count_alive(board: BattleBoard, team: int) -> int:
	if board == null:
		return 0
	var n := 0
	for u in board.units:
		if is_instance_valid(u) and u.alive and u.team == team:
			n += 1
	return n


func _random_gift() -> GiftData:
	var gifts: Array[GiftData] = DataRegistry.all_gifts()
	if gifts.is_empty():
		return null
	return gifts.pick_random()


## 어두운 배경 위 카드 패널. 화면(end screen)과 오버레이 양쪽에 쓴다.
func _card_panel(en: String, ko: String, lines: Array, button_text: String, on_press: Callable) -> Control:
	var root := Control.new()
	root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	root.mouse_filter = Control.MOUSE_FILTER_STOP

	var dim := ColorRect.new()
	dim.color = Color(0, 0, 0, 0.8)
	dim.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	dim.mouse_filter = Control.MOUSE_FILTER_STOP
	root.add_child(dim)

	var center := CenterContainer.new()
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(center)

	var card := PanelContainer.new()
	card.custom_minimum_size = Vector2(560, 0)
	card.add_theme_stylebox_override("panel", LimbusTheme.panel_style())
	center.add_child(card)

	var margin := MarginContainer.new()
	for side in ["margin_left", "margin_top", "margin_right", "margin_bottom"]:
		margin.add_theme_constant_override(side, 24)
	card.add_child(margin)

	var vb := VBoxContainer.new()
	vb.add_theme_constant_override("separation", 14)
	margin.add_child(vb)

	vb.add_child(LimbusWidgets.make_title(en, ko))
	for line in lines:
		var lbl := LimbusTheme.make_label(String(line), 16, LimbusTheme.BONE)
		lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		vb.add_child(lbl)

	var btn := LimbusTheme.make_button(button_text, LimbusTheme.GOLD)
	btn.pressed.connect(on_press)
	vb.add_child(btn)
	return root
