class_name Splash
extends CanvasLayer
# Splash shown at every startup while the game loads behind it. It opens on the game logo, which
# is also the engine boot screen (application/boot_splash, art/ui/boot_splash.png), so the hand-over
# from the engine is seamless, then shows the team card and returns to the logo.

signal finished

const FONT := preload("res://fonts/Oswald.ttf")
const HINT := "Press any key to skip"
const BG := Color("0B1420")
const TEXT := Color("E7E4D8")
const GOLD := Color("D9A94A")
const DIM := Color("8499AC")
const TEAM := ["A GAME BY", "Mai Thien Ngon", "Pham Minh Hieu", "Vu Duc Viet Anh"]
const FIRST_LOGO_END := 0.8
const TEAM_END := 3.4
const FADE := 0.8
const DURATION := 6.2
const END_FADE := 0.6
const SKIP_FADE := 0.25

var elapsed := 0.0
var end_at := DURATION
var surface := Control.new()
var _playing := false
var _skipping := false
var _skip_start := 0.0

func _ready() -> void:
	layer = 100
	surface.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	surface.mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(surface)
	surface.draw.connect(_draw_surface)
	surface.hide()
	set_process(false)

func play() -> void:
	_playing = true
	set_process(true)
	surface.show()
	await finished
	queue_free()

## hold() keeps the splash up and ignores skipping until release(); startup loads and builds
## the title screen behind it, then release() fades the splash out over them.
func hold() -> void:
	end_at = INF

func release() -> void:
	end_at = maxf(DURATION, elapsed + END_FADE)

func _input(event: InputEvent) -> void:
	if not _playing: return
	if event is InputEventKey or event is InputEventMouseButton:
		get_viewport().set_input_as_handled()
	if _skipping or end_at == INF: return
	if event is InputEventKey and event.pressed:
		_start_skip()
	elif event is InputEventMouseButton and event.pressed and not _is_wheel(event.button_index):
		_start_skip()

func _process(dt: float) -> void:
	if not _playing: return
	elapsed += dt
	surface.queue_redraw()
	if elapsed >= end_at or (_skipping and elapsed - _skip_start >= SKIP_FADE):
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
	var out := 1.0 - clampf((elapsed - (end_at - END_FADE)) / END_FADE, 0.0, 1.0)
	surface.draw_rect(Rect2(Vector2.ZERO, surface.size), Color(BG, out))
	if _skipping:
		out *= 1.0 - clampf((elapsed - _skip_start) / SKIP_FADE, 0.0, 1.0)
	draw_logo(surface, surface.size, maxf(1.0 - _fade(FIRST_LOGO_END), _fade(TEAM_END)) * out)
	draw_team(surface, surface.size, minf(_fade(FIRST_LOGO_END), 1.0 - _fade(TEAM_END)) * out)
	if elapsed >= 1.0 and end_at <= DURATION:
		_spaced(surface, HINT, Vector2(surface.size.x * 0.5, surface.size.y - 28), 13, 0, Color(DIM, out))

## The team card, the middle of the splash.
static func draw_team(c: CanvasItem, size: Vector2, alpha: float) -> void:
	if alpha <= 0.0: return
	var centre := size * 0.5
	var s := minf(size.x / 1920.0, size.y / 1080.0)
	_spaced(c, TEAM[0], centre + Vector2(0, -40) * s, 15 * s, 5 * s, Color(DIM, alpha))
	for i in range(1, TEAM.size()):
		_spaced(c, TEAM[i], centre + Vector2(0, -6 + (i - 1) * 38) * s, 26 * s, 0, Color(TEXT, alpha))

## The game logo, drawn at the boot screen's scale; tools/make_boot_splash.gd renders it to the image.
static func draw_logo(c: CanvasItem, size: Vector2, alpha: float) -> void:
	if alpha <= 0.0: return
	var centre := size * 0.5
	var s := minf(size.x / 1920.0, size.y / 1080.0)
	_spaced(c, "HOLD 'TIL", centre + Vector2(0, -26) * s, 60 * s, 2 * s, Color(TEXT, alpha))
	_spaced(c, "DAWN", centre + Vector2(0, 56) * s, 76 * s, 6 * s, Color(GOLD, alpha))
	c.draw_rect(Rect2(centre + Vector2(-70, 86) * s, Vector2(140, 2) * s), Color(GOLD, alpha))
	_spaced(c, "SURVIVE FIVE NIGHTS", centre + Vector2(0, 116) * s, 13 * s, 6 * s, Color(DIM, alpha))

## Draws text centred on `centre` (baseline) with `tracking` px between letters.
static func _spaced(c: CanvasItem, text: String, centre: Vector2, size: float, tracking: float, color: Color) -> void:
	var font_size := roundi(size)
	var x := centre.x - (FONT.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size).x + tracking * (text.length() - 1)) * 0.5
	for ch in text:
		c.draw_char(FONT, Vector2(x, centre.y), ch, font_size, color)
		x += FONT.get_char_size(ch.unicode_at(0), font_size).x + tracking
