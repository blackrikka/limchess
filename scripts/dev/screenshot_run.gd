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
