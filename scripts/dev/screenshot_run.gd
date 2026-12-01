extends Node
## 개발용 실행 드라이버: 실제 창(xvfb 등)에서 Main을 띄우고 주요 화면을 PNG로 저장한다.
## 흐름: 타이틀 → 맵 → 준비(기프트 장착) → 기프트 패널 → 툴팁 → 전투 → 정비소 강화.
## 실행 예 (저장소 루트):
##   xvfb-run -a -s "-screen 0 1280x720x24" godot --path . res://scripts/dev/screenshot_run.tscn -- --out=/abs/dir
## 출력 디렉터리는 --out= 로 준다(없으면 user://shots). 종료 시 get_tree().quit().

var _out_dir: String = "user://shots"
var _main: Node = null


func _ready() -> void:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--out="):
			_out_dir = a.substr(6)
	DirAccess.make_dir_recursive_absolute(_out_dir)
	# 워치독: --timeout=<초>(기본 600) 안에 끝나지 않으면 강제 종료한다(멈춤 방지).
	var limit := 600.0
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--timeout="):
			limit = float(a.substr(10))
	get_tree().create_timer(limit, true, false, true).timeout.connect(func() -> void:
		print("WATCHDOG timeout after %.0fs, quitting" % limit)
		get_tree().quit(2))
	if "--persona-shots" in OS.get_cmdline_user_args():
		call_deferred("_run_persona_shots")
	elif "--battle-shots" in OS.get_cmdline_user_args() or "--align-battle" in OS.get_cmdline_user_args():
		call_deferred("_run_battle_shots")
	else:
		call_deferred("_run")


func _wait(sec: float) -> void:
	await get_tree().create_timer(sec).timeout


## 배경: Main 없이 보드만 띄우는 하네스에서도 게임과 같은 배경색(LimbusTheme.BG)을 깐다(기본 클리어색은 회색).
func _add_bg() -> void:
	var layer := CanvasLayer.new()
	layer.layer = -1
	add_child(layer)
	var rect := ColorRect.new()
	rect.color = LimbusTheme.BG
	rect.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	layer.add_child(rect)


## 현재 프레임을 PNG로 저장한다.
func _snap(shot_name: String) -> void:
	await _wait(0.35)
	await RenderingServer.frame_post_draw
	var img: Image = get_viewport().get_texture().get_image()
	var path := _out_dir.path_join(shot_name + ".png")
	var err := img.save_png(path)
	print("SHOT %s err=%d" % [path, err])


## 전투 화면만 빠르게 찍는다(--battle-shots, --skin-all=<persona> 과 함께 쓴다).
## 시점마다 유닛 상태를 로그로 남겨 스프라이트 포즈와 대조한다.
func _run_battle_shots() -> void:
	_add_bg()
	var board := BattleBoard.new()
	add_child(board)
	await _wait(0.2)
	var ally_ids := ["lcb_meursault", "lcb_donquixote", "lcb_heathcliff"]
	var enemy_ids := ["monster_hound", "monster_thug", "lcb_meursault"]
	var ally_stars := [1, 2, 1]
	var enemy_stars := [1, 1, 1]
	if "--align-battle" in OS.get_cmdline_user_args():
		# 정렬 검증용 조합: 실제 페르소나 아군 4 / 적 4 (폼 II·III 포함).
		ally_ids = ["liu_gregor", "gregor_priest", "lcb_gregor", "zwei_gregor"]
		ally_stars = [1, 2, 1, 3]
		enemy_ids = ["monster_g_chief_gregor", "monster_night_awl_capitano_gregor", "monster_ryogopa_assistant_gregor", "edgar_heir_gregor"]
		enemy_stars = [1, 1, 2, 1]
	# --allies=id:star,... / --enemies=id:star,... replace the lists above (star defaults to 1).
	var a_arg := _arg_list("--allies=")
	if not a_arg.is_empty():
		ally_ids = []
		ally_stars = []
		for a in a_arg:
			var pa := str(a).split(":")
			ally_ids.append(pa[0])
			ally_stars.append(int(pa[1]) if pa.size() > 1 else 1)
	var e_arg := _arg_list("--enemies=")
	if not e_arg.is_empty():
		enemy_ids = []
		enemy_stars = []
		for e in e_arg:
			var pe := str(e).split(":")
			enemy_ids.append(pe[0])
			enemy_stars.append(int(pe[1]) if pe.size() > 1 else 1)
	var ps: Array = []
	var es: Array = []
	for i in ally_ids.size():
		ps.append({"unit_id": ally_ids[i], "star": ally_stars[i], "gifts": [], "cell": Vector2i(1 + i, 1 + (i % 2) * 2)})
	for i in enemy_ids.size():
		es.append({"unit_id": enemy_ids[i], "star": enemy_stars[i], "gifts": [], "cell": Vector2i(6 - i, 1 + i)})
	board.start(ps, es, {})
	board.speed_scale = 1.0
	await _snap("b00_start")
	for k in range(1, 13):
		await _wait(0.45)
		var line := ""
		for u in board.units:
			if is_instance_valid(u):
				line += " [%s t%d %s sprite=%s]" % [u.data.unit_id, u.team, u.state, str(u.has_skin_sprite())]
				if "--align-battle" in OS.get_cmdline_user_args() and u.view != null:
					var fy: float = u.global_position.y + Unit.SKIN_FEET_Y
					line += " pos=(%d,%d) feetY=%d anim=%s fr=%d sc=%.2f" % [u.global_position.x, u.global_position.y, fy, u.view.current_anim(), u.view.anim_node().frame, u.view.anim_node().scale.x]
		print("STATE k=%d%s" % [k, line])
		await _snap("b%02d" % k)
	print("BATTLE_SHOTS done")
	get_tree().quit(0)


## 페르소나별 포즈 보드(--persona-shots). 페르소나마다 보드를 하나 만들고(일시정지), 칸마다 포즈를 고정해 찍는다.
## 윗줄 왼쪽→오른쪽: idle / move / hurt / guard, 아랫줄: skill_1 / skill_2 / skill_3 / dead.
## 아군(왼쪽)은 오른쪽을 보고, 적(오른쪽)은 같은 포즈를 좌우 반전해 보여 준다. 스킬은 첫 적중 프레임에서 멈춘다.
## 옵션: --personas=key1,key2 (기본 전부), --stars=1,2,3 (기본: 폼이 있는 만큼). 출력은 --out 폴더.
const POSE_ORDER := ["idle", "move", "hurt", "guard", "skill_1", "skill_2", "skill_3", "dead"]


func _run_persona_shots() -> void:
	var keys: Array = _arg_list("--personas=")
	if keys.is_empty():
		keys = _all_personas()
	var stars_arg: Array = _arg_list("--stars=")
	for key in keys:
		var stars: Array = stars_arg if not stars_arg.is_empty() else _form_stars(str(key))
		for st in stars:
			await _pose_board(str(key), int(st))
	print("PERSONA_SHOTS done")
	get_tree().quit(0)


func _arg_list(prefix: String) -> Array:
	for a in OS.get_cmdline_user_args():
		if a.begins_with(prefix):
			return Array(a.substr(prefix.length()).split(",", false))
	return []


func _all_personas() -> Array:
	var out: Array = []
	var root := SpriteLibrary._root_dir()
	for d in DirAccess.get_directories_at(root):
		# variant dirs (<key>__<variant>) are shown through their persona, not as boards of their own
		if FileAccess.file_exists(root + "/" + d + "/meta.json") and not d.contains("__"):
			out.append(d)
	out.sort()
	return out


## 폼 목록을 star 값으로(폼 II = star 2, III = star 3). 폼이 없으면 [1].
func _form_stars(key: String) -> Array:
	var forms: Dictionary = SpriteLibrary._read_dir_meta(key).get("forms", {})
	if forms.is_empty():
		return [1]
	var out: Array = []
	for k in forms.keys():
		out.append(int(k))
	out.sort()
	return out


func _pose_board(key: String, star_level: int) -> void:
	# 페르소나 오버라이드: 이 보드의 모든 유닛이 key 페르소나를 쓴다.
	Unit._skin_args_ready = true
	Unit._sprites_disabled = false
	Unit._skin_override = key
	SpriteLibrary._ensure_skins()
	SpriteLibrary._skins[Unit.SKIN_OVERRIDE_KEY] = key
	_add_bg()
	var board := BattleBoard.new()
	add_child(board)
	var ps: Array = []
	var es: Array = []
	for y in 2:
		for x in 4:
			ps.append({"unit_id": "lcb_meursault", "star": star_level, "gifts": [], "cell": Vector2i(x, y)})
			es.append({"unit_id": "lcb_meursault", "star": star_level, "gifts": [], "cell": Vector2i(7 - x, y)})
	board.start(ps, es, {})
	board.paused = true
	for u in board.units:
		var xi: int = u.cell.x if u.team == 0 else 7 - u.cell.x
		_set_pose(u, POSE_ORDER[u.cell.y * 4 + xi])
	print("PROGRESS %s star=%d" % [key, star_level])
	await _snap("%s_s%d" % [key, star_level])
	print("POSE_BOARD %s star=%d skin=%s" % [key, star_level, str(board.units.size() > 0 and board.units[0].has_skin_sprite())])
	board.queue_free()
	await _wait(0.1)


## 유닛 하나에 포즈를 고정한다(보드가 일시정지 상태라 재생되지 않는다). 스킬은 첫 적중 프레임, 나머지는 중간 프레임.
func _set_pose(u: Unit, pose: String) -> void:
	var v: UnitSprite = u.view
	if v == null or not v.is_skinned():
		return
	match pose:
		"hurt":
			v.hurt(30.0)
		_:
			v.play_state(StringName(pose), 1.0, true)
	var anim := v.current_anim()
	var n := v.anim_node().sprite_frames.get_frame_count(anim)
	var f := n / 2
	var hits := v.hit_frames()
	if pose.begins_with("skill") and not hits.is_empty():
		f = hits[0]
	v.freeze_at(f)


func _run() -> void:
	var scene: PackedScene = load("res://scenes/main/Main.tscn")
	_main = scene.instantiate()
	get_tree().root.add_child(_main)
	await _snap("01_title")

	_main._start_new_run()
	# 세 번째 유닛을 벤치에 추가해 보드 구성을 다양하게 한다.
	GameState.add_unit_to_bench("lcb_donquixote", 1)
	await _snap("02_map")

	# 전투 노드(BATTLE/ELITE)를 1열에서 고른다.
	var nodes: Array = GameState.map_data["nodes"]
	var pick_r := -1
	for r in range(3):
		var t: int = int(nodes[0][r]["type"])
		if t == Enums.NodeType.BATTLE or t == Enums.NodeType.ELITE:
			pick_r = r
			break
	if pick_r < 0:
		pick_r = 0
	EventBus.node_chosen.emit(0, pick_r)
	await _wait(0.6)

	var prep: PrepScreen = _main.get("_screen")
	# 벤치 유닛들을 보드에 올린다.
	var placed := 0
	for i in range(GameState.bench.size()):
		if GameState.bench[i] != null and placed < 3:
			GameState.move_unit("bench", i, "board", placed)
			placed += 1
	GameState.owned_gifts.assign(["gift_ember_wing", "gift_hp_plate", "gift_atk_blade", "gift_crit_lens", "gift_bleed_mark"])
	GameState.equip_gift("gift_ember_wing", "board", 0)
	GameState.equip_gift("gift_hp_plate", "board", 0)
	GameState.equip_gift("gift_atk_blade", "board", 1)
	GameState.equip_gift("gift_bleed_mark", "board", 2)
	await _snap("03_prep_gifts_equipped")

	# 유닛 위에 마우스를 올려 툴팁을 띄운다.
	var slot: Control = prep.get("_board_slots")[0]
	get_viewport().warp_mouse(slot.get_global_rect().get_center())
	await _wait(1.4)
	await _snap("04_prep_unit_tooltip")
	get_viewport().warp_mouse(Vector2(4, 4))

	# 기프트 보관함 패널
	prep._on_gift_toggle()
	await _snap("05_prep_gift_panel")
	prep._on_gift_toggle()

	# 전투 개시 → 3배속으로 진행
	prep._on_start_pressed()
	await _wait(0.8)
	var board: BattleBoard = _main.get("_screen") as BattleBoard
	if board != null:
		board.speed_scale = 3.0
		await _snap("06_battle_start")
		# 전투 중 여러 시점: 겹침/라벨 겹침/팝업 쌓임 확인용
		for k in range(6):
			await _wait(2.2)
			await _snap("07_battle_t%02d" % k)
		var t0 := Time.get_ticks_msec()
		while _main.get("_overlay") == null and Time.get_ticks_msec() - t0 < 120000:
			await _wait(0.5)
		await _wait(0.5)
		await _snap("08_after_battle")
		_main._clear_overlay()

	# 정비소: 강화 대상 목록
	_main._go_map()
	await _wait(0.4)
	_main._open_rest()
	await _wait(0.5)
	var rest: RestModal = _main.get("_overlay") as RestModal
	if rest != null:
		await _snap("09_rest")
		rest._show_enhance_list()
		await _snap("10_rest_enhance_list")

	print("DRIVER done")
	get_tree().quit(0)
