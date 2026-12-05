extends SceneTree

func _initialize() -> void:
	call_deferred("run")

func run() -> void:
	root.size = Vector2i(960, 540)
	var game := Main.new()
	root.add_child(game)
	while game.initializing: await process_frame
	var ui = game.front_end
	game._set_notice("Example notice line one\nExample notice line two")
	await process_frame
	await process_frame
	assert(game.menu_panel.get_global_rect().end.y <= 540 and game.status.get_global_rect().end.y <= 540)
	ui.name_edit.text = "Title name"
	ui.play_btn.pressed.emit()
	await process_frame
	await process_frame
	assert(game.directory_open and ui.browser_panel.visible and not game.menu_panel.visible)
	assert(ui.browser_name.text == "Title name")
	ui.browser_name.text = "Browser name"
	ui.browser_name.text_changed.emit(ui.browser_name.text)
	assert(ui.get_player_name() == "Browser name")
	ui.pickers[1].buttons[0].pressed.emit()
	assert(game.role_opt.selected == 0 and ui.pickers[0].buttons[0].button_pressed)
	ui.pickers[0].buttons[1].pressed.emit()
	assert(game.role_opt.selected == 1 and ui.pickers[1].buttons[1].button_pressed)
	var compact = ui.create_role_picker(game.role_opt, true)
	ui.browser_panel.add_child(compact)
	ui.pickers.back().buttons[2].pressed.emit()
	assert(game.role_opt.selected == 2 and ui.pickers[0].buttons[2].button_pressed)
	var rooms := {}
	var states = ["waiting", "waiting", "playing", "waiting", "timeout", "result", "recovering"]
	for i in 7:
		var joinable = i == 1 or i == 3
		rooms[str(i)] = {"name": "Room %d" % i, "humans": i % 5, "mode": i % 3, "state": states[i], "available": 1 if joinable else 0, "joinable": joinable}
	game.directory.rooms = rooms
	game.directory.state = Main.LobbyClient.State.ONLINE
	ui.directory_ui()
	assert(ui.room_rows.size() >= 7)
	assert(ui.room_rows.slice(0, 7).map(func(row): return row.id) == ["1", "3", "0", "2", "4", "5", "6"])
	for i in 7:
		assert(ui.room_rows[i].panel.visible and ui.room_rows[i].join.disabled == (i >= 2))
	await process_frame
	await process_frame
	assert(ui.browser_panel.get_global_rect().end.y <= 540)
	assert(ui.connection_label.text.contains("7 rooms"))
	assert(ui.cancel_btn.text == "<  BACK")
	game.connection = Main.Connection.RESERVING
	ui.directory_ui()
	assert(ui.cancel_btn.text == "CANCEL JOIN")
	ui.cancel_btn.pressed.emit()
	await process_frame
	await process_frame
	assert(game.directory_open and ui.browser_panel.visible and not game.menu_panel.visible and game.notice == "Join cancelled")
	assert(ui.cancel_btn.text == "<  BACK")
	ui.cancel_btn.pressed.emit()
	await process_frame
	await process_frame
	assert(not game.directory_open and game.menu_panel.visible and not ui.browser_panel.visible)
	game.queue_free()
	await process_frame
	print("ROOM BROWSER: title fits, shared role and callsign, stable room order, join cancellation, and Back passed")
	quit()
