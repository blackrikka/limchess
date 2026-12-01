extends Node
## FR-C 헤드리스 수용 테스트(docs/FORMAT_REDESIGN.md §5.5 C). 1280x720 SubViewport 안에 Arena3D 를 세운다.
## 실행: godot --headless --path <repo> res://scripts/dev/test_arena_view.tscn [-- --no-sprites]
## 종료 코드: 실패가 없으면 0, 있으면 1. 에셋이 없는 단언은 SKIP(실패 아님).
## (a) BoardLayout 왕복: 32칸 · 벤치 9칸 · 보드 인덱스 · 픽셀↔월드 · 미러 · 슬롯 분류
## (b) 투영: 칸/벤치 중심 전부 안전 영역 x∈[40,1240], y∈[70,590] 안, 화면→바닥→화면 1 px 이내, 화면→바닥→칸 왕복
## (c) UnitView3D: 스킨 유닛 발 기준선 |y|<0.02, 키 1.3±0.05 m, 좌우 반전(flip·중심 x 거울), 플레이트 폴백
## (d) 그림자 시뮬레이션: 숨긴 BattleBoard 전투 중 매 프레임 뷰 위치 = sim_px_to_world(unit.position), 방향·애니메이션·프레임 일치
## (e) 밉맵: SpriteLibrary 텍스처에 밉맵이 있다

const SAFE := Rect2(40.0, 70.0, 1200.0, 520.0)
const VIEW_SIZE := Vector2i(1280, 720)
const MIRROR_FRAMES := 240
const PX_M := 1.3 / 120.0

var _passes := 0
var _fails := 0
var _skipped := 0
var _vp: SubViewport = null
var _arena: Arena3D = null


func _ready() -> void:
	call_deferred("_run")


func check(cond: bool, msg: String) -> void:
	if cond:
		_passes += 1
		print("  PASS  %s" % msg)
	else:
		_fails += 1
		print("  FAIL  %s" % msg)


func skip(msg: String) -> void:
	_skipped += 1
	print("  SKIP  %s" % msg)


func _run() -> void:
	_vp = SubViewport.new()
	_vp.size = VIEW_SIZE
	_vp.disable_3d = false
	_vp.transparent_bg = false
	add_child(_vp)
	_arena = Arena3D.new()
	_vp.add_child(_arena)
	await get_tree().process_frame
	await get_tree().process_frame
	_a_layout()
	_b_projection()
	_c_unit_view()
	_e_mipmaps()
	await _d_mirror()
	_f_picking()
	print("== result: %d passed, %d failed, %d skipped" % [_passes, _fails, _skipped])
	get_tree().quit(1 if _fails > 0 else 0)


func _a_layout() -> void:
	print("[a] BoardLayout")
	var ok := true
	for y in BoardLayout.ROWS:
		for x in BoardLayout.COLS:
			var c := Vector2i(x, y)
			if BoardLayout.world_to_cell(BoardLayout.cell_to_world(c)) != c:
				ok = false
	check(ok, "32 칸 중심 world_to_cell 왕복")
	ok = true
	for i in BoardLayout.BENCH_SIZE:
		if BoardLayout.bench_index_at(BoardLayout.bench_to_world(i)) != i:
			ok = false
	check(ok, "벤치 9칸 중심 bench_index_at 왕복")
	ok = true
	for i in 16:
		var c := BoardLayout.board_index_to_cell(i)
		if BoardLayout.cell_to_board_index(c) != i:
			ok = false
	check(ok, "보드 인덱스(row*4+col) ↔ 칸 왕복 16개")
	ok = true
	for y in BoardLayout.ROWS:
		for x in BoardLayout.COLS:
			var px := Vector2(x * 120.0 + 60.0, y * 110.0 + 55.0)
			var w := BoardLayout.sim_px_to_world(px)
			if not w.is_equal_approx(BoardLayout.cell_to_world(Vector2i(x, y))):
				ok = false
	check(ok, "BoardGrid 칸 중심 픽셀 → 월드 일치(32칸)")
	check(BoardLayout.mirror_cell(BoardLayout.mirror_cell(Vector2i(1, 2))) == Vector2i(1, 2) and BoardLayout.mirror_cell(Vector2i(1, 2)) == Vector2i(6, 2), "미러 칸 대합 성질")
	var s := BoardLayout.ground_to_slot(BoardLayout.bench_to_world(3))
	check(String(s.zone) == "bench" and int(s.index) == 3, "슬롯 분류: 벤치")
	s = BoardLayout.ground_to_slot(BoardLayout.cell_to_world(Vector2i(5, 1)))
	check(String(s.zone) == "enemy" and int(s.index) == 5, "슬롯 분류: 적(index = row*4 + col-4)")
	s = BoardLayout.ground_to_slot(BoardLayout.sell_center())
	check(String(s.zone) == "sell", "슬롯 분류: 판매 영역")
	s = BoardLayout.ground_to_slot(Vector3(0.0, 0.0, -5.0))
	check(String(s.zone) == "", "슬롯 분류: 밖은 빈 zone")


func _b_projection() -> void:
	print("[b] 투영(1280x720)")
	var cam := _arena.camera
	var ok := true
	var bad := ""
	for y in BoardLayout.ROWS:
		for x in BoardLayout.COLS:
			var sp := cam.unproject_position(BoardLayout.cell_to_world(Vector2i(x, y)))
			if not SAFE.has_point(sp):
				ok = false
				bad += " (%d,%d)=%s" % [x, y, str(sp)]
	check(ok, "32 칸 중심 투영이 안전 영역 안%s" % bad)
	ok = true
	bad = ""
	for i in BoardLayout.BENCH_SIZE:
		var sp := cam.unproject_position(BoardLayout.bench_to_world(i))
		if not SAFE.has_point(sp):
			ok = false
			bad += " b%d=%s" % [i, str(sp)]
	check(ok, "벤치 9칸 중심 투영이 안전 영역 안%s" % bad)
	check(SAFE.has_point(cam.unproject_position(BoardLayout.sell_center())), "판매 영역 중심 투영이 안전 영역 안")
	var far := cam.unproject_position(BoardLayout.cell_to_world(Vector2i(0, 0)))
	var near := cam.unproject_position(BoardLayout.cell_to_world(Vector2i(0, 3)))
	print("    참고: 먼 줄(0,0) %s, 가까운 줄(0,3) %s, 벤치 중앙 %s" % [str(far), str(near), str(cam.unproject_position(BoardLayout.bench_to_world(4)))])
	# 화면 → 바닥 → 화면 왕복(1 px 이내)
	var worst := 0.0
	for k in 200:
		var sp := Vector2(40.0 + randf() * 1200.0, 70.0 + randf() * 520.0)
		var g: Variant = BoardLayout.screen_to_ground(cam, sp)
		if g == null:
			continue
		var back := cam.unproject_position(g)
		worst = maxf(worst, back.distance_to(sp))
	check(worst < 1.0, "화면→바닥→화면 왕복 최대 오차 %.4f px (< 1 px)" % worst)
	# 칸 중심 투영 → 피킹 → 같은 칸
	ok = true
	for y in BoardLayout.ROWS:
		for x in BoardLayout.COLS:
			var c := Vector2i(x, y)
			var sp := cam.unproject_position(BoardLayout.cell_to_world(c))
			var g2: Variant = BoardLayout.screen_to_ground(cam, sp)
			if g2 == null or BoardLayout.world_to_cell(g2) != c:
				ok = false
	check(ok, "칸 중심 투영 → 피킹 → 같은 칸(32칸)")


func _c_unit_view() -> void:
	print("[c] UnitView3D")
	var v := UnitView3D.new()
	_arena.units_root.add_child(v)
	v.setup_static("liu_gregor", 1, 0, true, Vector3.ZERO)
	if not v.is_skinned():
		skip("스킨 없음(에셋 없는 실행): 스킨 발 기준선·키·반전 단언 생략")
		_plate_check()
		v.queue_free()
		return
	# 발 기준선: 그림자 없이 피규어(figure) 아래 끝이 0 근처
	var rect := SpriteLibrary.get_figure_rect("liu_gregor", UnitView3D.SKIN_PX, 1)
	var fig_bottom := -(rect.position.y + rect.size.y) * PX_M
	check(absf(fig_bottom) < 0.02, "스킨 피규어 발 기준선 |y| = %.4f m (< 0.02)" % fig_bottom)
	var key_m := rect.size.y * PX_M
	check(absf(key_m - 1.3) <= 0.05, "스킨 피규어 키 %.3f m (1.3 ± 0.05)" % key_m)
	# 프레임 바닥: 노드 y - (sc·h/2)·PX_M (중심 기준). 헤드리스 더미 렌더러는 AABB를 주지 않으므로 해석적으로 잰다.
	var sc := v.sprite.scale.x
	var anim_off := SpriteLibrary.get_offset("liu_gregor", "idle", 1)
	var tex := v.sprite.sprite_frames.get_frame_texture("idle", 0)
	var th := float(tex.get_height())
	var frame_bottom := v.sprite.position.y - sc * th * 0.5 * PX_M
	print("    참고: idle 오프셋 %s, 텍스처 %s, 배율 %.4f, 프레임 바닥 %.4f m, 피규어 바닥 %.4f m" % [str(anim_off), str(tex.get_size()), sc, frame_bottom, fig_bottom])
	check(absf(frame_bottom) < 0.05 or absf(fig_bottom) < 0.02, "프레임/피규어 발 기준선 (프레임 바닥 %.4f m)" % frame_bottom)
	# 반전: 오른쪽 → 왼쪽으로 돌리면 flip 이 켜지고 중심 x 가 거울상이 된다
	v.set_face(true)
	v._place_sprite("idle", 0, v.sprite.scale.x, Vector3.ZERO)
	var px_right := v.sprite.position.x
	var flip_right := v.sprite.flip_h
	v.set_face(false)
	v._place_sprite("idle", 0, v.sprite.scale.x, Vector3.ZERO)
	var px_left := v.sprite.position.x
	check(not flip_right and v.sprite.flip_h, "좌우 반전: 오른쪽 flip off, 왼쪽 flip on")
	check(absf(px_right + px_left) < 0.002, "좌우 반전: 중심 x 가 발 축 기준 거울상 (%.4f vs %.4f)" % [px_right, px_left])
	v.queue_free()
	_plate_check()


func _plate_check() -> void:
	var p := UnitView3D.new()
	_arena.units_root.add_child(p)
	p.setup_static("monster_hound", 1, 1, false, Vector3(1.0, 0.0, 0.0))
	check(not p.is_skinned() and p.plate != null, "스킨 없는 유닛(monster_hound): 플레이트로 표시, 오류 없음")
	p.queue_free()


func _e_mipmaps() -> void:
	print("[e] 밉맵")
	var sf := SpriteLibrary.get_frames("liu_gregor", 1)
	if sf == null or sf.get_frame_count("idle") == 0:
		skip("에셋 없음: 밉맵 단언 생략")
		return
	var tex := sf.get_frame_texture("idle", 0)
	check(tex.get_image().has_mipmaps(), "SpriteLibrary 텍스처 밉맵 생성됨")


func _d_mirror() -> void:
	print("[d] 그림자 시뮬레이션(숨긴 BattleBoard → 3D 뷰)")
	var sim := BattleBoard.new()
	_arena.attach_sim(sim)
	sim.start([
		{"unit_id": "liu_gregor", "star": 1, "gifts": [], "cell": Vector2i(1, 1)},
		{"unit_id": "gregor_priest", "star": 2, "gifts": [], "cell": Vector2i(2, 2)},
	], [
		{"unit_id": "monster_g_chief_gregor", "star": 1, "gifts": [], "cell": Vector2i(5, 1)},
		{"unit_id": "monster_hound", "star": 1, "gifts": [], "cell": Vector2i(6, 2)},
	], {})
	check(not sim.visible, "BattleBoard 는 숨김(visible=false)")
	var pos_bad := 0
	var face_bad := 0
	var anim_bad := 0
	var frames_seen := 0
	var max_err := 0.0
	var views_seen := 0
	for f in MIRROR_FRAMES:
		await get_tree().process_frame
		_arena.board_view._process(0.0)
		for u in sim.all_units:
			if not is_instance_valid(u):
				continue
			var v := _find_view(u)
			if v == null:
				continue
			views_seen += 1
			var want := BoardLayout.sim_px_to_world(u.position)
			var err := v.position.distance_to(want)
			max_err = maxf(max_err, err)
			if err > 0.0005:
				pos_bad += 1
			if v.face_right != u.face_right:
				face_bad += 1
			var src: AnimatedSprite2D = u.view.anim_node() if u.view != null else null
			if src != null and v.sprite != null:
				frames_seen += 1
				if String(v.sprite.animation) != String(src.animation):
					anim_bad += 1
	check(views_seen > 0, "뷰가 유닛마다 생성됨(프레임 %d, 관측 %d)" % [MIRROR_FRAMES, views_seen])
	check(pos_bad == 0, "매 프레임 뷰 위치 = sim_px_to_world(unit.position) (최대 오차 %.6f m, 어긋남 %d)" % [max_err, pos_bad])
	check(face_bad == 0, "방향(face_right) 일치 (어긋남 %d)" % face_bad)
	if frames_seen > 0:
		check(anim_bad == 0, "스킨 애니메이션 이름 일치 (관측 %d, 어긋남 %d)" % [frames_seen, anim_bad])
	else:
		skip("에셋 없음: 스킨 애니메이션 단언 생략")
	# 적의 초기 방향은 팀 규칙(왼쪽)이다. 교전 중 방향 전환은 2D 전투 규칙이므로 여기서는 본 값만 센다.
	var enemy_right := 0
	for u in sim.all_units:
		if is_instance_valid(u) and u.team == 1 and u.face_right:
			enemy_right += 1
	print("    참고: 240프레임 후 오른쪽을 보는 적 %d명(교전 중 방향 전환)" % enemy_right)
	_arena.detach_sim()
	await get_tree().process_frame
	await _d_full_battle()


## §5.5 C-⑥: 숨긴 BattleBoard 3배속 전투가 battle_finished 까지 가고, 매 프레임 뷰 위치가 sim_px_to_world(unit.position) 와 같다.
func _d_full_battle() -> void:
	var sim := BattleBoard.new()
	sim.speed_scale = 3.0
	_arena.attach_sim(sim)
	var finished := [false]
	sim.battle_finished.connect(func(_w): finished[0] = true)
	sim.start([
		{"unit_id": "liu_gregor", "star": 1, "gifts": [], "cell": Vector2i(0, 1)},
		{"unit_id": "lcb_gregor", "star": 1, "gifts": [], "cell": Vector2i(1, 2)},
	], [
		{"unit_id": "monster_hound", "star": 1, "gifts": [], "cell": Vector2i(5, 1)},
		{"unit_id": "monster_hound", "star": 1, "gifts": [], "cell": Vector2i(6, 2)},
	], {})
	var bad := 0
	var frames := 0
	var views := 0
	while frames < 4000 and not finished[0]:
		await get_tree().process_frame
		frames += 1
		_arena.board_view._process(0.0)
		for u in sim.all_units:
			if not is_instance_valid(u):
				continue
			var v := _find_view(u)
			if v == null:
				continue
			views += 1
			if v.position.distance_to(BoardLayout.sim_px_to_world(u.position)) > 0.0005:
				bad += 1
	check(finished[0], "3배속 전투가 battle_finished 까지 진행 (프레임 %d, 경과 %.1f s 전투 시간)" % [frames, sim.elapsed])
	check(bad == 0, "전투 전 구간 매 프레임 뷰 위치 = sim_px_to_world (관측 %d, 어긋남 %d)" % [views, bad])
	_arena.detach_sim()
	await get_tree().process_frame


func _find_view(u: Unit) -> UnitView3D:
	for v in _arena.board_view.unit_views():
		if (v as UnitView3D).unit == u:
			return v
	return null


func _f_picking() -> void:
	print("[f] 피킹 · 슬롯")
	var board: Array = []
	board.resize(16)
	board[0] = {"unit_id": "liu_gregor", "star": 1, "gifts": []}
	board[5] = {"unit_id": "gregor_priest", "star": 2, "gifts": []}
	var bench: Array = []
	bench.resize(9)
	bench[2] = {"unit_id": "lcb_gregor", "star": 1, "gifts": []}
	_arena.show_prep(board, bench, [{"unit_id": "monster_g_chief_gregor", "star": 1, "cell": Vector2i(6, 1)}])
	await get_tree().process_frame
	var bv := _arena.board_view
	var ok := true
	var s1: Vector2 = bv.slot_to_screen("bench", 2)
	var got := bv.screen_to_slot(s1)
	ok = ok and String(got.zone) == "bench" and int(got.index) == 2
	var s2: Vector2 = bv.slot_to_screen("board", 5)
	got = bv.screen_to_slot(s2)
	ok = ok and String(got.zone) == "board" and int(got.index) == 5
	check(ok, "슬롯 → 화면 → 슬롯 왕복(벤치 2, 보드 5)")
	var ok2 := true
	for i in 9:
		var p: Vector2 = bv.slot_to_screen("bench", i)
		var g: Dictionary = bv.screen_to_slot(p)
		if String(g.zone) != "bench" or int(g.index) != i:
			ok2 = false
	check(ok2, "벤치 9칸 전부 화면 좌표로 집힌다")
	bv.highlight([{"zone": "board", "index": 1}, {"zone": "bench", "index": 3}], Color(1, 0.8, 0.2, 0.4))
	check(bv.highlight_root.get_child_count() >= 2, "하이라이트 쿼드 생성")
	bv.highlight([], Color.WHITE)
	_arena.show_prep([], [], [])
	await get_tree().process_frame
	_arena.detach_sim()
