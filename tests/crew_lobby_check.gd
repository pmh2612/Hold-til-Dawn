extends SceneTree

var checks := 0
var failed := false
var game: Main
var ui: FrontEndUi
var shot_dir := "res://.tmp/crew-lobby"

func check(ok: bool, label: String) -> void:
	checks += 1
	if ok:
		print("ok ", label)
	else:
		failed = true
		push_error("FAIL: " + label)

func _initialize() -> void:
	call_deferred("run")

func present() -> void:
	ui.lobby_ui()
	game.menu_panel.hide()
	ui.browser_panel.hide()
	game.lobby_panel.show()
	game.front.show()
	ui.layout_frontend()

func settle() -> void:
	await process_frame
	await process_frame
	ui.layout_frontend()
	await process_frame
	check(game.lobby_panel.get_global_rect().end.y <= 540, "lobby fits the 960x540 viewport")

func capture(file: String) -> void:
	if DisplayServer.get_name() == "headless":
		return
	DirAccess.make_dir_recursive_absolute(shot_dir)
	await RenderingServer.frame_post_draw
	var picture := root.get_texture().get_image()
	picture.convert(Image.FORMAT_RGBA8)
	picture.linear_to_srgb()
	var path := shot_dir.path_join(file + ".png")
	print("capture ", file, ": ", ui.lobby_title.text, ", ", game.snap.ps.size(), " crew, solo=", game.solo)
	check(picture.save_png(path) == OK, "rendered " + file)

func run() -> void:
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--lobby-shots="):
			shot_dir = arg.trim_prefix("--lobby-shots=")
	root.size = Vector2i(960, 540)
	game = Main.new()
	root.add_child(game)
	while game.initializing:
		await process_frame
	game.set_process(false)
	game.set_physics_process(false)
	ui = game.front_end
	game.my_id = 2
	game.connection = Main.Connection.CREW
	game.snap = {
		"ph": "lobby", "leader": 1, "mode": 1, "msg": "Room messages appear here.",
		"ps": {1: ["Mira", 0], 2: ["Player42", 2], 3: ["Tam", 1]},
		"room": {"name": "NIGHT SHIFT", "ready": [1, 3], "bots": [], "development": false},
	}
	present()
	check(ui.lobby_title.text == "NIGHT SHIFT" and ui.lobby_count.text == "3 / 5 CREW", "managed snapshot supplies the room header")
	check(not ui.start_btn.visible and ui.ready_btn.visible and ui.ready_btn.text == "MARK READY", "non-leader primary action is Mark Ready")
	var primary := ui.ready_btn.get_theme_stylebox("normal") as StyleBoxFlat
	check(primary != null and primary.bg_color == Color("D9A94A"), "Mark Ready uses the gold primary treatment")
	check(ui.ready_check.text.contains("1 player still needs to mark Ready."), "checklist names the missing Ready human")
	check(ui.engineer_check.text == "✓  Engineer in the crew", "Engineer checklist line is met")
	check(ui.ready_count.text == "2 OF 3 READY", "managed roster shows aggregate readiness")
	check(ui.roster[0].leader.visible and ui.roster[1].you.visible, "roster separates Leader and You tags")
	check(ui.roster[0].badge.text == "✓ READY" and ui.roster[1].badge.text == "NOT READY", "roster uses Ready and Not Ready state blocks")
	var lobby_pickers := ui.pickers.filter(func(picker): return picker.option == ui.lobby_role)
	check(lobby_pickers.size() == 1 and lobby_pickers[0].buttons[2].button_pressed and ui.lobby_role_heading.text == "DEFENCE", "compact role cards and perk follow the snapshot")
	check(ui.mode_buttons[1].button_pressed and ui.mode_buttons.all(func(button): return button.disabled), "difficulty reflects Medium and is locked for a non-leader")
	await settle()
	for card: Button in lobby_pickers[0].buttons:
		var role_name := card.find_children("*", "Label", true, false)[0] as Label
		var name_center := role_name.get_global_rect().get_center().x
		var card_center := card.get_global_rect().get_center().x
		check(role_name.horizontal_alignment == HORIZONTAL_ALIGNMENT_CENTER and is_equal_approx(name_center, card_center), "%s name is centered in its role card" % role_name.text)
	await capture("crew-member")

	game.my_id = 1
	game.snap.ps[2][1] = 0
	game.snap.room.ready = [1]
	present()
	check(ui.start_btn.visible and ui.start_btn.disabled and not ui.ready_btn.disabled, "leader keeps Start and a separate Ready toggle")
	check(ui.engineer_check.text.contains("An Engineer is required to start."), "missing Engineer leaves its checklist line unmet")
	check(ui.ready_check.text.contains("2 players still need to mark Ready."), "leader sees the remaining Ready checklist independently")
	game.snap.room.ready = [1, 2, 3]
	ui.lobby_ui()
	check(ui.start_btn.disabled, "Ready crew cannot start without an Engineer")
	game.snap.ps[2][1] = 2
	ui.lobby_ui()
	check(not ui.start_btn.disabled, "leader Start enables when every checklist condition passes")
	game.snap = {
		"ph": "lobby", "leader": 1, "mode": 2, "msg": "Development room",
		"ps": {1: ["Mira", 2], 2: ["Player42", 0], -1: ["Bot Healer 1", 1]},
		"room": {"name": "TEST CREW", "ready": [1], "bots": [-1], "development": true},
	}
	present()
	check(ui.roster[2].badge.text == "BOT" and ui.bot_row.visible, "development room shows its bot and bot controls")
	check(ui.start_btn.text == "DEVELOPMENT START  >" and not ui.start_btn.disabled, "development bot exception permits one Ready human")
	check(ui.ready_check.text.contains("Development start"), "checklist explains the development Ready exception")
	check(ui.mode_buttons[2].button_pressed and ui.mode_buttons.all(func(button): return not button.disabled), "leader can change the snapshot-selected difficulty")
	await settle()
	await capture("crew-leader")

	game.solo = false
	game.my_id = 2
	game.connection = Main.Connection.ADMITTED
	game.snap = {"ph": "lobby", "leader": 1, "mode": 0, "msg": "", "ps": {1: ["Mira", 0], 2: ["Player42", 2]}}
	present()
	check(ui.lobby_title.text == "CREW" and not ui.ready_check.visible and not ui.ready_btn.visible, "direct room omits managed-only room name and Ready controls")
	check(ui.roster[0].badge.text == "CREW" and ui.roster[1].badge.text == "CREW", "direct roster does not invent readiness")

	game.my_id = 99
	game.connection = Main.Connection.CREW
	game.snap.room = {"name": "FULL CREW", "ready": [1], "bots": [], "development": false}
	present()
	check(ui.access_check.visible and ui.access_check.text == "Lobby full or match running. Rejoin later.", "unseated player keeps the full or rejoin warning")
	check(ui.ready_btn.disabled and lobby_pickers[0].buttons.all(func(button): return button.disabled), "unseated player cannot use Ready or lobby role cards")

	game.solo = true
	game.my_id = 1
	game.connection = Main.Connection.DIRECTORY
	game.snap = {"ph": "lobby", "leader": 1, "mode": 2, "msg": "", "ps": {1: ["Mira", 2], -1: ["Bot Scout 1", 0]}}
	present()
	check(ui.roster[1].solo_role.visible and ui.roster[1].solo_role.selected == 1, "solo bot slot keeps its role selector")
	check(ui.roster.all(func(row): return not row.state.visible) and not ui.ready_btn.visible, "solo has no Ready state blocks or toggle")
	check(ui.start_btn.visible and not ui.start_btn.disabled and not ui.bot_row.visible, "solo leader starts without online bot controls")
	check(ui.mode_buttons[2].button_pressed and ui.mode_buttons.all(func(button): return not button.disabled), "solo difficulty segments remain editable")
	await settle()
	await capture("crew-solo")
	game.queue_free()
	await process_frame
	print("CREW LOBBY: ", checks, " checks; ", "FAILED" if failed else "ALL OK")
	quit(1 if failed else 0)
