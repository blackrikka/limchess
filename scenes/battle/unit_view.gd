class_name Unit
extends Node2D
## 전장 유닛. 스탯, 전투 파이프라인(코인 타격 · 피해 · 보호막 · 흐트러짐), 플레이트/칩 드로잉을 담당한다.
## 상태 로직은 scripts/fsm/*.gd, 키워드 상태는 scripts/combat/status_component.gd.
## 코인 처리 순서는 KEYWORD_DESIGN §1.5, 호스트 프로토콜은 §10.0을 따른다.

const STAR_MULT := [1.0, 1.8, 3.2]
const MAX_SP := 45
## 스킨 유닛: 아이들 스프라이트를 이 높이(화면 px)로 그리고, 발 위치는 칸 중심 기준 아래쪽.
const SKIN_HEIGHT_PX := 120.0
const SKIN_FEET_Y := 44.0
## 원본 스프라이트의 공격 방향은 오른쪽. 아군은 그대로, 적은 좌우 반전.
const SKIN_NATIVE_FACES_RIGHT := true
const SKIN_OVERRIDE_KEY := "__skin_all__"
const SKIN_HURT_TIME := 0.2
const SKIN_BASIC_MIN := 0.6
const SKIN_BASIC_MAX := 1.2
## 스킬 gif도 0.6~1.2초 안에 들어가도록 재생 배율을 맞춘다(원본이 짧으면 느리게, 길면 빠르게).
const SKIN_SKILL_MIN := 0.6
const SKIN_SKILL_MAX := 1.2
## HUD(바·칩·이름)는 같은 행의 스프라이트보다 위, 아랫줄 스프라이트보다도 위에 그린다(z 상대값).
const SKIN_HUD_Z := 19
const ROW_Z := 10
const CASTER_Z := 5

## 전투 배율 (KEYWORD_DESIGN §1.5, §3, §2.x)
const STAGGER_VULN_MULT := 1.25      # X2 경직 취약: 경직·기절 대상이 받는 코인 피해
const SHATTER_MULT := 1.30           # 진동 T3 파쇄: 받는 코인 피해
const BANQUET_MULT := 1.35           # 출혈 T3 붉은 연회: 출혈 대상에 쓰는 스킬 위력
const CHARGE_X4_MIN := 10            # X4 과전류: 이 이상 소모한 스킬의 마지막 코인이 진동 폭발
const RUPTURE_CRIT_P := 10           # 파열 T3 쾌감: 파열 p 이상 대상의 코인은 확정 치명
const SHIELD_CAP_RATIO := 0.25       # 보호막 상한(최대 HP 비율)
const CHARGE_SHIELD_RATIO := 0.12    # 충전 T2: 소모 시 최대 HP 비율 보호막
const CHARGE_SHIELD_DUR := 5.0
const CHARGE_MANA_MULT := 1.2        # 충전 T2: 충전 유닛 마나 획득 배율
const STAGGER_DUR := 1.2             # HP 경직 기본 지속
const GAUGE_HINT := 0.7              # 진동 게이지 힌트 표시 임계

## 칩(§1.3)
const CHIP_W := 30.0
const CHIP_H := 11.0
const CHIP_MAX := 4
## 팝업 기준점(유닛 원점 기준 y): 플레이트 윗변 바로 위(플레이트 밖). 스킨 유닛은 이름표 위(아이들 머리 위 POPUP_SKIN_GAP).
const POPUP_PLATE_Y := -50.0
const POPUP_SKIN_GAP := 32.0
## 직접 피해 숫자: 흰색, 치명은 노란색 큰 글씨. 키워드 피해는 키워드 색을 살짝 밝혀 어두운 적 배경에서도 읽히게 한다.
const DMG_COL := Color("#fff6e0")
const DMG_CRIT_COL := Color("#ffe27a")
const KW_POPUP_LIGHTEN := 0.25
const CHIP_KWS := [1, 2, 3, 4, 5, 6, 7]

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
## 자기 팀 시너지 컨텍스트(WP-C가 build_team 결과를 주입). status.own_ctx와 같은 객체여야 한다.
var syn: TeamSynergy = null

# 스탯 배율 (기프트 합산). 키워드 단계 수치는 syn에서 읽는다.
var hp_mult := 1.0
var atk_mult := 1.0
var atk_speed_mult := 1.0
var crit_pct := 0.0
var burn_bonus := 0
var bleed_bonus := 0
var skill_power_mult := 1.0     # W사 등 스킬 위력 배율(WP-C 설정)

# 보호막 · 진동 · 흐트러짐
var shield := 0.0
var shield_t := 0.0
var tremor_gauge := 0.0
var stun_immune_t := 0.0
var stagger_dur := STAGGER_DUR

# 행동 카운터 · 기록
var action_seq := 0              # 행동마다 +1 (파열/침잠의 행동당 판정용)
var basic_hits := 0              # 평타 누적 횟수 (진동 T1 3회째 폭발)
var last_charge_used := 0        # 마지막 스킬 시전에서 실제 소모한 충전량 (X4 판정)
## 이 유닛이 상대에게 가한 HP 피해(실제 감소분). 키: "direct"(코인) 또는 Keyword 값.
var dealt: Dictionary = {}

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
var _neutral_foe: TeamSynergy = null

# 스프라이트(스킨) 연출. sprite가 null이면 기존 플레이트 드로잉을 쓴다.
var skin_id := ""
## 스프라이트 재생 컴포넌트(scenes/battle/unit_sprite.gd). 스킨이 없으면 null이고 플레이트를 그린다.
var view: UnitSprite = null
var _hud: Node2D = null      # 스킨 유닛의 HUD(바·칩·이름). 스프라이트보다 위에 그리려고 자식 노드로 둔다.
var _lunge_proc := false     # 스킬 gif가 없을 때: 이동 포즈 + 절차적 돌진

## 내부 AnimatedSprite2D(테스트·스크린샷용). 스킨이 없으면 null.
var sprite: AnimatedSprite2D:
	get:
		return view.anim_node() if view != null else null


## unit_data: UnitData, gift_list: Array[String], modifiers: 전투 변조 사전.
func setup(unit_data: UnitData, star_level: int, team_id: int, gift_list: Array, modifiers: Dictionary) -> void:
	data = unit_data
	star = clampi(star_level, 1, 3)
	team = team_id
	gifts = gift_list.duplicate()
	alive = true
	sp = 0
	shield = 0.0
	shield_t = 0.0
	tremor_gauge = 0.0
	stun_immune_t = 0.0
	stagger_dur = STAGGER_DUR
	action_seq = 0
	basic_hits = 0
	last_charge_used = 0
	dealt = {}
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
	status = StatusComponent.new(self)
	# 기본 시너지 컨텍스트(중립). WP-C의 전투 시작 주입이 이 값을 덮어쓴다.
	syn = TeamSynergy.neutral(team)
	status.own_ctx = syn
	status.foe_ctx = TeamSynergy.neutral(1 - team)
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
		# 유닛 ID(예: lcb_gregor)를 주면 skins.json으로 persona로 바꾼다. persona 키는 그대로 쓴다.
		var persona := _skin_override
		if SpriteLibrary._skins.has(persona):
			persona = String(SpriteLibrary._skins[persona])
		SpriteLibrary._skins[SKIN_OVERRIDE_KEY] = persona
		if not SpriteLibrary.has_skin(SKIN_OVERRIDE_KEY):
			push_warning("skin-all: persona '%s' has no assets (placeholder used)" % persona)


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
	view = UnitSprite.new()
	view.name = "Skin"
	add_child(view)
	# 원본은 오른쪽을 본다(SKIN_NATIVE_FACES_RIGHT). 아군은 그대로, 적은 반전.
	var right := (team == 0) == SKIN_NATIVE_FACES_RIGHT
	if not view.setup(skin_id, star, right, SKIN_HEIGHT_PX):
		view.queue_free()
		view = null
		skin_id = ""
		return
	view.set_feet(Vector2(0.0, SKIN_FEET_Y))
	_hud = Node2D.new()
	_hud.name = "Hud"
	_hud.z_index = SKIN_HUD_Z
	add_child(_hud)
	_hud.draw.connect(_draw_skin_hud.bind(_hud))


## 스킨이 실제로 있는지(플레이트 대신 스프라이트를 그리는지).
func has_skin_sprite() -> bool:
	return sprite != null


func _battle_rate() -> float:
	if board == null:
		return 1.0
	if board.paused:
		return 0.0
	return float(board.speed_scale)


## 상태 진입점(FSM 상태가 enter에서 부른다). 스킨이 없으면 무시. idle/move/clash/stagger/dead는 절차적 돌진을 끈다.
func pose(pose_name: StringName) -> void:
	if view == null:
		return
	if pose_name in [&"idle", &"move", &"clash", &"stagger", &"dead"]:
		_lunge_proc = false
	# 합(clash)·경직·사망은 잠금 중이어도 바로 적용한다. 대기/이동은 잠금이 끝날 때까지 보류된다.
	view.play_state(pose_name, 1.0, pose_name in [&"clash", &"stagger", &"dead"])


## 공격/스킬 액션을 논리 시간 logic_dur에 맞춰 재생한다. gif가 없으면 이동 포즈 + 절차적 돌진.
func start_action(anim: String, logic_dur: float) -> void:
	_lunge_proc = false
	if view == null:
		return
	if view.play_action(StringName(anim), logic_dur):
		return
	_lunge_proc = true
	view.play_state(&"move", 1.0, true)


## 평타 논리 길이. 스킨이 있으면 skill_1 gif 길이를 0.6~1.2초로 잡고 공속으로 나눈다.
func basic_duration() -> float:
	if view == null or not SpriteLibrary.has_real_state(skin_id, "skill_1", star):
		return AttackState.DURATION
	var base := clampf(view.natural_length(&"skill_1"), SKIN_BASIC_MIN, SKIN_BASIC_MAX)
	return base / clampf(attack_speed(), 0.5, 2.0)


## 마나 스킨 길이. gif가 없으면 기본 0.9초.
func skill_duration(skill: SkillData) -> float:
	if view == null:
		return SkillState.DURATION
	var anim := skill_anim_name(skill)
	if not SpriteLibrary.has_real_state(skin_id, anim, star):
		return SkillState.DURATION
	return clampf(view.natural_length(StringName(anim)), SKIN_SKILL_MIN, SKIN_SKILL_MAX)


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


## 매 프레임: 배속, 흰색 플래시, 절차적 돌진, z 순서를 맞추고 스프라이트 타이머를 진행한다.
## 포즈 전환은 FSM 상태 진입점(pose / start_action / hurt)이 맡으므로 여기서는 상태를 읽지 않는다.
func _sync_skin(delta: float) -> void:
	if view == null:
		return
	view.set_time_rate(_battle_rate())
	view.set_flash(flash / 0.12)
	var acting := state == &"skill" or state == &"attack" or state == &"clash"
	z_index = visual_cell.y * ROW_Z + (CASTER_Z if acting else 0)
	var proc := _lunge_proc and alive and (state == &"skill" or state == &"attack")
	view.set_lunge(lunge * (1.0 if team == 0 else -1.0) if proc else 0.0)
	view.advance(delta)
	if _hud != null:
		_hud.queue_redraw()


## 합에서 진 쪽: 넉백 직후 counter(없으면 hurt)를 잠금 재생한다. knockback_from 이 맨 앞에서 부른다.
func _clash_recoil() -> void:
	if view == null:
		return
	# counter는 원본이 있을 때만(스킬 gif로 대체하지 않는다). 없으면 hurt를 짧게 보여 준다.
	if SpriteLibrary.has_real_state(skin_id, "counter", star) and view.play_once(&"counter", UnitSprite.COUNTER_TIME):
		return
	view.play_once(&"hurt", UnitSprite.HURT_TIME)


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
	_clash_recoil()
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
	stun_immune_t = maxf(0.0, stun_immune_t - dt)
	if shield_t > 0.0:
		shield_t = maxf(0.0, shield_t - dt)
		if shield_t <= 0.0 and shield > 0.0:
			shield = 0.0
			EventBus.shield_changed.emit(self, shield)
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


func is_stunned() -> bool:
	return state == &"stagger"


## 공속 = 기프트 배율 × 호흡 T2 중첩 배율.
func attack_speed() -> float:
	return atk_speed_mult * status.atk_speed_mult()


func gain_mana(v: float) -> void:
	var amt := v
	if amt > 0.0 and _own_syn().kw(Enums.Keyword.CHARGE) >= 2 and _has_kw(Enums.Keyword.CHARGE):
		amt *= CHARGE_MANA_MULT
	mana = clampf(mana + amt, 0.0, max_mana)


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


# ---------- 키워드 · 시너지 조회 ----------

func _own_syn() -> TeamSynergy:
	if syn == null:
		syn = TeamSynergy.neutral(team)
	return syn


## 공격형 상태의 상대 팀 컨텍스트(이 유닛을 공격하는 쪽이 아니라, 이 유닛의 상태를 건 쪽).
func _foe_syn() -> TeamSynergy:
	if status != null and status.foe_ctx != null:
		return status.foe_ctx
	if _neutral_foe == null:
		_neutral_foe = TeamSynergy.neutral(1 - team)
	return _neutral_foe


func _has_kw(kw: int) -> bool:
	return data != null and data.keyword_tags.has(kw)


# ---------- 전투: 위력 (§1.5 2단계) ----------

## 스킬 1회(또는 코인 1개)의 위력 배율.
## - skill_part: W사 배율 × 충전(consume=true면 실제 소모, 스킬 시전마다 한 번만 호출).
## - tgt가 있으면 대상 요인(경직 취약 ×1.25, 파쇄 ×1.30, 붉은 연회 ×1.35)을 곱한다. tgt=null이면 스킬 요인만 반환.
## 합(Clash) 총합은 compute_power(skill, null, false, false)를 곱하고, 승자만 consume=true로 호출한다.
func compute_power(skill: SkillData, tgt: Unit = null, basic: bool = false, consume: bool = false) -> float:
	var is_basic := basic or skill == null
	var m := _skill_part(is_basic, consume)
	if tgt != null and is_instance_valid(tgt):
		m *= _target_part(tgt, is_basic)
	return m


func _skill_part(basic: bool, consume: bool) -> float:
	if basic:
		return 1.0
	var s := _own_syn()
	var cap := s.charge_cap()
	var m := skill_power_mult
	if consume:
		var n := status.consume_charge(cap)
		last_charge_used = n
		if n > 0:
			m *= 1.0 + s.charge_k() * float(n)
			_popup("충전 소모", LimbusTheme.GOLD)
			if s.kw(Enums.Keyword.CHARGE) >= 2:
				add_shield(float(max_hp) * CHARGE_SHIELD_RATIO, CHARGE_SHIELD_DUR)
	else:
		last_charge_used = 0
		m *= 1.0 + s.charge_k() * float(mini(status.charge(), cap))
	return m


func _target_part(tgt: Unit, basic: bool) -> float:
	var m := 1.0
	if tgt.is_stunned():
		m *= STAGGER_VULN_MULT
	if tgt.status != null and tgt.status.shatter_t > 0.0:
		m *= SHATTER_MULT
	if _banquet(tgt, basic):
		m *= BANQUET_MULT
	return m


## 붉은 연회(출혈 T3): 출혈 팀의 스킬이 출혈 보유 대상에 적중.
func _banquet(tgt: Unit, basic: bool) -> bool:
	return not basic and _own_syn().kw(Enums.Keyword.BLEED) >= 3 and tgt.status.has(Enums.Keyword.BLEED)


# ---------- 전투: 코인 타격 (§1.5 전체 순서) ----------

## 코인 1회 타격. heads는 호출자가 굴린 값(경직/기절 대상이면 내부에서 true로 강제).
## power는 스킬 요인 배율(compute_power(…, consume=true) 결과, 평타는 1.0). 대상 요인은 내부에서 곱한다.
func strike(tgt: Unit, skill: SkillData, heads: bool, power: float, basic: bool, coin_idx: int = 0, coin_total: int = 1) -> void:
	if tgt == null or not is_instance_valid(tgt) or not tgt.alive or not alive:
		return
	var is_last := coin_idx >= coin_total - 1
	var own := _own_syn()
	# 1. 경직·기절 대상은 전부 앞면 (X2)
	if tgt.is_stunned():
		heads = true
	# 2. 위력 = 스킬 요인 × 대상 요인
	var pw := power * _target_part(tgt, basic)
	var base := float(skill.base_power) + (float(skill.coin_power) if heads else 0.0)
	var dmg := base * current_atk() / 50.0 * pw
	# 3. 치명: 앞면 crit_pct + 호흡 4×p, 파열 T3 쾌감이면 100%. 명경지수는 피해 보정.
	var chance := (crit_pct if heads else 0.0) + status.crit_bonus_pct()
	if own.kw(Enums.Keyword.RUPTURE) >= 3 and tgt.status.get_potency(Enums.Keyword.RUPTURE) >= RUPTURE_CRIT_P:
		chance = 100.0
	var crit := chance > 0.0 and randf() * 100.0 < chance
	if crit:
		dmg *= own.crit_mult() + status.crit_overflow_bonus(chance)
		status.on_crit()
		_popup("치명!", KeywordRules.CHIP[Enums.Keyword.POISE][1], true)
	if coin_idx == 0 and _banquet(tgt, basic):
		_popup("연회", LimbusTheme.CRIMSON)
	# 4. 피해 (보호막 → HP → SP −2 → 경직 누적은 take_damage 내부)
	tgt.take_damage(dmg, self, {"coin": true, "crit": crit, "kw": 0, "credit": self,
		"stagger_mult": 1.0, "label": ""})
	if crit:
		EventBus.crit_landed.emit(self, tgt, dmg)
	if not tgt.alive:
		return
	# 5. 대상의 파열 → 침잠 (코인 수신, 행동당 1회 소모 규칙은 status 내부)
	tgt.status.on_coin_received(self, action_seq)
	if not tgt.alive:
		return
	# 6. 키워드 부여 (kw_trigger 규칙)
	_apply_keyword(tgt, skill, heads, is_last)
	# 6'. 시너지 평타 훅 (리우 T2: 평타 앞면 코인이 화상 부여). 평타 코인에만.
	if basic:
		SynergyEffects.after_basic_coin(self, tgt, heads)
	# 7. 마지막 코인: 진동 폭발(burst 스킬 · X4 과전류) → 침잠 쇄도(surge 스킬, 침잠 T3)
	if is_last and tgt.alive:
		var x4 := not basic and last_charge_used >= CHARGE_X4_MIN and tgt.status.has(Enums.Keyword.TREMOR)
		if skill.burst or x4:
			tgt.status.tremor_burst(self)
		if tgt.alive and skill.surge and own.kw(Enums.Keyword.SINKING) >= 3:
			tgt.status.sinking_surge(self)
	# 8. X3 급소의 피: 치명 적중이 출혈 대상에 닿으면 출혈 c +1
	if crit and tgt.alive and tgt.status.has(Enums.Keyword.BLEED):
		tgt.status.apply(Enums.Keyword.BLEED, 0, 1, self)


func _apply_keyword(tgt: Unit, skill: SkillData, heads: bool, is_last: bool) -> void:
	var kw: int = skill.keyword_type
	if kw == Enums.Keyword.NONE:
		return
	var trig: int = skill.kw_trigger
	if trig == KeywordRules.Trigger.HEADS and not heads:
		return
	if trig == KeywordRules.Trigger.LAST and not is_last:
		return
	var p: int = skill.potency_apply
	var c: int = skill.count_apply
	if kw == Enums.Keyword.BURN:
		p += burn_bonus
	elif kw == Enums.Keyword.BLEED:
		p += bleed_bonus
	if KeywordRules.is_self_keyword(kw):
		status.apply(kw, p, c, self)
	else:
		tgt.status.apply(kw, p, c, self)


## 행동 시작: 행동 seq 증가 + 출혈 발동(평타 1, 스킬 코인 수). AttackState/SkillState가 호출한다.
func begin_action(procs: int) -> void:
	action_seq += 1
	if status != null and alive:
		status.on_action(procs)


# ---------- 피해 · 보호막 · 흐트러짐 ----------

## 보호막(비중첩: 큰 값·긴 시간으로 갱신, 최대 HP 25% 상한).
func add_shield(amount: float, dur: float) -> void:
	if not alive or amount <= 0.0:
		return
	shield = minf(maxf(shield, amount), max_hp * SHIELD_CAP_RATIO)
	shield_t = maxf(shield_t, dur)
	EventBus.shield_changed.emit(self, shield)


## 피해 처리. info 키(모두 선택): kw(0=코인), coin, crit, credit(기록 귀속, 없으면 source),
## stagger_mult(기본 1.0, 상태 0.5), no_sp(상태 true), label(팝업 접두).
func take_damage(amount: float, source: Variant = null, info: Dictionary = {}) -> void:
	if not alive or amount <= 0.0:
		return
	var kw := int(info.get("kw", 0))
	var no_sp := bool(info.get("no_sp", false))
	var stagger_mult := float(info.get("stagger_mult", 1.0))
	var label := String(info.get("label", ""))
	var has_credit := info.has("credit")
	var credit: Variant = info["credit"] if has_credit else source
	var dmg := amount
	# 1) 보호막 흡수
	if shield > 0.0:
		var absorbed := minf(shield, dmg)
		shield -= absorbed
		dmg -= absorbed
		if shield <= 0.0:
			shield = 0.0
			shield_t = 0.0
		EventBus.shield_changed.emit(self, shield)
	# 2) HP
	var hp_before := hp
	hp = maxf(0.0, hp - dmg)
	var lost := hp_before - hp
	# 3) SP / 경직 누적
	flash = 0.12
	if not no_sp:
		add_sp(-2)
	stagger += dmg * stagger_mult
	# 4) 기록
	if source is Unit and source != self and is_instance_valid(source):
		last_attacker = source
	if credit is Unit and is_instance_valid(credit) and lost > 0.0:
		var key: Variant = "direct" if kw == 0 else kw
		var rec: Dictionary = credit.dealt
		rec[key] = float(rec.get(key, 0.0)) + lost
	# 5) 팝업: 키워드 피해는 키워드 색·접두, 코인은 붉은색 숫자
	var shown := roundi(dmg)
	if shown > 0:
		var crit_hit := bool(info.get("crit", false))
		if kw > 0:
			var lab := label if label != "" else str(KeywordRules.POPUP_LABEL.get(kw, ""))
			var col: Color = (KeywordRules.CHIP[kw][1] as Color).lerp(Color.WHITE, KW_POPUP_LIGHTEN)
			_popup_num(lab + " ", shown, col, crit_hit)
		else:
			_popup_num("", shown, DMG_CRIT_COL if crit_hit else DMG_COL, crit_hit)
	# 6) 사망 / HP 경직
	var killer: Variant = credit if has_credit else (source if source is Unit else last_attacker)
	if hp <= 0.0:
		die(killer)
		return
	if view != null:
		view.hurt(SKIN_HURT_TIME)
	if stagger_idx < data.stagger_thresholds.size():
		var need := float(data.stagger_thresholds[stagger_idx]) * max_hp
		if stagger >= need and state != &"clash" and state != &"dead" and state != &"stagger":
			stagger = 0.0
			stagger_idx += 1
			stagger_dur = STAGGER_DUR
			stun_immune_t = maxf(stun_immune_t, KeywordRules.STUN_IMMUNE)
			_popup("흐트러짐!", LimbusTheme.GOLD)
			machine.change(&"stagger")


## 흐트러짐(기절). 공용 4초 면역(stun_immune_t)이 끝나기 전에는 실패(false). 성공 시 지속 dur(보스 ×0.5).
func stun(dur: float, src = null) -> bool:
	if not alive or stun_immune_t > 0.0:
		return false
	if state == &"clash" or state == &"dead":
		return false
	var d := dur * (KeywordRules.BOSS_STATUS_MULT if KeywordRules.is_boss(self) else 1.0)
	stagger_dur = d
	stun_immune_t = KeywordRules.STUN_IMMUNE
	pending_skill = {}
	machine.change(&"stagger")
	EventBus.unit_stunned.emit(self, d)
	_popup("흐트러짐!", LimbusTheme.GOLD)
	return true


## 진동 게이지 누적. 1.0 이상이면 stun(1.2) 후 0. 기절 중·면역 중에는 0.99에서 정지.
func add_tremor_gauge(frac: float) -> void:
	if frac <= 0.0 or not alive:
		return
	if is_stunned() or stun_immune_t > 0.0:
		tremor_gauge = minf(tremor_gauge + frac, 0.99)
		return
	tremor_gauge += frac
	if tremor_gauge >= 1.0:
		if stun(KeywordRules.STUN_DURATION):
			tremor_gauge = 0.0
		else:
			tremor_gauge = 0.99


func die(killer: Variant = null) -> void:
	if not alive:
		return
	var snap: Dictionary = status.snapshot() if status != null else {}
	alive = false
	hp = 0.0
	target = null
	if board != null:
		board.on_unit_died(self, killer if is_instance_valid(killer) else null, snap)
	machine.change(&"dead")


## 사망 연출: 'dead' 포즈(원본이 없으면 SpriteLibrary가 hurt 프레임으로 대체)를 멈춰 두고 페이드 아웃.
func start_fade() -> void:
	if view != null:
		view.play_state(&"dead", 1.0, true)
	var tw := create_tween()
	tw.tween_property(self, "modulate:a", 0.0, 0.8)
	tw.tween_callback(queue_free)


## 전투 팝업(보드 위, 이 유닛 스택에 쌓인다). 보드가 없으면 무시한다. 숫자 없는 이벤트용.
func _popup(text: String, color: Color, big: bool = false) -> void:
	if board != null and board.has_method("popup_unit"):
		board.popup_unit(self, popup_anchor(), text, -1, color, big)


## 숫자 팝업(피해). 같은 유닛·같은 접두가 짧은 간격으로 이어지면 보드가 숫자를 합친다.
func _popup_num(prefix: String, value: int, color: Color, big: bool = false) -> void:
	if board != null and board.has_method("popup_unit"):
		board.popup_unit(self, popup_anchor(), prefix, value, color, big)


## 팝업 기준점(유닛 원점 기준). 플레이트 위쪽이며 플레이트 아래로는 내려가지 않는다.
func popup_anchor() -> Vector2:
	return Vector2(0.0, _skin_head_y() - POPUP_SKIN_GAP if view != null else POPUP_PLATE_Y)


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


## SP 원 색. 침잠 우울 구간(SP ≤ 임계)이면 남색.
func _sp_color() -> Color:
	if status != null and status.has(Enums.Keyword.SINKING):
		var thr := -45
		if status.foe_ctx != null:
			thr = status.foe_ctx.sink_threshold()
		if sp <= thr:
			return Color("#1f2f66")
	return LimbusTheme.SP_BLUE if sp >= 0 else LimbusTheme.CRIMSON


func _draw() -> void:
	if data == null:
		return
	if view != null:
		return  # 스킨 유닛의 HUD는 _hud 자식이 그린다(스프라이트 위 z).
	var fnt: Font = ThemeDB.fallback_font
	var col := _sinner_color()
	var flip := team == 1
	# 플레이트는 칸(120x110) 안쪽 상단에 둔다. 이름은 플레이트 안에만 그리고, 칩 줄은 플레이트 아래 한 번만 그린다.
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
	draw_circle(Vector2(28, -38), 8.0, _sp_color())
	draw_string(fnt, Vector2(12, -34), str(sp), HORIZONTAL_ALIGNMENT_CENTER, 32.0, 9, LimbusTheme.BONE)

	# 체력 / 마나 바 (플레이트 하단). 보호막은 HP 바 위 흰색 덧칠.
	var hp_ratio := clampf(hp / max_hp, 0.0, 1.0) if max_hp > 0.0 else 0.0
	draw_rect(Rect2(-40, 19, 80, 5), LimbusTheme.PANEL_LIGHT)
	draw_rect(Rect2(-40, 19, 80.0 * hp_ratio, 5), LimbusTheme.HP_GREEN)
	_draw_shield_bar(self, Vector2(-40, 19), hp_ratio, 5.0)
	draw_rect(Rect2(-40, 26, 80, 3), LimbusTheme.PANEL_LIGHT)
	draw_rect(Rect2(-40, 26, 80.0 * clampf(mana / max_mana, 0.0, 1.0), 3), LimbusTheme.MANA)

	# 키워드 칩 줄(§1.3) · 진동 게이지 힌트
	_draw_chips(self, fnt, Vector2(-60, 31))
	_draw_gauge_hint(self, Vector2(-40, 45))

	if state == &"clash":
		draw_rect(plate.grow(3.0), LimbusTheme.GOLD, false, 2.0)
	elif state == &"stagger":
		draw_string(fnt, Vector2(-40, 56), "STAGGER", HORIZONTAL_ALIGNMENT_CENTER, 80.0, 10, LimbusTheme.GOLD)


## 스킨 유닛 HUD(_hud 자식 노드가 cv로 그린다). 스프라이트 머리 위에 이름·별·SP, 발 아래에 체력·마나 바와 칩 줄.
## 자식 노드는 스프라이트보다 높은 z에 두어, 같은 행·아랫줄 스프라이트에 가려지지 않는다. 이름은 한 번만 그린다.
func _draw_skin_hud(cv: CanvasItem) -> void:
	if data == null:
		return
	var fnt: Font = ThemeDB.fallback_font
	var top := _skin_head_y()                 # 아이들 머리 위치(유닛 원점 기준). 아이들 스프라이트 윗변과 같다(재생 프레임과 무관).
	var bar_y := SKIN_FEET_Y + 4.0            # 발 아래 HP 바(발 기준선 바로 아래)
	cv.draw_string_outline(fnt, Vector2(-40, top - 4), data.display_name, HORIZONTAL_ALIGNMENT_CENTER, 80.0, 9, 3, Color(0, 0, 0, 0.85))
	cv.draw_string(fnt, Vector2(-40, top - 4), data.display_name, HORIZONTAL_ALIGNMENT_CENTER, 80.0, 9, LimbusTheme.BONE)
	# 성급 별 (이름 왼쪽)
	for i in star:
		cv.draw_circle(Vector2(-54.0 + float(i) * 7.0, top - 12.0), 2.6, LimbusTheme.GOLD)
	# SP (이름 오른쪽)
	cv.draw_circle(Vector2(50, top - 12.0), 6.5, _sp_color())
	cv.draw_string(fnt, Vector2(40, top - 9.0), str(sp), HORIZONTAL_ALIGNMENT_CENTER, 20.0, 8, LimbusTheme.BONE)
	# 체력 / 마나 바 (발 아래)
	var hp_ratio := clampf(hp / max_hp, 0.0, 1.0) if max_hp > 0.0 else 0.0
	cv.draw_rect(Rect2(-40, bar_y, 80, 4), LimbusTheme.PANEL_LIGHT)
	cv.draw_rect(Rect2(-40, bar_y, 80.0 * hp_ratio, 4), LimbusTheme.HP_GREEN)
	_draw_shield_bar(cv, Vector2(-40, bar_y), hp_ratio, 4.0)
	cv.draw_rect(Rect2(-40, bar_y + 6.0, 80, 3), LimbusTheme.PANEL_LIGHT)
	cv.draw_rect(Rect2(-40, bar_y + 6.0, 80.0 * clampf(mana / max_mana, 0.0, 1.0), 3), LimbusTheme.MANA)
	# 키워드 칩 줄 (바 밑), 진동 게이지 힌트
	_draw_chips(cv, fnt, Vector2(-60, bar_y + 11.0))
	_draw_gauge_hint(cv, Vector2(-40, bar_y + 24.0))
	if state == &"clash":
		cv.draw_arc(Vector2(0, (top + SKIN_FEET_Y) * 0.5), 46.0, 0.0, TAU, 32, LimbusTheme.GOLD, 2.0)
	elif state == &"stagger":
		cv.draw_string(fnt, Vector2(-40, top - 18.0), "STAGGER", HORIZONTAL_ALIGNMENT_CENTER, 80.0, 9, LimbusTheme.GOLD)


## 스킨 유닛의 머리 높이(유닛 원점 기준 y). 아이들 캐릭터 윗변을 쓴다. 스킨이 없으면 기존 상수.
func _skin_head_y() -> float:
	if view != null:
		return SKIN_FEET_Y + view.idle_top_px()
	return SKIN_FEET_Y - SKIN_HEIGHT_PX


## HP 바 위 보호막(흰색 덧칠). 보호막 양만큼 HP 끝 이후부터 그린다(바 밖으로 넘지 않음).
func _draw_shield_bar(cv: CanvasItem, origin: Vector2, hp_ratio: float, h: float) -> void:
	if shield <= 0.0 or max_hp <= 0.0:
		return
	var x0 := origin.x + 80.0 * hp_ratio
	var w := minf(80.0 * shield / max_hp, origin.x + 80.0 - x0)
	if w <= 0.0:
		return
	cv.draw_rect(Rect2(x0, origin.y, w, h), Color(1, 1, 1, 0.75))


func _draw_gauge_hint(cv: CanvasItem, origin: Vector2) -> void:
	if tremor_gauge < GAUGE_HINT:
		return
	cv.draw_rect(Rect2(origin, Vector2(80.0 * clampf(tremor_gauge, 0.0, 1.0), 2.0)), LimbusTheme.GOLD)


## 키워드 칩 줄(§1.3): 칩당 폭 30, 최대 4개(넘치면 마지막 칸 +N). 배경 검정 70%, 글자 키워드 색.
func _draw_chips(cv: CanvasItem, fnt: Font, origin: Vector2) -> void:
	if status == null:
		return
	var kws: Array = []
	for k in CHIP_KWS:
		if status.has(k):
			kws.append(k)
	var n := kws.size()
	if n == 0:
		return
	var show := n if n <= CHIP_MAX else CHIP_MAX - 1
	for i in show:
		_draw_chip(cv, fnt, origin + Vector2(float(i) * CHIP_W, 0.0), int(kws[i]))
	if n > CHIP_MAX:
		var pos := origin + Vector2(float(show) * CHIP_W, 0.0)
		cv.draw_rect(Rect2(pos, Vector2(CHIP_W - 1.0, CHIP_H)), Color(0, 0, 0, 0.7))
		cv.draw_string(fnt, pos + Vector2(2.0, 9.0), "+%d" % (n - show), HORIZONTAL_ALIGNMENT_LEFT, -1, 8, LimbusTheme.BONE)


func _draw_chip(cv: CanvasItem, fnt: Font, pos: Vector2, kw: int) -> void:
	var info: Array = KeywordRules.CHIP.get(kw, ["?", LimbusTheme.BONE])
	var col: Color = info[1]
	cv.draw_rect(Rect2(pos, Vector2(CHIP_W - 1.0, CHIP_H)), Color(0, 0, 0, 0.7))
	cv.draw_string(fnt, pos + Vector2(2.0, 9.0), _chip_text(kw), HORIZONTAL_ALIGNMENT_LEFT, -1, 8, col)


## 칩 문자: CHARGE는 "충 p", 나머지는 "글자 p·c".
func _chip_text(kw: int) -> String:
	var short: String = KeywordRules.CHIP[kw][0]
	var p := status.get_potency(kw)
	if kw == Enums.Keyword.CHARGE:
		return "%s %d" % [short, p]
	return "%s %d·%d" % [short, p, status.get_count(kw)]
