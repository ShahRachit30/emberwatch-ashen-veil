extends Node

## Plays dry retro SFX, subtle procedural ambient drone, and haptic feedback.

var _players: Dictionary = {}
var _drone_player: AudioStreamPlayer = null
var _drone_playback: AudioStreamGeneratorPlayback = null
var _drone_phase: float = 0.0
var _drone_freq: float = 55.0


func _ready() -> void:
	var sfx_names := ["step", "hit", "crit", "hurt", "pickup", "levelup", "death"]
	for nm in sfx_names:
		var path := "res://assets/audio/%s.wav" % nm
		if ResourceLoader.exists(path):
			var stream: AudioStream = ResourceLoader.load(path)
			if stream != null:
				var p := AudioStreamPlayer.new()
				p.stream = stream
				p.volume_db = -6.0
				add_child(p)
				_players[nm] = p

	# Subtle dark ambient drone using AudioStreamGenerator (only active when enabled)
	_drone_player = AudioStreamPlayer.new()
	var gen := AudioStreamGenerator.new()
	gen.mix_rate = 22050.0
	gen.buffer_length = 0.2
	_drone_player.stream = gen
	_drone_player.volume_db = -26.0
	add_child(_drone_player)
	if SettingsService.drone_enabled and DisplayServer.get_name() != "headless":
		_drone_player.play()
		_drone_playback = _drone_player.get_stream_playback()
	SettingsService.settings_changed.connect(_on_settings_changed)


func _on_settings_changed() -> void:
	if DisplayServer.get_name() == "headless":
		return
	if SettingsService.drone_enabled:
		if not _drone_player.playing:
			_drone_player.play()
			_drone_playback = _drone_player.get_stream_playback()
	else:
		_drone_player.stop()
		_drone_playback = null


func set_drone_frequency(freq: float) -> void:
	_drone_freq = clampf(freq, 30.0, 120.0)


func _process(_delta: float) -> void:
	if _drone_playback == null or not SettingsService.drone_enabled:
		return
	var frames_avail := _drone_playback.get_frames_available()
	var sr := 22050.0
	for _i in range(mini(frames_avail, 512)):
		_drone_phase += _drone_freq / sr
		if _drone_phase >= 1.0:
			_drone_phase -= 1.0
		var s := sin(_drone_phase * TAU) * 0.35 + sin(_drone_phase * 2.0 * TAU) * 0.12
		_drone_playback.push_frame(Vector2(s, s))


func play_sfx(sfx_name: String) -> void:
	if not SettingsService.sfx_enabled:
		return
	if _players.has(sfx_name):
		var p: AudioStreamPlayer = _players[sfx_name]
		p.pitch_scale = randf_range(0.95, 1.05)
		p.play()


func vibrate(ms: int = 25) -> void:
	if SettingsService.haptics_enabled and OS.has_feature("mobile"):
		Input.vibrate_handheld(ms)
