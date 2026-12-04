extends Node

var checks: int = 0
var failed: bool = false
var game: Main

func check(ok: bool, label: String) -> void:
	checks += 1
	if not ok:
		failed = true
		push_error("FAIL: " + label)
	else:
		print("ok   " + label)

func key_event(code: int, unicode_: int = 0, pressed: bool = true) -> InputEventKey:
	var event := InputEventKey.new()
	event.keycode = code
	event.physical_keycode = code
	event.unicode = unicode_
	event.pressed = pressed
	return event

func refresh() -> void:
	game.on_snap(game.sim.snapshot())
	game.chat_ui.update_layout()

func allow_send() -> void:
	game.sim.chat.elapsed += 1.01
	game.chat_ui.local_sent_at = -10

func capture(file: String) -> void:
	if DisplayServer.get_name() == "headless":
		return
	await get_tree().process_frame
	await RenderingServer.frame_post_draw
	var picture := get_viewport().get_texture().get_image()
	picture.convert(Image.FORMAT_RGBA8)
	picture.linear_to_srgb()
	picture.save_png("res://.tmp/" + file + ".png")

func _ready() -> void:
	# Exercise local delivery, native LineEdit, GUI buttons and Main input gating.
	game = Main.new()
	add_child(game)
	game.set_process(false)
	game.set_physics_process(false)
	game.start_local()
	var s: GameSim = game.sim
	s.add_player(2, "Scout", 0)
	s.add_player(3, "Healer", 2)
	s.add_player(4, "Scout 4", 0)
	s.add_player(5, "Healer 5", 2)
	s.start_match()
	game.front.hide()
	game.menu_panel.hide()
	game.lobby_panel.hide()
	game.my_id = 1
	game.local_pos = s.players[1].pos
	game.local_tp = s.players[1].tp
	game.cam.position = game.local_pos
	game.cam.zoom = Vector2.ONE * 2
	refresh()
	await get_tree().process_frame
	var chat: TeamChatUi = game.chat_ui
	check(not chat.visible and not chat.captures_input(), "empty chat adds no permanent HUD text")
	s.action(1, "chat", "  Xin chào\nđồng đội!  ")
	check(s.chat.messages.size() == 1 and s.chat.messages[0].text == "Xin chào đồng đội!", "chat keeps Vietnamese and folds whitespace into one line")
	s.action(1, "chat", "spam")
	s.action(1, "quick_chat", "help")
	check(s.chat.messages.size() == 1, "normal and quick chat share a per-player one-second cooldown")
	s.action(2, "chat", "Ready")
	check(s.chat.messages.size() == 2 and s.chat.messages[-1].player == 2, "another player uses the same channel with a separate cooldown")
	allow_send()
	var before: int = s.chat.messages.size()
	s.action(999, "chat", "spoof")
	s.action(1, "chat", {"text": "spoof", "player": 2})
	s.action(1, "quick_chat", "unknown")
	s.action(1, "chat", " \n\t ")
	check(s.chat.messages.size() == before and is_zero_approx(s.chat.remaining(1)), "invalid sender, payload, preset and blank text are rejected without consuming cooldown")
	s.action(1, "chat", "x".repeat(250))
	check(s.chat.messages[-1].text.length() == SimChat.MAX_LENGTH, "server clamps a long message to 160 characters")
	allow_send()
	s.players[1].name = "[b]Eng[/b]"
	s.action(1, "chat", "[color=red]literal[/color]")
	refresh()
	check(chat.log_view.get_parsed_text().contains("[b]Eng[/b]: [color=red]literal[/color]"), "player names and messages cannot inject rich-text markup")
	var count_before: int = chat.history.size()
	refresh()
	refresh()
	check(chat.history.size() == count_before, "repeated snapshots never duplicate messages")
	check(chat.visible and not chat.captures_input() and chat.mouse_filter == Control.MOUSE_FILTER_IGNORE, "recent messages do not intercept gameplay clicks")
	chat.recent_until = 0
	chat.update_layout()
	check(not chat.visible and chat.history.size() == count_before, "recent messages hide after timeout and retain scrollback")
	allow_send()
	s.players[1].state = 1
	s.action(1, "quick_chat", "heal")
	check(s.chat.messages[-1].quick == "heal", "downed players can request healing")
	allow_send()
	s.players[1].state = 2
	s.action(1, "chat", "Revive me")
	check(s.chat.messages[-1].text == "Revive me", "dead players can still chat")
	allow_send()
	s.players[1].state = 0
	SimPlayers.start_hit_reaction(s, s.players[1], "stun", Vector2.ZERO)
	s.action(1, "quick_chat", "help")
	check(s.chat.messages[-1].quick == "help", "stun action restrictions do not block team communication")
	s.players[1].hit_kind = ""
	allow_send()
	s.players[1].pos = s.world.landmark_centre(16)
	s.action(1, "quick_chat", "chest")
	check(s.chat.messages[-1].location == "Southwest Cave" and s.chat.messages[-1].pos == s.players[1].pos, "quick messages use the corrected landmark centre and server-owned player position")
	allow_send()
	s.players[1].pos = Vector2.ZERO
	s.action(1, "quick_chat", "defend")
	check(s.chat.messages[-1].location == "Base", "base defence call has a concise location")
	allow_send()
	s.action(1, "quick_chat", "thanks")
	check(s.chat.messages[-1].location == "", "thanks does not add unnecessary location text")
	refresh()

	s.players[1].atk = true
	s.players[1].inter = true
	s.players[1].ent = true
	Input.parse_input_event(key_event(KEY_ENTER))
	Input.parse_input_event(key_event(KEY_ENTER, 0, false))
	await get_tree().process_frame
	check(chat.composing and chat.entry.has_focus(), "Enter opens the native chat editor and focuses it")
	check(not s.players[1].atk and not s.players[1].inter and not s.players[1].ent, "opening chat immediately releases attack, gather and base-entry holds")
	Input.parse_input_event(key_event(KEY_G, 103))
	Input.parse_input_event(key_event(KEY_G, 0, false))
	await get_tree().process_frame
	check(chat.entry.text == "g", "typed gameplay keys go to the LineEdit")
	var selected: int = s.players[1].sel
	game._unhandled_input(key_event(KEY_4))
	game._unhandled_input(key_event(KEY_T))
	game._unhandled_input(key_event(KEY_ESCAPE))
	check(s.players[1].sel == selected and not game.build_menu.build_open and not game.pause_menu.paused, "unhandled chat keys cannot select a weapon, place a tower or open pause")
	check(game.inventory.ui_captures_mouse() and chat.blocks_gameplay(), "chat still gates attacks, interactions and game shortcuts")
	# Keep client and authority on the same clear base lane; the fixture does not tick physics.
	game.local_pos = Vector2(0, 2.0 * GameSim.T)
	s.players[1].pos = game.local_pos
	s.players[1].move_credit = GameSim.SPEED * 0.2
	game.send_acc = 0
	refresh()
	var before_pos: Vector2 = game.local_pos
	Input.parse_input_event(key_event(KEY_W, 119))
	Input.parse_input_event(key_event(KEY_E, 101))
	Input.parse_input_event(key_event(KEY_F, 102))
	var held_mouse := InputEventMouseButton.new()
	held_mouse.button_index = MOUSE_BUTTON_LEFT
	held_mouse.pressed = true
	held_mouse.position = Vector2(20, 400)
	Input.parse_input_event(held_mouse)
	await get_tree().process_frame
	game.move(0.05)
	check(game.local_pos.distance_to(before_pos) > 0.1 and not s.players[1].atk and not s.players[1].inter and not s.players[1].ent, "WASD moves while typing without leaking mouse attacks, E or F")
	check(Vector2(s.players[1].pos).distance_to(game.local_pos) < 0.1, "movement during chat reaches the authoritative simulation")
	chat.entry.text = "Meet at the cave."
	await capture("chat-text-preview")
	check(not chat.panel.get_rect().intersects(HudUi.team_list_rect(5)), "compact chat does not cover any of the five teammate health bars")
	allow_send()
	Input.parse_input_event(key_event(KEY_ENTER))
	Input.parse_input_event(key_event(KEY_ENTER, 0, false))
	await get_tree().process_frame
	refresh()
	check(not chat.composing and s.chat.messages[-1].text == "Meet at the cave.", "Enter sends once and closes chat")
	check(chat.blocks_gameplay(), "closing chat waits for held attack and interaction keys to be released")
	game.move(0.05)
	check(not s.players[1].atk and not s.players[1].inter and not s.players[1].ent, "the send key cannot leak a held attack or interaction into gameplay")
	for code in [KEY_W, KEY_E, KEY_F]:
		Input.parse_input_event(key_event(code, 0, false))
	held_mouse.pressed = false
	Input.parse_input_event(held_mouse)
	await get_tree().process_frame
	check(not chat.blocks_gameplay(), "gameplay resumes once chat keys and mouse buttons are released")
	chat.open_chat()
	Input.parse_input_event(key_event(KEY_ENTER))
	Input.parse_input_event(key_event(KEY_ENTER, 0, false))
	await get_tree().process_frame
	check(not chat.composing, "Enter toggles an empty text panel closed")
	chat.open_chat()
	chat.entry.text = "cooldown draft"
	chat.local_sent_at = chat.now()
	before = s.chat.messages.size()
	chat.handle_input(key_event(KEY_ENTER))
	check(not chat.composing and s.chat.messages.size() == before, "Enter still closes the text panel during send cooldown")

	chat.open_chat()
	chat.entry.text = "discard this"
	before = s.chat.messages.size()
	chat.handle_input(key_event(KEY_ESCAPE))
	check(not chat.composing and s.chat.messages.size() == before and chat.entry.text == "", "Esc discards the draft without pausing or sending")
	allow_send()
	Input.parse_input_event(key_event(KEY_Z))
	Input.parse_input_event(key_event(KEY_Z, 0, false))
	await get_tree().process_frame
	check(chat.quick_open and chat.quick_buttons.size() == 8, "Z opens eight quick-chat options")
	Input.parse_input_event(key_event(KEY_W, 119))
	await get_tree().process_frame
	before_pos = game.local_pos
	game.move(0.05)
	check(game.local_pos.distance_to(before_pos) > 0.1 and chat.quick_open, "WASD moves with the quick-chat panel open")
	Input.parse_input_event(key_event(KEY_Z))
	Input.parse_input_event(key_event(KEY_Z, 0, false))
	await get_tree().process_frame
	check(not chat.quick_open and not chat.blocks_gameplay(), "a second Z closes quick chat even while W is held")
	Input.parse_input_event(key_event(KEY_W, 0, false))
	await get_tree().process_frame
	chat.open_chat(true)
	await capture("chat-quick-preview")
	check(chat.quick_panel.size.y <= 106 and not chat.quick_panel.get_rect().intersects(HudUi.team_list_rect(5)), "compact quick chat fits below all five teammate health bars")
	Input.parse_input_event(key_event(KEY_5))
	Input.parse_input_event(key_event(KEY_5, 0, false))
	await get_tree().process_frame
	refresh()
	check(not chat.quick_open and s.chat.messages[-1].quick == "chest" and s.players[1].sel == selected, "a quick-chat number sends the phrase without switching hotbar slots")
	allow_send()
	chat.open_chat(true)
	chat.quick_buttons[7].pressed.emit()
	refresh()
	check(s.chat.messages[-1].quick == "thanks" and not chat.quick_open, "clicking a quick-chat button sends its own phrase")
	await capture("chat-recent-preview")

	game.inventory.bag_open = true
	chat.handle_input(key_event(KEY_ENTER))
	check(not chat.captures_input(), "inventory keeps its own keyboard focus")
	game.inventory.bag_open = false
	game.inventory.drop_prompt_open = true
	chat.handle_input(key_event(KEY_ENTER))
	check(not chat.captures_input(), "Enter in the drop-quantity prompt does not open chat")
	game.inventory.drop_prompt_open = false
	game.pause_menu.paused = true
	chat.handle_input(key_event(KEY_Z))
	check(not chat.captures_input(), "pause menu does not open quick chat")
	game.pause_menu.paused = false
	game.minimap.map_big = true
	chat.handle_input(key_event(KEY_ENTER))
	check(not chat.captures_input(), "large map retains its own controls")
	game.minimap.map_big = false

	for i in range(85):
		allow_send()
		s.action(1, "chat", "history %d" % i)
	check(s.chat.pending.size() == SimChat.HISTORY_LIMIT and s.chat.pending[0].text == "history 5", "undrained chat keeps only the latest eighty messages")
	refresh()
	check(s.chat.messages.size() == 80 and chat.history.size() == 80 and chat.history[0].text == "history 5", "server and client retain only the last eighty messages in order")
	chat.open_chat()
	check(chat.log_view.get_parsed_text().contains("history 5") and chat.log_view.get_parsed_text().contains("history 84"), "opening chat exposes full scrollback")
	chat.close_chat()
	check(not chat.log_view.get_parsed_text().contains("history 79") and chat.log_view.get_parsed_text().contains("history 84"), "closed chat shows only the last four messages")
	check(game.gameplay_hud.keyboard_help.action_for("Enter")[0] == "Chat" and game.gameplay_hud.keyboard_help.action_for("Z")[0] == "Quick chat", "H keyboard guide includes both new chat shortcuts")
	var previous_id: int = s.chat.sequence
	s.start_match()
	refresh()
	check(chat.history.is_empty() and not chat.visible, "cleared match history disappears from the HUD")
	s.action(1, "chat", "new match")
	refresh()
	check(s.chat.sequence > previous_id and chat.history.size() == 1, "clearing a match cannot reuse an already-seen message ID")
	var isolated := SimChat.new()
	check(isolated.messages.is_empty(), "chat history is not global across match instances")
	before = s.chat.messages.size()
	s.phase = "result"
	refresh()
	allow_send()
	s.action(1, "chat", "not playing")
	chat.update_layout()
	check(s.chat.messages.size() == before and not chat.visible, "result screen suppresses chat and rejects gameplay messages")
	game.back_to_menu("test complete")
	check(chat.history.is_empty() and not chat.captures_input() and not chat.release_pending, "leaving the match clears drafts, history and input state")
	print("CHAT %s: %d checks" % ["FAILED" if failed else "ALL OK", checks])
	game.queue_free()
	await get_tree().process_frame
	get_tree().quit(1 if failed else 0)
