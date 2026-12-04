extends SceneTree

var failures := 0

func check(ok: bool, label: String) -> void:
	print(("ok " if ok else "FAIL ") + label)
	if not ok:
		failures += 1

func _initialize() -> void:
	call_deferred("run")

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
	game.gameplay_hud.help_open = true
	var click := InputEventMouseButton.new()
	click.button_index = MOUSE_BUTTON_LEFT
	click.pressed = true
	Input.parse_input_event(click)
	Input.flush_buffered_events()
	game._unhandled_input(click)
	game.gameplay_hud.help_open = false
	game.move(0.06)
	check(not player.atk, "panel press cannot attack after closing")
	click = click.duplicate()
	click.pressed = false
	Input.parse_input_event(click)
	Input.flush_buffered_events()
	game._unhandled_input(click)
	click = click.duplicate()
	click.pressed = true
	Input.parse_input_event(click)
	Input.flush_buffered_events()
	game.minimap.map_big = true
	game.move(0.06)
	check(player.atk, "fresh world press attacks with large map open")
	click = click.duplicate()
	click.pressed = false
	Input.parse_input_event(click)
	Input.flush_buffered_events()
	game._unhandled_input(click)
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
	game.queue_free()
	await process_frame
	quit(1 if failures else 0)
