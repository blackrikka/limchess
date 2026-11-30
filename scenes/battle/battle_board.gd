class_name BattleBoard
extends Node2D
## 실시간 8x4 자동 전투 보드.
## start(player_setup, enemy_setup, modifiers)로 개시한다.
## 결과는 battle_finished(player_won) 시그널과 EventBus.battle_finished로 전달된다.

signal battle_finished(player_won: bool)

const TIMEOUT := 60.0
const RESULT_DELAY := 1.6
const POPUP_LIFE := 0.9

var grid: BoardGrid = null
var units: Array = []
var modifiers: Dictionary = {}
var speed_scale := 1.0
var elapsed := 0.0
var running := false
var clash: ClashManager = null

var _finished := false
var _popups: Array = []
var _ui: CanvasLayer = null
var _time_label: Label = null
var _banner: Label = null
var _speed_buttons: Array = []


func _ready() -> void:
	_ensure_ready()
	var vp := get_viewport_rect().size
	var board_size := Vector2(BoardGrid.COLS * BoardGrid.CELL_W, BoardGrid.ROWS * BoardGrid.CELL_H)
	position = (vp - board_size) * 0.5 + Vector2(0, 10)


func _exit_tree() -> void:
	running = false
	if clash != null and clash.active:
		clash.cancel()


## player_setup / enemy_setup: [{"unit_id","star","gifts","cell":Vector2i}, ...]
func start(player_setup: Array, enemy_setup: Array, modifiers_in: Dictionary) -> void:
	_ensure_ready()
	_clear_units()
	modifiers = modifiers_in.duplicate()
	grid = BoardGrid.new()
	grid.setup(Vector2.ZERO)
	_spawn_team(player_setup, 0)
	_spawn_team(enemy_setup, 1)
	var start_sp := int(modifiers.get("start_team_sp", 0))
	for u in units:
		if u.team == 0 and start_sp != 0:
			u.add_sp(start_sp)
	SynergyEffects.apply_battle_start(units, {})
	elapsed = 0.0
	_finished = false
	running = true
	_refresh_speed_buttons()
	queue_redraw()


func _ensure_ready() -> void:
	if clash == null:
		clash = ClashManager.new()
		clash.board = self
		add_child(clash)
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
		btn.pressed.connect(_on_speed_pressed.bind(float(s)))
		bar.add_child(btn)
		_speed_buttons.append(btn)

	var center := CenterContainer.new()
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_ui.add_child(center)
	_banner = LimbusTheme.make_label("", 64, LimbusTheme.GOLD)
	_banner.visible = false
	center.add_child(_banner)
	_refresh_speed_buttons()


func _on_speed_pressed(v: float) -> void:
	speed_scale = v
	_refresh_speed_buttons()


func _refresh_speed_buttons() -> void:
	var values := [1.0, 2.0, 3.0]
	for i in _speed_buttons.size():
		var btn: Button = _speed_buttons[i]
		var on := absf(float(values[i]) - speed_scale) < 0.01
		btn.modulate = Color(1, 1, 1, 1) if on else Color(1, 1, 1, 0.45)


func _clear_units() -> void:
	if clash != null and clash.active:
		clash.cancel()
	for u in units:
		if is_instance_valid(u):
			u.queue_free()
	units.clear()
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


func _process(delta: float) -> void:
	if running and clash != null and clash.active:
		clash.process_clash(delta)
	elif running:
		var dt := delta * speed_scale
		elapsed += dt
		for u in units.duplicate():
			if clash != null and clash.active:
				break
			if is_instance_valid(u) and u.alive:
				u.tick(dt)
		_check_end()
	_update_popups(delta)
	_update_ui()
	queue_redraw()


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
	running = false
	if clash != null and clash.active:
		clash.cancel()
	Engine.time_scale = 1.0
	_banner.text = "승리 / VICTORY" if player_won else "패배 / DEFEAT"
	_banner.add_theme_color_override("font_color", LimbusTheme.GOLD if player_won else LimbusTheme.CRIMSON)
	_banner.visible = true
	get_tree().create_timer(RESULT_DELAY, true, false, true).timeout.connect(_emit_result.bind(player_won))


func _emit_result(player_won: bool) -> void:
	battle_finished.emit(player_won)
	EventBus.battle_finished.emit(player_won)


# ---------- 유닛 콜백 / 조회 ----------

## 가장 가까운 적(체비셰프 거리, 동률이면 유클리드). 없으면 null.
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
	return best


func on_unit_died(dead: Unit, killer: Variant, bleeding: bool) -> void:
	units.erase(dead)
	if grid != null:
		grid.vacate(dead.cell, dead)
	for u in units:
		if is_instance_valid(u) and u.alive and u.team == dead.team:
			u.add_sp(-10)
	if killer != null and is_instance_valid(killer) and killer.alive:
		killer.add_sp(10)
		if bleeding and killer.bleed_kill_mana > 0:
			add_team_mana(killer.team, float(killer.bleed_kill_mana))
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


func popup(pos: Vector2, text: String, color: Color) -> void:
	_popups.append({"pos": pos, "text": text, "color": color, "t": 0.0})


# ---------- 연출 / UI ----------

func _update_popups(delta: float) -> void:
	if _popups.is_empty():
		return
	var keep: Array = []
	for p in _popups:
		p["t"] = float(p["t"]) + delta
		p["pos"] = Vector2(p["pos"]) + Vector2(0, -28.0 * delta)
		if float(p["t"]) < POPUP_LIFE:
			keep.append(p)
	_popups = keep


func _update_ui() -> void:
	if _time_label == null:
		return
	var secs := int(elapsed)
	_time_label.text = "ROUND  %02d:%02d" % [secs / 60, secs % 60]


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

	# 합 번개
	if clash != null and clash.active and is_instance_valid(clash.unit_a) and is_instance_valid(clash.unit_b):
		var pa: Vector2 = clash.unit_a.position
		var pb: Vector2 = clash.unit_b.position
		var pts := PackedVector2Array()
		var steps := 8
		for i in range(steps + 1):
			var p := pa.lerp(pb, float(i) / float(steps))
			if i > 0 and i < steps:
				p += Vector2(randf_range(-10.0, 10.0), randf_range(-10.0, 10.0))
			pts.append(p)
		draw_polyline(pts, LimbusTheme.GOLD, 3.0)
		draw_polyline(pts, Color(1, 1, 1, 0.6), 1.0)

	# 데미지 팝업
	for p in _popups:
		var a := clampf(1.0 - float(p["t"]) / POPUP_LIFE, 0.0, 1.0)
		var c: Color = p["color"]
		draw_string(fnt, Vector2(p["pos"]), String(p["text"]), HORIZONTAL_ALIGNMENT_CENTER, 80.0, 22, Color(c.r, c.g, c.b, a))
