class_name DungeonTheme
extends RefCounted

## Builds a dark-fantasy 2D RPG / MMORPG UI theme with crisp borders and high readability.


static func get_title_font() -> Font:
	var path := "res://assets/fonts/title_display.fnt"
	if ResourceLoader.exists(path):
		var f: Font = ResourceLoader.load(path)
		if f != null:
			return f
	var sf := SystemFont.new()
	sf.font_names = PackedStringArray(["Palatino Linotype", "Georgia", "Times New Roman", "serif"])
	return sf


static func get_mono_font() -> Font:
	var sf := SystemFont.new()
	sf.font_names = PackedStringArray(["Consolas", "Courier New", "DejaVu Sans Mono", "monospace"])
	return sf


static func ascii_bar(val: int, max_val: int, width: int = 12) -> String:
	var m: int = maxi(1, max_val)
	var ratio: float = clampf(float(val) / float(m), 0.0, 1.0)
	var filled: int = int(round(ratio * float(width)))
	var s := "["
	for i in range(width):
		s += "#" if i < filled else "-"
	s += "]"
	return s


static func build(
	accent: Color = Color(0.90, 0.25, 0.25, 1.0),
	text_scale: float = 1.0,
	high_contrast: bool = false
) -> Theme:
	var theme := Theme.new()
	var sc: float = clampf(text_scale, 1.0, 2.0)
	var bg_dark := Color(0.02, 0.02, 0.03, 0.98) if high_contrast else Color(0.08, 0.08, 0.11, 0.94)
	var bg_panel := Color(0.03, 0.03, 0.04, 0.98) if high_contrast else Color(0.11, 0.11, 0.15, 0.94)
	var border_bronze := Color(1.0, 0.95, 0.80, 1.0) if high_contrast else Color(0.68, 0.58, 0.42, 1.0)
	var text_light := Color(1.0, 1.0, 1.0, 1.0) if high_contrast else Color(0.94, 0.92, 0.86, 1.0)
	var text_dim := Color(0.75, 0.75, 0.75, 1.0) if high_contrast else Color(0.58, 0.57, 0.54, 1.0)
	var bw: int = 3 if high_contrast else 2

	theme.set_color("font_color", "Label", text_light)
	theme.set_font_size("font_size", "Label", int(round(14.0 * sc)))

	var panel_sb := StyleBoxFlat.new()
	panel_sb.bg_color = bg_panel
	panel_sb.border_color = border_bronze
	panel_sb.set_border_width_all(bw)
	panel_sb.set_corner_radius_all(3)
	panel_sb.set_content_margin_all(8)
	theme.set_stylebox("panel", "PanelContainer", panel_sb)
	theme.set_stylebox("panel", "Panel", panel_sb)

	var btn_normal := StyleBoxFlat.new()
	btn_normal.bg_color = bg_dark
	btn_normal.border_color = border_bronze
	btn_normal.set_border_width_all(bw)
	btn_normal.set_corner_radius_all(3)
	btn_normal.set_content_margin_all(6)

	var btn_hover := StyleBoxFlat.new()
	btn_hover.bg_color = Color(0.18, 0.17, 0.23, 1.0)
	btn_hover.border_color = accent
	btn_hover.set_border_width_all(2)
	btn_hover.set_corner_radius_all(3)
	btn_hover.set_content_margin_all(6)

	var btn_pressed := StyleBoxFlat.new()
	btn_pressed.bg_color = accent.darkened(0.25)
	btn_pressed.border_color = Color(0.98, 0.92, 0.72, 1.0)
	btn_pressed.set_border_width_all(2)
	btn_pressed.set_corner_radius_all(3)
	btn_pressed.set_content_margin_all(6)

	var btn_disabled := StyleBoxFlat.new()
	btn_disabled.bg_color = Color(0.06, 0.06, 0.08, 0.75)
	btn_disabled.border_color = Color(0.30, 0.29, 0.28, 0.8)
	btn_disabled.set_border_width_all(1)
	btn_disabled.set_corner_radius_all(3)
	btn_disabled.set_content_margin_all(6)

	theme.set_stylebox("normal", "Button", btn_normal)
	theme.set_stylebox("hover", "Button", btn_hover)
	theme.set_stylebox("pressed", "Button", btn_pressed)
	theme.set_stylebox("focus", "Button", btn_hover)
	theme.set_stylebox("disabled", "Button", btn_disabled)
	theme.set_color("font_color", "Button", text_light)
	theme.set_color("font_hover_color", "Button", Color.WHITE)
	theme.set_color("font_disabled_color", "Button", text_dim)
	theme.set_font_size("font_size", "Button", int(round(14.0 * sc)))
	theme.set_font_size("font_size", "LineEdit", int(round(14.0 * sc)))
	theme.set_font_size("font_size", "CheckButton", int(round(13.0 * sc)))
	theme.set_font_size("font_size", "OptionButton", int(round(13.0 * sc)))

	var le_sb := StyleBoxFlat.new()
	le_sb.bg_color = Color(0.05, 0.05, 0.07, 0.98)
	le_sb.border_color = border_bronze
	le_sb.set_border_width_all(2)
	le_sb.set_corner_radius_all(3)
	le_sb.set_content_margin_all(6)
	theme.set_stylebox("normal", "LineEdit", le_sb)
	theme.set_stylebox("focus", "LineEdit", btn_hover)
	theme.set_color("font_color", "LineEdit", text_light)

	var pb_bg := StyleBoxFlat.new()
	pb_bg.bg_color = Color(0.04, 0.04, 0.06, 1.0)
	pb_bg.border_color = border_bronze
	pb_bg.set_border_width_all(1)
	var pb_fill := StyleBoxFlat.new()
	pb_fill.bg_color = accent
	theme.set_stylebox("background", "ProgressBar", pb_bg)
	theme.set_stylebox("fill", "ProgressBar", pb_fill)

	return theme
