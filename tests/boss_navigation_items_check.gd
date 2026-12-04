extends Node

var failed := false
var checks := 0
var sim: GameSim

func check(ok: bool, label: String) -> void:
	checks += 1
	if not ok:
		failed = true
		push_error("FAIL: " + label)
	else:
		print("ok ", label)

func _ready() -> void:
	await get_tree().process_frame
	sim = GameSim.new()
	sim.add_player(1, "Engineer", 2)
	sim.add_player(2, "Scout", 0)
	sim.start_match()
	sim.phase = "night"
	sim.k = 2
	sim.t = 480
	sim.next_wave = INF
	var p = sim.players[1]
	sim.players[2].state = 2
	for bridge in range(IslandMap.bridges.size()):
		var c: Vector2 = IslandMap.bridges[bridge][1]
		for kind in range(7):
			for sign_ in [-1, 1]:
				sim.enemies.clear()
				var start := c + Vector2(sign_ * (IslandMap.BRIDGE_HALF_LEN + 48), -48)
				# Keep the player far enough beyond the deck that melee arrival cannot stop
				# the boss on the far abutment before its body has left the bridge.
				var goal := c - Vector2(sign_ * (IslandMap.BRIDGE_HALF_LEN + 80), 0)
				p.pos = sim.world.resolve_fast(goal, 0.4 * GameSim.T)
				p.state = 0
				p.inside = false
				var e = SimEnemies.spawn_enemy(sim, GameSim.GRUNT, 0, 0, false, start)
				SimBosses.setup_boss(sim, e, kind)
				e.pos = sim.world.resolve_fast(start, e.r)
				e.special_cd = INF
				e.sig_cd = INF
				e.blow_cd = INF
				for frame in range(500):
					sim.clock += 0.05
					sim.tick_enemies(0.05)
					if sign_ * (e.pos.x - c.x) < -(IslandMap.BRIDGE_HALF_LEN + 8): break
				check(sign_ * (e.pos.x - c.x) < -(IslandMap.BRIDGE_HALF_LEN + 8), "boss %d navigates bridge %d direction %d (end %s)" % [kind, bridge, sign_, e.pos / 32])
		await get_tree().process_frame
	# Full-radius spawn placement is checked without moving it after creation.
	var quadrants := {}
	for door in range(3):
		for kind in range(7):
			sim.enemies.clear()
			sim.active = [door]
			sim.boss_plan = [kind, kind]
			SimEnemies.spawn_boss(sim)
			var e = sim.boss()
			check(e != null and absf(Vector2(e.pos).distance_to(GameSim.DOOR_POS[door]) / 32 - 35.0) < 0.01 and IslandMap.on_land(e.pos, e.r) and Vector2(sim.world.resolve_fast(e.pos, e.r)).distance_to(e.pos) < 0.01, "boss %d spawns safely 35 tiles around door %d" % [kind, door])
			if e != null:
				quadrants[int(fposmod((e.pos - GameSim.DOOR_POS[door]).angle(), TAU) / (PI / 2))] = true
	check(quadrants.size() == 4, "boss spawn uses all directions")
	check_shared_sight()
	check_items()
	check_extraction()
	print("BOSS NAVIGATION / ITEMS: ", checks, " checks; ", "FAILED" if failed else "ALL OK")
	get_tree().quit(1 if failed else 0)

func check_shared_sight() -> void:
	sim.enemies.clear()
	var bot = sim.players[1]
	var scout = sim.players[2]
	scout.state = 0
	bot.state = 0
	bot.pos = Vector2(0, 20 * 32)
	scout.pos = bot.pos + Vector2(6 * 32, 0)
	var e = SimEnemies.spawn_enemy(sim, GameSim.GRUNT, 0, 0, false, bot.pos + Vector2(7 * 32, 0))
	e.pos = bot.pos + Vector2(7 * 32, 0)
	check(Bots.foe(sim, bot, bot.pos) == e, "Engineer acquires foe seen only by teammate Scout")
	var squad = preload("res://src/ai/bot-squad.gd").new()
	check(squad._near_foe(sim, bot) == e, "squad AI shares the same target visibility")
	scout.state = 2
	check(Bots.foe(sim, bot, bot.pos) == null, "dead teammates reveal no ordinary enemies")
	scout.state = 1
	check(Bots.foe(sim, bot, bot.pos) == e, "downed teammates share sight like the HUD")
	scout.state = 0
	scout.pos = bot.pos + Vector2(30 * 32, 0)
	check(Bots.foe(sim, bot, bot.pos) == null, "AI cannot detect an unseen ordinary enemy")
	scout.state = 2

func check_items() -> void:
	var p = sim.players[1]
	sim.enemies.clear()
	p.state = 0
	p.hp = p.maxhp
	p.invuln = 0
	p.haste_until = 0
	p.pos = Vector2(0, 20 * 32)
	sim.set_count(p, "haste_tonic", 1)
	check(sim.use_tactical_item(p, "haste_tonic", p.pos), "consume haste tonic")
	var hp: float = p.hp
	SimPlayers.hurt(sim, p, 500)
	check(p.hp == hp and p.state == 0, "haste blocks direct damage")
	p.poison_until = sim.clock + 10
	p.poison_next = sim.clock
	p.poison_dmg = 5
	SimPlayers.tick_poison(sim, p)
	check(p.hp == hp and p.poison_next > sim.clock, "haste blocks existing poison without delayed damage backlog")
	sim.clock = p.haste_until
	SimPlayers.hurt(sim, p, 10)
	check(p.hp == hp - 10, "damage returns at haste expiry")
	SimPlayers.clear_poison(p)
	var e = SimEnemies.spawn_enemy(sim, GameSim.GRUNT, 0, 0, false, p.pos + Vector2(32, 0))
	e.hp = 1000
	e.maxhp = 1000
	p.item_cd = 0
	sim.set_count(p, "poison_flask", 1)
	check(sim.use_tactical_item(p, "poison_flask", p.pos), "throw poison flask")
	sim.clock += 0.5
	SimTacticalItems.tick_tactical_items(sim)
	check(e.hp == 982 and is_equal_approx(SimEnemies.movement_speed(sim, e), float(e.spd) * 0.5), "poison deals 18 per pulse and halves running speed")
	e.cd = 2.0
	var cooldown: float = e.cd
	sim.tick_enemies(0.1)
	check(absf(float(e.cd) - (cooldown - 0.1)) < 0.001, "slow leaves attack cooldown running at normal speed")
	sim.clock += SimTacticalItems.POISON_SLOW + 0.01
	check(is_equal_approx(SimEnemies.movement_speed(sim, e), float(e.spd)), "poison slow expires after leaving cloud")

func check_extraction() -> void:
	sim.players[1].hp = sim.players[1].maxhp
	sim.players[1].state = 0
	sim.k = 5
	sim.phase = "night"
	sim.t = 0
	sim.elapsed = 480
	sim.ext = -1
	sim.night_quota = 0
	sim.radio_built = true
	sim.rescue_components = [1, 1, 1]
	sim.radio_parts_placed = [1, 1, 1]
	sim.enemies.clear()
	SimPhases.check_end(sim, 0.1)
	check(sim.phase == "night" and sim.ext == 60 and sim.pad_clear == [0.0, 0.0, 0.0], "eight-minute ending starts countdown rather than winning immediately")
	for i in [1, 2]:
		var e = SimEnemies.spawn_enemy(sim, GameSim.GRUNT, i, 0, false, SimWorld.pad_pos(i))
		e.pos = SimWorld.pad_pos(i)
	SimPhases.check_end(sim, 4.0)
	var pad_states := HudUi.rescue_pad_states(sim.snapshot())
	check(sim.pad_clear[0] == 4 and pad_states[0].seconds == 6 and pad_states[1].status == "BLOCKED" and pad_states[2].status == "BLOCKED", "HUD shows all three pad timers and blockers")
	var blocker = SimEnemies.spawn_enemy(sim, GameSim.GRUNT, 0, 0, false, SimWorld.pad_pos(0))
	blocker.pos = SimWorld.pad_pos(0)
	SimPhases.check_end(sim, 0.1)
	check(sim.pad_clear[0] == 0, "enemy entering landing pad resets its countdown")
	sim.enemies.erase(blocker)
	SimPhases.check_end(sim, 9.95)
	check(sim.phase == "night", "extraction still waits at 9.95 seconds")
	SimPhases.check_end(sim, 0.05)
	check(sim.phase == "result" and sim.result[0], "extraction succeeds after ten uninterrupted seconds")
