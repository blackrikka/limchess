extends Node2D
## 스프라이트 동작 쇼케이스 영상 (Movie Maker로 녹화하는 개발용 씬). 실제 게임 코드만 쓴다: Unit(UnitSprite 소유) · BattleBoard · SpriteLibrary.
## 흐름: 인트로 카드 → Part 1 포즈 쇼케이스(페르소나별 단독 유닛: idle·move·hurt·guard·skill_1..3·dead)
##       → Part 2 실전 전투(BattleBoard 1x, 스킨 유닛 양측, 오버라이드 없음, 결과 배너까지) → 종료.
## 타임라인은 _process(delta)로 진행한다. Movie Maker의 --fixed-fps 로 delta가 고정되므로 영상 시간 = 프레임 수 / fps.
##
## 실행 (저장소 루트, 가상 디스플레이; 녹화는 --write-movie):
##   xvfb-run -a -s "-screen 0 1280x720x24" godot --path <복사본> res://scripts/dev/sprite_video.tscn \
##     --write-movie <out>/raw.avi --fixed-fps 30 --quit-after 20000 -- --timeout=900
## 옵션(-- 뒤):
##   --timeout=<초>        워치독(실제 시간, 기본 900). 넘으면 종료 코드 2.
##   --skill-speed=<배율>  스킬 gif 재생 배속(기본 1.0 = 실제 속도). 2.0이면 스킬 시간이 절반.
##   --parts=12            12면 전부, 1 또는 2만 골라 실행(디버깅용).
##   --seed=<정수>         Part 2 전투 난수 시드(기본 20260101). 같은 시드면 같은 전투.
##   --battle-cap=<초>     Part 2 안전 상한(기본 75). 전투는 끝나면 바로 다음으로 넘어간다.
## 한글 글꼴: 이 환경에는 Noto Sans KR이 없어 WenQuanYi Zen Hei 를 기본 글꼴로 쓴다(ThemeDB.fallback_font, 이 씬 프로세스에서만).

const STAGE_FLOOR_Y := 612.0
const IDLE_DUR := 1.5
const MOVE_DUR := 1.0
const HURT_DUR := 0.9
const GUARD_DUR := 0.8
const DEAD_DUR := 1.0
const SKILL_PAD := 0.25          ## 스킬 재생 뒤 대기 시간(복귀 모습을 보여 준다)
const PROC_DUR := 1.0            ## 스킬 gif가 없을 때 절차적 돌진 길이(배속 전)
const LUNGE_PX := 60.0
const CARD_DUR := 3.0
const BATTLE_CARD_DUR := 2.5
const RESULT_HOLD := 3.0
const BATTLE_CAP := 75.0
const FLASH_TIME := 0.12         ## Unit.flash 감쇠 시간(게임의 피격·타격 플래시와 같은 값)

## 페르소나 순회 목록. key = assets/sprites 폴더명, uid = 게임 unit_id(skins.json으로 페르소나에 연결).
const SEGMENTS := [
	{"uid": "liu_gregor", "star": 1, "key": "liu6_gregor", "ko": "남부 리우 협회 6과 그레고르", "en": "Liu 6 Gregor", "mirror": true},
	{"uid": "gregor_priest", "star": 1, "key": "lamancha_priest_gregor", "ko": "라만차랜드 신부 그레고르 · 폼 I", "en": "Lamancha Priest Gregor · Form I (star 1)"},
	{"uid": "gregor_priest", "star": 2, "key": "lamancha_priest_gregor_ii", "ko": "라만차랜드 신부 그레고르 · 폼 II", "en": "Lamancha Priest Gregor · Form II (star 2)"},
	{"uid": "gregor_priest", "star": 3, "key": "lamancha_priest_gregor_iii", "ko": "라만차랜드 신부 그레고르 · 폼 III", "en": "Lamancha Priest Gregor · Form III (star 3)"},
	{"uid": "lcb_gregor", "star": 1, "key": "lcb_gregor", "ko": "LCB 수감자 그레고르", "en": "LCB Prisoner Gregor"},
	{"uid": "zwei_gregor", "star": 1, "key": "zwei4_gregor", "ko": "남부 츠바이 협회 4과 그레고르", "en": "Zwei 4 Gregor"},
	{"uid": "monster_tarae_nest_b2f_gregor", "star": 1, "key": "tarae_nest_b2f_gregor", "ko": "오트쿠튀르 르루주 B2F 타래둥지 그레고르", "en": "Tarae Nest B2F Gregor · no skill gifs"},
]

var _speed := 1.0
var _seed := 20260101
var _battle_cap := BATTLE_CAP
var _timeout := 900.0
var _parts := "12"

var _font: SystemFont = null
var _stage: Node2D = null
var _ui_layer: CanvasLayer = null
var _band: ColorRect = null
var _band_line: ColorRect = null
var _lbl: Dictionary = {}

var _steps: Array = []
var _idx := -1
var _step_t := 0.0
var _elapsed := 0.0
var _actors: Array = []
var _board: BattleBoard = null
var _done := false


func _ready() -> void:
	_parse_args()
	get_tree().create_timer(_timeout, true, false, true).timeout.connect(func() -> void:
		print("WATCHDOG timeout after %.0fs, quitting" % _timeout)
		get_tree().quit(2))
	_setup_font()
	_build_layers()
	_build_timeline()
	print("SPRITE_VIDEO steps=%d speed=%.2f seed=%d parts=%s" % [_steps.size(), _speed, _seed, _parts])


func _parse_args() -> void:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--timeout="):
			_timeout = float(a.substr(10))
		elif a.begins_with("--skill-speed="):
			_speed = maxf(0.1, float(a.substr(14)))
		elif a.begins_with("--seed="):
			_seed = int(a.substr(7))
		elif a.begins_with("--battle-cap="):
			_battle_cap = float(a.substr(13))
		elif a.begins_with("--parts="):
			_parts = a.substr(8)


## 개발용: 이 프로세스의 기본 글꼴을 한글이 있는 시스템 글꼴로 바꾼다(게임 코드는 건드리지 않는다).
func _setup_font() -> void:
	_font = SystemFont.new()
	_font.font_names = PackedStringArray(["WenQuanYi Zen Hei", "Unifont", "Noto Sans CJK KR", "Malgun Gothic"])
	ThemeDB.fallback_font = _font


func _build_layers() -> void:
	var bg := CanvasLayer.new()
	bg.layer = -10
	add_child(bg)
	var rect := ColorRect.new()
	rect.color = LimbusTheme.BG
	rect.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	bg.add_child(rect)

	_stage = Node2D.new()
	add_child(_stage)
	var floor_line := ColorRect.new()
	floor_line.position = Vector2(160.0, STAGE_FLOOR_Y)
	floor_line.size = Vector2(960.0, 2.0)
	floor_line.color = Color(LimbusTheme.GOLD, 0.55)
	floor_line.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_stage.add_child(floor_line)

	_ui_layer = CanvasLayer.new()
	_ui_layer.layer = 5
	add_child(_ui_layer)
	_band = ColorRect.new()
	_band.position = Vector2(0.0, 632.0)
	_band.size = Vector2(1280.0, 88.0)
	_band.color = Color(0.0, 0.0, 0.0, 0.72)
	_band.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_ui_layer.add_child(_band)
	_band_line = ColorRect.new()
	_band_line.position = Vector2(0.0, 632.0)
	_band_line.size = Vector2(1280.0, 2.0)
	_band_line.color = LimbusTheme.GOLD
	_band_line.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_ui_layer.add_child(_band_line)

	_mk("part_ko", Vector2(28.0, 14.0), 1100.0, 20, LimbusTheme.GOLD, HORIZONTAL_ALIGNMENT_LEFT)
	_mk("part_en", Vector2(28.0, 42.0), 1100.0, 15, LimbusTheme.BONE, HORIZONTAL_ALIGNMENT_LEFT)
	_mk("persona_ko", Vector2(0.0, 40.0), 1280.0, 36, LimbusTheme.GOLD, HORIZONTAL_ALIGNMENT_CENTER)
	_mk("persona_en", Vector2(0.0, 92.0), 1280.0, 20, LimbusTheme.BONE, HORIZONTAL_ALIGNMENT_CENTER)
	_mk("state_ko", Vector2(40.0, 642.0), 560.0, 28, LimbusTheme.GOLD, HORIZONTAL_ALIGNMENT_LEFT)
	_mk("state_en", Vector2(40.0, 682.0), 560.0, 17, LimbusTheme.BONE, HORIZONTAL_ALIGNMENT_LEFT)
	_mk("sub_ko", Vector2(600.0, 646.0), 640.0, 18, LimbusTheme.BONE, HORIZONTAL_ALIGNMENT_RIGHT)
	_mk("sub_en", Vector2(600.0, 674.0), 640.0, 15, Color(0.72, 0.70, 0.64), HORIZONTAL_ALIGNMENT_RIGHT)
	_mk("card_ko", Vector2(0.0, 236.0), 1280.0, 48, LimbusTheme.GOLD, HORIZONTAL_ALIGNMENT_CENTER)
	_mk("card_en", Vector2(0.0, 312.0), 1280.0, 26, LimbusTheme.BONE, HORIZONTAL_ALIGNMENT_CENTER)
	_mk("card_sub_ko", Vector2(0.0, 372.0), 1280.0, 18, LimbusTheme.BONE, HORIZONTAL_ALIGNMENT_CENTER)
	_mk("card_sub_en", Vector2(0.0, 400.0), 1280.0, 15, Color(0.72, 0.70, 0.64), HORIZONTAL_ALIGNMENT_CENTER)
	_set_layout("card")


func _mk(key: String, pos: Vector2, w: float, fs: int, col: Color, align: int) -> void:
	var l := Label.new()
	l.position = pos
	l.size = Vector2(w, fs * 1.6)
	l.horizontal_alignment = align
	l.add_theme_font_override("font", _font)
	l.add_theme_font_size_override("font_size", fs)
	l.add_theme_color_override("font_color", col)
	l.add_theme_color_override("font_outline_color", Color.BLACK)
	l.add_theme_constant_override("outline_size", 4)
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_ui_layer.add_child(l)
	_lbl[key] = l


func _want(part: String) -> bool:
	return _parts.contains(part)


# ---------------------------------------------------------------- timeline

func _build_timeline() -> void:
	if _want("1"):
		_add(CARD_DUR, _ui("card", {
			"card": ["스프라이트 동작 테스트", "Sprite playback test"],
			"card_sub": ["림버스 스타일 · 팬 제작 스프라이트 · 실제 게임 코드", "Limbus style · fan sprites · real game code"],
		}))
		for i in SEGMENTS.size():
			_build_segment(i)
	if _want("2"):
		_add(BATTLE_CARD_DUR, _ui("card", {
			"card": ["PART 2 · 실전 전투 (1x)", "Part 2 · Live battle at 1x"],
			"card_sub": ["아군 4명 대 적 4명 · 스킨 유닛 · 오버라이드 없음", "4 allies vs 4 enemies · skinned units · no overrides"],
		}))
		_add(_battle_cap, _battle_ui(), Callable(self, "_start_battle"), Callable(self, "_battle_tick"), Callable(self, "_battle_done"))
		_add(RESULT_HOLD, _battle_ui(), Callable(self, "_show_result"))


## 단계 하나를 추가한다. ui: 자막 사전, enter: 시작 시 1회, tick(t): 매 프레임(t = 단계 내 경과), done_when: 조기 종료 조건.
func _add(dur: float, ui: Dictionary, enter = null, tick = null, done_when = null) -> void:
	_steps.append({"dur": dur, "ui": ui, "enter": enter, "tick": tick, "done": done_when})


func _build_segment(idx: int) -> void:
	var seg: Dictionary = SEGMENTS[idx]
	var uid: String = seg["uid"]
	var star: int = seg["star"]
	var part := ["PART 1 · 포즈 쇼케이스  %d/%d" % [idx + 1, SEGMENTS.size()],
			"Part 1 · Pose showcase %d/%d" % [idx + 1, SEGMENTS.size()]]
	var persona := [seg["ko"], "%s · %s" % [seg["en"], seg["key"]]]
	var mirror: bool = seg.get("mirror", false)

	var idle_nat := _gif_len(uid, star, "idle")
	var idle_sub := ["gif %.2f s 루프" % idle_nat, "gif %.2f s loop" % idle_nat]
	if mirror:
		idle_sub = ["오른쪽: 적 팀 복사본(좌우 반전) · gif %.2f s 루프" % idle_nat,
				"right: enemy-team copy, mirrored · gif %.2f s loop" % idle_nat]
	_add(IDLE_DUR, _stage_ui(part, persona, ["대기 (idle)", "Idle · loop"], idle_sub, LimbusTheme.GOLD),
			func() -> void:
				_spawn_segment(seg)
				_pose_all(&"idle"))

	_add(MOVE_DUR, _stage_ui(part, persona, ["이동 (move)", "Move · loop"],
			["1프레임 이미지 + 위아래 흔들림 트윈", "1-frame image + bob tween"], LimbusTheme.GOLD),
			func() -> void: _pose_all(&"move"))

	_add(HURT_DUR, _stage_ui(part, persona, ["피격 (hurt)", "Hurt"],
			["1프레임 + 흰색 플래시, %.1f s 유지" % HURT_DUR, "1 frame + white flash, held %.1f s" % HURT_DUR], LimbusTheme.CRIMSON),
			func() -> void: _hurt_all())

	_add(GUARD_DUR, _stage_ui(part, persona, ["방어 (guard)", "Guard"],
			["1프레임 이미지", "1-frame image"], LimbusTheme.GOLD),
			func() -> void: _pose_all(&"guard"))

	for k in [1, 2, 3]:
		_build_skill(part, persona, seg, k)

	var dead_real := SpriteLibrary.has_real_state(uid, "dead", star)
	var dead_sub := ["dead gif %.2f s" % _gif_len(uid, star, "dead"), "dead gif %.2f s" % _gif_len(uid, star, "dead")]
	if not dead_real:
		dead_sub = ["dead gif 없음 → 폴백 (hurt 포즈)", "no dead gif → fallback (hurt pose)"]
	_add(DEAD_DUR, _stage_ui(part, persona, ["사망 (dead)", "Dead"], dead_sub, LimbusTheme.CRIMSON),
			func() -> void: _pose_all(&"dead"))


func _build_skill(part: Array, persona: Array, seg: Dictionary, k: int) -> void:
	var uid: String = seg["uid"]
	var star: int = seg["star"]
	var anim := "skill_%d" % k
	var real := SpriteLibrary.has_real_state(uid, anim, star)
	var nat := _gif_len(uid, star, anim)
	var logic := (nat if real else PROC_DUR) / _speed
	var hits := SpriteLibrary.skill_hit_times(uid, k, star).size()
	var sub: Array
	if real:
		sub = ["gif %.2f s · 타격 %d회 · 재생 %.1fx" % [nat, hits, _speed],
				"gif %.2f s · %d hits · playback %.1fx" % [nat, hits, _speed]]
	else:
		sub = ["gif 없음 → 절차적 돌진 (앞으로 %d px 후 복귀)" % int(LUNGE_PX),
				"no gif → procedural lunge (%d px forward, then back)" % int(LUNGE_PX)]
	var ui := _stage_ui(part, persona, ["스킬 %d (%s)" % [k, anim], "Skill %d · %s" % [k, anim]], sub, LimbusTheme.GOLD)
	var enter := func() -> void: _skill_all(anim, logic)
	var tick = null
	if not real:
		tick = func(t: float) -> void: _lunge_tick(t, logic)
	_add(logic + SKILL_PAD, ui, enter, tick)


func _battle_ui() -> Dictionary:
	return _ui("battle", {
		"part": ["PART 2 · 실전 전투 (1x)", "Part 2 · Live battle at 1x · BattleBoard"],
		"state": ["전투 진행", "Battle in progress"],
		"sub": ["", ""],
	})


func _ui(layout: String, pairs: Dictionary) -> Dictionary:
	var out := {"layout": layout}
	for k in pairs.keys():
		var pair: Array = pairs[k]
		out[String(k) + "_ko"] = String(pair[0])
		out[String(k) + "_en"] = String(pair[1])
	return out


func _stage_ui(part: Array, persona: Array, state: Array, sub: Array, color: Color) -> Dictionary:
	var ui := _ui("stage", {"part": part, "persona": persona, "state": state, "sub": sub})
	ui["color"] = color
	return ui


# ---------------------------------------------------------------- runner

func _process(delta: float) -> void:
	if _done:
		return
	# 영상 시간: 합(clash) 슬로모션(Engine.time_scale)을 되돌린 시간으로 단계를 진행해 자막 시각이 영상 시각과 맞게 한다.
	var dt := delta / maxf(Engine.time_scale, 0.001)
	_elapsed += dt
	for a in _actors:
		if is_instance_valid(a):
			a.flash = maxf(0.0, a.flash - dt)
	if _idx < 0:
		_advance()
	else:
		_step_t += dt
		var st: Dictionary = _steps[_idx]
		var finished: bool = _step_t >= float(st["dur"])
		if not finished and st["done"] is Callable and (st["done"] as Callable).is_valid():
			finished = bool((st["done"] as Callable).call())
		if finished:
			_advance()
			if _done:
				return
	var cur: Dictionary = _steps[_idx]
	if cur["tick"] is Callable and (cur["tick"] as Callable).is_valid():
		(cur["tick"] as Callable).call(_step_t)


func _advance() -> void:
	_idx += 1
	_step_t = 0.0
	if _idx >= _steps.size():
		_finish()
		return
	var st: Dictionary = _steps[_idx]
	_reset_actor_flags()
	_apply_ui(st["ui"])
	if st["enter"] is Callable and (st["enter"] as Callable).is_valid():
		(st["enter"] as Callable).call()
	var cue: String = String(st["ui"].get("state_en", st["ui"].get("card_en", "")))
	print("CUE t=%.2f %s" % [_elapsed, cue])


func _finish() -> void:
	_done = true
	print("SPRITE_VIDEO done t=%.2f" % _elapsed)
	get_tree().quit(0)


func _apply_ui(ui: Dictionary) -> void:
	var layout := String(ui.get("layout", ""))
	_set_layout(layout)
	for k in ui.keys():
		if k == "layout" or k == "color":
			continue
		if _lbl.has(k):
			_lbl[k].text = String(ui[k])
	_lbl["state_ko"].add_theme_color_override("font_color", ui.get("color", LimbusTheme.GOLD))


func _set_layout(layout: String) -> void:
	var stage := layout == "stage"
	var battle := layout == "battle"
	var card := layout == "card"
	_stage.visible = stage
	_band.visible = stage or battle
	_band_line.visible = stage or battle
	# 전투 화면에서는 보드 자체의 ROUND 라벨(왼쪽 위)과 겹치지 않도록 머리말을 가운데 위로 옮긴다.
	var top_center := battle
	for k in ["part_ko", "part_en"]:
		_lbl[k].visible = stage or battle
	_lbl["part_ko"].position = Vector2(0.0, 8.0) if top_center else Vector2(28.0, 14.0)
	_lbl["part_ko"].size = Vector2(1280.0 if top_center else 1100.0, 32.0)
	_lbl["part_ko"].horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER if top_center else HORIZONTAL_ALIGNMENT_LEFT
	_lbl["part_en"].position = Vector2(0.0, 36.0) if top_center else Vector2(28.0, 42.0)
	_lbl["part_en"].size = Vector2(1280.0 if top_center else 1100.0, 24.0)
	_lbl["part_en"].horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER if top_center else HORIZONTAL_ALIGNMENT_LEFT
	for k in ["persona_ko", "persona_en"]:
		_lbl[k].visible = stage
	for k in ["state_ko", "state_en", "sub_ko", "sub_en"]:
		_lbl[k].visible = stage or battle
	for k in ["card_ko", "card_en", "card_sub_ko", "card_sub_en"]:
		_lbl[k].visible = card
	if not stage:
		_clear_actors()


# ---------------------------------------------------------------- Part 1 (포즈)

func _spawn(uid: String, star: int, team: int, x: float, sc: float) -> Unit:
	var ud: UnitData = DataRegistry.get_unit(uid)
	var u := Unit.new()
	u.setup(ud, star, team, [], {})
	_stage.add_child(u)
	u.scale = Vector2(sc, sc)
	u.position = Vector2(x, STAGE_FLOOR_Y - Unit.SKIN_FEET_Y * sc)
	if u.view != null:
		u.view.hit_frame.connect(func(_i: int) -> void: u.flash = FLASH_TIME)
	_actors.append(u)
	return u


func _spawn_segment(seg: Dictionary) -> void:
	_clear_actors()
	var uid: String = seg["uid"]
	var star: int = seg["star"]
	if seg.get("mirror", false):
		_spawn(uid, star, 0, 400.0, 2.0)
		_spawn(uid, star, 1, 880.0, 2.0)
	else:
		_spawn(uid, star, 0, 640.0, 2.2)


func _clear_actors() -> void:
	for a in _actors:
		if is_instance_valid(a):
			a.queue_free()
	_actors.clear()


func _pose_all(p: StringName) -> void:
	for a in _actors:
		if is_instance_valid(a):
			a.pose(p)


func _hurt_all() -> void:
	for a in _actors:
		if is_instance_valid(a):
			a.pose(&"idle")
			a.flash = FLASH_TIME
			if a.view != null:
				a.view.hurt(HURT_DUR)


func _skill_all(anim: String, logic: float) -> void:
	for a in _actors:
		if is_instance_valid(a):
			a.state = &"skill"
			a.start_action(anim, logic)


func _lunge_tick(t: float, logic: float) -> void:
	var k := clampf(t / maxf(logic, 0.01), 0.0, 1.0)
	var off := sin(PI * k) * LUNGE_PX
	for a in _actors:
		if is_instance_valid(a):
			a.lunge = off


## 단계마다 이전 자세를 정리한다: 돌진 오프셋 0, 상태 idle, 대기 포즈(잠금·보류·기저 상태 해제).
func _reset_actor_flags() -> void:
	for a in _actors:
		if is_instance_valid(a):
			a.lunge = 0.0
			a.state = &"idle"
			a.pose(&"idle")


func _gif_len(uid: String, star: int, anim: String) -> float:
	var states: Dictionary = SpriteLibrary.get_unit_meta(uid, star).get("states", {})
	if not states.has(anim):
		return 0.0
	var total := 0.0
	for ms in (states[anim] as Dictionary).get("durations_ms", []):
		total += float(ms)
	return total / 1000.0


# ---------------------------------------------------------------- Part 2 (실전 전투)

func _start_battle() -> void:
	seed(_seed)
	_board = BattleBoard.new()
	add_child(_board)
	var ps := [
		{"unit_id": "liu_gregor", "star": 1, "gifts": [], "cell": Vector2i(0, 1)},
		{"unit_id": "gregor_priest", "star": 2, "gifts": [], "cell": Vector2i(2, 0)},
		{"unit_id": "lcb_gregor", "star": 1, "gifts": [], "cell": Vector2i(1, 2)},
		{"unit_id": "zwei_gregor", "star": 1, "gifts": [], "cell": Vector2i(3, 2)},
	]
	var es := [
		{"unit_id": "monster_g_chief_gregor", "star": 1, "gifts": [], "cell": Vector2i(5, 1)},
		{"unit_id": "monster_night_awl_capitano_gregor", "star": 1, "gifts": [], "cell": Vector2i(6, 2)},
		{"unit_id": "monster_ryogopa_assistant_gregor", "star": 1, "gifts": [], "cell": Vector2i(4, 0)},
		{"unit_id": "edgar_heir_gregor", "star": 1, "gifts": [], "cell": Vector2i(7, 1)},
	]
	_board.start(ps, es, {})
	_board.speed_scale = 1.0


func _battle_tick(_t: float) -> void:
	if _board == null:
		return
	var ally := 0
	var foe := 0
	for u in _board.units:
		if is_instance_valid(u) and u.alive:
			if u.team == 0:
				ally += 1
			else:
				foe += 1
	_lbl["state_ko"].text = "아군 %d명 · 적 %d명 생존" % [ally, foe]
	_lbl["state_en"].text = "Allies %d · Enemies %d alive" % [ally, foe]
	_lbl["sub_ko"].text = "전투 시간 %.1f s · 1x · 제한 60 s" % _board.elapsed
	_lbl["sub_en"].text = "Battle time %.1f s · 1x · 60 s limit" % _board.elapsed


func _battle_done() -> bool:
	return _board != null and _board.is_finished()


func _show_result() -> void:
	if _board == null:
		return
	var won := _board.result_won
	_lbl["state_ko"].text = "결과: 승리" if won else "결과: 패배"
	_lbl["state_en"].text = "Result: VICTORY" if won else "Result: DEFEAT"
	_lbl["state_ko"].add_theme_color_override("font_color", LimbusTheme.GOLD if won else LimbusTheme.CRIMSON)
	_lbl["sub_ko"].text = "전투 시간 %.1f s" % _board.elapsed
	_lbl["sub_en"].text = "Battle time %.1f s" % _board.elapsed
