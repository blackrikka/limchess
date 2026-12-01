extends Node
## 스프라이트 연출 테스트: UnitSprite 상태 전이 · 폴백 · 좌우 반전 · 히트 신호 · 배속/일시정지 · 잠금(counter) · 스킨 없음 안전성.
## assets/sprites 가 없으면 스킨 검사는 건너뛴다(SKIP). 없음 경로(플레이트)는 항상 검사한다.
## 실행: godot --headless --path /home/user/limchess res://scripts/dev/test_sprites.tscn
## 종료 코드: 실패가 없으면 0, 있으면 1.

const SKIN := "lcb_gregor"          # 모든 상태(idle/move/hurt/guard/skill_1..3/dead)가 있는 페르소나
const NO_GIF := "tarae_nest_b2f_gregor"  # 스킬 gif가 없는 페르소나(폴백 검사)

var _passes := 0
var _fails := 0
var _skips := 0
var _holder: Node2D = null


func _ready() -> void:
	_holder = Node2D.new()
	add_child(_holder)
	await _run()
	print("test_sprites: %d passed, %d failed, %d skipped" % [_passes, _fails, _skips])
	get_tree().quit(1 if _fails > 0 else 0)


func _check(cond: bool, msg: String) -> void:
	if cond:
		_passes += 1
	else:
		_fails += 1
		print("FAIL: %s" % msg)


func _skip(msg: String) -> void:
	_skips += 1
	print("  SKIP  %s" % msg)


func _run() -> void:
	print("[UnitSprite: no skin]")
	_test_no_skin()
	var has_assets := SpriteLibrary.has_skin(SKIN)
	if not has_assets:
		_skip("skinned UnitSprite checks (no assets/sprites present)")
		_skip("skinned Unit checks (no assets/sprites present)")
		return
	print("[UnitSprite: states]")
	await _test_states()
	print("[UnitSprite: fallback / facing / pause]")
	await _test_fallback()
	_test_facing_and_scale()
	await _test_pause_and_lock()
	print("[Unit integration]")
	await _test_unit_sync()


# ---------- 스킨 없음 ----------

func _test_no_skin() -> void:
	var v := UnitSprite.new()
	_holder.add_child(v)
	_check(not v.setup("no_such_unit_xyz", 1, true, 150.0), "setup fails for an unknown unit id")
	_check(not v.is_skinned() and v.anim_node() == null, "no skin: not skinned, no AnimatedSprite2D")
	v.play_state(&"move")
	v.play_state(&"clash")
	v.hurt()
	v.set_facing(false)
	v.set_time_rate(2.0)
	v.set_lunge(5.0)
	v.advance(0.1)
	v.freeze_at(3)
	_check(not v.play_action(&"skill_1", 0.9), "no skin: play_action reports false")
	_check(not v.play_once(&"counter", 0.5), "no skin: play_once reports false")
	_check(is_equal_approx(v.natural_length(&"idle"), 0.0), "no skin: natural_length is 0")
	_check(v.current_anim() == &"" and v.hit_frames().is_empty(), "no skin: no animation, no hit frames")
	v.queue_free()

	Unit._sprites_disabled = true
	var saved_ready := Unit._skin_args_ready
	var u := _make_unit("lcb_meursault", 1, 0)
	_check(not u.has_skin_sprite() and u.sprite == null, "--no-sprites: unit has no sprite")
	u.pose(&"clash")
	u.start_action("skill_1", 0.9)
	u._sync_skin(0.1)
	u.start_fade()
	_check(u.basic_duration() == AttackState.DURATION, "no skin: basic duration is the plate default")
	_check(u.skill_duration(u.pick_skill()) == SkillState.DURATION, "no skin: skill duration is the plate default")
	u.queue_free()
	Unit._sprites_disabled = false
	Unit._skin_args_ready = saved_ready


# ---------- 상태 전이 ----------

func _test_states() -> void:
	_set_override(SKIN)
	var v := _make_view(SKIN, 1, true)
	_check(v.is_skinned() and v.current_anim() == &"idle", "skinned: starts in idle")
	_check(not v.anim_node().flip_h, "ally view (facing right) is not mirrored")
	_check(v.has_real(&"skill_1") and v.has_real(&"dead") and v.has_real(&"guard"), "lcb has skill_1 / dead / guard real states")

	v.play_state(&"move")
	_check(v.current_anim() == &"move" and v.current_state() == &"move", "move plays the move pose")
	v.play_state(&"idle")
	_check(v.current_anim() == &"idle", "move -> idle")

	v.play_state(&"clash")
	_check(v.current_anim() == &"guard" and v.current_state() == &"guard", "clash alias plays guard")
	v.play_state(&"idle")  # 합 중에는 대기 요청이 와도 guard를 바꾸지 않는 것이 아니라, 상태 진입이 idle로 넘어간다
	_check(v.current_anim() == &"idle", "guard -> idle on a new idle request")

	_check(v.play_action(&"skill_1", 0.9), "play_action on a real skill_1 returns true")
	_check(v.current_anim() == &"skill_1", "skill_1 plays skill_1")
	var nat := v.natural_length(&"skill_1")
	_check(is_equal_approx(v.anim_node().speed_scale, nat / 0.9), "speed scale maps the gif onto the logic duration (nat/dur)")
	v.play_state(&"idle", 1.0, true)

	v.play_state(&"stagger")
	_check(v.current_anim() == &"hurt", "stagger holds the hurt pose")
	v.advance(1.0)
	_check(v.current_anim() == &"hurt", "stagger hurt stays held after the overlay timer")
	v.play_state(&"idle", 1.0, true)

	v.play_state(&"dead", 1.0, true)
	_check(v.current_anim() == &"dead", "dead plays the dead pose")
	v.advance(0.5)
	_check(v.current_anim() == &"dead", "dead stays on its last frame (no auto idle)")
	v.queue_free()


## 원본 gif가 끝나면 anim_finished가 나오고 행동 상태(skill_1)는 대기로 돌아간다. 살아 있는 인스턴스만 응답한다.
func _test_fallback() -> void:
	var v := _make_view(SKIN, 1, true)
	var got: Array = []
	v.anim_finished.connect(func(s: StringName) -> void: got.append(s))
	v.play_action(&"skill_1", 0.9)
	v.anim_node().speed_scale = 60.0  # 몇 프레임 안에 끝나게 한다
	var t := 0.0
	while got.is_empty() and t < 3.0:
		await get_tree().process_frame
		t += get_process_delta_time()
	_check(got.has(&"skill_1"), "animation_finished reaches the view as anim_finished(skill_1)")
	_check(v.current_anim() == &"idle", "action finish returns to idle")
	v.queue_free()

	# 스킬 gif가 없는 페르소나: 스킬/counter 요청은 대기 루프로 바뀌고, 원본이 없는 action은 play_action이 거부한다.
	_set_override(NO_GIF)
	var t_view := _make_view(Unit.SKIN_OVERRIDE_KEY, 1, true)  # NO_GIF는 persona 키이므로 오버라이드로 연다
	_check(not t_view.has_real(&"skill_1"), "tarae nest has no skill_1 gif")
	_check(not t_view.play_action(&"skill_1", 0.9), "missing gif: play_action returns false (procedural lunge path)")
	t_view.play_state(&"skill_1", 1.0, true)
	_check(t_view.current_anim() == &"idle", "missing skill_1 plays the idle loop, not idle frames as a one-shot")
	_check(t_view.has_real(&"hurt"), "tarae nest still has a real hurt state")
	t_view.queue_free()
	_set_override(SKIN)


func _test_facing_and_scale() -> void:
	var v := _make_view(SKIN, 1, true)
	var off_r := v.anim_node().offset
	v.set_facing(false)
	var off_l := v.anim_node().offset
	_check(v.anim_node().flip_h, "enemy view is mirrored")
	# 좌우 반전: 텍스처 폭 w 만큼 감안해 x = -x - w (발 기준 x=0 유지), y는 그대로.
	var w := float((SpriteLibrary.get_unit_meta(SKIN, 1).get("states", {}).get("idle", {}).get("size", [0])as Array)[0])
	_check(is_equal_approx(off_l.x, -off_r.x - w) and is_equal_approx(off_l.y, off_r.y), "mirrored offset: x = -x - width, y kept (feet stay put)")
	v.set_facing(true)
	_check(is_equal_approx(v.anim_node().offset.x, off_r.x), "facing back restores the offset")
	v.set_target_height(150.0)
	var want := SpriteLibrary.get_frame_scale_px(SKIN, "idle", 0, 150.0, 1)
	_check(is_equal_approx(v.anim_node().scale.x, want), "idle frame 0 maps to the uniform-body frame scale")
	# 폼: 별 2는 폼 II, 별 3은 폼 III를 쓴다(스킨 키는 gregor_priest).
	for st in [1, 2, 3]:
		var pv := _make_view("gregor_priest", st, true)
		_check(pv.is_skinned(), "gregor_priest star %d builds a skinned view" % st)
		pv.queue_free()
	v.queue_free()


func _test_pause_and_lock() -> void:
	var v := _make_view(SKIN, 1, true)
	v.set_time_rate(2.0)
	v.play_state(&"move")
	_check(is_equal_approx(v.anim_node().speed_scale, 2.0), "battle speed 2x scales the sprite")
	v.set_time_rate(0.0)
	_check(is_equal_approx(v.anim_node().speed_scale, 0.0), "pause freezes the sprite speed")
	v.set_time_rate(1.0)
	v.play_state(&"idle")

	# 피격 오버레이: 0.2초 뒤 대기 복귀. 일시정지 중에는 타이머가 가지 않는다.
	v.hurt(0.2)
	_check(v.current_anim() == &"hurt", "hurt overlay shows the hurt pose")
	v.set_time_rate(0.0)
	v.advance(1.0)
	_check(v.current_anim() == &"hurt", "paused: hurt overlay does not expire")
	v.set_time_rate(1.0)
	v.advance(0.25)
	_check(v.current_anim() == &"idle", "hurt overlay ends back in idle")

	# 잠금(counter): 대기 요청은 보류되고, 잠금이 끝나면 보류된 대기로 돌아간다.
	v.queue_free()
	_set_override("dawn_office_head_gregor")
	var c := _make_view(Unit.SKIN_OVERRIDE_KEY, 1, true)
	_check(c.has_real(&"counter"), "dawn office has a real counter gif for the lock check")
	_check(c.play_once(&"counter", 0.5), "play_once(counter) plays the real counter")
	c.play_state(&"move")
	_check(c.current_anim() == &"counter", "a move request during the counter lock is held")
	c.advance(0.6)
	_check(c.current_anim() == &"move" and c.current_state() == &"move", "after the lock the pending move applies")
	c.queue_free()
	_set_override(SKIN)


# ---------- Unit 통합 ----------

func _test_unit_sync() -> void:
	_set_override(SKIN)
	var ally := _make_unit("lcb_meursault", 1, 0)
	var enemy := _make_unit("lcb_meursault", 1, 1)
	_check(ally.has_skin_sprite() and enemy.has_skin_sprite(), "units with an override get a sprite")
	_check(not ally.sprite.flip_h and enemy.sprite.flip_h, "allies face right, enemies are mirrored")
	_check(ally.sprite.animation == "idle", "unit starts in idle")

	ally.machine.change(&"attack")
	_check(ally.sprite.animation == "skill_1", "attack state plays skill_1")
	ally.machine.change(&"idle")
	_check(ally.sprite.animation == "idle", "attack end returns to idle through IdleState.enter")

	# 히트 동기화: 논리 시각 = 적중 프레임 비율 × 논리 길이
	var dur := ally.basic_duration()
	var hits: Array = ally.hit_times_for("skill_1", 2, dur)
	var fr: Array[float] = SpriteLibrary.skill_hit_times(SKIN, 1, 1)
	_check(hits.size() == 2 and fr.size() >= 2, "skill_1 has two recorded hit times")
	if hits.size() == 2 and fr.size() >= 2:
		_check(is_equal_approx(float(hits[0]), fr[0] * dur) and is_equal_approx(float(hits[1]), fr[1] * dur),
			"coin hit times follow the gif hit frames over the logic duration")

	# 피격 · 경직 · 합 패배(counter 잠금 후 대기)
	ally.take_damage(3.0, null)
	ally._sync_skin(0.0)
	_check(ally.sprite.animation == "hurt", "damage shows the hurt pose")
	ally._sync_skin(0.3)
	_check(ally.sprite.animation == "idle", "hurt pose ends after 0.2s")
	ally.machine.change(&"stagger")
	ally._sync_skin(0.0)
	_check(ally.sprite.animation == "hurt", "stagger holds hurt")
	ally.machine.change(&"idle")
	ally._sync_skin(0.0)
	ally._clash_recoil()
	_check(ally.sprite.animation == "hurt", "clash loss without a counter gif shows hurt (not the skill gif)")
	ally.machine.change(&"idle")
	_check(ally.sprite.animation == "hurt", "the idle request is held by the short recoil lock")
	ally._sync_skin(0.3)
	_check(ally.sprite.animation == "idle", "after the recoil lock the unit is idle")
	# counter 원본이 있는 페르소나(dawn_office)는 합 패배 시 counter를 재생한다.
	_set_override("dawn_office_head_gregor")
	var cu := _make_unit("monster_dawn_office_head_gregor", 1, 0)
	_check(cu.view.has_real(&"counter") and cu.has_skin_sprite(), "dawn office persona has a real counter gif")
	cu._clash_recoil()
	_check(cu.sprite.animation == "counter", "clash loss plays counter when the gif exists")
	cu.machine.change(&"idle")
	_check(cu.sprite.animation == "counter", "the idle request is held by the counter lock")
	cu._sync_skin(0.6)
	_check(cu.sprite.animation == "idle", "after the counter lock the unit is idle")
	cu.queue_free()
	_set_override(SKIN)

	# 절차적 돌진: 스킬 gif가 없는 페르소나는 이동 포즈 + 돌진 플래그
	_set_override(NO_GIF)
	var t := _make_unit("lcb_meursault", 1, 0)
	t.start_action("skill_1", 0.9)
	_check(t._lunge_proc and t.sprite.animation == "move", "no gif: procedural lunge on the real move pose")
	t.machine.change(&"idle")
	_check(not t._lunge_proc, "idle clears the procedural lunge")

	# 사망: dead 포즈 유지 후 페이드 아웃(큐 해제)
	_set_override(SKIN)
	ally.die(null)
	_check(not ally.alive and (ally.sprite.animation == "dead" or ally.sprite.animation == "hurt"), "death plays dead (or hurt fallback)")

	ally.queue_free()
	enemy.queue_free()
	t.queue_free()
	_set_override("")


# ---------- helpers ----------

func _set_override(persona: String) -> void:
	Unit._skin_args_ready = true
	Unit._sprites_disabled = false
	Unit._skin_override = persona
	if not persona.is_empty():
		SpriteLibrary._ensure_skins()
		SpriteLibrary._skins[Unit.SKIN_OVERRIDE_KEY] = persona


func _make_view(skin_id: String, star_level: int, right: bool) -> UnitSprite:
	var v := UnitSprite.new()
	_holder.add_child(v)
	v.setup(skin_id, star_level, right, Unit.SKIN_HEIGHT_PX)
	return v


func _make_unit(unit_id: String, star_level: int, team: int) -> Unit:
	var u := Unit.new()
	u.setup(DataRegistry.get_unit(unit_id), star_level, team, [], {})
	_holder.add_child(u)
	return u
