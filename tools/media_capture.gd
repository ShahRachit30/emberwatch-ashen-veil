class_name MediaCapture
extends Node

## Driven by `--capture-media` to capture live Vulkan screenshots into docs/media/.

var _main: Node
var _stage: int = 0
var _ticks: int = 0


func _init(p_main: Node) -> void:
	_main = p_main


func _ready() -> void:
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path("res://docs/media"))


func _process(_delta: float) -> void:
	_ticks += 1
	if _stage == 0 and _ticks == 18:
		_save("docs/media/welcome_screen.png")
		_main.call("_show_title")
		_stage = 1
		_ticks = 0
	elif _stage == 1 and _ticks == 18:
		_save("docs/media/title_lobby.png")
		NetworkManager.local_player_name = "Alden"
		NetworkManager.local_class_id = "warden"
		NetworkManager.host_world(17999, true, false)
		_main.call("_show_mmo_world")
		_stage = 2
		_ticks = 0
	elif _stage == 2 and _ticks == 25:
		_save("docs/media/emberwatch_citadel.png")
		var wsc: Node = _main.get("_current_screen")
		if wsc != null:
			wsc.call("_open_inventory_modal")
		_stage = 3
		_ticks = 0
	elif _stage == 3 and _ticks == 14:
		_save("docs/media/backpack_tetris.png")
		NetworkManager.disconnect_net()
		_main.call("_show_classic_dungeon", "warden", 4242)
		_stage = 4
		_ticks = 0
	elif _stage == 4 and _ticks == 18:
		_save("docs/media/classic_roguelike.png")
		get_tree().quit(0)


func _save(rel_path: String) -> void:
	var img: Image = get_viewport().get_texture().get_image()
	if img != null:
		img.save_png(ProjectSettings.globalize_path("res://" + rel_path))
		print("[MEDIA] Captured " + rel_path)
