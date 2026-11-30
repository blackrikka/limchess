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
	if "--anim-shots" in OS.get_cmdline_user_args():
		call_deferred("_run_anim_shots")
	elif "--battle-shots" in OS.get_cmdline_user_args():
		call_deferred("_run_battle_shots")
	else:
		call_deferred("_run")


func _wait(sec: float) -> void:
	await get_tree().create_timer(sec).timeout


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
	var board := BattleBoard.new()
	add_child(board)
	await _wait(0.2)
	var ally_ids := ["lcb_meursault", "lcb_donquixote", "lcb_heathcliff"]
	var enemy_ids := ["monster_hound", "monster_thug", "lcb_meursault"]
	var ps: Array = []
	var es: Array = []
	for i in ally_ids.size():
		ps.append({"unit_id": ally_ids[i], "star": 1 + (i % 2), "gifts": [], "cell": Vector2i(1 + i, 1 + (i % 2) * 2)})
	for i in enemy_ids.size():
		es.append({"unit_id": enemy_ids[i], "star": 1, "gifts": [], "cell": Vector2i(6 - i, 1 + i)})
	board.start(ps, es, {})
	board.speed_scale = 1.0
	await _snap("b00_start")
	for k in range(1, 13):
		await _wait(0.45)
		var line := ""
		for u in board.units:
			if is_instance_valid(u):
				line += " [%s t%d %s sprite=%s]" % [u.data.unit_id, u.team, u.state, str(u.has_skin_sprite())]
		print("STATE k=%d%s" % [k, line])
		await _snap("b%02d" % k)
	print("BATTLE_SHOTS done")
	get_tree().quit(0)


## 포즈별 비교 샷(--anim-shots --skin-all=...). 보드를 멈추고 각 칸에 포즈 하나씩 고정해 찍는다.
## 윗줄: idle/move/hurt/guard, 아랫줄: skill_1/skill_2/skill_3/dead. 왼쪽 = 아군, 오른쪽 = 적(반전).
func _run_anim_shots() -> void:
	var board := BattleBoard.new()
	add_child(board)
	await _wait(0.2)
	var ps: Array = []
	var es: Array = []
	for y in 2:
		for x in 4:
			ps.append({"unit_id": "lcb_meursault", "star": 1, "gifts": [], "cell": Vector2i(x, y)})
			es.append({"unit_id": "lcb_meursault", "star": 1, "gifts": [], "cell": Vector2i(7 - x, y)})
	board.start(ps, es, {})
	board.paused = true
	var poses := ["idle", "move", "hurt", "guard", "skill_1", "skill_2", "skill_3", "dead"]
	for u in board.units:
		u.set_process(false)
		var xi: int = u.cell.x if u.team == 0 else 7 - u.cell.x
		var pose: String = poses[u.cell.y * 4 + xi]
		if u.sprite == null:
			continue
		var sf: SpriteFrames = u.sprite.sprite_frames
		u._play(pose, 1.0)
		if sf.has_animation(pose) and sf.get_frame_count(pose) > 1:
			u.sprite.frame = sf.get_frame_count(pose) / 2
			u.sprite.frame_progress = 0.0
		u.sprite.pause()
		print("POSE %s team=%d cell=%s anim=%s offset=%s scale=%.3f flip=%s" % [pose, u.team, str(u.cell), u.sprite.animation, str(u.sprite.offset), u.sprite.scale.x, str(u.sprite.flip_h)])
	await _snap("anim_all")
	print("ANIM_SHOTS done")
	get_tree().quit(0)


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
