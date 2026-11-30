class_name LimbusWidgets
extends RefCounted
## 림버스 스타일 공용 위젯 생성 헬퍼 (모두 static).

## 얇은 진행 막대. color=채움색, 배경은 PANEL_LIGHT.
static func make_bar(color: Color, size: Vector2) -> ProgressBar:
	var pb := ProgressBar.new()
	pb.custom_minimum_size = size
	pb.show_percentage = false
	pb.min_value = 0.0
	pb.max_value = 100.0
	pb.value = 100.0
	var fill := StyleBoxFlat.new()
	fill.bg_color = color
	fill.set_corner_radius_all(0)
	var back := StyleBoxFlat.new()
	back.bg_color = LimbusTheme.PANEL_LIGHT
	back.set_corner_radius_all(0)
	pb.add_theme_stylebox_override("fill", fill)
	pb.add_theme_stylebox_override("background", back)
	return pb


## 타이틀: 대문자 영문 소제목(금색) + 한글 본제목(본문색).
static func make_title(en: String, ko: String) -> VBoxContainer:
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 0)
	var sub := LimbusTheme.make_label(en.to_upper(), 12, LimbusTheme.GOLD)
	var main := LimbusTheme.make_label(ko, 26, LimbusTheme.BONE)
	box.add_child(sub)
	box.add_child(main)
	return box


## 아이콘 + 수치 칩. 테두리는 color, 배경은 PANEL_LIGHT.
static func make_stat_chip(icon_text: String, value: String, color: Color) -> Control:
	var panel := PanelContainer.new()
	panel.add_theme_stylebox_override("panel", LimbusTheme.panel_style(color, LimbusTheme.PANEL_LIGHT))
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 6)
	panel.add_child(row)
	row.add_child(LimbusTheme.make_label(icon_text, 16, color))
	row.add_child(LimbusTheme.make_label(value, 16, LimbusTheme.BONE))
	return panel
