extends Node
## FR-D 아레나 준비·선택 UI 수용 테스트 (헤드리스). FORMAT_REDESIGN §5.5 WP-D ①~⑥ + 보조 항목.
## 실행: godot --headless --path <repo> res://scripts/dev/test_arena_prep.tscn
## 3D 뷰는 MockBoardView(§2.7 시그니처), 디렉터는 실제 RoundDirector(FR-A)를 쓴다(있으면).
## 입력은 Viewport.push_input 으로 주입한 실제 마우스 이벤트(press → motion → release).
## 종료 코드: 실패가 없으면 0, 있으면 1.

var _passes: int = 0
var _fails: int = 0
var _ctrl: ArenaPrepController = null
var _view: MockBoardView = null
var _dir: MockRoundDirector = null
var _host: CanvasLayer = null
var _real: bool = false
var _shots_dir: String = ""


func _ready() -> void:
	for a in OS.get_cmdline_user_args():
		if a == "--real":
			_real = true
		elif a.begins_with("--shots="):
			_shots_dir = a.substr(8)
			_real = true
	call_deferred("_run")


func check(cond: bool, msg: String) -> void:
	if cond:
		_passes += 1
		print("  PASS  %s" % msg)
	else:
		_fails += 1
		print("  FAIL  %s" % msg)


func _run() -> void:
	await get_tree().process_frame
	print("== arena prep test start")
	await _setup_scene()
	await _test_drag_bench_to_board()
	await _test_board_cap_rejects()
	await _test_sell_zone_refund()
	await _test_timer_autostart()
	await _test_timer_disabled()
	await _test_pause()
	await _test_shop_lock_one_round()
	await _test_shop_badges()
	await _test_round_track()
	await _test_draft_modal()
	await _test_route_modal_lanes()
	await _test_route_modal_apply()
	await _test_route_with_real_director()
	await _test_start_button_payload()
	if _real:
		await _real_view_section()
	print("== arena prep test: %d pass, %d fail" % [_passes, _fails])
	get_tree().quit(1 if _fails > 0 else 0)


# ---------------------------------------------------------------- 장면 / 상태

func _setup_scene() -> void:
	_view = MockBoardView.new()
	add_child(_view)
	_dir = MockRoundDirector.new()
	add_child(_dir)
	_host = CanvasLayer.new()
	add_child(_host)
	_ctrl = ArenaPrepController.new()
	_host.add_child(_ctrl)
	_ctrl.bind_view(_view)
	_ctrl.bind_director(_dir)
	_ctrl.set_process(false)
	await get_tree().process_frame


## 새 런 + 준비 단계 진입(편집 허용, 타이머 30 s). 디렉터 기록 초기화.
func _fresh(gold: int = 50) -> void:
	GameState.new_run()
	GameState.gold = gold
	_dir.ready_calls = 0
	_dir.choices.clear()
	_ctrl.timer_enabled = true
	_ctrl.set_round_info("1-2", RoundTrackHud.TYPE_CREEP)
	_ctrl.set_enemy_setup([])
	_ctrl.begin_prep(30.0)


func _pool_id(i: int) -> String:
	var ids: Array[String] = UnitPool.pool_ids()
	return ids[i % ids.size()]


## 논리 좌표(1280x720) → 주입 좌표. --headless 는 뷰포트가 64x64·스케일 0.05라서 역스케일이 필요하다(xvfb는 1.0).
func _inject(pos: Vector2) -> Vector2:
	var k: float = get_viewport().get_final_transform().x.x
	return pos * k if k > 0.0 else pos


func _push_button(pressed: bool, pos: Vector2) -> void:
	var ev := InputEventMouseButton.new()
	ev.button_index = MOUSE_BUTTON_LEFT
	ev.pressed = pressed
	ev.position = _inject(pos)
	ev.global_position = _inject(pos)
	ev.button_mask = MOUSE_BUTTON_MASK_LEFT if pressed else 0
	get_viewport().push_input(ev)


func _push_motion(pos: Vector2) -> void:
	var ev := InputEventMouseMotion.new()
	ev.position = _inject(pos)
	ev.global_position = _inject(pos)
	ev.button_mask = MOUSE_BUTTON_MASK_LEFT
	get_viewport().push_input(ev)


## 실제 마우스 드래그 주입: press(from) → 중간 motion → motion(to) → release(to).
func _drag(from: Vector2, to: Vector2) -> void:
	_push_button(true, from)
	_push_motion(from.lerp(to, 0.5))
	_push_motion(to)
	await get_tree().process_frame
	_push_button(false, to)
	await get_tree().process_frame


func _board_count() -> int:
	return GameState.count_board_units()


func _bench_count() -> int:
	var n := 0
	for u in GameState.bench:
		if u != null:
			n += 1
	return n


# ---------------------------------------------------------------- ① 드래그 (WP-D ①②)

func _test_drag_bench_to_board() -> void:
	print("-- drag bench -> board (injected mouse events)")
	_fresh()
	GameState.add_unit_to_bench(_pool_id(0), 1)
	await get_tree().process_frame
	var from: Vector2 = _view.slot_to_screen("bench", 0)
	var to: Vector2 = _view.slot_to_screen("board", 5)
	check(_view.screen_to_slot(from).get("zone") == "bench", "mock: bench slot 0 is hit-tested as bench")
	check(_view.screen_to_slot(to).get("zone") == "board" and int(_view.screen_to_slot(to).get("index")) == 5, "mock: board index 5 is hit-tested as board 5")
	await _drag(from, to)
	check(GameState.board[5] != null and GameState.bench[0] == null, "drag bench->board updates GameState.board/bench")
	check(_ctrl.last_drag_result == "moved", "drop result is 'moved'")


func _test_board_cap_rejects() -> void:
	print("-- board cap rejects extra drop (WP-D ②)")
	_fresh()
	GameState.bus_level = 3
	for i in range(4):
		GameState.add_unit_to_bench(_pool_id(i), 1)
	await get_tree().process_frame
	for i in range(3):
		await _drag(_view.slot_to_screen("bench", _first_bench()), _view.slot_to_screen("board", i))
	check(_board_count() == 3, "three units placed on the board (level 3 cap)")
	var before: int = _board_count()
	await _drag(_view.slot_to_screen("bench", _first_bench()), _view.slot_to_screen("board", 3))
	check(_board_count() == before and GameState.board[3] == null, "4th drop into board is rejected at cap")
	check(_ctrl.last_drag_result == "rejected", "rejected drop reports 'rejected'")


# ---------------------------------------------------------------- ③ 판매 영역 (WP-D ③)

func _test_sell_zone_refund() -> void:
	print("-- sell zone drop sells with refund (WP-D ③)")
	_fresh(10)
	GameState.add_unit_to_bench(_pool_id(0), 1)
	await get_tree().process_frame
	await _drag(_view.slot_to_screen("bench", 0), _view.slot_to_screen("board", 0))
	var refund: int = GameState.sell_preview(true, 0)
	var gold0: int = GameState.gold
	check(refund >= 1, "sell preview for a 1-star unit is positive (%d)" % refund)
	var zone_c: Vector2 = _ctrl.sell_zone_rect().get_center()
	await _drag(_view.slot_to_screen("board", 0), zone_c)
	check(GameState.board[0] == null, "sell zone drop empties the board slot")
	check(GameState.gold == gold0 + refund, "sell zone drop refunds %d gold (gold %d -> %d)" % [refund, gold0, GameState.gold])
	check(_ctrl.last_drag_result == "sold", "drop result is 'sold'")


# ---------------------------------------------------------------- ④ 타이머 (WP-D ④)

func _test_timer_autostart() -> void:
	print("-- 30 s prep timer auto-starts battle (WP-D ④)")
	_fresh(10)
	GameState.add_unit_to_bench(_pool_id(1), 1)
	GameState.move_unit("bench", _first_bench(), "board", 0)
	var started: Array = []
	_ctrl.battle_started.connect(func(auto: bool) -> void: started.append(auto))
	check(is_equal_approx(_ctrl.seconds_left, 30.0), "timer starts at 30 s")
	for i in range(59):
		_ctrl.tick(0.5)
	check(is_equal_approx(_ctrl.seconds_left, 0.5), "after 29.5 s the timer shows 0.5 s left (%.2f)" % _ctrl.seconds_left)
	check(_dir.ready_calls == 0 and started.is_empty(), "no battle before the timer expires")
	_ctrl.tick(0.5)
	check(_dir.ready_calls == 1, "timer expiry calls RoundDirector.ready_up() once")
	check(started.size() == 1 and bool(started[0]), "battle_started emitted with auto = true")
	check(not _ctrl.prep_active, "timer stops after auto-start")
	_ctrl.tick(5.0)
	check(_dir.ready_calls == 1, "no second ready_up after the timer stopped")


func _test_timer_disabled() -> void:
	print("-- timer OFF (relaxed mode) never auto-starts")
	_fresh(10)
	_ctrl.timer_enabled = false
	_ctrl.begin_prep(30.0)
	_ctrl.tick(100.0)
	check(_dir.ready_calls == 0, "timer OFF: ready_up not called after 100 s")
	_ctrl.timer_enabled = true


func _first_bench() -> int:
	for i in range(GameState.bench.size()):
		if GameState.bench[i] != null:
			return i
	return -1


func _test_pause() -> void:
	print("-- pause stops the countdown (WP-D ④)")
	_fresh()
	GameState.add_unit_to_bench(_pool_id(2), 1)
	GameState.move_unit("bench", _first_bench(), "board", 1)
	_ctrl.begin_prep(30.0)
	_ctrl.tick(4.0)
	check(is_equal_approx(_ctrl.seconds_left, 26.0), "4 s elapsed -> 26 s")
	check(_ctrl.toggle_pause() == true and _ctrl.is_paused(), "toggle_pause turns pause on")
	_ctrl.tick(10.0)
	check(is_equal_approx(_ctrl.seconds_left, 26.0), "paused: countdown frozen at 26 s after 10 s")
	check(_dir.ready_calls == 0, "paused: no auto battle")
	_ctrl.toggle_pause()
	_ctrl.tick(6.0)
	check(is_equal_approx(_ctrl.seconds_left, 20.0), "resumed: countdown continues (20 s)")
	_ctrl.press_button("pause")
	check(_ctrl.is_paused(), "pause button press (controller API) pauses")
	_ctrl.press_button("pause")
	check(not _ctrl.is_paused(), "pause button press again resumes")
	_ctrl.end_prep()


# ---------------------------------------------------------------- 상점 잠금 / 배지 (TFT_APPLICATION §2.1, §2.2)

func _test_shop_lock_one_round() -> void:
	print("-- shop lock persists exactly one round")
	_fresh()
	ShopLogic.roll_shop(GameState.bus_level)
	var shop_before: Array = GameState.shop.duplicate()
	_ctrl.press_button("lock")
	check(GameState.shop_locked, "lock button sets shop_locked")
	_ctrl.press_button("reroll")
	check(GameState.shop_locked, "manual reroll keeps the lock")
	shop_before = GameState.shop.duplicate()
	_ctrl.begin_prep(30.0)
	check(GameState.shop == shop_before, "locked shop is kept at the next round start")
	check(not GameState.shop_locked, "lock is consumed after one kept round")
	_ctrl.end_prep()


func _test_shop_badges() -> void:
	print("-- shop cards show remaining/BAG (WP-D shop badge)")
	_fresh()
	ShopLogic.roll_shop(GameState.bus_level)
	var texts: Array = _ctrl.shop_badge_texts()
	check(texts.size() == ShopLogic.SHOP_SLOTS, "one badge per shop slot")
	var ok := true
	var re := RegEx.new()
	re.compile("^\\d+/\\d+$")
	for i in range(ShopLogic.SHOP_SLOTS):
		var raw: Variant = GameState.shop[i]
		if raw == null:
			continue
		var uid: String = str(raw)
		var expect: String = "%d/%d" % [UnitPool.remaining(uid), UnitPool.bag_of(uid)]
		if texts[i] != expect or re.search(String(texts[i])) == null:
			ok = false
	check(ok, "badges equal UnitPool.remaining / bag_of")
	# 구매하면 같은 유닛의 남은 수가 1 줄어야 한다
	var idx := -1
	for i in range(ShopLogic.SHOP_SLOTS):
		if GameState.shop[i] != null:
			idx = i
			break
	if idx >= 0:
		var uid2: String = str(GameState.shop[idx])
		var before_rem: int = UnitPool.remaining(uid2)
		var bought: bool = ShopLogic.buy(idx)
		# 상점 카드가 벤치로 옮겨질 뿐이므로 remaining(상점+보유 점유)은 그대로여야 한다
		check(bought and UnitPool.remaining(uid2) == before_rem, "purchase moves the shop copy to the bench (remaining unchanged: %d)" % before_rem)


# ---------------------------------------------------------------- 라운드 트랙 (WP-D 라운드 트랙)

func _test_round_track() -> void:
	print("-- round track shows 25 entries with the current one highlighted")
	var sched: Array = RoundSchedule.build_run()
	_ctrl.set_track(sched, 10)
	var tr: RoundTrackHud = _ctrl.track()
	check(tr.entry_count() == 25, "25 entries on the track (got %d)" % tr.entry_count())
	check(tr.current_index() == 10, "index 10 is highlighted as current")
	check(tr.current_label() == String((sched[10] as RoundInfo).label), "current label matches the schedule entry (%s)" % tr.current_label())
	check(tr.entry_label(0) == "1-1" and tr.entry_label(24) == "3-8", "track spans 1-1 .. 3-8")
	var vs := 0
	var boss := 0
	var flex := 0
	var creep := 0
	for i in range(tr.entry_count()):
		match tr.entry_type(i):
			RoundTrackHud.TYPE_VS: vs += 1
			RoundTrackHud.TYPE_BOSS: boss += 1
			RoundTrackHud.TYPE_FLEX: flex += 1
			RoundTrackHud.TYPE_CREEP: creep += 1
	check(vs == 11 and boss == 3 and flex == 5 and creep == 3, "composition VS 11 / BOSS 3 / FLEX 5 / CREEP 3 (got %d/%d/%d/%d)" % [vs, boss, flex, creep])
	var tags := {}
	for t in [RoundTrackHud.TYPE_CREEP, RoundTrackHud.TYPE_VS, RoundTrackHud.TYPE_BOSS, RoundTrackHud.TYPE_FLEX]:
		tags[RoundTrackHud.tag_for_type(t)] = true
	check(tags.size() == 4, "creep / VS / boss / FLEX icons have distinct tags")
	check(tr.entry_rect(24).position.x + tr.entry_rect(24).size.x <= 1252.0, "track fits the 1280 px layout")
	check(tr.entry_rect(9).position.x - tr.entry_rect(8).position.x > RoundTrackHud.ENTRY_W + RoundTrackHud.GAP, "stage gap between 1-9 and 2-1")
	_ctrl.set_track(sched, 0)
	check(_ctrl.track().current_index() == 0, "current index can move back to 0")


# ---------------------------------------------------------------- 드래프트 (WP-D ⑤)

func _test_draft_modal() -> void:
	print("-- draft modal picks 1 of N, adds unit and gift (WP-D ⑤)")
	_fresh()
	var cards: Array = DraftModal.make_cards("opening", 4242)
	check(cards.size() >= 1 and cards.size() <= 5, "opening draft builds up to 5 cards (got %d)" % cards.size())
	_ctrl.open_draft({"kind": "opening", "cards": cards})
	var dm: DraftModal = _ctrl.draft_modal()
	check(dm.visible and dm.card_count() == cards.size(), "draft modal visible with %d cards" % dm.card_count())
	var bench0: int = _bench_count()
	var pick_i: int = mini(2, cards.size() - 1)
	var picked: Array = []
	_ctrl.draft_resolved.connect(func(r: Dictionary) -> void: picked.append(r))
	check(dm.pick(pick_i), "pick(%d) succeeds" % pick_i)
	check(not dm.pick(0), "second pick is refused (one pick per draft)")
	check(_bench_count() == bench0 + 1, "picked unit added to bench")
	var gift_id: String = String(cards[pick_i].get("gift_id", ""))
	if gift_id != "":
		check(GameState.owned_gifts.has(gift_id), "picked gift stored in the gift box")
	check(_dir.choices.size() == 1 and String((_dir.choices[0] as Dictionary).get("kind", "")) == "opening", "RoundDirector.report_choice received the opening result")
	check(picked.size() == 1 and int(picked[0].get("picked", -1)) == pick_i, "draft_resolved emitted with the picked index")
	check(not dm.visible, "modal closes after the pick")


# ---------------------------------------------------------------- 분기 모달 (WP-D ⑥)

func _route_fixture(seed_value: int) -> Dictionary:
	var r: Dictionary = RouteGenerator.generate(seed_value)
	RouteGenerator.on_floor_start(r, 1)
	return r


func _test_route_modal_lanes() -> void:
	print("-- route modal lane choices (|delta| <= 1, jump |delta| <= 2)")
	var r: Dictionary = _route_fixture(777)
	r["lane"] = 0
	r["jump_ready"] = false
	var rm: RouteModal = _ctrl.route_modal()
	rm.open(r, _dir)
	check(rm.lane_choices() == [0, 1], "from lane 0 without jump: [0, 1] (got %s)" % str(rm.lane_choices()))
	r["jump_ready"] = true
	rm.open(r, _dir)
	check(rm.lane_choices() == [0, 1, 2], "from lane 0 with jump ready: [0, 1, 2]")
	r["jump_ready"] = false
	rm.open(r, _dir)
	check(not rm.select_lane(2), "unreachable lane 2 is refused")
	check(rm.select_lane(1), "reachable lane 1 is selectable")
	rm.close()


func _test_route_modal_apply() -> void:
	print("-- route modal applies replace / jump through RouteGenerator and reports to the director")
	_dir.choices.clear()
	var r: Dictionary = _route_fixture(777)
	r["lane"] = 1
	r["shards"] = 2
	r["jump_ready"] = false
	var rm: RouteModal = _ctrl.route_modal()
	rm.open(r, _dir)
	var cands: Array = rm.replace_candidates()
	check(cands.size() >= 1, "replace candidates exist (future FLEX slots)")
	var target: int = int(cands[0])
	check(rm.set_replace(target, RoundTrackHud.TYPE_ELITE), "replace target set to ELITE")
	check(rm.select_lane(2), "lane 2 selected (|delta| 1 from lane 1)")
	rm.set_jump(true)
	var got: Array = []
	rm.confirmed.connect(func(res: Dictionary) -> void: got.append(res))
	check(rm.confirm(), "confirm succeeds with 2 shards for replace + jump")
	check(int(r["shards"]) == 0, "two shards spent (2 -> 0)")
	check(bool((r["slots"][target] as Dictionary).get("replaced", false)), "target slot marked replaced")
	check(bool(r["jump_ready"]), "jump_ready set for the next FLEX")
	check(_dir.choices.size() == 1 and int((_dir.choices[0] as Dictionary).get("lane", -1)) == 2, "director received {lane: 2}")
	check(got.size() == 1 and int(got[0].get("lane", -1)) == 2 and not rm.visible, "confirmed emitted, modal closed")

	# 조각 부족: 확정 거부, 상태 불변
	var r2: Dictionary = _route_fixture(778)
	r2["lane"] = 1
	r2["shards"] = 0
	rm.open(r2, _dir)
	rm.select_lane(1)
	rm.set_jump(true)
	var n_before: int = _dir.choices.size()
	check(not rm.confirm(), "confirm refused when shards are insufficient")
	check(int(r2["shards"]) == 0 and _dir.choices.size() == n_before, "refused confirm changes nothing")
	rm.close()


## 실제 FR-A RoundDirector로 1-6(FLEX) 해소: 모달 확정 → 디렉터 상태 전이.
func _test_route_with_real_director() -> void:
	print("-- route modal with the real RoundDirector (FLEX 1-6)")
	var d := RoundDirector.new()
	add_child(d)
	d.start_run(9090, 7)
	d.cursor = 5
	var info: RoundInfo = d.current()
	check(info != null and info.label == "1-6" and info.type == RoundTypes.RoundType.FLEX, "cursor 5 is FLEX 1-6")
	d.begin_round()
	check(d.phase == RoundTypes.Phase.CHOICE, "FLEX enters CHOICE")
	var rm: RouteModal = _ctrl.route_modal()
	rm.open(d.route, d)
	var choices: Array = rm.lane_choices()
	check(choices.size() >= 2, "real route offers at least 2 lanes (%s)" % str(choices))
	check(rm.select_lane(int(choices[0])), "select first available lane")
	check(rm.confirm(), "confirm through the director")
	check(d.phase in [RoundTypes.Phase.PREP, RoundTypes.Phase.CHOICE, RoundTypes.Phase.COMBAT], "director advanced past FLEX lane choice (phase %s)" % RoundTypes.phase_name(d.phase))
	check(int(d.route.get("cursor", -1)) == 1, "route cursor advanced to 1 by the director")
	d.queue_free()


# ---------------------------------------------------------------- 전투 개시 페이로드

func _test_start_button_payload() -> void:
	print("-- start button emits player setup and calls ready_up")
	GameState.new_run()
	GameState.gold = 50
	_ctrl.begin_prep(30.0)
	GameState.add_unit_to_bench(_pool_id(3), 1)
	GameState.move_unit("bench", _first_bench(), "board", 2)
	_ctrl.set_enemy_setup([{"unit_id": _pool_id(0), "star": 1, "gifts": [], "cell": Vector2i(4, 0)}])
	var got: Array = []
	_ctrl.battle_requested.connect(func(ps: Array, es: Array) -> void: got.append([ps, es]))
	_ctrl.press_button("start")
	check(got.size() == 1, "battle_requested emitted once")
	if got.size() == 1:
		var ps: Array = got[0][0]
		var es: Array = got[0][1]
		check(ps.size() >= 1 and Vector2i(ps[0]["cell"]) == Vector2i(2, 0), "player setup entry carries the board cell (2,0)")
		check(es.size() == 1, "enemy setup forwarded")
	check(_dir.ready_calls == 1, "ready_up called on the director")
	check(not _ctrl.editable, "editing is locked once the battle starts")


# ---------------------------------------------------------------- 실제 3D 뷰(FR-C Arena3D) 구간: xvfb 전용

func _real_view_section() -> void:
	print("-- real BoardView3D (FR-C Arena3D) section")
	_ctrl.visible = false
	var arena := Arena3D.new()
	add_child(arena)
	await get_tree().process_frame
	await get_tree().process_frame
	var ctrl2 := ArenaPrepController.new()
	arena.hud.add_child(ctrl2)
	ctrl2.bind_view(arena.board_view)
	ctrl2.bind_director(_dir)
	ctrl2.set_process(false)
	await get_tree().process_frame
	var view: BoardView3D = arena.board_view

	GameState.new_run()
	GameState.gold = 40
	ctrl2.set_track(RoundSchedule.build_run(), 1)
	ctrl2.set_round_info("1-2", RoundTrackHud.TYPE_CREEP)
	ctrl2.set_enemy_setup([
		{"unit_id": _pool_id(5), "star": 1, "gifts": [], "cell": Vector2i(4, 1)},
		{"unit_id": _pool_id(6), "star": 1, "gifts": [], "cell": Vector2i(5, 2)},
	])
	for i in range(3):
		GameState.add_unit_to_bench(_pool_id(i), 1)
	GameState.move_unit("bench", 0, "board", 0)
	ctrl2.begin_prep(30.0)
	await get_tree().process_frame
	await get_tree().process_frame

	var rt_ok := true
	for i in range(BoardLayout.BENCH_SIZE):
		var sl: Dictionary = view.screen_to_slot(view.slot_to_screen("bench", i))
		if String(sl.get("zone", "")) != "bench" or int(sl.get("index", -1)) != i:
			rt_ok = false
	check(rt_ok, "real view: bench slot centers round-trip through screen_to_slot")
	rt_ok = true
	for i in range(16):
		var c: Vector2i = BoardLayout.board_index_to_cell(i)
		if c.x >= BoardLayout.ALLY_COLS:
			continue
		var sl2: Dictionary = view.screen_to_slot(view.slot_to_screen("board", i))
		if String(sl2.get("zone", "")) != "board" or int(sl2.get("index", -1)) != i:
			rt_ok = false
	check(rt_ok, "real view: ally board cell centers round-trip through screen_to_slot")

	await _save_shot("prep_01_start.png")
	var from: Vector2 = view.slot_to_screen("bench", _first_bench())
	await _drag(from, view.slot_to_screen("board", 6))
	check(GameState.board[6] != null, "real view: drag bench -> board (6) through BoardView3D")

	var refund: int = GameState.sell_preview(true, 0)
	var gold0: int = GameState.gold
	await _drag(view.slot_to_screen("board", 0), ctrl2.sell_zone_rect().get_center())
	check(GameState.board[0] == null and GameState.gold == gold0 + refund, "real view: sell zone drop refunds %d" % refund)
	await _save_shot("prep_02_after_drag.png")

	ctrl2.open_draft({"kind": "carousel", "cards": DraftModal.make_cards("carousel", 99)})
	await get_tree().process_frame
	await _save_shot("prep_03_draft.png")
	ctrl2.draft_modal().pick(0)
	await get_tree().process_frame

	GameState.gold = 40
	GameState.add_unit_to_bench(_pool_id(8), 1)
	var rd := RoundDirector.new()
	add_child(rd)
	rd.start_run(4321, 7)
	rd.cursor = 5
	rd.begin_round()
	ctrl2.bind_director(rd)
	ctrl2.open_route()
	await get_tree().process_frame
	await _save_shot("prep_04_route.png")
	ctrl2.route_modal().close()
	ctrl2.route_modal().visible = false
	rd.queue_free()

	ctrl2.set_paused(false)
	ctrl2.press_button("gift")
	ctrl2.begin_prep(30.0)
	await get_tree().process_frame
	await _save_shot("prep_05_gift_tab.png")
	ctrl2.press_button("gift")
	await get_tree().process_frame
	await _save_shot("prep_06_prep_final.png")


func _save_shot(file_name: String) -> void:
	if _shots_dir == "":
		return
	await RenderingServer.frame_post_draw
	DirAccess.make_dir_recursive_absolute(_shots_dir)
	var img: Image = get_viewport().get_texture().get_image()
	var path: String = _shots_dir.path_join(file_name)
	var err: int = img.save_png(path)
	check(err == OK, "screenshot saved: %s" % path)
