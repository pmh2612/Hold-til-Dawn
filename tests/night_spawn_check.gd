class_name NightSpawnCheck
extends Node
var checks: int = 0
var failed: bool = false

func check(pass_: bool, what) -> void:
	if not pass_:
		failed = true
		Cs.fail(what)
		return
	checks += 1
	print("ok   " + what)

func _ready() -> void:
	# try (GDScript has no exceptions; the body runs unguarded)
	run()
	get_tree().quit(1 if failed else 0)
	# catch (Exception Error) dropped

func prepare(sim, night: int) -> void:
	sim.k = night
	sim.enemies = []
	sim.active = [0, 1, 2]
	sim.rng.seed = 42
	sim.radio_built = true
	sim.night()
	sim.boss_spawned = true

func arrivals(sim, night: int, kill: bool) -> Variant:
	prepare(sim, night)
	var events = []
	var alive_peak: int = 0
	for step in range(2400):
		var now: float = step * 0.25
		sim.elapsed = now
		sim.t = 1000.0  # exercise the director independently of combat/end conditions
		var before: int = int(sim.next_id)
		sim.tick_waves()
		var born: int = int(sim.next_id) - before
		if born > 1:
			check(false, "A tick created multiple regular enemies")
			return null
		if born != 0:
			var e = sim.enemies[sim.enemies.size() - 1]
			events.append([now, int(e.type), int(e.door)])
		alive_peak = maxi(alive_peak, sim.enemies.size())
		if kill:
			sim.enemies.clear()
	check(alive_peak <= sim.night_enemy_limit, "night %s: alive limit %s respected" % [night, sim.night_enemy_limit])
	for i in range(1, events.size()):
		if events[i][0] - events[i - 1][0] < SimNightSpawns.MIN_SPACING - 0.001:
			check(false, "Spawn spacing was bypassed")
			return null
	check(events.size() > 0 and events[0][0] >= sim.night_first_wave_delay, "night %s: warm-up and per-enemy spacing respected" % [night])
	return events

func contact_gap(sim: GameSim, night: int) -> float:
	prepare(sim, night)
	var contacted = {}
	var last_contact: float = -1.0
	var longest: float = 0.0
	var duration: float = float(GameSim.NIGHT_LEN[night - 1])
	for step in range(ceili(duration / 0.05)):
		sim.elapsed = step * 0.05
		sim.tick_waves()
		sim.tick_enemies(0.05)
		var contact: bool = false
		for enemy in sim.enemies:
			if not enemy.get("quota", false) or int(enemy.type) == GameSim.BOSS: continue
			var near: bool = false
			for door in sim.active:
				if Vector2(enemy.pos).distance_to(GameSim.DOOR_POS[door]) <= SimNightSpawns.CONTACT_RADIUS: near = true
			for player in sim.players.values():
				if player.state == 0 and Vector2(enemy.pos).distance_to(player.pos) <= SimNightSpawns.CONTACT_RADIUS: near = true
			if near and not contacted.has(enemy.id): contacted[enemy.id] = sim.elapsed
			if contacted.has(enemy.id) and sim.elapsed - float(contacted[enemy.id]) >= 6.0: enemy.hp = 0
			elif near: contact = true
		sim.enemies = sim.enemies.filter(func(e): return e.hp > 0)
		if contact:
			if last_contact >= 0: longest = maxf(longest, sim.elapsed - last_contact)
			last_contact = sim.elapsed
		if SimNightSpawns.regular_spawned(sim) >= sim.regular_quota and sim.enemies.is_empty(): break
	return longest if last_contact >= 0 else INF

func check_crew_topups() -> void:
	var saved_floor: PackedInt32Array = SimNightSpawns.EN_ROUTE_FLOOR_BY_CREW
	SimNightSpawns.EN_ROUTE_FLOOR_BY_CREW = PackedInt32Array([1, 2, 2, 3, 3])
	for fixture in [[1, 1], [4, 1], [4, 3], [1, 0]]:
		var test = GameSim.new()
		for id in range(fixture[0]): test.add_player(id + 1, "Test", 0)
		test.start_match()
		prepare(test, 3)
		test.active = [0]
		for player in test.players.values(): player.pos = GameSim.DOOR_POS[0]
		test.elapsed = test.night_first_wave_delay
		test.tick_waves()
		test.enemies.clear()
		for i in range(fixture[1]):
			var enemy = test.spawn(GameSim.GRUNT, 0, 30.0)
			enemy.quota = true
			enemy.pos = Vector2(GameSim.DOOR_POS[0]) + Vector2(40, 40) * GameSim.T
		test.night_spawned = maxi(1, fixture[1])
		test.next_enemy_spawn_at = test.elapsed + 100.0
		if fixture[1] == 0: SimNightSpawns.EN_ROUTE_FLOOR_BY_CREW = PackedInt32Array([0, 2, 2, 3, 3])
		check(SimNightSpawns.en_route(test) == fixture[1], "fixture keeps %d quota enemies en route" % fixture[1])
		var before: int = test.night_spawned
		test.elapsed += SimNightSpawns.MIN_SPACING + 0.05
		test.tick_pending_night_spawn()
		var born: int = test.night_spawned - before
		if fixture[0] == 4 and fixture[1] == 1:
			check(born == 1, "four players receive a top-up with one enemy en route")
			if born == 1:
				var distance: float = Vector2(test.enemies.back().pos).distance_to(GameSim.DOOR_POS[0])
				check(distance >= SimNightSpawns.TOPUP_MIN - 0.01 and distance <= SimNightSpawns.TOPUP_MAX + 0.01, "crew top-up uses the top-up ring")
		else:
			check(born == 0, "crew %d with %d en route receives no top-up" % fixture)
	SimNightSpawns.EN_ROUTE_FLOOR_BY_CREW = saved_floor

func run() -> void:
	check_crew_topups()
	var sim = GameSim.new()
	for i in range(1, 4):
		sim.add_player(i, "Test", i - 1)
	sim.start_match()
	for crew in range(1, 6):
		var test = GameSim.new()
		for id in range(crew): test.add_player(id + 1, "Test", id % 3)
		test.start_match()
		for night in range(1, 6):
			for mode in range(3):
				test.mode = mode
				prepare(test, night)
				var expected: int = maxi(1, roundi(float(SimNightSpawns.REGULAR_QUOTA[night - 1]) * float(SimNightSpawns.CREW_FACTOR[crew - 1]) / float(SimNightSpawns.CREW_FACTOR[2]) * SimBalance.wave_multiplier(mode) * SimNightSpawns.SPAWN_MUL))
				check(test.regular_quota == expected, "quota follows settings for crew %d night %d mode %d" % [crew, night, mode])
	var shape_quota: int = 10000
	var shape_start: float = 10.0
	var shape_length: float = 300.0
	var shape_ramp: float = 3.0
	var first_gap: float = SimNightSpawns.birth_time(1, shape_quota, shape_start, shape_length, shape_ramp) - shape_start
	var last_gap: float = SimNightSpawns.birth_time(shape_quota - 1, shape_quota, shape_start, shape_length, shape_ramp) - SimNightSpawns.birth_time(shape_quota - 2, shape_quota, shape_start, shape_length, shape_ramp)
	check(is_equal_approx(SimNightSpawns.birth_time(0, shape_quota, shape_start, shape_length, shape_ramp), shape_start) and is_equal_approx(SimNightSpawns.birth_time(shape_quota - 1, shape_quota, shape_start, shape_length, shape_ramp), shape_start + shape_length) and absf(first_gap / last_gap - shape_ramp) < 0.01, "schedule spans the window and its rate reaches the requested ramp")
	for i in range(1, 19):
		var prior: float = SimNightSpawns.birth_time(i, 20, 10, 300, 3.0) - SimNightSpawns.birth_time(i - 1, 20, 10, 300, 3.0)
		var next: float = SimNightSpawns.birth_time(i + 1, 20, 10, 300, 3.0) - SimNightSpawns.birth_time(i, 20, 10, 300, 3.0)
		check(next < prior, "scheduled gaps shrink")
	var original_weights = SimNightSpawns.TYPE_WEIGHTS
	SimNightSpawns.TYPE_WEIGHTS = [PackedFloat64Array([1, 0, 0, 1, 1]), PackedFloat64Array([0, 1, 0, 1, 1]), PackedFloat64Array([0, 0, 1, 1, 1])]
	var original_floor: PackedInt32Array = SimNightSpawns.EN_ROUTE_FLOOR_BY_CREW
	SimNightSpawns.EN_ROUTE_FLOOR_BY_CREW = PackedInt32Array([1, 1, 1, 1, 1])
	for night in range(1, 6):
		var events = arrivals(sim, night, true)
		check(events != null and events.all(func(e): return int(GameSim.ENEMY[e[1]][4]) <= night), "enemy types respect unlock night")
		check(events.size() == sim.regular_quota, "all regular quota enemies arrive")
		if night == 2: check(events.any(func(e): return e[1] == GameSim.SPITTER), "night 2 introduces Spitters")
		if night == 3: check(events.any(func(e): return e[1] == GameSim.WRECKER), "night 3 introduces Wreckers")
	SimNightSpawns.TYPE_WEIGHTS = original_weights
	var first_night = arrivals(sim, 1, true)
	var replay = arrivals(sim, 1, true)
	check(first_night == replay, "same seed produces the same paced arrivals")
	SimNightSpawns.EN_ROUTE_FLOOR_BY_CREW = original_floor
	prepare(sim, 1)
	sim.next_wave = INF
	for step in range(500):
		sim.elapsed = float(step)
		sim.tick_waves()
	check(sim.enemies.is_empty(), "infinite next wave silences the director")
	sim.spawn_wave()
	sim.tick_pending_night_spawn()
	check(sim.enemies.size() == 1, "explicit spawn starts a silenced stream")
	sim.next_wave = INF
	sim.spawn_wave()
	sim.tick_pending_night_spawn()
	check(sim.wave == 1 and not is_inf(sim.next_wave) and sim.enemies.size() == 2, "explicit spawn restarts a running then silenced stream")
	sim.dawn()
	check(sim.wave == 0 and is_inf(sim.next_wave), "phase exit resets the director")
	var old_ring_min: float = SimNightSpawns.TOPUP_MIN
	var old_ring_max: float = SimNightSpawns.TOPUP_MAX
	SimNightSpawns.TOPUP_MIN = 10.0 * GameSim.T
	SimNightSpawns.TOPUP_MAX = 12.0 * GameSim.T
	prepare(sim, 1)
	sim.elapsed = sim.night_first_wave_delay
	sim.tick_waves()
	var first_distance: float = Vector2(sim.enemies[0].pos).distance_to(GameSim.DOOR_POS[sim.enemies[0].door]) / GameSim.T
	check(first_distance >= 24.99 and first_distance <= 35.01, "first birth uses the outer ring even when a top-up is due")
	SimNightSpawns.TOPUP_MIN = old_ring_min
	SimNightSpawns.TOPUP_MAX = old_ring_max
	var old_floor: PackedInt32Array = SimNightSpawns.EN_ROUTE_FLOOR_BY_CREW
	var old_ramp: float = SimNightSpawns.STREAM_RAMP
	SimNightSpawns.EN_ROUTE_FLOOR_BY_CREW = PackedInt32Array([0, 0, 0, 0, 0])
	SimNightSpawns.STREAM_RAMP = 3.0
	prepare(sim, 5)
	sim.regular_quota = 100
	for step in range(1200):
		sim.elapsed = step * 0.05
		sim.tick_waves()
	check(sim.night_spawned >= 2, "stream produces births before the clock jump")
	sim.elapsed += 30.0
	var birth_count: int = sim.night_spawned
	sim.tick_waves()
	check(sim.night_spawned - birth_count <= 1, "clock jump produces at most one birth on the first tick")
	var last_birth: float = sim.carry
	var valid_gaps: bool = true
	var later_births: int = 0
	for step in range(200):
		sim.elapsed += 0.05
		birth_count = sim.night_spawned
		var previous_birth: float = last_birth
		sim.tick_waves()
		if sim.night_spawned > birth_count:
			later_births += 1
			var start: float = sim.next_wave
			var length: float = sim.wave_spawn_ends_at - start
			var progress: float = clampf((previous_birth - start) / length, 0.0, 1.0)
			var fraction: float = (progress + progress * progress) / 2.0
			var gap_index: int = clampi(maxi(birth_count - 1, floori(fraction * (sim.regular_quota - 1))), 0, sim.regular_quota - 2)
			var expected_gap: float = SimNightSpawns.birth_time(gap_index + 1, sim.regular_quota, start, length, 3.0) - SimNightSpawns.birth_time(gap_index, sim.regular_quota, start, length, 3.0)
			valid_gaps = valid_gaps and sim.elapsed - previous_birth >= expected_gap - 0.051
			last_birth = sim.elapsed
	check(valid_gaps and later_births > 0, "births after a clock jump respect the current schedule gap")
	prepare(sim, 5)
	sim.regular_quota = 100
	sim.elapsed = sim.night_first_wave_delay
	sim.tick_waves()
	for step in range(1, 1200):
		sim.elapsed += 0.25
		sim.tick_waves()
	check(sim.enemies.size() <= sim.night_enemy_limit, "alive cap limits the stream")
	var held_count: int = sim.enemies.size()
	sim.elapsed += 15.0
	sim.tick_waves()
	var en_route_enemy = sim.enemies[0]
	sim.enemies = [en_route_enemy]
	var before: int = sim.night_spawned
	for step in range(40):
		sim.elapsed += 0.25
		sim.tick_waves()
	var fastest: float = SimNightSpawns.birth_time(sim.regular_quota - 1, sim.regular_quota, 0, sim.wave_spawn_ends_at - sim.next_wave, SimNightSpawns.STREAM_RAMP) - SimNightSpawns.birth_time(sim.regular_quota - 2, sim.regular_quota, 0, sim.wave_spawn_ends_at - sim.next_wave, SimNightSpawns.STREAM_RAMP)
	check(held_count > 0 and sim.night_spawned - before <= ceili(10.0 / maxf(fastest, SimNightSpawns.MIN_SPACING)) + 1, "cap stall does not release a burst")
	SimNightSpawns.EN_ROUTE_FLOOR_BY_CREW = old_floor
	SimNightSpawns.STREAM_RAMP = old_ramp
	prepare(sim, 2)
	sim.boss_spawned = false
	sim.spawn_boss()
	sim.spawn_wave()
	sim.tick_pending_night_spawn()
	var born_before: int = sim.night_spawned
	for step in range(1, 21):
		sim.elapsed = step * SimNightSpawns.MIN_SPACING
		sim.enemies = sim.enemies.filter(func(e): return e.type == GameSim.BOSS)
		sim.tick_pending_night_spawn()
	check(sim.night_spawned - born_before <= 1, "a living boss thins regular births")
	for crew in range(1, 4):
		var doors = GameSim.new()
		for id in range(crew): doors.add_player(id + 1, "Test", id % 3)
		doors.start_match()
		doors.k = 3
		doors.dawn()
		check(doors.active.size() == mini(3, int(SimNightSpawns.MAX_ACTIVE_DOORS[crew - 1])), "door count follows crew setting")
	var cameras = GameSim.new()
	for id in range(4): cameras.add_player(id + 1, "Camera", id % 3)
	cameras.start_match()
	prepare(cameras, 1)
	cameras.active = [0]
	for id in range(4):
		cameras.players[id + 1].pos = Vector2(GameSim.DOOR_POS[0]) + Vector2((-12 if id % 2 == 0 else 12), (-10 if id < 2 else 10)) * GameSim.T
	var saved_topup_min: float = SimNightSpawns.TOPUP_MIN
	var saved_topup_max: float = SimNightSpawns.TOPUP_MAX
	SimNightSpawns.TOPUP_MIN = 18.0 * GameSim.T
	SimNightSpawns.TOPUP_MAX = 18.0 * GameSim.T
	cameras.elapsed = cameras.night_first_wave_delay
	cameras.tick_waves()
	if not cameras.enemies.is_empty(): cameras.enemies[0].pos = GameSim.DOOR_POS[0]
	cameras.elapsed += SimNightSpawns.MIN_SPACING + 0.1
	cameras.tick_waves()
	check(cameras.enemies.size() == 2 and Vector2(cameras.enemies.back().pos).distance_to(GameSim.DOOR_POS[0]) >= 24.99 * GameSim.T, "camera-blocked top-up falls back to the outer ring")
	SimNightSpawns.TOPUP_MIN = saved_topup_min
	SimNightSpawns.TOPUP_MAX = saved_topup_max
	prepare(sim, 3)
	var old_weights = SimNightSpawns.TYPE_WEIGHTS
	SimNightSpawns.TYPE_WEIGHTS = [PackedFloat64Array([1, 1, 0, 1, 1]), PackedFloat64Array([0, 0, 0, 0, 0]), PackedFloat64Array([0, 0, 1, 0, 0])]
	sim.elapsed = sim.night_first_wave_delay
	sim.tick_waves()
	check(not sim.enemies.is_empty() and sim.enemies[0].type == GameSim.WRECKER, "type weights control unlocked births")
	check(SimNightSpawns.weighted_type(2, 3, 1.0) == GameSim.WRECKER, "weight selection keeps a positive unlocked type at the upper endpoint")
	SimNightSpawns.TYPE_WEIGHTS = [PackedFloat64Array([0, 0, 0, 0, 0]), PackedFloat64Array([0, 0, 0, 0, 0]), PackedFloat64Array([1, 1, 1, 1, 1])]
	prepare(sim, 1)
	sim.elapsed = sim.night_first_wave_delay
	sim.tick_waves()
	check(sim.enemies.is_empty(), "locked Wreckers cannot spawn even with positive weight")
	SimNightSpawns.TYPE_WEIGHTS = old_weights
	var old_door_limits = SimNightSpawns.MAX_ACTIVE_DOORS
	SimNightSpawns.MAX_ACTIVE_DOORS = PackedInt32Array([0, 0, 0, 0, 0])
	sim.dawn()
	check(sim.active.size() == 1, "door setting cannot leave a night without an attacked door")
	SimNightSpawns.MAX_ACTIVE_DOORS = old_door_limits
	prepare(sim, 1)
	sim.active = [0, 1]
	var saved_solids = sim.world.static_solids
	sim.world.static_solids = [[Vector2(GameSim.DOOR_POS[0]), 36.0 * GameSim.T, true]]
	sim.world.rebuild([], [])
	sim.elapsed = sim.night_first_wave_delay
	sim.tick_waves()
	var blocked_ordinal: int = sim.wave_spawn_ordinal
	check(sim.enemies.is_empty() and blocked_ordinal == 1, "a blocked ring defers the birth and rotates doors")
	sim.world.static_solids = saved_solids
	sim.world.rebuild(sim.nodes, sim.towers)
	sim.tick_waves()
	check(not sim.enemies.is_empty() and sim.enemies.back().door == 1, "the deferred birth retries at the next door")
	prepare(sim, 1)
	sim.elapsed = 500.0
	sim.tick_waves()
	check(int(sim.wave) == 1 and sim.enemies.size() == 1 and sim.next_enemy_spawn_at > sim.elapsed, "a large clock jump never catches up births in a burst")
	sim.tick_waves()
	check(sim.enemies.size() == 1, "repeated calls at the same time do not spawn twice")
	sim.dawn()
	sim.phase = "night"
	sim.next_wave = INF
	sim.elapsed = 510.0
	sim.tick_waves()
	check(sim.enemies.size() == 1, "dawn discards unfinished arrivals")
	prepare(sim, 1)
	sim.elapsed = 60.0
	sim.tick_waves()
	sim.end(false, "Test")
	check(sim.wave == 0 and is_inf(sim.next_wave), "end resets director state")
	sim.phase = "night"
	sim.t = 100
	sim.next_wave = INF
	sim.elapsed = 70.0
	sim.tick_waves()
	check(sim.enemies.size() == 0, "result screen discards unfinished arrivals")
	prepare(sim, 1)
	sim.elapsed = 60.0
	sim.tick_waves()
	sim.to_lobby()
	check(sim.wave == 0 and is_inf(sim.next_wave), "lobby resets director state")
	sim.phase = "night"
	sim.t = 100
	sim.next_wave = INF
	sim.elapsed = 70.0
	sim.tick_waves()
	check(sim.enemies.size() == 0, "lobby discards unfinished arrivals")
	prepare(sim, 1)
	sim.elapsed = 60.0
	sim.tick_waves()
	sim.t = 0
	sim.elapsed = 66.0
	sim.tick_waves()
	check(sim.enemies.size() == 1, "no final burst at the night deadline")
	for night in [1, 5]:
		var gap: float = contact_gap(sim, night)
		check(gap <= 10.0, "night %d contact gap stays within 10 seconds (%.2f)" % [night, gap])
	sim = GameSim.new()
	for id in range(1, 4): sim.add_player(id, "Test", id - 1)
	sim.start_match()
	# The night's quota: the HUD count, and dawn once every enemy of it is dead.
	prepare(sim, 1)
	sim.phase = "night"
	sim.base_hp = 1000
	sim.night_spawned = sim.night_quota - 1
	var last = sim.spawn(GameSim.GRUNT, 0, 30.0)
	last.quota = true
	sim.night_spawned += 1
	sim.check_end(0.1)
	check(sim.phase == "night" and sim.night_killed() == sim.night_quota - 1, "the night goes on while one of its enemies lives")
	last.hp = 0.0
	sim.enemies = sim.enemies.filter(func(e): return e.hp > 0)
	check(sim.night_killed() == sim.night_quota and sim.night_all_down(), "the bar is full once the last one dies")
	sim.check_end(0.1)
	check(sim.phase == "day" and int(sim.k) == 2, "clearing the enemy quota ends the night without fetch quests")
	prepare(sim, 2)
	sim.boss_spawned = false
	sim.phase = "night"
	sim.base_hp = 1000
	check(sim.night_quota >= 2, "the boss counts toward nights 2 and 4")
	sim.night_spawned = sim.night_quota - 1
	sim.elapsed = 100.0
	sim.tick_waves()
	sim.elapsed = 111.0
	sim.tick_waves()
	check(sim.boss_spawned and sim.night_spawned == sim.night_quota, "once the regular enemies are cleared the boss comes early")
	prepare(sim, 2)
	sim.active = [0]
	sim.boss_spawned = false
	sim.boss_at = 0.0
	sim.elapsed = 30.0
	sim.next_wave = 0.0
	var original_solids = sim.world.static_solids
	var ring: Array = []
	for i in range(160):
		ring.append([Vector2(GameSim.DOOR_POS[0]) + Vector2.from_angle(TAU * i / 160.0) * SimEnemies.NIGHT_SPAWN_MAX, 10.0, true])
	sim.world.static_solids = ring
	sim.world.rebuild([], [])
	sim.tick_waves()
	check(not sim.boss_spawned and sim.enemies.size() == 1, "Regular enemies spawn while a blocked boss retries")
	sim.world.static_solids = original_solids
	sim.world.rebuild([], [])
	# Regression: Night 2 & Night 4 advance to Day 3 & Day 5 after clearing all enemies when boss spawns mid-night.
	for boss_night_k in [2, 4]:
		var bn = GameSim.new()
		for i in range(1, 4):
			bn.add_player(i, "P%d" % i, i - 1)
		bn.start_match()
		bn.k = boss_night_k
		bn.night()
		bn.boss_at = 35.0  # Force boss to spawn mid-night while regular enemies still remain in the quota
		var advanced_early: bool = false
		var boss_seen_mid_night: bool = false
		for step in range(2400):
			bn.t = maxf(10.0, bn.t)  # Keep night timer > 0 so advancement MUST come from clearing all enemies
			bn.elapsed += 0.25
			bn.tick_waves()
			if bn.boss_spawned and SimNightSpawns.regular_spawned(bn) < bn.regular_quota:
				boss_seen_mid_night = true
			for e in bn.enemies:
				if e.type == GameSim.BOSS:
					bn.boss_dead = true
				e.hp = 0.0
			bn.enemies.clear()
			bn.check_end(0.25)
			if bn.phase == "day" and int(bn.k) == boss_night_k + 1:
				advanced_early = true
				break
		check(boss_seen_mid_night and advanced_early, "night %d advances to day %d once boss and all quota enemies die (no night_quota - 1 deadlock)" % [boss_night_k, boss_night_k + 1])
	# All enemies ask for a route after a collider revision. The bounded rotating update must serve all.
	prepare(sim, 5)
	sim.next_wave = INF
	for i in range(16):
		sim.spawn(GameSim.GRUNT, i % 3, 30.0)
	var began = {}
	for e in sim.enemies:
		began[int(e.id)] = e.pos
	for i in range(24):
		sim.tick_enemies(0.05)
		check(sim.enemy_navigation_updates_this_tick <= 2, "at most two enemy navigation recalculations per tick")
	for e in sim.enemies:
		check(e.has("nav_way") and Vector2(e.pos).distance_to(began[int(e.id)]) > 1, "rotating navigation budget serves each enemy without starvation")
	# Compare the new typed route against the established implementation for the same geometry.
	var world = sim.world
	world.static_solids = [[Vector2(500, 0), 24.0, true]]
	sim.nodes = []
	sim.towers = []
	world.rebuild(sim.nodes, sim.towers)
	var walls = [Rect2(-Vector2(GameSim.HALF), Vector2(GameSim.HALF) * 2)]
	var legacy_walls = [walls[0]]
	for radius in [16.0, 20.0, 35.2]:
		for offset in [-24.0, 0.0, 24.0]:
			var from = Vector2(400, offset)
			var to = Vector2(650, 0)
			var expected: Vector2 = world.waypoint(from, to, radius, legacy_walls)
			check(world.waypoint_fast(from, to, radius, walls).is_equal_approx(expected), "typed navigation matches the original route around a rock")
	var builds: int = world.navigation_grid_builds
	var searches: int = world.navigation_path_searches
	for i in range(10):
		world.waypoint_fast(Vector2(400, 0), Vector2(650, 0), 16.0, walls)
	check(world.navigation_grid_builds == builds and world.navigation_path_searches == searches, "unchanged routes reuse native grid and path caches")
	world.static_solids = []
	world.rebuild(sim.nodes, sim.towers)
	check(world.waypoint_fast(Vector2(400, 0), Vector2(650, 0), 16.0, walls) == Vector2(650, 0), "removing a blocker invalidates the old navigation route")
	check_spawn_reachability()
	print(("NIGHT SPAWN FAILED" if failed else "NIGHT SPAWN ALL OK") + ": %s checks" % [checks])

func check_spawn_reachability() -> void:
	var sim: GameSim = GameSim.new()
	sim.add_player(1, "Defender", 2)
	sim.start_match(2)
	prepare(sim, 5)
	var boss_position: Vector2 = SimEnemies.night_spawn_position(sim, 1, GameSim.BOSS)
	check(boss_position.is_equal_approx(Vector2(824.25311279, 646.29199219)) and sim.rng.state == 7483708920899584422, "a fixed-seed boss birth uses its previous position and RNG state")
	sim.players[1].state = 2
	var saved_solids: Array = sim.world.static_solids
	for off_camera in [false, true]:
		var radius: float = SimNightSpawns.TOPUP_MIN if off_camera else SimEnemies.NIGHT_SPAWN_MIN
		sim.rng.seed = 42
		var original: Vector2 = SimEnemies.night_spawn_position(sim, 1, GameSim.SPITTER, radius, radius, off_camera)
		check(original.is_finite(), "the open fixture has a regular spawn position")
		if not original.is_finite():
			continue
		var pocket: Array = []
		for i in 8:
			pocket.append([original + Vector2.from_angle(i * TAU / 8) * 42.0, 12.0, false])
		sim.world.static_solids = saved_solids + pocket
		sim.world.rebuild(sim.nodes, sim.towers)
		sim.rng.seed = 42
		var birth: Vector2 = SimEnemies.night_spawn_position(sim, 1, GameSim.SPITTER, radius, radius, off_camera)
		check(birth.is_finite() and birth.distance_to(original) > 42.0, "the spawn ring skips a sealed pocket that fits a Spitter")
		if birth.is_finite():
			var e = SimEnemies.spawn_enemy(sim, GameSim.SPITTER, 1, 0, false, birth)
			for i in 600:
				sim.clock += 0.05
				sim.tick_enemies(0.05)
				if sim.doors[1] < GameSim.DOOR_HP:
					break
			check(e.pos.distance_to(GameSim.DOOR_POS[1]) < 7 * GameSim.T and sim.doors[1] < GameSim.DOOR_HP, "the alternate birth reaches and damages its assigned door")
			sim.enemies.clear()
			sim.doors[1] = GameSim.DOOR_HP
		sim.world.static_solids = saved_solids
		sim.world.rebuild(sim.nodes, sim.towers)
		sim.rng.seed = 42
		check(SimEnemies.night_spawn_position(sim, 1, GameSim.SPITTER, radius, radius, off_camera) == original, "opening the pocket restores the original spawn candidate")
