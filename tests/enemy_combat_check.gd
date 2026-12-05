extends Node

const T: float = GameSim.T

var checks: int = 0
var failed: bool = false
var sim: GameSim
var field: Vector2

func check(ok: bool, what: String) -> void:
	checks += 1
	if not ok:
		failed = true
		push_error("FAIL (exception): " + what)
	else:
		print("ok   " + what)

func _ready() -> void:
	sim = GameSim.new()
	sim.add_player(1, "Test", 0)
	sim.add_player(2, "Nearer", 1)
	sim.start_match()
	sim.nodes.clear()
	sim.towers = [null, null, null]
	sim.world.rebuild([], sim.towers, [])
	sim.phase = "night"
	sim.k = 1
	field = GameSim.DOOR_POS[0] + GameSim.DOOR_DIR[0] * 12 * GameSim.T
	for kind in range(7):
		check_boss(kind)
	check_regular(GameSim.GRUNT)
	check_night_tells()
	check_spit_tell_and_interruptions()
	check_night_spitter_structures()
	check_spitter_structure_details()
	check_wrecker_ignores_player()
	check_spitter()
	check_night_roles()
	check_safety()
	check_wall_attacks_and_tower()
	check_tower_wall()
	check_structure_damage()
	check_sealed_breach_recovery()
	check_real_tick_cadence()
	check_hunting()
	check_nearest_structures()
	check_no_recovery()
	check_juggernaut_skills()
	check_hit_reactions()
	check_alternating_skills()
	check_charge_obstacles()
	check_charge_escape()
	check_chainwarden()
	check_bio_cannon()
	check_remaining_bosses()
	check_breach_approach_route()
	print(("ENEMY COMBAT FAILED" if failed else "ENEMY COMBAT ALL OK") + ": %d checks" % checks)
	get_tree().quit(1 if failed else 0)

func reset(type: int, kind: int = 0) -> Variant:
	sim.enemies.clear()
	sim.proj.clear()
	sim.tele.clear()
	sim.acid_pools.clear()
	sim.boss_fx.clear()
	sim.clock = 0
	sim.k = 1
	sim.doors = [GameSim.DOOR_HP, GameSim.DOOR_HP, GameSim.DOOR_HP]
	sim.broken = [false, false, false]
	sim.base_hp = GameSim.BASE_HP
	sim.towers = [null, null, null]
	for player in sim.players.values():
		player.state = 2
		player.hit_kind = ""
	sim.built_walls.clear()
	sim.world.rebuild([], sim.towers, [])
	var e = sim.spawn(GameSim.GRUNT if type == GameSim.BOSS else type, 0, 0.0, false)
	if type == GameSim.BOSS:
		SimBosses.setup_boss(sim, e, kind)
		e.sig_cd = INF
		e.special_cd = INF
	e.pos = field
	e.spd = 0.0
	var p = sim.players[1]
	p.state = 0
	p.inside = false
	p.hp = 1000.0
	p.maxhp = 1000.0
	p.armour = 0
	p.invuln = 0
	p.pos = field + Vector2(0, e.r + 0.5 * GameSim.T)
	return e

# Use real enemy ticks and the existing one-second player invulnerability, with spawning disabled.
func step(seconds: float) -> Array:
	var impacts: Array = []
	var p = sim.players[1]
	for i in range(roundi(seconds / 0.05)):
		sim.clock += 0.05
		p.invuln = maxf(0, p.invuln - 0.05)
		var hp: float = p.hp
		sim.tick_enemies(0.05)
		if p.hp < hp:
			impacts.append([sim.clock, hp - float(p.hp), sim.snapshot().en[0][9]])
	return impacts

func check_night_roles() -> void:
	var sight: float = SimEnemies.GRUNT_HUNT_SIGHT
	var leash: float = SimEnemies.GRUNT_DOOR_LEASH
	var hunters: int = SimEnemies.MAX_HUNTERS_PER_PLAYER
	var delay: float = SimEnemies.GRUNT_REACQUIRE_DELAY
	var retreat: float = SimEnemies.SPITTER_RETREAT
	var lead: float = SimEnemies.SPITTER_LEAD
	var melee: float = SimEnemies.MELEE_WINDUP
	var spit: float = SimEnemies.SPIT_WINDUP
	SimEnemies.GRUNT_HUNT_SIGHT = 6 * T
	SimEnemies.GRUNT_DOOR_LEASH = 12 * T
	SimEnemies.MAX_HUNTERS_PER_PLAYER = 2
	SimEnemies.GRUNT_REACQUIRE_DELAY = 2.0
	SimEnemies.SPITTER_RETREAT = 2.5 * T
	SimEnemies.SPITTER_LEAD = 0.6
	SimEnemies.MELEE_WINDUP = 0.35
	SimEnemies.SPIT_WINDUP = 0.35
	check_grunt_choices()
	check_grunt_leash_and_retaliation()
	check_grunt_body_routes()
	check_grunt_structure_pressure()
	check_grunt_navigation_budget()
	check_spitter_retreat_and_lead()
	check_spitter_breach_crowds()
	check_spitter_blocked_door_switching()
	check_spitter_repaired_door_route()
	check_spitter_breach_edge_timer()
	check_roamer_roles()
	check_crowded_breach()
	check_breach_navigation_budget()
	SimEnemies.GRUNT_HUNT_SIGHT = sight
	SimEnemies.GRUNT_DOOR_LEASH = leash
	SimEnemies.MAX_HUNTERS_PER_PLAYER = hunters
	SimEnemies.GRUNT_REACQUIRE_DELAY = delay
	SimEnemies.SPITTER_RETREAT = retreat
	SimEnemies.SPITTER_LEAD = lead
	SimEnemies.MELEE_WINDUP = melee
	SimEnemies.SPIT_WINDUP = spit

func check_grunt_choices() -> void:
	var door: Vector2 = GameSim.DOOR_POS[0]
	var e = reset(GameSim.GRUNT)
	e.pos = door + Vector2.LEFT * 4 * T
	var p = sim.players[1]
	p.pos = e.pos + Vector2.UP * 6.1 * T
	step(0.25)
	check(e.state == 0, "Unprovoked night Grunt ignores a player outside sight")
	p.pos = e.pos + Vector2.UP * 3 * T
	step(0.25)
	check(e.state == 1 and e.target == p.id, "Unprovoked night Grunt hunts a visible player inside sight")
	e.nodmg = 6.0
	step(0.3)
	check(e.state == 1, "A visible chosen target stays hunted without recent damage")
	p.state = 1
	step(0.05)
	check(e.state == 0, "A chosen hunt ends immediately when its target goes down")

	e = reset(GameSim.GRUNT)
	e.pos = door + Vector2.LEFT * 4 * T + Vector2.UP * 2 * T
	p.pos = e.pos + Vector2.DOWN * 2 * T
	var second = SimEnemies.spawn_enemy(sim, GameSim.GRUNT, 0, 0, false, p.pos + Vector2.DOWN * 2 * T)
	var first_choices: Array[int] = []
	for i in 5:
		step(0.05)
		first_choices.append(int(e.state == 1) + int(second.state == 1))
	check(1 in first_choices and first_choices.back() == 2, "Grunts with distinct ids scan on distinct ticks")

	var ally = sim.players[2]
	sim.phase = "lobby"
	sim.add_player(3, "Isolated", 0)
	sim.phase = "night"
	var isolated = sim.players[3]
	for priority in ["repair", "revive", "isolated", "nearest"]:
		e = reset(GameSim.GRUNT)
		e.pos = door + Vector2.LEFT * 4 * T
		p.pos = e.pos + Vector2.UP * 2 * T
		ally.state = 0
		ally.inside = false
		ally.pos = e.pos + Vector2.UP * 3 * T
		ally.repair_kit_t = 0.25 if priority == "repair" else 0.0
		ally.revive_p = 0.1 if priority == "revive" else 0.0
		isolated.state = 0
		isolated.inside = false
		isolated.pos = e.pos + Vector2.DOWN * 5 * T
		if priority == "nearest":
			isolated.pos = e.pos + Vector2.DOWN * 1.5 * T
		step(0.25)
		var expected = ally if priority in ["repair", "revive"] else isolated
		check(e.target == expected.id, "Grunt hunting respects %s priority" % priority)
	sim.remove_character(3)

	for retaliation in [false, true]:
		e = reset(GameSim.GRUNT)
		p.pos = door + Vector2.LEFT * 5 * T
		e.pos = p.pos + Vector2.UP * 2.5 * T
		if retaliation:
			SimPlayers.hit(sim, e, 1.0, p)
		for i in range(1, 5):
			SimEnemies.spawn_enemy(sim, GameSim.GRUNT, 0, 0, false, p.pos + Vector2.from_angle(-PI / 2 + i * TAU / 5) * 2.5 * T)
		step(0.25)
		var chosen: int = sim.enemies.filter(func(g): return g.state == 1 and g.target == p.id and g.get("hunting", false)).size()
		check(chosen == 2 - int(retaliation), "Five Grunts respect the per-player hunt cap with retaliation %s" % retaliation)

func check_grunt_leash_and_retaliation() -> void:
	var old_leash: float = SimEnemies.GRUNT_DOOR_LEASH
	var old_delay: float = SimEnemies.GRUNT_REACQUIRE_DELAY
	SimEnemies.GRUNT_DOOR_LEASH = 10 * T
	SimEnemies.GRUNT_REACQUIRE_DELAY = 2.0
	var door: Vector2 = GameSim.DOOR_POS[0]
	var e = reset(GameSim.GRUNT)
	var p = sim.players[1]
	e.pos = door + Vector2.LEFT * 4 * T
	e.spd = 2.5 * T
	p.pos = e.pos + Vector2.LEFT * 2 * T
	step(0.25)
	var max_distance: float = 0.0
	for i in 100:
		p.pos += Vector2.LEFT * GameSim.SPEED * 0.05
		step(0.05)
		max_distance = maxf(max_distance, e.pos.distance_to(door))
		if e.state != 1:
			break
	var turn: Vector2 = e.pos
	check(max_distance <= SimEnemies.GRUNT_DOOR_LEASH + 0.01 and turn.distance_to(door) > SimEnemies.GRUNT_DOOR_LEASH - T and e.state == 0, "A chosen Grunt hunt turns back at its own door leash")
	var resumed_early: bool = false
	for i in 39:
		p.pos = e.pos + Vector2.DOWN * 2 * T
		step(0.05)
		resumed_early = resumed_early or e.state == 1
	check(not resumed_early and e.pos.distance_to(door) < turn.distance_to(door) - 3 * T, "Returning Grunt heads for its door and cannot hunt during the full re-acquire delay")
	step(0.35)
	check(e.state == 1, "Returning Grunt can start a new hunt once its re-acquire delay expires")

	e = reset(GameSim.GRUNT)
	e.pos = door + Vector2.LEFT * 4 * T
	e.spd = 2.5 * T
	p.pos = e.pos + Vector2.DOWN * 2 * T
	step(0.25)
	var ally = sim.players[2]
	ally.state = 0
	ally.inside = false
	ally.pos = door + Vector2.LEFT * 14 * T
	var hit_spot: Vector2 = e.pos
	SimPlayers.hit(sim, e, 1.0, ally)
	check(e.state == 1 and e.target == ally.id and e.anchor == hit_spot and not e.get("hunting", false), "A hit replaces a chosen hunt with retaliation anchored at the hit")
	p.state = 2
	e.spd = 2.25 * T
	step(0.05)
	check(e.has("nav_way") and Vector2(e.nav_goal).is_equal_approx(ally.pos), "A retaliating Grunt follows the ordinary waypoint route when it has a navigation turn")
	step(2.95)
	check(e.state == 1 and e.target == ally.id and e.pos.distance_to(door) > SimEnemies.GRUNT_DOOR_LEASH, "A Grunt retaliates past its door leash against a distant attacker")
	ally.pos = hit_spot + Vector2.LEFT * 11.9 * T
	e.spd = 1.8 * T
	step(1.95)
	check(e.state == 1 and e.nodmg < 5.0 and ally.pos.distance_to(hit_spot) < 12 * T, "Retaliation persists with an attacker inside its anchor just before five seconds")
	step(0.15)
	check(e.state != 1 and e.nodmg > 5.0 and e.pos.distance_to(hit_spot) < 12 * T, "Retaliation ends at the five-second damage timeout inside the anchor")
	ally.pos = door + Vector2.LEFT * 19 * T
	e.spd = 2.5 * T
	step(7.0)
	check(sim.doors[0] < GameSim.DOOR_HP, "A Grunt hit once on approach returns and attacks its door")

	e = reset(GameSim.GRUNT)
	e.pos = door + Vector2.LEFT * 4 * T
	p.pos = e.pos + Vector2.DOWN * 4 * T
	step(0.25)
	sim.built_walls = [{"pos": e.pos + Vector2.DOWN * 2 * T, "vert": false}]
	sim.world.rebuild([], sim.towers, sim.built_walls)
	step(1.95)
	check(e.state == 1 and not SimWorld.line_clear(sim, e.pos, p.pos), "A Grunt persists through a short loss of sight")
	step(0.05)
	check(e.state == 0, "A chosen hunt ends after two seconds without a clear line")

	e = reset(GameSim.GRUNT)
	e.pos = door + Vector2.LEFT * 4 * T
	p.pos = e.pos + Vector2.DOWN * 2 * T
	step(0.25)
	var was_hunting: bool = e.state == 1
	p.pos = Vector2.ZERO
	p.inside = true
	step(0.05)
	check(was_hunting and e.state == 0 and e.hunt_after > sim.clock, "An active hunt ends when its target enters the unbreached base")
	p.pos = e.pos + Vector2.DOWN * T
	p.inside = false
	step(0.05)
	var told: bool = e.get("wind_kind", "") == "melee"
	step(0.35)
	check(told and e.state == 0 and e.hunt_after > sim.clock and p.hp < 1000.0, "A returning Grunt can tell and strike without resuming its hunt")
	SimEnemies.GRUNT_DOOR_LEASH = old_leash
	SimEnemies.GRUNT_REACQUIRE_DELAY = old_delay

func check_grunt_body_routes() -> void:
	var old_leash: float = SimEnemies.GRUNT_DOOR_LEASH
	SimEnemies.GRUNT_DOOR_LEASH = 80 * T
	var previous_solids: Array = sim.world.static_solids
	for water in [false, true]:
		var e = reset(GameSim.GRUNT)
		var p = sim.players[1]
		var mid: Vector2 = GameSim.DOOR_POS[0] + Vector2.LEFT * 5 * T
		var half_width: float = 2 * T
		sim.world.static_solids = [[mid + Vector2.UP * 25, 18.0, false], [mid + Vector2.DOWN * 25, 18.0, false]]
		if water:
			mid = Vector2(IslandMap.bridges[0][1]) + Vector2.DOWN * 4 * T
			half_width = 2.9 * T
			sim.world.static_solids = []
		sim.world.rebuild([], sim.towers, [])
		e.pos = mid + Vector2.LEFT * half_width
		p.pos = mid + Vector2.RIGHT * half_width
		e.spd = 2.5 * T
		var clear: bool = SimWorld.line_clear(sim, e.pos, p.pos)
		var fits: bool = sim.world.navigation_segment_clear(e.pos, p.pos, e.r, SimWorld.outside_navigation_walls, Vector2.INF)
		check(clear and not fits and IslandMap.on_land(e.pos, e.r) and IslandMap.on_land(p.pos, e.r), "Grunt fixture separates sight from a walkable segment across %s" % ("water" if water else "a narrow gap"))
		var hunting: bool = false
		var reached_or_left: bool = false
		var watch: Vector2 = e.pos
		var since: float = 0.0
		var longest: float = 0.0
		for i in 400:
			step(0.05)
			hunting = hunting or e.state == 1
			if hunting and (e.state != 1 or e.pos.distance_to(p.pos) <= e.r + 0.55 * T):
				reached_or_left = true
				break
			if e.pos.distance_squared_to(watch) > pow(0.25 * T, 2):
				watch = e.pos
				since = sim.clock
			longest = maxf(longest, sim.clock - since)
		check(hunting and reached_or_left and e.has("nav_way") and longest < 2.0, "A hunting Grunt routes or gives up without stalling across %s (%.2f s)" % ["water" if water else "a narrow gap", longest])
	sim.world.static_solids = previous_solids
	sim.world.rebuild([], sim.towers, [])
	SimEnemies.GRUNT_DOOR_LEASH = old_leash

func check_grunt_structure_pressure() -> void:
	var door: Vector2 = GameSim.DOOR_POS[0]
	var losses: Array[float] = []
	for circling in [false, true]:
		reset(GameSim.GRUNT)
		sim.enemies.clear()
		var p = sim.players[1]
		p.state = 0 if circling else 2
		for i in 1200:
			if i % 160 == 0 and i < 800:
				var spawn_at: Vector2 = door + Vector2(-9, (i / 160 - 2) * 1.3) * T
				SimEnemies.spawn_enemy(sim, GameSim.GRUNT, 0, 0, false, spawn_at)
			if circling:
				p.pos = door + Vector2.LEFT * 4.5 * T + Vector2.from_angle(i * 0.05 * GameSim.SPEED / (3 * T)) * 3 * T
			step(0.05)
		losses.append(GameSim.DOOR_HP - float(sim.doors[0]) + GameSim.BASE_HP - float(sim.base_hp))
	check(losses[0] > 0.0 and losses[0] < GameSim.DOOR_HP + GameSim.BASE_HP and losses[1] >= 0.5 * losses[0], "Over 60 seconds Grunts deal at least half their undefended structure damage with a circling player (%s vs %s)" % [losses[1], losses[0]])

func check_grunt_navigation_budget() -> void:
	var old_cap: int = SimEnemies.MAX_HUNTERS_PER_PLAYER
	var old_leash: float = SimEnemies.GRUNT_DOOR_LEASH
	SimEnemies.MAX_HUNTERS_PER_PLAYER = 20
	SimEnemies.GRUNT_DOOR_LEASH = 30 * T
	var circle: Vector2 = field
	var boss = reset(GameSim.BOSS, GameSim.IRONHIDE)
	boss.pos = circle + Vector2.DOWN * 7 * T
	var p = sim.players[1]
	p.pos = circle + Vector2.RIGHT * 2.5 * T
	var grunts: Array = []
	var watches: Array = []
	var hunt_steps: Array[int] = []
	for i in 20:
		var at: Vector2 = p.pos + Vector2.from_angle(i * TAU / 20) * 3.5 * T
		var e = SimEnemies.spawn_enemy(sim, GameSim.GRUNT, 0, 0, false, at)
		grunts.append(e)
		watches.append([at, 0.0])
		hunt_steps.append(0)
	var max_updates: int = 0
	var max_still: float = 0.0
	var longest_boss_gap: float = 0.0
	var boss_routed: float = 0.0
	for i in 400:
		p.pos = circle + Vector2.from_angle(i * 0.05 * GameSim.SPEED / (2.5 * T)) * 2.5 * T
		var old_boss_nav: float = boss.get("nav_t", 0.0)
		step(0.05)
		max_updates = maxi(max_updates, sim.enemy_navigation_updates_this_tick)
		if float(boss.nav_t) > old_boss_nav - 0.049:
			boss_routed = sim.clock
		longest_boss_gap = maxf(longest_boss_gap, sim.clock - boss_routed)
		for j in grunts.size():
			var e = grunts[j]
			if e.state == 1 and e.target == p.id:
				hunt_steps[j] += 1
			if e.pos.distance_squared_to(watches[j][0]) > pow(0.25 * T, 2):
				watches[j] = [e.pos, sim.clock]
			max_still = maxf(max_still, sim.clock - float(watches[j][1]))
	check(hunt_steps.min() >= 395, "Twenty Grunts hunt the moving player after their first staggered scan")
	check(max_updates <= 2 and max_still < 2.0, "Twenty hunting Grunts keep moving within the two-calculation limit (%.2f s longest stillness)" % max_still)
	check(boss_routed > 0.0 and longest_boss_gap <= 0.5, "The boss routes at least every half second among twenty hunters (%.2f s longest gap)" % longest_boss_gap)
	SimEnemies.MAX_HUNTERS_PER_PLAYER = old_cap
	SimEnemies.GRUNT_DOOR_LEASH = old_leash

func check_spitter_retreat_and_lead() -> void:
	var old_retreat: float = SimEnemies.SPITTER_RETREAT
	var old_lead: float = SimEnemies.SPITTER_LEAD
	SimEnemies.SPITTER_RETREAT = 2.5 * T
	var e = reset(GameSim.SPITTER)
	var p = sim.players[1]
	var front: Vector2 = GameSim.DOOR_POS[0] + Vector2.LEFT * 4 * T
	e.pos = front + Vector2.LEFT * 7 * T
	e.spd = 2.5 * T
	var farthest: float = 0.0
	var retreats: bool = false
	var walkable: bool = true
	for i in 30:
		p.pos = e.pos + Vector2.RIGHT * 1.5 * T
		var old: Vector2 = e.pos
		step(0.05)
		retreats = retreats or e.pos.x < old.x
		farthest = maxf(farthest, e.pos.distance_to(front))
		walkable = walkable and IslandMap.on_land(e.pos, e.r)
	check(retreats and walkable and farthest <= 8 * T and farthest > 7.5 * T, "Night Spitter backs away on walkable ground without leaving its eight-tile retreat range")
	check(not sim.proj.is_empty(), "Night Spitter shoots at close range when its retreat would go beyond the limit")

	e = reset(GameSim.SPITTER)
	e.pos = front
	e.spd = 2.5 * T
	var player_start: Vector2 = e.pos + Vector2.RIGHT * 1.5 * T
	var initial_distance: float = e.pos.distance_to(player_start)
	for i in 300:
		p.pos = e.pos + Vector2.RIGHT * 1.5 * T
		step(0.05)
	check(sim.proj.size() >= 8 and e.pos.distance_to(player_start) > initial_distance, "A followed Spitter retreats and fires at least eight times in 15 seconds (%d projectiles)" % sim.proj.size())

	var led_hits: int = 0
	var direct_hits: int = 0
	var reversed_hits: int = 0
	for dist in [3.0, 3.5, 4.0]:
		SimEnemies.SPITTER_LEAD = 0.0
		direct_hits += int(spit_crossing_hit(dist, false))
		SimEnemies.SPITTER_LEAD = 0.6
		led_hits += int(spit_crossing_hit(dist, false))
		reversed_hits += int(spit_crossing_hit(dist, true))
	check(led_hits > direct_hits, "Leading a running player improves hits across the Spitter's view (%s vs %s)" % [led_hits, direct_hits])
	check(reversed_hits == 0, "A runner who reverses after the tell avoids the led spit")
	e = reset(GameSim.SPITTER)
	p.pos = e.pos + Vector2(-3, -0.25) * T
	step(0.05)
	var told_on_first: bool = e.get("wind_kind", "") == "player"
	for i in 7:
		p.pos.y -= GameSim.SPEED * 0.05
		step(0.05)
	var direct: Vector2 = e.pos.direction_to(p.pos)
	check(told_on_first and sim.proj.size() == 1 and sim.proj[0].vel.normalized().is_equal_approx(direct), "A tell on the first observation fires without lead even when the target moves during it")
	SimEnemies.SPITTER_RETREAT = old_retreat
	SimEnemies.SPITTER_LEAD = old_lead

func spit_crossing_hit(distance: float, reverse: bool) -> bool:
	var e = reset(GameSim.SPITTER)
	var p = sim.players[1]
	e.cd = 0.15
	p.pos = e.pos + Vector2(-distance, -2.5) * T
	var speed: float = GameSim.SPEED
	var told: bool = false
	var fired: bool = false
	for i in 32:
		p.pos.y += speed * 0.05
		step(0.05)
		if not told and e.get("wind_kind", "") == "player":
			told = true
			if reverse:
				speed = -speed
		fired = fired or not sim.proj.is_empty()
		SimEnemies.tick_proj(sim, 0.05)
		if p.hp < 1000.0 or told and not e.has("wind_kind") and sim.proj.is_empty():
			break
	if reverse:
		check(told and fired, "A reversal at %.1f tiles dodges a real projectile" % distance)
	return p.hp < 1000.0

func check_spitter_breach_crowds() -> void:
	var structure_mul: float = SimEnemies.SPITTER_STRUCTURE_DAMAGE_MUL
	var active_before: Array = sim.active
	var static_solids: Array = sim.world.static_solids
	SimEnemies.SPITTER_STRUCTURE_DAMAGE_MUL = 0.5
	for scenario in ["outer lip", "inside the base", "boss blocking the breach"]:
		var inside: bool = scenario == "inside the base"
		var blocked: bool = scenario == "boss blocking the breach"
		var first = reset(GameSim.SPITTER)
		var p = sim.players[1]
		var door: int = 2 if inside or blocked else 1
		sim.doors[door] = 0.0
		sim.broken[door] = true
		p.state = 0 if inside else 2
		p.pos = Vector2(85, -220)
		first.pos = Vector2(135, -17) if inside else Vector2(17, -147)
		first.door = door
		var second_pos: Vector2 = Vector2(103, 2) if inside else Vector2(-14, -156)
		if blocked:
			sim.active = [0, 2]
			# A collider behind the boss keeps the crowd from pushing it through the threshold.
			sim.world.static_solids = static_solids + [[Vector2(100, -3.2), 35.2, true]]
			sim.world.rebuild([], sim.towers, [])
			first.pos = Vector2(198, 38.5)
			second_pos = Vector2(222, -13)
			SimEnemies.spawn_enemy(sim, GameSim.SPITTER, door, 0.0, false, Vector2(223, 13))
			var boss = SimEnemies.spawn_enemy(sim, GameSim.GRUNT, door, 0.0, false, Vector2(171, -3.2))
			SimBosses.setup_boss(sim, boss, GameSim.IRONHIDE)
			boss.spd = 0.0
			boss.sig_cd = INF
			boss.special_cd = INF
		SimEnemies.spawn_enemy(sim, GameSim.SPITTER, door, 0.0, false, second_pos)
		if inside:
			for pos in [Vector2(139, 14), Vector2(63, -11), Vector2(67, -43)]:
				SimEnemies.spawn_enemy(sim, GameSim.GRUNT, door, 0.0, false, pos)
		var watch: Dictionary = {}
		for e in sim.enemies:
			if e.type == GameSim.BOSS:
				continue
			e.state = 3
			e.spd = 70.0 if inside else 80.0
			e.dmg = 8.0 if e.type == GameSim.SPITTER or not inside else 0.0
			e.quota = true
			watch[e.id] = [e.pos, 0.0]
		var last_swing: float = -INF
		var longest_idle: float = 0.0
		for i in (280 if blocked else 160):
			var generator_tells: Dictionary = {}
			var generator_hp: float = sim.base_hp
			for e in sim.enemies:
				if inside and e.type == GameSim.SPITTER:
					generator_tells[e.id] = e.get("wind_kind", "") == "generator"
			step(0.05)
			if sim.enemies.any(func(e): return e.swing > 0.0):
				last_swing = sim.clock
			for e in sim.enemies:
				if e.type == GameSim.BOSS:
					continue
				var window: Array = watch[e.id]
				var landed_generator: bool = inside and e.type == GameSim.SPITTER and generator_tells.get(e.id, false) and not e.has("wind_kind") and sim.base_hp < generator_hp
				var active_swing: bool = e.swing > 0.0 and (not inside or e.type != GameSim.SPITTER)
				if landed_generator or active_swing or e.pos.distance_to(window[0]) > 0.25 * T:
					watch[e.id] = [e.pos, sim.clock]
				else:
					var queued: bool = e.type == GameSim.GRUNT and e.pos.distance_to(GameSim.DOOR_POS[door]) <= 3 * T and last_swing >= window[1]
					if not queued:
						longest_idle = maxf(longest_idle, sim.clock - float(window[1]))
		var attacked: bool = sim.doors[0] < GameSim.DOOR_HP if blocked else sim.enemies.all(func(e): return SimWorld.inside_base(e.pos)) and sim.base_hp < GameSim.BASE_HP
		check(longest_idle < 5.0 - 0.000001 and attacked,
			"Spitters stay active and attack a structure with %s (%.2f s longest idle)" % [scenario, longest_idle])
	SimEnemies.SPITTER_STRUCTURE_DAMAGE_MUL = structure_mul
	sim.active = active_before
	sim.world.static_solids = static_solids
	sim.world.rebuild([], sim.towers, [])

func check_spitter_blocked_door_switching() -> void:
	reset(GameSim.SPITTER)
	sim.enemies.clear()
	sim.players[1].state = 2
	var active_before: Array = sim.active.duplicate()
	var static_solids: Array = sim.world.static_solids
	sim.active = [1, 2, 0]
	var colliders: Array = []
	for door in [1, 2]:
		var outward: Vector2 = GameSim.DOOR_DIR[door]
		var side: Vector2 = outward.orthogonal()
		colliders.append([GameSim.DOOR_POS[door] - outward * 60.0 - side * 3.2, 35.2, true])
	sim.world.static_solids = static_solids + colliders
	sim.world.rebuild([], sim.towers, [])
	var switches: Dictionary = {}
	for door in [1, 2]:
		sim.doors[door] = 0.0
		sim.broken[door] = true
		var outward: Vector2 = GameSim.DOOR_DIR[door]
		var side: Vector2 = outward.orthogonal()
		var e = SimEnemies.spawn_enemy(sim, GameSim.SPITTER, door, 0.0, false, GameSim.DOOR_POS[door] + outward * 38.0 + side * 38.5)
		e.state = 3
		e.spd = 80.0
		e.dmg = 8.0
		e.quota = true
		switches[e.id] = [door, 0]
		var boss = SimEnemies.spawn_enemy(sim, GameSim.GRUNT, door, 0.0, false, GameSim.DOOR_POS[door] - outward * 11.0 - side * 3.2)
		SimBosses.setup_boss(sim, boss, GameSim.IRONHIDE)
		boss.spd = 0.0
		boss.dmg = 0.0
		boss.sig_cd = INF
		boss.special_cd = INF
	for i in 1200:
		step(0.05)
		for e in sim.enemies:
			if switches.has(e.id) and e.door != switches[e.id][0]:
				switches[e.id][0] = e.door
				switches[e.id][1] += 1
	var most_switches: int = 0
	var switch_counts: Array = []
	for watched in switches.values():
		most_switches = maxi(most_switches, int(watched[1]))
		switch_counts.append(watched[1])
	var door_damage: float = GameSim.DOOR_HP - sim.doors[0]
	check(most_switches <= 2 and door_damage > 0.0,
		"Spitters leave exhausted breached lanes and attack an intact door (%s switches, %.1f door damage)" % [str(switch_counts), door_damage])
	sim.active = active_before
	sim.world.static_solids = static_solids
	sim.world.rebuild([], sim.towers, [])

func check_spitter_repaired_door_route() -> void:
	var first = reset(GameSim.SPITTER)
	sim.players[1].state = 2
	var active_before: Array = sim.active.duplicate()
	sim.active = [1, 2]
	sim.doors[1] = 0.0
	sim.broken[1] = true
	var outward: Vector2 = GameSim.DOOR_DIR[2]
	var side: Vector2 = outward.orthogonal()
	var watch: Dictionary = {}
	for i in 2:
		var e = first if i == 0 else SimEnemies.spawn_enemy(sim, GameSim.SPITTER, 2, 0.0, false)
		e.pos = GameSim.DOOR_POS[2] + outward * (1.5 * T) + side * ((i * 2 - 1) * 0.4 * T)
		e.state = 3
		e.door = 2
		e.spd = 80.0
		e.dmg = 8.0
		e.quota = true
		watch[e.id] = [e.pos, 0.0]
	var longest_idle: float = 0.0
	for i in 1200:
		step(0.05)
		for e in sim.enemies:
			var window: Array = watch[e.id]
			if e.swing > 0.0 or e.pos.distance_to(window[0]) > 0.25 * T:
				watch[e.id] = [e.pos, sim.clock]
			else:
				longest_idle = maxf(longest_idle, sim.clock - float(window[1]))
	var generator_damage: float = GameSim.BASE_HP - sim.base_hp
	check(generator_damage > 0.0 and longest_idle < 5.0 - 0.000001,
		"Spitters reach the generator after their door is repaired (%.2f s longest idle, %.1f generator damage)" % [longest_idle, generator_damage])
	sim.active = active_before

func check_spitter_breach_edge_timer() -> void:
	var e = reset(GameSim.SPITTER)
	sim.players[1].state = 2
	var active_before: Array = sim.active.duplicate()
	var static_solids: Array = sim.world.static_solids
	sim.active = [1, 2]
	for door in [1, 2]:
		sim.doors[door] = 0.0
		sim.broken[door] = true
	var outward: Vector2 = GameSim.DOOR_DIR[2]
	var side: Vector2 = outward.orthogonal()
	sim.world.static_solids = static_solids + [[GameSim.DOOR_POS[2] - outward * 108.0 - side * 3.2, 35.2, true]]
	sim.world.rebuild([], sim.towers, [])
	e.pos = GameSim.DOOR_POS[2] - outward * (e.r - 0.5)
	e.door = 2
	e.state = 3
	e.spd = 80.0
	e.dmg = 8.0
	e.quota = true
	var boss = SimEnemies.spawn_enemy(sim, GameSim.GRUNT, 2, 0.0, false, GameSim.DOOR_POS[2] - outward * 59.0 - side * 3.2)
	SimBosses.setup_boss(sim, boss, GameSim.IRONHIDE)
	boss.spd = 0.0
	boss.dmg = 0.0
	boss.sig_cd = INF
	boss.special_cd = INF
	var max_wait: float = 0.0
	for i in 240:
		step(0.05)
		max_wait = maxf(max_wait, float(e.get("spit_breach_wait", 0.0)))
	check(e.door != 2 and max_wait >= 2.0,
		"Separation at a breach edge does not endlessly reset the Spitter's stall timer (%.2f s longest wait)" % max_wait)
	sim.active = active_before
	sim.world.static_solids = static_solids
	sim.world.rebuild([], sim.towers, [])

func check_roamer_roles() -> void:
	for patrol in [false, true]:
		var e = reset(GameSim.GRUNT)
		sim.phase = "day"
		var p = sim.players[1]
		e.home = e.pos
		e.state = 4
		if patrol:
			e.chest_patrol = 99
		p.pos = e.pos + Vector2.DOWN * 3 * T
		step(0.05)
		check(e.state == 1 and not e.get("hunting", false), "Daytime Grunt with patrol flag %s retains its roamer chase" % patrol)
		p.pos = e.pos + Vector2.DOWN * 6 * T
		step(5.05)
		check(e.state == 4, "Daytime Grunt with patrol flag %s goes home after five seconds without a hit" % patrol)
	for patrol in [false, true]:
		var e = reset(GameSim.SPITTER)
		e.home = e.pos
		e.state = 4
		e.spd = 2.5 * T
		if patrol:
			e.chest_patrol = 99
		var p = sim.players[1]
		p.pos = e.pos + Vector2.DOWN * 1.5 * T
		var old: Vector2 = e.pos
		step(0.05)
		check(e.pos.is_equal_approx(old) and sim.proj.size() == 1 and sim.proj[0].vel.x == 0.0, "Daytime Spitter with patrol flag %s shoots straight away without retreating or leading" % patrol)
	sim.phase = "night"

func check_crowded_breach() -> void:
	reset(GameSim.GRUNT)
	sim.enemies.clear()
	sim.players[1].state = 2
	sim.doors[1] = 0.0
	sim.broken[1] = true
	var door: Vector2 = GameSim.DOOR_POS[1]
	var watches: Array = []
	for i in 8:
		var at: Vector2 = door + Vector2((i % 4 - 1.5) * 1.3, -2.0 - 1.3 * (i / 4)) * T
		if i < 2:
			at = door + Vector2((2 * i - 1) * 0.38, -1.36) * T
		SimEnemies.spawn_enemy(sim, GameSim.WRECKER if i < 2 or i % 2 == 0 else GameSim.GRUNT, 1, 0, false, at)
		watches.append([at, 0.0])
	var max_still: float = 0.0
	var overlap: Dictionary = {}
	var longest_overlap: float = 0.0
	for i in 400:
		step(0.05)
		for j in sim.enemies.size():
			var e = sim.enemies[j]
			if e.get("swing", 0.0) > 0.0 or e.pos.distance_squared_to(watches[j][0]) > pow(0.25 * T, 2):
				watches[j] = [e.pos, sim.clock]
			max_still = maxf(max_still, sim.clock - float(watches[j][1]))
			for k in range(j + 1, sim.enemies.size()):
				var other = sim.enemies[k]
				var pair: Vector2i = Vector2i(e.id, other.id)
				if e.pos.distance_to(other.pos) < (e.r + other.r) * 0.5:
					overlap[pair] = float(overlap.get(pair, 0.0)) + 0.05
					longest_overlap = maxf(longest_overlap, overlap[pair])
				else:
					overlap.erase(pair)
	check(sim.enemies.size() == 8 and sim.enemies.all(func(e): return SimWorld.inside_base(e.pos)), "Eight Grunts and Wreckers enter their crowded breached door within twenty seconds")
	check(max_still < 5.0, "No regular in the breached-door crowd stays still for five seconds without attacking (%.2f s)" % max_still)
	check(longest_overlap <= 1.0 + 0.00001, "Breaching enemies do not overlap by more than half their combined radii for over one second (%.2f s)" % longest_overlap)

func check_breach_navigation_budget() -> void:
	var boss = reset(GameSim.BOSS, GameSim.IRONHIDE)
	boss.pos = field + Vector2.DOWN * 7 * T
	var p = sim.players[1]
	sim.doors[1] = 0.0
	sim.broken[1] = true
	var door: Vector2 = GameSim.DOOR_POS[1]
	for i in 12:
		var at: Vector2 = door + Vector2((i % 4 - 1.5) * 1.5, -15.0 - 1.5 * (i / 4)) * T
		SimEnemies.spawn_enemy(sim, GameSim.WRECKER, 1, 0, false, at)
	var routed: float = 0.0
	var longest_gap: float = 0.0
	var max_updates: int = 0
	for i in 80:
		p.pos = field + Vector2.from_angle(i * 0.05 * GameSim.SPEED / (2.5 * T)) * 2.5 * T
		var old_nav: float = boss.get("nav_t", 0.0)
		step(0.05)
		if float(boss.nav_t) > old_nav - 0.049:
			routed = sim.clock
		longest_gap = maxf(longest_gap, sim.clock - routed)
		max_updates = maxi(max_updates, sim.enemy_navigation_updates_this_tick)
	check(routed > 0.0 and longest_gap <= 0.5 and max_updates <= 2, "The boss routes every half second within budget while twelve Wreckers approach a breach (%.2f s)" % longest_gap)

func check_breach_approach_route() -> void:
	var seeded: GameSim = GameSim.new()
	seeded.add_player(1, "Defender", 2)
	seeded.start_match(1)
	seeded.players[1].state = 2
	seeded.k = 5
	seeded.phase = "night"
	seeded.doors[2] = 0.0
	var at: Vector2 = Vector2(351.7503, -1023.539)
	var e = SimEnemies.spawn_enemy(seeded, GameSim.WRECKER, 2, 0, false, at)
	for i in 600:
		seeded.clock += 0.05
		seeded.tick_enemies(0.05)
		if seeded.base_hp < GameSim.BASE_HP:
			break
	check(SimWorld.inside_base(e.pos) and seeded.base_hp < GameSim.BASE_HP, "Wrecker passes close-spaced approach waypoints and attacks through the eastern breach")

func check_wall_attacks_and_tower() -> void:
	for kind in [GameSim.JUGGERNAUT, GameSim.PHANTOM]:
		var e = reset(GameSim.BOSS, kind)
		var p = sim.players[1]
		e.pos = Vector2(100, -GameSim.HALF.y - 20)
		p.pos = Vector2(100, -GameSim.HALF.y + 20)
		p.inside = true
		check(not SimWorld.line_clear(sim, e.pos, p.pos), "Base wall blocks the special attack fixture")
		if kind == GameSim.JUGGERNAUT:
			SimBosses.start_slam(sim, e)
		else:
			p.inside = false
			e.act = "cloak"
			SimBosses.tick_cloak(sim, e, 0.0)
		SimEnemies.tick_tele(sim, 2.0)
		check(p.hp == 1000, SimBosses.boss_title(kind) + " special cannot hit through a base wall")
	var e = reset(GameSim.BOSS, GameSim.BURROWER)
	e.act = "burrow"
	SimTowers.place_tower(sim, 0, field + Vector2(3 * GameSim.T, 0))
	var hp: float = e.hp
	SimTowers.tick_towers(sim, 1.0)
	check(e.hp == hp and sim.towers[0].target == null, "Towers do not target or damage a burrowed boss")
	e.act = ""
	SimTowers.tick_towers(sim, 1.0)
	check(e.hp < hp, "Towers resume firing after the boss surfaces")

func check_tower_wall() -> void:
	reset(GameSim.GRUNT)
	var p = sim.players[1]
	sim.phase = "day"
	p.role = 2
	sim.players[2].pos = field + Vector2(500, 500)
	p.pos = Vector2(100, -GameSim.HALF.y - GameSim.TOWER_R * GameSim.T - 0.1)
	p.inv = SimInventory.empty_slots(12)
	sim.set_count(p, "hammer", 1)
	for item in GameSim.TOWER_COST:
		sim.set_count(p, item, GameSim.TOWER_COST[item])
	SimTowers.build_tower(sim, p)
	SimConstruction.tick_tower_construction(sim, p, SimConstruction.TOWER_BUILD_TIME)
	p.pos = SimWorld.move_actor(sim, p.pos, p.pos, 0.3 * GameSim.T)
	check(not SimWorld.inside_base(p.pos) and sim.towers[0] == null, "Building at the north wall cannot push the builder inside")
	for wall in ["west", "east", "south"]:
		sim.towers = [null, null, null]
		sim.construction.clear()
		sim.world.rebuild([], sim.towers, [])
		for item in GameSim.TOWER_COST:
			sim.set_count(p, item, GameSim.TOWER_COST[item])
		var offset: float = GameSim.TOWER_R * GameSim.T + 0.1
		var spots = {"west": Vector2(-GameSim.HALF.x - offset, -100), "east": Vector2(GameSim.HALF.x + offset, -100), "south": Vector2(-100, GameSim.HALF.y + offset)}
		var drift = {"west": Vector2.RIGHT, "east": Vector2.LEFT, "south": Vector2.UP}
		p.pos = spots[wall]
		SimTowers.build_tower(sim, p)
		p.pos += drift[wall] * 2.0
		SimConstruction.tick_tower_construction(sim, p, SimConstruction.TOWER_BUILD_TIME)
		p.pos = SimWorld.move_actor(sim, p.pos, p.pos, 0.3 * GameSim.T)
		check(not SimWorld.inside_base(p.pos), "Building with drift cannot push the builder through the " + wall + " wall")
	sim.towers = [null, null, null]
	sim.construction.clear()
	sim.world.rebuild([], sim.towers, [])
	for item in GameSim.TOWER_COST:
		sim.set_count(p, item, GameSim.TOWER_COST[item])
	p.pos = field
	var original_solids = sim.world.static_solids
	sim.world.static_solids = [[field + Vector2(30, 0), 10.0, true]]
	sim.world.rebuild([], sim.towers, [])
	SimTowers.build_tower(sim, p)
	check(sim.construction.is_empty() and p.note == "Spot blocked", "A tower at the builder's feet rejects overlapping scenery")
	sim.world.static_solids = [[field + Vector2(0, 40), 10.0, true]]
	sim.world.rebuild([], sim.towers, [])
	SimTowers.build_tower(sim, p)
	check(sim.construction.size() == 1, "T-key tower accepts nearby scenery south of a clear spot")
	sim.construction.clear()
	p.tower_build_t = 0.0
	p.pos = field + Vector2(-50, 0)
	SimTowers.build_tower(sim, p, field)
	check(sim.construction.size() == 1, "Menu tower accepts the same clear spot by scenery")
	sim.construction.clear()
	p.tower_build_t = 0.0
	p.pos = field
	sim.world.static_solids = []
	sim.world.rebuild([], sim.towers, [])
	SimTowers.build_tower(sim, p)
	SimConstruction.tick_tower_construction(sim, p, SimConstruction.TOWER_BUILD_TIME)
	check(sim.towers[0] != null, "A tower at the builder's feet can still be built on open ground")
	sim.towers = [null, null, null]
	sim.world.rebuild([], sim.towers, [])
	var wet: Vector2 = Vector2.INF
	for pond in sim.world.ponds:
		if SimTowers.tower_spot_problem(pond.centre, sim.world) == "Need dry land":
			wet = pond.centre
			break
	if wet.is_finite():
		p.pos = wet
		SimTowers.build_tower(sim, p)
	check(wet.is_finite() and sim.construction.is_empty() and p.note == "Need dry land", "T-key tower refuses water on otherwise valid land")
	sim.world.static_solids = original_solids
	sim.world.rebuild([], sim.towers, [])
	sim.phase = "night"

func check_boss(kind: int) -> void:
	var e = reset(GameSim.BOSS, kind)
	var hits = step(3.0)
	var name_: String = SimBosses.boss_title(kind)
	check(hits.size() == 3 and hits.all(func(h): return h[1] == 12), name_ + " attacks a nearby player three times between specials, for 12 per hit")
	check(hits.size() >= 2 and hits[1][0] - hits[0][0] >= 1.19, name_ + " respects the 1.2-second basic cooldown")
	check(hits.size() > 0 and hits.all(func(h): return h[2]), name_ + " exposes the ordinary strike animation in snapshots")
	var p = sim.players[1]
	e.cd = 0.0
	var hp: float = p.hp
	e.act = "charge_wind"
	e.act_t = 2.0
	step(0.5)
	check(p.hp == hp, name_ + " cannot basic-attack during a committed special wind-up")

func check_regular(type: int) -> void:
	var e = reset(type)
	var hits = step(3.0)
	var expected: int = 6 if type == GameSim.GRUNT else 8
	check(hits.size() == 3 and hits.all(func(h): return h[1] == expected), "regular type %d attacks repeatedly with balanced damage, without waiting to be hit" % type)
	check(hits.size() >= 2 and hits[1][0] - hits[0][0] < 1.3, "regular type %d has no old two-second idle gap" % type)
	check(sim.snapshot().en[0][9] or e.cd > 0, "regular type %d remains in a valid strike/cooldown state" % type)

func check_night_tells() -> void:
	for chase in [false, true]:
		var e = reset(GameSim.GRUNT)
		var p = sim.players[1]
		if chase:
			e.state = 1
			e.target = p.id
			e.anchor = e.pos
			p.pos = e.pos + Vector2(0, e.r + 0.5 * GameSim.T)
			SimEnemies.enemy_attack(sim, e, p)
		step(0.05)
		check(e.swing > 0 and p.hp == 1000, "Grunt starts a visible tell before its player hit")
		step(0.25)
		check(p.hp == 1000, "Grunt deals no damage during the first 0.3 seconds of its tell")
		for i in range(3):
			step(0.05)
			if p.hp < 1000:
				break
		check(p.hp == 994 and e.swing > 0, "Grunt hits only after its tell while the swing remains visible")
		check(absf(float(e.cd) - (SimEnemies.GRUNT_ATTACK_INTERVAL - SimEnemies.MELEE_WINDUP)) <= 0.051, "A melee hit leaves the attack interval minus its wind-up")
	var e = reset(GameSim.GRUNT)
	var p = sim.players[1]
	step(0.1)
	p.pos += Vector2(0, 2 * GameSim.T)
	step(0.35)
	check(p.hp == 1000, "A player leaving reach avoids the wound-up melee hit")
	check(absf(float(e.cd) - SimEnemies.GRUNT_ATTACK_INTERVAL * 0.5) <= 0.051, "A missed melee hit leaves half an attack interval of cooldown")
	p.pos = e.pos + Vector2(0, e.r + 0.5 * GameSim.T)
	step(0.65)
	check(e.swing > 0, "A missed melee hit is followed by another tell within one interval")
	e = reset(GameSim.GRUNT)
	p = sim.players[1]
	step(0.1)
	e.stun_until = sim.clock + 0.5
	step(0.05)
	check(p.hp == 1000 and e.swing <= 0, "Stun immediately cancels a pending melee tell without damage")
	step(0.4)
	step(0.1)
	check(e.swing > 0 and p.hp == 1000, "A stunned Grunt tells again before hitting")
	e = reset(GameSim.GRUNT)
	p = sim.players[1]
	var impacts = step(30.0)
	check(impacts.size() >= 29 and impacts.size() <= 30, "Grunt keeps stationary-player damage within five percent over 30 seconds")
	e = reset(GameSim.GRUNT)
	e.home = e.pos
	e.state = 4
	sim.phase = "day"
	p = sim.players[1]
	step(0.05)
	check(p.hp == 994, "Daytime roamer Grunt hits immediately")
	e = reset(GameSim.SPITTER)
	e.home = e.pos
	e.state = 4
	p = sim.players[1]
	p.pos = e.pos + Vector2(0, 4 * GameSim.T)
	step(0.05)
	check(sim.proj.size() == 1, "Daytime roamer Spitter fires immediately")
	sim.phase = "night"

func check_spit_tell_and_interruptions() -> void:
	var e = reset(GameSim.SPITTER)
	var p = sim.players[1]
	p.pos = e.pos + Vector2(0, 4 * GameSim.T)
	step(0.1)
	check(e.swing > 0 and sim.proj.is_empty(), "Night Spitter shows its tell before firing")
	e.root_until = sim.clock + 0.5
	step(0.05)
	check(e.swing <= 0 and sim.proj.is_empty(), "Root immediately cancels a pending spit")
	step(0.4)
	step(0.15)
	check(e.swing > 0 and sim.proj.is_empty(), "Rooted Spitter tells again before firing")
	step(0.4)
	check(sim.proj.size() == 1, "Night Spitter fires after its replacement tell")
	e = reset(GameSim.SPITTER)
	p = sim.players[1]
	p.pos = e.pos + Vector2(0, 4 * GameSim.T)
	step(0.1)
	p.pos = e.pos + Vector2(0, 9 * GameSim.T)
	step(0.35)
	check(sim.proj.is_empty(), "Spitter does not fire if its target leaves range during the tell")

func check_night_spitter_structures() -> void:
	var e = reset(GameSim.SPITTER)
	sim.players[1].state = 2
	e.pos = GameSim.DOOR_POS[0] + GameSim.DOOR_DIR[0] * 4 * GameSim.T
	step(2.0)
	check(sim.doors[0] < GameSim.DOOR_HP, "Unopposed night Spitter damages its door")
	e = reset(GameSim.SPITTER)
	sim.players[1].state = 2
	SimTowers.place_tower(sim, 0, field + Vector2(3 * GameSim.T, 0))
	sim.world.rebuild(sim.nodes, sim.towers, sim.built_walls)
	var tower = sim.towers[0]
	var hp: float = tower.hp
	step(2.0)
	check(tower.hp < hp, "Night Spitter attacks a tower whose light reaches it")
	e = reset(GameSim.SPITTER)
	sim.players[1].state = 2
	e.pos = Vector2.ZERO
	e.state = 3
	step(1.0)
	check(SimPhases.enemy_inside(sim) and sim.base_hp < GameSim.BASE_HP, "A sealed-in Spitter remains counted inside and attacks the generator")
	e = reset(GameSim.SPITTER)
	sim.players[1].state = 2
	sim.doors[0] = 0
	sim.broken[0] = true
	e.pos = GameSim.DOOR_POS[0] + GameSim.DOOR_DIR[0] * 4 * GameSim.T
	e.spd = 2 * GameSim.T
	step(15.0)
	check(SimPhases.enemy_inside(sim) and sim.base_hp < GameSim.BASE_HP, "Spitter enters a breach and damages the generator")
	e = reset(GameSim.SPITTER)
	sim.players[1].state = 2
	e.pos = GameSim.DOOR_POS[0] + GameSim.DOOR_DIR[0] * 8 * GameSim.T
	e.spd = 2 * GameSim.T
	var wall = {"id": 999, "kind": "stone", "pos": e.pos - GameSim.DOOR_DIR[0] * 1.5 * GameSim.T, "vert": true, "hp": 400.0, "maxhp": 400.0}
	sim.built_walls = [wall]
	for i in range(3):
		var directions = [GameSim.DOOR_DIR[0], Vector2.UP, Vector2.DOWN]
		var dir: Vector2 = directions[i]
		sim.built_walls.append({"id": 1000 + i, "kind": "stone", "pos": e.pos + dir * 1.5 * GameSim.T, "vert": i == 0, "hp": 400.0, "maxhp": 400.0})
	sim.world.rebuild(sim.nodes, sim.towers, sim.built_walls)
	sim.audio_events.clear()
	for i in range(160):
		step(0.05)
		if sim.built_walls.any(func(w): return w.hp < 400.0):
			break
	check(sim.built_walls.any(func(w): return w.hp < 400.0), "Night Spitter damages a built wall blocking its path")
	check(sim.audio_events.filter(func(ev): return ev[1] == "spit").size() == 1 and e.swing < 0.4, "A wall spit sounds once and does not restart its swing at impact")

func check_spitter_structure_details() -> void:
	var active_before: Array = sim.active.duplicate()
	sim.active = [0, 1, 2]
	var original_mul: float = SimEnemies.SPITTER_STRUCTURE_DAMAGE_MUL
	for multiplier in [original_mul, original_mul + 0.37]:
		SimEnemies.SPITTER_STRUCTURE_DAMAGE_MUL = multiplier
		var e = reset(GameSim.SPITTER)
		sim.players[1].state = 2
		SimTowers.place_tower(sim, 0, field + Vector2(3 * GameSim.T, 0))
		sim.world.rebuild(sim.nodes, sim.towers, sim.built_walls)
		var tower = sim.towers[0]
		var hp: float = tower.hp
		sim.audio_events.clear()
		step(0.05)
		step(SimEnemies.SPIT_WINDUP)
		check(is_equal_approx(hp - float(tower.hp), float(e.dmg) * multiplier), "One tower spit uses the current structure damage multiplier")
		check(sim.audio_events.filter(func(ev): return ev[1] == "spit").size() == 1 and e.swing < 0.4, "A tower spit sounds once and does not restart its swing at impact")
	SimEnemies.SPITTER_STRUCTURE_DAMAGE_MUL = original_mul
	var e = reset(GameSim.SPITTER)
	sim.players[1].state = 2
	e.pos = GameSim.DOOR_POS[0] + GameSim.DOOR_DIR[0] * 4 * GameSim.T
	sim.audio_events.clear()
	step(0.05)
	step(SimEnemies.SPIT_WINDUP)
	check(sim.doors[0] < GameSim.DOOR_HP and sim.audio_events.filter(func(ev): return ev[1] == "spit").size() == 1 and e.swing < 0.4, "A door spit sounds once and does not restart its swing at impact")
	e = reset(GameSim.SPITTER)
	sim.players[1].state = 2
	e.pos = Vector2.ZERO
	e.state = 3
	sim.audio_events.clear()
	step(0.05)
	step(SimEnemies.SPIT_WINDUP)
	check(sim.base_hp < GameSim.BASE_HP and sim.audio_events.filter(func(ev): return ev[1] == "spit").size() == 1 and e.swing < 0.4, "A generator spit sounds once and does not restart its swing at impact")
	e = reset(GameSim.SPITTER)
	sim.players[1].state = 2
	e.pos = GameSim.DOOR_POS[0] + GameSim.DOOR_DIR[0] * 4 * GameSim.T
	step(0.05)
	var p = sim.players[1]
	p.state = 0
	p.pos = e.pos + Vector2(0, 3 * GameSim.T)
	step(0.1)
	step(SimEnemies.SPIT_WINDUP)
	check(sim.doors[0] == GameSim.DOOR_HP and sim.proj.size() == 1, "A player entering range interrupts a structure tell and becomes the target")
	e = reset(GameSim.SPITTER)
	sim.players[1].state = 2
	e.state = 3
	e.door = 0
	e.pos = GameSim.DOOR_POS[0] + GameSim.DOOR_DIR[0] * 5 * GameSim.T
	e.spd = 2 * GameSim.T
	step(0.05)
	check(e.state == 0 and sim.doors[e.door] > 0, "A Spitter outside a repaired breach returns to a living door")
	e = reset(GameSim.SPITTER)
	p = sim.players[1]
	sim.doors[0] = 0
	sim.broken[0] = true
	e.pos = field
	e.spd = 2 * GameSim.T
	p.pos = field + Vector2(0, 7 * GameSim.T)
	var before: float = e.pos.distance_to(p.pos)
	var max_nav: int = 0
	var used_nav: bool = false
	for i in range(30):
		step(0.05)
		max_nav = maxi(max_nav, sim.enemy_navigation_updates_this_tick)
		used_nav = used_nav or e.has("nav_way")
	check(max_nav <= SimEnemies.ENEMY_NAVIGATION_LIMIT and used_nav and e.pos.distance_to(p.pos) < before, "A Spitter chasing outside after a breach uses budgeted navigation and closes distance")
	e = reset(GameSim.SPITTER)
	sim.players[1].state = 2
	e.pos = GameSim.DOOR_POS[0] + GameSim.DOOR_DIR[0] * 4 * GameSim.T
	e.spd = 2 * GameSim.T
	var door_point: Vector2 = GameSim.DOOR_POS[0] + GameSim.DOOR_DIR[0] * GameSim.T
	var wall = {"id": 990, "kind": "stone", "pos": GameSim.DOOR_POS[0] + GameSim.DOOR_DIR[0] * 2.5 * GameSim.T, "vert": true, "hp": 400.0, "maxhp": 400.0}
	sim.built_walls = [wall]
	sim.world.rebuild(sim.nodes, sim.towers, sim.built_walls)
	check(not SimWorld.line_clear(sim, e.pos, door_point), "The lane wall blocks sight from the front point")
	var since_attack: float = 0.0
	var longest: float = 0.0
	for i in range(200):
		var door_hp: float = sim.doors[0]
		var wall_hp: float = wall.hp
		step(0.05)
		since_attack += 0.05
		if sim.doors[0] < door_hp or wall.hp < wall_hp:
			longest = maxf(longest, since_attack)
			since_attack = 0.0
	longest = maxf(longest, since_attack)
	check((sim.doors[0] < GameSim.DOOR_HP or wall.hp < 400.0) and longest < 5.0, "A Spitter obstructed at the front attacks a wall or door without five idle seconds")
	sim.active = active_before

func check_wrecker_ignores_player() -> void:
	var e = reset(GameSim.WRECKER)
	var p = sim.players[1]
	e.pos = GameSim.DOOR_POS[0] + GameSim.DOOR_DIR[0] * (e.r + 6)
	p.pos = e.pos + GameSim.DOOR_DIR[0] * GameSim.T
	step(2.0)
	check(p.hp == 1000 and is_equal_approx(GameSim.DOOR_HP - float(sim.doors[0]), 32.0), "Night Wrecker ignores a nearby player and attacks the door at full cadence")

func check_spitter() -> void:
	var e = reset(GameSim.SPITTER)
	var p = sim.players[1]
	p.pos = field + Vector2(0, 4 * GameSim.T)
	step(3.0)
	check(sim.proj.size() == 3 and sim.proj.all(func(b): return b.dmg == 6), "Spitter fires every 1.25 seconds with six-damage projectiles")
	# A wall within shooting range must trigger navigation rather than an idle or a shot through it.
	var wall = {"id": 999, "kind": "stone", "pos": field + Vector2(0, 2 * GameSim.T), "vert": false, "hp": 400.0, "maxhp": 400.0}
	sim.built_walls.append(wall)
	sim.world.rebuild([], sim.towers, sim.built_walls)
	e.spd = 2 * GameSim.T
	e.cd = 0
	sim.proj.clear()
	var old: Vector2 = e.pos
	check(not SimWorld.line_clear(sim, old, p.pos), "Spitter test wall actually blocks sight")
	step(0.2)
	check(sim.proj.is_empty() and e.pos.distance_to(old) > 1, "Spitter approaches an obstructed target instead of standing idle or shooting through walls")

func check_safety() -> void:
	var e = reset(GameSim.BOSS, GameSim.IRONHIDE)
	var p = sim.players[1]
	p.pos += Vector2(0, 4 * GameSim.T)
	check(not SimEnemies.melee_attack(sim, e, p) and p.hp == 1000, "boss melee cannot hit outside its reach")
	p.pos = field + Vector2(0, e.r + 0.5 * GameSim.T)
	e.act = "charge_wind"
	check(not SimEnemies.melee_attack(sim, e, p), "boss cannot add a basic hit during a special wind-up")
	e.act = ""
	e.stun_until = sim.clock + 5.0
	step(0.5)
	check(p.hp == 1000, "stunned enemies cannot start ordinary attacks")
	e.stun_until = 0
	p.state = 1
	check(not SimEnemies.melee_attack(sim, e, p), "ordinary melee ignores downed players")
	p.state = 0
	p.inside = true
	check(not SimEnemies.melee_attack(sim, e, p), "an intact base still protects an Engineer inside")
	p.inside = false
	var wall = {"id": 999, "kind": "stone", "pos": field + Vector2(0, 24), "vert": false, "hp": 400.0, "maxhp": 400.0}
	sim.built_walls.append(wall)
	sim.world.rebuild([], sim.towers, sim.built_walls)
	check(not SimWorld.line_clear(sim, e.pos, p.pos) and not SimEnemies.melee_attack(sim, e, p), "ordinary boss attacks cannot pass through solid walls")

func check_structure_damage() -> void:
	var e = reset(GameSim.BOSS, GameSim.VOLTSPIRE)
	e.sig_cd = INF
	sim.players[1].pos = field + Vector2(0, 10 * GameSim.T)
	e.pos = GameSim.DOOR_POS[0] + GameSim.DOOR_DIR[0] * (e.r + 6)
	sim.doors[0] = GameSim.DOOR_HP
	step(4.0)
	check(is_equal_approx(GameSim.DOOR_HP - float(sim.doors[0]), 60.0), "ordinary boss structure hits are 30 damage every two seconds, preserving long-term damage")
	e = reset(GameSim.BOSS, GameSim.EARTHSHAKER)
	e.sig_cd = INF
	e.pos = GameSim.DOOR_POS[0] + GameSim.DOOR_DIR[0] * (e.r + 6)
	sim.players[1].pos = field + Vector2(0, 10 * GameSim.T)
	sim.doors[0] = GameSim.DOOR_HP
	step(4.0)
	check(is_equal_approx(GameSim.DOOR_HP - float(sim.doors[0]), 60.0) and e.act == "", "Earthshaker deals normal 30-damage structure hits without the removed 120-damage door blow")
	e = reset(GameSim.WRECKER)
	e.pos = GameSim.DOOR_POS[0] + GameSim.DOOR_DIR[0] * (e.r + 6)
	sim.players[1].pos = field + Vector2(0, 10 * GameSim.T)
	sim.doors[0] = GameSim.DOOR_HP
	step(2.0)
	check(is_equal_approx(GameSim.DOOR_HP - float(sim.doors[0]), 32.0), "Wrecker deals double structure damage (16 per hit every 1.25s) using the same door/player AI path as Grunt")

func check_sealed_breach_recovery() -> void:
	var e = reset(GameSim.GRUNT)
	sim.players[1].state = 2
	var active_before: Array = sim.active.duplicate()
	sim.active = [0, 1, 2]
	e.door = 1
	e.pos = GameSim.DOOR_POS[0] + GameSim.DOOR_DIR[0] * 2 * GameSim.T
	e.spd = 2 * GameSim.T
	sim.doors[1] = 0.0
	sim.broken[1] = true
	step(0.05)
	check(e.state == 3 and not SimWorld.inside_base(e.pos), "A grunt outside targets the generator when its door breaks")
	sim.doors[1] = SimTacticalItems.field_door_cap(sim, 1)
	step(0.05)
	check(e.state == 0 and e.door == 0, "A grunt outside a sealed base returns to the nearest active door")
	var door_hp: float = sim.doors[0]
	step(3.0)
	check(sim.doors[0] < door_hp, "A grunt attacks its door after the last breach is repaired")
	e = reset(GameSim.GRUNT)
	sim.players[1].state = 2
	e.state = 3
	e.pos = Vector2.ZERO
	step(0.05)
	check(e.state == 3 and sim.base_hp < GameSim.BASE_HP, "A grunt inside a sealed base keeps attacking the generator")
	sim.active = active_before

func check_real_tick_cadence() -> void:
	# The player's immunity runs at 60 Hz while enemies run at 20 Hz. A cooldown must not waste
	# every other strike on the final fraction of a one-second immunity window.
	for type in [GameSim.GRUNT, GameSim.BOSS]:
		var e = reset(type, GameSim.VOLTSPIRE)
		if type == GameSim.BOSS:
			e.sig_cd = INF
		sim.t = 1000
		sim.elapsed = 0
		sim.next_wave = INF
		sim.pending_wave_budget = 0
		sim.boss_spawned = true
		sim.enemy_step_accumulator = 0
		var p = sim.players[1]
		var hits: int = 0
		for frame in range(360):
			var hp: float = p.hp
			sim.tick(1.0 / 60)
			if p.hp < hp:
				hits += 1
		check(hits >= (6 if type == GameSim.GRUNT else 5), "enemy type %d maintains its attack cadence with real 60 Hz player / 20 Hz AI updates (%d hits / 6 s)" % [type, hits])

func check_hunting() -> void:
	check(is_equal_approx(SimBosses.HUNT_RADIUS, 13 * GameSim.T), "boss detection is twice Scout night sight (13 tiles)")
	for kind in range(7):
		var e = reset(GameSim.BOSS, kind)
		var p = sim.players[1]
		var ally = sim.players[2]
		var name_: String = SimBosses.boss_title(kind)
		e.spd = 2 * GameSim.T
		p.pos = field + Vector2(0, 8 * GameSim.T)
		e.nodmg = 99.0
		e.calm = 99.0
		e.anchor = Vector2(9999, 9999)
		step(0.2)
		check(e.state == 1 and e.target == p.id and e.pos.distance_to(p.pos) < field.distance_to(p.pos) - 5, name_ + " hunts an unprovoked player beyond the old eight-tile range, without a leash or calm delay")
		ally.state = 0
		ally.inside = false
		ally.pos = e.pos + Vector2(0, 4 * GameSim.T)
		step(0.05)
		check(e.target == ally.id, name_ + " switches immediately to the nearer living player")
		SimPlayers.hit(sim, e, 10.0, p)
		step(0.05)
		check(e.target == ally.id and SimBosses.boss_target(sim, e) == ally, name_ + " ignores damage threat when choosing both basic and special targets")
		ally.state = 1
		step(0.05)
		check(e.target == p.id, name_ + " skips a downed nearer player")
		p.pos = e.pos + Vector2(0, 14 * GameSim.T)
		step(0.05)
		check(e.state != 1 and e.target == 0, name_ + " returns to structures when every player leaves the detection radius")
		p.pos = e.pos + Vector2(0, 2 * GameSim.T)
		step(0.05)
		check(e.state == 1 and e.target == p.id, name_ + " abandons its structure target as soon as a player comes back")
		p.pos = Vector2.ZERO
		p.inside = true
		e.pos = GameSim.DOOR_POS[0] + GameSim.DOOR_DIR[0] * 3 * GameSim.T
		SimBosses.choose_target(sim, e)
		check(e.pos.distance_to(p.pos) < SimBosses.HUNT_RADIUS and e.state != 1, name_ + " does not chase an unreachable Engineer through an intact base even within detection range")

func check_nearest_structures() -> void:
	var e = reset(GameSim.BOSS, GameSim.IRONHIDE)
	var p = sim.players[1]
	p.state = 2
	e.spd = 2 * GameSim.T
	e.pos = GameSim.DOOR_POS[2] + GameSim.DOOR_DIR[2] * 4 * GameSim.T
	sim.active = [0]
	step(0.05)
	check(e.state == 2 and e.door == 2, "boss chooses the closest intact door, independently of its spawn door or active wave side")
	sim.place_tower(0, e.pos + Vector2(0, 8 * GameSim.T))
	SimBosses.choose_target(sim, e)
	check(e.state == 2, "a nearer base door wins over a farther tower")
	e.pos = field
	sim.towers[0].pos = e.pos + Vector2(0, 7 * GameSim.T)
	step(0.05)
	check(e.state == 5 and e.tw == 0 and e.pos != field, "boss approaches a closer tower even from outside the tower's light")
	e.pos = sim.towers[0].pos + Vector2(0, e.r + 0.7 * GameSim.T)
	e.cd = 0
	step(0.05)
	check(sim.towers[0].hp == GameSim.TOWER_HP - 30 and e.state == 5, "boss attacks its selected tower on reaching it")
	sim.towers[0].hp = 0
	SimBosses.choose_target(sim, e)
	check(e.state == 2, "a destroyed tower is not selected")
	sim.towers = [null, null, null]
	e.pos = GameSim.DOOR_POS[0] + GameSim.DOOR_DIR[0] * 2 * GameSim.T
	sim.doors[0] = 0
	sim.broken[0] = true
	SimBosses.choose_target(sim, e)
	check(e.state == 3 and e.door == 0, "boss chooses the generator through the nearest breach when that route is shorter than intact doors")
	step(4.0)
	check(SimWorld.inside_base(e.pos) and sim.base_hp < GameSim.BASE_HP, "boss crosses the broken door and attacks the generator inside instead of being pushed outside")
	e.pos = Vector2(0, 30)
	SimBosses.choose_target(sim, e)
	check(e.state == 3, "inside the base the nearer generator is selected")
	p.state = 0
	p.inside = true
	p.pos = Vector2(0, -30)
	SimBosses.choose_target(sim, e)
	check(e.state == 1 and e.target == p.id, "a reachable player inside a breached base takes priority over the generator")

func check_no_recovery() -> void:
	for kind in range(7):
		var e = reset(GameSim.BOSS, kind)
		e.spd = 2 * GameSim.T
		sim.players[1].pos = field + Vector2(0, 4 * GameSim.T)
		e.act = "slam_impact" if kind == GameSim.JUGGERNAUT else "sweep_hit" if kind == GameSim.CHAINWARDEN else "slam"
		e.act_t = 0.01
		e.dashed = true
		step(0.05)
		check(e.act == "" and e.pos.distance_to(field) > 1, SimBosses.boss_title(kind) + " resumes pursuing on the very tick its committed animation ends")
	var e = reset(GameSim.BOSS, GameSim.BURROWER)
	e.spd = 2 * GameSim.T
	sim.players[1].pos = field + Vector2(0, 4 * GameSim.T)
	e.surface = field
	e.act = "surface"
	e.act_t = 0.01
	step(0.05)
	check(e.act == "" and e.pos.distance_to(field) > 1, "Burrower resumes movement immediately after surfacing without a climb pause")
	e = reset(GameSim.BOSS, GameSim.PHANTOM)
	e.spd = 2 * GameSim.T
	e.act = "cloak"
	e.act_t = 4.0
	sim.players[1].pos = field + Vector2(0, 14 * GameSim.T)
	step(0.05)
	check(e.act == "" and e.state != 1 and e.pos.distance_to(field) > 1, "Phantom cancels an ambush with no player in range and immediately resumes its structure approach")

func check_juggernaut_skills() -> void:
	for kind in range(7):
		var e = reset(GameSim.BOSS, kind)
		e.special_cd = 0.0
		SimBosses.boss_slam(sim, e, 0.05)
		check((e.act == "slam" and sim.tele.size() == 1) if kind == GameSim.JUGGERNAUT else (e.act == "" and sim.tele.is_empty()), SimBosses.boss_title(kind) + " only Juggernaut can trigger the proximity ground slam")
		if kind != GameSim.JUGGERNAUT:
			SimBosses.start_slam(sim, e)
			check(e.act == "" and sim.tele.is_empty(), SimBosses.boss_title(kind) + " rejects a direct ground-slam request")
	var e = reset(GameSim.BOSS, GameSim.JUGGERNAUT)
	var p = sim.players[1]
	e.cd = INF
	SimBosses.start_slam(sim, e)
	check(sim.snapshot().tele.size() == 1 and sim.snapshot().tele[0][3] == "circle" and sim.snapshot().tele[0][8] == "jugg_slam", "Juggernaut's slam range indicator is visible to clients with the jugg_slam style")
	var before: float = p.hp
	for i in range(16):
		sim.clock += 0.05
		sim.tick_enemies(0.05)
		SimEnemies.tick_tele(sim, 0.05)
	check(p.hp == before and e.act == "slam", "Juggernaut gives the full 0.85-second warning before its slam damages anyone")
	for i in range(2):
		sim.clock += 0.05
		sim.tick_enemies(0.05)
		SimEnemies.tick_tele(sim, 0.05)
	var snap_: Array = sim.snapshot().en[0]
	check(p.hp == before - 40 and e.act == "slam_impact" and float(snap_[13]) < 0.1, "Slam hits once for 40 and keeps the longer ground-impact pose")
	check(EnemyView.boss_skill_animation(snap_)[0] == "slam_hit", "Client chooses the dedicated ground-impact sprite from authoritative timing")
	e = reset(GameSim.BOSS, GameSim.JUGGERNAUT)
	p.pos = field + Vector2(0, 6 * GameSim.T)
	e.next_skill = "charge"
	e.special_cd = 0.0
	step(0.05)
	check(e.act == "charge_wind" and sim.tele[0].kind == "line" and EnemyView.boss_skill_animation(sim.snapshot().en[0])[0] == "charge_wind", "Juggernaut prepares its dash with a line warning and crouching animation")
	check(sim.snapshot().tele.size() == 1 and sim.snapshot().tele[0][3] == "line" and sim.snapshot().tele[0][8] == "jugg_charge", "Juggernaut's charge displays its animated lane range indicator")
	SimBosses.add_telegraph(sim, "arc", field, GameSim.T, 0.0)
	check(sim.snapshot().tele.size() == 2 and sim.snapshot().tele[1][3] == "arc", "Other bosses' ground warnings remain visible")
	step(0.6)
	check(e.act == "charge" and EnemyView.boss_skill_animation(sim.snapshot().en[0])[0] == "charge_run", "Dash uses its own looping full-body animation instead of the normal walk cycle")
	step(1.3)
	check(e.act == "" and e.special_cd > 0 and not sim.tele.any(func(tl): return tl.kind == "circle"), "The dash ends without an automatic slam and starts the shared special cooldown")
	for look in ["slam", "charge_wind"]:
		var early: Array = [50, GameSim.BOSS, field, 100, 100, 35, GameSim.JUGGERNAUT, look, 0.0, false, false, false, 0.95, 99.0]
		var late: Array = early.duplicate()
		late[12] = 0.1
		var first: Array = EnemyView.boss_skill_animation(early)
		var last: Array = EnemyView.boss_skill_animation(late)
		check(float(first[1]) < float(last[1]) and last[0] == first[0], look + " progresses through its wind-up frames with server timing")

func check_hit_reactions() -> void:
	var e = reset(GameSim.BOSS, GameSim.JUGGERNAUT)
	var p = sim.players[1]
	var ally = sim.players[2]
	ally.state = 0
	ally.pos = field + Vector2(0, 5 * GameSim.T)
	SimBosses.start_slam(sim, e)
	SimEnemies.tick_tele(sim, SimBosses.SLAM_WINDUP - 0.01)
	check(not SimPlayers.is_reacting(p), "Slam warning alone never launches a player")
	SimEnemies.tick_tele(sim, 0.02)
	check(p.hp == 960 and SimPlayers.is_reacting(p) and p.hit_kind == "slam", "A confirmed slam hit starts the launch reaction")
	check(not SimPlayers.is_reacting(ally), "A player outside the slam area is never launched")
	var hit: Array = sim.snapshot().hit_reactions[p.id]
	check(hit[1] == "slam" and is_equal_approx(hit[3], 0.7) and sim.snapshot().ps[p.id].size() == 36, "Snapshot sends reaction timing and direction without changing the 36 inventory/player fields")
	var initial: Vector2 = p.pos
	p.move_credit = 1000
	sim.input(p.id, p.pos + Vector2(100, 0), 0.0, true, true, true, p.tp, 500)
	sim.set_count(p, "bandage", 1)
	sim.action(p.id, "bandage", null)
	check(p.pos == initial and not p.atk and not p.inter and not p.ent and p.channel == 0, "Airborne players cannot steer, attack, interact or begin healing")
	for i in range(15):
		sim.clock += 0.05
		SimPlayers.tick_players(sim, 0.05)
	check(not SimPlayers.is_reacting(p) and p.pos.distance_to(initial) > 5 and p.pos.distance_to(initial) <= 0.6 * GameSim.T + 0.01, "Slam moves the player a short distance over time, lands, and restores control")
	sim.input(p.id, p.pos + Vector2(2, 0), 0.0, true, false, false, p.tp, 501)
	check(p.atk, "Normal attack input is accepted again after landing")
	e = reset(GameSim.BOSS, GameSim.JUGGERNAUT)
	p.invuln = 1.0
	SimBosses.start_slam(sim, e)
	SimEnemies.tick_tele(sim, SimBosses.SLAM_WINDUP + 0.01)
	check(p.hp == 1000 and not SimPlayers.is_reacting(p), "Invulnerability blocks both slam damage and launch")
	e = reset(GameSim.BOSS, GameSim.JUGGERNAUT)
	p.pos = field + Vector2(0, 4 * GameSim.T)
	SimBosses.start_slam(sim, e)
	SimEnemies.tick_tele(sim, SimBosses.SLAM_WINDUP + 0.01)
	check(p.hp == 1000 and not SimPlayers.is_reacting(p), "Dodging outside the red circle avoids the launch")
	e = reset(GameSim.BOSS, GameSim.BURROWER)
	SimBosses.add_telegraph(sim, "circle", p.pos, 2 * GameSim.T, 35)
	SimEnemies.tick_tele(sim, SimBosses.TELEGRAPH + 0.01)
	check(p.hp == 965 and not SimPlayers.is_reacting(p), "Another boss's circular attack does not trigger Juggernaut's launch")
	e = reset(GameSim.BOSS, GameSim.JUGGERNAUT)
	e.dash = Vector2(1, 0.25).normalized()
	e.dash_left = 5 * GameSim.T
	e.act = "charge"
	e.act_t = 10.0
	p.pos = field + e.dash * GameSim.T + e.dash.orthogonal() * 8
	initial = p.pos
	SimBosses.tick_charge(sim, e, 0.05)
	check(p.hp == 965 and p.hit_kind == "charge" and Vector2(p.hit_direction).is_equal_approx(e.dash) and p.pos == initial, "Charge starts a directional knockback on impact instead of teleporting the player")
	for i in range(12):
		sim.clock += 0.05
		SimPlayers.tick_players(sim, 0.05)
	var displacement: Vector2 = p.pos - initial
	check(not SimPlayers.is_reacting(p) and displacement.dot(e.dash) > 40 and displacement.length() <= 2 * GameSim.T + 0.01, "Charge throws the player two tiles along the dash over 0.55 seconds")
	e = reset(GameSim.BOSS, GameSim.JUGGERNAUT)
	p.pos = GameSim.DOOR_POS[0] + Vector2(-32, 0)
	SimPlayers.start_hit_reaction(sim, p, "charge", Vector2.RIGHT)
	for i in range(12):
		sim.clock += 0.05
		SimPlayers.tick_players(sim, 0.05)
	check(not SimWorld.inside_base(p.pos), "Knockback cannot throw a player through an intact base door")
	e = reset(GameSim.BOSS, GameSim.JUGGERNAUT)
	p.hp = 10
	SimBosses.start_slam(sim, e)
	SimEnemies.tick_tele(sim, SimBosses.SLAM_WINDUP + 0.01)
	check(p.state == 1 and not SimPlayers.is_reacting(p), "A fatal hit uses the normal downed state without leaving an airborne control lock")
	SimPlayers.reset_player(sim, p)
	check(not SimPlayers.is_reacting(p) and sim.snapshot().hit_reactions.is_empty(), "Respawning clears every hit-reaction state")
	check(is_equal_approx(AnimView.hit_height("slam", 0.5), 36) and is_equal_approx(AnimView.hit_height("charge", 0.5), 16) and absf(AnimView.hit_height("slam", 1)) < 0.001, "Launch and directional throw have distinct heights and both return to ground")

func check_alternating_skills() -> void:
	var e = reset(GameSim.BOSS, GameSim.JUGGERNAUT)
	sim.audio_events.clear()
	var p = sim.players[1]
	e.special_cd = 0.0
	e.cd = INF
	var order: Array = []
	var previous: String = ""
	var completed: float = -99.0
	var gaps: Array = []
	var impact_start: float = -1
	var impact_duration: float = 0
	for frame in range(600):
		# Keep the queued skill reachable while exercising real 20 Hz decisions and telegraph expiry.
		p.pos = e.pos + Vector2(0, (2 if e.next_skill == "slam" and e.act == "" else 6) * GameSim.T)
		p.invuln = 0
		p.hp = 10000
		sim.clock += 0.05
		sim.tick_enemies(0.05)
		SimEnemies.tick_tele(sim, 0.05)
		var act: String = e.act
		if act != previous:
			if act in ["slam", "charge_wind"]:
				order.append(act)
				if completed > 0:
					gaps.append(sim.clock - completed)
			if act == "slam_impact":
				impact_start = sim.clock
			if previous in ["slam_impact", "charge"] and act == "":
				completed = sim.clock
				if previous == "slam_impact":
					impact_duration = sim.clock - impact_start
		previous = act
		if order.size() >= 4 and act == "charge":
			break
	check(order == ["slam", "charge_wind", "slam", "charge_wind"], "Juggernaut strictly alternates slam and charge across four complete selections")
	check(gaps.size() == 3 and gaps.all(func(g): return float(g) >= 2.95), "A shared three-second interval prevents back-to-back specials")
	check(impact_duration >= 0.6, "The boss holds the ground-impact animation for about 0.65 seconds")
	var slam_events: Array = sim.audio_events.filter(func(event): return event[1] == "boss_slam")
	check(slam_events.size() == 2, "Each actual ground impact emits exactly one slam sound, even on a miss (%d impacts)" % slam_events.size())
	var moving = reset(GameSim.BOSS, GameSim.JUGGERNAUT)
	moving.special_cd = 2.0
	moving.spd = 2 * GameSim.T
	p.pos = field + Vector2(0, 5 * GameSim.T)
	step(0.1)
	check(moving.act == "" and moving.pos.distance_to(field) > 1, "The special interval keeps the boss hunting instead of freezing it")

func begin_test_charge(e) -> void:
	e.dash = Vector2.DOWN
	e.dash_left = 10 * GameSim.T
	e.dash_hit = []
	e.special_cd = INF
	SimBosses.boss_act(sim, e, "charge", 10.0)

func check_charge_obstacles() -> void:
	var original_static: Array = sim.world.static_solids
	var e = reset(GameSim.BOSS, GameSim.JUGGERNAUT)
	var rock: Vector2 = field + Vector2(0, 3 * GameSim.T)
	# A decorative rock and an actual harvestable trunk exercise the production collider tagging.
	sim.world.static_solids = original_static.duplicate()
	sim.world.static_solids.append([rock, 20.0, true, false])
	sim.nodes = [{"type": 0, "amount": 5, "pos": field + Vector2(0, 5 * GameSim.T), "radius": 20.0}]
	sim.world.rebuild(sim.nodes, sim.towers, [])
	check(Vector2(SimWorld.move_actor(sim, field, field + Vector2(0, 4 * GameSim.T), e.r)).distance_to(field) < 2 * GameSim.T, "The scenery fixture blocks ordinary movement")
	sim.players[1].pos = field + Vector2(0, 6 * GameSim.T)
	sim.audio_events.clear()
	begin_test_charge(e)
	step(1.15)
	check(e.pos.distance_to(field + Vector2(0, 10 * GameSim.T)) < 1 and e.act == "", "Juggernaut crosses rocks and harvestable trees for the full rush, including the separation pass")
	check(sim.players[1].hp == 965 and sim.nodes[0].amount == 5, "Rushing through scenery still hits the player once and preserves resources")
	check(sim.audio_events.filter(func(event): return event[1] == "boss_charge").size() == 1, "The rush emits exactly one sound at its start")
	sim.nodes.clear()
	sim.world.static_solids = original_static
	for label in ["building", "built wall", "tower"]:
		e = reset(GameSim.BOSS, GameSim.JUGGERNAUT)
		if label == "building":
			sim.world.static_solids = original_static.duplicate()
			sim.world.static_solids.append([rock, 24.0, true])
		elif label == "built wall":
			sim.built_walls = [{"pos": rock, "vert": false}]
		else:
			sim.towers[0] = {"pos": rock, "hp": 100, "slot": 0}
		sim.world.rebuild([], sim.towers, sim.built_walls)
		sim.players[1].pos = field + Vector2(0, 10 * GameSim.T)
		begin_test_charge(e)
		step(1.15)
		check(e.pos.y < rock.y - e.r and e.act == "", "A " + label + " stops Juggernaut's rush")
		sim.world.static_solids = original_static
	e = reset(GameSim.BOSS, GameSim.JUGGERNAUT)
	e.pos = GameSim.DOOR_POS[0] + Vector2.LEFT * 3 * GameSim.T
	begin_test_charge(e)
	e.dash = Vector2.RIGHT
	step(1.15)
	check(e.pos.x < GameSim.DOOR_POS[0].x - e.r and e.act == "", "An intact base door stops the rush instead of allowing entry")
	e = reset(GameSim.BOSS, GameSim.JUGGERNAUT)
	sim.world.static_solids = original_static.duplicate()
	var endpoint: Vector2 = field + Vector2(0, 10 * GameSim.T)
	sim.world.static_solids.append([endpoint, 20.0, true, false])
	sim.world.rebuild([], sim.towers, [])
	begin_test_charge(e)
	step(1.15)
	check(e.act == "" and e.scenery_escape and e.pos.distance_to(endpoint) < 1, "A rush landing inside a rock enables walking out instead of snapping into adjacent rocks")
	sim.world.static_solids = original_static
	sim.world.rebuild([], sim.towers, [])
	check(not WorldGeometry.charge_blocks_sprite("rock_1") and not WorldGeometry.charge_blocks_sprite("lm_palm_0") and not WorldGeometry.charge_blocks_sprite("lm_mangrove_0") and not WorldGeometry.charge_blocks_sprite("lm_rubble_0") and WorldGeometry.charge_blocks_sprite("lm_container_0"), "Sprite classification separates loose scenery and landmark trees from construction")

func check_charge_escape() -> void:
	var original_static: Array = sim.world.static_solids
	for with_wall in [false, true]:
		var e = reset(GameSim.BOSS, GameSim.JUGGERNAUT)
		e.spd = 2 * GameSim.T
		e.cd = INF
		sim.players[1].pos = field + Vector2(0, 22 * GameSim.T)
		sim.world.static_solids = original_static.duplicate()
		# Dense overlapping resource footprints reproduce a limestone farm landing.
		for y in range(9, 15):
			for x in range(-2, 3):
				sim.world.static_solids.append([field + Vector2(x, y) * GameSim.T, 20.0, true, false])
		if with_wall:
			sim.built_walls = [{"pos": field + Vector2(0, 12 * GameSim.T), "vert": false}]
		sim.world.rebuild([], sim.towers, sim.built_walls)
		begin_test_charge(e)
		step(1.15)
		var landing: Vector2 = e.pos
		check(e.act == "" and e.scenery_escape, "Dense resource landing enables escape (%s)" % ("wall" if with_wall else "open"))
		e.special_cd = INF
		step(0.2)
		check(e.pos.y > landing.y + 8, "Boss continues walking after its rush instead of freezing between rocks")
		step(3.8)
		if with_wall:
			check(e.pos.y < field.y + 12 * GameSim.T - e.r, "Escaping a dense rock cluster never permits crossing a built wall")
		else:
			check(e.pos.y > field.y + 16 * GameSim.T and not e.scenery_escape and not SimBosses.ignores_scenery(e), "Boss leaves the limestone cluster and automatically restores normal scenery collision")
		sim.world.static_solids = original_static
	var e = reset(GameSim.BOSS, GameSim.JUGGERNAUT)
	e.spd = 2 * GameSim.T
	e.cd = INF
	e.charge_exit_distance = 2 * GameSim.T
	sim.players[1].pos = field + Vector2(0, 10 * GameSim.T)
	sim.world.static_solids = original_static.duplicate()
	for i in range(16):
		sim.world.static_solids.append([field + Vector2.from_angle(i * TAU / 16) * 80, 20.0, true, false])
	sim.world.rebuild([], sim.towers, [])

	check(not sim.world.overlaps_scenery(e.pos, e.r), "A post-charge landing pocket can be empty but completely surrounded by rocks")
	step(3.0)
	check(e.pos.y > field.y + 140, "A boss trapped in an empty landing pocket detects the blocked route and walks through the surrounding rocks")
	sim.world.static_solids = original_static
	sim.world.rebuild([], sim.towers, [])

func chain_step(seconds: float) -> void:
	for i in range(roundi(seconds / 0.05)):
		sim.clock += 0.05
		SimPlayers.tick_players(sim, 0.05)
		sim.tick_enemies(0.05)
		SimEnemies.tick_tele(sim, 0.05)
		SimBosses.tick_acid_pools(sim)
		SimBossSkills.tick_boss_fx(sim, 0.05)

func check_chainwarden() -> void:
	check(SimBosses.boss_title(GameSim.CHAINWARDEN) == "NOX-02 Chainwarden", "Boss 2 is renamed Chainwarden")
	var e = reset(GameSim.BOSS, GameSim.CHAINWARDEN)
	var p = sim.players[1]
	p.pos = field + Vector2(0, 3 * GameSim.T)
	var behind = sim.players[2]
	behind.state = 0
	behind.invuln = 0
	behind.hp = 1000
	behind.pos = field - Vector2(0, 3.5 * GameSim.T)
	e.next_chain_skill = "sweep"
	e.special_cd = 0.0
	e.cd = INF
	SimChainwarden.tick(sim, e, 0.05)
	check(e.act == "sweep_wind" and sim.tele[0].kind == "arc" and is_equal_approx(sim.tele[0].spread, deg_to_rad(120)), "Sweep winds up a locked 120-degree fan, not a full circle")
	chain_step(0.75)
	check(p.hp == 1000 and not SimPlayers.is_reacting(p), "The sweep respects its full 0.8-second wind-up")
	chain_step(0.1)
	check(p.hp == 982 and p.hit_kind == "stun" and is_equal_approx(p.hit_duration, 1.5), "A player inside the fan takes 18 damage and is stunned for 1.5 seconds")
	check(behind.hp == 1000 and not SimPlayers.is_reacting(behind), "A player behind the boss is outside the sweep")
	var initial: Vector2 = p.pos
	sim.input(1, p.pos + Vector2.RIGHT * 40, 0, true, true, true, p.tp, int(p.input_sequence) + 1)
	check(p.pos == initial and not p.atk and not p.inter and not p.ent, "Stun blocks movement and actions on the authoritative input path")
	check(sim.snapshot().hit_reactions[1][1] == "stun" and AnimView.hit_height("stun", .5) == 0, "Clients receive grounded stun feedback instead of a launch")
	chain_step(1.35)
	check(SimPlayers.is_reacting(p) and p.pos == initial, "The player remains stationary while the stun is active")
	chain_step(0.2)
	check(not SimPlayers.is_reacting(p), "Stun expires after 1.5 seconds without a permanent input lock")
	for offset in [Vector2(0, 4.2 * GameSim.T), Vector2(3 * GameSim.T, 0)]:
		e = reset(GameSim.BOSS, GameSim.CHAINWARDEN)
		p.pos = field + offset
		SimBosses.add_telegraph(sim, "arc", field, SimChainwarden.SWEEP_RANGE, 18, {"ang": PI / 2, "spread": SimChainwarden.SWEEP_ANGLE, "reaction": "stun"})
		SimEnemies.tick_tele(sim, 1.01)
		check(p.hp == 1000 and p.hit_kind == "", "Fan misses players outside its radius or angular edges")
	e = reset(GameSim.BOSS, GameSim.CHAINWARDEN)
	p.pos = field + Vector2(0, 7 * GameSim.T)
	e.special_cd = 0
	e.cd = INF
	SimChainwarden.tick(sim, e, .05)
	check(e.act == "chain_fly" and e.next_chain_skill == "sweep", "Hook fires immediately with no wind-up delay and queues the sweep as the next skill")
	for i in range(12):
		chain_step(.05)
		if p.hit_kind == "pull":
			break
	check(p.hp == 992 and p.hit_kind == "pull" and e.act == "chain_pull", "The fast moving hook hits and starts a timed pull")
	check(sim.snapshot().chains.size() == 1 and sim.snapshot().chains[0][2] == 1, "A hooked player is attached to the visible chain in snapshots")
	var pull_start_dist: float = p.pos.distance_to(e.pos)
	var expected_travel: float = float(p.hit_distance)
	chain_step(.05)
	var moved_early: float = pull_start_dist - p.pos.distance_to(e.pos)
	check(moved_early > 0.0 and moved_early < expected_travel * 0.12, "Pull eases in smoothly instead of snapping the player toward the boss on catch")
	chain_step(.25)
	var moved_mid: float = pull_start_dist - p.pos.distance_to(e.pos)
	check(SimPlayers.is_reacting(p) and moved_mid > expected_travel * 0.4 and moved_mid < expected_travel * 0.75, "Pull glides steadily across the middle of its duration")
	chain_step(.3)
	check(not SimPlayers.is_reacting(p) and p.pos.distance_to(e.pos) < 2 * GameSim.T and p.pos.distance_to(e.pos) >= e.r + .6 * GameSim.T, "Hook draws the player close over half a second without overlapping the boss")
	check(sim.snapshot().chains.is_empty() and e.special_cd > 0, "The tether disappears and the boss uses its shared special cooldown")
	for protection in ["wall", "invulnerable", "fatal", "miss"]:
		e = reset(GameSim.BOSS, GameSim.CHAINWARDEN)
		p.pos = field + Vector2(0, 7 * GameSim.T)
		e.face = PI / 2
		e.chain_tip = field + Vector2(0, e.r + 2)
		e.chain_left = SimChainwarden.HOOK_RANGE
		e.chain_target = -1
		if protection == "wall":
			sim.built_walls = [{"pos": field + Vector2(0, 4 * GameSim.T), "vert": false}]
			sim.world.rebuild([], sim.towers, sim.built_walls)
		elif protection == "invulnerable":
			p.invuln = 1.0
		elif protection == "fatal":
			p.hp = 1
		else:
			p.pos += Vector2(3 * GameSim.T, 0)
		SimBosses.boss_act(sim, e, "chain_fly", 1)
		SimChainwarden.tick_hook(sim, e, .5)
		check(p.hit_kind == "" and e.act != "chain_pull", "Hook respects " + protection + " and never leaves a stuck pull reaction")
	# Collision still applies during the forced movement, even if a wall appears after the hook hits.
	e = reset(GameSim.BOSS, GameSim.CHAINWARDEN)
	p.pos = field + Vector2(0, 7 * GameSim.T)
	SimPlayers.start_hit_reaction(sim, p, "pull", Vector2.UP)
	p.hit_distance = 6 * GameSim.T
	sim.built_walls = [{"pos": field + Vector2(0, 4 * GameSim.T), "vert": false}]
	sim.world.rebuild([], sim.towers, sim.built_walls)
	chain_step(.6)
	check(p.pos.y > field.y + 4 * GameSim.T and not SimPlayers.is_reacting(p), "Pull movement stops at walls and always releases player control")
	e = reset(GameSim.BOSS, GameSim.CHAINWARDEN)
	e.cd = INF
	e.special_cd = 0
	var order: Array = []
	var last: String = ""
	for i in range(520):
		if e.act == "":
			p.pos = e.pos + Vector2(0, 3 * GameSim.T)
		p.hp = 1000
		chain_step(.05)
		if e.act != last and e.act in ["chain_fly", "sweep_wind"]:
			order.append(e.act)
		last = e.act
		if order.size() == 4:
			break
	check(order == ["chain_fly", "sweep_wind", "chain_fly", "sweep_wind"], "Chainwarden strictly alternates its instant hook and fan sweep")
	check(sim.enemies.size() == 1 and not sim.enemies.any(func(x): return x.get("summon", false)), "Boss 2 no longer summons any Grunts")
	for act in ["sweep_wind", "sweep_hit", "chain_wind", "chain_fly", "chain_pull"]:
		e.act = act
		e.act_t = .2
		check(not EnemyView.boss_skill_animation(sim.snapshot().en[0]).is_empty(), act + " selects a dedicated full-body sprite animation")

func check_bio_cannon() -> void:
	var e = reset(GameSim.BOSS, GameSim.BIO_CANNON)
	var p = sim.players[1]
	p.pos = field + Vector2(4 * GameSim.T, 0)
	p.hp = 100
	p.maxhp = 100
	e.sig_cd = 0.0
	e.cd = INF
	chain_step(0.05)
	check(e.act == "glow" and e.next_bio_skill == "pool", "Bio-Cannon opens with its 16-orb barrage and queues the acid pool next")
	chain_step(0.55)
	check(sim.proj.size() == 16 and sim.proj.all(func(b): return b.get("poison", false) and b.get("kind", "") == "orb"), "Bio-Cannon fires 16 poisoning acid orbs after its reduced wind-up")
	# Put a single orb directly into the player to verify poison duration, 2s ticks and anti-heal.
	e.sig_cd = INF
	sim.proj = [{"pos": p.pos - Vector2(6, 0), "vel": Vector2(4 * GameSim.T, 0), "dmg": 12.0, "ttl": 1.0, "kind": "orb", "poison": true}]
	SimEnemies.tick_proj(sim, 0.05)
	check(p.hp == 88 and SimPlayers.is_poisoned(sim, p) and sim.snapshot().poisoned.has(p.id), "Acid orb deals impact damage and applies 5-second poison exposed in snapshots")
	sim.set_count(p, "bandage", 2)
	sim.action(p.id, "bandage", 0)
	check(p.channel == 0.0, "Bandage cannot start while poisoned")
	sim.tactical_areas = [{"pos": p.pos, "owner": p.id, "kind": "heal", "until": sim.clock + 5.0, "next": sim.clock}]
	SimTacticalItems.tick_tactical_items(sim)
	check(p.hp == 88, "Healing flask area does not restore HP while poisoned")
	sim.tactical_areas.clear()
	chain_step(1.9)
	check(p.hp == 88, "Poison waits the full 2 seconds before its first tick")
	chain_step(0.15)
	check(p.hp == 83, "Poison deals -5 HP on its first 2-second tick")
	chain_step(2.0)
	check(p.hp == 78, "Poison deals -5 HP on its second 2-second tick")
	chain_step(1.1)
	check(not SimPlayers.is_poisoned(sim, p) and p.hp == 78, "Poison expires cleanly after 5 seconds without extra ticks")
	sim.action(p.id, "bandage", 0)
	check(p.channel > 0.0, "Healing works normally again once poison expires")
	p.channel = 0.0
	# Second skill: targeted acid pool at the player's standing spot.
	e = reset(GameSim.BOSS, GameSim.BIO_CANNON)
	p.pos = field + Vector2(0, 6 * GameSim.T)
	p.hp = 100
	p.maxhp = 100
	p.invuln = 0.0
	SimPlayers.clear_poison(p)
	e.next_bio_skill = "pool"
	e.sig_cd = 0.0
	e.cd = INF
	var target_spot: Vector2 = Vector2(p.pos)
	chain_step(0.05)
	check(e.act == "acid_lob" and e.next_bio_skill == "barrage" and sim.tele.size() == 1 and Vector2(sim.tele[0].pos).distance_to(target_spot) < 12.0, "Bio-Cannon locks the player's standing position for its acid pool lob")
	check(sim.snapshot().tele[0][7] != null, "Acid lob telegraph sends launch origin for client arc rendering")
	chain_step(0.6)
	check(sim.acid_pools.size() == 1 and sim.snapshot().acid_pools.size() == 1, "Acid lob splashes into a persistent acid pool after its reduced lob time")
	check(p.hp == 85 and SimPlayers.is_poisoned(sim, p), "Standing inside the splash deals impact damage and applies poison")
	# Stepping out and back in refreshes poison and deals pool standing damage.
	var ally = sim.players[2]
	ally.state = 0
	ally.hp = 100
	ally.maxhp = 100
	ally.invuln = 0.0
	SimPlayers.clear_poison(ally)
	ally.pos = Vector2(sim.acid_pools[0].pos) + Vector2(10, 0)
	SimBosses.tick_acid_pools(sim)
	check(ally.hp == 94 and SimPlayers.is_poisoned(sim, ally), "Stepping into an active acid pool deals damage and inflicts poison")
	chain_step(6.2)
	check(sim.acid_pools.is_empty(), "Acid pool expires cleanly after its duration")

func check_remaining_bosses() -> void:
	# NOX-04 Burrower: instant emergence from underground with no surface telegraph delay.
	var eb = reset(GameSim.BOSS, GameSim.BURROWER)
	var pb = sim.players[1]
	pb.pos = field + Vector2(2.0 * GameSim.T, 0)
	pb.hp = 100
	pb.maxhp = 100
	pb.invuln = 0.0
	eb.spd = 2.0 * GameSim.T
	eb.next_burrow_skill = "burrow"
	eb.sig_cd = 0.0
	eb.cd = INF
	chain_step(0.05)
	check(eb.act == "burrow", "Burrower dives underground to chase its target")
	chain_step(0.05)
	check(eb.act == "" and sim.tele.is_empty() and pb.hp == 90 and pb.hit_kind == "launch_short", "Burrower surfaces immediately upon reaching its target for 10 damage without a surface delay")
	check(Vector2(eb.pos).is_equal_approx(Vector2(eb.surface)), "Burrower emerges directly at its mound position without teleport offset")
	check(sim.boss_fx.any(func(fx): return fx.kind == "burrow_pop"), "Instant emergence still spawns the burrow eruption FX")
	# NOX-04 Burrower: Spine Eruption roots and damages along 3 diverging fissures.
	var e = reset(GameSim.BOSS, GameSim.BURROWER)
	var p = sim.players[1]
	p.pos = field + Vector2(5 * GameSim.T, 0)
	p.hp = 100
	p.maxhp = 100
	e.next_burrow_skill = "spines"
	e.sig_cd = 0.0
	e.cd = INF
	chain_step(0.05)
	check(e.act == "spine_wind" and sim.tele.size() == 3 and e.next_burrow_skill == "burrow", "Burrower telegraphs 3 spine fissures and alternates back to burrow")
	chain_step(1.25)
	check(p.hp == 78 and p.hit_kind == "root", "Burrower's Spine Eruption deals 22 damage and roots the target")
	# NOX-05 Earthshaker: Shockwave Fissure + Tremor Ring (Donut AoE safe inside).
	check(SimBosses.boss_title(GameSim.EARTHSHAKER) == "NOX-05 Earthshaker", "Boss 5 is renamed Earthshaker")
	e = reset(GameSim.BOSS, GameSim.EARTHSHAKER)
	p.pos = field + Vector2(4.4 * GameSim.T, 0)
	p.hp = 100
	p.maxhp = 100
	p.invuln = 0.0
	p.hit_kind = ""
	e.sig_cd = 0.0
	e.cd = INF
	chain_step(0.05)
	check(e.act == "quake_wind" and e.next_quake_skill == "ring", "Earthshaker opens with Shockwave Fissure and queues Tremor Ring")
	chain_step(1.3)
	check(p.hp == 74, "Shockwave Fissure blasts deal 26 damage along the line")
	e = reset(GameSim.BOSS, GameSim.EARTHSHAKER)
	p.pos = field + Vector2(4.5 * GameSim.T, 0)
	p.hp = 100
	p.invuln = 0.0
	p.hit_kind = ""
	var inside_safe = sim.players[2]
	inside_safe.state = 0
	inside_safe.hp = 100
	inside_safe.invuln = 0.0
	inside_safe.pos = field + Vector2(1.0 * GameSim.T, 0)
	e.next_quake_skill = "ring"
	e.sig_cd = 0.0
	e.cd = INF
	chain_step(2.0)
	check(p.hp == 76 and inside_safe.hp == 100, "Tremor Ring damages players in the expanding band while leaving the inner circle safe")
	# NOX-06 Phantom: Cloak vanish FX, persistent fast pursuit until catch-up, and halved 0.45s ambush delay.
	var ep = reset(GameSim.BOSS, GameSim.PHANTOM)
	p.pos = field + Vector2(10 * GameSim.T, 0)
	p.hp = 100
	p.invuln = 0.0
	ep.spd = 2.0 * GameSim.T
	ep.next_phantom_skill = "cloak"
	ep.sig_cd = 0.0
	ep.cd = INF
	sim.audio_events.clear()
	chain_step(0.05)
	check(ep.act == "cloak" and sim.boss_fx.any(func(fx): return fx.kind == "phantom_cloak"), "Phantom spawns its vanish FX when entering cloak")
	var start_x: float = float(ep.pos.x)
	chain_step(0.5)
	check(ep.act == "cloak" and ep.pos.x - start_x > 1.45 * GameSim.T, "Cloaked Phantom chases significantly faster than normal speed")
	# Keep player just outside 2 tiles for > 3.5 s to verify cloak never expires until catch-up.
	for _k in range(80):
		p.pos = Vector2(ep.pos) + Vector2(3.5 * GameSim.T, 0)
		chain_step(0.05)
	check(ep.act == "cloak", "Phantom remains cloaked past 3.5s until it actually catches up to the player")
	p.pos = Vector2(ep.pos) + Vector2(1.5 * GameSim.T, 0)
	chain_step(0.05)
	check(ep.act == "ambush" and is_equal_approx(ep.act_t, SimBosses.PHANTOM_AMBUSH_WINDUP), "Phantom uncloaks on catch-up with its halved 0.45s ambush wind-up")
	chain_step(0.5)
	check(sim.audio_events.any(func(ev): return ev[1] == "boss_phantom_slash"), "Phantom emits its dedicated slash sound on ambush strike")
	# NOX-06 Phantom: Mirage Cross spawns flanking clones and applies 30% frost slow.
	e = reset(GameSim.BOSS, GameSim.PHANTOM)
	p.pos = field + Vector2(5 * GameSim.T, 0)
	p.hp = 100
	p.invuln = 0.0
	p.hit_kind = ""
	SimPlayers.clear_poison(p)
	e.next_phantom_skill = "mirage"
	e.sig_cd = 0.0
	e.cd = INF
	chain_step(0.05)
	check(e.act == "mirage_wind" and sim.boss_fx.size() == 1 and e.next_phantom_skill == "cloak", "Phantom winds up Mirage Cross with flanking clones and queues cloak next")
	chain_step(1.4)
	check(p.hp == 80 and SimPlayers.is_slowed(sim, p) and sim.snapshot().slowed.has(p.id), "Mirage Cross deals 20 damage and applies frost slow exposed in snapshots")
	check(SimTacticalItems.player_speed(sim, p) < GameSim.SPEED, "Frost slow reduces authoritative player movement speed")
	# NOX-07 Voltspire: full front damage, 4 sequential Lightning Calls, and 80-deg Arc Beam Sweep.
	check(SimBosses.boss_title(GameSim.VOLTSPIRE) == "NOX-07 Voltspire", "Boss 7 is renamed Voltspire")
	e = reset(GameSim.BOSS, GameSim.VOLTSPIRE)
	e.face = 0.0
	p.pos = field + Vector2(4 * GameSim.T, 0)
	p.hp = 100
	p.invuln = 0.0
	p.hit_kind = ""
	var bhp0: float = float(e.hp)
	SimPlayers.hit(sim, e, 100.0, p)
	check(is_equal_approx(bhp0 - float(e.hp), 100.0), "Voltspire takes full frontal damage without the removed Ironhide passive")
	e.sig_cd = 0.0
	e.cd = INF
	chain_step(0.05)
	check(e.act == "volt_call" and e.next_volt_skill == "beam", "Voltspire opens with Lightning Call and queues Arc Beam Sweep")
	chain_step(1.0)
	check(p.hp == 78 and p.hit_kind == "shock", "Lightning Call strikes the player for 22 damage and brief electric shock")
	e = reset(GameSim.BOSS, GameSim.VOLTSPIRE)
	p.pos = field + Vector2(5 * GameSim.T, 0)
	p.hp = 100
	p.invuln = 0.0
	p.hit_kind = ""
	e.next_volt_skill = "beam"
	e.sig_cd = 0.0
	e.cd = INF
	chain_step(0.05)
	check(e.act == "beam_wind" and e.next_volt_skill == "lightning", "Voltspire telegraphs its Arc Beam Sweep and alternates back to Lightning Call")
	chain_step(1.8)
	check(p.hp == 75 and sim.boss_fx.any(func(x): return x.kind == "arc_beam"), "Arc Beam Sweep sweeps across the player for 25 damage")
