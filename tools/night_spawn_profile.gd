class_name NightSpawnProfile
extends Node
# Reproducible CPU sample, independent of drawing/GPU load. Run with -- --night=1 or --night=5.
# Add --engaged to keep the players in front of the attacked doors, walking, instead of parked far away.
# The engaged mode also holds the scene constant: before the timed loop it fills the field to the
# night's alive cap with quota enemies of the night's unlocked kinds, 8 to 12 tiles outside the
# attacked doors, and silences the wave director, so every run times the same number of enemies and
# births prints 0. Enemy and player HP are restored every step, so the count stays at the cap.

func _ready() -> void:
	# try (GDScript has no exceptions; the body runs unguarded)
	var night: int = 1
	var engaged: bool = OS.get_cmdline_user_args().find("--engaged") >= 0
	var every_frame: bool = OS.get_cmdline_user_args().find("--every-frame") >= 0
	var hz: int = 60
	var steps: int = 1800
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--night="):
			night = arg.substr(8).to_int()
	var sim = GameSim.new()
	for i in range(1, 4):
		sim.add_player(i, "Profile", i - 1)
	sim.rng.seed = 42
	# The island is generated inside start_match; a fixed seed there gives the engaged mode the same scene in every run.
	sim.start_match(42 if engaged else null)
	sim.rng.seed = 42
	sim.enemy_body_interval = 0.0 if every_frame else 0.05
	sim.k = night
	sim.radio_built = true
	sim.active = [0, 1, 2]
	sim.night()
	sim.boss_spawned = true
	# In the engaged mode each player stands about 3 tiles outside one of the attacked doors and walks
	# back and forth along a 3-tile line at 5 tiles per second for the whole run.
	var walkers: Array = sim.players.values()
	var lanes: Array = []
	for i in range(walkers.size()):
		var door: int = int(sim.active[i % sim.active.size()])
		walkers[i].pos = Vector2(0, 2000)
		lanes.append([Vector2(GameSim.DOOR_POS[door]) + GameSim.DOOR_DIR[door] * 3.0 * GameSim.T, Vector2(GameSim.DOOR_DIR[door].y, -GameSim.DOOR_DIR[door].x)])
	var spawn_ms: float = 0
	var ai_ms: float = 0
	var total: float = 0
	var bytes: int = Performance.get_monitor(Performance.MEMORY_STATIC)
	var born: int = 0
	var max_births: int = 0
	var ai_samples: Array = []
	var walk: float = 0.0
	# Warm the dynamic call sites without creating an enemy or navigation grid.
	sim.tick_enemy_simulation(1.0 / hz)
	sim.tick_waves()
	var enemies_start: int = 0
	var enemies_end: int = 0
	if engaged:
		var unlocked: Array = []
		for type in range(3):
			if int(GameSim.ENEMY[type][4]) <= night:
				unlocked.append(type)
		for i in range(sim.night_enemy_limit):
			var door: int = int(sim.active[i % sim.active.size()])
			var sideways: Vector2 = Vector2(GameSim.DOOR_DIR[door].y, -GameSim.DOOR_DIR[door].x)
			var position: Vector2 = Vector2(GameSim.DOOR_POS[door]) + GameSim.DOOR_DIR[door] * (8.0 + float(i % 5)) * GameSim.T + sideways * (float(int(i / 5.0) % 5) - 2.0) * 1.1 * GameSim.T
			var enemy = SimEnemies.spawn_enemy(sim, unlocked[i % unlocked.size()], door, 0.0, false, position)
			enemy["quota"] = true
			sim.night_spawned += 1
		# No wave is planned or due, so the director adds nothing during the run.
		sim.pending_wave_budget = 0.0
		sim.next_wave = INF
		enemies_start = sim.enemies.filter(func(enemy): return enemy.hp > 0).size()
	for i in range(steps):
		sim.elapsed = 60.0 + i / float(hz)
		if engaged:
			walk += 1.0 / hz
			# a triangle wave whose slope is 5 tiles per second over an amplitude of 1.5 tiles
			for j in range(walkers.size()):
				walkers[j].pos = lanes[j][0] + lanes[j][1] * (4.0 * absf(fposmod(walk * 5.0 / 6.0, 1.0) - 0.5) - 1.0) * 1.5 * GameSim.T
				walkers[j].hp = walkers[j].maxhp
			for enemy in sim.enemies:
				enemy.hp = enemy.maxhp
		var before_id: int = int(sim.next_id)
		var t: int = Time.get_ticks_usec()
		sim.tick_waves()
		var spawn: float = Cs.TimeSpan.new(Time.get_ticks_usec() - t).total_milliseconds
		t = Time.get_ticks_usec()
		sim.tick_enemy_simulation(1.0 / hz)
		var ai: float = Cs.TimeSpan.new(Time.get_ticks_usec() - t).total_milliseconds
		spawn_ms = maxf(spawn_ms, spawn)
		ai_ms = maxf(ai_ms, ai)
		total += spawn + ai
		var births: int = int(sim.next_id) - before_id
		born += births
		max_births = maxi(max_births, births)
		ai_samples.append(ai)
	ai_samples.sort()
	if engaged:
		enemies_end = sim.enemies.filter(func(enemy): return enemy.hp > 0).size()
	print("NIGHT PROFILE night=%s ai=%s body_steps=%s births=%s max_births/tick=%s worst_spawn_ms=%.3f worst_ai_ms=%.3f avg_spawn_ai_ms=%.3f managed_mb=%.2f p99_ai_ms=%.3f" % [night, "60Hz" if every_frame else "20Hz", sim.enemy_body_steps, born, max_births, spawn_ms, ai_ms, total / steps, (Performance.get_monitor(Performance.MEMORY_STATIC) - bytes) / 1048576.0, ai_samples[ceili(0.99 * ai_samples.size()) - 1]] + (" enemies_start=%s enemies_end=%s" % [enemies_start, enemies_end] if engaged else ""))
	get_tree().quit()
	# catch (Exception E) dropped
