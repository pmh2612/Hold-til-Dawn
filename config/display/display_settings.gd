class_name DisplaySettings
extends Resource
## Camera and display tuning (client only). Owner: Mai Thien Ngon. Edit config/display/display.tres in the Godot Inspector; restart the game after a change.
static var _current = null
const FPS_LIMITS: Array[int] = [30, 45, 60]
var config_path: String = "user://display.cfg"

## The shared settings file, loaded once (defaults when the file is missing).
static func get_current():
	if _current == null:
		var settings = load("res://config/display/display.tres") as DisplaySettings
		_current = settings if settings != null else DisplaySettings.new()
		_current.load_preferences()
	return _current

func load_preferences() -> void:
	var cfg := ConfigFile.new()
	if cfg.load(config_path) == OK:
		var saved: int = int(cfg.get_value("display", "max_fps", max_fps))
		max_fps = saved if saved in FPS_LIMITS else 60

func apply_fps_limit() -> void:
	if max_fps not in FPS_LIMITS: max_fps = 60
	Engine.max_fps = max_fps

func set_fps_limit(value: int) -> void:
	if value not in FPS_LIMITS:
		return
	max_fps = value
	apply_fps_limit()
	var cfg := ConfigFile.new()
	cfg.load(config_path)
	cfg.set_value("display", "max_fps", max_fps)
	cfg.save(config_path)

@export var camera_dead_zone: Vector2 = Vector2(30, 18)

@export var camera_follow_rate: float = 8

## Render FPS cap. Physics stays at 60 Hz.
@export_enum("30 FPS:30", "45 FPS:45", "60 FPS:60") var max_fps: int = 60
