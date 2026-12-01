class_name SpriteLibrary
extends RefCounted
## Runtime loader for the locally imported fan sprites (assets/sprites/, gitignored).
## Produced by tools/import_sprites.py. Static API only; no autoload.
##
## Assets are read with Image.load_from_file (not ResourceLoader) because they are never
## imported or committed. If assets/ is missing every method returns false/null/empty, so
## callers keep their placeholder drawing.
##
## Forms: a persona can have several forms (II_/III_ packs). get_* accept `star` (1..3)
## and pick the highest form <= star, or the lowest form if none is <= star.
## Variants: a persona can ship alternate skins (Masked_, Procuration_, Reversed_ packs).
## `variant` selects one by name ("" = automatic): the persona_map "variant_by_star" entry
## for `star`, else "default_variant", else the plain set. Every lookup uses the same resolved
## variant, so a unit's frames, offsets and scale always come from the same set.

const SKINS_FILE := "skins.json"
const LOOP_ANIMS := ["idle", "move"]
const ANIM_NAMES := ["idle", "move", "hurt", "guard", "evade", "dead", "special_guard",
		"skill_1", "skill_1_enhanced", "skill_2", "skill_2_enhanced", "skill_3", "skill_3b",
		"skill1_pose", "skill2_pose", "skill3_pose", "counter", "counter_pose", "idle2_pose",
		"critique", "critique_idle", "mask_on"]
## Missing state -> the state used instead (chains are followed until a real state is found).
## skill_3b (the second part of skill 3, chained after skill_3 by the battle view) and idle2_pose
## have no fallback: check has_real_state / SpriteFrames.has_animation before using them.
const FALLBACK := {
	"move": "idle",
	"hurt": "idle",
	"guard": "idle",
	"evade": "guard",
	"dead": "hurt",
	"special_guard": "guard",
	"skill_1": "idle",
	"skill_1_enhanced": "skill_1",
	"skill_2": "idle",
	"skill_2_enhanced": "skill_2",
	"skill_3": "skill_2",
	"skill1_pose": "idle",
	"skill2_pose": "idle",
	"skill3_pose": "idle",
	"counter": "skill_1",
	"counter_pose": "counter",
	"critique": "skill_1",
	"critique_idle": "idle",
	"mask_on": "idle",
}
## Pass as `variant` to read the plain (unprefixed) set explicitly, even when a default variant exists.
const PLAIN_VARIANT := "plain"
const FRAME_RATE_SCALE := 1000.0  # durations_ms are used as frame multipliers at 1000 fps

static var _skins: Dictionary = {}
static var _skins_loaded := false
static var _meta_cache: Dictionary = {}     # dir path -> Dictionary (meta.json)
static var _texture_cache: Dictionary = {}  # png path -> ImageTexture
static var _frames_cache: Dictionary = {}   # "unit|dir" -> SpriteFrames


static func has_skin(unit_id: String, star: int = 1) -> bool:
	var root_meta := _root_meta(unit_id)
	if root_meta.is_empty():
		return false
	return not _form_dir(root_meta, star).is_empty()


## Variant names this unit has (e.g. ["masked"]). Empty when only the plain set exists.
static func get_variants(unit_id: String) -> Array:
	var root_meta := _root_meta(unit_id)
	return (root_meta.get("variants", {}) as Dictionary).keys()


## The variant that get_frames(unit_id, star, variant) actually uses ("" = plain set).
static func get_resolved_variant(unit_id: String, star: int = 1, variant: String = "") -> String:
	return _resolve_variant(_root_meta(unit_id), variant, star)


## Returns the SpriteFrames for the unit's form for `star` (and variant), or null when no assets exist.
## A state the variant does not have (e.g. a variant with only an idle) comes from the plain set.
static func get_frames(unit_id: String, star: int = 1, variant: String = "") -> SpriteFrames:
	var dir_name := _form_dir_for(unit_id, star, variant)
	if dir_name.is_empty():
		return null
	var cache_key := unit_id + "|" + dir_name + "|" + variant
	if _frames_cache.has(cache_key):
		return _frames_cache[cache_key]
	var meta := _read_dir_meta(dir_name)
	if (meta.get("states", {}) as Dictionary).is_empty():
		return null
	var base := _root_dir()
	var sf := SpriteFrames.new()
	sf.remove_animation("default")
	for anim in ANIM_NAMES:
		var src := _anim_source(unit_id, anim, star, variant)
		if src.is_empty():
			continue
		var st: Dictionary = (src["states"] as Dictionary)[src["state"]]
		var frames: Array = st.get("frames", [])
		var durs: Array = st.get("durations_ms", [])
		sf.add_animation(anim)
		sf.set_animation_speed(anim, FRAME_RATE_SCALE)
		sf.set_animation_loop(anim, anim in LOOP_ANIMS)
		var added := 0
		for i in frames.size():
			var tex := _load_texture(base + "/" + String(src["dir"]) + "/" + String(frames[i]))
			if tex == null:
				continue
			var ms := float(durs[i]) if i < durs.size() else 100.0
			sf.add_frame(anim, tex, ms)
			added += 1
		if added == 0:
			sf.remove_animation(anim)
	if not sf.has_animation("idle"):
		return null
	_frames_cache[cache_key] = sf
	return sf


## Where an animation's frames come from: {"dir", "state", "states"} (dir under assets/sprites/).
## The variant's own state when it has one; otherwise the plain set's state chain. {} when none.
static func _anim_source(unit_id: String, anim: String, star: int, variant: String) -> Dictionary:
	var root := _root_meta(unit_id)
	if root.is_empty():
		return {}
	if _resolve_variant(root, variant, star) != "":
		var vdir := _form_dir_for(unit_id, star, variant)
		var vstates: Dictionary = _read_dir_meta(vdir).get("states", {})
		if vstates.has(anim):
			return {"dir": vdir, "state": anim, "states": vstates}
	var pdir := _form_dir_for(unit_id, star, PLAIN_VARIANT)
	var pstates: Dictionary = _read_dir_meta(pdir).get("states", {})
	var src := resolve_state(pstates, anim)
	if src.is_empty():
		return {}
	return {"dir": pdir, "state": src, "states": pstates}


## Meta for the form used at `star` (the form's own meta.json). Empty when absent.
static func get_unit_meta(unit_id: String, star: int = 1, variant: String = "") -> Dictionary:
	var dir_name := _form_dir_for(unit_id, star, variant)
	if dir_name.is_empty():
		return {}
	return _read_dir_meta(dir_name)


## Offset (stored px, after the importer's scale) of the state's top-left relative to the
## feet anchor. Place the node at the feet and set Sprite2D.centered = false, offset = this.
static func get_offset(unit_id: String, anim: String, star: int = 1, variant: String = "") -> Vector2:
	var src := _anim_source(unit_id, anim, star, variant)
	if src.is_empty():
		return Vector2.ZERO
	var off: Array = (src["states"] as Dictionary)[src["state"]].get("offset", [0, 0])
	return Vector2(float(off[0]), float(off[1]))


## Scale factor that makes the idle figure `target_px` tall. Apply to the node's scale.
## The idle scale is the base; a state's own scale is get_state_scale (base x figure scale).
static func get_scale_for_height(unit_id: String, target_px: float, star: int = 1, variant: String = "") -> float:
	var meta := get_unit_meta(unit_id, star, variant)
	var ref := float(meta.get("scale_ref_height", 0.0))
	if ref <= 0.0:
		return 1.0
	return target_px / ref


## Per-frame scale for the uniform body size (importer frame_scales). Multiply the target-height base
## (get_scale_for_height) by this. The source is the state's own set, so a variant's borrowed state keeps
## the plain set's measurement. 1.0 when the state has no per-frame data.
static func get_frame_scale(unit_id: String, anim: String, frame: int, star: int = 1, variant: String = "") -> float:
	var src := _anim_source(unit_id, anim, star, variant)
	if src.is_empty():
		return 1.0
	var st: Dictionary = (src["states"] as Dictionary)[src["state"]]
	var ks: Array = st.get("frame_scales", [])
	if ks.is_empty():
		return float(st.get("figure_scale", 1.0))
	return float(ks[clampi(frame, 0, ks.size() - 1)])


## Complete node scale for one frame so the body is `target_px` tall: target / reference body x frame scale.
static func get_frame_scale_px(unit_id: String, anim: String, frame: int, target_px: float, star: int = 1, variant: String = "") -> float:
	var src := _anim_source(unit_id, anim, star, variant)
	if src.is_empty():
		return 1.0
	var ref := float(_read_dir_meta(String(src["dir"])).get("scale_ref_height", 0.0))
	if ref <= 0.0:
		return 1.0
	return target_px / ref * get_frame_scale(unit_id, anim, frame, star, variant)


## Per-state figure scale (importer): multiply the idle scale by this so the character in the
## state is as tall as the idle character. 1.0 when the state has no figure measurement.
static func get_figure_scale(unit_id: String, anim: String, star: int = 1, variant: String = "") -> float:
	var src := _anim_source(unit_id, anim, star, variant)
	if src.is_empty():
		return 1.0
	return float((src["states"] as Dictionary)[src["state"]].get("figure_scale", 1.0))


## Node scale for an animation: idle base scale x the state's figure scale.
static func get_state_scale(unit_id: String, anim: String, target_px: float, star: int = 1, variant: String = "") -> float:
	return get_scale_for_height(unit_id, target_px, star, variant) * get_figure_scale(unit_id, anim, star, variant)


## Idle character rectangle relative to the feet anchor, in unit px at `target_px` idle height.
## Position is the top-left; the bottom edge is the feet line (about 0). Empty Rect2 when no skin.
static func get_figure_rect(unit_id: String, target_px: float, star: int = 1, variant: String = "") -> Rect2:
	var meta := get_unit_meta(unit_id, star, variant)
	var states: Dictionary = meta.get("states", {})
	if not states.has("idle") or not states["idle"].has("figure"):
		return Rect2()
	var fig: Array = states["idle"]["figure"]
	var k := get_scale_for_height(unit_id, target_px, star, variant)
	return Rect2(float(fig[0]) * k, float(fig[1]) * k,
			(float(fig[2]) - float(fig[0])) * k, (float(fig[3]) - float(fig[1])) * k)


## Normalized hit times (0 = first frame, 1 = last frame) for skill 1..3, from the
## importer's frame-difference heuristic. Empty when no hit frames were recorded.
static func skill_hit_times(unit_id: String, skill_idx: int, star: int = 1, variant: String = "") -> Array[float]:
	var out: Array[float] = []
	var meta := get_unit_meta(unit_id, star, variant)
	var states: Dictionary = meta.get("states", {})
	var key := "skill_%d" % skill_idx
	if not states.has(key):
		return out
	var st: Dictionary = states[key]
	var n := int((st.get("frames", []) as Array).size())
	for h in st.get("hit_frames", []):
		out.append(float(int(h)) / float(maxi(n - 1, 1)))
	return out


## True when the form really has this state (not a fallback). Use it to choose e.g. a
## procedural lunge when a skill gif is absent.
static func has_real_state(unit_id: String, anim: String, star: int = 1, variant: String = "") -> bool:
	return String(_anim_source(unit_id, anim, star, variant).get("state", "")) == anim


## Animation/state names this form does not provide (e.g. "evade", "skill_2").
static func get_missing_states(unit_id: String, star: int = 1, variant: String = "") -> Array:
	return get_unit_meta(unit_id, star, variant).get("missing_states", [])


## Resolves an animation name to the state that provides it, following FALLBACK.
## Returns "" when nothing in the chain exists.
static func resolve_state(states: Dictionary, anim: String) -> String:
	var s := anim
	var guard := 0
	while not states.has(s) and FALLBACK.has(s) and guard < 8:
		s = FALLBACK[s]
		guard += 1
	return s if states.has(s) else ""


# ---------------------------------------------------------------- internals

static func _root_dir() -> String:
	if not OS.has_feature("editor"):
		var external := OS.get_executable_path().get_base_dir().path_join("assets/sprites")
		if DirAccess.dir_exists_absolute(external):
			return external
	return "res://assets/sprites"


static func _ensure_skins() -> void:
	if _skins_loaded:
		return
	_skins_loaded = true
	var parsed = _read_json(_root_dir() + "/" + SKINS_FILE)
	if parsed is Dictionary:
		_skins = parsed


static func _persona_key(unit_id: String) -> String:
	_ensure_skins()
	return String(_skins.get(unit_id, ""))


static func _root_meta(unit_id: String) -> Dictionary:
	var key := _persona_key(unit_id)
	if key.is_empty():
		return {}
	return _read_dir_meta(key)


## Directory name (under assets/sprites/) of the form picked for `star` and `variant`.
static func _form_dir_for(unit_id: String, star: int, variant: String = "") -> String:
	var root_meta := _root_meta(unit_id)
	if root_meta.is_empty():
		return ""
	var v := _resolve_variant(root_meta, variant, star)
	var target: Dictionary = root_meta
	if v != "":
		target = (root_meta.get("variants", {}) as Dictionary).get(v, root_meta)
	return _form_dir(target, star)


## Variant to use: an explicit name if it exists ("" if not), else variant_by_star[star],
## else default_variant, else "" (plain set).
static func _resolve_variant(root_meta: Dictionary, variant: String, star: int) -> String:
	var vars: Dictionary = root_meta.get("variants", {})
	if variant == PLAIN_VARIANT:
		return ""
	if variant != "":
		return variant if vars.has(variant) else ""
	var by_star: Dictionary = root_meta.get("variant_by_star", {})
	var cand := String(by_star.get(str(star), ""))
	if cand != "" and vars.has(cand):
		return cand
	var dflt := String(root_meta.get("default_variant", ""))
	if dflt != "" and vars.has(dflt):
		return dflt
	return ""


static func _form_dir(root_meta: Dictionary, star: int) -> String:
	var forms: Dictionary = root_meta.get("forms", {})
	if forms.is_empty():
		return String(root_meta.get("dir", root_meta.get("persona_key", "")))
	var best := -1
	var lowest := -1
	for k in forms.keys():
		var f := int(k)
		if lowest < 0 or f < lowest:
			lowest = f
		if f <= star and f > best:
			best = f
	var pick := best if best >= 0 else lowest
	return String(forms[str(pick)])


## Reads <root>/<dir_name>/meta.json (cached). Empty dictionary when missing.
static func _read_dir_meta(dir_name: String) -> Dictionary:
	var path := _root_dir() + "/" + dir_name + "/meta.json"
	if _meta_cache.has(path):
		return _meta_cache[path]
	var parsed = _read_json(path)
	var meta: Dictionary = parsed if parsed is Dictionary else {}
	_meta_cache[path] = meta
	return meta


static func _read_json(path: String) -> Variant:
	if not FileAccess.file_exists(path):
		return null
	var f := FileAccess.open(path, FileAccess.READ)
	if f == null:
		return null
	return JSON.parse_string(f.get_as_text())


static func _load_texture(path: String) -> Texture2D:
	if _texture_cache.has(path):
		return _texture_cache[path]
	if not FileAccess.file_exists(path):
		return null
	# Image.load_from_file warns for res:// paths (they only work for imported resources),
	# so read the file through its absolute location instead.
	var fs_path := ProjectSettings.globalize_path(path) if path.begins_with("res://") else path
	var img := Image.load_from_file(fs_path)
	if img == null or img.is_empty():
		push_warning("SpriteLibrary: cannot decode %s" % path)
		return null
	img.generate_mipmaps()   # FR-C: 3D 아레나는 축소 표시하므로 밉맵을 만든다(2D 경로에는 영향 없음)
	var tex := ImageTexture.create_from_image(img)
	_texture_cache[path] = tex
	return tex
