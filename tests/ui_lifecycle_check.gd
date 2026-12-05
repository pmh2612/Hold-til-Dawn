extends SceneTree

class InputListener extends Node:
	var buttons: Array[int] = []
	func _unhandled_input(event: InputEvent) -> void:
		if event is InputEventMouseButton:
			buttons.append(event.button_index)

var failed := false
var checks := 0

func check(ok: bool, label: String) -> void:
	checks += 1
	if ok:
		print("ok ", label)
	else:
		failed = true
		push_error("FAIL: " + label)

func _initialize() -> void:
	call_deferred("run")

func run() -> void:
	root.size = Vector2i(960, 540)
	var listener := InputListener.new()
	root.add_child(listener)
	var overlay := LoadingOverlay.new()
	root.add_child(overlay)
	overlay.begin("CONNECTING", true)
	await process_frame
	await process_frame
	var cancelled := [false]
	overlay.cancelled.connect(func(): cancelled[0] = true)
	for button in [MOUSE_BUTTON_WHEEL_UP, MOUSE_BUTTON_WHEEL_DOWN, MOUSE_BUTTON_LEFT]:
		var outside := InputEventMouseButton.new()
		outside.button_index = button
		outside.position = Vector2(10, 10)
		outside.pressed = true
		root.push_input(outside)
	check(listener.buttons.is_empty(), "loading blocks wheel and outside clicks from unhandled input")
	var click := InputEventMouseButton.new()
	click.button_index = MOUSE_BUTTON_LEFT
	click.position = overlay.cancel_button.get_global_rect().get_center()
	click.pressed = true
	root.push_input(click)
	click = click.duplicate()
	click.pressed = false
	root.push_input(click)
	check(cancelled[0], "loading cancel button receives a real click")
	cancelled[0] = false
	var escape := InputEventKey.new()
	escape.keycode = KEY_ESCAPE
	escape.pressed = true
	root.push_input(escape)
	check(cancelled[0], "Escape cancels loading")
	overlay.queue_free()
	listener.queue_free()
	await process_frame
	var original_orphans := Node.get_orphan_node_ids()
	for cycle in range(3):
		var game := Main.new()
		root.add_child(game)
		while game.initializing:
			await process_frame
		var counter: Label = game.front_end.lobby_count
		var counter_id := counter.get_instance_id()
		check(counter.is_inside_tree(), "cycle %d: crew counter belongs to the menu" % cycle)
		game.start_solo()
		game.set_solo_bot(1, 0)
		game.set_solo_bot(2, 1)
		game.sim.start_match()
		await process_frame
		check(game.sim.phase == "day", "cycle %d: solo match starts" % cycle)
		if cycle == 0:
			var label := "+1 titanium"
			var required: float = game.font_ui.get_string_size(label, HORIZONTAL_ALIGNMENT_LEFT, -1, 21).x
			check(HudUi.popup_text_width(game.font_ui, label, 21) >= required, "resource popup fits the full titanium label without clipping")
		game.gameplay_hud.help_open = true
		game.minimap.map_big = true
		game.inventory.drop_prompt_open = true
		game.back_to_menu("Lifecycle check")
		check(not game.gameplay_hud.help_open and not game.minimap.map_big and not game.inventory.drop_prompt_open, "return to menu clears all overlays")
		await process_frame
		check(game.front_end.lobby_count.get_instance_id() == counter_id, "cycle %d: returning to menu reuses the same crew counter" % cycle)
		game.start_solo()
		check(game.sim.phase == "lobby" and counter.is_inside_tree(), "cycle %d: crew setup reopens" % cycle)
		game.gameplay_hud.help_open = true
		game.minimap.map_big = true
		game.inventory.drop_prompt_open = true
		game.snap.ph = "result"
		var lobby_snapshot: Dictionary = game.sim.snapshot()
		lobby_snapshot.ph = "lobby"
		game.on_snap(lobby_snapshot)
		check(not game.gameplay_hud.help_open and not game.minimap.map_big and not game.inventory.drop_prompt_open, "return to lobby clears all overlays")
		game.queue_free()
		await process_frame
		await process_frame
		check(not is_instance_valid(game) and not is_instance_id_valid(counter_id), "cycle %d: game and crew counter are freed" % cycle)
		var extra_orphans := []
		for id in Node.get_orphan_node_ids():
			if id not in original_orphans:
				extra_orphans.append(id)
		check(extra_orphans.is_empty(), "cycle %d: no orphan nodes accumulate" % cycle)
	print("UI LIFECYCLE: ", checks, " checks; ", "FAILED" if failed else "ALL OK")
	quit(1 if failed else 0)
