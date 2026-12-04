extends Node
## Client input: gameplay, movement and chat read their keys from the shared KeyBindings.

const TEMP_PATH := "user://keybinds_input_check_tmp.cfg"

## Records every action the client sends.
class RecordingSim extends GameSim:
	var sent: Array = []

	func action(id, kind, arg) -> void:
		sent.append(kind)
		super.action(id, kind, arg)

var checks: int = 0
var failed: bool = false

func check(ok: bool, label: String) -> void:
	if not ok:
		failed = true
		push_error("FAIL: " + label)
	else:
		checks += 1
		print("ok   " + label)

func key_event(code: int, pressed: bool = true, unicode_: int = 0) -> InputEventKey:
	var event := InputEventKey.new()
	event.keycode = code as Key
	event.physical_keycode = code as Key
	event.unicode = unicode_
	event.pressed = pressed
	return event

func remove_temp() -> void:
	if FileAccess.file_exists(TEMP_PATH):
		DirAccess.remove_absolute(ProjectSettings.globalize_path(TEMP_PATH))

func refresh(game: Main) -> void:
	game.on_snap(game.sim.snapshot())

## Presses a key the way the engine delivers it: through the viewport, so the chat edit sees what it would see in play.
func press(code: int, unicode_: int = 0) -> void:
	get_viewport().push_input(key_event(code, true, unicode_))
	get_viewport().push_input(key_event(code, false, unicode_))

## Sets a key's held state the way the engine does, so Input.is_physical_key_pressed sees it.
func hold(code: int, down: bool) -> void:
	Input.parse_input_event(key_event(code, down))
	Input.flush_buffered_events()

func _ready() -> void:
	var kb := KeyBindings.get_current()
	var saved_path := kb.config_path
	kb.config_path = TEMP_PATH
	remove_temp()

	var game := Main.new()
	add_child(game)
	game.set_process(false)
	game.set_physics_process(false)
	var s := RecordingSim.new()
	game.sim = s
	s.add_player(1, "Engineer", 2)
	s.start_match()
	game.front.hide()
	game.menu_panel.hide()
	game.lobby_panel.hide()
	game.my_id = 1
	game.local_pos = s.players[1].pos
	game.local_tp = s.players[1].tp
	refresh(game)
	await get_tree().process_frame
	check(game.bindings == kb, "the client reads the shared bindings")

	# A rebound tap action: the new key sends it and the old key does nothing.
	check(kb.rebind(&"pickup", KEY_R) == "", "pickup rebinds to R")
	s.sent.clear()
	game.gameplay_hud.gameplay_key(KEY_R)
	check(s.sent == ["pickup"], "R sends the pickup action")
	s.sent.clear()
	game.gameplay_hud.gameplay_key(KEY_G)
	check(s.sent.is_empty(), "G no longer sends anything")
	kb.reset_defaults()
	s.sent.clear()
	game.gameplay_hud.gameplay_key(KEY_G)
	check(s.sent == ["pickup"], "the default G sends pickup again after a reset")

	# The tower hint key and an action bound to B.
	game.build_menu.note("")
	game._unhandled_input(key_event(KEY_B))
	check(game.build_menu.local_note.contains("T: tower"), "B shows the tower hint with the default key")
	check(kb.rebind(&"build", KEY_Y) == "", "tower rebinds to Y")
	game.build_menu.note("")
	game._unhandled_input(key_event(KEY_B))
	check(game.build_menu.local_note.contains("Y: tower"), "B names the current tower key")
	check(kb.rebind(&"bandage", KEY_B) == "", "bandage rebinds to B")
	game.build_menu.note("")
	s.sent.clear()
	game._unhandled_input(key_event(KEY_B))
	check(s.sent == ["bandage"] and game.build_menu.local_note.is_empty(), "a bound B acts and shows no hint")
	kb.reset_defaults()

	# Movement: the Up arrow takes over the step W made, and W does nothing. The spawn point varies and may have
	# an obstacle to the north, so the rebound step is compared with the default one instead of a fixed direction.
	var start: Vector2 = game.local_pos
	hold(KEY_W, true)
	game.move(0.1)
	hold(KEY_W, false)
	var default_step: Vector2 = game.local_pos
	game.local_pos = start
	check(not default_step.is_equal_approx(start), "the default W moves the player")
	check(kb.rebind(&"move_up", KEY_UP) == "", "move up rebinds to the Up arrow")
	hold(KEY_W, true)
	game.move(0.1)
	check(game.local_pos.is_equal_approx(start), "W no longer moves the player")
	hold(KEY_W, false)
	hold(KEY_UP, true)
	game.move(0.1)
	check(game.local_pos.is_equal_approx(default_step), "the Up arrow moves the player the way W did")
	hold(KEY_UP, false)
	kb.reset_defaults()

	# Quick chat on X.
	var chat: TeamChatUi = game.chat_ui
	check(kb.rebind(&"quick_chat", KEY_X) == "", "quick chat rebinds to X")
	press(KEY_Z)
	check(not chat.quick_open, "Z no longer opens quick chat")
	press(KEY_X)
	check(chat.quick_open, "X opens quick chat")
	press(KEY_Z)
	check(chat.quick_open, "Z does not close quick chat")
	press(KEY_X)
	check(not chat.quick_open, "X closes quick chat")
	kb.reset_defaults()

	# Chat on a printable key: it opens the composer without typing its own letter.
	check(kb.rebind(&"chat", KEY_P) == "", "chat rebinds to P")
	press(KEY_ENTER)
	check(not chat.composing, "Enter no longer opens the composer")
	press(KEY_P, 112)
	check(chat.composing and chat.entry.text.is_empty(), "P opens the composer and the edit stays empty")
	press(KEY_ENTER)
	check(not chat.composing, "Enter still sends and closes the composer")
	press(KEY_P, 112)
	press(KEY_ESCAPE)
	check(not chat.composing, "Esc still cancels the composer")
	kb.reset_defaults()

	# Held interaction blocks gameplay until released, through the bound key.
	check(kb.rebind(&"interact", KEY_R) == "", "interact rebinds to R")
	chat.release_pending = true
	hold(KEY_R, true)
	check(chat.blocks_gameplay(), "the bound interact key keeps gameplay blocked after chat closes")
	hold(KEY_R, false)
	check(not chat.blocks_gameplay(), "releasing it frees gameplay")
	kb.reset_defaults()

	remove_temp()
	kb.config_path = saved_path
	print("KEYBINDS INPUT %s: %d checks" % ["FAILED" if failed else "ALL OK", checks])
	game.queue_free()
	await get_tree().process_frame
	get_tree().quit(1 if failed else 0)
