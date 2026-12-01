extends Node2D
## 합 v3 연출 확인 영상(CV-3 개발용 Movie Maker 씬). 실제 게임 코드만 쓴다: BattleBoard · Unit · UnitSprite · EngageManager · ClashManager.
## 흐름: 1) 1:1 교전 — 접근, 접촉 슬라이드, 합(CLASH) 라운드와 교환(AR), 가드·피격
##       2) 1:1 중합 — 마나 100 스킬 시전자 × 마나 80 수비자(합 창). 시작 시점에 마나만 설정한다(개발 전용 연출 장치)
##       3) 4:4 실전(1x) — 결과 배너까지
## 화면 하단이 아니라 각 유닛 머리 위에 SP 수치를 한 번 더 적는다(이 개발 씬에서만).
##
## 실행 (저장소 복사본, 가상 디스플레이, 녹화):
##   xvfb-run -a -s "-screen 0 1280x720x24" godot --path <복사본> res://scripts/dev/clash_video.tscn \
##     --write-movie <out>/raw.avi --fixed-fps 30 --quit-after 2000 -- --timeout=300 --seed=20260101
## 옵션(-- 뒤): --timeout=<실제 초>(워치독, 넘으면 종료 코드 2), --seed=<정수>.
## 한글 글꼴: WenQuanYi Zen Hei 등 시스템 글꼴을 이 씬 프로세스의 기본 글꼴로 쓴다.

const PHASES := [
	{"ko": "1 · 1:1 교전: 접근 → 접촉 슬라이드 → 합(CLASH)과 교환(AR)",
		"en": "1 · 1:1 duel: approach, contact slide, CLASH and exchanges", "dur": 9.0, "kind": "duel"},
	{"ko": "2 · 중합(HEAVY CLASH): 마나 100 스킬 × 마나 80% 수비자",
		"en": "2 · Heavy clash: full-mana skill vs 80% mana defender", "dur": 7.0, "kind": "heavy"},
	{"ko": "3 · 4:4 실전 (1x)", "en": "3 · 4v4 live battle (1x)", "dur": 12.0, "kind": "team"},
]
const FINISH_HOLD := 1.5          ## 전투가 끝난 뒤 결과를 보여 주는 시간(영상 초)
const SP_BLUE := Color("#4fa3ff")
const CRIMSON := Color("#c1121f")

var _seed := 20260101
var _timeout := 300.0
var _phase := -1
var _pt := 0.0
var _finish_t := -1.0
var _board: BattleBoard = null
var _staged := false
var _done := false
var _title: Label = null
var _sub: Label = null
var _sp_labels: Dictionary = {}
var _font: SystemFont = null


func _ready() -> void:
	_parse_args()
	_setup_font()
	var bg := ColorRect.new()
	bg.color = Color("#0d0d10")
	bg.size = Vector2(1280.0, 720.0)
	bg.z_index = -100
	add_child(bg)
	_title = _mk_label(Vector2(24.0, 650.0), 26, LimbusTheme.GOLD)
	_sub = _mk_label(Vector2(24.0, 684.0), 16, LimbusTheme.BONE)
	get_tree().create_timer(_timeout).timeout.connect(func():
		print("WATCHDOG timeout after %.0fs, quitting" % _timeout)
		get_tree().quit(2))


func _parse_args() -> void:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--ally="):
			_ally_id = a.substr(7)
		elif a.begins_with("--enemy="):
			_enemy_id = a.substr(8)
		elif a.begins_with("--timeout="):
			_timeout = maxf(10.0, a.substr(10).to_float())
		elif a.begins_with("--seed="):
			_seed = a.substr(7).to_int()


func _setup_font() -> void:
	_font = SystemFont.new()
	_font.font_names = PackedStringArray(["WenQuanYi Zen Hei", "Unifont", "Noto Sans CJK KR", "Malgun Gothic"])
	ThemeDB.fallback_font = _font


func _mk_label(pos: Vector2, fs: int, col: Color) -> Label:
	var l := Label.new()
	l.position = pos
	l.size = Vector2(1240.0, 40.0)
	l.add_theme_font_size_override("font_size", fs)
	l.add_theme_color_override("font_color", col)
	l.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.9))
	l.add_theme_constant_override("outline_size", 4)
	l.z_index = 90
	add_child(l)
	return l


func _process(delta: float) -> void:
	if _done:
		return
	_pt += delta
	if _phase < 0 or _phase_done():
		_next_phase()
		if _done:
			return
	_tick_phase()
	_update_labels()


func _phase_done() -> bool:
	var spec: Dictionary = PHASES[_phase]
	if _board != null and _board.is_finished() and _finish_t < 0.0:
		_finish_t = _pt
	if _finish_t >= 0.0 and _pt - _finish_t >= FINISH_HOLD:
		return true
	if _pt >= float(spec["dur"]):
		if _board != null and is_instance_valid(_board) and _board.engage != null:
			print("PHASE %d end t=%.2f elapsed=%.2f engage=%s" % [_phase + 1, _pt, _board.elapsed, str(_board.engage.stats())])
		return true
	return false


func _next_phase() -> void:
	_clear_board()
	_phase += 1
	if _phase >= PHASES.size():
		_finish()
		return
	_pt = 0.0
	_finish_t = -1.0
	_staged = false
	seed(_seed + _phase)
	var spec: Dictionary = PHASES[_phase]
	_title.text = String(spec["ko"])
	_sub.text = String(spec["en"])
	_board = BattleBoard.new()
	add_child(_board)
	match String(spec["kind"]):
		"duel":
			_board.start([_entry(_ally_id, 1, Vector2i(2, 1))],
					[_entry(_enemy_id, 1, Vector2i(5, 1))], {})
		"heavy":
			_board.start([_entry("gregor_priest", 2, Vector2i(2, 1))],
					[_entry("edgar_heir_gregor", 1, Vector2i(5, 1))], {})
		_:
			_board.start([
				_entry("liu_gregor", 1, Vector2i(0, 1)),
				_entry("gregor_priest", 2, Vector2i(2, 0)),
				_entry("lcb_gregor", 1, Vector2i(1, 2)),
				_entry("zwei_gregor", 1, Vector2i(3, 2)),
			], [
				_entry("monster_g_chief_gregor", 1, Vector2i(5, 1)),
				_entry("monster_night_awl_capitano_gregor", 1, Vector2i(6, 2)),
				_entry("monster_ryogopa_assistant_gregor", 1, Vector2i(4, 0)),
				_entry("edgar_heir_gregor", 1, Vector2i(7, 1)),
			], {})
	_board.speed_scale = 1.0
	print("PHASE %d start t=%.2f %s" % [_phase + 1, Time.get_ticks_msec() / 1000.0, String(spec["en"])])


## --ally=<unit_id> / --enemy=<unit_id>: the duel phase uses these units (default: the original pair).
var _ally_id := "liu_gregor"
var _enemy_id := "monster_g_chief_gregor"


func _entry(uid: String, star: int, c: Vector2i) -> Dictionary:
	return {"unit_id": uid, "star": star, "gifts": [], "cell": c}


func _clear_board() -> void:
	for k in _sp_labels.keys():
		var l: Label = _sp_labels[k]
		if is_instance_valid(l):
			l.queue_free()
	_sp_labels.clear()
	if _board != null and is_instance_valid(_board):
		_board.running = false
		_board.queue_free()
	_board = null


## 중합 단계: 전투가 시작되어 쌍이 생기면 시전자 마나를 100, 수비자 마나를 80%로 둔다(합 창).
func _tick_phase() -> void:
	if _board == null or not is_instance_valid(_board):
		return
	if String(PHASES[_phase]["kind"]) != "heavy" or _staged:
		return
	if _board.engage == null or _board.engage.pairs.is_empty():
		return
	var a: Unit = null
	var b: Unit = null
	for u in _board.units:
		if u.team == 0:
			a = u
		else:
			b = u
	if a == null or b == null:
		return
	a.mana = a.max_mana
	b.mana = 0.8 * b.max_mana
	_staged = true
	print("HEAVY staged t=%.2f caster=%s target=%s" % [_pt, a.data.unit_id, b.data.unit_id])


func _update_labels() -> void:
	if _board == null or not is_instance_valid(_board):
		return
	for u in _board.units:
		if not is_instance_valid(u):
			continue
		var k: int = u.get_instance_id()
		if not _sp_labels.has(k):
			var l := Label.new()
			l.add_theme_font_size_override("font_size", 13)
			l.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.95))
			l.add_theme_constant_override("outline_size", 4)
			l.z_index = 80
			l.size = Vector2(90.0, 20.0)
			add_child(l)
			_sp_labels[k] = l
		var lab: Label = _sp_labels[k]
		lab.visible = bool(u.alive)
		lab.text = "SP %+d" % int(u.sp)
		lab.add_theme_color_override("font_color", SP_BLUE if int(u.sp) >= 0 else CRIMSON)
		var head_y: float = u._skin_head_y() if u.has_method("_skin_head_y") else -110.0
		lab.position = _board.position + u.position + Vector2(-44.0, 78.0)


func _finish() -> void:
	_done = true
	print("CLASH_VIDEO done t=%.2f" % _pt)
	get_tree().quit(0)
