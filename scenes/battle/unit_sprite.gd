class_name UnitSprite
extends Node2D
## 전장 유닛 스프라이트 재생 컴포넌트. AnimatedSprite2D 하나를 감싸며 Unit이 소유한다.
## FSM 상태가 play_state / play_action / play_once / hurt 를 호출하고, 이 노드는 시각 연출만 맡는다.
## 전투 로직을 모른다: 상태 이름 -> 애니메이션, 발 기준 배치, 좌우 반전, 배속 · 일시정지, 피격 오버레이,
## 행동 잠금(counter), 히트 프레임 신호.
##
## - 구동: 소유자(Unit._process)가 advance(delta)를 매 프레임 부른다. 이 노드는 자체 _process를 쓰지 않는다.
## - 원점 = 발 위치. 오프셋은 SpriteLibrary.get_offset(발 기준 좌상단, 저장 px), 크기는 get_scale_for_height.
## - 반전: 원본은 오른쪽을 본다. flip_h일 때 텍스처 폭을 감안해 x = -x - 폭 으로 바꿔 발 위치를 유지한다
##   (flip_h는 텍스처를 제자리에서 좌우 대칭하므로, 발 기준점이 x=0에 머물려면 이 식이어야 한다).
## - 상태별 배율: 각 상태의 배율 = 대기 배율 × 상태의 figure_scale(임포터가 저장). 캐릭터 키가 상태마다 같게 보인다.
## - 시간: speed_scale = 행동 배율 × 배속(일시정지면 0). Engine.time_scale(합 슬로모션)은 AnimatedSprite2D가
##   프로세스 델타에 이미 반영하므로 여기서 다시 곱하지 않는다.
## - 스킨이 없으면 is_skinned()가 false이고 모든 메서드는 아무것도 하지 않는다.

signal anim_finished(state: StringName)
signal hit_frame(index: int)

const HURT_TIME := 0.2
const COUNTER_TIME := 0.5
const BOB_AMP := 2.5
const BOB_TIME := 0.16
const LEAN_RAD := 0.04
const LEAN_TIME := 0.32
const SEG_MIN := 0.40              ## play_segment 최소 자연 길이(초)
## FSM 용어 -> 애니메이션 이름.
const ALIAS := {&"clash": &"guard", &"stagger": &"hurt", &"attack": &"skill_1"}
## 끝나면 대기로 돌아가는 행동 애니메이션(잠금이 없을 때).
const ACTION_ANIMS := [&"skill_1", &"skill_2", &"skill_3", &"counter"]
const BASE_ANIMS := [&"idle", &"move"]

var unit_id := ""
var star := 1
var facing_right := true
var target_height := 150.0
var lunge_px := 0.0  ## 절차적 돌진의 x 오프셋(소유자가 방향 부호를 곱해 넘긴다)
var flash := 0.0     ## 0..1 흰색 플래시 강도

var _anim: AnimatedSprite2D = null
var _states: Dictionary = {}         # SpriteLibrary 상태 사전(폼별)
var _offsets: Dictionary = {}        # 애니메이션 이름 -> 원본 기준 오프셋(좌향 반전 전)
var _widths: Dictionary = {}         # 애니메이션 이름 -> 텍스처 폭(저장 px, 반전 오프셋 계산용)
var _len_cache: Dictionary = {}      # 애니메이션 이름 -> 자연 길이(초)
var _feet := Vector2.ZERO
var _time_rate := 1.0                # 배속(0 = 일시정지)
var _rate := 1.0                     # 행동 길이에 맞춘 재생 배율(배속 제외)
var _state: StringName = &"idle"     # 마지막으로 적용된 상태(별칭 해석 후)
var _base: StringName = &"idle"      # 피격 오버레이가 끝나면 돌아갈 대기/이동
var _pending: StringName = &""       # 잠금 중 들어온 대기/이동 요청(잠금이 끝나면 적용)
var _hurt_t := 0.0
var _lock_t := 0.0
var _hits: Array[int] = []
var _hit_next := 0
var _bob_tw: Tween = null
var _lean_tw: Tween = null
var _hold_t := 0.0                   # 히트스톱 잔여 시간(전투 시간). 0보다 크면 재생 정지
var _seg_active := false             # play_segment 재생 중: 구간 끝 프레임에서 멈춘다
var _seg_last := 0                   # 구간 마지막 프레임 인덱스


## 스킨을 만든다. skin_id는 SpriteLibrary의 unit_id(또는 가상 오버라이드 키). 성공하면 true.
func setup(skin_id: String, star_level: int, right: bool, height_px: float) -> bool:
	unit_id = skin_id
	star = clampi(star_level, 1, 3)
	if skin_id.is_empty() or not SpriteLibrary.has_skin(skin_id, star):
		return false
	var sf := SpriteLibrary.get_frames(skin_id, star)
	if sf == null or not sf.has_animation("idle"):
		return false
	_states = SpriteLibrary.get_unit_meta(skin_id, star).get("states", {})
	_anim = AnimatedSprite2D.new()
	_anim.name = "Anim"
	_anim.sprite_frames = sf
	_anim.centered = false
	_anim.animation_finished.connect(_on_anim_finished)
	_anim.frame_changed.connect(_apply_frame_scale)
	add_child(_anim)
	for a in SpriteLibrary.ANIM_NAMES:
		_offsets[StringName(a)] = SpriteLibrary.get_offset(skin_id, a, star)
		var src := SpriteLibrary.resolve_state(_states, a)
		_widths[StringName(a)] = float((_states[src].get("size", [0]) as Array)[0]) if not src.is_empty() else 0.0
	facing_right = right
	_anim.flip_h = not right
	set_target_height(height_px)
	play_state(&"idle", 1.0, true)
	return true


func is_skinned() -> bool:
	return _anim != null


## 내부 AnimatedSprite2D (스킨이 없으면 null). 테스트·스크린샷용.
func anim_node() -> AnimatedSprite2D:
	return _anim


func current_anim() -> StringName:
	return StringName(_anim.animation) if _anim != null else &""


func current_state() -> StringName:
	return _state


func has_real(state: StringName) -> bool:
	return _states.has(String(ALIAS.get(state, state)))


## 발 위치(소유자 원점 기준). 밥 트윈과 돌진 기준점이 된다.
func set_feet(p: Vector2) -> void:
	_feet = p
	position = p


func set_facing(right: bool) -> void:
	facing_right = right
	if _anim != null:
		_anim.flip_h = not right
		_anim.offset = _offset_for(current_anim())


## idle 높이(화면 px)에 맞춰 배율을 정한다.
func set_target_height(px: float) -> void:
	target_height = px
	if _anim != null:
		_apply_scale(current_anim())


## 발 기준 idle 캐릭터의 윗변(유닛 원점 기준, 발 위치가 0 이라는 가정 아님: 발 위치 기준 상대값).
## HUD(이름·SP)는 이 값으로 머리 위에 놓는다. 스킨이 없으면 -target_height.
func idle_top_px() -> float:
	var r := SpriteLibrary.get_figure_rect(unit_id, target_height, star)
	return r.position.y if r.size.y > 0.0 else -target_height


## 배속 · 일시정지. 0 이면 애니메이션과 연출 타이머가 멈춘다.
func set_time_rate(v: float) -> void:
	_time_rate = maxf(v, 0.0)
	if _anim != null:
		_anim.speed_scale = _speed()
	for tw in [_bob_tw, _lean_tw]:
		if tw != null and tw.is_valid():
			tw.set_speed_scale(_time_rate)


func set_flash(k: float) -> void:
	flash = clampf(k, 0.0, 1.0)


func set_lunge(px: float) -> void:
	lunge_px = px


## 상태 재생. state는 FSM 이름(clash/stagger/attack 별칭 허용) 또는 애니메이션 이름.
## force가 false이고 잠금 중이면 대기/이동 요청만 보류되고 나머지는 무시된다.
func play_state(state: StringName, speed: float = 1.0, force: bool = false) -> void:
	if _anim == null:
		return
	var s: StringName = ALIAS.get(state, state)
	if _lock_t > 0.0 and not force:
		if s in BASE_ANIMS:
			_pending = s
		return
	if s in BASE_ANIMS:
		_base = s
	_rate = maxf(speed, 0.01)
	if _hurt_t > 0.0 and s in BASE_ANIMS:
		# 피격 오버레이 중에는 대기/이동 상태만 기록하고 hurt 포즈를 유지한다.
		_state = s
		return
	var anim := _anim_name(s)
	var same := s == _state and anim == current_anim()
	_state = s
	if s == &"move":
		_start_bob()
	else:
		_stop_bob()
	if same and not force:
		_anim.speed_scale = _speed()
		return
	_play(anim)


## 공격/스킬 액션. logic_dur 초(논리 시간) 안에 gif 전체가 끝나도록 재생 배율을 정한다.
## 원본 상태가 없으면 false를 돌려주고 아무것도 바꾸지 않는다(호출자가 절차적 돌진을 맡는다).
func play_action(state: StringName, logic_dur: float) -> bool:
	if _anim == null or not has_real(state):
		return false
	var s: StringName = ALIAS.get(state, state)
	var nat := natural_length(s)
	if nat <= 0.0:
		return false
	play_state(s, nat / maxf(logic_dur, 0.05), true)
	return true


## 잠금 재생(counter 등): dur 초 동안 다른 대기/이동 요청을 보류한다. 원본이 없으면 false.
func play_once(state: StringName, dur: float) -> bool:
	if _anim == null:
		return false
	var s: StringName = ALIAS.get(state, state)
	var anim := _anim_name(s)
	if anim == &"idle":
		return false
	var nat := natural_length(anim)
	_pending = &""
	_lock_t = dur
	play_state(s, nat / maxf(dur, 0.05) if nat > 0.0 else 1.0, true)
	return true


## 구간 재생(교환 연출, CLASH_V3 §5.4): state의 자연 시간 [t_from, t_to](초)만 재생한다. 구간은 최소 0.40 s로 늘린다.
## logic_dur 초(전투 시간) 안에 구간을 끝내도록 재생 배율을 정하고, 구간 끝 프레임에서 멈춘 채 잠금이 끝날 때까지 둔다.
## 원본이 없으면 false(호출자가 대체 포즈를 고른다).
func play_segment(state: StringName, t_from: float, t_to: float, logic_dur: float) -> bool:
	if _anim == null:
		return false
	var s: StringName = ALIAS.get(state, state)
	var anim := _anim_name(s)
	if anim == &"idle" or not _anim.sprite_frames.has_animation(anim):
		return false
	var total := natural_length(anim)
	if total <= 0.0:
		return false
	var t0 := clampf(t_from, 0.0, total)
	var t1 := clampf(t_to, 0.0, total)
	if t1 - t0 < SEG_MIN:
		t1 = minf(total, t0 + SEG_MIN)
		t0 = maxf(0.0, t1 - SEG_MIN)
	var dur := maxf(logic_dur, 0.05)
	_lock_t = dur
	_pending = &""
	_state = s
	_stop_bob()
	_play(anim)
	_rate = (t1 - t0) / dur
	_anim.frame = _frame_at(anim, t0)
	_anim.frame_progress = 0.0
	_seg_last = _frame_at(anim, maxf(t0, t1 - 0.0001))
	_seg_active = true
	_anim.speed_scale = _speed()
	return true


## 히트스톱: dur(전투 시간) 동안 애니메이션을 멈춘다. 시뮬레이션 틱은 멈추지 않는다(쌍 국소 연출).
func hold(dur: float) -> void:
	_hold_t = maxf(_hold_t, dur)
	if _anim != null:
		_anim.speed_scale = _speed()


## 연출 밀림(픽셀): 스프라이트만 옮긴다. 발 기준점(_feet)과 HUD는 움직이지 않는다. Vector2.ZERO면 원위치.
func set_nudge(px: Vector2) -> void:
	if _anim != null:
		_anim.position = px


## 시간 t(자연 초)이 속한 프레임 인덱스. 프레임 지속은 sprite_frames 의 상대값 / 애니메이션 속도.
func _frame_at(anim: StringName, t: float) -> int:
	var sf := _anim.sprite_frames
	var spd := maxf(sf.get_animation_speed(anim), 0.001)
	var n := sf.get_frame_count(anim)
	var acc := 0.0
	for i in n:
		var d := sf.get_frame_duration(anim, i) / spd
		if t < acc + d:
			return i
		acc += d
	return maxi(0, n - 1)


## 피격 오버레이(기본 0.2초). 대기/이동 중에만 hurt 포즈를 보여 주고 끝나면 원래 포즈로 돌아간다.
func hurt(hold: float = HURT_TIME) -> void:
	if _anim == null:
		return
	if _state != &"idle" and _state != &"move":
		return
	if _lock_t > 0.0:
		return
	_hurt_t = hold
	_stop_bob()
	var nat := natural_length(&"hurt")
	_rate = nat / hold if nat > 0.0 else 1.0
	_play(_anim_name(&"hurt"))


## 히트 프레임 시각(0..1 정규화)을 프레임 인덱스로 바꾼 목록. 현재 재생 중인 스킬 기준.
func hit_frames() -> Array[int]:
	return _hits.duplicate()


## 자연 길이(초, 배속 제외). 없는 애니메이션이면 0.
func natural_length(anim: StringName) -> float:
	if _anim == null or _anim.sprite_frames == null or not _anim.sprite_frames.has_animation(anim):
		return 0.0
	if _len_cache.has(anim):
		return _len_cache[anim]
	var sf := _anim.sprite_frames
	var total := 0.0
	for i in sf.get_frame_count(anim):
		total += sf.get_frame_duration(anim, i)
	var v := total / maxf(sf.get_animation_speed(anim), 0.001)
	_len_cache[anim] = v
	return v


## 정지 프레임(디버그·스크린샷): 현재 애니메이션의 frame_idx 프레임에서 멈춘다.
func freeze_at(frame_idx: int) -> void:
	if _anim == null:
		return
	_anim.frame = clampi(frame_idx, 0, maxi(0, _anim.sprite_frames.get_frame_count(_anim.animation) - 1))
	_anim.frame_progress = 0.0
	_anim.pause()
	_apply_frame_scale()


## 매 프레임 소유자가 호출한다. 타이머(피격·잠금), 배속, 흰색 플래시, 돌진, 히트 신호를 갱신한다.
func advance(delta: float) -> void:
	if _anim == null:
		return
	var dt := delta * _time_rate
	if _hurt_t > 0.0:
		_hurt_t = maxf(0.0, _hurt_t - dt)
		if _hurt_t <= 0.0:
			_restore_base()
	if _lock_t > 0.0:
		_lock_t = maxf(0.0, _lock_t - dt)
		if _lock_t <= 0.0:
			_end_lock()
	if _hold_t > 0.0:
		_hold_t = maxf(0.0, _hold_t - dt)
	_anim.speed_scale = _speed()
	if _seg_active and (_anim.frame > _seg_last or (_anim.frame == _seg_last and _anim.frame_progress >= 0.999)):
		# 구간 끝: 마지막 프레임에서 멈춘다(구간 밖 프레임을 보여 주지 않는다). 잠금 종료 시 대기로 돌아간다.
		_seg_active = false
		_anim.frame = _seg_last
		_anim.frame_progress = 0.0
		_anim.pause()
	var k := flash
	_anim.modulate = Color(1.0 + 0.9 * k, 1.0 + 0.9 * k, 1.0 + 0.9 * k, 1.0)
	position.x = _feet.x + lunge_px
	while _hit_next < _hits.size() and _anim.frame >= _hits[_hit_next]:
		hit_frame.emit(_hit_next)
		_hit_next += 1


# ---------- 내부 ----------

## 상태 이름 -> 재생할 애니메이션. 원본이 대기(idle)로 대체되는 상태는 대기 루프로 바꾼다
## (hurt/guard 등을 idle 프레임으로 한 번만 재생하면 멈춰 보이기 때문).
func _anim_name(s: StringName) -> StringName:
	var src := SpriteLibrary.resolve_state(_states, String(s))
	if src.is_empty() or src == "idle":
		return &"idle"
	return s


func _offset_for(anim: StringName) -> Vector2:
	var off: Vector2 = _offsets.get(anim, _offsets.get(&"idle", Vector2.ZERO))
	if not facing_right:
		# 좌우 반전: 텍스처가 [off.x, off.x + w] 안에서 대칭되므로 발 기준 x=0을 지키려면 -off.x - w.
		var w: float = _widths.get(anim, _widths.get(&"idle", 0.0))
		off.x = -off.x - w
	return off


## 상태 배율을 적용한다(대기 배율 × 상태 figure_scale).
func _apply_scale(_anim_name_unused: StringName) -> void:
	_apply_frame_scale()


## 프레임마다 크기를 맞춘다: 몸 높이가 target_height로 일정하도록 프레임별 배율(임포터 frame_scales)을 곱한다.
## 노드 원점은 발이므로 배율을 바꿔도 발 위치는 그대로다.
func _apply_frame_scale() -> void:
	if _anim == null:
		return
	var sc := SpriteLibrary.get_frame_scale_px(unit_id, String(_anim.animation), _anim.frame, target_height, star)
	_anim.scale = Vector2(sc, sc)


func _play(anim: StringName) -> void:
	_anim.animation = anim
	_anim.frame = 0
	_anim.frame_progress = 0.0
	_anim.offset = _offset_for(anim)
	_apply_scale(anim)
	_seg_active = false
	_anim.speed_scale = _speed()
	_anim.play(anim)
	_setup_hits(anim)


## 실제 재생 배율: 히트스톱 중이면 0, 아니면 행동 배율 × 배속.
func _speed() -> float:
	return 0.0 if _hold_t > 0.0 else _rate * _time_rate


func _setup_hits(anim: StringName) -> void:
	_hits.clear()
	_hit_next = 0
	var s := String(anim)
	if not s.begins_with("skill_") or not _states.has(s):
		return
	var n := _anim.sprite_frames.get_frame_count(anim)
	for f in SpriteLibrary.skill_hit_times(unit_id, s.substr(6).to_int(), star):
		_hits.append(clampi(roundi(f * float(maxi(n - 1, 1))), 0, maxi(n - 1, 0)))


func _restore_base() -> void:
	if _state == &"idle" or _state == &"move":
		play_state(_base, 1.0, true)


func _end_lock() -> void:
	var want := _pending
	_pending = &""
	if want == &"":
		want = _base
	play_state(want, 1.0, true)


func _on_anim_finished() -> void:
	if not is_instance_valid(self) or _anim == null:
		return
	anim_finished.emit(_state)
	if _state in ACTION_ANIMS and _lock_t <= 0.0 and _hurt_t <= 0.0:
		play_state(&"idle", 1.0, true)


func _start_bob() -> void:
	_stop_bob()
	if not is_inside_tree():
		return
	_bob_tw = create_tween().set_loops()
	_bob_tw.tween_property(self, "position:y", _feet.y - BOB_AMP, BOB_TIME).set_trans(Tween.TRANS_SINE)
	_bob_tw.tween_property(self, "position:y", _feet.y, BOB_TIME).set_trans(Tween.TRANS_SINE)
	_lean_tw = create_tween().set_loops()
	_lean_tw.tween_property(_anim, "rotation", LEAN_RAD, LEAN_TIME).set_trans(Tween.TRANS_SINE)
	_lean_tw.tween_property(_anim, "rotation", -LEAN_RAD, LEAN_TIME).set_trans(Tween.TRANS_SINE)
	set_time_rate(_time_rate)


func _stop_bob() -> void:
	if _bob_tw != null and _bob_tw.is_valid():
		_bob_tw.kill()
	if _lean_tw != null and _lean_tw.is_valid():
		_lean_tw.kill()
	_bob_tw = null
	_lean_tw = null
	position.y = _feet.y
	if _anim != null:
		_anim.rotation = 0.0
