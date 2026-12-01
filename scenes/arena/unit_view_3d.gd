class_name UnitView3D
extends Node3D
## FR-C: 한 유닛의 3D 표현(docs/FORMAT_REDESIGN.md §2.3 · §2.5). 발 위치 = 이 노드의 원점(바닥).
## 전투 중에는 대응하는 Unit(BattleBoard 안, 숨김)의 위치·방향과 UnitSprite의 현재 애니메이션·프레임·배율을 매 프레임 복제한다.
## 준비 단계에는 정적 표시(idle 루프)이며 드래그 가능하다. 스킨이 없으면 색 플레이트(이니셜은 HudOverlay가 그린다).
## 좌우 반전: 텍스처는 flip_h 로 뒤집고, 중심 x 는 발 축 기준 거울상으로 둔다(2D UnitSprite._offset_for 와 같은 규칙).

const UNIT_HEIGHT_M := 1.3
const SKIN_PX := 120.0        ## Unit.SKIN_HEIGHT_PX
const SKIN_FEET := 44.0       ## Unit.SKIN_FEET_Y: 스프라이트 발 기준선은 유닛 원점 아래 44 px
const PX_M := UNIT_HEIGHT_M / SKIN_PX   ## 텍셀 1개당 미터(scale 1 기준)
const PLATE_W := 80
const PLATE_H := 110
const DRAG_LIFT := 0.15
const ACTING_SORT := 0.5      ## 시전·합 중 정렬 가산(2D CASTER_Z 5 / ROW_Z 10)

static var _tex_cache: Dictionary = {}

var unit: Unit = null         ## 전투 중 묶인 Unit(없으면 정적 표시)
var uid := ""
var star := 1
var team := 0
var face_right := true
var skin_id := ""
var sprite: AnimatedSprite3D = null
var plate: Sprite3D = null
var shadow: MeshInstance3D = null
var sprite_outline: Sprite3D = null   ## 선택 표시(준비 단계 드래그 대상 등)

var _dragging := false
var _anim := ""
var _acting := false


## 정적 표시를 세운다. feet_world: 바닥 점. 스킨이 있으면 AnimatedSprite3D, 없으면 플레이트.
func setup_static(unit_id: String, star_level: int, team_id: int, right: bool, feet_world: Vector3) -> void:
	uid = unit_id
	star = clampi(star_level, 1, 3)
	team = team_id
	face_right = right
	_build(false)
	position = feet_world
	if sprite != null:
		sprite.play(&"idle")
		_apply_static_pose()


## 전투 중 묶기. 이후 sync_unit이 매 프레임 호출된다.
func bind_unit(u: Unit) -> void:
	unit = u
	uid = String(u.data.unit_id) if u.data != null else uid
	star = u.star
	team = u.team
	_build(true)


## 스킨 유무와 노드 구성. dynamic=true면 전투용(재생은 복제 방식, 자체 재생 안 함).
func _build(dynamic: bool) -> void:
	_clear_children()
	skin_id = Unit.resolve_skin_id(uid)
	var sf: SpriteFrames = null
	if not skin_id.is_empty() and SpriteLibrary.has_skin(skin_id, star):
		sf = SpriteLibrary.get_frames(skin_id, star)
	if sf != null and sf.has_animation("idle"):
		sprite = AnimatedSprite3D.new()
		sprite.name = "Body"
		sprite.sprite_frames = sf
		sprite.animation = "idle"
		sprite.centered = true
		sprite.pixel_size = PX_M
		sprite.billboard = BaseMaterial3D.BILLBOARD_ENABLED
		sprite.no_depth_test = true
		sprite.shaded = false
		sprite.double_sided = true
		sprite.alpha_cut = SpriteBase3D.ALPHA_CUT_DISABLED
		sprite.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
		sprite.sorting_use_aabb_center = false
		add_child(sprite)
	else:
		skin_id = ""
		plate = Sprite3D.new()
		plate.name = "Plate"
		plate.texture = _plate_texture(team)
		plate.centered = true
		plate.pixel_size = PX_M
		plate.position = Vector3(0.0, PLATE_H * 0.5 * PX_M, 0.0)
		plate.billboard = BaseMaterial3D.BILLBOARD_ENABLED
		plate.no_depth_test = true
		plate.shaded = false
		plate.double_sided = true
		plate.alpha_cut = SpriteBase3D.ALPHA_CUT_DISABLED
		plate.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
		plate.sorting_use_aabb_center = false
		add_child(plate)
	shadow = MeshInstance3D.new()
	shadow.name = "Shadow"
	var q := QuadMesh.new()
	q.size = Vector2(0.9, 0.45)
	shadow.mesh = q
	shadow.rotation_degrees = Vector3(-90.0, 0.0, 0.0)
	shadow.position = Vector3(0.0, 0.01, 0.0)
	shadow.material_override = _shadow_material()
	add_child(shadow)


func _clear_children() -> void:
	for c in get_children():
		c.queue_free()
	sprite = null
	plate = null
	shadow = null
	_anim = ""


## 플레이트 텍스처(스킨 없음): 어두운 패널 + 팀 색 테두리. 이니셜은 HudOverlay가 중앙에 그린다.
static func _plate_texture(team_id: int) -> Texture2D:
	var key := "plate%d" % team_id
	if _tex_cache.has(key):
		return _tex_cache[key]
	var img := Image.create(PLATE_W, PLATE_H, false, Image.FORMAT_RGBA8)
	var border: Color = LimbusTheme.CRIMSON if team_id == 1 else LimbusTheme.GOLD
	for x in PLATE_W:
		for y in PLATE_H:
			var c: Color = LimbusTheme.PANEL
			var edge := x < 3 or x >= PLATE_W - 3 or y < 3 or y >= PLATE_H - 3
			if edge:
				c = border
			elif y < 24:
				c = c.lerp(border, 0.12)
			img.set_pixel(x, y, Color(c.r, c.g, c.b, 0.92))
	var tex := ImageTexture.create_from_image(img)
	_tex_cache[key] = tex
	return tex


static func _shadow_texture() -> Texture2D:
	if _tex_cache.has("shadow"):
		return _tex_cache["shadow"]
	var g := Gradient.new()
	g.set_color(0, Color(0.0, 0.0, 0.0, 0.85))
	g.set_color(1, Color(0.0, 0.0, 0.0, 0.0))
	var t := GradientTexture2D.new()
	t.gradient = g
	t.fill = GradientTexture2D.FILL_RADIAL
	t.fill_from = Vector2(0.5, 0.5)
	t.fill_to = Vector2(1.0, 0.5)
	t.width = 128
	t.height = 128
	_tex_cache["shadow"] = t
	return t


static func _shadow_material() -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.albedo_texture = _shadow_texture()
	m.cull_mode = BaseMaterial3D.CULL_DISABLED
	m.render_priority = -1
	m.no_depth_test = false
	return m


func is_skinned() -> bool:
	return sprite != null


## 발 아래 그림자 가시성·투명도.
func set_shadow_alpha(a: float) -> void:
	if shadow == null:
		return
	shadow.visible = a > 0.01
	var m := shadow.material_override as StandardMaterial3D
	if m != null:
		m.albedo_color = Color(1, 1, 1, clampf(a, 0.0, 1.0))


# ---------- 정적 표시(준비 단계) ----------

func _apply_static_pose() -> void:
	if sprite == null:
		return
	var sc := SpriteLibrary.get_state_scale(skin_id, "idle", SKIN_PX, star)
	sprite.scale = Vector3(sc, sc, sc)
	_place_sprite("idle", sprite.frame, sc, Vector3.ZERO)


func set_face(right: bool) -> void:
	face_right = right


# ---------- 전투 동기화 ----------

## 매 프레임: 대응 Unit의 상태를 복제한다. 죽은 뒤에도 소유자가 살아 있으면(페이드) 계속 따라간다.
func sync_unit(u: Unit) -> void:
	unit = u
	if not is_instance_valid(u):
		return
	if not _dragging:
		position = BoardLayout.sim_px_to_world(u.position)
	face_right = u.face_right
	var fade := clampf(u.modulate.a, 0.0, 1.0)
	set_shadow_alpha(0.5 * fade)
	_acting = u.state == &"skill" or u.state == &"attack" or u.state == &"clash"
	var v: UnitSprite = u.view as UnitSprite
	var src: AnimatedSprite2D = v.anim_node() if v != null else null
	if sprite == null or src == null:
		if plate != null:
			plate.modulate = Color(1, 1, 1, fade)
			plate.flip_h = not face_right
		return
	var anim := String(src.animation)
	var sc := src.scale.x
	if anim != _anim:
		_anim = anim
		sprite.animation = StringName(anim)
	sprite.set_frame_and_progress(src.frame, src.frame_progress)
	sprite.scale = Vector3(sc, sc, sc)
	sprite.modulate = Color(src.modulate.r, src.modulate.g, src.modulate.b, src.modulate.a * fade)
	sprite.sorting_offset = ACTING_SORT if _acting else 0.0
	# 2D 스프라이트 노드의 밀림(돌진·접촉·흔들림)은 sprite-local 오프셋으로 옮긴다.
	var extra_px := v.position - Vector2(0.0, SKIN_FEET)
	_place_sprite(anim, src.frame, sc, Vector3(extra_px.x * PX_M, -extra_px.y * PX_M, 0.0))


## 프레임 텍스처 크기·오프셋으로 중심 위치를 정한다. 좌우 반전은 중심 x 부호 반전(발 축 거울상).
func _place_sprite(anim: String, frame: int, sc: float, extra: Vector3) -> void:
	if sprite == null:
		return
	var sf := sprite.sprite_frames
	# 원본은 오른쪽을 본다(SKIN_NATIVE_FACES_RIGHT). 왼쪽을 볼 때는 텍스처를 뒤집고 중심 x 를 발 축 기준 거울상으로 둔다.
	sprite.flip_h = not face_right
	var w := 0.0
	var h := 0.0
	if sf.has_animation(anim) and sf.get_frame_count(anim) > 0:
		var tex: Texture2D = sf.get_frame_texture(anim, clampi(frame, 0, sf.get_frame_count(anim) - 1))
		if tex != null:
			w = float(tex.get_width())
			h = float(tex.get_height())
	var off := SpriteLibrary.get_offset(skin_id, anim, star)
	var cx := off.x + w * 0.5
	var cy := off.y + h * 0.5
	if not face_right:
		cx = -cx
	sprite.position = Vector3(sc * cx * PX_M, -sc * cy * PX_M, 0.0) + extra


## 드래그 시작/이동/끝(준비 단계). 드래그 중에는 바닥 점 + 살짝 띄운 위치로 이동한다.
func begin_drag() -> void:
	_dragging = true
	if sprite != null:
		sprite.sorting_offset = ACTING_SORT


func drag_to(ground: Vector3) -> void:
	_dragging = true
	position = ground + Vector3(0.0, DRAG_LIFT, 0.0)


func end_drag() -> void:
	_dragging = false
	if sprite != null:
		sprite.sorting_offset = 0.0


func is_dragging() -> bool:
	return _dragging


## 2D 유닛 원점 기준 px 점(스파크·팝업 기준점) → 월드. 2D 발 기준선(SKIN_FEET)을 바닥으로 두고 y는 위로 간다.
func px_local_to_world(p: Vector2) -> Vector3:
	return position + Vector3(p.x * PX_M, -(p.y - SKIN_FEET) * PX_M, 0.0)


## 키 높이(m). HudOverlay와 피킹이 같은 값을 쓴다.
static func body_height_m() -> float:
	return UNIT_HEIGHT_M


## 몸 영역(3D → 근사): 발 기준 위로 UNIT_HEIGHT_M, 반폭 0.5 m.
func body_aabb_local() -> AABB:
	return AABB(Vector3(-0.5, 0.0, -0.1), Vector3(1.0, UNIT_HEIGHT_M, 0.2))


## 테스트용: 스프라이트 노드의 발 기준 바닥/높이(로컬 y, m). 스킨이 없으면 플레이트.
func sprite_bottom_top() -> Vector2:
	var node: Node3D = sprite if sprite != null else plate
	if node == null:
		return Vector2.ZERO
	var aabb: AABB
	if sprite != null:
		aabb = sprite.get_aabb()
	else:
		aabb = plate.get_aabb()
	var y0 := node.position.y + aabb.position.y * node.scale.y
	var y1 := node.position.y + (aabb.position.y + aabb.size.y) * node.scale.y
	return Vector2(y0, y1)
