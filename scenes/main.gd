extends Control

## Root scene controller switching between Title/Server Lobby, 2D MMORPG World, and Settings.

var _current_screen: Node = null


func _ready() -> void:
	set_anchors_preset(Control.PRESET_FULL_RECT)
	SettingsService.settings_changed.connect(_apply_theme)
	_apply_theme()
	_show_welcome()


func _apply_theme() -> void:
	theme = DungeonTheme.build(SettingsService.get_accent_color())


func _clear_screen() -> void:
	if _current_screen != null:
		_current_screen.queue_free()
		_current_screen = null


func _show_welcome() -> void:
	_clear_screen()
	var ws: WelcomeScreen = load("res://scenes/welcome/welcome_screen.tscn").instantiate()
	ws.continue_requested.connect(_show_title)
	add_child(ws)
	_current_screen = ws


func _show_title() -> void:
	_clear_screen()
	var ts: TitleScreen = load("res://scenes/title/title_screen.tscn").instantiate()
	ts.enter_mmo_world_requested.connect(_show_mmo_world)
	ts.open_settings_requested.connect(_open_settings)
	add_child(ts)
	_current_screen = ts


func _show_mmo_world() -> void:
	_clear_screen()
	var world_sc: MMOWorldScene = load("res://scenes/mmo/mmo_world_scene.tscn").instantiate()
	world_sc.open_settings_requested.connect(_open_settings)
	world_sc.exit_to_title_requested.connect(_show_title)
	add_child(world_sc)
	_current_screen = world_sc


func _open_settings() -> void:
	var so: SettingsOverlay = load("res://scenes/settings/settings_overlay.tscn").instantiate()
	add_child(so)
