extends Node
## FR-C M1 수직 슬라이스(docs/FORMAT_REDESIGN.md §5.4). 실제 게임 코드만 쓴다: GameState · Arena3D(BoardView3D · UnitView3D · HudOverlay) · BattleBoard(숨김).
## 흐름
##   1) 준비: 기울어진 3D 보드, 아군 2명 보드 + 벤치 2명, 적 사냥개 2 미리보기
##   2) 드래그: 벤치 → 보드 (화면 좌표로 마우스 이벤트를 주입, BoardView3D.slot_to_screen 좌표 사용)
##   3) 크립 전투(사냥개 ×2, 3배속): 중간 · 종료
##   4) VS 전투(스킨 있는 페르소나 4 vs 4, 1배속): 중간 · 합(교전 쌍) · 종료
## 실행:
##   xvfb-run -a -s "-screen 0 1280x720x24" godot --rendering-driver opengl3 --path <repo> res://scripts/dev/arena_slice.tscn -- --out=<dir>
## 옵션(-- 뒤): --out=<절대 경로>(PNG 저장), --timeout=<초>(워치독, 종료 코드 2), --seed=<정수>,
##   --movie-clip=<초>(VS 전투만 그리고 그 길이만큼 돌린 뒤 종료: 영상용), --no-shots.
## 종료 코드: 정상 0, 워치독 2, 드래그 검증 실패 1.

const DEFAULT_OUT := "user://shots"
const CAPTION_FONT := ["WenQuanYi Zen Hei", "Unifont", "Noto Sans CJK KR", "Malgun Gothic"]
const CREEP_ENEMIES := [
	{"unit_id": "monster_hound", "star": 1, "cell": Vector2i(5, 1)},
	{"unit_id": "monster_hound", "star": 1, "cell": Vector2i(6, 2)},
]
const VS_ALLIES := [
	{"unit_id": "liu_gregor", "star": 1, "cell": Vector2i(0, 1)},
	{"unit_id": "gregor_priest", "star": 2, "cell": Vector2i(2, 0)},
	{"unit_id": "lcb_gregor", "star": 1, "cell": Vector2i(1, 2)},
	{"unit_id": "zwei_gregor", "star": 1, "cell": Vector2i(3, 2)},
]
const VS_ENEMIES := [
	{"unit_id": "monster_g_chief_gregor", "star": 1, "cell": Vector2i(5, 1)},
	{"unit_id": "monster_night_awl_capitano_gregor", "star": 1, "cell": Vector2i(6, 2)},
	{"unit_id": "monster_ryogopa_assistant_gregor", "star": 1, "cell": Vector2i(4, 0)},
	{"unit_id": "edgar_heir_gregor", "star": 1, "cell": Vector2i(7, 1)},
]
const CREEP_SPEED := 3.0
const VS_SPEED := 1.0
const DRAG_STEPS := 24
const DRAG_BOARD_INDEX := 10          ## 드롭 칸: 아군 (col 2, row 2)

var _out := DEFAULT_OUT
var _timeout := 420.0
var _seed := 20260101
var _shots := true
var _clip := 0.0
var _arena: Arena3D = null
var _cap_title: Label = null
var _cap_sub: Label = null
var _drag_src: Dictionary = {}
var _drag_failed := false
var _drag_bench_index := -1
var _enemies_preview: Array = []
var _shot_count := 0


func _ready() -> void:
	_parse_args()
	var f := SystemFont.new()
	f.font_names = PackedStringArray(CAPTION_FONT)
	ThemeDB.fallback_font = f
	RenderingServer.set_default_clear_color(LimbusTheme.BG)
	get_tree().create_timer(_timeout, true, false, true).timeout.connect(func():
		print("WATCHDOG timeout after %.0fs, quitting" % _timeout)
		get_tree().quit(2))
	_arena = Arena3D.new()
	_arena.name = "Arena"
	add_child(_arena)
	_arena.board_view.slot_pressed.connect(_on_slot_pressed)
	_arena.board_view.slot_released.connect(_on_slot_released)
	_make_captions()
	call_deferred("_run")


func _parse_args() -> void:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--out="):
			_out = a.substr(6)
		elif a.begins_with("--timeout="):
			_timeout = maxf(10.0, a.substr(10).to_float())
		elif a.begins_with("--seed="):
			_seed = a.substr(7).to_int()
		elif a.begins_with("--movie-clip="):
			_clip = maxf(0.0, a.substr(13).to_float())
		elif a == "--no-shots":
			_shots = false
	DirAccess.make_dir_recursive_absolute(_out)


func _make_captions() -> void:
	var cl := CanvasLayer.new()
	cl.layer = 30
	add_child(cl)
	_cap_title = _label(Vector2(24.0, 672.0), 20, LimbusTheme.GOLD)
	_cap_sub = _label(Vector2(24.0, 696.0), 13, LimbusTheme.BONE)
	cl.add_child(_cap_title)
	cl.add_child(_cap_sub)


func _label(pos: Vector2, fs: int, col: Color) -> Label:
	var l := Label.new()
	l.position = pos
	l.size = Vector2(1200.0, 30.0)
	l.add_theme_font_size_override("font_size", fs)
	l.add_theme_color_override("font_color", col)
	l.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.9))
	l.add_theme_constant_override("outline_size", 4)
	return l


func _caption(ko: String, en: String) -> void:
	_cap_title.text = ko
	_cap_sub.text = en


func _shot(file: String) -> void:
	if not _shots:
		return
	await RenderingServer.frame_post_draw
	var img := get_viewport().get_texture().get_image()
	var path := _out.path_join(file)
	var err := img.save_png(path)
	_shot_count += 1
	print("SHOT %s err=%d" % [path, err])


# ---------- 메인 흐름 ----------

func _run() -> void:
	await get_tree().process_frame
	if _clip <= 0.0:
		GameState.new_run()
		_setup_roster()
		await _prep_phase()
		await _drag_phase()
		await _creep_battle()
	await _vs_battle()
	print("ARENA_SLICE done shots=%d drag_ok=%s" % [_shot_count, str(not _drag_failed)])
	get_tree().quit(1 if _drag_failed else 0)


func _setup_roster() -> void:
	# 아군 2명 보드, 2명 벤치(공개 API로만 배치한다).
	GameState.add_unit_to_bench("liu_gregor", 1)
	GameState.move_unit("bench", 0, "board", 4)
	GameState.add_unit_to_bench("gregor_priest", 2)
	GameState.move_unit("bench", 0, "board", 9)
	GameState.add_unit_to_bench("lcb_gregor", 1)
	GameState.add_unit_to_bench("zwei_gregor", 1)
	_enemies_preview = CREEP_ENEMIES.duplicate(true)


func _prep_phase() -> void:
	_caption("1 · 준비: 기울어진 3D 보드, 벤치에서 드래그해 배치",
			"1 · Prep: tilted 3D board, drag from bench to the board")
	_arena.show_prep(GameState.board, GameState.bench, _enemies_preview)
	for i in 40:
		await get_tree().process_frame
	await _shot("slice_01_prep.png")


func _drag_phase() -> void:
	_caption("2 · 드래그: 벤치의 lcb_gregor를 보드(칸 2,2)로",
			"2 · Drag lcb_gregor from the bench to board cell (2,2)")
	_drag_bench_index = _bench_index_of("lcb_gregor")
	var bv := _arena.board_view
	var src: Vector2 = bv.slot_to_screen("bench", _drag_bench_index)
	var dst: Vector2 = bv.slot_to_screen("board", DRAG_BOARD_INDEX)
	_inject_button(src, true)
	await get_tree().process_frame
	for i in range(1, DRAG_STEPS + 1):
		var p := src.lerp(dst, float(i) / float(DRAG_STEPS))
		_inject_motion(p)
		await get_tree().process_frame
		if i == DRAG_STEPS / 2:
			await _shot("slice_02_drag.png")
	_inject_button(dst, false)
	for i in 6:
		await get_tree().process_frame
	var placed: Variant = GameState.board[DRAG_BOARD_INDEX]
	var ok := placed != null and String((placed as Dictionary).get("unit_id", "")) == "lcb_gregor"
	if not ok:
		_drag_failed = true
		print("DRAG FAIL: board[%d] = %s" % [DRAG_BOARD_INDEX, str(placed)])
	else:
		print("DRAG OK: lcb_gregor -> board[%d]" % DRAG_BOARD_INDEX)
	_arena.show_prep(GameState.board, GameState.bench, _enemies_preview)
	for i in 30:
		await get_tree().process_frame
	await _shot("slice_02b_after_drop.png")


func _bench_index_of(uid: String) -> int:
	for i in GameState.bench.size():
		var e: Variant = GameState.bench[i]
		if e != null and String((e as Dictionary).get("unit_id", "")) == uid:
			return i
	return -1


func _inject_button(pos: Vector2, pressed: bool) -> void:
	var ev := InputEventMouseButton.new()
	ev.button_index = MOUSE_BUTTON_LEFT
	ev.button_mask = MOUSE_BUTTON_MASK_LEFT if pressed else 0
	ev.pressed = pressed
	ev.position = pos
	ev.global_position = pos
	Input.parse_input_event(ev)


func _inject_motion(pos: Vector2) -> void:
	var ev := InputEventMouseMotion.new()
	ev.button_mask = MOUSE_BUTTON_MASK_LEFT
	ev.position = pos
	ev.global_position = pos
	Input.parse_input_event(ev)


func _on_slot_pressed(slot: Dictionary, _button: int) -> void:
	_drag_src = slot


func _on_slot_released(slot: Dictionary) -> void:
	var src := _drag_src
	_drag_src = {}
	if src.is_empty() or String(src.get("zone", "")) not in ["board", "bench"]:
		return
	if String(slot.get("zone", "")) not in ["board", "bench"]:
		return
	# 이동은 기존 로직(GameState.move_unit)으로 한다. 뷰는 놓은 뒤 준비 화면을 다시 그린다.
	GameState.move_unit(String(src.zone), int(src.index), String(slot.zone), int(slot.index))


# ---------- 전투 ----------

func _player_setup_from_board() -> Array:
	var out: Array = []
	for i in GameState.board.size():
		var e: Variant = GameState.board[i]
		if e == null:
			continue
		var d := e as Dictionary
		out.append({"unit_id": d.unit_id, "star": d.star, "gifts": [],
				"cell": BoardLayout.board_index_to_cell(i)})
	return out


func _creep_battle() -> void:
	_caption("3 · 크립 전투(사냥개 ×2) 3배속", "3 · Creep round (2 hounds), 3x speed")
	var ally := _player_setup_from_board()
	var enemy: Array = []
	for e in CREEP_ENEMIES:
		enemy.append({"unit_id": e.unit_id, "star": e.star, "gifts": [], "cell": e.cell})
	await _run_battle(ally, enemy, CREEP_SPEED, "creep", [
		{"at": 1.2, "file": "slice_03_creep_mid.png"},
		{"at": 3.5, "file": "slice_03b_creep_mid2.png"},
	], "slice_04_creep_end.png")


func _vs_battle() -> void:
	var ally := VS_ALLIES.duplicate(true)
	var enemy := VS_ENEMIES.duplicate(true)
	if _clip > 0.0:
		_caption("VS 전투 (1배속)", "VS battle (1x)")
	else:
		_caption("4 · VS 전투: 페르소나 4 vs 4, 1배속(라이벌 유령 보드 미러)",
				"4 · VS battle: persona 4 vs 4, 1x")
	await _run_battle(ally, enemy, VS_SPEED, "vs", [
		{"at": 2.0, "file": "slice_05_vs_mid.png"},
		{"at": 6.0, "file": "slice_05b_vs_mid2.png"},
		{"at": 10.0, "file": "slice_05c_vs_late.png"},
	], "slice_06_vs_end.png", true)


## 전투 한 판. shot_plan: 경과 시각(전투 초) 도달 시 한 장씩. 합 교전 쌍이 보이면 한 장(clash), 종료 후 end 한 장.
func _run_battle(ally: Array, enemy: Array, speed: float, tag: String, shot_plan: Array, end_file: String, want_clash := false) -> void:
	seed(_seed + tag.length())
	var sim := BattleBoard.new()
	sim.speed_scale = speed
	_arena.attach_sim(sim)
	sim.start(ally, enemy, {})
	var clash_taken := false
	var done_plan := {}
	var finish_t := -1.0
	var real_t := 0.0
	while true:
		await get_tree().process_frame
		real_t += get_process_delta_time()
		if _clip > 0.0 and real_t >= _clip:
			break
		if not is_instance_valid(sim):
			break
		for i in shot_plan.size():
			var plan: Dictionary = shot_plan[i]
			if done_plan.has(i):
				continue
			if sim.elapsed >= float(plan.at) and not sim.is_finished():
				done_plan[i] = true
				await _shot(String(plan.file))
		if want_clash and not clash_taken and _clash_visible(sim):
			clash_taken = true
			await _shot("slice_05a_vs_clash.png")
		if sim.is_finished():
			if finish_t < 0.0:
				finish_t = real_t
				await get_tree().process_frame
				_caption_result(sim)
			if real_t - finish_t >= 0.4:
				if end_file != "" and not done_plan.has("end"):
					done_plan["end"] = true
					await _shot(end_file)
				break
		if real_t >= _timeout - 20.0:
			print("battle '%s' timed out in the driver" % tag)
			break
	if want_clash and not clash_taken:
		print("NOTE: no engaged clash pair seen in '%s'" % tag)
	print("BATTLE %s done elapsed=%.2f won=%s engage=%s" % [tag, sim.elapsed, str(sim.result_won), str(sim.engage.stats()) if sim.engage != null else "-"])
	_arena.detach_sim()
	for i in 4:
		await get_tree().process_frame


func _caption_result(sim: BattleBoard) -> void:
	_cap_title.text = "결과: 승리" if sim.result_won else "결과: 패배"
	_cap_sub.text = "result: %s" % ("win" if sim.result_won else "loss")


## 합 교전 쌍이 실제로 보이는 순간: 쌍이 있고, 그 쌍의 유닛이 합 상태이거나 교환 연출 중이다.
func _clash_visible(sim: BattleBoard) -> bool:
	if sim.engage == null or sim.engage.pairs.is_empty():
		return false
	for u in sim.units:
		if not is_instance_valid(u) or not u.alive:
			continue
		if u.state == &"clash":
			return true
		if not (u._xc as Dictionary).is_empty():
			return true
	return false
