class_name Splash
extends CanvasLayer
# Logo intro shown on the first launch only (a marker in user://). The engine boot screen
# (application/boot_splash, art/ui/boot_splash.png) shows the same logo on every launch.

signal finished

const SEEN_PATH := "user://splash_seen"
const FONT_PATH := "res://fonts/Oswald.ttf"
const HINT := "Press any key to skip"
const BG := Color("0B1420")
const TEXT := Color("E7E4D8")
const GOLD := Color("D9A94A")
const DIM := Color("8499AC")
const TEAM := ["A GAME BY", "Mai Thien Ngon", "Pham Minh Hieu", "Vu Duc Viet Anh"]
const FADE := 0.8
const LOGO_START := 2.6
const DURATION := 5.6
const END_FADE := 0.6
const SKIP_FADE := 0.25

var elapsed := 0.0
var surface := Control.new()
var _playing := false
var _skipping := false
var _skip_start := 0.0

static func seen() -> bool:
	return FileAccess.file_exists(SEEN_PATH)

func _ready() -> void:
	layer = 100
	surface.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	surface.mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(surface)
	surface.draw.connect(_draw_surface)
	surface.hide()
	set_process(false)

func play() -> void:
	if FileAccess.open(SEEN_PATH, FileAccess.WRITE) == null:
		push_warning("Splash marker could not be written; the splash will show again")
	_playing = true
	set_process(true)
	surface.show()
	await finished
	queue_free()

func _input(event: InputEvent) -> void:
	if not _playing: return
	if event is InputEventKey or event is InputEventMouseButton:
		get_viewport().set_input_as_handled()
	if not _skipping and event is InputEventKey and event.pressed:
		_start_skip()
	elif not _skipping and event is InputEventMouseButton and event.pressed and not _is_wheel(event.button_index):
		_start_skip()

func _process(dt: float) -> void:
	if not _playing: return
	elapsed += dt
	surface.queue_redraw()
	if elapsed >= DURATION or (_skipping and elapsed - _skip_start >= SKIP_FADE):
		_playing = false
		set_process(false)
		finished.emit()

func _start_skip() -> void:
	_skipping = true
	_skip_start = elapsed

func _is_wheel(button: int) -> bool:
	return button >= MOUSE_BUTTON_WHEEL_UP and button <= MOUSE_BUTTON_WHEEL_RIGHT

func _fade(from: float) -> float:
	return clampf((elapsed - from) / FADE, 0.0, 1.0)

func _draw_surface() -> void:
	surface.draw_rect(Rect2(Vector2.ZERO, surface.size), BG)
	var out := 1.0 - _fade(DURATION - END_FADE)
	if _skipping:
		out *= 1.0 - clampf((elapsed - _skip_start) / SKIP_FADE, 0.0, 1.0)
	draw_team(surface, surface.size, minf(_fade(0.0), 1.0 - _fade(LOGO_START - FADE)) * out)
	draw_logo(surface, surface.size, _fade(LOGO_START) * out)
	if elapsed >= 1.0:
		_spaced(surface, HINT, Vector2(surface.size.x * 0.5, surface.size.y - 28), 13, 0, Color(DIM, out))

## The team card, the first half of the splash.
static func draw_team(c: CanvasItem, size: Vector2, alpha: float) -> void:
	if alpha <= 0.0: return
	var centre := size * 0.5
	_spaced(c, TEAM[0], centre + Vector2(0, -40), 15, 5, Color(DIM, alpha))
	for i in range(1, TEAM.size()):
		_spaced(c, TEAM[i], centre + Vector2(0, -6 + (i - 1) * 38), 26, 0, Color(TEXT, alpha))

## The game logo; tools/make_boot_splash.gd renders the same drawing to the boot screen image.
static func draw_logo(c: CanvasItem, size: Vector2, alpha: float) -> void:
	if alpha <= 0.0: return
	var centre := size * 0.5
	_spaced(c, "HOLD 'TIL", centre + Vector2(0, -26), 60, 2, Color(TEXT, alpha))
	_spaced(c, "DAWN", centre + Vector2(0, 56), 76, 6, Color(GOLD, alpha))
	c.draw_rect(Rect2(centre + Vector2(-70, 86), Vector2(140, 2)), Color(GOLD, alpha))
	_spaced(c, "SURVIVE FIVE NIGHTS", centre + Vector2(0, 116), 13, 6, Color(DIM, alpha))

## Draws text centred on `centre` (baseline) with `tracking` px between letters.
static func _spaced(c: CanvasItem, text: String, centre: Vector2, size: int, tracking: float, color: Color) -> void:
	var font: Font = load(FONT_PATH)
	var x := centre.x - (font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, size).x + tracking * (text.length() - 1)) * 0.5
	for ch in text:
		c.draw_char(font, Vector2(x, centre.y), ch, size, color)
		x += font.get_char_size(ch.unicode_at(0), size).x + tracking
