class_name LimbusTheme
extends RefCounted
## 림버스 컴퍼니 룩앤필 상수 + 스타일 빌더. 모든 비주얼은 코드로 그린다(에셋 없음).
## 한글 폰트: FONT_PATH 파일이 있으면 로드, 없으면 시스템 폰트(SystemFont)를 쓴다. README 참고.

const FONT_PATH := "res://assets/fonts/NotoSansKR-Regular.ttf"
const SYSTEM_FONT_NAMES := ["Noto Sans CJK KR", "Malgun Gothic", "Apple SD Gothic Neo", "sans-serif"]

# 기본 팔레트 (#hex 대응 값)
const BG := Color(0.043, 0.043, 0.043)          # #0b0b0b
const PANEL := Color(0.086, 0.086, 0.086)       # #161616
const PANEL_LIGHT := Color(0.133, 0.133, 0.133) # #222222
const GOLD := Color(0.949, 0.761, 0.0)          # #f2c200
const CRIMSON := Color(0.757, 0.071, 0.122)     # #c1121f
const BONE := Color(0.910, 0.886, 0.816)        # #e8e2d0
const DIM := Color(0.478, 0.459, 0.416)         # #7a756a
const ENCEPHALIN := Color(0.949, 0.761, 0.0)    # #f2c200
const SP_BLUE := Color(0.247, 0.655, 0.839)     # #3fa7d6
const HP_GREEN := Color(0.357, 0.749, 0.416)    # #5bbf6a
const MANA := Color(0.482, 0.380, 1.0)          # #7b61ff

# 죄인 색 (유닛 표시용)
const SINNER_MEURSAULT := Color(0.851, 0.851, 0.851) # #d9d9d9
const SINNER_DONQUIXOTE := Color(0.757, 0.071, 0.122) # #c1121f
const SINNER_HEATHCLIFF := Color(0.169, 0.424, 0.690) # #2b6cb0


static func build_theme() -> Theme:
	var t := Theme.new()
	t.default_font = _load_font()
	t.default_font_size = 16

	t.set_color("font_color", "Label", BONE)

	t.set_color("font_color", "Button", BONE)
	t.set_color("font_hover_color", "Button", BG)
	t.set_color("font_pressed_color", "Button", BG)
	t.set_color("font_focus_color", "Button", BONE)
	t.set_color("font_disabled_color", "Button", DIM)
	t.set_stylebox("normal", "Button", _button_box(PANEL, GOLD))
	t.set_stylebox("hover", "Button", _button_box(GOLD, GOLD))
	t.set_stylebox("pressed", "Button", _button_box(GOLD, GOLD))
	t.set_stylebox("focus", "Button", _button_box(PANEL, GOLD))
	t.set_stylebox("disabled", "Button", _button_box(PANEL, DIM))

	t.set_stylebox("panel", "PanelContainer", panel_style())
	t.set_stylebox("panel", "Panel", panel_style())

	# 툴팁(유닛 정보 / 기프트 목록)도 림버스 스타일로.
	t.set_stylebox("panel", "TooltipPanel", panel_style(GOLD, BG))
	t.set_color("font_color", "TooltipLabel", BONE)
	t.set_font_size("font_size", "TooltipLabel", 14)
	return t


static func panel_style(border: Color = GOLD, fill: Color = PANEL) -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	sb.bg_color = fill
	sb.border_color = border
	sb.set_border_width_all(1)
	sb.set_corner_radius_all(0)
	sb.set_content_margin_all(8)
	return sb


static func make_button(text: String, accent: Color = GOLD) -> Button:
	var b := Button.new()
	b.text = text
	b.custom_minimum_size = Vector2(0, 36)
	b.add_theme_stylebox_override("normal", _button_box(BG, accent))
	b.add_theme_stylebox_override("hover", _button_box(accent, accent))
	b.add_theme_stylebox_override("pressed", _button_box(accent, accent))
	b.add_theme_stylebox_override("focus", _button_box(BG, accent))
	b.add_theme_stylebox_override("disabled", _button_box(BG, DIM))
	b.add_theme_color_override("font_color", accent)
	b.add_theme_color_override("font_hover_color", BG)
	b.add_theme_color_override("font_pressed_color", BG)
	b.add_theme_color_override("font_disabled_color", DIM)
	return b


static func make_label(text: String, size: int = 16, color: Color = BONE) -> Label:
	var l := Label.new()
	l.text = text
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_color_override("font_color", color)
	return l


## 사선 모서리 사각형(좌상·우하 모서리 절단)을 ci에 그린다. ci는 _draw() 안에서 호출.
static func draw_slanted_rect(ci: CanvasItem, rect: Rect2, fill: Color, border: Color, cut: float = 8.0) -> void:
	var x := rect.position.x
	var y := rect.position.y
	var w := rect.size.x
	var h := rect.size.y
	var pts := PackedVector2Array([
		Vector2(x + cut, y),
		Vector2(x + w, y),
		Vector2(x + w, y + h - cut),
		Vector2(x + w - cut, y + h),
		Vector2(x, y + h),
		Vector2(x, y + cut),
	])
	ci.draw_colored_polygon(pts, fill)
	var outline := PackedVector2Array(pts)
	outline.append(pts[0])
	ci.draw_polyline(outline, border, 1.0, true)


static func _button_box(fill: Color, border: Color) -> StyleBoxFlat:
	var sb := panel_style(border, fill)
	sb.set_content_margin_all(6)
	return sb


static func _load_font() -> Font:
	if ResourceLoader.exists(FONT_PATH):
		var f := load(FONT_PATH) as Font
		if f != null:
			return f
	var sf := SystemFont.new()
	sf.font_names = PackedStringArray(SYSTEM_FONT_NAMES)
	return sf
