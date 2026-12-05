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


func find_button(node: Node, text: String) -> Button:
	if node is Button and node.text == text:
		return node
	for child in node.get_children():
		var found := find_button(child, text)
		if found != null:
			return found
	return null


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
	game.set_physics_process(false)
	panel = game.front_end.how_to_play_panel
	check(panel.clip_player().stream == null, "the shared panel starts without a clip")
	var title_button := find_button(game.front_end.menu, "HOW TO PLAY")
	check(title_button != null, "the title screen has a How to play button")
	title_button.pressed.emit()
	for i in 3:
		await get_tree().process_frame
	check(panel.is_open(), "the title screen opens the panel and it stays open")
	await press(KEY_ESCAPE)
	check(not panel.is_open(), "Esc closes the panel on the title screen")
	if not shot_dir.is_empty():
		await capture("title")
	game.set_process(false)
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

	game.pause_menu.paused = true
	await get_tree().process_frame
	var pause_button: Button = game.hud.get_node("PauseScreen/Box/HowToPlayButton")
	check(pause_button.is_visible_in_tree(), "the pause screen shows a How to play button")
	if not shot_dir.is_empty():
		await capture("pause")
	pause_button.pressed.emit()
	check(panel.is_open() and game.pause_menu.paused, "the pause button opens the panel while paused")
	panel.select("keys_and_chests")
	check(panel.clip_player().stream != null and panel.clip_player().loop, "the keys and chests clip loads and loops")
	check(panel.clip_player().is_playing(), "the keys and chests clip is playing")
	await press(KEY_ESCAPE)
	check(not panel.is_open() and game.pause_menu.paused, "Esc closes the panel and keeps the match paused")
	await press(KEY_ESCAPE)
	check(not game.pause_menu.paused, "a second Esc resumes the match")
	game.pause_menu.paused = true
	pause_button.pressed.emit()
	s.end(false, "Test result")
	game.on_snap(s.snapshot())
	game._process(0.0)
	check(not panel.is_open() and not game.pause_menu.paused, "ending the match closes the panel and pause screen")
	panel.open()
	game.back_to_menu("")
	check(not panel.is_open(), "back to menu closes the panel")
	game.start_local()
	s = game.sim
	s.add_player(2, "Scout", 0)
	s.start_match()
	game.my_id = 1
	game.on_snap(s.snapshot())
	panel.select(IDS[0])

	var ids: Array = []
	var populated := true
	for topic in HowToPlayTopics.TOPICS:
		ids.append(topic.id)
		populated = populated and not topic.title.is_empty() and not topic.text.is_empty()
	check(ids == IDS and populated and HowToPlayTopics.TOPICS.size() == 8, "the table has the eight populated topics in display order")
	for topic in HowToPlayTopics.TOPICS:
		var scenario_path := "res://tools/handbook_scenarios/%s.gd" % topic.id
		var clip_path := HowToPlayTopics.clip_path(topic.id)
		check(FileAccess.file_exists(scenario_path) and ResourceLoader.exists(clip_path) and load(clip_path) is VideoStream, "the scenario and video exist for " + topic.id)
	var scenarios := DirAccess.open("res://tools/handbook_scenarios")
	check(scenarios != null, "the scenario directory exists")
	if scenarios != null:
		var unknown: Array = []
		for file in scenarios.get_files():
			if file.ends_with(".gd") and not file.get_basename() in ids:
				unknown.append(file)
		check(unknown.is_empty(), "every scenario belongs to a topic")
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
		check(panel.clip_player().stream != null and panel.clip_player().loop, "the clip loads and loops for " + topic.id)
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
