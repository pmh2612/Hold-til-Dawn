class_name LoadingOverlay
extends CanvasLayer

signal cancelled

var active := false
var revision := 0
var animation_frames := 0
var elapsed := 0.0
var heading := "LOADING"
var detail := ""
var progress := -1.0
var surface := Control.new()
var cancel_button := Button.new()
var retained: Array[Resource] = []

func _ready() -> void:
	layer = 100
	surface.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	surface.mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(surface)
	surface.draw.connect(_draw_surface)
	cancel_button.text = "CANCEL"
	cancel_button.custom_minimum_size = Vector2(130, 36)
	cancel_button.pressed.connect(func(): cancelled.emit())
	surface.add_child(cancel_button)
	finish()

func begin(title: String, cancellable := false) -> void:
	revision += 1
	active = true
	heading = title
	detail = ""
	progress = -1.0
	elapsed = 0.0
	animation_frames = 0
	surface.show()
	cancel_button.visible = cancellable
	set_process(true)
	surface.queue_redraw()

func present(title: String) -> void:
	begin(title)
	# Display the first loading frame before starting any preparation.
	await get_tree().process_frame
	await RenderingServer.frame_post_draw

func finish() -> void:
	active = false
	surface.hide()
	set_process(false)
	retained.clear()

func _input(event: InputEvent) -> void:
	if not active: return
	if event is InputEventKey and event.pressed and event.keycode == KEY_ESCAPE and cancel_button.visible:
		cancelled.emit()
	# Modal loading must not trigger chat, attacks or lobby shortcuts underneath it.
	if event is InputEventKey or (event is InputEventMouseButton and (not cancel_button.visible or not cancel_button.get_global_rect().has_point(event.position))):
		get_viewport().set_input_as_handled()

func _process(dt: float) -> void:
	elapsed += dt
	animation_frames += 1
	cancel_button.position = surface.size * Vector2(0.5, 0.5) + Vector2(-65, 105)
	surface.queue_redraw()

func _draw_surface() -> void:
	var centre := surface.size * 0.5
	var gold := Color("D9A94A")
	surface.draw_rect(Rect2(Vector2.ZERO, surface.size), Color("0B1420"))
	var step := int(elapsed * 10.0) % 12
	for i in 12:
		var point := centre + Vector2.from_angle(i * TAU / 12.0 - PI * 0.5) * 30.0 - Vector2(0, 40)
		var alpha := 0.15 + 0.85 * (1.0 - float((step - i + 12) % 12) / 12.0)
		surface.draw_rect(Rect2(point.round() - Vector2(3, 3), Vector2(6, 6)), Color(gold, alpha))
	var font := ThemeDB.fallback_font
	var width := font.get_string_size(heading, HORIZONTAL_ALIGNMENT_LEFT, -1, 25).x
	surface.draw_string(font, centre + Vector2(-width * 0.5, 30), heading, HORIZONTAL_ALIGNMENT_LEFT, -1, 25, gold)
	if not detail.is_empty():
		width = font.get_string_size(detail, HORIZONTAL_ALIGNMENT_LEFT, -1, 13).x
		surface.draw_string(font, centre + Vector2(-width * 0.5, 58), detail, HORIZONTAL_ALIGNMENT_LEFT, -1, 13, Color("CBD4DA"))
	var bar := Rect2(centre + Vector2(-140, 76), Vector2(280, 4))
	surface.draw_rect(bar, Color("253746"))
	if progress >= 0:
		surface.draw_rect(Rect2(bar.position, Vector2(bar.size.x * clampf(progress, 0, 1), 4)), gold)
	else:
		var position := 0.5 + 0.5 * sin(elapsed * 2.5)
		surface.draw_rect(Rect2(bar.position + Vector2(position * 220, 0), Vector2(60, 4)), gold)

func preload_assets(paths: PackedStringArray) -> bool:
	# Keep a small number of loads in flight; only retrieve completed resources.
	var pending: Array[String] = []
	var next := 0
	var completed := 0
	while completed < paths.size():
		while pending.size() < 6 and next < paths.size():
			var path := paths[next]
			next += 1
			if ResourceLoader.load_threaded_request(path) != OK: return false
			pending.append(path)
		for path in pending.duplicate():
			var status := ResourceLoader.load_threaded_get_status(path)
			if status == ResourceLoader.THREAD_LOAD_LOADED:
				retained.append(ResourceLoader.load_threaded_get(path))
				pending.erase(path)
				completed += 1
			elif status == ResourceLoader.THREAD_LOAD_FAILED or status == ResourceLoader.THREAD_LOAD_INVALID_RESOURCE:
				return false
		progress = float(completed) / maxi(1, paths.size())
		await get_tree().process_frame
	return true
