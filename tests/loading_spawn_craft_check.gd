extends Node

class DirectoryStub extends "res://multiplayer/lobby-client.gd":
	var requested := ""
	var cancelled_request := false
	func request(room_id: String, _player_name: String, _role: int) -> bool:
		requested = room_id
		return true
	func cancel_request() -> void:
		cancelled_request = true

var game: Main
var checks := 0
var failed := false

func check(ok: bool, label: String) -> void:
	checks += 1
	if ok: print("ok ", label)
	else:
		failed = true
		push_error("FAIL: " + label)

func capture(path: String) -> void:
	await RenderingServer.frame_post_draw
	var img := get_viewport().get_texture().get_image()
	img.convert(Image.FORMAT_RGBA8)
	img.linear_to_srgb()
	img.save_png(path)

func _ready() -> void:
	get_tree().create_timer(220).timeout.connect(func(): push_error("FAIL: loading deadline"); get_tree().quit(1))
	game = Main.new()
	game.animated_loading = true
	add_child(game)
	var has_display := DisplayServer.get_name() != "headless"
	if has_display:
		check(game.initializing and game.loading.active, "loading is visible before island preparation")
		while game.initializing and game.loading.animation_frames < 8: await get_tree().process_frame
		await capture("res://.tmp/island-loading.png")
		while game.initializing or game.loading.active: await get_tree().process_frame
		check(game.geometry != null and game.loading.animation_frames >= 8 and game.preparation_thread == null, "loading keeps animating while the background island and assets load")
	game.set_physics_process(false)
	game.start_solo()
	game.act("start")
	if has_display:
		check(game.preparing_match and game.loading.active and game.snap.ph == "lobby", "match preparation keeps the lobby snapshot behind a loading screen")
		game.act("role", 0)
	while game.preparing_match: await get_tree().process_frame
	if has_display:
		while game.loading.active: await get_tree().process_frame
	else:
		game._on_snap(GameSim.snapshot_for(game.sim.snapshot(), game.my_id))
	game.set_process(false)
	check(game.sim.phase == "day" and game.snap.ph == "day" and game.sim.players[1].role == 2, "prepared match enters gameplay and ignores controls while loading" if has_display else "match enters gameplay with the selected role")
	if has_display: check(game.loading.animation_frames >= 2, "match loading renders multiple animated frames")
	var sim: GameSim = game.sim
	var p: Dictionary = sim.players[1]
	p.pos = GameSim.WORKBENCH_POS + Vector2(0, 20)
	p.inv = SimInventory.empty_slots(8)
	sim.set_count(p, "wood", 2)
	sim.set_count(p, "stone", 2)
	var key: int = GameSim.recipe_idx("chest_key")
	check(not sim.can_craft(p, key, false), "old two-wood/two-stone key cost is insufficient")
	sim.set_count(p, "wood", 10)
	sim.set_count(p, "stone", 10)
	check(sim.can_craft(p, key, false), "ten wood and ten stone afford a reusable key")
	sim.craft(p, key)
	sim.tick_craft(p, 3.0)
	check(sim.count(p, "chest_key") == 1 and sim.count(p, "wood") == 0 and sim.count(p, "stone") == 0, "craft completion spends the full new key cost")
	check(GameSim.RECIPES[GameSim.recipe_idx("hammer")][1] == {"wood": 10, "stone": 6} and GameSim.RECIPES[GameSim.recipe_idx("bow")][1] == {"wood": 18, "stone": 12}, "entry weapons cost more without changing their unlocks")
	check(GameSim.RECIPES[GameSim.recipe_idx("light_armour")][1] == {"wood": 12} and GameSim.RECIPES[GameSim.recipe_idx("stone_armour")][1] == {"wood": 10, "stone": 10}, "wood and stone armour use the configured costs")
	check(GameSim.RECIPES[GameSim.recipe_idx("revive")][1] == {"herb": 6, "titanium": 6} and GameSim.RECIPES[GameSim.recipe_idx("cargo_frame")][1] == {"wood": 18, "stone": 10, "titanium": 4}, "equipment costs also increase")
	sim.rng.seed = 42
	for door in range(3):
		var quadrants := [false, false, false, false]
		var valid := true
		for i in range(192):
			var at: Vector2 = SimEnemies.night_spawn_position(sim, door, GameSim.WRECKER)
			if not at.is_finite():
				valid = false
				continue
			var delta: Vector2 = at - Vector2(GameSim.DOOR_POS[door])
			var distance: float = delta.length() / GameSim.T
			valid = valid and distance >= 25.0 and distance <= 35.0 and IslandMap.on_land(at, 24.0)
			valid = valid and Vector2(sim.world.resolve_fast(at, 0.625 * GameSim.T)).distance_squared_to(at) < 0.01
			quadrants[clampi(int(fposmod(delta.angle(), TAU) / (PI * 0.5)), 0, 3)] = true
		check(valid and quadrants.all(func(value): return value), "door %s spawns on dry, clear ground 25-35 tiles away in all four quadrants" % GameSim.DOOR_NAMES[door])
	sim.k = 3
	sim.night()
	sim.boss_spawned = true
	sim.active = [0, 1, 2]
	sim.next_wave = INF
	sim.spawn_wave()
	var bounded := true
	for i in range(120):
		sim.elapsed = i * 0.5
		var before: int = sim.enemies.size()
		SimNightSpawns.tick_pending_night_spawn(sim)
		bounded = bounded and sim.enemies.size() - before <= 1
	check(bounded and not sim.enemies.is_empty() and sim.enemies.all(func(e): var d: float = Vector2(e.pos).distance_to(GameSim.DOOR_POS[e.door]); return (d >= 25.0 * GameSim.T and d <= 35.0 * GameSim.T) or (d >= SimNightSpawns.TOPUP_MIN and d <= SimNightSpawns.TOPUP_MAX)), "real night waves use the ring and never catch up with a multi-spawn burst")
	game.back_to_menu("")
	var directory := DirectoryStub.new()
	game.directory = directory
	game.directory_open = true
	game._request_room()
	if has_display:
		check(game.loading.active and game.loading.heading == "CREATING ROOM" and game.loading.cancel_button.visible, "room creation shows cancellable loading")
		await get_tree().create_timer(0.15).timeout
		check(game.loading.animation_frames >= 2, "room loading animates while waiting for the server")
		game.loading.cancel_button.pressed.emit()
		check(not game.loading.active and directory.cancelled_request and game.connection == game.Connection.DIRECTORY, "Cancel clears loading and cancels the reservation")
	else:
		game.back_to_menu("")
		check(directory.cancelled_request and game.connection == game.Connection.DIRECTORY, "leaving cancels the reservation")
	game._request_room("test-room")
	if has_display:
		check(game.loading.heading == "JOINING ROOM" and directory.requested == "test-room", "joining a room uses its own loading state")
	else:
		check(directory.requested == "test-room", "joining requests the selected room")
	game._reservation_rejected("full")
	if has_display:
		check(not game.loading.active and game.notice == "Room full", "a rejected room returns from loading with its error")
	else:
		check(game.notice == "Room full", "a rejected room reports its error")
	game._request_room("test-room")
	game.my_id = 1
	sim.phase = "lobby"
	game._on_snap(GameSim.snapshot_for(sim.snapshot(), 1))
	if has_display:
		check(game.loading.active, "successful admission waits for a rendered crew frame before dismissing loading")
		while game.loading.active: await get_tree().process_frame
	check(game.snap.ph == "lobby", "admission loading ends on the crew lobby")
	sim.phase = "day"
	game._on_snap(GameSim.snapshot_for(sim.snapshot(), 1))
	if has_display:
		check(game.loading.active and game.loading.heading == "ENTERING ISLAND", "remote match start also shows loading to non-leaders")
		while game.loading.active: await get_tree().process_frame
	check(game.snap.ph == "day", "online entry loading ends after the first gameplay frame")
	game.back_to_menu("")
	print("LOADING SPAWN CRAFT %s: %d checks" % ["FAILED" if failed else "ALL OK", checks])
	get_tree().quit(1 if failed else 0)
