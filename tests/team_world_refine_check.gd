extends Node

class TowerPreview extends BuildMenuUi:
	var target := Vector2.ZERO
	func build_spot() -> Vector2:
		return target

var checks := 0
var failed := false
var game: Main

func check(ok: bool, label: String) -> void:
	checks += 1
	if ok: print("ok ", label)
	else:
		failed = true
		push_error("FAIL: " + label)

func refresh(sim: GameSim) -> void:
	game.shown_p.clear()
	game.on_snap(sim.snapshot())

func capture(path: String) -> void:
	if DisplayServer.get_name() == "headless": return
	game.hud.queue_redraw()
	game.queue_redraw()
	await RenderingServer.frame_post_draw
	var img := get_viewport().get_texture().get_image()
	img.convert(Image.FORMAT_RGBA8)
	img.linear_to_srgb()
	img.save_png(path)

func _ready() -> void:
	game = Main.new()
	add_child(game)
	game.set_process(false)
	game.set_physics_process(false)
	game.start_local()
	var sim: GameSim = game.sim
	sim.bot_squad = preload("res://src/ai/bot-squad.gd").new()
	sim.add_player(2, "Scout", 0)
	sim.add_player(-1, "Healer 1", 1)
	sim.add_player(-2, "Healer 2", 1)
	sim.players[-1].bot = true
	sim.players[-2].bot = true
	sim.start_match()
	var p: Dictionary = sim.players[1]
	var scout: Dictionary = sim.players[2]
	var healer: Dictionary = sim.players[-1]
	var other: Dictionary = sim.players[-2]
	var preview := TowerPreview.new(game)
	preview.target = SimTowers.free_tower_spot(sim, 2)
	game.build_menu = preview
	p.pos = preview.target + Vector2(64, 0)
	p.inv = SimInventory.empty_slots(8)
	sim.set_count(p, "hammer", 1)
	game.local_pos = p.pos
	refresh(sim)
	preview.toggle_build()
	check(game.inventory.item_tex.has("wood") and game.inventory.item_tex.has("titanium") and preview.build_problem(game.snap.ps[1]) == "Materials", "tower materials use the workshop's icons and shortage state")
	game._process(0.016)
	game.cam.position = p.pos
	await capture("res://.tmp/tower-material-icons.png")
	preview.close_build()
	var origin := Vector2(0, 20 * GameSim.T)
	p.pos = origin
	scout.pos = origin + Vector2(8 * GameSim.T, 0)
	healer.pos = origin + Vector2(0, 12 * GameSim.T)
	other.pos = origin + Vector2(16 * GameSim.T, 12 * GameSim.T)
	game.local_pos = p.pos
	sim.phase = "night"
	refresh(sim)
	var scout_edge: Vector2 = scout.pos + Vector2(6.4 * GameSim.T, 0)
	check(game.enemy_visible_at(scout_edge, GameSim.GRUNT), "Scout shares the full 6.5-tile sight radius beyond the local player's vision")
	check(game.enemy_visible_at(healer.pos + Vector2(0, 4.9 * GameSim.T), GameSim.GRUNT), "bot teammates share their five-tile sight too")
	check(not game.enemy_visible_at(origin - Vector2(20 * GameSim.T, 20 * GameSim.T), GameSim.GRUNT), "ordinary enemies remain hidden outside every shared sight circle")
	scout.state = 2
	refresh(sim)
	check(not game.enemy_visible_at(scout_edge, GameSim.GRUNT), "dead teammates provide no night sight")
	scout.state = 1
	refresh(sim)
	check(game.enemy_visible_at(scout_edge, GameSim.GRUNT), "downed but living teammates retain shared sight")
	scout.state = 0
	check(game.enemy_visible_at(origin - Vector2(25 * GameSim.T, 20 * GameSim.T), GameSim.BOSS), "boss visibility stays global")
	var enemy = sim.spawn(GameSim.GRUNT, 0, 0.0)
	enemy.pos = scout.pos + Vector2(2 * GameSim.T, 0)
	refresh(sim)
	game._process(0.016)
	check(game.teammate_lights.size() == 4 and game.teammate_lights.filter(func(light): return light.enabled).size() == 3, "night lighting reuses a bounded pool for the other living crew")
	game.cam.zoom = Vector2.ONE
	game.cam.position = origin + Vector2(4 * GameSim.T, 0)
	await capture("res://.tmp/shared-night-sight.png")
	sim.enemies.clear()
	p.pos = origin
	p.hp = 20
	scout.pos = origin + Vector2(8 * GameSim.T, 0)
	healer.pos = origin + Vector2(0, GameSim.T)
	other.pos = origin + Vector2(0, -GameSim.T)
	for bot in [healer, other]:
		bot.inv = SimInventory.empty_slots(8)
		sim.set_count(bot, "healing_flask", 5)
		bot.item_cd = 0.0
		bot.bot_heal_ready_at = 0.0
		bot.tactical_think_at = 0.0
	for step in range(41):
		sim.clock = step * 0.1
		SimTacticalItems.tick_tactical_items(sim)
		Bots.use_tactical_items(sim, healer, null, INF)
		Bots.use_tactical_items(sim, other, null, INF)
	check(sim.count(healer, "healing_flask") + sim.count(other, "healing_flask") == 9 and p.hp > 20 and sim.tactical_areas.size() == 1, "two Healers spend only one flask on a continuously injured ally during the first four seconds")
	sim.clock = 5.1
	SimTacticalItems.tick_tactical_items(sim)
	Bots.use_tactical_items(sim, healer, null, INF)
	Bots.use_tactical_items(sim, other, null, INF)
	check(sim.count(healer, "healing_flask") + sim.count(other, "healing_flask") == 8, "Healer reassesses and throws one more flask after the five-second effect")
	var job := {"item": "healing_flask", "recipient": "ally", "target": 1}
	check(not sim.bot_squad._item_aim(sim, other, job).is_finite(), "model-directed healing also rejects a patient already covered by a healing area")
	scout.hp = 10
	other.pos = scout.pos + Vector2(GameSim.T, 0)
	check(sim.use_tactical_item(other, "healing_flask", scout.pos), "a second Healer can treat a separate uncovered patient")
	sim.tactical_areas.clear()
	p.poison_until = sim.clock + 10.0
	check(not SimTacticalItems.bot_ally_needs_heal(sim, p), "Healers do not waste a flask on poison-blocked healing")
	var choice: OptionButton = game.hud.get_node("PauseScreen/Box/DisplaySettings/FpsLimit")
	check(choice.item_count == 3 and [choice.get_item_id(0), choice.get_item_id(1), choice.get_item_id(2)] == [30, 45, 60], "Esc offers exactly 30, 45 and 60 FPS")
	var old_engine_limit := Engine.max_fps
	var cfg := ConfigFile.new()
	cfg.set_value("display", "max_fps", 120)
	cfg.save("res://.tmp/legacy-fps-check.cfg")
	var display := DisplaySettings.new()
	display.config_path = "res://.tmp/legacy-fps-check.cfg"
	display.load_preferences()
	check(display.max_fps == 60, "old 120-FPS preferences migrate to 60")
	display.set_fps_limit(45)
	display.set_fps_limit(90)
	check(display.max_fps == 45 and Engine.max_fps == 45, "removed FPS values cannot be selected programmatically")
	Engine.max_fps = old_engine_limit
	check(IslandMap.bridges.size() == 4, "the island has exactly four bridges")
	for river in range(IslandMap.rivers.size()):
		var bridges: Array = IslandMap.bridges.filter(func(bridge): return bridge[0] == river)
		check(bridges.size() == 2, "river %d has exactly two bridges" % river)
		for i in range(bridges.size()):
			var at: Vector2 = bridges[i][1]
			var target: Vector2 = IslandMap.river_fraction_point(IslandMap.rivers[river], float(i + 1) / 3.0)
			check(at.distance_to(target) < GameSim.T, "river %d bridge %d is within one tile of its arc-length third" % [river, i + 1])
	game.back_to_menu("")
	print("TEAM WORLD REFINE %s: %d checks" % ["FAILED" if failed else "ALL OK", checks])
	get_tree().quit(1 if failed else 0)
