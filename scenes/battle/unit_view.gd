class_name Unit
extends Node2D
## 전장 유닛. 스탯, 전투 행동 헬퍼, _draw 비주얼을 담당한다. 상태 로직은 scripts/fsm/*.gd.

const STAR_MULT := [1.0, 1.8, 3.2]
const MAX_SP := 45
## 스킨 유닛: 아이들 스프라이트를 이 높이(화면 px)로 그리고, 발 위치는 칸 중심 기준 아래쪽.
const SKIN_HEIGHT_PX := 130.0
const SKIN_FEET_Y := 40.0
## 원본 스프라이트의 공격 방향은 오른쪽. 아군은 그대로, 적은 좌우 반전.
const SKIN_NATIVE_FACES_RIGHT := true
const SKIN_OVERRIDE_KEY := "__skin_all__"
const SKIN_HURT_TIME := 0.2
const SKIN_BASIC_MIN := 0.6
const SKIN_BASIC_MAX := 1.2
const SKIN_SKILL_MIN := 0.9
const SKIN_SKILL_MAX := 2.0
const ROW_Z := 10
const CASTER_Z := 5

static var _skin_args_ready := false
static var _skin_override := ""
static var _sprites_disabled := false
static var _card_tex_cache: Dictionary = {}

var data: UnitData = null
var star := 1
var team := 0            # 0 = 아군, 1 = 적
var cell := Vector2i.ZERO       # 논리 칸(점유 기준). 정지한 칸만 가능.
var visual_cell := Vector2i.ZERO  # 시각적으로 있는 칸(통과 중이면 cell과 다를 수 있음).
var hp := 1.0
var max_hp := 1.0
var mana := 0.0
var max_mana := 100.0
var sp := 0
var status: StatusComponent = null
var gifts: Array = []
var state: StringName = &"idle"
var alive := true
var stagger := 0.0
var target: Unit = null
var machine: StateMachine = null
var board = null         # BattleBoard (untyped: 순환 참조 회피)

# 스탯 배율 / 시너지 반영 값
var hp_mult := 1.0
var atk_mult := 1.0
var atk_speed_mult := 1.0
var crit_pct := 0.0
var burn_bonus := 0
var bleed_bonus := 0
var burn_tier := 0
var burn_interval := 1.0
var bleed_mult := 1.0
var bleed_heal_ratio := 0.0
var bleed_kill_mana := 0
var skill_power_mult := 1.0

# 행동 타이밍
var attack_range := 1
var move_speed := 1.0
var atk_cd := 0.0
var retarget_t := 0.0

# 연출
var flash := 0.0
var lunge := 0.0
var clash_progress := 0.0
var stagger_idx := 0

var pending_skill: Dictionary = {}   # 합 승패 후 미리 굴린 코인으로 발동할 스킬
var last_attacker: Variant = null
var _fallback_skill: SkillData = null

# 스프라이트(스킨) 연출. sprite가 null이면 기존 플레이트 드로잉을 쓴다.
var skin_id := ""
var sprite: AnimatedSprite2D = null
var _rate := 1.0             # 액션 길이에 맞춘 재생 배율(배속 제외)
var _pose := ""
var _bob_tw: Tween = null
var _lunge_proc := false     # 스킬 gif가 없을 때: 이동 포즈 + 절차적 돌진
var _hurt_t := 0.0
var _len_cache: Dictionary = {}


## unit_data: UnitData, gift_list: Array[String], modifiers: 전투 변조 사전.
func setup(unit_data: UnitData, star_level: int, team_id: int, gift_list: Array, modifiers: Dictionary) -> void:
	data = unit_data
	star = clampi(star_level, 1, 3)
	team = team_id
	gifts = gift_list.duplicate()
	alive = true
	sp = 0
	# 기프트 합산 효과 (강화 '+'/'++' 배율 포함). 적 유닛은 gifts가 비어 있으면 효과 없음.
	var mods: Dictionary = GameState.gift_effective_mods(gifts)
	hp_mult = 1.0 + float(mods.get("hp_pct", 0.0)) / 100.0
	atk_mult = 1.0 + float(mods.get("atk_pct", 0.0)) / 100.0
	crit_pct = float(mods.get("crit_pct", 0.0))
	atk_speed_mult = 1.0 + float(mods.get("atk_speed_pct", 0.0)) / 100.0
	burn_bonus = roundi(float(mods.get("burn_bonus", 0.0)))
	bleed_bonus = roundi(float(mods.get("bleed_bonus", 0.0)))
	var mana_start := float(mods.get("mana_start", 0.0))
	var sm: float = STAR_MULT[star - 1]
	max_hp = float(data.base_hp) * sm * hp_mult
	hp = max_hp
	max_mana = 100.0
	mana = clampf(mana_start, 0.0, max_mana)
	attack_range = maxi(1, data.attack_range)
	move_speed = data.move_speed if data.move_speed > 0.0 else 1.0
	if team == 0 and modifiers.has("first_battle_atk_speed_mult"):
		atk_speed_mult *= float(modifiers["first_battle_atk_speed_mult"])
	status = StatusComponent.new(self)
	machine = StateMachine.new(self)
	machine.add(&"idle", IdleState.new(self, machine))
	machine.add(&"move", MoveState.new(self, machine))
	machine.add(&"attack", AttackState.new(self, machine))
	machine.add(&"skill", SkillState.new(self, machine))
	machine.add(&"clash", ClashState.new(self, machine))
	machine.add(&"stagger", StaggerState.new(self, machine))
	machine.add(&"dead", DeadState.new(self, machine))
	machine.change(&"idle")
	_build_skin()


func _process(delta: float) -> void:
	if sprite != null:
		_sync_skin(delta)
	queue_redraw()


# ---------- 스킨 (SpriteLibrary) ----------

## --skin-all=<persona_key> 또는 env LIMCHESS_SKIN_ALL 이면 모든 유닛이 그 페르소나를 쓴다.
## --no-sprites 면 스킨을 끈다. 오버라이드는 SpriteLibrary의 skins 사전에 가상 키를 넣는 방식이라
## sprite_library.gd 는 수정하지 않는다.
static func _init_skin_args() -> void:
	if _skin_args_ready:
		return
	_skin_args_ready = true
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--skin-all="):
			_skin_override = a.substr(11).strip_edges()
		elif a == "--no-sprites":
			_sprites_disabled = true
	if _skin_override.is_empty():
		_skin_override = OS.get_environment("LIMCHESS_SKIN_ALL").strip_edges()
	if not _skin_override.is_empty():
		SpriteLibrary._ensure_skins()
		SpriteLibrary._skins[SKIN_OVERRIDE_KEY] = _skin_override
		if not SpriteLibrary.has_skin(SKIN_OVERRIDE_KEY):
			push_warning("skin-all: persona '%s' has no assets (placeholder used)" % _skin_override)


## 유닛의 스킨 ID. 오버라이드가 있으면 가상 키, --no-sprites면 "", 아니면 unit_id 그대로.
## 반환값을 SpriteLibrary.has_skin/get_frames 등에 넘긴다.
static func resolve_skin_id(unit_id: String) -> String:
	_init_skin_args()
	if _sprites_disabled:
		return ""
	if not _skin_override.is_empty():
		return SKIN_OVERRIDE_KEY
	return unit_id


## 준비/상점 카드용 아이들 첫 프레임. 스킨이 없으면 null. 텍스처는 캐시된다.
static func card_texture(unit_id: String, star_level: int = 1) -> Texture2D:
	var sid := resolve_skin_id(unit_id)
	if sid.is_empty() or not SpriteLibrary.has_skin(sid, star_level):
		return null
	var key := "%s|%d" % [sid, star_level]
	if _card_tex_cache.has(key):
		return _card_tex_cache[key]
	var tex: Texture2D = null
	var sf := SpriteLibrary.get_frames(sid, star_level)
	if sf != null and sf.has_animation("idle") and sf.get_frame_count("idle") > 0:
		tex = sf.get_frame_texture("idle", 0)
	_card_tex_cache[key] = tex
	return tex


func _build_skin() -> void:
	if data == null:
		return
	skin_id = resolve_skin_id(data.unit_id)
	if skin_id.is_empty() or not SpriteLibrary.has_skin(skin_id, star):
		return
	var sf := SpriteLibrary.get_frames(skin_id, star)
	if sf == null:
		return
	sprite = AnimatedSprite2D.new()
	sprite.name = "Skin"
	sprite.sprite_frames = sf
	sprite.centered = false  # offset = 발 기준 좌상단(SpriteLibrary.get_offset)
	var sc := SpriteLibrary.get_scale_for_height(skin_id, SKIN_HEIGHT_PX, star)
	sprite.scale = Vector2(sc, sc)
	sprite.position = Vector2(0.0, SKIN_FEET_Y)
	# flip_h는 캔버스 중심축 기준 반전이라 발 기준 offset은 바뀌지 않는다.
	sprite.flip_h = (team == 1) if SKIN_NATIVE_FACES_RIGHT else (team == 0)
	sprite.animation_finished.connect(_on_skin_anim_finished)
	add_child(sprite)
	_play("idle", 1.0)


## 스킨이 실제로 있는지(플레이트 대신 스프라이트를 그리는지).
func has_skin_sprite() -> bool:
	return sprite != null


func _battle_rate() -> float:
	if board == null:
		return 1.0
	if board.paused:
		return 0.0
	return float(board.speed_scale)


func _anim_len(anim: String) -> float:
	if sprite == null or sprite.sprite_frames == null or not sprite.sprite_frames.has_animation(anim):
		return 0.0
	if _len_cache.has(anim):
		return _len_cache[anim]
	var sf := sprite.sprite_frames
	var total := 0.0
	for i in sf.get_frame_count(anim):
		total += sf.get_frame_duration(anim, i)
	var v := total / maxf(sf.get_animation_speed(anim), 0.001)
	_len_cache[anim] = v
	return v


func _play(anim: String, rate: float) -> void:
	if sprite == null or sprite.sprite_frames == null or not sprite.sprite_frames.has_animation(anim):
		return
	_rate = rate
	if sprite.animation != anim:
		sprite.animation = anim
	sprite.offset = SpriteLibrary.get_offset(skin_id, anim, star)
	sprite.frame = 0
	sprite.frame_progress = 0.0
	sprite.play(anim)
	sprite.speed_scale = _rate * _battle_rate()


## 공격/스킬 액션을 논리 시간 logic_dur에 맞춰 재생한다. gif가 없으면 이동 포즈 + 절차적 돌진.
func start_action(anim: String, logic_dur: float) -> void:
	_lunge_proc = false
	if sprite == null:
		return
	var nat := _anim_len(anim)
	if nat > 0.0 and SpriteLibrary.has_real_state(skin_id, anim, star):
		_pose = anim
		_play(anim, nat / maxf(logic_dur, 0.05))
	else:
		_pose = "move"
		_lunge_proc = true
		_stop_bob()
		_play("move", 1.0)


## 평타 논리 길이. 스킨이 있으면 skill_1 gif 길이를 0.6~1.2초로 잡고 공속으로 나눈다.
func basic_duration() -> float:
	if sprite == null or not SpriteLibrary.has_real_state(skin_id, "skill_1", star):
		return AttackState.DURATION
	var base := clampf(_anim_len("skill_1"), SKIN_BASIC_MIN, SKIN_BASIC_MAX)
	return base / clampf(atk_speed_mult, 0.5, 2.0)


## 마나 스킨 길이. gif가 없으면 기본 0.9초.
func skill_duration(skill: SkillData) -> float:
	if sprite == null:
		return SkillState.DURATION
	var anim := skill_anim_name(skill)
	if not SpriteLibrary.has_real_state(skin_id, anim, star):
		return SkillState.DURATION
	return clampf(_anim_len(anim), SKIN_SKILL_MIN, SKIN_SKILL_MAX)


## 스킬 객체 -> 애니메이션 이름. 평타 skill_1, 스킬은 star 규칙(pick_skill)에 맞춰 skill_2 / skill_3.
func skill_anim_name(skill: SkillData) -> String:
	if data != null and skill != null:
		if skill == data.skill_3:
			return "skill_3"
		if skill == data.skill_2:
			return "skill_2"
	return "skill_1"


## 코인 타격 시점(논리 초). gif의 적중 프레임을 쓰고, 부족하면 빈 배열(호출측 기본값 사용).
func hit_times_for(anim: String, n: int, dur: float) -> Array:
	if sprite == null or not SpriteLibrary.has_real_state(skin_id, anim, star):
		return []
	var idx := anim.substr(6).to_int()
	var fr: Array[float] = SpriteLibrary.skill_hit_times(skin_id, idx, star)
	if fr.size() < n:
		return []
	fr.sort()
	var out: Array = []
	for i in n:
		out.append(fr[i] * dur)
	return out


func _sync_skin(delta: float) -> void:
	_hurt_t = maxf(0.0, _hurt_t - delta)
	var k := clampf(flash / 0.12, 0.0, 1.0)
	sprite.modulate = Color(1.0 + 0.9 * k, 1.0 + 0.9 * k, 1.0 + 0.9 * k, 1.0)
	sprite.speed_scale = _rate * _battle_rate()
	if _bob_tw != null and _bob_tw.is_valid():
		_bob_tw.set_speed_scale(maxf(_battle_rate(), 0.001))
	var acting := state == &"skill" or state == &"attack" or state == &"clash"
	z_index = visual_cell.y * ROW_Z + (CASTER_Z if acting else 0)
	if not alive:
		return
	# 절차적 돌진: 평타/스킬 중 unit.lunge 값만큼 상대 쪽으로 민다.
	if _lunge_proc and (state == &"skill" or state == &"attack"):
		sprite.position.x = lunge * (1.0 if team == 0 else -1.0)
	elif sprite.position.x != 0.0:
		sprite.position.x = 0.0
	var want := _pose
	match state:
		&"idle":
			want = "hurt" if _hurt_t > 0.0 else "idle"
		&"move":
			want = "hurt" if _hurt_t > 0.0 else "move"
		&"clash":
			want = "guard"
		&"stagger":
			want = "hurt"
	if want != "" and want != _pose:
		_pose = want
		_lunge_proc = false
		if want == "move":
			_play("move", 1.0)
			_start_bob()
		else:
			_stop_bob()
			_play(want, 1.0)


func _start_bob() -> void:
	_stop_bob()
	if sprite == null or not is_inside_tree():
		return
	_bob_tw = create_tween().set_loops()
	_bob_tw.tween_property(sprite, "position:y", SKIN_FEET_Y - 2.5, 0.16).set_trans(Tween.TRANS_SINE)
	_bob_tw.tween_property(sprite, "position:y", SKIN_FEET_Y, 0.16).set_trans(Tween.TRANS_SINE)


func _stop_bob() -> void:
	if _bob_tw != null and _bob_tw.is_valid():
		_bob_tw.kill()
	_bob_tw = null
	if sprite != null:
		sprite.position.y = SKIN_FEET_Y


## 액션 애니메이션이 끝나면 대기 포즈로 돌아간다(공격/스킬 상태 종료는 각 상태가 처리).
func _on_skin_anim_finished() -> void:
	if not is_instance_valid(self) or sprite == null or not alive:
		return
	var a := String(sprite.animation)
	if (a.begins_with("skill_") or a == "counter") and (state == &"idle" or state == &"move"):
		_pose = ""


# ---------- 위치 ----------

func place(c: Vector2i) -> void:
	cell = c
	visual_cell = c
	if board != null:
		board.grid.occupy(c, self)
	snap_to_cell()


func snap_to_cell() -> void:
	if board != null:
		position = board.grid.cell_to_world(cell)


## 논리 칸을 바꾼다(정지). 이동 중 시각 위치도 이 칸에 맞춘다.
func step_to(c: Vector2i) -> void:
	if board != null:
		board.grid.vacate(cell, self)
		cell = c
		board.grid.occupy(cell, self)
	else:
		cell = c
	visual_cell = c


## 아군 칸을 시각적으로 지나가는 중이면 true. 이때는 정지할 수 없다(decide가 이동을 유지시킨다).
func is_passing() -> bool:
	return visual_cell != cell


## 통과 중이면 시각 위치를 논리 칸으로 되돌린다(상태 전환 시 호출).
func end_passing() -> void:
	if is_passing():
		visual_cell = cell
		snap_to_cell()


func knockback_from(src: Unit) -> void:
	if board == null or src == null or not is_instance_valid(src):
		return
	var grid: BoardGrid = board.grid
	var d := Vector2i(signi(cell.x - src.cell.x), signi(cell.y - src.cell.y))
	if d == Vector2i.ZERO:
		d = Vector2i(-1 if team == 0 else 1, 0)
	var nc := cell + d
	if not grid.in_bounds(nc) or not grid.units_at(nc).is_empty():
		return
	step_to(nc)
	var tw := create_tween()
	tw.tween_property(self, "position", grid.cell_to_world(cell), 0.2)


# ---------- 상태 / 자원 ----------

func tick(dt: float) -> void:
	if not alive or machine == null:
		return
	atk_cd = maxf(0.0, atk_cd - dt)
	retarget_t = maxf(0.0, retarget_t - dt)
	flash = maxf(0.0, flash - dt)
	status.tick(dt)
	if not alive:
		return
	machine.update(dt)


## 다음 행동 상태 이름을 반환한다(idle / move / attack / skill).
func decide() -> StringName:
	if board == null or not alive:
		return &"idle"
	if retarget_t <= 0.0 or not target_valid():
		target = board.find_nearest_enemy(self)
		retarget_t = 0.5
	if target == null:
		return &"idle"
	# 아군 칸을 지나가는 중이면 정지할 수 없다(목적지까지 계속 이동).
	if is_passing():
		return &"move"
	var d := BoardGrid.chebyshev(cell, target.cell)
	if d <= attack_range:
		if mana >= max_mana:
			return &"skill"
		if atk_cd <= 0.0:
			return &"attack"
		return &"idle"
	return &"move"


func target_valid() -> bool:
	return target != null and is_instance_valid(target) and target.alive


func can_clash() -> bool:
	return state == &"idle" or state == &"attack" or state == &"move"


func gain_mana(v: float) -> void:
	mana = clampf(mana + v, 0.0, max_mana)


func add_sp(d: int) -> void:
	sp = clampi(sp + d, -MAX_SP, MAX_SP)


func basic_skill() -> SkillData:
	if data.skill_1 != null:
		return data.skill_1
	if _fallback_skill == null:
		_fallback_skill = SkillData.new()
		_fallback_skill.base_power = 5
		_fallback_skill.coin_power = 3
		_fallback_skill.coin_count = 1
	return _fallback_skill


## 마나 스킬: 1성은 skill_2, 2성 이상은 skill_3.
func pick_skill() -> SkillData:
	if star >= 2 and data.skill_3 != null:
		return data.skill_3
	if data.skill_2 != null:
		return data.skill_2
	return basic_skill()


func roll_one() -> bool:
	return randf() * 100.0 < clampf(50.0 + float(sp), 5.0, 95.0)


func roll_heads(skill: SkillData) -> Array:
	var out: Array = []
	for i in maxi(1, skill.coin_count):
		out.append(roll_one())
	return out


func current_atk() -> float:
	return float(data.base_atk) * float(STAR_MULT[star - 1]) * atk_mult


func coin_damage(skill: SkillData, heads: bool, power: float) -> float:
	var base := float(skill.base_power)
	if heads:
		base += float(skill.coin_power)
	var dmg := base * current_atk() / 50.0 * power
	if heads and crit_pct > 0.0 and randf() * 100.0 < crit_pct:
		dmg *= 1.5
	return dmg


## 코인 1회 타격. basic=true면 평타(출혈 4/화상 2 시너지 추가 적용).
func strike(tgt: Unit, skill: SkillData, heads: bool, power: float, basic: bool) -> void:
	if tgt == null or not is_instance_valid(tgt) or not tgt.alive or not alive:
		return
	var dmg := coin_damage(skill, heads, power)
	tgt.take_damage(dmg, self)
	if not tgt.alive:
		return
	_apply_keyword(tgt, skill)
	if basic and burn_tier >= 1:
		tgt.status.burn_interval = burn_interval
		tgt.status.apply(Enums.Keyword.BURN, 1 + burn_bonus, 2)


func _apply_keyword(tgt: Unit, skill: SkillData) -> void:
	var kw: int = skill.keyword_type
	if kw == Enums.Keyword.NONE:
		return
	if kw == Enums.Keyword.CHARGE:
		# 충전은 자기 자신에게 쌓인다.
		status.apply(kw, skill.potency_apply, 0)
		return
	var p: int = skill.potency_apply
	var c: int = skill.count_apply
	if kw == Enums.Keyword.BURN:
		p += burn_bonus
		tgt.status.burn_interval = burn_interval
	elif kw == Enums.Keyword.BLEED:
		p += bleed_bonus
		tgt.status.bleed_mult = bleed_mult
		tgt.status.bleed_heal_ratio = bleed_heal_ratio
		tgt.status.bleed_source_team = team
	tgt.status.apply(kw, p, c)


## 행동 시작 시 호출: 출혈 자가 피해 처리.
func on_action() -> void:
	if status == null or not alive:
		return
	var d := status.bleed_on_action()
	if d <= 0.0:
		return
	take_damage(d, null)
	if alive and status.bleed_heal_ratio > 0.0 and board != null:
		board.heal_lowest_ally(status.bleed_source_team, d * status.bleed_heal_ratio)


func take_damage(amount: float, source: Variant = null) -> void:
	if not alive or amount <= 0.0:
		return
	hp = maxf(0.0, hp - amount)
	stagger += amount
	flash = 0.12
	add_sp(-2)
	if source is Unit and source != self and is_instance_valid(source):
		last_attacker = source
	if board != null:
		board.popup(position + Vector2(0, -58), str(roundi(amount)), LimbusTheme.CRIMSON)
	if hp <= 0.0:
		die(last_attacker)
		return
	if sprite != null:
		_hurt_t = SKIN_HURT_TIME
		_pose = ""  # 다음 동기화에서 hurt 포즈를 처음부터 다시 재생
	if stagger_idx < data.stagger_thresholds.size():
		var need := float(data.stagger_thresholds[stagger_idx]) * max_hp
		if stagger >= need and state != &"clash" and state != &"dead" and state != &"stagger":
			stagger = 0.0
			stagger_idx += 1
			machine.change(&"stagger")


func die(killer: Variant) -> void:
	if not alive:
		return
	var bleeding := status.has(Enums.Keyword.BLEED)
	alive = false
	hp = 0.0
	target = null
	if board != null:
		board.on_unit_died(self, killer if is_instance_valid(killer) else null, bleeding)
	machine.change(&"dead")


func start_fade() -> void:
	if sprite != null:
		_stop_bob()
		_pose = "dead"
		_play("dead", 1.0)  # 'dead'가 없는 페르소나는 SpriteLibrary가 hurt로 대체한다
	var tw := create_tween()
	tw.tween_property(self, "modulate:a", 0.0, 0.8)
	tw.tween_callback(queue_free)


# ---------- 비주얼 ----------

func _sinner_color() -> Color:
	var sid: int = data.sinner_id
	if sid == Enums.Sinner.MEURSAULT:
		return Color("#d9d9d9")
	if sid == Enums.Sinner.DONQUIXOTE:
		return Color("#c1121f")
	if sid == Enums.Sinner.HEATHCLIFF:
		return Color("#2b6cb0")
	var c: Color = data.placeholder_color
	if c.a <= 0.01 or (c.r + c.g + c.b) < 0.05:
		return Color("#8a8a8a")
	return c


func _draw() -> void:
	if data == null:
		return
	if sprite != null:
		_draw_skin_hud()
		return
	var fnt: Font = ThemeDB.fallback_font
	var col := _sinner_color()
	var flip := team == 1
	# 플레이트는 칸(120x110) 안쪽 상단에 둔다. 이름은 플레이트 안에만 그리고, 상태 줄은 플레이트 아래 한 번만 그린다.
	var plate := Rect2(-40, -46, 80, 62)

	# 적은 좌우 반전 + 붉은 외곽선
	draw_set_transform(Vector2.ZERO, 0.0, Vector2(-1.0 if flip else 1.0, 1.0))
	LimbusTheme.draw_slanted_rect(self, plate, LimbusTheme.PANEL, LimbusTheme.CRIMSON if flip else col, 10.0)
	draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)

	if flash > 0.0:
		draw_rect(plate, Color(1, 1, 1, clampf(flash / 0.12, 0.0, 1.0) * 0.45))

	var initial := "?"
	if data.display_name != "":
		initial = data.display_name.substr(0, 1)
	draw_string(fnt, Vector2(-40, -8), initial, HORIZONTAL_ALIGNMENT_CENTER, 80.0, 34, col)

	# 이름표(플레이트 안 하단). 폰트를 작게 해 이웃 칸과 겹치지 않게 한다.
	draw_string(fnt, Vector2(-40, 13), data.display_name, HORIZONTAL_ALIGNMENT_CENTER, 80.0, 10, LimbusTheme.BONE)

	# 성급 별 (플레이트 왼쪽 위 안쪽)
	for i in star:
		draw_circle(Vector2(-33.0 + float(i) * 8.0, -38.0), 2.8, LimbusTheme.GOLD)

	# SP 인디케이터 (플레이트 오른쪽 위 안쪽)
	var sp_col := LimbusTheme.SP_BLUE if sp >= 0 else LimbusTheme.CRIMSON
	draw_circle(Vector2(28, -38), 8.0, sp_col)
	draw_string(fnt, Vector2(12, -34), str(sp), HORIZONTAL_ALIGNMENT_CENTER, 32.0, 9, LimbusTheme.BONE)

	# 체력 / 마나 바 (플레이트 하단)
	var hp_ratio := clampf(hp / max_hp, 0.0, 1.0) if max_hp > 0.0 else 0.0
	draw_rect(Rect2(-40, 19, 80, 5), LimbusTheme.PANEL_LIGHT)
	draw_rect(Rect2(-40, 19, 80.0 * hp_ratio, 5), LimbusTheme.HP_GREEN)
	draw_rect(Rect2(-40, 26, 80, 3), LimbusTheme.PANEL_LIGHT)
	draw_rect(Rect2(-40, 26, 80.0 * clampf(mana / max_mana, 0.0, 1.0), 3), LimbusTheme.MANA)

	# 상태이상 줄 (플레이트 아래, 한 줄에만)
	var cx := -40.0
	if status.has(Enums.Keyword.BURN):
		draw_string(fnt, Vector2(cx, 42), "화 %d" % int(status.potency.get(Enums.Keyword.BURN, 0)), HORIZONTAL_ALIGNMENT_LEFT, -1, 10, LimbusTheme.CRIMSON)
		cx += 26.0
	if status.has(Enums.Keyword.BLEED):
		draw_string(fnt, Vector2(cx, 42), "출 %d" % int(status.potency.get(Enums.Keyword.BLEED, 0)), HORIZONTAL_ALIGNMENT_LEFT, -1, 10, LimbusTheme.BONE)
		cx += 26.0
	var ch := status.charge()
	if ch > 0:
		draw_string(fnt, Vector2(cx, 42), "충 %d" % ch, HORIZONTAL_ALIGNMENT_LEFT, -1, 10, LimbusTheme.GOLD)

	if state == &"clash":
		draw_rect(plate.grow(3.0), LimbusTheme.GOLD, false, 2.0)
	elif state == &"stagger":
		draw_string(fnt, Vector2(-40, 56), "STAGGER", HORIZONTAL_ALIGNMENT_CENTER, 80.0, 10, LimbusTheme.GOLD)


## 스킨 유닛 HUD. 스프라이트 머리 위에 이름/별/SP, 발 아래에 체력·마나 바, 왼쪽에 상태이상 칩을 둔다.
func _draw_skin_hud() -> void:
	var fnt: Font = ThemeDB.fallback_font
	var top := SKIN_FEET_Y - SKIN_HEIGHT_PX   # 아이들 머리 위치
	# 이름은 한 번만(머리 위 중앙)
	draw_string_outline(fnt, Vector2(-40, top - 6), data.display_name, HORIZONTAL_ALIGNMENT_CENTER, 80.0, 10, 3, Color(0, 0, 0, 0.85))
	draw_string(fnt, Vector2(-40, top - 6), data.display_name, HORIZONTAL_ALIGNMENT_CENTER, 80.0, 10, LimbusTheme.BONE)
	# 성급 별 (왼쪽 위)
	for i in star:
		draw_circle(Vector2(-54.0 + float(i) * 7.0, top - 10.0), 2.6, LimbusTheme.GOLD)
	# SP (오른쪽 위)
	var sp_col := LimbusTheme.SP_BLUE if sp >= 0 else LimbusTheme.CRIMSON
	draw_circle(Vector2(50, top - 10.0), 6.5, sp_col)
	draw_string(fnt, Vector2(40, top - 6.5), str(sp), HORIZONTAL_ALIGNMENT_CENTER, 20.0, 8, LimbusTheme.BONE)
	# 체력 / 마나 바 (발 아래)
	var hp_ratio := clampf(hp / max_hp, 0.0, 1.0) if max_hp > 0.0 else 0.0
	draw_rect(Rect2(-40, 44, 80, 4), LimbusTheme.PANEL_LIGHT)
	draw_rect(Rect2(-40, 44, 80.0 * hp_ratio, 4), LimbusTheme.HP_GREEN)
	draw_rect(Rect2(-40, 50, 80, 3), LimbusTheme.PANEL_LIGHT)
	draw_rect(Rect2(-40, 50, 80.0 * clampf(mana / max_mana, 0.0, 1.0), 3), LimbusTheme.MANA)
	# 상태이상 칩 (왼쪽 몸통 옆, 세로로 쌓음)
	var cy := -40.0
	if status.has(Enums.Keyword.BURN):
		draw_string_outline(fnt, Vector2(-58, cy), "화 %d" % int(status.potency.get(Enums.Keyword.BURN, 0)), HORIZONTAL_ALIGNMENT_LEFT, -1, 9, 2, Color(0, 0, 0, 0.85))
		draw_string(fnt, Vector2(-58, cy), "화 %d" % int(status.potency.get(Enums.Keyword.BURN, 0)), HORIZONTAL_ALIGNMENT_LEFT, -1, 9, LimbusTheme.CRIMSON)
		cy += 11.0
	if status.has(Enums.Keyword.BLEED):
		draw_string_outline(fnt, Vector2(-58, cy), "출 %d" % int(status.potency.get(Enums.Keyword.BLEED, 0)), HORIZONTAL_ALIGNMENT_LEFT, -1, 9, 2, Color(0, 0, 0, 0.85))
		draw_string(fnt, Vector2(-58, cy), "출 %d" % int(status.potency.get(Enums.Keyword.BLEED, 0)), HORIZONTAL_ALIGNMENT_LEFT, -1, 9, LimbusTheme.BONE)
		cy += 11.0
	var ch := status.charge()
	if ch > 0:
		draw_string_outline(fnt, Vector2(-58, cy), "충 %d" % ch, HORIZONTAL_ALIGNMENT_LEFT, -1, 9, 2, Color(0, 0, 0, 0.85))
		draw_string(fnt, Vector2(-58, cy), "충 %d" % ch, HORIZONTAL_ALIGNMENT_LEFT, -1, 9, LimbusTheme.GOLD)
	if state == &"clash":
		draw_arc(Vector2(0, SKIN_FEET_Y), 34.0, 0.0, TAU, 24, LimbusTheme.GOLD, 2.0)
	elif state == &"stagger":
		draw_string(fnt, Vector2(-40, -20.0), "STAGGER", HORIZONTAL_ALIGNMENT_CENTER, 80.0, 9, LimbusTheme.GOLD)
