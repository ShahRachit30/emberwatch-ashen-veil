extends Node

## Plays dry retro SFX, per-zone procedural ambient audio loops, haptic feedback, and SFX/Music volume mixing.

var _players: Dictionary = {}
var _drone_player: AudioStreamPlayer = null
var _drone_playback: AudioStreamGeneratorPlayback = null
var _drone_phase: float = 0.0
var _drone_freq: float = 55.0
var _drone_harmonic: float = 2.0
var _current_zone_id: String = "emberwatch_hub"


func _ready() -> void:
	var sfx_names := ["step", "hit", "crit", "hurt", "pickup", "levelup", "death"]
	for nm in sfx_names:
		var path := "res://assets/audio/%s.wav" % nm
		if ResourceLoader.exists(path):
			var stream: AudioStream = ResourceLoader.load(path)
			if stream != null:
				var p := AudioStreamPlayer.new()
				p.stream = stream
				add_child(p)
				_players[nm] = p

	_drone_player = AudioStreamPlayer.new()
	var gen := AudioStreamGenerator.new()
	gen.mix_rate = 22050.0
	gen.buffer_length = 0.2
	_drone_player.stream = gen
	add_child(_drone_player)
	_apply_mixer_volumes()
	if SettingsService.drone_enabled and SettingsService.music_volume > 0.01 and DisplayServer.get_name() != "headless":
		_drone_player.play()
		_drone_playback = _drone_player.get_stream_playback()
	SettingsService.settings_changed.connect(_on_settings_changed)


func _apply_mixer_volumes() -> void:
	var sfx_db: float = linear_to_db(maxf(0.001, SettingsService.sfx_volume)) - 4.0
	for p_v in _players.values():
		(p_v as AudioStreamPlayer).volume_db = sfx_db
	if _drone_player != null:
		var mus_db: float = linear_to_db(maxf(0.001, SettingsService.music_volume)) - 22.0
		_drone_player.volume_db = mus_db


func _on_settings_changed() -> void:
	_apply_mixer_volumes()
	if DisplayServer.get_name() == "headless":
		return
	if SettingsService.drone_enabled and SettingsService.music_volume > 0.01:
		if not _drone_player.playing:
			_drone_player.play()
			_drone_playback = _drone_player.get_stream_playback()
	else:
		_drone_player.stop()
		_drone_playback = null


func set_drone_frequency(freq: float) -> void:
	_drone_freq = clampf(freq, 30.0, 120.0)


func set_zone_ambient(zone_id: String) -> void:
	if _current_zone_id == zone_id:
		return
	_current_zone_id = zone_id
	if zone_id == "emberwatch_hub":
		_drone_freq = 55.0
		_drone_harmonic = 1.5
	elif zone_id == "ashen_outskirts":
		_drone_freq = 49.0
		_drone_harmonic = 2.0
	elif zone_id == "fungal_catacombs":
		_drone_freq = 44.0
		_drone_harmonic = 1.33
	elif zone_id == "abyssal_sanctum":
		_drone_freq = 65.4
		_drone_harmonic = 1.414
	else:
		_drone_freq = 58.3
		_drone_harmonic = 1.618


func _process(_delta: float) -> void:
	if _drone_playback == null or not SettingsService.drone_enabled or SettingsService.music_volume <= 0.01:
		return
	var frames_avail := _drone_playback.get_frames_available()
	var sr := 22050.0
	for _i in range(mini(frames_avail, 512)):
		_drone_phase += _drone_freq / sr
		if _drone_phase >= 1.0:
			_drone_phase -= 1.0
		var s := sin(_drone_phase * TAU) * 0.34 + sin(_drone_phase * _drone_harmonic * TAU) * 0.14
		_drone_playback.push_frame(Vector2(s, s))


func play_sfx(sfx_name: String) -> void:
	if not SettingsService.sfx_enabled or SettingsService.sfx_volume <= 0.01:
		return
	if _players.has(sfx_name):
		var p: AudioStreamPlayer = _players[sfx_name]
		p.pitch_scale = randf_range(0.95, 1.05)
		p.play()


func vibrate(ms: int = 25) -> void:
	if SettingsService.haptics_enabled and OS.has_feature("mobile"):
		Input.vibrate_handheld(ms)
