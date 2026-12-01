class_name BoardView3D
extends BoardView
## FR-C: BoardView 의 3D 구현(docs/FORMAT_REDESIGN.md §2.6 · §2.7).
## - 준비: show_prep() 가 GameState.board/bench/적 편성을 정적 UnitView3D 로 그린다. 드래그는 슬롯 시그널만 올린다(이동 적용은 호출자).
## - 전투: bind_sim(sim) 후 매 프레임 sim.all_units 의 Unit 을 UnitView3D 로 복제한다. 로직은 전혀 바꾸지 않는다.
## - 피킹: 유닛 몸 사각형(발 투영점 기준 폭 72 px, 머리~발) 우선, 그다음 바닥 교점 → BoardLayout.ground_to_slot.
## 오버레이(HP·이름·팝업·스파크)는 HudOverlay가 이 노드의 unit_views()와 sim을 읽어 그린다.

const BODY_HALF_W := 36.0       ## px: 피킹용 몸 사각형 반폭
const HIGHLIGHT_Y := 0.006
const ANIM_FREE_PAD := 2        ## 사용하지 않는 하이라이트 쿼드 풀 여유

var camera: ArenaCamera = null
var units_root: Node3D = null
var highlight_root: Node3D = null
var overlay: Node = null          ## HudOverlay (duck typed: add_world_popup)

var _sim: BattleBoard = null
var _prep_views: Array = []        ## UnitView3D (준비 단계 정적, slot 필드 보유)
var _battle_views: Dictionary = {} ## instance_id -> UnitView3D
var _drag_view: UnitView3D = null
var _drag_slot: Dictionary = {}
var _hl_quads: Array = []
var _hl_used := 0


func setup(cam: ArenaCamera, units: Node3D, hl: Node3D, hud: Node) -> void:
	camera = cam
	units_root = units
	highlight_root = hl
	overlay = hud


func sim() -> BattleBoard:
	return _sim


## 현재 화면에 있는 모든 UnitView3D (준비 + 전투). 오버레이가 매 프레임 읽는다.
func unit_views() -> Array:
	var out: Array = []
	for v in _prep_views:
		if is_instance_valid(v):
			out.append(v)
	for k in _battle_views:
		var v2: UnitView3D = _battle_views[k]
		if is_instance_valid(v2):
			out.append(v2)
	return out


# ---------- 준비 단계 ----------

func show_prep(board_slots: Array, bench_slots: Array, enemy_setup: Array) -> void:
	unbind_sim()
	_clear_prep()
	for i in range(mini(board_slots.size(), BoardLayout.BOARD_SLOTS)):
		var e = board_slots[i]
		if e == null or not (e is Dictionary):
			continue
		var c := BoardLayout.board_index_to_cell(i)
		_add_prep(e, "board", i, BoardLayout.cell_to_world(c), true)
	for i in range(mini(bench_slots.size(), BoardLayout.BENCH_SIZE)):
		var e2 = bench_slots[i]
		if e2 == null or not (e2 is Dictionary):
			continue
		_add_prep(e2, "bench", i, BoardLayout.bench_to_world(i), true)
	for en in enemy_setup:
		if not (en is Dictionary):
			continue
		var cell: Vector2i = en.get("cell", Vector2i.ZERO)
		if cell.x < BoardLayout.ALLY_COLS:
			continue
		var idx := (cell.y * BoardLayout.ALLY_COLS) + (cell.x - BoardLayout.ALLY_COLS)
		_add_prep(en, "enemy", idx, BoardLayout.cell_to_world(cell), false)


func _add_prep(entry: Dictionary, zone: String, index: int, world: Vector3, ally: bool) -> void:
	var v := UnitView3D.new()
	v.name = "Prep_%s_%d" % [zone, index]
	units_root.add_child(v)
	v.setup_static(String(entry.get("unit_id", "")), int(entry.get("star", 1)), 0 if ally else 1, ally, world)
	v.set_meta("slot", {"zone": zone, "index": index, "cell": BoardLayout.board_index_to_cell(index) if zone == "board" else Vector2i(index, -1)})
	_prep_views.append(v)


func _clear_prep() -> void:
	for v in _prep_views:
		if is_instance_valid(v):
			v.queue_free()
	_prep_views.clear()


## 준비 단계 뷰 하나를 슬롯으로 찾는다(드래그 시작 전에 쓴다).
func view_for_slot(zone: String, index: int) -> UnitView3D:
	for v in _prep_views:
		if not is_instance_valid(v):
			continue
		var s: Dictionary = v.get_meta("slot", {})
		if String(s.get("zone", "")) == zone and int(s.get("index", -1)) == index:
			return v
	return null


# ---------- 전투 ----------

func bind_sim(sim_board: BattleBoard) -> void:
	_clear_prep()
	unbind_sim()
	_sim = sim_board


func unbind_sim() -> void:
	for k in _battle_views.keys():
		var v: UnitView3D = _battle_views[k]
		if is_instance_valid(v):
			v.queue_free()
	_battle_views.clear()
	_sim = null


func _process(_delta: float) -> void:
	if _sim == null or not is_instance_valid(_sim):
		return
	var live := {}
	for u in _sim.all_units:
		if not is_instance_valid(u):
			continue
		var k: int = u.get_instance_id()
		live[k] = true
		var v: UnitView3D = _battle_views.get(k, null)
		if v == null or not is_instance_valid(v):
			v = UnitView3D.new()
			v.name = "U%d" % k
			units_root.add_child(v)
			v.bind_unit(u)
			_battle_views[k] = v
		v.sync_unit(u)
	for k in _battle_views.keys():
		if not live.has(k):
			var old: UnitView3D = _battle_views[k]
			if is_instance_valid(old):
				old.queue_free()
			_battle_views.erase(k)


# ---------- 피킹 / 입력 ----------

## 화면 점 → 슬롯. 준비 단계 유닛 몸 사각형을 먼저 본다(뒷줄 머리 클릭도 집힌다).
func screen_to_slot(screen: Vector2) -> Dictionary:
	if camera == null:
		return {"zone": "", "index": -1, "cell": Vector2i(-1, -1)}
	var best: UnitView3D = null
	var best_z := -INF
	for v in _prep_views:
		if not is_instance_valid(v) or v.is_dragging():
			continue
		var rect := body_rect(v)
		if rect.has_point(screen) and v.position.z > best_z:
			best = v
			best_z = v.position.z
	if best != null:
		return best.get_meta("slot", {"zone": "", "index": -1, "cell": Vector2i(-1, -1)})
	var g: Variant = BoardLayout.screen_to_ground(camera, screen)
	if g == null:
		return {"zone": "", "index": -1, "cell": Vector2i(-1, -1)}
	return BoardLayout.ground_to_slot(g)


## 유닛 몸 사각형(픽셀): 발 투영점 기준 폭 2*BODY_HALF_W, 머리(1.3 m 위)~발.
func body_rect(v: UnitView3D) -> Rect2:
	var feet := camera.screen_of(v.position)
	var head := camera.screen_of(v.position + Vector3(0.0, UnitView3D.UNIT_HEIGHT_M, 0.0))
	if feet.x < 0.0 or head.x < 0.0:
		return Rect2()
	return Rect2(feet.x - BODY_HALF_W, head.y, BODY_HALF_W * 2.0, feet.y - head.y)


func slot_to_screen(zone: String, index: int) -> Vector2:
	if camera == null or not BoardLayout.is_valid_slot(zone, index):
		return Vector2(-1.0, -1.0)
	return camera.screen_of(BoardLayout.slot_to_ground(zone, index))


func _unhandled_input(event: InputEvent) -> void:
	if camera == null:
		return
	if event is InputEventMouseButton and (event as InputEventMouseButton).button_index == MOUSE_BUTTON_LEFT:
		var mb := event as InputEventMouseButton
		if mb.pressed:
			var slot := screen_to_slot(mb.position)
			if String(slot.get("zone", "")) in ["board", "bench"]:
				_drag_slot = slot
				_drag_view = view_for_slot(String(slot.zone), int(slot.index))
				if _drag_view != null:
					_drag_view.begin_drag()
			slot_pressed.emit(slot, mb.button_index)
		else:
			var rel := screen_to_slot(mb.position)
			if _drag_view != null and is_instance_valid(_drag_view):
				_drag_view.end_drag()
			_drag_view = null
			_drag_slot = {}
			slot_released.emit(rel)
	elif event is InputEventMouseMotion and _drag_view != null:
		var g: Variant = BoardLayout.screen_to_ground(camera, (event as InputEventMouseMotion).position)
		if g != null and is_instance_valid(_drag_view):
			_drag_view.drag_to(g)


## 드래그 중인 슬롯(없으면 빈 Dictionary).
func drag_slot() -> Dictionary:
	return _drag_slot


# ---------- 강조 / 팝업 / 펀치 ----------

func highlight(slots: Array, color: Color) -> void:
	_hl_used = 0
	for q in _hl_quads:
		(q as MeshInstance3D).visible = false
	for s in slots:
		if not (s is Dictionary):
			continue
		var zone := String(s.get("zone", ""))
		var idx := int(s.get("index", -1))
		if not BoardLayout.is_valid_slot(zone, idx):
			continue
		var q := _take_quad()
		var mat := q.material_override as StandardMaterial3D
		mat.albedo_color = color
		q.position = BoardLayout.slot_to_ground(zone, idx) + Vector3(0.0, HIGHLIGHT_Y, 0.0)
		q.scale = Vector3(0.94, 1.0, 0.94) if zone != "bench" else Vector3(0.9, 1.0, 0.92)
		q.visible = true


func _take_quad() -> MeshInstance3D:
	if _hl_used < _hl_quads.size():
		var q: MeshInstance3D = _hl_quads[_hl_used]
		_hl_used += 1
		return q
	var m := MeshInstance3D.new()
	var pm := QuadMesh.new()
	pm.size = Vector2(1.0, 1.0)
	m.mesh = pm
	m.rotation_degrees = Vector3(-90.0, 0.0, 0.0)
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.no_depth_test = false
	mat.albedo_color = Color(1, 1, 1, 0.35)
	m.material_override = mat
	highlight_root.add_child(m)
	_hl_quads.append(m)
	_hl_used += 1
	return m


func popup_world(world: Vector3, text: String, color: Color) -> void:
	if overlay != null and overlay.has_method("add_world_popup"):
		overlay.add_world_popup(world, text, color)


func punch(strength: float) -> void:
	if camera != null:
		camera.punch(strength)
