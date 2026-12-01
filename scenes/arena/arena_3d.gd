class_name Arena3D
extends Node3D
## FR-C: 3D 아레나 루트(docs/FORMAT_REDESIGN.md §2.3). 씬 트리를 코드로 만든다(.tscn 없음).
## 구성: WorldEnvironment(배경만, 라이트 없음) · ArenaCamera · 보드/벤치/판매 바닥 · Units · Highlights · BoardView3D · HudOverlay · SimHost.
## SimHost 에는 숨긴 BattleBoard(Node2D)가 붙는다(그림자 시뮬레이션: 전투 로직은 그대로, 여기는 보이는 쪽만 맡는다).
## 사용: var a := Arena3D.new(); add_child(a); a.show_prep(...) / a.attach_sim(sim); sim.start(...)

const GROUND_PX_PER_M := 64.0
const BOARD_MARGIN := Vector2(0.3, 0.3)   ## 보드 바깥 테두리 여백(m)
const BENCH_PANEL_W := 8.8
const BENCH_PANEL_H := 1.0

var camera: ArenaCamera = null
var board_view: BoardView3D = null
var hud: HudOverlay = null
var sim_host: Node = null
var units_root: Node3D = null
var highlight_root: Node3D = null
var _sim: BattleBoard = null


func _ready() -> void:
	_build_environment()
	_build_ground()
	camera = ArenaCamera.new()
	camera.name = "ArenaCamera"
	add_child(camera)
	camera.current = true
	units_root = Node3D.new()
	units_root.name = "Units"
	add_child(units_root)
	highlight_root = Node3D.new()
	highlight_root.name = "Highlights"
	add_child(highlight_root)
	board_view = BoardView3D.new()
	board_view.name = "BoardView3D"
	add_child(board_view)
	hud = HudOverlay.new()
	hud.name = "HudOverlay"
	add_child(hud)
	board_view.setup(camera, units_root, highlight_root, hud)
	hud.setup(board_view, camera)
	sim_host = Node.new()
	sim_host.name = "SimHost"
	add_child(sim_host)


func _build_environment() -> void:
	var we := WorldEnvironment.new()
	we.name = "WorldEnvironment"
	var env := Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = LimbusTheme.BG
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color.WHITE
	env.ambient_light_energy = 1.0
	we.environment = env
	add_child(we)


## 보드(8.6×4.6 m 바닥 텍스처), 벤치 패널(z=+3), 판매 영역.
func _build_ground() -> void:
	_add_ground("BoardMesh", _board_texture(), Vector3(0.0, 0.0, 0.0),
			Vector2(BoardLayout.COLS * BoardLayout.CELL_M + BOARD_MARGIN.x * 2.0,
					BoardLayout.ROWS * BoardLayout.CELL_M + BOARD_MARGIN.y * 2.0))
	_add_ground("BenchMesh", _bench_texture(), Vector3(0.0, 0.002, BoardLayout.BENCH_Z),
			Vector2(BENCH_PANEL_W, BENCH_PANEL_H))
	var sc := BoardLayout.sell_center()
	var size := BoardLayout.SELL_MAX - BoardLayout.SELL_MIN
	_add_ground("SellMesh", _sell_texture(), Vector3(sc.x, 0.003, sc.z), Vector2(size.x, size.z))


func _add_ground(node_name: String, tex: Texture2D, pos: Vector3, size: Vector2) -> void:
	var mi := MeshInstance3D.new()
	mi.name = node_name
	var pm := PlaneMesh.new()
	pm.size = size
	mi.mesh = pm
	mi.position = pos
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.albedo_texture = tex
	mat.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	mi.material_override = mat
	add_child(mi)


func _new_image(w: int, h: int, col: Color) -> Image:
	var img := Image.create(w, h, false, Image.FORMAT_RGBA8)
	img.fill(col)
	return img


## 바닥 텍스처: 어두운 칸, 금색 격자선, 중앙 붉은 선(아군/적 경계), 바깥 금 테두리.
func _board_texture() -> ImageTexture:
	var w := int(round((BoardLayout.COLS + BOARD_MARGIN.x * 2.0) * GROUND_PX_PER_M))
	var h := int(round((BoardLayout.ROWS + BOARD_MARGIN.y * 2.0) * GROUND_PX_PER_M))
	var img := _new_image(w, h, Color(0.035, 0.035, 0.04, 1.0))
	var ox := BOARD_MARGIN.x * GROUND_PX_PER_M
	var oy := BOARD_MARGIN.y * GROUND_PX_PER_M
	var cell := GROUND_PX_PER_M
	var gold := LimbusTheme.GOLD
	var crim := LimbusTheme.CRIMSON
	for cy in BoardLayout.ROWS:
		for cx in BoardLayout.COLS:
			var ally := cx < BoardLayout.ALLY_COLS
			var fill := Color(0.075, 0.075, 0.08, 1.0) if ally else Color(0.10, 0.045, 0.05, 1.0)
			_fill_rect(img, ox + cx * cell + 3.0, oy + cy * cell + 3.0, cell - 6.0, cell - 6.0, fill)
	# 격자선(칸 경계)
	for cx in BoardLayout.COLS + 1:
		_fill_rect(img, ox + cx * cell - 1.0, oy, 2.0, BoardLayout.ROWS * cell, Color(gold, 0.30))
	for cy in BoardLayout.ROWS + 1:
		_fill_rect(img, ox, oy + cy * cell - 1.0, BoardLayout.COLS * cell, 2.0, Color(gold, 0.30))
	# 아군/적 경계선(붉음)
	_fill_rect(img, ox + BoardLayout.ALLY_COLS * cell - 3.0, oy - 8.0, 6.0, BoardLayout.ROWS * cell + 16.0, Color(crim, 0.9))
	# 보드 외곽(금)
	_stroke_rect(img, ox - 3.0, oy - 3.0, BoardLayout.COLS * cell + 6.0, BoardLayout.ROWS * cell + 6.0, 3.0, Color(gold, 0.85))
	# 바깥 여백: 살짝 밝은 금 가장자리 흔적
	_stroke_rect(img, 2.0, 2.0, w - 4.0, h - 4.0, 2.0, Color(gold, 0.18))
	return ImageTexture.create_from_image(img)


func _bench_texture() -> ImageTexture:
	var w := int(round(BENCH_PANEL_W * GROUND_PX_PER_M))
	var h := int(round(BENCH_PANEL_H * GROUND_PX_PER_M))
	var img := _new_image(w, h, Color(0.0, 0.0, 0.0, 0.0))
	var cw := BoardLayout.BENCH_SPACING * GROUND_PX_PER_M
	for i in BoardLayout.BENCH_SIZE:
		var x0 := w * 0.5 + (i - (BoardLayout.BENCH_SIZE - 1) * 0.5) * BoardLayout.BENCH_SPACING * GROUND_PX_PER_M - cw * 0.5 + 3.0
		var y0 := h * 0.5 - cw * 0.5 + 3.0
		_fill_rect(img, x0, y0, cw - 6.0, cw - 6.0, Color(0.05, 0.05, 0.055, 0.85))
		_stroke_rect(img, x0, y0, cw - 6.0, cw - 6.0, 2.0, Color(LimbusTheme.GOLD, 0.65))
	return ImageTexture.create_from_image(img)


func _sell_texture() -> ImageTexture:
	var s := BoardLayout.SELL_MAX - BoardLayout.SELL_MIN
	var w := int(round(s.x * GROUND_PX_PER_M))
	var h := int(round(s.z * GROUND_PX_PER_M))
	var img := _new_image(w, h, Color(0.12, 0.02, 0.03, 0.55))
	_stroke_rect(img, 2.0, 2.0, w - 4.0, h - 4.0, 3.0, Color(LimbusTheme.CRIMSON, 0.9))
	return ImageTexture.create_from_image(img)


static func _fill_rect(img: Image, x: float, y: float, w: float, h: float, col: Color) -> void:
	var x0 := maxi(0, int(floor(x)))
	var y0 := maxi(0, int(floor(y)))
	var x1 := mini(img.get_width(), int(ceil(x + w)))
	var y1 := mini(img.get_height(), int(ceil(y + h)))
	for py in range(y0, y1):
		for px in range(x0, x1):
			var base := img.get_pixel(px, py)
			img.set_pixel(px, py, base.blend(col))


static func _stroke_rect(img: Image, x: float, y: float, w: float, h: float, t: float, col: Color) -> void:
	_fill_rect(img, x, y, w, t, col)
	_fill_rect(img, x, y + h - t, w, t, col)
	_fill_rect(img, x, y, t, h, col)
	_fill_rect(img, x + w - t, y, t, h, col)


# ---------- 외부 API ----------

## 준비 단계 표시(BoardView3D.show_prep 래퍼). 전투 중이면 먼저 분리한다.
func show_prep(board_slots: Array, bench_slots: Array, enemy_setup: Array) -> void:
	detach_sim()
	board_view.show_prep(board_slots, bench_slots, enemy_setup)


## 숨긴 BattleBoard 를 붙이고 뷰를 바인딩한다. sim.start() 는 호출자가 이 뒤에 부른다.
func attach_sim(sim: BattleBoard) -> void:
	if _sim == sim:
		return
	detach_sim()
	_sim = sim
	if sim.get_parent() != sim_host:
		if sim.get_parent() != null:
			sim.get_parent().remove_child(sim)
		sim_host.add_child(sim)
	sim.visible = false
	board_view.bind_sim(sim)


func detach_sim() -> void:
	board_view.unbind_sim()
	if _sim != null and is_instance_valid(_sim):
		_sim.running = false
		_sim.queue_free()
	_sim = null


func current_sim() -> BattleBoard:
	return _sim
