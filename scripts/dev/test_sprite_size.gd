extends Node
## 균일 캐릭터 크기 검사(상수 배율 모델): 애니메이션마다 배율은 하나이며(프레임별 배율 없음), 범위 [0.5, 4.5]를 지키고,
## dead는 idle 배율(1.0)을 쓴다. UnitSprite는 한 애니메이션의 모든 프레임에서 같은 노드 배율을 준다.
## 몸 높이의 독립 검사(알파 기반 PNG 측정, 다른 방법)는 scripts/dev/sprite_size_measure.py 가 한다. 이 씬은 배선·범위 검사다.
## assets/sprites 가 없으면 SKIP. 실행: godot --headless --path <repo> res://scripts/dev/test_sprite_size.tscn
## 종료 코드: 실패가 없으면 0, 있으면 1.

const TARGET := 120.0
const TOL_IDLE := 0.05
const TOL_STATE := 0.08
const TOL_SKILL := 0.12

var _passes := 0
var _fails := 0
var _outliers: Array = []


func _ready() -> void:
	call_deferred("_run")


func _run() -> void:
	await get_tree().process_frame
	print("== sprite size check start")
	if not SpriteLibrary.has_skin("lcb_gregor"):
		print("  SKIP  no assets/sprites present")
		print("== result: 0 passed, 0 failed (skipped)")
		get_tree().quit(0)
		return
	SpriteLibrary._ensure_skins()
	var dirs := _persona_dirs()
	var anims := 0
	var no_frame_keys := 0
	var bounds_bad := []
	var dead_bad := []
	for d in dirs:
		var meta := SpriteLibrary._read_dir_meta(d)
		if meta.is_empty() or not meta.has("states"):
			continue
		var states: Dictionary = meta["states"]
		for st_name in states:
			var st: Dictionary = states[st_name]
			anims += 1
			# one constant per animation: the importer must not store per-frame scales any more
			if st.has("frame_scales"):
				no_frame_keys += 1
			var s_state := float(st.get("display_scale", st.get("state_scale", st.get("figure_scale", 1.0))))
			if st_name == "dead":
				if absf(s_state - 1.0) > 0.001:
					dead_bad.append("%s dead %.3f" % [d, s_state])
				continue
			if s_state < 0.5 - 1e-4 or s_state > 4.5 + 1e-4:
				bounds_bad.append("%s %s %.3f" % [d, st_name, s_state])
	_check(anims > 0, "animations were checked (%d)" % anims)
	_check(no_frame_keys == 0, "no per-frame scale lists are stored (frame_scales present in %d states)" % no_frame_keys)
	_check(bounds_bad.is_empty(), "every animation display_scale is within [0.5, 4.5] (%s)" % str(bounds_bad.slice(0, 5)))
	_check(dead_bad.is_empty(), "dead keeps the idle scale (1.0) (%s)" % str(dead_bad.slice(0, 5)))
	# runtime constancy: every frame of an animation gives the same node scale, and it is the library constant
	var holder := Node2D.new()
	add_child(holder)
	var constancy_bad := []
	var wiring_bad := []
	for uid in ["lcb_gregor", "liu_gregor", "monster_g_chief_gregor"]:
		var v := UnitSprite.new()
		holder.add_child(v)
		if not v.setup(uid, 1, true, TARGET):
			v.queue_free()
			continue
		for anim in ["idle", "skill_1", "skill_2"]:
			if not v.has_real(StringName(anim)):
				continue
			v.play_state(StringName(anim), 1.0, true)
			var want := SpriteLibrary.get_frame_scale_px(uid, anim, 0, TARGET, 1)
			var n := v.anim_node().sprite_frames.get_frame_count(anim)
			for f in [0, n / 2, n - 1]:
				v.freeze_at(f)
				if not is_equal_approx(v.anim_node().scale.x, want):
					constancy_bad.append("%s %s f%d %.3f != %.3f" % [uid, anim, f, v.anim_node().scale.x, want])
			wiring_bad.append(0)
		v.queue_free()
	_check(constancy_bad.is_empty(), "UnitSprite keeps one scale for every frame of an animation (%s)" % str(constancy_bad.slice(0, 4)))
	holder.queue_free()
	print("== result: %d passed, %d failed" % [_passes, _fails])
	get_tree().quit(1 if _fails > 0 else 0)


func _check(cond: bool, msg: String) -> void:
	if cond:
		_passes += 1
		print("  PASS  %s" % msg)
	else:
		_fails += 1
		print("  FAIL  %s" % msg)


## assets/sprites 아래 모든 페르소나 디렉터리(폼·변형 포함).
func _persona_dirs() -> Array:
	var out: Array = []
	var root := SpriteLibrary._root_dir()
	for d in DirAccess.get_directories_at(root):
		if FileAccess.file_exists(root + "/" + d + "/meta.json"):
			out.append(d)
	out.sort()
	return out
