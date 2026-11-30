extends Node
## Headless check for SpriteLibrary: prints animations and frame counts for liu_gregor and
## the forms of gregor_priest, then quits. Run:
##   godot --headless --path . res://scripts/dev/sprite_library_check.tscn


func _ready() -> void:
	_run.call_deferred()


func _run() -> void:
	print("[sprite_check] has_skin(liu_gregor)=%s has_skin(nope)=%s" % [SpriteLibrary.has_skin("liu_gregor"), SpriteLibrary.has_skin("nope")])
	var sf := SpriteLibrary.get_frames("liu_gregor")
	if sf == null:
		print("[sprite_check] liu_gregor: no frames (assets missing?)")
	else:
		for anim in sf.get_animation_names():
			print("[sprite_check] liu_gregor anim=%s frames=%d loop=%s fps=%.0f" % [anim, sf.get_frame_count(anim), sf.get_animation_loop(anim), sf.get_animation_speed(anim)])
		print("[sprite_check] liu_gregor missing=%s" % [SpriteLibrary.get_missing_states("liu_gregor")])
		print("[sprite_check] liu_gregor scale_for_height(300)=%.3f offset(idle)=%s" % [SpriteLibrary.get_scale_for_height("liu_gregor", 300.0), SpriteLibrary.get_offset("liu_gregor", "idle")])
		print("[sprite_check] liu_gregor skill_hit_times(1)=%s" % [SpriteLibrary.skill_hit_times("liu_gregor", 1)])
	for star in [1, 2, 3]:
		var meta := SpriteLibrary.get_unit_meta("gregor_priest", star)
		var form_dir: String = meta.get("dir", "<none>")
		var g := SpriteLibrary.get_frames("gregor_priest", star)
		var idle_n := g.get_frame_count("idle") if g != null else -1
		var skill3_n := g.get_frame_count("skill_3") if g != null and g.has_animation("skill_3") else -1
		print("[sprite_check] gregor_priest star=%d dir=%s idle_frames=%d skill_3_frames=%d forms=%s" % [star, form_dir, idle_n, skill3_n, meta.get("forms", {})])
	print("[sprite_check] done")
	get_tree().quit()
