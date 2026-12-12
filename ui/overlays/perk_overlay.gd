class_name PerkOverlay
extends PanelContainer

## Pure ASCII level-up perk selection overlay (pick 1 of 3).

signal perk_chosen(perk_id: String)


func setup(level: int, choices: Array) -> void:
	set_anchors_preset(Control.PRESET_FULL_RECT)
	var margin := MarginContainer.new()
	margin.set_anchors_preset(Control.PRESET_FULL_RECT)
	margin.add_theme_constant_override("margin_left", 20)
	margin.add_theme_constant_override("margin_right", 20)
	margin.add_theme_constant_override("margin_top", 72)
	margin.add_theme_constant_override("margin_bottom", 72)
	add_child(margin)

	var vbox := VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 12)
	margin.add_child(vbox)

	var hdr := Label.new()
	hdr.text = "=== LEVEL %d — CHOOSE A PERK ===" % level
	hdr.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	hdr.add_theme_font_size_override("font_size", 18)
	vbox.add_child(hdr)

	var sub := Label.new()
	sub.text = "+5 MAX HP AND +6 HP RESTORED."
	sub.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	vbox.add_child(sub)

	for i in range(choices.size()):
		var pk: Dictionary = choices[i]
		var btn := Button.new()
		btn.custom_minimum_size = Vector2(0, 76)
		btn.text = "[%d] %s\n    %s" % [i + 1, str(pk.get("name", "Perk")).to_upper(), str(pk.get("description", ""))]
		var pid := str(pk.get("id", ""))
		btn.pressed.connect(func() -> void:
			perk_chosen.emit(pid)
			queue_free()
		)
		vbox.add_child(btn)
