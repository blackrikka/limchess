extends Node
## 스프라이트 정렬 측정 프로브(렌더 기반). 페르소나 × 폼 × 진영(아군/적) × 상태 프레임을 SubViewport에 그려
## PNG로 저장한다. 수치 계산은 scripts/dev/sprite_align_measure.py 가 한다(불투명 픽셀 경계).
## 실행(창 필요): xvfb-run -a -s "-screen 0 1280x720x24" godot --path <repo> res://scripts/dev/test_sprite_align.tscn -- --out=<dir>
## <dir>/manifest.csv 에 한 줄씩: dir,unit,star,team,state,anim,frame,file,hud_top
## 프로브는 UnitSprite 를 Unit과 같은 설정(SKIN_HEIGHT_PX, 발 위치 SKIN_FEET_Y)으로 만든다.

const VP := Vector2i(400, 400)
const FEET := Vector2(200.0, 300.0)
const BASE_STATES := ["idle", "move", "hurt", "guard", "dead"]
const SKILL_STATES := ["skill_1", "skill_2", "skill_3"]
const SKILL_SAMPLES := 6

var _out := "user://align"
var _vp: SubViewport = null
var _root: Node2D = null


func _ready() -> void:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--out="):
			_out = a.substr(6)
	DirAccess.make_dir_recursive_absolute(_out)
	await get_tree().process_frame
	await _run()
	get_tree().quit(0)


func _run() -> void:
	_vp = SubViewport.new()
	_vp.size = VP
	_vp.transparent_bg = true
	_vp.disable_3d = true
	_vp.render_target_update_mode = SubViewport.UPDATE_DISABLED
	add_child(_vp)
	_root = Node2D.new()
	_vp.add_child(_root)
	SpriteLibrary._ensure_skins()
	var seen := {}
	var lines := PackedStringArray(["dir,unit,star,team,state,anim,frame,file,hud_top"])
	var unit_ids: Array = []
	for k in SpriteLibrary._skins.keys():
		if String(k) != Unit.SKIN_OVERRIDE_KEY:
			unit_ids.append(String(k))
	unit_ids.sort()
	for uid in unit_ids:
		for star in [1, 2, 3]:
			var dir := SpriteLibrary._form_dir_for(uid, star)
			if dir.is_empty() or seen.has(dir):
				continue
			seen[dir] = true
			for team in [0, 1]:
				lines.append_array(await _measure(uid, star, team, dir))
	var f := FileAccess.open(_out.path_join("manifest.csv"), FileAccess.WRITE)
	f.store_string("\n".join(lines) + "\n")
	f.close()
	print("ALIGN_PROBE done: %d rows, out=%s" % [lines.size() - 1, _out])


func _measure(uid: String, star: int, team: int, dir: String) -> PackedStringArray:
	var rows := PackedStringArray()
	var right := (team == 0) == Unit.SKIN_NATIVE_FACES_RIGHT
	var v := UnitSprite.new()
	_root.add_child(v)
	if not v.setup(uid, star, right, Unit.SKIN_HEIGHT_PX):
		v.queue_free()
		return rows
	v.set_feet(FEET)
	v.set_time_rate(0.0)
	var hud_top: float = Unit.SKIN_FEET_Y - Unit.SKIN_HEIGHT_PX
	if v.has_method("idle_top_px"):
		hud_top = float(v.call("idle_top_px"))
	var tname := "ally" if team == 0 else "enemy"
	for st in BASE_STATES + SKILL_STATES:
		var sn := StringName(st)
		if st in SKILL_STATES:
			if not v.play_action(sn, 0.9):
				continue
		else:
			v.play_state(sn, 1.0, true)
		var anim := String(v.current_anim())
		var sf := v.anim_node().sprite_frames
		var n := sf.get_frame_count(anim)
		var picks: Array = []
		if st in SKILL_STATES:
			for i in SKILL_SAMPLES:
				picks.append(roundi(float(i) * float(maxi(n - 1, 0)) / float(SKILL_SAMPLES - 1)))
		else:
			picks = [0] if st != "idle" else [0, n / 2]
		for fi in picks:
			v.freeze_at(int(fi))
			var file := "%s_%s_%s_%s_%02d.png" % [dir, tname, st, anim, int(fi)]
			await _capture(_out.path_join(file))
			rows.append("%s,%s,%d,%s,%s,%s,%d,%s,%.2f" % [dir, uid, star, tname, st, anim, int(fi), file, hud_top])
	v.queue_free()
	await get_tree().process_frame
	return rows


func _capture(path: String) -> void:
	_vp.render_target_update_mode = SubViewport.UPDATE_ONCE
	await RenderingServer.frame_post_draw
	await RenderingServer.frame_post_draw
	var img := _vp.get_texture().get_image()
	img.save_png(path)
	_vp.render_target_update_mode = SubViewport.UPDATE_DISABLED
