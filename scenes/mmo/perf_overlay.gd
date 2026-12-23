class_name PerfOverlay
extends PanelContainer

## Off-by-default on-screen device performance & network overlay + 60s user://perf_log.txt logger.

const PERF_LOG_PATH := "user://perf_log.txt"

var _lbl: Label
var _accum_sec: float = 0.0
var _log_accum_sec: float = 0.0
var _frames: int = 0


func _init() -> void:
	name = "PerfOverlay"
	visible = false
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	set_anchors_preset(Control.PRESET_TOP_LEFT)
	offset_left = 12
	offset_top = 148
	offset_right = 292
	offset_bottom = 264


func _ready() -> void:
	_lbl = Label.new()
	_lbl.add_theme_font_override("font", DungeonTheme.get_mono_font())
	_lbl.add_theme_font_size_override("font_size", 11)
	_lbl.add_theme_color_override("font_color", Color(0.55, 0.96, 0.65, 1.0))
	add_child(_lbl)


func step_and_update(delta: float, net: ClientNetState, ren: WorldRenderer, flush_log: bool = true) -> void:
	if not visible or _lbl == null:
		return
	_frames += 1
	_accum_sec += delta
	_log_accum_sec += delta
	if _accum_sec < 0.45:
		return

	var fps: int = Engine.get_frames_per_second()
	var frame_ms: float = 1000.0 / maxf(1.0, float(fps))
	var mem_mb: float = float(OS.get_static_memory_usage()) / (1024.0 * 1024.0)
	var p_cnt: int = ren.parsed_players.size() if ren != null else 0
	var m_cnt: int = ren.parsed_monsters.size() if ren != null else 0
	var pr_cnt: int = ren.parsed_projectiles.size() if ren != null else 0
	var tg_cnt: int = ren.parsed_telegraphs.size() if ren != null else 0
	var bag_cnt: int = ren.parsed_loot_bags.size() if ren != null else 0
	var ping_ms: float = net.est_rtt_ms if net != null else 0.0
	var loss_pct: float = net.est_loss_pct if net != null else 0.0
	var bps: float = net.est_bytes_per_sec if net != null else 0.0

	var summary: String = (
		"FPS: %d (%.1f ms) | Mem: %.1f MB\nPing: %.0f ms | Loss: %.1f%% | RX: %.1f KB/s\nEntities P:%d M:%d Pr:%d Tg:%d B:%d"
		% [fps, frame_ms, mem_mb, ping_ms, loss_pct, bps / 1024.0, p_cnt, m_cnt, pr_cnt, tg_cnt, bag_cnt]
	)
	_lbl.text = summary
	_accum_sec = 0.0
	_frames = 0

	if flush_log and _log_accum_sec >= 60.0:
		_log_accum_sec = 0.0
		_append_perf_log(fps, frame_ms, mem_mb, ping_ms, loss_pct, bps, p_cnt + m_cnt)


func _append_perf_log(fps: int, frame_ms: float, mem_mb: float, ping_ms: float, loss_pct: float, bps: float, ents: int) -> void:
	var ts: String = Time.get_datetime_string_from_system(true)
	var line: String = (
		"%s | fps=%d frame_ms=%.1f mem_mb=%.1f ping_ms=%.0f loss=%.1f%% rx_bps=%.0f entities=%d\n"
		% [ts, fps, frame_ms, mem_mb, ping_ms, loss_pct, bps, ents]
	)
	var mode := FileAccess.READ_WRITE if FileAccess.file_exists(PERF_LOG_PATH) else FileAccess.WRITE
	var f := FileAccess.open(PERF_LOG_PATH, mode)
	if f != null:
		f.seek_end()
		f.store_string(line)
		f.flush()
		f.close()
