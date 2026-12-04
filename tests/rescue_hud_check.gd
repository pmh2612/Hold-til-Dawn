extends Node

var failed := false
var checks := 0
var game: Main

func check(ok: bool, label: String) -> void:
	checks += 1
	if ok:
		print("ok ", label)
	else:
		failed = true
		push_error("FAIL: " + label)

func capture(path: String) -> void:
	game.on_snap(game.sim.snapshot())
	game._process(0.016)
	game.cam.position = game.local_pos
	game.queue_redraw()
	game.hud.queue_redraw()
	if DisplayServer.get_name() != "headless":
		await RenderingServer.frame_post_draw
		var picture := get_viewport().get_texture().get_image()
		picture.convert(Image.FORMAT_RGBA8)
		picture.linear_to_srgb()
		picture.save_png(path)

func _ready() -> void:
	game = Main.new()
	add_child(game)
	game.set_process(false)
	game.set_physics_process(false)
	game.start_local()
	game.sim.start_match()
	game.dev.dev_args(["--rescue-countdown"])
	var sim: GameSim = game.sim
	sim.ext = -1
	sim.t = 30
	var states := HudUi.rescue_pad_states(sim.snapshot())
	check(states[0].status == "WAIT" and states[0].seconds == 10, "clear pad waits before rescue begins")
	check(states[1].status == "BLOCKED" and states[2].status == "BLOCKED", "both occupied pads are identified before rescue")
	check(not HudUi.rescue_countdown_active(sim.snapshot()), "normal night timer does not start extraction")
	await capture("res://.tmp/rescue-hud-wait.png")
	sim.t = 0
	SimPhases.check_end(sim, 0.1)
	SimPhases.check_end(sim, 4)
	states = HudUi.rescue_pad_states(sim.snapshot())
	check(states[0].seconds == 6 and states[0].status == "CLEAR", "pad A follows the server countdown")
	check(states[1].seconds == 10 and states[2].seconds == 10, "blocked pads each retain their own ten seconds")
	# Release B later than A, while C stays blocked outside the local player's sight.
	sim.enemies = sim.enemies.filter(func(e): return Vector2(e.pos).distance_to(SimWorld.pad_pos(1)) >= GameSim.PAD_R)
	SimPhases.check_end(sim, 1.25)
	states = HudUi.rescue_pad_states(sim.snapshot())
	check(states[0].seconds == 5 and states[1].seconds == 9 and states[2].seconds == 10, "all three timers display independent remaining times")
	check(is_equal_approx(states[0].progress, 0.525) and is_equal_approx(states[1].progress, 0.125), "individual progress bars follow authoritative held times")
	check(states[2].status == "BLOCKED", "pad C blockers are reported outside local vision")
	await capture("res://.tmp/rescue-hud-all-pads.png")
	var blocker = SimEnemies.spawn_enemy(sim, GameSim.GRUNT, 0, 0, false, SimWorld.pad_pos(0))
	blocker.pos = SimWorld.pad_pos(0)
	SimPhases.check_end(sim, 0.25)
	states = HudUi.rescue_pad_states(sim.snapshot())
	check(states[0].status == "BLOCKED" and states[0].seconds == 10 and states[0].progress == 0, "entering A resets only A's timer")
	check(states[1].seconds == 9 and sim.pad_clear[1] == 1.5, "B continues counting when A becomes blocked")
	await capture("res://.tmp/rescue-hud-blocked.png")
	print("RESCUE HUD: ", checks, " checks; ", "FAILED" if failed else "ALL OK")
	get_tree().quit(1 if failed else 0)
