extends Node

const TEMP_PATH := "user://how_to_play_panel_check_tmp.cfg"
const REAL_PATH := "user://keybinds.cfg"
const IDS := ["objective", "keys_and_chests", "radio", "roles", "repair_and_towers", "revive", "night_and_bosses", "helicopter"]

class SpyMain extends Main:
	var sent: Array = []
	func act(kind, arg = null) -> void:
		sent.append(kind)
		super.act(kind, arg)

var checks := 0
var failed := false
var game: SpyMain
var panel: HowToPlayPanel
var bindings: KeyBindings
var shot_dir := ""


func check(ok: bool, label: String) -> void:
	checks += 1
	if ok:
		print("ok   " + label)
	else:
		failed = true
		push_error("FAIL: " + label)


func key_event(code: int, pressed: bool = true) -> InputEventKey:
	var event := InputEventKey.new()
	event.keycode = code
	event.physical_keycode = code
	event.pressed = pressed
	return event


func press(code: int) -> void:
	Input.parse_input_event(key_event(code))
	Input.parse_input_event(key_event(code, false))
	Input.flush_buffered_events()
	await get_tree().process_frame


func real_file_stamp() -> String:
	return "%s:%d" % [FileAccess.file_exists(REAL_PATH), FileAccess.get_modified_time(REAL_PATH) if FileAccess.file_exists(REAL_PATH) else 0]


func capture(id: String) -> void:
	if DisplayServer.get_name() == "headless":
		check(false, "screenshots need a windowed run")
		return
	DirAccess.make_dir_recursive_absolute(shot_dir)
	await get_tree().process_frame
	await RenderingServer.frame_post_draw
	var picture := get_viewport().get_texture().get_image()
	picture.convert(Image.FORMAT_RGBA8)
	picture.linear_to_srgb()
	check(picture.save_png(shot_dir.path_join(id + ".png")) == OK, "rendered " + id)


func _ready() -> void:
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--shots="):
			shot_dir = arg.trim_prefix("--shots=")
	if not shot_dir.is_empty():
		get_window().size = Vector2i(960, 540)

	var stamp := real_file_stamp()
	# A windowed capture must not load the developer's shared key file either.
	bindings = KeyBindings.new()
	KeyBindings._current = bindings
	var saved_path := bindings.config_path
	bindings.config_path = TEMP_PATH
	bindings.reset_defaults()

	game = SpyMain.new()
	game.sound.config_path = "user://how_to_play_panel_check_audio_tmp.cfg"
	add_child(game)
	game.set_process(false)
	game.set_physics_process(false)
	game.start_local()
	var s: GameSim = game.sim
	s.add_player(2, "Scout", 0)
	s.start_match()
	game.front.hide()
	game.menu_panel.hide()
	game.lobby_panel.hide()
	game.my_id = 1
	game.local_pos = s.players[1].pos
	game.local_tp = s.players[1].tp
	game.on_snap(s.snapshot())
	await get_tree().process_frame
	await get_tree().process_frame

	panel = load("res://ui/menu/how_to_play_panel.tscn").instantiate() as HowToPlayPanel
	game.hud.get_parent().add_child(panel)
	panel.setup(game)

	var ids: Array = []
	var populated := true
	for topic in HowToPlayTopics.TOPICS:
		ids.append(topic.id)
		populated = populated and not topic.title.is_empty() and not topic.text.is_empty()
	check(ids == IDS and populated and HowToPlayTopics.TOPICS.size() == 8, "the table has the eight populated topics in display order")
	check(panel.selected_id() == IDS[0], "setup selects the first topic")
	check(not panel.is_open(), "setup leaves the panel hidden")
	check(panel.clip_player().stream == null and not panel.clip_player().is_playing(), "setup does not start a clip")

	for topic in HowToPlayTopics.TOPICS:
		panel.select(topic.id)
		check(panel.selected_id() == topic.id and panel.topic_button(topic.id).button_pressed and panel.topic_button(topic.id).text == topic.title and not panel.shown_text().contains("{") and not panel.shown_text().contains("}"), "select shows and fills " + topic.id)
	panel.topic_button("radio").pressed.emit()
	check(panel.selected_id() == "radio", "pressing a topic button selects it")
	var selected: String = panel.selected_id()
	var text: String = panel.shown_text()
	panel.select("unknown")
	check(panel.selected_id() == selected and panel.shown_text() == text, "an unknown topic changes nothing")

	panel.select("keys_and_chests")
	var default_text := panel.shown_text()
	check(bindings.rebind(&"craft", KEY_J).is_empty() and "J" in panel.shown_text(), "rebinding Craft updates the shown key")
	check(panel.clip_player().stream == null, "rebinding while closed does not load a clip")
	bindings.reset_defaults()
	check(panel.shown_text() == default_text, "resetting the bindings restores the shown key")

	panel.open()
	for topic in HowToPlayTopics.TOPICS:
		panel.select(topic.id)
		var path := HowToPlayTopics.clip_path(topic.id)
		if ResourceLoader.exists(path):
			check(panel.clip_player().stream != null and panel.clip_player().loop, "an existing clip loads and loops for " + topic.id)
		else:
			check(panel.clip_player().stream == null, "a missing clip leaves a dark area for " + topic.id)
	check(panel.clip_player().volume_db == -80.0, "the clip player is silent")
	panel.close()
	check(not panel.is_open() and not panel.clip_player().is_playing() and panel.clip_player().stream == null, "close hides the panel and stops and clears the clip")
	panel.open()
	check(panel.is_open() and panel.selected_id() == IDS[-1], "open returns to the last selected topic")

	game.sent.clear()
	await press(KEY_G)
	check(game.sent.is_empty(), "a gameplay key reaches no action while the panel is open")
	await press(KEY_ESCAPE)
	check(not panel.is_open(), "Esc closes the open panel")

	if not shot_dir.is_empty():
		var longest: Array = HowToPlayTopics.TOPICS.duplicate()
		longest.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return a.text.length() > b.text.length())
		for i in range(2):
			panel.select(longest[i].id)
			panel.open()
			await capture(longest[i].id)
		panel.close()

	check(bindings.config_path == TEMP_PATH and real_file_stamp() == stamp, "the player's own key file is untouched")
	bindings.reset_defaults()
	if FileAccess.file_exists(TEMP_PATH):
		DirAccess.remove_absolute(ProjectSettings.globalize_path(TEMP_PATH))
	bindings.config_path = saved_path
	check(not FileAccess.file_exists(TEMP_PATH) and bindings.key_of(&"craft") == KEY_C, "the temporary key file is removed and defaults remain")
	game.queue_free()
	await get_tree().process_frame
	print("HOW TO PLAY PANEL FAILED" if failed else "HOW TO PLAY PANEL ALL OK: %d checks" % checks)
	get_tree().quit(1 if failed else 0)
