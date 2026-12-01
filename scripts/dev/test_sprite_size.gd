extends Node
## 균일 캐릭터 크기 검사: 모든 페르소나(폼·변형 포함)에 대해 몸 높이가 목표(120 px)와 맞는지 확인한다.
## 임포터의 몸 높이(body_px, frame_body_px)와 런타임 배율(SpriteLibrary.get_frame_scale_px)로 계산한 렌더 높이를 본다.
## 허용: idle ±5 %, 다른 상태 ±8 %, 스킬·반격 프레임 ±12 %. dead는 누운 자세라 검사하지 않는다.
## 독립 측정(알파 기반 PNG 측정)은 scripts/dev/sprite_size_measure.py 가 한다.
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
	var checked := 0
	for d in dirs:
		var meta := SpriteLibrary._read_dir_meta(d)
		if meta.is_empty() or not meta.has("states"):
			continue
		var uid := String(meta.get("unit_id", ""))
		var states: Dictionary = meta["states"]
		for st_name in states:
			if st_name == "dead":
				continue
			var st: Dictionary = states[st_name]
			var bodies: Array = st.get("frame_body_px", [])
			var ks: Array = st.get("frame_scales", [])
			var tol := TOL_STATE
			if st_name == "idle":
				tol = TOL_IDLE
			elif st_name.begins_with("skill") or st_name.begins_with("counter") or st_name.begins_with("critique"):
				tol = TOL_SKILL
			var ref := float(meta.get("scale_ref_height", 0.0))
			for i in bodies.size():
				checked += 1
				var k := float(ks[i]) if i < ks.size() else 1.0
				var rendered := float(bodies[i]) * (TARGET / ref) * k
				var ok := absf(rendered - TARGET) <= tol * TARGET
				if ok:
					_passes += 1
				else:
					_fails += 1
					_outliers.append("%s %s f%d -> %.1f px" % [d, st_name, i, rendered])
	print("  frames checked: %d" % checked)
	_check(checked > 0, "persona frames were checked")
	_check(_fails == 0, "every checked frame renders within tolerance (outliers %d)" % _fails)
	for o in _outliers.slice(0, 20):
		print("    outlier: " + str(o))
	# 런타임 배선: 스킬 프레임에서 UnitSprite 노드 배율이 프레임 배율과 같은지
	var holder := Node2D.new()
	add_child(holder)
	var v := UnitSprite.new()
	holder.add_child(v)
	var uid := "lcb_gregor"
	if v.setup(uid, 1, true, TARGET) and v.play_action(&"skill_1", 0.9):
		v.freeze_at(2)
		var want := SpriteLibrary.get_frame_scale_px(uid, "skill_1", 2, TARGET, 1)
		_check(is_equal_approx(v.anim_node().scale.x, want), "UnitSprite applies the per-frame scale on a skill frame")
	else:
		print("  SKIP  lcb_gregor has no skill_1")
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
