extends Node

const TEMP_PATH := "user://controls_panel_check_tmp.cfg"
const REAL_PATH := "user://keybinds.cfg"

## Records every gameplay action the client sends.
class SpyMain extends Main:
	var sent: Array = []
	func act(kind, arg = null) -> void:
		sent.append(kind)
		super.act(kind, arg)

var checks: int = 0
var failed: bool = false
var game: SpyMain
var panel: ControlsPanel
var bindings: KeyBindings

func check(ok: bool, label: String) -> void:
	checks += 1
	if not ok:
		failed = true
		push_error("FAIL: " + label)
	else:
		print("ok   " + label)

func key_event(code: int, pressed: bool = true) -> InputEventKey:
	var event := InputEventKey.new()
	event.keycode = code
	event.physical_keycode = code
	event.pressed = pressed
	return event

## A real key press and release through the input pipeline.
func press(code: int) -> void:
	Input.parse_input_event(key_event(code))
	Input.parse_input_event(key_event(code, false))
	Input.flush_buffered_events()
	await get_tree().process_frame

func click(position: Vector2) -> void:
	var event := InputEventMouseButton.new()
	event.button_index = MOUSE_BUTTON_LEFT
	event.position = position
	event.pressed = true
	Input.parse_input_event(event)
	var release := event.duplicate() as InputEventMouseButton
	release.pressed = false
	Input.parse_input_event(release)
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

func all_default_labels() -> bool:
	for row in KeyBindings.ACTIONS:
		if panel.key_button(row[0]).text != KeyBindings.key_label(row[3]):
			return false
	return true

func real_file_stamp() -> String:
	return "%s:%d" % [FileAccess.file_exists(REAL_PATH), FileAccess.get_modified_time(REAL_PATH) if FileAccess.file_exists(REAL_PATH) else 0]

func _ready() -> void:
	var stamp := real_file_stamp()
	bindings = KeyBindings.get_current()
	var saved_path := bindings.config_path
	bindings.config_path = TEMP_PATH
	bindings.reset_defaults()

	game = SpyMain.new()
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
	panel = game.front_end.controls_panel

	# Layout
	check(panel != null and not panel.is_open(), "the panel exists and starts closed")
	var buttons := 0
	for row in KeyBindings.ACTIONS:
		buttons += 1 if panel.key_button(row[0]) is Button else 0
	check(buttons == 16 and all_default_labels(), "the panel has 16 key buttons labelled with the default keys")
	check(panel.get_node("%FixedList").get_child_count() == KeyBindings.FIXED.size(), "the fixed list has one row per fixed control")
	check(find_button(panel, "RESET TO DEFAULTS") != null and find_button(panel, "CLOSE") != null, "the panel has Reset and Close buttons")

	# Open from the pause screen
	game.pause_menu.paused = true
	await get_tree().process_frame
	var controls_button: Button = game.hud.get_node("PauseScreen/Box/ControlsButton")
	check(controls_button.is_visible_in_tree(), "the pause screen shows a Controls button")
	controls_button.pressed.emit()
	check(panel.is_open() and game.pause_menu.paused, "the Controls button opens the panel and the match stays paused")

	# Rebind
	var pickup := panel.key_button(&"pickup")
	pickup.pressed.emit()
	check(pickup.text == "Press a key..." and panel.status_text().contains("Pick up") and panel.status_text().contains("Esc cancels"), "pressing a key button starts listening and says so")
	game.sent.clear()
	await press(KEY_R)
	check(pickup.text == "R" and bindings.action_of(KEY_R) == &"pickup" and bindings.key_of(&"pickup") == KEY_R, "a free key rebinds the listening action")
	check(panel.status_text() == "Pick up is now R" and game.sent.is_empty(), "the status line confirms the new key and no gameplay action was sent")
	check(panel.key_button(&"interact").text == "E", "the other rows keep their keys")

	# Refuse a key that is in use
	pickup.pressed.emit()
	await press(KEY_E)
	check(panel.status_text().contains("Interact") and pickup.text == "R" and bindings.key_of(&"pickup") == KEY_R, "a key owned by another action is refused naming the owner")
	check(panel.get_node("%Status").get_theme_color("font_color") == ControlsPanel.WARN_COLOR, "the refusal uses the warning colour")
	pickup.pressed.emit()
	await press(KEY_1)
	check(panel.status_text().contains("fixed key") and pickup.text == "R", "a fixed key is refused")

	# Esc cancels, then closes
	pickup.pressed.emit()
	await press(KEY_ESCAPE)
	check(panel.is_open() and pickup.text == "R" and bindings.key_of(&"pickup") == KEY_R, "Esc while listening cancels and keeps the old key")
	check(game.pause_menu.paused, "Esc while listening leaves the pause state alone")
	await press(KEY_ESCAPE)
	check(not panel.is_open() and game.pause_menu.paused, "a second Esc closes the panel and the game stays paused")

	# Only one row listens at a time, and a click elsewhere cancels
	panel.open()
	await get_tree().process_frame
	pickup.pressed.emit()
	panel.key_button(&"vote").pressed.emit()
	check(pickup.text == "R" and panel.key_button(&"vote").text == "Press a key...", "only one row listens at a time")
	await click(Vector2(1, 1))
	check(panel.key_button(&"vote").text == "V" and panel.is_open(), "a click outside the listening button cancels listening")

	# Reset
	find_button(panel, "RESET TO DEFAULTS").pressed.emit()
	check(all_default_labels() and bindings.key_of(&"pickup") == KEY_G and panel.status_text() == "Defaults restored", "reset restores all 16 labels and says so")
	panel.close()

	# The open panel swallows every key
	game.pause_menu.paused = false
	game.sent.clear()
	panel.open()
	for code in [KEY_G, KEY_Q, KEY_V, KEY_H, KEY_TAB, KEY_M, KEY_C, KEY_T, KEY_ENTER, KEY_Z]:
		await press(code)
	var chat: TeamChatUi = game.chat_ui
	check(game.sent.is_empty(), "no gameplay action is sent while the panel is open")
	check(not game.gameplay_hud.help_open and not game.inventory.bag_open and not game.craft_open and not game.minimap.map_big and not game.build_menu.build_open, "no panel opens behind the Controls panel")
	check(not chat.composing and not chat.quick_open, "chat cannot open while the panel is open")
	await press(KEY_ESCAPE)
	check(not panel.is_open() and not game.pause_menu.paused, "Esc closes the panel without pausing the game")
	await press(KEY_G)
	check(game.sent.has("pickup"), "the same key reaches gameplay once the panel is closed")
	await press(KEY_ENTER)
	check(chat.composing, "chat opens once the panel is closed")
	chat.close_chat()
	await press(KEY_ESCAPE)
	check(game.pause_menu.paused, "Esc with the panel closed still pauses")
	game.pause_menu.paused = false

	# Leaving the match closes the panel
	panel.open()
	game.back_to_menu("")
	check(not panel.is_open() and game.my_id == 0, "back_to_menu closes an open panel")

	# Title screen
	var title_button := find_button(game.front_end.menu, "CONTROLS")
	check(title_button != null, "the title screen has a Controls button")
	title_button.pressed.emit()
	check(panel.is_open(), "the title screen opens the panel")
	panel.key_button(&"craft").pressed.emit()
	await press(KEY_J)
	check(panel.key_button(&"craft").text == "J" and bindings.key_of(&"craft") == KEY_J, "a key can be rebound from the title screen")
	await press(KEY_ESCAPE)
	check(not panel.is_open(), "Esc closes the panel on the title screen")

	# The test must not touch the player's own file
	check(bindings.config_path == TEMP_PATH and real_file_stamp() == stamp, "the check wrote only its temporary file")
	bindings.reset_defaults()
	if FileAccess.file_exists(TEMP_PATH):
		DirAccess.remove_absolute(ProjectSettings.globalize_path(TEMP_PATH))
	bindings.config_path = saved_path
	check(all_default_labels() and not FileAccess.file_exists(TEMP_PATH), "bindings are back on defaults and the temporary file is gone")
	game.queue_free()
	await get_tree().process_frame
	print("CONTROLS PANEL FAILED" if failed else "CONTROLS PANEL ALL OK: %d checks" % checks)
	get_tree().quit(1 if failed else 0)
