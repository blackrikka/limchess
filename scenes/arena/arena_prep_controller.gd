class_name ArenaPrepController
extends Control
## 3D 아레나 위 준비 단계 UI 오버레이 (FORMAT_REDESIGN §2.3 HudOverlay의 Prep UI, FR-D).
## 책임
##  - 3D 칸 드래그 앤 드롭: 벤치 ↔ 보드 ↔ 판매 영역. 칸 판정은 BoardView.screen_to_slot(§2.7)으로 한다.
##  - 상점(ShopPanel 재사용, 칸마다 "남은/BAG" 배지), 시너지(SynergyHUD), 기프트(GiftPanel) 배치.
##  - 라운드 트랙(RoundTrackHud), 준비 타이머 30초(일시정지 가능), 자동 전투 개시.
##  - 드래프트 모달(DraftModal), 분기 모달(RouteModal) 호스팅.
## 연결 규칙
##  - view: BoardView 구현(duck typing: screen_to_slot / slot_to_screen / highlight / show_prep). 실제 BoardView(FR-C) 또는 MockBoardView.
##  - director: RoundDirector(duck typing: ready_up / report_choice). 타이머는 이 컨트롤러가 소유하며, 만료 시 director.ready_up()을 부른다.
##    FR-F는 준비 단계에 director.tick()을 호출하지 말 것(타이머 이중 소유 방지).

signal battle_requested(player_setup: Array, enemy_setup: Array)
signal battle_started(auto_start: bool)
signal prep_started(seconds: float)
signal prep_tick(seconds_left: float)
signal paused_changed(paused: bool)
signal unit_moved(from_slot: Dictionary, to_slot: Dictionary)
signal unit_sold(slot: Dictionary, refund: int)
signal draft_resolved(result: Dictionary)
signal route_resolved(result: Dictionary)

const PREP_SECONDS: float = 30.0
const DRAG_THRESHOLD: float = 6.0
const ZONE_BOARD: String = "board"
const ZONE_BENCH: String = "bench"
const BOARD_COLS: int = 4
const BOARD_ROWS: int = 4
const BENCH_SIZE: int = 9
const MAX_BUS_LEVEL: int = 9

## 레이아웃(1280×720 논리 좌표). 3D 보드는 중앙(x 264..1030, y 96..540)에 보인다.
const RECT_TRACK_POS: Vector2 = Vector2(107, 6)
const RECT_STATS: Rect2 = Rect2(14, 56, 1010, 32)
const RECT_TIMER: Rect2 = Rect2(1030, 56, 236, 32)
const RECT_FLASH: Rect2 = Rect2(300, 96, 720, 24)
const RECT_SYN: Rect2 = Rect2(14, 96, 266, 440)
const RECT_RIGHT: Rect2 = Rect2(1030, 96, 236, 236)
const RECT_GIFT: Rect2 = Rect2(1030, 96, 236, 444)
const RECT_SELL: Rect2 = Rect2(14, 546, 266, 36)
const RECT_INFO: Rect2 = Rect2(14, 590, 266, 122)
const RECT_SHOP: Rect2 = Rect2(300, 604, 720, 112)
const RECT_BUTTONS: Rect2 = Rect2(1030, 556, 236, 160)
const SHOP_CARD_SIZE: Vector2 = Vector2(136, 112)

## 외부 연결
var view: Node = null
var director: Node = null

## 준비 상태
var timer_enabled: bool = true
var prep_seconds: float = PREP_SECONDS
var seconds_left: float = PREP_SECONDS
var paused: bool = false
var prep_active: bool = false
var editable: bool = false
var enemy_setup: Array = []
var route: Dictionary = {}
var last_drag_result: String = ""

var _drag: Dictionary = {}
var _track: RoundTrackHud = null
var _stats_box: HBoxContainer = null
var _timer_label: Label = null
var _pause_btn: Button = null
var _flash_label: Label = null
var _synergy: SynergyHUD = null
var _gift: GiftPanel = null
var _enemy_panel: PanelContainer = null
var _enemy_box: VBoxContainer = null
var _info_label: Label = null
var _sell_zone: SellZone = null
var _shop: ShopPanel = null
var _badges: ShopBadges = null
var _reroll_btn: Button = null
var _xp_btn: Button = null
var _lock_btn: Button = null
var _gift_btn: Button = null
var _start_btn: Button = null
var _ghost: DragGhost = null
var _draft: DraftModal = null
var _route_modal: RouteModal = null
var _round_label: String = ""
var _round_type: int = -1
var _opponent: String = ""


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	_build()
	EventBus.gold_changed.connect(_on_gold_changed)
	EventBus.hp_changed.connect(_on_hp_changed)
	EventBus.board_changed.connect(_refresh_all)
	EventBus.bench_changed.connect(_refresh_all)
	EventBus.shop_changed.connect(_refresh_all)
	EventBus.synergy_changed.connect(_refresh_all)
	EventBus.gifts_changed.connect(_refresh_all)
	_refresh_all()


func _process(delta: float) -> void:
	tick(delta)


# ---------------------------------------------------------------- 외부 API

func bind_view(v: Node) -> void:
	view = v
	_refresh_all()


func bind_director(d: Node) -> void:
	director = d
	_draft.bind_director(d)
	_route_modal.bind_director(d)


## 라운드 트랙 칸 설정(RoundInfo 배열 또는 Dictionary 배열) + 현재 인덱스.
func set_track(entries: Array, current_index: int) -> void:
	_track.set_schedule(entries)
	_track.set_current(current_index)


func set_round_info(label: String, round_type: int, opponent: String = "") -> void:
	_round_label = label
	_round_type = round_type
	_opponent = opponent
	var tname: String = RoundTrackHud.tag_for_type(round_type)
	var lines: String = "%s · %s" % [label, tname]
	if opponent != "":
		lines += "\n상대 OPPONENT: %s" % opponent
	_info_label.text = lines


func set_enemy_setup(setup: Array) -> void:
	enemy_setup = setup.duplicate(true)
	_refresh_enemy_panel()
	_refresh_all()


## 준비 단계 시작: 상점 시작 굴림(잠금 소비), 타이머 리셋, 편집 허용.
func begin_prep(seconds: float = -1.0) -> void:
	if seconds < 0.0:
		seconds = _round_prep_seconds()
	prep_seconds = seconds
	seconds_left = seconds
	paused = false
	prep_active = timer_enabled
	editable = true
	ShopLogic.start_round_shop(GameState.bus_level)
	prep_started.emit(seconds_left)
	_refresh_all()


## 타이머 정지 + 편집 잠금(전투 중 또는 모달 중 외부 호출용).
func end_prep() -> void:
	prep_active = false
	editable = false
	_refresh_all()


func tick(delta: float) -> void:
	if not prep_active or paused or _modal_open():
		return
	seconds_left = maxf(0.0, seconds_left - delta)
	prep_tick.emit(seconds_left)
	_refresh_timer()
	if seconds_left <= 0.0:
		_auto_start()


func is_paused() -> bool:
	return paused


func toggle_pause() -> bool:
	set_paused(not paused)
	return paused


func set_paused(on: bool) -> void:
	if not prep_active:
		return
	paused = on
	paused_changed.emit(paused)
	_refresh_timer()


## 전투 개시: 자동 배치(auto_fill_board) → 플레이어 배치 생성 → battle_requested → director.ready_up().
## 배치된 아군이 없으면 false(전투 시작하지 않음).
func start_battle(auto_start: bool = false) -> bool:
	if not editable and not auto_start:
		return false
	GameState.auto_fill_board()
	var setup: Array = build_player_setup()
	if setup.is_empty():
		_flash("배치된 아군이 없다")
		_refresh_all()
		return false
	prep_active = false
	paused = false
	editable = false
	battle_started.emit(auto_start)
	battle_requested.emit(setup, enemy_setup.duplicate(true))
	if director != null and director.has_method("ready_up"):
		director.ready_up()
	_refresh_all()
	return true


func build_player_setup() -> Array:
	var out: Array = []
	for i in range(GameState.board.size()):
		var v: Variant = GameState.board[i]
		if v == null:
			continue
		var d: Dictionary = v
		out.append({
			"unit_id": String(d.get("unit_id", "")),
			"star": int(d.get("star", 1)),
			"gifts": (d.get("gifts", []) as Array).duplicate(),
			"cell": Vector2i(i % BOARD_COLS, i / BOARD_COLS),
		})
	return out


## 칸 이동(검증·갱신은 GameState.move_unit). 성공 시 unit_moved.
func try_move(from_zone: String, from_idx: int, to_zone: String, to_idx: int) -> bool:
	if not editable:
		_flash("지금은 배치를 바꿀 수 없다")
		return false
	if from_zone == to_zone and from_idx == to_idx:
		return false
	var ok: bool = GameState.move_unit(from_zone, from_idx, to_zone, to_idx)
	if ok:
		unit_moved.emit({"zone": from_zone, "index": from_idx}, {"zone": to_zone, "index": to_idx})
	else:
		if to_zone == ZONE_BOARD and GameState.count_board_units() >= GameState.get_max_units_on_board():
			_flash("버스 레벨 %d: 배치 가능한 아군 수를 초과했다" % GameState.bus_level)
		else:
			_flash("이동할 수 없다")
	_refresh_all()
	return ok


## 칸 판매(환급은 GameState.sell_unit). 환급 골드를 반환, 실패 0.
func sell_slot(zone: String, idx: int) -> int:
	if not editable:
		_flash("지금은 판매할 수 없다")
		return 0
	var from_board: bool = zone == ZONE_BOARD
	var inst: Variant = _unit_at(zone, idx)
	if inst == null:
		return 0
	var uname: String = _display_name(String((inst as Dictionary).get("unit_id", "")))
	var refund: int = GameState.sell_unit(from_board, idx)
	if refund > 0:
		_flash("%s 판매 +%d" % [uname, refund])
		unit_sold.emit({"zone": zone, "index": idx}, refund)
	_refresh_all()
	return refund


## 화면 좌표의 칸 {zone, index, cell} 또는 {} (BoardView.screen_to_slot 위임).
func slot_at(screen: Vector2) -> Dictionary:
	if view == null or not view.has_method("screen_to_slot"):
		return {}
	var s: Variant = view.call("screen_to_slot", screen)
	if s is Dictionary:
		return s
	return {}


func sell_zone_rect() -> Rect2:
	return _sell_zone.get_global_rect()


func is_dragging() -> bool:
	return not _drag.is_empty()


func drag_active() -> bool:
	return not _drag.is_empty() and bool(_drag.get("active", false))


## 드롭 처리(테스트·외부 호출 공용). 반환: "moved" | "sold" | "rejected" | "none".
func drop_at(screen: Vector2, src: Dictionary) -> String:
	if _sell_zone.get_global_rect().has_point(screen):
		return "sold" if sell_slot(String(src.get("zone", "")), int(src.get("index", -1))) > 0 else "none"
	var dst: Dictionary = slot_at(screen)
	var dz: String = String(dst.get("zone", ""))
	if dz != ZONE_BOARD and dz != ZONE_BENCH:
		return "none"
	if dz == String(src.get("zone", "")) and int(dst.get("index", -1)) == int(src.get("index", -1)):
		return "none"
	return "moved" if try_move(String(src.get("zone", "")), int(src.get("index", -1)), dz, int(dst.get("index", -1))) else "rejected"


func shop_badge_text(uid: String) -> String:
	return "%d/%d" % [UnitPool.remaining(uid), UnitPool.bag_of(uid)]


## 상점 슬롯별 배지 문자열("" = 빈 칸).
func shop_badge_texts() -> Array:
	var out: Array = []
	for i in range(ShopLogic.SHOP_SLOTS):
		var raw: Variant = GameState.shop[i] if i < GameState.shop.size() else null
		out.append("" if raw == null else shop_badge_text(str(raw)))
	return out


func open_draft(payload: Dictionary) -> void:
	_draft.open(payload)
	_refresh_all()


## 분기 모달. route_ref를 생략하면 디렉터의 route(FR-A RouteGenerator 구조)를 그대로 쓴다.
func open_route(route_ref: Dictionary = {}) -> void:
	if not route_ref.is_empty():
		route = route_ref
	elif director != null and director.get("route") is Dictionary:
		route = director.get("route")
	_route_modal.open(route, director)


func track() -> RoundTrackHud:
	return _track


func draft_modal() -> DraftModal:
	return _draft


func route_modal() -> RouteModal:
	return _route_modal


func gift_panel() -> GiftPanel:
	return _gift


func synergy_hud() -> SynergyHUD:
	return _synergy


func shop_panel() -> ShopPanel:
	return _shop


func timer_text() -> String:
	return _timer_label.text


func button_text(which: String) -> String:
	match which:
		"reroll": return _reroll_btn.text
		"xp": return _xp_btn.text
		"lock": return _lock_btn.text
		"start": return _start_btn.text
		"pause": return _pause_btn.text
		"gift": return _gift_btn.text
	return ""


func press_button(which: String) -> void:
	match which:
		"reroll": _on_reroll()
		"xp": _on_xp()
		"lock": _on_lock()
		"start": start_battle(false)
		"pause": toggle_pause()
		"gift": _on_gift_toggle()


# ---------------------------------------------------------------- 입력: 드래그

func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventKey:
		var k := event as InputEventKey
		if k.pressed and not k.echo and k.keycode == KEY_SPACE and prep_active:
			toggle_pause()
			get_viewport().set_input_as_handled()
		return
	if not (event is InputEventMouseButton):
		return
	var mb := event as InputEventMouseButton
	if mb.button_index != MOUSE_BUTTON_LEFT or not mb.pressed:
		return
	if not _drag.is_empty() or not editable or _modal_open():
		return
	var slot: Dictionary = slot_at(mb.position)
	var zone: String = String(slot.get("zone", ""))
	if zone != ZONE_BOARD and zone != ZONE_BENCH:
		return
	if _unit_at(zone, int(slot.get("index", -1))) == null:
		return
	_drag = {"src": slot, "start": mb.position, "pos": mb.position, "active": false}


func _input(event: InputEvent) -> void:
	if _drag.is_empty():
		return
	if event is InputEventMouseMotion:
		var mm := event as InputEventMouseMotion
		_drag["pos"] = mm.position
		if not bool(_drag["active"]) and mm.position.distance_to(_drag["start"]) >= DRAG_THRESHOLD:
			_drag["active"] = true
			var src: Dictionary = _drag["src"]
			var inst: Variant = _unit_at(String(src["zone"]), int(src["index"]))
			var idict: Dictionary = inst if inst is Dictionary else {}
			_ghost.setup(String(idict.get("unit_id", "")), int(idict.get("star", 1)))
			_ghost.visible = not _view_draws_drag()
		if bool(_drag["active"]):
			_update_hover(mm.position)
	elif event is InputEventMouseButton:
		var mb := event as InputEventMouseButton
		if mb.button_index == MOUSE_BUTTON_LEFT and not mb.pressed:
			var result: String = "none"
			if bool(_drag["active"]):
				result = drop_at(mb.position, _drag["src"])
			last_drag_result = result
			_end_drag()


func _update_hover(pos: Vector2) -> void:
	_ghost.position = pos - _ghost.size * 0.5
	var src: Dictionary = _drag["src"]
	if _sell_zone.get_global_rect().has_point(pos):
		var inst: Variant = _unit_at(String(src["zone"]), int(src["index"]))
		var preview: int = GameState.sell_preview(String(src["zone"]) == ZONE_BOARD, int(src["index"]))
		_sell_zone.set_hot(true, preview)
		if view != null and view.has_method("highlight"):
			view.call("highlight", [], Color.TRANSPARENT)
		_ghost.set_preview_text("" if inst == null else "판매 +%d" % preview)
		return
	_sell_zone.set_hot(false, 0)
	_ghost.set_preview_text("")
	var dst: Dictionary = slot_at(pos)
	var dz: String = String(dst.get("zone", ""))
	if (dz == ZONE_BOARD or dz == ZONE_BENCH) and not (dz == String(src["zone"]) and int(dst["index"]) == int(src["index"])):
		if view != null and view.has_method("highlight"):
			view.call("highlight", [dst], LimbusTheme.GOLD)
	elif view != null and view.has_method("highlight"):
		view.call("highlight", [], Color.TRANSPARENT)


func _end_drag() -> void:
	_drag = {}
	_ghost.visible = false
	_sell_zone.set_hot(false, 0)
	if view != null and view.has_method("highlight"):
		view.call("highlight", [], Color.TRANSPARENT)


# ---------------------------------------------------------------- 내부: 타이머 / 모달

func _auto_start() -> void:
	prep_active = false
	start_battle(true)


func _view_draws_drag() -> bool:
	return view != null and view.has_method("drag_slot")


## 라운드 준비 시간: 디렉터의 현재 라운드 prep_sec, 없으면 PREP_SECONDS.
func _round_prep_seconds() -> float:
	if director != null and director.has_method("current"):
		var info: Variant = director.call("current")
		if info is Object and (info as Object).get("prep_sec") != null:
			var v: float = float((info as Object).get("prep_sec"))
			if v > 0.0:
				return v
	return PREP_SECONDS


func _modal_open() -> bool:
	return (_draft != null and _draft.visible) or (_route_modal != null and _route_modal.visible)


func _on_draft_picked(index: int, card: Dictionary) -> void:
	_flash("%s 선택" % _display_name(String(card.get("unit_id", ""))))
	draft_resolved.emit({"picked": index, "card": card.duplicate(true)})
	_refresh_all()


func _on_route_confirmed(result: Dictionary) -> void:
	_flash("분기 확정: %s" % RouteModal._ko_name(int(result.get("resolved_type", -1))))
	route_resolved.emit(result)
	_refresh_all()


# ---------------------------------------------------------------- 내부: 버튼 동작

func _on_reroll() -> void:
	if not ShopLogic.reroll():
		_flash("엔케팔린이 부족하다")
	_refresh_all()


func _on_xp() -> void:
	if GameState.xp_buy():
		_flash("버스 경험치 +4")
	else:
		_flash("엔케팔린이 부족하거나 최대 레벨이다")
	_refresh_all()


func _on_lock() -> void:
	var on: bool = GameState.toggle_shop_lock()
	_flash("상점 잠금" if on else "상점 잠금 해제")
	_refresh_all()


func _on_gift_toggle() -> void:
	_gift.visible = not _gift.visible
	_refresh_all()


func _on_purchased(uid: String) -> void:
	_flash("%s 영입 (벤치)" % _display_name(uid))
	_refresh_all()


func _on_gold_changed(_v: int) -> void:
	_refresh_all()


func _on_hp_changed(_v: int) -> void:
	_refresh_all()


# ---------------------------------------------------------------- 내부: 갱신

func _refresh_all() -> void:
	if _track == null:
		return
	_refresh_stats()
	_refresh_timer()
	_refresh_buttons()
	_refresh_enemy_panel()
	_badges.queue_redraw()
	if editable and view != null and view.has_method("show_prep"):
		view.call("show_prep", GameState.board, GameState.bench, enemy_setup)


func _refresh_stats() -> void:
	for c in _stats_box.get_children():
		_stats_box.remove_child(c)
		c.queue_free()
	var xp_need: int = GameState.xp_to_next_level(GameState.bus_level)
	var xp_txt: String = "XP %d / %d" % [GameState.bus_xp, xp_need] if xp_need > 0 else "XP MAX"
	_stats_box.add_child(LimbusWidgets.make_stat_chip("♥ 단테 HP", "%d / %d" % [GameState.dante_hp, GameState.dante_max_hp], LimbusTheme.HP_GREEN))
	_stats_box.add_child(LimbusWidgets.make_stat_chip("⟡ 엔케팔린", str(GameState.gold), LimbusTheme.ENCEPHALIN))
	_stats_box.add_child(LimbusWidgets.make_stat_chip("연승", str(GameState.win_streak), LimbusTheme.GOLD))
	_stats_box.add_child(LimbusWidgets.make_stat_chip("버스 Lv", "%d / %d" % [GameState.bus_level, MAX_BUS_LEVEL], LimbusTheme.MANA))
	_stats_box.add_child(LimbusTheme.make_label(xp_txt, 13, LimbusTheme.DIM))


func _refresh_timer() -> void:
	if _timer_label == null:
		return
	if not prep_active and not timer_enabled:
		_timer_label.text = "준비 PREP  (타이머 OFF)"
	elif not prep_active:
		_timer_label.text = "준비 PREP  --"
	else:
		_timer_label.text = "준비 %.1f초%s" % [seconds_left, "  (일시정지)" if paused else ""]
	_pause_btn.text = "재개 RESUME" if paused else "일시정지 PAUSE"
	_pause_btn.disabled = not prep_active


func _refresh_buttons() -> void:
	var free_n: int = GameState.free_rerolls
	var rc: int = GameState.reroll_cost()
	_reroll_btn.text = "리롤 무료 %d" % free_n if free_n > 0 else "리롤 REROLL (%d)" % rc
	_reroll_btn.disabled = free_n <= 0 and GameState.gold < rc
	_xp_btn.text = "경험치 XP (%d)" % GameState.XP_BUY_COST
	_xp_btn.disabled = GameState.bus_level >= MAX_BUS_LEVEL or GameState.gold < GameState.XP_BUY_COST
	_lock_btn.text = "잠금 해제 UNLOCK" if GameState.shop_locked else "상점 잠금 LOCK"
	_gift_btn.text = "← 적 편성" if _gift.visible else "기프트 GIFT (%d)" % GameState.owned_gifts.size()
	_start_btn.disabled = not editable


func _refresh_enemy_panel() -> void:
	if _enemy_box == null:
		return
	for c in _enemy_box.get_children():
		_enemy_box.remove_child(c)
		c.queue_free()
	_enemy_box.add_child(LimbusTheme.make_label("적 %d체 · ENEMY" % enemy_setup.size(), 14, LimbusTheme.CRIMSON))
	for e in enemy_setup:
		var ed: Dictionary = e
		var uid: String = String(ed.get("unit_id", ""))
		var d: UnitData = DataRegistry.get_unit(uid)
		var disp: String = d.display_name if d != null else uid
		var cost: int = d.cost if d != null else 0
		var stars: String = "★".repeat(clampi(int(ed.get("star", 1)), 1, 3))
		_enemy_box.add_child(LimbusTheme.make_label("%s %s  C%d" % [disp, stars, cost], 13, LimbusTheme.BONE))
	_enemy_panel.visible = not _gift.visible


func _flash(text: String) -> void:
	if _flash_label == null:
		return
	_flash_label.text = text
	_flash_label.modulate = Color(1, 1, 1, 1)
	var tw := create_tween()
	tw.tween_interval(1.6)
	tw.tween_property(_flash_label, "modulate:a", 0.0, 0.6)


# ---------------------------------------------------------------- 내부: 조회

func _unit_at(zone: String, idx: int) -> Variant:
	var arr: Array = GameState.board if zone == ZONE_BOARD else GameState.bench
	if zone != ZONE_BOARD and zone != ZONE_BENCH:
		return null
	if idx < 0 or idx >= arr.size():
		return null
	return arr[idx]


func _display_name(uid: String) -> String:
	var d: UnitData = DataRegistry.get_unit(uid)
	return d.display_name if d != null else uid


# ---------------------------------------------------------------- 구성

func _build() -> void:
	_track = RoundTrackHud.new()
	_track.position = RECT_TRACK_POS
	add_child(_track)

	_stats_box = HBoxContainer.new()
	_stats_box.position = RECT_STATS.position
	_stats_box.size = RECT_STATS.size
	_stats_box.add_theme_constant_override("separation", 10)
	_stats_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_stats_box)

	var timer_box := HBoxContainer.new()
	timer_box.position = RECT_TIMER.position
	timer_box.size = RECT_TIMER.size
	timer_box.add_theme_constant_override("separation", 8)
	timer_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(timer_box)
	_timer_label = LimbusTheme.make_label("", 13, LimbusTheme.GOLD)
	_timer_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	timer_box.add_child(_timer_label)
	_pause_btn = LimbusTheme.make_button("일시정지 PAUSE", LimbusTheme.GOLD)
	_pause_btn.custom_minimum_size = Vector2(118, 28)
	_pause_btn.pressed.connect(func() -> void: toggle_pause())
	timer_box.add_child(_pause_btn)

	_flash_label = LimbusTheme.make_label("", 15, LimbusTheme.GOLD)
	_flash_label.position = RECT_FLASH.position
	_flash_label.size = RECT_FLASH.size
	_flash_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_flash_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_flash_label)

	# 왼쪽: 시너지 패널
	var syn_panel := PanelContainer.new()
	syn_panel.position = RECT_SYN.position
	syn_panel.size = RECT_SYN.size
	syn_panel.add_theme_stylebox_override("panel", LimbusTheme.panel_style(LimbusTheme.GOLD, LimbusTheme.PANEL))
	add_child(syn_panel)
	var syn_scroll := ScrollContainer.new()
	syn_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	syn_panel.add_child(syn_scroll)
	_synergy = SynergyHUD.new()
	syn_scroll.add_child(_synergy)

	_sell_zone = SellZone.new()
	_sell_zone.position = RECT_SELL.position
	_sell_zone.size = RECT_SELL.size
	add_child(_sell_zone)

	var info_panel := PanelContainer.new()
	info_panel.position = RECT_INFO.position
	info_panel.size = RECT_INFO.size
	info_panel.add_theme_stylebox_override("panel", LimbusTheme.panel_style(LimbusTheme.DIM, LimbusTheme.PANEL))
	add_child(info_panel)
	_info_label = LimbusTheme.make_label("", 14, LimbusTheme.BONE)
	_info_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	info_panel.add_child(_info_label)

	# 오른쪽: 적 편성(기본) / 기프트 보관함(토글)
	_enemy_panel = PanelContainer.new()
	_enemy_panel.position = RECT_RIGHT.position
	_enemy_panel.size = RECT_RIGHT.size
	_enemy_panel.add_theme_stylebox_override("panel", LimbusTheme.panel_style(LimbusTheme.CRIMSON, LimbusTheme.PANEL))
	add_child(_enemy_panel)
	var enemy_scroll := ScrollContainer.new()
	enemy_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_enemy_panel.add_child(enemy_scroll)
	_enemy_box = VBoxContainer.new()
	_enemy_box.add_theme_constant_override("separation", 4)
	_enemy_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	enemy_scroll.add_child(_enemy_box)

	_gift = GiftPanel.new()
	_gift.position = RECT_GIFT.position
	_gift.size = RECT_GIFT.size
	_gift.visible = false
	add_child(_gift)

	# 상점 + 판매 배지 오버레이
	_shop = ShopPanel.new()
	_shop.CARD_SIZE = SHOP_CARD_SIZE
	_shop.position = RECT_SHOP.position
	_shop.custom_minimum_size = RECT_SHOP.size
	_shop.size = RECT_SHOP.size
	_shop.purchased.connect(_on_purchased)
	_shop.purchase_failed.connect(_flash)
	add_child(_shop)
	_badges = ShopBadges.new()
	_badges.position = RECT_SHOP.position
	_badges.size = RECT_SHOP.size
	_badges.controller = self
	add_child(_badges)

	# 우하단 버튼 블록
	var btns := VBoxContainer.new()
	btns.position = RECT_BUTTONS.position
	btns.size = RECT_BUTTONS.size
	btns.add_theme_constant_override("separation", 6)
	add_child(btns)
	var row1 := HBoxContainer.new()
	row1.add_theme_constant_override("separation", 6)
	btns.add_child(row1)
	_reroll_btn = _mk_button(row1, LimbusTheme.GOLD, _on_reroll)
	_xp_btn = _mk_button(row1, LimbusTheme.GOLD, _on_xp)
	var row2 := HBoxContainer.new()
	row2.add_theme_constant_override("separation", 6)
	btns.add_child(row2)
	_lock_btn = _mk_button(row2, LimbusTheme.SP_BLUE, _on_lock)
	_gift_btn = _mk_button(row2, LimbusTheme.GOLD, _on_gift_toggle)
	_start_btn = LimbusTheme.make_button("전투 개시 BATTLE", LimbusTheme.CRIMSON)
	_start_btn.pressed.connect(func() -> void: start_battle(false))
	btns.add_child(_start_btn)

	_ghost = DragGhost.new()
	_ghost.visible = false
	add_child(_ghost)

	_draft = DraftModal.new()
	_draft.picked.connect(_on_draft_picked)
	add_child(_draft)
	_route_modal = RouteModal.new()
	_route_modal.confirmed.connect(_on_route_confirmed)
	add_child(_route_modal)


func _mk_button(row: HBoxContainer, accent: Color, cb: Callable) -> Button:
	var b := LimbusTheme.make_button("", accent)
	b.custom_minimum_size = Vector2(0, 34)
	b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	b.pressed.connect(cb)
	row.add_child(b)
	return b


# ---------------------------------------------------------------- 보조 노드

## 매직 넘버 없이 칸 강조/판매 영역 표시용 Control.
class SellZone extends Control:
	var hot: bool = false
	var preview: int = 0

	func _init() -> void:
		mouse_filter = Control.MOUSE_FILTER_IGNORE

	func set_hot(on: bool, value: int) -> void:
		if hot == on and preview == value:
			return
		hot = on
		preview = value
		queue_redraw()

	func _draw() -> void:
		var r := Rect2(Vector2.ZERO, size)
		var fill: Color = Color(0.45, 0.03, 0.06) if hot else Color(0.22, 0.02, 0.04)
		LimbusTheme.draw_slanted_rect(self, r, fill, LimbusTheme.CRIMSON, 8.0)
		var txt: String = "판매 +%d · SELL" % preview if hot else "판매 · SELL (여기로 끌기)"
		draw_string(get_theme_default_font(), Vector2(0, size.y * 0.5 + 5), txt, HORIZONTAL_ALIGNMENT_CENTER, size.x, 13, LimbusTheme.BONE)


## 드래그 중 커서를 따라가는 유닛 카드.
class DragGhost extends Control:
	var uid: String = ""
	var star: int = 1
	var preview_text: String = ""

	func _init() -> void:
		mouse_filter = Control.MOUSE_FILTER_IGNORE
		size = Vector2(84, 104)

	func setup(unit_id: String, s: int) -> void:
		uid = unit_id
		star = s
		queue_redraw()

	func set_preview_text(t: String) -> void:
		preview_text = t
		queue_redraw()

	func _draw() -> void:
		var d: UnitData = DataRegistry.get_unit(uid)
		var col: Color = d.placeholder_color if d != null else Color("#666666")
		var disp: String = d.display_name if d != null else uid
		var font: Font = get_theme_default_font()
		LimbusTheme.draw_slanted_rect(self, Rect2(Vector2.ZERO, size), LimbusTheme.PANEL, LimbusTheme.GOLD, 8.0)
		LimbusTheme.draw_slanted_rect(self, Rect2(Vector2(6, 6), Vector2(size.x - 12, size.y * 0.5)), col.darkened(0.4), col, 6.0)
		draw_string(font, Vector2(0, size.y * 0.44), disp.substr(0, 1), HORIZONTAL_ALIGNMENT_CENTER, size.x, 26, col.lightened(0.35))
		draw_string(font, Vector2(0, size.y - 22), disp, HORIZONTAL_ALIGNMENT_CENTER, size.x, 12, LimbusTheme.BONE)
		draw_string(font, Vector2(0, size.y - 6), "★".repeat(clampi(star, 1, 3)), HORIZONTAL_ALIGNMENT_CENTER, size.x, 12, LimbusTheme.GOLD)
		if preview_text != "":
			draw_string(font, Vector2(-40, -6), preview_text, HORIZONTAL_ALIGNMENT_CENTER, size.x + 80, 14, LimbusTheme.GOLD)


## 상점 카드 위 "남은/BAG" 배지. ShopPanel의 ShopCard(unit_id 속성)를 읽어 그린다.
class ShopBadges extends Control:
	var controller: ArenaPrepController = null

	func _init() -> void:
		mouse_filter = Control.MOUSE_FILTER_IGNORE

	func _draw() -> void:
		if controller == null or controller._shop == null:
			return
		var font: Font = get_theme_default_font()
		for card in controller._shop.get_children():
			var uid: String = String(card.get("unit_id")) if card.get("unit_id") != null else ""
			if uid == "":
				continue
			var p: Vector2 = (card as Control).position
			var w: float = (card as Control).size.x
			var txt: String = controller.shop_badge_text(uid)
			draw_string(font, p + Vector2(0, 16), txt, HORIZONTAL_ALIGNMENT_RIGHT, w - 8.0, 12, LimbusTheme.GOLD)
