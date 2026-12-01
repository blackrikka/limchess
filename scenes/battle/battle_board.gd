class_name BattleBoard
extends Node2D
## 실시간 8x4 자동 전투 보드.
## start(player_setup, enemy_setup, modifiers)로 개시한다.
## 결과는 battle_finished(player_won) 시그널과 EventBus.battle_finished로 전달된다.

signal battle_finished(player_won: bool)

const TIMEOUT := 60.0
const RESULT_DELAY := 1.6
## 승패 배너 띠: 보드(y≈138 이후) 위쪽, ALLY/ENEMY 라벨과 겹치지 않는 상단 영역.
const BANNER_Y := 70.0
const BANNER_H := 40.0
## 팝업 연출(실시간 초 기준, 배속과 무관): 수명, 같은 유닛 세로 간격(최소), 가로 흔들림(±),
## 수명 동안 추가로 떠오르는 거리, 같은 키워드·같은 유닛 병합 창, 유닛당 동시 표시 상한, 보드 전체 상한.
const POPUP_LIFE := 1.0
const POPUP_LANE := 18.0
const POPUP_JITTER := 14.0
const POPUP_RISE := 14.0
const POPUP_MERGE_WINDOW := 0.25
const POPUP_CAP := 5
const POPUP_MAX_TOTAL := 90
## 3배속 이상(speed_scale >= 2)에서는 전투 이벤트가 3배 빨리 쌓이므로 밀도를 줄인다: 레인 간격, 유닛당 상한, 수명(×0.75).
const POPUP_LANE_FAST := 14.0
const POPUP_CAP_FAST := 4
const POPUP_LIFE_FAST := 0.75
## 같은 열(x) 유닛의 팝업 기준점을 찾을 때 쓰는 허용 범위(유닛 위쪽 px).
const POPUP_LEGACY_RANGE := Vector2(-120.0, 0.0)
## 1/2/3 키 → 배속.
const SPEED_KEYS := {KEY_1: 1.0, KEY_2: 2.0, KEY_3: 3.0}
## W사 T2 순간이동 쿨(유닛당, 전투 시간 기준).
const TELEPORT_COOLDOWN := 3.0
## 츠바이 T2 재부여 보호막 비율.
const ZWEI_REGRANT_RATIO := 0.15

var grid: BoardGrid = null
var units: Array = []
## 이번 전투에 등장한 모든 유닛(사망 유닛 포함). damage_report용.
var all_units: Array = []
var modifiers: Dictionary = {}
var speed_scale := 1.0
var elapsed := 0.0
var running := false
var paused := false
var result_won := false
var clash: ClashManager = null
## 교전 관리자(CV-2): 쌍 짝짓기·교환 스케줄러. modifiers["engage_off"]면 쌍을 만들지 않는다(v2 기준선).
var engage: EngageManager = null
var _sep_state: Dictionary = {}   ## instance_id -> 몸 분리 시각 오프셋(VisualSeparation 목표를 따라간 값)
## 디버그 훅: step()이 한 틱을 끝낼 때마다 호출된다(인자 없음). 불변식 검사용.
var tick_hook: Callable = Callable()

var _finished := false
var _home := Vector2.ZERO
var _shake_t := 0.0
var _shake_len := 0.0
var _shake_amp := 0.0
## 팝업 목록(생성 순서). 각 항목은 Dictionary: unit, rel, pos, prefix, value, text, color, big, jx, lift, age, end, pulse, hit, seq.
var _popups: Array = []
## 팝업 전용 드로잉 노드(유닛보다 위에 그린다). 팝업 시계는 실시간 delta 누적이다.
var _pop_view: Node2D = null
var _pop_clock := 0.0
var _pop_seq := 0
var _ui: CanvasLayer = null
var _time_label: Label = null
var _banner: Label = null
var _banner_strip: ColorRect = null
var _speed_buttons: Array = []
## step 끝에 일괄 실행되는 지연 효과(Callable). 실행 중 추가된 것은 다음 step에 처리된다.
var _queue: Array = []
## 순간이동 쿨: instance_id → 남은 초.
var _tp_cd: Dictionary = {}
## 츠바이 T2 재부여를 이미 쓴 유닛: instance_id → true.
var _zwei_done: Dictionary = {}
## 틱 순서 셔플 전용 RNG(start()에서 시드 설정).
var _order_rng := RandomNumberGenerator.new()


func _ready() -> void:
	_ensure_ready()
	var vp := get_viewport_rect().size
	var board_size := Vector2(BoardGrid.COLS * BoardGrid.CELL_W, BoardGrid.ROWS * BoardGrid.CELL_H)
	position = (vp - board_size) * 0.5 + Vector2(0, 10)
	_home = position


func _exit_tree() -> void:
	running = false
	_unbind_events()
	if clash != null and clash.active:
		clash.cancel()
	if engage != null:
		engage.cancel_all()


## player_setup / enemy_setup: [{"unit_id","star","gifts","cell":Vector2i}, ...]
func start(player_setup: Array, enemy_setup: Array, modifiers_in: Dictionary) -> void:
	_ensure_ready()
	_clear_units()
	_banner.visible = false
	_banner_strip.visible = false
	modifiers = modifiers_in.duplicate()
	grid = BoardGrid.new()
	grid.setup(Vector2.ZERO)
	_spawn_team(player_setup, 0)
	_spawn_team(enemy_setup, 1)
	var start_sp := int(modifiers.get("start_team_sp", 0))
	for u in units:
		if u.team == 0 and start_sp != 0:
			u.add_sp(start_sp)
	SynergyEffects.apply_battle_start(units, modifiers)
	_bind_events()
	# 전투 시드 1회 추출(틱 순서 셔플과 교전 RNG가 함께 쓴다). 기존 _order_rng 시드 소비 순서와 같다.
	var board_seed := randi()
	_order_rng.seed = board_seed
	_sep_state.clear()
	engage.setup(self, hash([board_seed, 0xC1A5]))
	elapsed = 0.0
	_finished = false
	paused = false
	result_won = false
	running = true
	_refresh_speed_buttons()
	queue_redraw()


func _ensure_ready() -> void:
	if clash == null:
		clash = ClashManager.new()
		clash.board = self
		add_child(clash)
	if engage == null:
		engage = EngageManager.new()
		add_child(engage)
	if _pop_view == null:
		_pop_view = Node2D.new()
		_pop_view.z_index = 100
		add_child(_pop_view)
		_pop_view.draw.connect(_draw_popups.bind(_pop_view))
	if _ui == null:
		_build_ui()


func _build_ui() -> void:
	_ui = CanvasLayer.new()
	_ui.layer = 20
	add_child(_ui)

	_time_label = LimbusTheme.make_label("ROUND  00:00", 20, LimbusTheme.GOLD)
	_time_label.position = Vector2(24, 16)
	_ui.add_child(_time_label)

	var bar := HBoxContainer.new()
	var vw := get_viewport_rect().size.x
	bar.position = Vector2(vw - 180.0, 14.0)
	bar.add_theme_constant_override("separation", 8)
	_ui.add_child(bar)
	for s in [1, 2, 3]:
		var btn: Button = LimbusTheme.make_button("%dx" % s, LimbusTheme.GOLD)
		btn.custom_minimum_size = Vector2(54, 34)
		# 포커스를 받으면 Space(일시정지)가 버튼 클릭으로 가로채지므로 포커스를 끈다.
		btn.focus_mode = Control.FOCUS_NONE
		btn.pressed.connect(_on_speed_pressed.bind(float(s)))
		bar.add_child(btn)
		_speed_buttons.append(btn)

	# 승패 배너는 상단 띠(반투명 바탕)에 그려 보드 위의 아군 유닛을 가리지 않는다.
	_banner_strip = ColorRect.new()
	_banner_strip.color = Color(0.0, 0.0, 0.0, 0.6)
	_banner_strip.set_anchors_and_offsets_preset(Control.PRESET_TOP_WIDE)
	_banner_strip.offset_top = BANNER_Y
	_banner_strip.offset_bottom = BANNER_Y + BANNER_H
	_banner_strip.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_banner_strip.visible = false
	_ui.add_child(_banner_strip)
	var center := CenterContainer.new()
	center.set_anchors_and_offsets_preset(Control.PRESET_TOP_WIDE)
	center.offset_top = BANNER_Y
	center.offset_bottom = BANNER_Y + BANNER_H
	center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_ui.add_child(center)
	_banner = LimbusTheme.make_label("", 32, LimbusTheme.GOLD)
	_banner.visible = false
	center.add_child(_banner)
	_refresh_speed_buttons()


func _unhandled_input(event: InputEvent) -> void:
	if not (event is InputEventKey) or not event.pressed or event.echo:
		return
	if event.keycode == KEY_SPACE:
		toggle_pause()
		get_viewport().set_input_as_handled()
	elif SPEED_KEYS.has(event.keycode):
		_on_speed_pressed(float(SPEED_KEYS[event.keycode]))
		get_viewport().set_input_as_handled()


func _on_speed_pressed(v: float) -> void:
	speed_scale = v
	_refresh_speed_buttons()


## 일시정지 토글. 합(Clash)은 비차단이므로 전장과 함께 멈춘다(CV-4).
func toggle_pause() -> void:
	if not running:
		return
	paused = not paused


func is_finished() -> bool:
	return _finished


func is_active() -> bool:
	return running and not _finished


## 디버그/치트: 현재 전투를 즉시 승/패로 끝낸다.
func debug_force_result(won: bool) -> void:
	if is_active():
		_finish(won)


func _refresh_speed_buttons() -> void:
	var values := [1.0, 2.0, 3.0]
	for i in _speed_buttons.size():
		var btn: Button = _speed_buttons[i]
		var on := absf(float(values[i]) - speed_scale) < 0.01
		btn.modulate = Color(1, 1, 1, 1) if on else Color(1, 1, 1, 0.45)


func _clear_units() -> void:
	if clash != null and clash.active:
		clash.cancel()
	if engage != null:
		engage.cancel_all()
	_unbind_events()
	for u in units:
		if is_instance_valid(u):
			u.queue_free()
	units.clear()
	all_units.clear()
	_queue.clear()
	_tp_cd.clear()
	_zwei_done.clear()
	_popups.clear()
	running = false


func _spawn_team(setup: Array, team: int) -> void:
	for entry in setup:
		if not (entry is Dictionary):
			continue
		var uid := String(entry.get("unit_id", ""))
		var ud: UnitData = DataRegistry.get_unit(uid)
		if ud == null:
			push_warning("BattleBoard: unknown unit id '%s'" % uid)
			continue
		var want = entry.get("cell", Vector2i(-1, -1))
		var c := Vector2i(-1, -1)
		if want is Vector2i:
			c = want
		elif want is Vector2:
			c = Vector2i(want)
		if not grid.in_bounds(c) or not BoardGrid.team_zone_ok(c, team) or not grid.units_at(c).is_empty():
			c = grid.find_free_adjacent(Vector2i(1, 1) if team == 0 else Vector2i(6, 1), team)
		if c == Vector2i(-1, -1):
			continue
		var u := Unit.new()
		u.board = self
		u.setup(ud, int(entry.get("star", 1)), team, entry.get("gifts", []), modifiers)
		add_child(u)
		u.place(c)
		units.append(u)
		all_units.append(u)


## 이벤트 연결: 혈찬(라 만차 T2)은 출혈 피해 시그널에서 처리한다.
func _bind_events() -> void:
	if not EventBus.status_triggered.is_connected(_on_status_triggered):
		EventBus.status_triggered.connect(_on_status_triggered)


func _unbind_events() -> void:
	if EventBus.status_triggered.is_connected(_on_status_triggered):
		EventBus.status_triggered.disconnect(_on_status_triggered)


func _on_status_triggered(unit: Variant, keyword: int, amount: int) -> void:
	if keyword != Enums.Keyword.BLEED or amount <= 0 or not units.has(unit):
		return
	var st = unit.status
	if st == null or st.foe_ctx == null:
		return
	if st.foe_ctx.theme(Enums.ThemeTag.LAMANCHALAND) < 2:
		return
	SynergyEffects.blood_feast(self, st.foe_ctx, float(amount) * SynergyEffects.BLOOD_FEAST_RATIO)


func _process(delta: float) -> void:
	step(delta)
	_update_popups(delta)
	_update_ui()
	_update_shake(delta)
	queue_redraw()


## 마나 스킨 시전 시 보드 흔들림(UI는 CanvasLayer라 영향 없음).
func shake(duration: float, amp: float) -> void:
	_shake_t = maxf(_shake_t, duration)
	_shake_len = maxf(_shake_len, duration)
	_shake_amp = maxf(_shake_amp, amp)


func _update_shake(delta: float) -> void:
	if _shake_t <= 0.0:
		return
	_shake_t = maxf(0.0, _shake_t - delta)
	var a := _shake_amp * (_shake_t / maxf(_shake_len, 0.001))
	if _shake_t <= 0.0:
		position = _home
		_shake_amp = 0.0
		_shake_len = 0.0
	else:
		position = _home + Vector2(randf_range(-a, a), randf_range(-a, a))


## 전투 한 틱. delta는 실시간 델타(_process가 넘기는 값, 헤드리스 하네스는 직접 넘긴다). 배속은 speed_scale로 곱한다.
## 헤드리스 봇/스모크 테스트는 이 함수를 직접 호출해 프레임 대기 없이 전투를 진행한다.
## 비파트너 몸 분리(시각 전용, VisualSeparation). 목표는 칸 기준 위치로 계산하고 SMOOTH 속도로 따라간다.
func _separate_units(dt: float) -> void:
	var live: Array = []
	for u in units:
		if is_instance_valid(u) and u.alive:
			live.append(u)
	var pos: Array = []
	var paired: Array = []
	var partner: Array = []
	for u in live:
		pos.append(u.position)
		var p = engage.pair_of(u) if engage != null else null
		paired.append(p != null)
		partner.append(-1)
	for i in live.size():
		var p = engage.pair_of(live[i]) if engage != null else null
		if p == null:
			continue
		var o = p.other(live[i])
		for j in live.size():
			if live[j] == o:
				partner[i] = j
	var tg: Array = VisualSeparation.targets(pos, paired, partner)
	var k := 1.0 - exp(-VisualSeparation.SMOOTH * maxf(0.0, dt))
	for i in live.size():
		var iid: int = live[i].get_instance_id()
		var cur: Vector2 = _sep_state.get(iid, Vector2.ZERO)
		var nxt: Vector2 = cur.lerp(tg[i], k)
		_sep_state[iid] = nxt
		live[i].apply_sep(nxt)


func step(delta: float) -> void:
	if not running or paused:
		return
	# 합(Clash)은 비차단이다(CV-4): 전장 틱을 멈추지 않는다. 교전(CV-2)은 유닛 tick 이전에 쌍을 구동한다.
	var dt := delta * speed_scale
	elapsed += dt
	for u0 in units:
		if is_instance_valid(u0):
			u0.clear_sep()   # 몸 분리 오프셋은 칸 기준 위치에서 이동·교전을 계산하도록 먼저 뺀다
	if clash != null:
		clash.process(dt)
	if engage != null:
		engage.update(dt)
	for u in _tick_order():
		if is_instance_valid(u) and u.alive:
			u.tick(dt)
	if engage != null:
		engage.refresh_facing()
	_separate_units(dt)
	flush_effects()
	tick_synergy(dt)
	_check_end()
	if tick_hook.is_valid():
		tick_hook.call()


## 이번 스텝의 틱 순서. 매 스텝 무작위로 섞어 같은 틱의 동시 공격에서 한 팀이 늘 먼저 맞히는 편향을 없앤다.
## 시드는 start()에서 전역 RNG로 한 번 뽑으므로 seed()로 고정된 하네스에서는 결정적이다.
func _tick_order() -> Array:
	var order: Array = units.duplicate()
	for i in range(order.size() - 1, 0, -1):
		var j := _order_rng.randi_range(0, i)
		var tmp = order[i]
		order[i] = order[j]
		order[j] = tmp
	return order


## 지연 효과 큐에 넣는다. 다음 flush_effects()(= step 끝)에 실행된다.
func queue_effect(cb: Callable) -> void:
	_queue.append(cb)


## 지연 효과를 일괄 실행한다. 실행 중 추가된 항목은 다음 flush에 처리된다(무한 재귀 차단).
func flush_effects() -> void:
	if _queue.is_empty():
		return
	var q := _queue
	_queue = []
	for cb in q:
		var c: Callable = cb
		if c.is_valid():
			c.call()


## 시너지 타이머: 순간이동 쿨 감소, 츠바이 T2 HP 40% 첫 진입 시 보호막 재부여.
func tick_synergy(dt: float) -> void:
	for k in _tp_cd.keys():
		_tp_cd[k] = maxf(0.0, float(_tp_cd[k]) - dt)
	for u in units:
		if not SynergyEffects.is_live(u) or u.syn == null:
			continue
		if u.syn.theme(Enums.ThemeTag.ZWEI) < 2:
			continue
		var key: int = u.get_instance_id()
		if _zwei_done.has(key):
			continue
		if float(u.hp) / maxf(float(u.max_hp), 0.001) < SynergyEffects.ZWEI_REGRANT_HP:
			_zwei_done[key] = true
			u.add_shield(float(u.max_hp) * ZWEI_REGRANT_RATIO, SynergyEffects.OPENING_SHIELD_DUR)


func _check_end() -> void:
	if _finished or not running:
		return
	var pa := _alive_count(0)
	var ea := _alive_count(1)
	if pa == 0:
		_finish(false)
	elif ea == 0:
		_finish(true)
	elif elapsed >= TIMEOUT:
		_finish(_hp_sum(0) > _hp_sum(1))


func _alive_count(team: int) -> int:
	var n := 0
	for u in units:
		if is_instance_valid(u) and u.alive and u.team == team:
			n += 1
	return n


func _hp_sum(team: int) -> float:
	var s := 0.0
	for u in units:
		if is_instance_valid(u) and u.alive and u.team == team:
			s += u.hp
	return s


func _finish(player_won: bool) -> void:
	if _finished:
		return
	_finished = true
	result_won = player_won
	running = false
	paused = false
	if clash != null and clash.active:
		clash.cancel()
	if engage != null:
		engage.cancel_all()
	Engine.time_scale = 1.0
	_banner.text = "승리 / VICTORY" if player_won else "패배 / DEFEAT"
	_banner.add_theme_color_override("font_color", LimbusTheme.GOLD if player_won else LimbusTheme.CRIMSON)
	_banner.visible = true
	_banner_strip.visible = true
	get_tree().create_timer(RESULT_DELAY, true, false, true).timeout.connect(_emit_result.bind(player_won))


func _emit_result(player_won: bool) -> void:
	battle_finished.emit(player_won)
	EventBus.battle_finished.emit(player_won)


# ---------- 유닛 콜백 / 조회 ----------

## 가장 가까운 적(체비셰프 거리, 동률이면 유클리드). 츠바이 도발이 걸리면 츠바이 유닛을 우선한다.
func find_nearest_enemy(from_unit: Unit) -> Unit:
	var best: Unit = null
	var best_d := 999
	var best_e := INF
	for u in units:
		if not is_instance_valid(u) or not u.alive or u.team == from_unit.team:
			continue
		var d := BoardGrid.chebyshev(from_unit.cell, u.cell)
		var e := Vector2(from_unit.cell).distance_to(Vector2(u.cell))
		if d < best_d or (d == best_d and e < best_e):
			best_d = d
			best_e = e
			best = u
	var taunt := _zwei_taunt(from_unit, best_d)
	if taunt != null:
		return taunt
	return best


## 츠바이 도발: 거리 2 이내의 츠바이(T1+) 적은, 가장 가까운 적과 거리 차 1 이하이면 우선 타겟이 된다.
func _zwei_taunt(from_unit: Unit, best_d: int) -> Unit:
	var pick: Unit = null
	var pick_d := 999
	for u in units:
		if not SynergyEffects.is_live(u) or u.team == from_unit.team:
			continue
		if int(u.data.theme_tag) != Enums.ThemeTag.ZWEI or u.syn == null or u.syn.theme(Enums.ThemeTag.ZWEI) < 1:
			continue
		var d := BoardGrid.chebyshev(from_unit.cell, u.cell)
		if d > 2 or d > best_d + 1:
			continue
		if d < pick_d:
			pick_d = d
			pick = u
	return pick


## 사망 훅(WP-B Unit.die가 status.snapshot()을 넘긴다). snap = {kw: {"p","c","scale"}}.
func on_unit_died(dead: Unit, killer: Variant, snap: Dictionary) -> void:
	units.erase(dead)
	if grid != null:
		grid.vacate(dead.cell, dead)
		grid.release_reservation(dead)
	for u in units:
		if is_instance_valid(u) and u.alive and u.team == dead.team:
			u.add_sp(-10)
	if killer != null and is_instance_valid(killer) and killer.alive:
		killer.add_sp(10)
	SynergyEffects.on_unit_died(self, dead, killer, snap)
	EventBus.unit_died.emit(dead)


func add_team_mana(team: int, amount: float) -> void:
	for u in units:
		if is_instance_valid(u) and u.alive and u.team == team:
			u.gain_mana(amount)


func apply_clash_win_bonus() -> void:
	var mana_gain := float(modifiers.get("clash_win_team_mana", 0))
	var sp_gain := int(modifiers.get("clash_win_team_sp", 0))
	for u in units:
		if not is_instance_valid(u) or not u.alive or u.team != 0:
			continue
		if mana_gain > 0.0:
			u.gain_mana(mana_gain)
		if sp_gain != 0:
			u.add_sp(sp_gain)


func heal_lowest_ally(team: int, amount: float) -> void:
	var best: Unit = null
	var best_r := 2.0
	for u in units:
		if not is_instance_valid(u) or not u.alive or u.team != team:
			continue
		var r: float = u.hp / u.max_hp
		if r < best_r:
			best_r = r
			best = u
	if best != null and amount > 0.0:
		best.hp = minf(best.max_hp, best.hp + amount)


## 살아있는 유닛 중 cell에서 체비셰프 r 이내. team < 0이면 양 팀 모두. (자기 칸 포함)
func units_in_radius(cell: Vector2i, r: int, team: int) -> Array:
	var out: Array = []
	for u in units:
		if not SynergyEffects.is_live(u):
			continue
		if team >= 0 and int(u.team) != team:
			continue
		if BoardGrid.chebyshev(u.cell, cell) <= r:
			out.append(u)
	return out


## W사 T2: 적 후열(아군 기준 가장 먼 적, 같으면 먼저 찾은 쪽)의 인접 빈 칸(적 진영)으로 u를 순간이동한다.
## 유닛당 TELEPORT_COOLDOWN 쿨. 성공하면 true.
func teleport_to_backline(u) -> bool:
	if not SynergyEffects.is_live(u) or grid == null:
		return false
	var key: int = u.get_instance_id()
	if float(_tp_cd.get(key, 0.0)) > 0.0:
		return false
	if u.get("state") == &"clash":
		return false
	var mine := int(u.team)
	var enemy_team := 1 - mine
	var back = null
	for e in units:
		if not SynergyEffects.is_live(e) or int(e.team) != enemy_team:
			continue
		if back == null:
			back = e
		elif (mine == 0 and e.cell.x > back.cell.x) or (mine == 1 and e.cell.x < back.cell.x):
			back = e
	if back == null:
		return false
	var best := Vector2i(-1, -1)
	var best_d := 99
	var best_e := INF
	for d in BoardGrid.NEIGHBORS:
		var c: Vector2i = back.cell + d
		if not grid.in_bounds(c) or not BoardGrid.team_zone_ok(c, enemy_team) or not grid.can_stop(c, u):
			continue
		var dd := BoardGrid.chebyshev(c, u.cell)
		var ee := Vector2(c).distance_to(Vector2(u.cell))
		if dd < best_d or (dd == best_d and ee < best_e):
			best_d = dd
			best_e = ee
			best = c
	if best.x < 0:
		return false
	u.step_to(best)
	if u.has_method("snap_to_cell"):
		u.snap_to_cell()
	_tp_cd[key] = TELEPORT_COOLDOWN
	return true


## 팀별 누적 피해 보고. {team: {"direct": f, kw(int): f, ...}}. 사망 유닛의 기록도 포함한다.
func damage_report() -> Dictionary:
	var out: Dictionary = {0: {"direct": 0.0}, 1: {"direct": 0.0}}
	for u in all_units:
		if not is_instance_valid(u):
			continue
		var d = u.get("dealt")
		if not (d is Dictionary):
			continue
		var t := int(u.team)
		if not out.has(t):
			out[t] = {"direct": 0.0}
		var row: Dictionary = out[t]
		for k in d:
			row[k] = float(row.get(k, 0.0)) + float(d[k])
	return out


## 위치만 주는 팝업(호환용). pos가 어떤 유닛의 팝업 기준점(유닛 위치 + 같은 열 위쪽 오프셋)이면 그 유닛에 붙인다.
## 찾지 못하면 고정 위치 팝업으로 남는다(스택 없음).
func popup(pos: Vector2, text: String, color: Color) -> void:
	var u := _unit_for_anchor(pos)
	if u != null:
		popup_unit(u, pos - u.position, text, -1, color)
	else:
		popup_unit(null, pos, text, -1, color)


## 유닛 팝업의 단일 진입점. rel은 유닛 원점 기준 오프셋(플레이트 위쪽)이다.
## value < 0 이면 텍스트만(병합 안 함). value >= 0 이면 prefix + 숫자이며, 같은 유닛·같은 prefix 팝업이
## POPUP_MERGE_WINDOW초 안에 있으면 숫자를 합쳐 하나로 만든다(예: "출혈 36"). big은 큰 글씨(치명).
func popup_unit(unit: Node2D, rel: Vector2, prefix: String, value: int, color: Color, big: bool = false) -> void:
	var has_unit := unit != null and is_instance_valid(unit)
	var uid := unit.get_instance_id() if has_unit else 0
	if has_unit and value >= 0:
		for i in range(_popups.size() - 1, -1, -1):
			var p: Dictionary = _popups[i]
			if int(p["uid"]) != uid or String(p["prefix"]) != prefix or int(p["value"]) < 0:
				continue
			if _pop_clock - float(p["hit"]) > POPUP_MERGE_WINDOW:
				continue
			p["value"] = int(p["value"]) + value
			p["text"] = prefix + str(p["value"])
			if big and not bool(p["big"]):
				p["big"] = true
				p["color"] = color
			p["hit"] = _pop_clock
			p["pulse"] = 1.0
			return
	_pop_seq += 1
	var base: Vector2 = unit.position if has_unit else Vector2.ZERO
	_popups.append({
		"unit": unit if has_unit else null,
		"uid": uid,
		"rel": rel,
		"pos": base + rel,
		"prefix": prefix,
		"value": value,
		"text": prefix + str(value) if value >= 0 else prefix,
		"color": color,
		"big": big,
		"jx": randf_range(-POPUP_JITTER, POPUP_JITTER),
		"lift": 0.0,
		"age": 0.0,
		"end": _popup_life(),
		"pulse": 0.0,
		"hit": _pop_clock,
		"seq": _pop_seq,
	})
	if _popups.size() > POPUP_MAX_TOTAL:
		_popups.remove_at(0)


## 배속 의존 팝업 상수 접근자. speed_scale < 2 이면 1x 값(POPUP_LIFE / POPUP_LANE / POPUP_CAP)을 그대로 쓴다.
func _popup_fast() -> bool:
	return speed_scale >= 2.0


func _popup_life() -> float:
	return POPUP_LIFE_FAST if _popup_fast() else POPUP_LIFE


func _popup_lane() -> float:
	return POPUP_LANE_FAST if _popup_fast() else POPUP_LANE


func _popup_cap() -> int:
	return POPUP_CAP_FAST if _popup_fast() else POPUP_CAP


## 팝업 기준점(popup 호환)에 해당하는 유닛: 같은 열(|dx|<2)이고 기준점이 유닛 위쪽 범위 안인 유닛 중 가장 아래 것.
func _unit_for_anchor(pos: Vector2) -> Node2D:
	var best: Node2D = null
	for u in units:
		if not is_instance_valid(u):
			continue
		var dy: float = pos.y - u.position.y
		if absf(pos.x - u.position.x) >= 2.0 or dy < POPUP_LEGACY_RANGE.x or dy > POPUP_LEGACY_RANGE.y:
			continue
		if best == null or u.position.y > best.position.y:
			best = u
	return best


# ---------- 연출 / UI ----------

func _update_popups(delta: float) -> void:
	_pop_clock += delta
	if _popups.is_empty():
		if _pop_view != null:
			_pop_view.queue_redraw()
		return
	var keep: Array = []
	for p in _popups:
		p["age"] = float(p["age"]) + delta
		p["pulse"] = maxf(0.0, float(p["pulse"]) - delta * 4.0)
		var u: Variant = p["unit"]
		if u != null and is_instance_valid(u):
			p["pos"] = Vector2(u.position) + Vector2(p["rel"])
		if float(p["age"]) < float(p["end"]):
			keep.append(p)
	_popups = keep
	# 유닛별 세로 레인: 가장 최근 것이 맨 아래(레인 0), 이전 것일수록 레인 간격만큼 위로. 상한 밖은 빨리 사라진다.
	var groups: Dictionary = {}
	for p in _popups:
		var key: int = int(p["uid"]) if int(p["uid"]) != 0 else -int(p["seq"])
		if not groups.has(key):
			groups[key] = []
		groups[key].append(p)
	for key in groups:
		var g: Array = groups[key]
		g.sort_custom(func(a, b): return int(a["seq"]) > int(b["seq"]))
		for i in range(g.size()):
			var p: Dictionary = g[i]
			p["lift"] = -_popup_lane() * float(i)
			if i >= _popup_cap():
				p["end"] = minf(float(p["end"]), float(p["age"]) + 0.2)
	if _pop_view != null:
		_pop_view.queue_redraw()


func _update_ui() -> void:
	if _time_label == null:
		return
	var secs := int(elapsed)
	var suffix := "  (일시정지 · SPACE)" if paused else ""
	_time_label.text = "ROUND  %02d:%02d%s" % [secs / 60, secs % 60, suffix]


func _draw() -> void:
	var fnt: Font = ThemeDB.fallback_font
	var w := BoardGrid.COLS * BoardGrid.CELL_W
	var h := BoardGrid.ROWS * BoardGrid.CELL_H
	var half := w * 0.5
	draw_rect(Rect2(-12, -12, w + 24, h + 24), Color(LimbusTheme.PANEL, 0.85))
	for x in BoardGrid.COLS:
		for y in BoardGrid.ROWS:
			var r := Rect2(x * BoardGrid.CELL_W, y * BoardGrid.CELL_H, BoardGrid.CELL_W, BoardGrid.CELL_H)
			var tint := Color(0.10, 0.10, 0.10, 1.0) if x < BoardGrid.COLS / 2 else Color(0.14, 0.05, 0.05, 1.0)
			draw_rect(r.grow(-2.0), tint)
			draw_rect(r, Color(LimbusTheme.GOLD, 0.22), false, 1.0)
	draw_line(Vector2(half, -12), Vector2(half, h + 12), LimbusTheme.CRIMSON, 2.0)
	draw_string(fnt, Vector2(12, -18), "ALLY  아군", HORIZONTAL_ALIGNMENT_LEFT, -1, 14, LimbusTheme.GOLD)
	draw_string(fnt, Vector2(w - 212, -18), "ENEMY  적", HORIZONTAL_ALIGNMENT_RIGHT, 200.0, 14, LimbusTheme.CRIMSON)


## 데미지 팝업 드로잉(_pop_view의 draw 신호에서 호출). cv는 팝업 노드이므로 그리기도 cv에 한다.
func _draw_popups(cv: CanvasItem) -> void:
	if _popups.is_empty():
		return
	var fnt: Font = ThemeDB.fallback_font
	for p in _popups:
		var f := clampf(float(p["age"]) / float(p["end"]), 0.0, 1.0)
		# 앞 60%는 불투명, 이후 선형으로 사라진다.
		var a := 1.0 if f < 0.6 else clampf(1.0 - (f - 0.6) / 0.4, 0.0, 1.0)
		if a <= 0.0:
			continue
		var text: String = p["text"]
		var size := 18 if bool(p["big"]) else 15
		var c: Color = (p["color"] as Color).lerp(Color.WHITE, float(p["pulse"]) * 0.5)
		var w := fnt.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, size).x
		# 텍스트 가운데 정렬. 기준선은 레인 높이에서 위로 떠오르며 흐려진다.
		var pos: Vector2 = Vector2(p["pos"]) + Vector2(float(p["jx"]), float(p["lift"]) - POPUP_RISE * f)
		var at := Vector2(pos.x - w * 0.5, pos.y)
		cv.draw_string(fnt, at + Vector2(1.5, 2.0), text, HORIZONTAL_ALIGNMENT_LEFT, -1, size, Color(0, 0, 0, 0.55 * a))
		cv.draw_string_outline(fnt, at, text, HORIZONTAL_ALIGNMENT_LEFT, -1, size, 4, Color(0, 0, 0, 0.9 * a))
		cv.draw_string(fnt, at, text, HORIZONTAL_ALIGNMENT_LEFT, -1, size, Color(c.r, c.g, c.b, a))
