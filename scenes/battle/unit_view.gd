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
## 교전 연출(CV-3, CLASH_V3 §1.5·§5). 로직 시간은 건드리지 않고 시각 위치·포즈·스파크만 정한다.
const ENGAGE_HUD_FOLLOW := 0.5       ## HUD가 몸의 접촉 미끄러짐 x를 따르는 비율(칩 줄은 칸에 고정)
const KB_TIME := 0.2                 ## 넉백 잔여 시각 이동 시간(전투 시간)
const SP_PULSE_T := 0.25             ## SP 링 맥동(전투 시간)
const SP_STAR_BORDER := 30           ## 합만으로 오르는 SP 상한(EngageRules.CLASH_SP_SOFTCAP)과 같은 기준의 금색 테두리
const AR_LUNGE_PX := 10.0            ## AR 공격자 돌진(§5.3)
const AR_HIT_FRAC := 0.49            ## 교환 길이 대비 첫 타격 시점(EngageManager.AR_HIT0 / AR_DUR)
const CLASH_CONTACT_FRAC := 0.20     ## CLASH 접촉 시점(§5.2 150/780)
const CLASH_BUMP_PX := 6.0           ## CLASH 접촉 시 몸이 상대 쪽으로 미는 양(IMPACT_PUSH)
const CLASH_ROUND_FRACS := [0.30, 0.42, 0.54]   ## CLASH 라운드 스파크 시점(교환 길이 대비)
const HITSTOP_REACT := 0.04          ## 피격 반응 시 히트스톱(쌍 국소, 40 ms)
const HITSTOP_CONTACT := 0.05        ## CLASH 접촉 히트스톱(50 ms)
const SEG_PRE := 0.30                ## 적중 전 구간(자연 초, §5.4)
const SEG_POST := 0.25               ## 적중 후 구간(자연 초, §5.4)
const FX_Z := 25                     ## 스파크 노드의 상대 z(같은 행 위·다음 행 아래)
const SPARK_BIG_LIFE := 0.3          ## 대형 스파크 수명(전투 시간, CV-3 보정: 0.25~0.35 s)
const SPARK_SMALL_LIFE := 0.25
const SPARK_CAP := 12                ## 동시 스파크 상한(R2)
const SPARK_WIN_STROKES := 12        ## 합 승리 라운드 획 수(일반 큰 스파크 8획보다 많다)
const SPARK_WIN_LIFE := 0.42         ## 승리 스파크 수명(전투 시간)
const CHEST_Y_FRAC := 0.55           ## 스파크 접촉점 높이(발 기준, 스킨 높이 비율): 가슴 높이
## 바라보기(facing): 상대 시각 x - 자기 시각 x 의 부호로 정한다(§facing_step). 데드존 안에서는 유지.
const FACE_DEAD := 8.0               ## px: |dx| 이하이면 방향을 바꾸지 않는다
const FACE_LOCK := 0.2               ## 전투 시간 s: 교전 밖에서 방향을 바꾼 뒤 다시 바꾸지 못하는 시간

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
## 바라보는 방향(true = 오른쪽). 팀이 아니라 현재 상대 쪽을 본다(_update_facing). 기본은 팀 0 오른쪽·팀 1 왼쪽.
var face_right := true
var _face_lock := 0.0       # 방향 전환 잠금 잔여(전투 시간, 교전 밖에서만 쓴다)

# 교전 접촉 · 교환 연출(CV-3). 몸(position) = 칸 중심 + engage_offset + 밀림 + 넉백 잔여. 논리 칸은 건드리지 않는다.
var engage_offset := Vector2.ZERO   ## 접촉 오프셋(EngageManager.set_engage_offset이 매 스텝 설정, px)
var sp_pulse := 0.0                 ## SP 링 맥동 잔여(전투 시간)
var _engage_nudge := Vector2.ZERO   ## set_engage_offset의 nudge 인자(HUD 포함 전체 추종)
var _lunge_body := Vector2.ZERO     ## 교환 돌진·접촉 밀림(몸 전체, HUD 포함 추종)
var _kb_from := Vector2.ZERO        ## 넉백 직후 시각 잔여: 제자리에서 새 칸으로 미끄러지는 양
var _sep := Vector2.ZERO            ## 몸 분리(시각 전용, VisualSeparation). BattleBoard가 틱 후 적용하고 다음 스텝 틱 전에 뺀다.
var _kb_t := 0.0
var _hud_rel_x := 0.0              ## HUD 앵커의 칸 기준 x. 칩 줄은 칸 기준 -60에 고정하려고 쓴다
var _xc: Dictionary = {}           ## 현재 교환 연출 {t, dur, ev, peak, peak_t, dir}
var _sparks: Array = []            ## 스파크 {p, age, life, big, angs}
var _spark_rng := RandomNumberGenerator.new()  ## 연출 전용(게임 RNG 미사용, §6.1 R6)
var _sp_hit_seen: Dictionary = {}  ## 공격자 instance_id -> 마지막으로 피격 SP -1을 받은 action_seq(§4.3)
var _fx: Node2D = null             ## 스파크 그리기 노드(유닛 자식, 몸과 함께 움직인다)

## 내부 AnimatedSprite2D(테스트·스크린샷용). 스킨이 없으면 null.
var sprite: AnimatedSprite2D:
	get:
		return view.anim_node() if view != null else null


## unit_data: UnitData, gift_list: Array[String], modifiers: 전투 변조 사전.
func setup(unit_data: UnitData, star_level: int, team_id: int, gift_list: Array, modifiers: Dictionary) -> void:
	data = unit_data
	star = clampi(star_level, 1, 3)
	team = team_id
	face_right = team == 0
	_face_lock = 0.0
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
	sp_pulse = 0.0
	engage_offset = Vector2.ZERO
	_engage_nudge = Vector2.ZERO
	_lunge_body = Vector2.ZERO
	_kb_from = Vector2.ZERO
	_kb_t = 0.0
	_xc = {}
	_sparks.clear()
	_sp_hit_seen.clear()
	_spark_rng.seed = int(get_instance_id()) ^ 0x51A4
	_build_fx()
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
	# 원본은 오른쪽을 본다(SKIN_NATIVE_FACES_RIGHT). 방향은 face_right(현재 상대 쪽)로 정한다.
	var right := face_right == SKIN_NATIVE_FACES_RIGHT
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
	view.set_lunge(lunge * _face_sign() if proc else 0.0)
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


# ---------- 바라보기 (facing) ----------

## 순수 규칙(테스트 가능). cur_right: 현재 방향, dx: 상대 시각 x - 자기 시각 x, lock: 전환 잠금 잔여,
## engaged: 교전 쌍 안이면 true(잠금 없이 즉시 상대를 본다). 반환 [새 방향(bool), 새 잠금(float)].
## - |dx| <= FACE_DEAD 이면 방향 유지(데드존). 잠금은 매 호출 dt만큼 줄어든다.
## - 교전 밖: 잠금이 남아 있으면 유지, 바꾸면 잠금 FACE_LOCK을 건다.
static func facing_step(cur_right: bool, dx: float, lock: float, dt: float, engaged: bool) -> Array:
	var l := maxf(0.0, lock - maxf(dt, 0.0))
	# 교전 쌍 안은 데드존 없이 부호를 따른다(쌍의 두 유닛은 항상 서로 마주 봐야 한다). dx == 0 이면 유지.
	if engaged:
		if dx == 0.0 or (dx > 0.0) == cur_right:
			return [cur_right, l]
		return [dx > 0.0, 0.0]
	if absf(dx) <= FACE_DEAD:
		return [cur_right, l]
	var want := dx > 0.0
	if want == cur_right:
		return [cur_right, l]
	if l > 0.0:
		return [cur_right, l]
	return [want, FACE_LOCK]


## 바라보는 상대: 교전 상대 > 현재 타겟 > 가장 가까운 적. 없으면 null.
func _facing_opponent() -> Unit:
	var p := _engage_partner()
	if p != null:
		return p
	if target_valid():
		return target
	if board != null and board.has_method("find_nearest_enemy"):
		return board.find_nearest_enemy(self)
	return null


## 매 전투 스텝: 상대 쪽으로 방향을 맞춘다. 교전 중이면 쌍 상대를 본다.
func _update_facing(dt: float) -> void:
	var opp := _facing_opponent()
	if opp == null or not is_instance_valid(opp):
		_face_lock = maxf(0.0, _face_lock - dt)
		return
	var engaged := _engage_partner() != null
	var r := facing_step(face_right, opp.position.x - position.x, _face_lock, dt, engaged)
	_face_lock = float(r[1])
	if bool(r[0]) != face_right:
		face_right = bool(r[0])
		_apply_facing()


## 교전 쌍 방향을 지금 위치에 맞춘다(스텝 끝, 모든 유닛 tick 이후 EngageManager.refresh_facing이 부른다).
func face_now() -> void:
	_update_facing(0.0)


func _apply_facing() -> void:
	if view != null:
		view.set_facing(face_right)
	queue_redraw()


## 방향 부호(+1 오른쪽 / -1 왼쪽). 돌진·넉백·접촉 밀림은 팀이 아니라 이 값으로 정한다.
func _face_sign() -> float:
	return 1.0 if face_right else -1.0


# ---------- 위치 ----------

func place(c: Vector2i) -> void:
	cell = c
	visual_cell = c
	if board != null:
		board.grid.occupy(c, self)
	snap_to_cell()


## 칸 중심으로 맞춘다. 교전 접촉 오프셋·연출 밀림이 있으면 그것을 유지한 채 맞춘다(해제는 set_engage_offset(ZERO)가 한다).
func snap_to_cell() -> void:
	_refresh_position(true)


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
		d = Vector2i(-1 if face_right else 1, 0)   # 같은 칸: 바라보는 방향의 반대로 민다
	var nc := cell + d
	if not grid.in_bounds(nc) or not grid.units_at(nc).is_empty():
		return
	# 시각: 제자리에서 출발해 새 칸으로 KB_TIME 동안 미끄러진다. 교전 복귀 중에도 매 스텝 덮어쓰이지 않게 잔여 오프셋으로 푼다.
	var before := position
	step_to(nc)
	_kb_from = before - (grid.cell_to_world(cell) + engage_offset + _engage_nudge + _lunge_body)
	_kb_t = KB_TIME
	_refresh_position(true)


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
	_update_facing(dt)
	_tick_visual(dt)
	machine.update(dt)


## 다음 행동 상태 이름을 반환한다(idle / move / attack / skill).
func decide() -> StringName:
	if board == null or not alive:
		return &"idle"
	var eng = board.get("engage")
	if eng != null and eng.is_engaged(self):
		# 교전 중 유닛은 교전 상태가 교환·스킬 전환을 맡는다(§1.1, §2.6).
		return &"skill" if mana >= max_mana else &"engage"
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
			# 짝짓기 대기는 EngageManager가 판정한다(상호 조준한 적과 쌍이 성립할 수 있으면 idle로 기다린다).
			if eng != null and eng.has_method("should_wait_for_pair") and eng.should_wait_for_pair(self):
				return &"idle"
			return &"attack"
		return &"idle"
	return &"move"


func target_valid() -> bool:
	return target != null and is_instance_valid(target) and target.alive


## 중합(HEAVY CLASH) 가능 상태. 교전 중(engage)도 도전을 받는다(§1.2 도전 수락, §2.6). 교전 해제는 ClashManager가 한다.
func can_clash() -> bool:
	return state == &"idle" or state == &"attack" or state == &"move" or state == &"engage"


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
	if d > 0:
		sp_pulse = SP_PULSE_T


## 피격 SP 페널티(§4.3): 공격자의 행동(action_seq)당 1회 −1. 같은 행동의 다음 코인은 깎지 않는다.
func _hit_sp_penalty(source: Variant) -> void:
	if source is Unit and is_instance_valid(source):
		var key: int = (source as Unit).get_instance_id()
		var seq: int = (source as Unit).action_seq
		if int(_sp_hit_seen.get(key, -1)) == seq:
			return
		_sp_hit_seen[key] = seq
	add_sp(-1)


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
## kw_mult: 키워드 부여 반복 수(합 승자 타격 2, 그 외 1). kw_mult > 1 은 합 결과 타격이므로 피해 SP 페널티가 없다(§4.3).
func strike(tgt: Unit, skill: SkillData, heads: bool, power: float, basic: bool, coin_idx: int = 0, coin_total: int = 1, kw_mult: int = 1) -> void:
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
		"stagger_mult": 1.0, "label": "", "clash": kw_mult > 1})
	if crit:
		EventBus.crit_landed.emit(self, tgt, dmg)
	if not tgt.alive:
		return
	# 5. 대상의 파열 → 침잠 (코인 수신, 행동당 1회 소모 규칙은 status 내부)
	tgt.status.on_coin_received(self, action_seq)
	if not tgt.alive:
		return
	# 6. 키워드 부여 (kw_trigger 규칙)
	for _r in maxi(1, kw_mult):
		_apply_keyword(tgt, skill, heads, is_last)
		if not tgt.alive:
			break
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
	# SP: 받은 공격 행동당 -1(공격자 action_seq의 첫 코인에서만). 합 결과 타격(info.clash)과 상태 피해(no_sp)는 0(§4.3).
	if not no_sp and not bool(info.get("clash", false)):
		_hit_sp_penalty(source)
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


# ---------- 교전 접촉 · 교환 연출 (CV-3, CLASH_V3 §1.5 · §5) ----------

## 접촉 계산용 몸 폭(px, 스킨 높이 기준 아이들 인물 폭). 스킨이 없으면 0(EngageRules가 기본 미끄러짐을 쓴다).
func contact_width() -> float:
	if view == null or skin_id.is_empty():
		return 0.0
	var r := SpriteLibrary.get_figure_rect(skin_id, SKIN_HEIGHT_PX, star)
	return r.size.x if r.size.x > 0.0 else 0.0


## 몸 분리 오프셋 적용(BattleBoard). 위치 = 칸 기준 위치 + _sep 이므로 논리 칸·이동 적분과 분리된다.
func apply_sep(v: Vector2) -> void:
	position += v - _sep
	_sep = v


## 틱 전에 몸 분리 오프셋을 뺀다(이동 적분·넉백이 칸 기준 위치에서 출발하도록).
func clear_sep() -> void:
	if _sep != Vector2.ZERO:
		position -= _sep
		_sep = Vector2.ZERO


## EngageManager가 매 스텝 부른다(쌍 복귀 중에는 배율 e가 실린 오프셋). 칸 데이터는 바꾸지 않는다.
## 해제 시 ZERO를 주면 칸 중심으로 돌아간다(EngageManager._finish_pair / cancel_all).
func set_engage_offset(v: Vector2, nudge: Vector2 = Vector2.ZERO) -> void:
	if v == Vector2.ZERO and engage_offset != Vector2.ZERO and not _xc.is_empty():
		_end_exchange_visual()   # 쌍 해제(복귀 완료): 진행 중이던 교환 연출은 끊는다
	engage_offset = v
	_engage_nudge = nudge
	_refresh_position()


## 몸 위치 = 칸 중심 + 접촉 오프셋 + 밀림 + 넉백 잔여. HUD 앵커 = 칸 중심 + F·오프셋 + 밀림 + 넉백 잔여.
## 그래서 HUD는 몸의 x 미끄러짐의 절반만 따르고 y(발 기준)와 밀림·넉백은 전부 따른다. 칩 줄은 칸 기준 고정.
func _refresh_position(force: bool = false) -> void:
	if board == null or board.grid == null:
		return
	if not force and state == &"move":
		return   # 이동 중에는 MoveState가 위치를 쓴다
	var kb := _kb_from * clampf(_kb_t / KB_TIME, 0.0, 1.0)
	var extra := _engage_nudge + _lunge_body + kb
	position = board.grid.cell_to_world(cell) + engage_offset + extra + _sep
	_hud_rel_x = ENGAGE_HUD_FOLLOW * engage_offset.x + extra.x
	if _hud != null:
		_hud.position = Vector2(_hud_rel_x - (engage_offset.x + extra.x), 0.0)


## 매 스텝(tick): SP 맥동, 넉백 잔여, 교환 타임라인, 스파크 수명. 바뀐 것이 있으면 위치를 다시 쓴다.
func _tick_visual(dt: float) -> void:
	sp_pulse = maxf(0.0, sp_pulse - dt)
	var dirty := false
	if _kb_t > 0.0:
		_kb_t = maxf(0.0, _kb_t - dt)
		dirty = true
	if not _xc.is_empty():
		_step_exchange_visual(dt)
		dirty = true
	if not _sparks.is_empty():
		_step_sparks(dt)
	if dirty:
		_refresh_position()


## 교환 연출 훅(EngageManager · ClashManager가 부른다). dur은 전투 시간(초, 배속·일시정지 반영).
## kind: &"ar" | &"clash" | &"heavy". phase: &"windup"(공격자, 합은 양쪽) · &"hold"(수비자 시작, 중합 접촉)
##   · &"guard" · &"evade" · &"hurt"(첫 타격 반응). 원본 포즈가 없으면 폴백: evade→guard→skill3_pose→hurt, 끝까지 없으면 플래시.
## 플레이스홀더(스킨 없음)는 포즈 대신 플래시와 기울임으로 같은 신호를 준다.
func play_exchange_anim(kind: StringName, phase: StringName, dur: float) -> void:
	if not alive or machine == null:
		return
	var d := maxf(dur, 0.05)
	match phase:
		&"windup":
			_exch_windup(kind, d)
		&"hold":
			if kind == &"heavy":
				_react_pose(&"hold", d)
		&"guard", &"evade", &"hurt":
			_exch_react(phase, d)
		_:
			pass


## 폴백 체인(순수): 반응 단계 → 시도할 포즈 이름 순서. 원본 유무는 호출자가 has로 확인한다.
static func exchange_pose_chain(phase: StringName) -> Array:
	match phase:
		&"evade":
			return [&"evade", &"guard", &"skill3_pose", &"hurt"]
		&"guard":
			return [&"guard", &"skill3_pose", &"hurt"]
		&"hold":
			return [&"guard", &"skill3_pose"]
		&"hurt":
			return [&"hurt"]
	return []


## 체인에서 has.call(state)이 참인 첫 포즈. 없으면 &"".
static func pick_pose(chain: Array, has: Callable) -> StringName:
	for s in chain:
		if has.call(s):
			return StringName(s)
	return &""


func _exch_windup(kind: StringName, d: float) -> void:
	var dir := _toward_sign()
	_xc = {"t": 0.0, "dur": d, "ev": [], "peak": 0.0, "peak_t": 0.0, "dir": dir, "kind": kind}
	if kind == &"ar":
		var ht := d * AR_HIT_FRAC
		_play_swing(d)   # 구간은 교환 전체 길이에 맞춘다(적중 프레임 ≈ 0.55 d, 연출 차 ≈ 30 ms)
		_xc.peak = AR_LUNGE_PX
		_xc.peak_t = ht
		_schedule(ht, func(): _hitstop(HITSTOP_REACT))
	elif kind == &"clash":
		var ct := d * CLASH_CONTACT_FRAC
		_play_swing(ct)
		_xc.peak = CLASH_BUMP_PX
		_xc.peak_t = ct
		_schedule(ct, func(): _on_clash_contact(d, ct))
		if team == 0:   # 합 스파크는 쌍당 한 번: 팀 0 유닛만 그린다(적과 쌍은 항상 팀이 다르다)
			for f in CLASH_ROUND_FRACS:
				_schedule(d * float(f), func(): _add_spark(false))
	else:
		_play_swing(d)
	if view == null and is_inside_tree():
		var tw := create_tween()
		tw.tween_property(self, "rotation", 0.08 * dir, 0.06)
		tw.tween_property(self, "rotation", 0.0, 0.06)


func _on_clash_contact(d: float, ct: float) -> void:
	_hitstop(HITSTOP_CONTACT)
	_react_pose(&"guard", maxf(d - ct, 0.05))
	flash = 0.12
	if team == 0:
		_add_spark(true)


func _exch_react(phase: StringName, d: float) -> void:
	_react_pose(phase, d)
	flash = 0.12
	_hitstop(HITSTOP_REACT)
	if phase == &"guard":
		_add_spark(false)


## 공격 구간 재생: skill_1 적중 전 0.30 s ~ 적중 후 0.25 s(§5.4). 원본이 없으면 돌진만 남는다(_lunge_body).
func _play_swing(logic: float) -> void:
	if view == null:
		return
	var nat := view.natural_length(&"skill_1")
	var h := 0.5 * nat
	var hs := SpriteLibrary.skill_hit_times(skin_id, 1, star)
	if not hs.is_empty():
		h = float(hs[0]) * nat
	view.play_segment(&"skill_1", h - SEG_PRE, h + SEG_POST, logic)


func _react_pose(phase: StringName, d: float) -> void:
	if view == null:
		return
	var pose := pick_pose(exchange_pose_chain(phase), func(s): return view.has_real(s))
	if pose != &"":
		view.play_once(pose, d)


func _hitstop(dur: float) -> void:
	if view != null:
		view.hold(dur)


func _schedule(t: float, fn: Callable) -> void:
	if _xc.is_empty():
		return
	var ev: Array = _xc.ev
	ev.append([t, fn])
	ev.sort_custom(func(a, b): return float(a[0]) < float(b[0]))


func _step_exchange_visual(dt: float) -> void:
	_xc.t = float(_xc.t) + dt
	var t := float(_xc.t)
	var ev: Array = _xc.ev
	while not ev.is_empty() and float(ev[0][0]) <= t:
		var e: Array = ev.pop_front()
		(e[1] as Callable).call()
	if _xc.is_empty():
		return
	var dur := float(_xc.dur)
	var pk := float(_xc.peak)
	var pt := float(_xc.peak_t)
	var px := 0.0
	if pk > 0.0 and pt > 0.0:
		if t <= pt:
			px = pk * t / pt
		else:
			px = pk * maxf(0.0, 1.0 - (t - pt) / maxf(0.05, dur - pt))
	var off := Vector2(px * float(_xc.dir), 0.0)
	if _xc.kind == &"clash":
		# 합 접촉 밀림(IMPACT_PUSH)은 스프라이트만 민다(발 기준·HUD·칸 위치 유지, §1.5 연출 전용)
		_lunge_body = Vector2.ZERO
		if view != null:
			view.set_nudge(off)
	else:
		_lunge_body = off   # AR 돌진은 몸 전체(HUD 포함)가 나아간다
	if t >= dur:
		_end_exchange_visual()


## 교환 연출을 끝낸다(타임라인 종료 · 쌍 해제). 돌진·밀림을 원위치로 돌린다.
func _end_exchange_visual() -> void:
	_xc = {}
	_lunge_body = Vector2.ZERO
	if view != null:
		view.set_nudge(Vector2.ZERO)


## 접촉 상대(교전 쌍의 반대편). 중합처럼 쌍이 풀린 경우 null.
func _engage_partner() -> Unit:
	if board == null:
		return null
	var eng = board.get("engage")
	if eng == null or not eng.has_method("partner_of"):
		return null
	return eng.partner_of(self) as Unit


## 상대 쪽 가로 부호(접촉 밀림·돌진 방향). 상대가 없으면 바라보는 방향.
func _toward_sign() -> float:
	var p := _engage_partner()
	if p != null and absf(p.position.x - position.x) > 0.5:
		return signf(p.position.x - position.x)
	return _face_sign()


## 칼날 접촉점(유닛 원점 기준): 두 몸의 중점, 가슴 높이(CHEST_Y_FRAC × SKIN_HEIGHT_PX 위). 상대가 없으면 null.
## 두 유닛이 같은 중점을 계산하므로 쌍의 스파크 위치는 일치한다(상대 쪽 기준 좌표를 뺀 값).
func _contact_local() -> Variant:
	var p := _engage_partner()
	if p == null:
		return null
	return (p.position - position) * 0.5 + Vector2(0.0, -CHEST_Y_FRAC * SKIN_HEIGHT_PX)


## 스파크 한 번 추가. big: 8줄(금·흰 교대) + 섬광 원반, 수명 SPARK_BIG_LIFE. small: 6줄, 수명 SPARK_SMALL_LIFE.
## 각도는 전 방향(360°)을 고르게 나눈 뒤 fx_rng가 살짝 흔든다(게임 RNG 미사용).
func _add_spark(big: bool, win := false) -> void:
	if _fx == null:
		return
	var p: Variant = _contact_local()
	if p == null:
		return
	var n := SPARK_WIN_STROKES if win else (8 if big else 6)
	var angs: Array = []
	var phase := _spark_rng.randf_range(0.0, TAU)
	for i in n:
		angs.append(phase + TAU * float(i) / float(n) + _spark_rng.randf_range(-0.18, 0.18))
	var life := SPARK_WIN_LIFE if win else (SPARK_BIG_LIFE if big else SPARK_SMALL_LIFE)
	_sparks.append({"p": p, "age": 0.0, "life": life, "big": big or win, "win": win, "angs": angs})
	if _sparks.size() > SPARK_CAP:
		_sparks.pop_front()
	_fx.queue_redraw()


## 합 승리 라운드: 밝고 큰 스파크 한 번(획 SPARK_WIN_STROKES, 섬광 강화). 스파크 목록은 SPARK_CAP으로 막는다.
func win_burst() -> void:
	_add_spark(true, true)


## 스파크 시간 진행. 수명을 넘긴 스파크는 제거한다(life는 전투 시간).
func _step_sparks(dt: float) -> void:
	for s in _sparks:
		s.age = float(s.age) + dt
	_sparks = _sparks.filter(func(s): return float(s.age) < float(s.life))
	if _fx != null:
		_fx.queue_redraw()


func _build_fx() -> void:
	_fx = Node2D.new()
	_fx.name = "Fx"
	_fx.z_index = FX_Z
	add_child(_fx)
	_fx.draw.connect(_draw_fx)


## 선 그리기 스파크(§5.5): 큰 스파크는 금/흰 5줄, 작은 스파크는 흰 3줄. 수명 동안 짧아지고 옅어진다.
func _draw_fx() -> void:
	for s in _sparks:
		var k := clampf(float(s.age) / float(s.life), 0.0, 1.0)
		var big: bool = s.big
		var p: Vector2 = s.p
		# 섬광 원반: 처음 밝고 빨리 줄어든다(접촉 순간이 가장 밝다).
		var win: bool = bool(s.get("win", false))
		var flash_k := clampf(1.0 - k * 2.5, 0.0, 1.0)
		if win:
			flash_k = clampf(1.0 - k * 1.6, 0.0, 1.0)   # 승리 섬광은 더 오래 남는다
		if flash_k > 0.0:
			var fr := lerpf(14.0, 6.0, k) if big else lerpf(8.0, 4.0, k)
			var fa := 0.9
			if win:
				fr = lerpf(28.0, 10.0, k)
				fa = 1.0
			_fx.draw_circle(p, fr, Color(1.0, 0.97, 0.8, fa * flash_k))
		var l0 := 10.0 if big else 6.0
		var l1 := 40.0 if big else 22.0
		var w := (3.0 if big else 2.0) * (1.0 - k) + 0.6
		if win:
			l0 = 14.0
			l1 = 58.0
			w = 4.0 * (1.0 - k) + 0.8
		var angs: Array = s.angs
		for i in angs.size():
			var dir := Vector2(cos(float(angs[i])), sin(float(angs[i])))
			var base_col: Color = LimbusTheme.GOLD if (i % 2 == 0) else Color(1.0, 1.0, 1.0)
			var col := Color(base_col.r, base_col.g, base_col.b, 1.0 - k)
			var len := lerpf(l0, l1, k)
			_fx.draw_line(p + dir * len * 0.3, p + dir * len, col, w)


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
	var mirror := not face_right   # 바라보는 방향(상대 쪽)으로 기울임을 맞춘다
	# 플레이트는 칸(120x110) 안쪽 상단에 둔다. 이름은 플레이트 안에만 그리고, 칩 줄은 플레이트 아래 한 번만 그린다.
	var plate := Rect2(-40, -46, 80, 62)

	# 방향 반전 + 팀 색 외곽선(적은 붉은색)
	draw_set_transform(Vector2.ZERO, 0.0, Vector2(-1.0 if mirror else 1.0, 1.0))
	LimbusTheme.draw_slanted_rect(self, plate, LimbusTheme.PANEL, LimbusTheme.CRIMSON if team == 1 else col, 10.0)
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
	var pulse := clampf(sp_pulse / SP_PULSE_T, 0.0, 1.0)
	var sp_r := 6.5 * (1.0 + 0.35 * pulse)
	cv.draw_circle(Vector2(50, top - 12.0), sp_r, _sp_color())
	if pulse > 0.0:
		cv.draw_arc(Vector2(50, top - 12.0), sp_r + 3.0 * pulse, 0.0, TAU, 20, LimbusTheme.GOLD, 1.5)
	if sp >= SP_STAR_BORDER:
		cv.draw_arc(Vector2(50, top - 12.0), 8.5, 0.0, TAU, 20, LimbusTheme.GOLD, 2.0)
	cv.draw_string(fnt, Vector2(40, top - 9.0), str(sp), HORIZONTAL_ALIGNMENT_CENTER, 20.0, 8, LimbusTheme.BONE)
	# 체력 / 마나 바 (발 아래)
	var hp_ratio := clampf(hp / max_hp, 0.0, 1.0) if max_hp > 0.0 else 0.0
	cv.draw_rect(Rect2(-40, bar_y, 80, 4), LimbusTheme.PANEL_LIGHT)
	cv.draw_rect(Rect2(-40, bar_y, 80.0 * hp_ratio, 4), LimbusTheme.HP_GREEN)
	_draw_shield_bar(cv, Vector2(-40, bar_y), hp_ratio, 4.0)
	cv.draw_rect(Rect2(-40, bar_y + 6.0, 80, 3), LimbusTheme.PANEL_LIGHT)
	cv.draw_rect(Rect2(-40, bar_y + 6.0, 80.0 * clampf(mana / max_mana, 0.0, 1.0), 3), LimbusTheme.MANA)
	# 키워드 칩 줄 (바 밑), 진동 게이지 힌트
	# 칩 줄은 칸 기준 가로 위치(-60)에 고정한다: 교전 쌍의 칩이 서로 겹치지 않는다(HUD 앵커만 절반 따라감).
	_draw_chips(cv, fnt, Vector2(-60.0 - _hud_rel_x, bar_y + 11.0))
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
