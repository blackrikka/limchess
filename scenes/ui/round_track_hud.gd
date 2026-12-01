class_name RoundTrackHud
extends Control
## 25라운드 타임라인 HUD (FORMAT_REDESIGN §1.2). 1-1 ~ 3-8 칸을 층 사이 간격을 두고 그린다.
## 입력 entries: RoundInfo 객체 또는 {"label","type","resolved_type"} Dictionary 배열.
## type 값은 RoundTypes.RoundType 과 같은 순서(OPENING=0 ... BOSS=8)를 쓴다(아래 TYPE_* 상수 참고).
## 현재 칸 = 금색 테두리 + 채움 강조, 지나간 칸 = 흐리게.

const TYPE_OPENING := 0
const TYPE_CREEP := 1
const TYPE_ELITE := 2
const TYPE_VS := 3
const TYPE_CAROUSEL := 4
const TYPE_FLEX := 5
const TYPE_EVENT := 6
const TYPE_REST := 7
const TYPE_BOSS := 8

const ENTRY_W: float = 38.0
const ENTRY_H: float = 42.0
const GAP: float = 4.0
const STAGE_GAP: float = 14.0
const TRACK_ORIGIN_Y: float = 0.0

var _entries: Array[Dictionary] = []
var _current: int = -1
var _done_upto: int = -1


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	custom_minimum_size = Vector2(total_width(), ENTRY_H)


## 칸 목록을 설정한다. 라벨·타입만 복사하므로 원본 객체 수명과 무관하다.
func set_schedule(entries: Array) -> void:
	_entries.clear()
	for e in entries:
		var label: String = String(_field(e, "label", ""))
		var t: int = int(_field(e, "type", TYPE_CREEP))
		var rt: int = int(_field(e, "resolved_type", -1))
		_entries.append({"label": label, "type": rt if rt >= 0 else t, "raw_type": t})
	_current = -1
	_done_upto = -1
	custom_minimum_size = Vector2(total_width(), ENTRY_H)
	queue_redraw()


## 현재 라운드 인덱스(0..24). 지나간 칸은 index 미만으로 간주한다.
func set_current(index: int) -> void:
	_current = clampi(index, -1, _entries.size() - 1)
	_done_upto = _current - 1
	queue_redraw()


func current_index() -> int:
	return _current


func entry_count() -> int:
	return _entries.size()


func entry_label(i: int) -> String:
	if i < 0 or i >= _entries.size():
		return ""
	return String(_entries[i]["label"])


func entry_type(i: int) -> int:
	if i < 0 or i >= _entries.size():
		return -1
	return int(_entries[i]["type"])


## 현재 칸 라벨 (예: "2-4"). 없으면 "".
func current_label() -> String:
	return entry_label(_current)


## 칸의 화면(로컬) 사각형. 층 간격 포함.
func entry_rect(i: int) -> Rect2:
	var x: float = 0.0
	for k in range(_entries.size()):
		if k > 0 and _stage_of(k) != _stage_of(k - 1):
			x += STAGE_GAP
		if k == i:
			return Rect2(Vector2(x, TRACK_ORIGIN_Y), Vector2(ENTRY_W, ENTRY_H))
		x += ENTRY_W + GAP
	return Rect2()


func total_width() -> float:
	if _entries.is_empty():
		return 0.0
	var r: Rect2 = entry_rect(_entries.size() - 1)
	return r.position.x + r.size.x


## 타입별 짧은 태그(영문, 칸 하단 표시).
static func tag_for_type(t: int) -> String:
	match t:
		TYPE_OPENING: return "PICK"
		TYPE_CREEP: return "CREEP"
		TYPE_ELITE: return "ELITE"
		TYPE_VS: return "VS"
		TYPE_CAROUSEL: return "DRAFT"
		TYPE_FLEX: return "FLEX"
		TYPE_EVENT: return "EVENT"
		TYPE_REST: return "REST"
		TYPE_BOSS: return "BOSS"
	return "?"


static func color_for_type(t: int) -> Color:
	match t:
		TYPE_VS: return LimbusTheme.CRIMSON
		TYPE_BOSS: return LimbusTheme.GOLD
		TYPE_CREEP: return Color("#8c8a7e")
		TYPE_ELITE: return Color("#c0692a")
		TYPE_OPENING, TYPE_CAROUSEL: return LimbusTheme.GOLD
		TYPE_FLEX: return LimbusTheme.SP_BLUE
		TYPE_EVENT: return LimbusTheme.MANA
		TYPE_REST: return LimbusTheme.HP_GREEN
	return LimbusTheme.DIM


func _stage_of(i: int) -> String:
	var label: String = String(_entries[i]["label"])
	return label.split("-")[0] if label.contains("-") else "0"


func _draw() -> void:
	var font: Font = get_theme_default_font()
	for i in range(_entries.size()):
		var r: Rect2 = entry_rect(i)
		var t: int = int(_entries[i]["type"])
		var col: Color = color_for_type(t)
		var fill: Color = Color("#141414")
		var border: Color = col
		var alpha: float = 1.0
		var is_cur: bool = i == _current
		if is_cur:
			fill = Color("#2b2409")
			border = LimbusTheme.GOLD
		elif i <= _done_upto:
			alpha = 0.38
		var lab_col := Color(LimbusTheme.BONE.r, LimbusTheme.BONE.g, LimbusTheme.BONE.b, alpha)
		LimbusTheme.draw_slanted_rect(self, r, Color(fill.r, fill.g, fill.b, alpha), Color(border.r, border.g, border.b, alpha), 6.0)
		if is_cur:
			# 현재 칸 외곽 강조선(한 겹 더)
			LimbusTheme.draw_slanted_rect(self, r.grow(2.0), Color(0, 0, 0, 0), LimbusTheme.GOLD, 7.0)
		draw_string(font, Vector2(r.position.x, r.position.y + 17.0), String(_entries[i]["label"]),
			HORIZONTAL_ALIGNMENT_CENTER, r.size.x, 11, lab_col)
		draw_string(font, Vector2(r.position.x, r.position.y + 34.0), tag_for_type(t),
			HORIZONTAL_ALIGNMENT_CENTER, r.size.x, 8, Color(col.r, col.g, col.b, alpha))


static func _field(src: Variant, key: String, default_v: Variant) -> Variant:
	if src is Dictionary:
		var d: Dictionary = src
		return d.get(key, default_v)
	if src is Object:
		var v: Variant = (src as Object).get(key)
		return default_v if v == null else v
	return default_v
