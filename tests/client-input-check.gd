extends SceneTree

var failures := 0

func check(ok: bool, label: String) -> void:
	print(("ok " if ok else "FAIL ") + label)
	if not ok:
		failures += 1

func _initialize() -> void:
	call_deferred("run")

func check_wall_prediction(game: Main, player) -> void:
	var worst := 0.0
	var worst_claim := 0.0
	var worst_case := ""
	var sim = game.sim
	var directions := [[KEY_W], [KEY_W, KEY_D], [KEY_D], [KEY_S, KEY_D], [KEY_S], [KEY_S, KEY_A], [KEY_A], [KEY_W, KEY_A]]
	var half: Vector2 = SimWorld.HALF
	for mode in ["day", "closed", "breach", "inside"]:
		sim.phase = "day" if mode == "day" else "night"
		sim.doors = [0.0, GameSim.DOOR_HP, GameSim.DOOR_HP] if mode == "breach" else [GameSim.DOOR_HP, GameSim.DOOR_HP, GameSim.DOOR_HP]
		player.inside = mode == "inside"
		game.on_snap(sim.snapshot())
		for side in [-1, 1]:
			for wall in range(4):
				for tangent in [-180, -160, -120, -50, 0, 50, 120, 160, 180]:
					var start: Vector2
					if wall < 2:
						start = Vector2(tangent, (-1 if wall == 0 else 1) * (half.y + side * 30))
					else:
						start = Vector2((-1 if wall == 2 else 1) * (half.x + side * 30), tangent)
					start = SimWorld.move_actor(sim, start, start, Main.BODY_R)
					start = SimWorld.move_actor(sim, start, start, Main.BODY_R)
					for direction in directions:
						player.pos = start
						game.local_pos = start
						for code in direction:
							var key := InputEventKey.new()
							key.physical_keycode = code
							key.pressed = true
							Input.parse_input_event(key)
						Input.flush_buffered_events()
						game.sim = null
						for frame in range(12):
							player.move_credit = 10000.0
							game.send_acc = 0.0
							var previous: Vector2 = player.pos
							var direction_vector := Vector2(float(KEY_D in direction) - float(KEY_A in direction), float(KEY_S in direction) - float(KEY_W in direction)).normalized()
							sim.input(1, player.pos + direction_vector * GameSim.SPEED * 0.05, 0.0, false, false, false, player.tp)
							game.move(0.05)
							var error: float = game.local_pos.distance_to(player.pos)
							if error > worst:
								worst = error
								worst_case = "%s %s wall=%d tangent=%d direction=%s frame=%d client=%s server=%s" % [mode, side, wall, tangent, direction, frame, game.local_pos, player.pos]
							var expected: Vector2 = player.pos
							player.pos = previous
							player.move_credit = 10000.0
							sim.input(1, game.local_pos, 0.0, false, false, false, player.tp)
							worst_claim = maxf(worst_claim, game.local_pos.distance_to(player.pos))
							player.pos = expected
						for code in direction:
							var key := InputEventKey.new()
							key.physical_keycode = code
							key.pressed = false
							Input.parse_input_event(key)
						Input.flush_buffered_events()
						game.sim = sim
	print("wall prediction worst error: %.4f px %s" % [worst, worst_case])
	check(worst < 0.05, "client and simulation agree along base walls within 0.05 px")
	print("wall claimed-position worst error: %.4f px" % worst_claim)
	check(worst_claim < 1.0, "server accepts predicted wall positions within 1 px")

func run() -> void:
	var game := Main.new()
	root.add_child(game)
	while game.initializing:
		await process_frame
	game.set_process(false)
	game.set_physics_process(false)
	game.set_process_unhandled_input(false)
	check(not game.result_without_winner(), "empty snapshot has no result")
	game.start_local()
	game.sim.start_match()
	game.on_snap(game.sim.snapshot())
	game.front.hide()
	check(DisplayServer.window_get_size() == Vector2i.ZERO, "headless window has zero size")
	game._process(0.016)
	check(game.cam.position.is_finite() and game.cam.zoom.is_finite(), "camera remains finite with a zero-size window")
	var player = game.sim.players[1]
	for result in ["won", "lost", "no_winner", [true, "", 1], [false, "", 1], null]:
		game.snap.ph = "result"
		game.snap.result = result
		check(game.result_without_winner() == (Sound.result_outcome(result) == ""), "neutral result agrees with audio for %s" % str(result))
	game.snap.ph = "day"
	game.snap.result = "no_winner"
	check(not game.result_without_winner(), "neutral verdict outside results does not show result banner")
	game.local_tp = player.tp
	game.local_pos = player.pos
	root.size = Vector2i(960, 540)
	await process_frame
	game.set_process_unhandled_input(true)
	game.gameplay_hud.help_open = true
	var help_scale: float = minf((game.hud.size.x - 24) / KeyboardHelpUi.SIZE.x, (game.hud.size.y - 24) / KeyboardHelpUi.SIZE.y)
	var help_origin: Vector2 = (Vector2(game.hud.size) - KeyboardHelpUi.SIZE * help_scale) * 0.5
	var close_pos: Vector2 = help_origin + game.gameplay_hud.keyboard_help.help_close_button_local().get_center() * help_scale
	# Headless mouse coordinates stay at zero, so place the button under the pointer.
	game.hud.position = -close_pos
	var mouse_pos := Vector2.ZERO
	root.warp_mouse(mouse_pos)
	var motion := InputEventMouseMotion.new()
	motion.position = mouse_pos
	root.push_input(motion)
	Input.flush_buffered_events()
	var click := InputEventMouseButton.new()
	click.button_index = MOUSE_BUTTON_LEFT
	click.position = mouse_pos
	click.pressed = true
	Input.parse_input_event(click)
	Input.flush_buffered_events()
	check(not game.gameplay_hud.help_open, "clicking help X closes the panel")
	game.move(0.06)
	check(not player.atk, "panel press cannot attack after closing")
	click = click.duplicate()
	click.pressed = false
	Input.parse_input_event(click)
	Input.flush_buffered_events()
	game.hud.position = Vector2.ZERO
	game.minimap.map_big = true
	click = click.duplicate()
	click.pressed = true
	click.position = Vector2(10, 10)
	root.warp_mouse(click.position)
	Input.parse_input_event(click)
	Input.flush_buffered_events()
	check(game.minimap.map_big and not game.panel_click_held, "world press reaches input with large map open")
	game.move(0.06)
	check(player.atk, "fresh world press attacks with large map open")
	click = click.duplicate()
	click.pressed = false
	Input.parse_input_event(click)
	Input.flush_buffered_events()
	game.set_process_unhandled_input(false)
	game.minimap.map_big = false
	game.sim.world.static_solids = []
	game.sim.world.rebuild([], [])
	var key := InputEventKey.new()
	key.physical_keycode = KEY_S
	key.pressed = true
	Input.parse_input_event(key)
	Input.flush_buffered_events()
	var bridge: Vector2 = IslandMap.bridges[0][1]
	var matched := true
	for x in range(-80, 81, 10):
		for y in range(-60, 61, 5):
			var start := bridge + Vector2(x, y)
			if not IslandMap.on_land(start, Main.BODY_R):
				continue
			var destination := start + Vector2.DOWN * GameSim.SPEED * 0.05
			game.local_pos = start
			var expected: Vector2 = SimWorld.move_actor(game.sim, start, destination, Main.BODY_R)
			game.move(0.05)
			if not game.local_pos.is_equal_approx(expected):
				matched = false
	check(matched, "client prediction matches simulation at bridge rail")
	key = key.duplicate()
	key.pressed = false
	Input.parse_input_event(key)
	Input.flush_buffered_events()
	check_wall_prediction(game, player)
	game.queue_free()
	await process_frame
	quit(1 if failures else 0)
