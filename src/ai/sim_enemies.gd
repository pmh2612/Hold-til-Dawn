class_name SimEnemies
extends RefCounted

# Part of GameSim (game_sim.gd); in the C# version this was src/ai/GameSim.Enemies.cs.
# Rules only: the match state lives on GameSim, passed in as `sim`.
static var ENEMY_SPEED_MUL: float = AiSettings.get_current().enemy_speed
static var MELEE_WINDUP: float = AiSettings.get_current().melee_windup
static var SPIT_WINDUP: float = AiSettings.get_current().spit_windup
static var SPITTER_STRUCTURE_DAMAGE_MUL: float = AiSettings.get_current().spitter_structure_damage_mul
static var GRUNT_HUNT_SIGHT: float = AiSettings.get_current().grunt_hunt_sight_tiles * T
static var GRUNT_DOOR_LEASH: float = AiSettings.get_current().grunt_door_leash_tiles * T
static var MAX_HUNTERS_PER_PLAYER: int = AiSettings.get_current().max_hunters_per_player
static var GRUNT_REACQUIRE_DELAY: float = AiSettings.get_current().grunt_reacquire_delay
static var SPITTER_RETREAT: float = AiSettings.get_current().spitter_retreat_tiles * T
static var SPITTER_LEAD: float = AiSettings.get_current().spitter_lead
const ENEMY_NAVIGATION_LIMIT: int = 2
const ROAM_SIGHT = 4.0 * T
const GRUNT_ATTACK_INTERVAL: float = 1.0
const SPITTER_ATTACK_INTERVAL: float = 1.25
const SPIT_SPEED: float = 8 * T
const WRECKER_ATTACK_INTERVAL: float = 1.25

# constants shared with GameSim
const BOSS = GameSim.BOSS
const DOOR_HP = GameSim.DOOR_HP
const GRUNT = GameSim.GRUNT
const HALF = GameSim.HALF
const SPAWN_ALL_SIDES = GameSim.SPAWN_ALL_SIDES
const SPITTER = GameSim.SPITTER
const T = GameSim.T
const WRECKER = GameSim.WRECKER

# --- enemies ------------------------------------------------------------
static func tick_waves(sim: GameSim) -> void:
	if sim.phase != "night" or float(sim.t) <= 0:
		SimNightSpawns.reset_night_spawns(sim)
		return
	if sim.wave == 0 and float(sim.elapsed) >= float(sim.next_wave):
		spawn_wave(sim)
	if sim.boss_night and not sim.boss_spawned and float(sim.elapsed) >= sim.boss_at:
		spawn_boss(sim)
		if sim.boss_spawned:
			return  # keep a regular birth off the boss's creation tick
	SimNightSpawns.tick_pending_night_spawn(sim)
	SimNightSpawns.pull_night_forward(sim)

static func spawn_wave(sim: GameSim) -> void:
	SimNightSpawns.plan_night_wave(sim)

static func spawn(sim: GameSim, ty, door, dist_tiles, any_side = null) -> Variant:
	return spawn_enemy(sim, int(ty), int(door), float(dist_tiles), SPAWN_ALL_SIDES if any_side == null else any_side)

static func spawn_enemy(sim: GameSim, type: int, door: int, distance: float, any_side: bool, position: Vector2 = Vector2.INF) -> Variant:
	var stats = GameSim.ENEMY[type]
	var night_: int = int(sim.k)
	var mode_: int = int(sim.mode)
	var id: int = int(sim.next_id)
	var radius: float = (0.625 if type == WRECKER else 0.5) * T
	var hp: float = SimBalance.enemy_hp(float(stats[0]), night_, mode_)
	var dmg: float = SimBalance.enemy_damage(float(stats[1]), night_, mode_)
	var spd: float = SimBalance.night_speed_tiles(float(stats[2]), night_, mode_) * T * ENEMY_SPEED_MUL
	var pos: Vector2 = spawn_position(sim, door, distance, any_side) if not position.is_finite() else position
	pos = sim.world.resolve_fast(pos, radius)
	var enemy = {"id": id, "type": type, "pos": pos, "hp": hp, "maxhp": hp, "dmg": dmg, "spd": spd, "door": door, "state": 0, "cd": 0.0, "hits": [], "target": 0, "anchor": Vector2.ZERO, "nodmg": 0.0, "r": radius}
	sim.next_id = id + 1
	sim.enemies.append(enemy)
	return enemy

static func spawn_boss(sim: GameSim) -> void:
	var door: int = int(sim.active[sim.rng.randi() % sim.active.size()])
	var at: Vector2 = night_spawn_position(sim, door, BOSS)
	# Retry on a later tick if this bounded search finds no safe place for the full boss body.
	if not at.is_finite(): return
	var e = spawn_enemy(sim, GRUNT, door, 35.0, true, at)
	SimBosses.setup_boss(sim, e, SimBosses.boss_kind_for(sim, sim.k))
	sim.boss_spawned = true
	# the boss is the last enemy of the night's quota
	e.quota = true
	sim.night_spawned += 1
	sim.boss_quota_spawned = 1
	SimPlayers.say(sim, "%s: door %s" % [SimBosses.boss_title(e.kind).to_upper(), GameSim.DOOR_NAMES[door]])

static func boss(sim: GameSim) -> Variant:
	for e in sim.enemies:
		if e.type == BOSS:
			return e
	return null

# Fixed-rate entry for real-time simulation; the explicit TickEnemies(dt) helper retains exact-step semantics.
static func tick_enemy_simulation(sim: GameSim, dt: float) -> void:
	sim.enemy_navigation_updates_this_tick = 0
	sim.enemy_step_accumulator += dt
	if sim.enemy_step_accumulator < sim.enemy_body_interval - 0.000001:
		return
	var step: float = sim.enemy_step_accumulator
	sim.enemy_step_accumulator = 0
	sim.enemy_body_steps += 1
	tick_enemies(sim, step)

static func tick_enemies(sim: GameSim, dt) -> void:
	sim.enemy_navigation_updates_this_tick = 0
	sim.limit_enemy_navigation = true
	# try (GDScript has no exceptions; the body runs unguarded)
	tick_enemy_bodies(sim, dt)
	sim.limit_enemy_navigation = false

static func tick_enemy_bodies(sim: GameSim, dt) -> void:
	# a copy: a Broodmother's summons join the list during the loop
	var frame_dt: float = float(dt)
	var batch = sim.enemy_batch
	var night: bool = sim.phase == "night"
	var players: Array = sim.players.values() if night else []
	var hunters: Dictionary = {}
	batch.clear()
	for enemy in sim.enemies:
		batch.append(enemy)
		if night and enemy.type == GRUNT and enemy.state == 1 and enemy.hp > 0 and not enemy.has("home"):
			hunters[enemy.target] = int(hunters.get(enemy.target, 0)) + 1
	var start: int = 0 if batch.size() == 0 else sim.enemy_think_cursor % batch.size()
	sim.enemy_think_cursor = start + 1
	var index: int = 0
	while index < batch.size():
		dt = frame_dt
		var e = batch[(start + index) % batch.size()]
		var old_pos: Vector2 = Vector2(e.pos)
		e.nav_t = e.get("nav_t", 0.0) - dt
		e.cd -= dt
		e.nodmg += dt
		e.swing = e.get("swing", 0.0) - dt
		if e.has("home") and sim.phase == "day":
			var near: bool = false
			for p in sim.players.values():
				if int(p.get("state")) == 0 and Vector2(p.get("pos")).distance_squared_to(Vector2(e.pos)) < 45 * T * 45 * T:
					near = true
					break
			e.unseen = 0.0 if near else e.get("unseen", 0.0) + float(dt)
			if e.unseen > 25.0:
				e.hp = 0.0
				index += 1
				continue
		var night_regular: bool = night and e.type != BOSS and not e.has("home")
		if night_regular and (e.get("stun_until", 0.0) > sim.clock or e.get("root_until", 0.0) > sim.clock) and e.has("wind_kind"):
			e.erase("wind_kind")
			e.swing = 0.0
		if e.hp <= 0 or e.get("stun_until", 0.0) > sim.clock or (night_regular and e.get("root_until", 0.0) > sim.clock):
			index += 1
			continue
		if e.type == BOSS:
			SimBosses.tick_hunt(sim, e, dt)
			index += 1
			continue
		# a Broodmother's summons vanish with it (BAL-43)
		if e.get("summon", false) and not sim.enemies.any(func(x): return x.id == e.owner and x.hp > 0):
			if night_regular and e.type == GRUNT and e.state == 1:
				hunters[e.target] -= 1
			e.hp = 0.0
			index += 1
			continue
		if night_regular and e.type == SPITTER and e.has("wind_kind") and e.wind_kind not in ["melee", "player"] and night_spitter_player(sim, e) != null:
			e.erase("wind_kind")
			e.swing = 0.0
		if night_regular and e.has("wind_kind"):
			tick_night_windup(sim, e, dt)
			index += 1
			continue
		if e.type == SPITTER:
			tick_spitter(sim, e, dt)
			e.pos = SimWorld.move_actor(sim, old_pos, e.pos, e.r)
			if night_regular:
				tick_night_spitter_blocked(sim, e, old_pos, dt)
				if e.state == 3 and e.get("spitter_moving", false):
					mark_breach_crossing(sim, e, old_pos)
			index += 1
			continue
		if e.state == 4:
			var seen = nearest_player(sim, e.pos, ROAM_SIGHT)
			if seen == null:
				SimRoamers.wander(sim, e, dt)
				e.pos = SimWorld.move_actor(sim, old_pos, e.pos, e.r)
				index += 1
				continue
			e.state = 1
			e.target = seen.id
			e.anchor = e.pos
			e.nodmg = 0.0
			if night_regular and e.type == GRUNT:
				hunters[e.target] = int(hunters.get(e.target, 0)) + 1
		var night_grunt: bool = night_regular and e.type == GRUNT
		var hunting: bool = night_grunt and e.state == 1 and e.get("hunting", false)
		var hunt_clear: bool = false
		var target_p = sim.players.get(e.target) if hunting else null
		if hunting:
			var on_leash: bool = e.pos.distance_squared_to(GameSim.DOOR_POS[e.door]) < GRUNT_DOOR_LEASH * GRUNT_DOOR_LEASH - 0.1
			var reachable: bool = target_p != null and target_p.state == 0 and (not target_p.inside or SimPhases.any_breach(sim))
			if on_leash and reachable:
				hunt_clear = SimWorld.line_clear(sim, e.pos, target_p.pos)
				e.hunt_blind = 0.0 if hunt_clear else float(e.get("hunt_blind", 0.0)) + dt
			if not on_leash or not reachable or e.hunt_blind >= 2.0 - 0.000001 or (hunt_clear and e.get("stuck_t", 0.0) >= 1.75):
				hunters[e.target] -= 1
				e.state = 0
				e.target = 0
				e.erase("hunting")
				e.hunt_after = sim.clock + GRUNT_REACQUIRE_DELAY
				hunting = false
				target_p = null
		e.calm = e.get("calm", 0.0) - dt
		var returning: bool = night_grunt and sim.clock < e.get("hunt_after", 0.0)
		if night_grunt and (e.state == 0 or e.state == 2) and not returning:
			var scan_left: float = float(e.get("hunt_scan", 0.05 * (1 + int(e.id) % 5))) - dt
			if scan_left <= 0.000001:
				target_p = choose_grunt_hunt(sim, e, players, hunters)
				scan_left = maxf(0.0, scan_left + 0.25)
				if target_p != null:
					e.state = 1
					e.target = target_p.id
					e.hunting = true
					e.hunt_blind = 0.0
					e.stuck_t = 0.0
					hunters[e.target] = int(hunters.get(e.target, 0)) + 1
					hunting = true
					hunt_clear = true
			e.hunt_scan = scan_left
		if e.state == 1 and not hunting:
			# FML-09: re-evaluate the top threat every 0.25 s
			var previous_target = e.target
			e.retarget_t = e.get("retarget_t", 0.0) - dt
			if e.retarget_t <= 0:
				e.retarget_t = 0.25
				SimPlayers.retarget(sim, e)
			target_p = sim.players.get(e.target)
			if target_p == null or target_p.state != 0 or target_p.inside and not SimPhases.any_breach(sim) or e.nodmg > 5.0 or e.pos.distance_to(e.anchor) > 12 * T:
				# Roamers return home; regular night enemies resume attacking structures.
				e.state = 4 if e.has("home") else 0
				e.hits.clear()
				target_p = null
				if e.state == 4:
					index += 1
					continue
			if night_grunt and (e.state != 1 or e.target != previous_target):
				hunters[previous_target] -= 1
				if e.state == 1:
					hunters[e.target] = int(hunters.get(e.target, 0)) + 1
		# Regular enemies strike players in reach even while marching to a door or guarding a tower.
		var close_player = null if night_regular and e.type == WRECKER else nearest_player(sim, e.pos, e.r + 0.55 * T)
		if close_player != null:
			if hunting:
				e.stuck_t = 0.0
			if e.cd <= 0:
				if night_regular and e.type == GRUNT:
					start_night_windup(sim, e, "melee", close_player.id, MELEE_WINDUP)
				else:
					melee_attack(sim, e, close_player)
			index += 1
			continue
		if e.state == 0 and sim.phase == "night":
			var lit = SimTowers.tower_in_light(sim, e.pos)
			if lit != null:
				e.state = 5
				e.tw = lit.slot
		if e.state == 5:
			var tw = sim.towers[e.tw]
			if tw == null or tw.hp <= 0:
				e.state = 0
			else:
				if e.pos.distance_to(tw.pos) > e.r + 0.7 * T + 2.0:
					e.pos += (enemy_waypoint(sim, e, tw.pos) - e.pos).normalized() * minf(SimEnemies.movement_speed(sim, e) * dt, e.pos.distance_to(tw.pos))
				elif e.cd <= 0:
					tower_attack(sim, e, tw)
				e.pos = SimWorld.push_out(SimWorld.move_actor(sim, old_pos, e.pos, e.r), e.r)
				index += 1
				continue
		if (e.state == 0 or e.state == 2) and sim.doors[e.door] <= 0:
			e.state = 3
		elif e.state == 3 and not SimPhases.any_breach(sim) and not SimWorld.inside_base(e.pos):
			e.state = 0
			e.door = nearest_active_door(sim, e.pos)
		var door_pos: Vector2 = Vector2(GameSim.DOOR_POS[e.door])
		# anywhere along the door gap
		var near_door: bool = e.pos.distance_to(door_pos) <= e.r + T
		var goal: Vector2 = door_pos + GameSim.DOOR_DIR[e.door] * (e.r + 0.2 * T)
		var arrived = near_door
		var in_base_now: bool = SimWorld.inside_base(e.pos, e.r + 2.0)
		var breach_now: bool = SimPhases.any_breach(sim)
		if e.state == 1:
			goal = target_p.pos
			arrived = e.pos.distance_to(goal) <= e.r + 0.4 * T and (hunt_clear if hunting else SimWorld.line_clear(sim, e.pos, goal))
		elif e.state == 3:
			# through any broken door to the generator
			goal = Vector2.ZERO
			arrived = e.pos.length() <= 2.5 * T and SimWorld.inside_base(e.pos)
		var goal_in_base: bool = SimWorld.inside_base(goal, e.r + 2.0)
		var use_base_nav: bool = in_base_now or ((goal_in_base or e.state == 3) and breach_now)
		var outside: bool = not use_base_nav
		if not arrived:
			var way: Vector2 = goal
			if hunting:
				var walls: Array = SimWorld.outside_navigation_walls if outside else SimWorld.wall_rects(SimWorld.door_mask(sim))
				if not hunt_clear or e.get("stuck_t", 0.0) >= 0.35 or not sim.world.navigation_segment_clear(e.pos, goal, e.r, walls, Vector2.INF):
					way = enemy_waypoint(sim, e, goal, outside)
			elif night_regular and e.state == 3:
				way = breach_waypoint(sim, e, goal)
			else:
				way = base_waypoint(sim, e.pos, goal, float(e.r), int(e.door), float(e.get("stuck_t", 0.0))) if use_base_nav else Vector2(enemy_waypoint(sim, e, goal, true))
			var step_vec: Vector2 = way - e.pos
			if step_vec.length_squared() > 0.0001:
				var speed_step: float = movement_speed(sim, e) * dt
				if night_regular and e.state == 3:
					e.pos += step_vec.limit_length(speed_step)
				else:
					e.pos += step_vec.normalized() * minf(speed_step, maxf(step_vec.length(), minf(speed_step, e.pos.distance_to(goal))))
			if hunting:
				e.pos = door_pos + Vector2(e.pos - door_pos).limit_length(GRUNT_DOOR_LEASH)
		elif e.cd <= 0:
			enemy_attack(sim, e, target_p)
		e.pos = SimWorld.move_actor(sim, old_pos, e.pos, e.r)
		if outside and not SimWorld.inside_base(e.pos, e.r + 2.0):
			e.pos = SimWorld.push_out(e.pos, e.r)
		if night_regular and e.state == 3 and not arrived:
			mark_breach_crossing(sim, e, old_pos)
		tick_blocked(sim, e, old_pos, arrived, dt)
		index += 1
	sim.enemies = sim.enemies.filter(func(e): return e.hp > 0)
	separate(sim)

static func choose_grunt_hunt(sim: GameSim, e, players: Array, hunters: Dictionary) -> Variant:
	var door: Vector2 = GameSim.DOOR_POS[e.door]
	var leash_squared: float = GRUNT_DOOR_LEASH * GRUNT_DOOR_LEASH
	if e.pos.distance_squared_to(door) >= leash_squared:
		return null
	var best = null
	var best_rank: int = -1
	var best_distance: float = INF
	var breached: bool = SimPhases.any_breach(sim)
	for p in players:
		if p.state != 0 or (p.inside and not breached) or p.pos.distance_squared_to(door) > leash_squared or int(hunters.get(p.id, 0)) >= MAX_HUNTERS_PER_PLAYER:
			continue
		var distance: float = e.pos.distance_squared_to(p.pos)
		if distance > GRUNT_HUNT_SIGHT * GRUNT_HUNT_SIGHT:
			continue
		var rank: int = 2 if p.get("repair_kit_t", 0.0) > 0.0 or p.get("revive_p", 0.0) > 0.0 else 1
		if rank == 1:
			for ally in players:
				if ally.id != p.id and ally.state == 0 and p.pos.distance_squared_to(ally.pos) <= 16 * T * T:
					rank = 0
					break
		if rank < best_rank or (rank == best_rank and distance >= best_distance):
			continue
		if SimWorld.line_clear(sim, e.pos, p.pos):
			best = p
			best_rank = rank
			best_distance = distance
	return best

static func breach_waypoint(sim: GameSim, e, goal: Vector2) -> Vector2:
	var door: Vector2 = GameSim.DOOR_POS[e.door]
	var outward: Vector2 = GameSim.DOOR_DIR[e.door]
	if sim.doors[e.door] <= 0 and not SimWorld.inside_base(e.pos, -2.0):
		if in_breach_lane(e.pos - door, outward, e.r):
			return door - outward * (e.r + 0.9 * T)
		if e.pos.distance_squared_to(door) > 9 * T * T:
			# Hold an approach waypoint long enough to pass it before asking the grid again.
			return enemy_waypoint(sim, e, door + outward * (e.r + 0.75 * T))
	return base_waypoint(sim, e.pos, goal, e.r, e.door, float(e.get("stuck_t", 0.0)))

static func in_breach_lane(offset: Vector2, outward: Vector2, radius: float) -> bool:
	var depth: float = offset.dot(outward)
	return depth >= -radius and depth <= radius + 0.85 * T and absf(offset.dot(outward.orthogonal())) <= GameSim.DOOR_GAP

static func mark_breach_crossing(sim: GameSim, e, old_pos: Vector2) -> void:
	var outward: Vector2 = GameSim.DOOR_DIR[e.door]
	if sim.doors[e.door] <= 0 and in_breach_lane(old_pos - GameSim.DOOR_POS[e.door], outward, e.r) and Vector2(e.pos - old_pos).dot(outward) < 0.0:
		e.breach_outward = outward

static func enemy_attack(sim: GameSim, e, p) -> void:
	var boss_: bool = e.type == BOSS
	if e.state == 1:
		if sim.phase == "night" and e.type == GRUNT and not e.has("home") and p != null and e.cd <= 0:
			start_night_windup(sim, e, "melee", p.id, MELEE_WINDUP)
		else:
			melee_attack(sim, e, p)
		return
	if boss_ and (not SimBosses.boss_hits_doors(sim, e) or SimBosses.start_blow(sim, e)):
		return
	damage_door(sim, e, e.dmg)
	e.cd = attack_interval(e)

static func attack_interval(e) -> float:
	if e.type == BOSS:
		return SimBosses.STRUCTURE_INTERVAL
	return WRECKER_ATTACK_INTERVAL if e.type == WRECKER else GRUNT_ATTACK_INTERVAL

static func melee_attack(sim: GameSim, e, p) -> bool:
	if e.cd > 0 or p == null or p.state != 0 or p.inside and not SimPhases.any_breach(sim):
		return false
	if e.pos.distance_squared_to(p.pos) > pow(e.r + 0.55 * T, 2) or not SimWorld.line_clear(sim, e.pos, p.pos):
		return false
	if e.type == BOSS and e.get("act", "") != "":
		return false
	e.face = (p.pos - e.pos).angle()
	SimPlayers.hurt(sim, p, SimBosses.boss_damage(sim, SimBosses.BASIC_DAMAGE) if e.type == BOSS else e.dmg)
	e.cd = SimBosses.BASIC_INTERVAL if e.type == BOSS else attack_interval(e)
	swung(sim, e)
	return true

# An enemy just struck (or spat): the snapshot flags it for 0.4 s so clients play its attack frames.
static func swung(sim: GameSim, e) -> void:
	e.swing = 0.4
	var cue: String = "boss_swing" if e.type == BOSS else "spit" if e.type == SPITTER else "wrecker_atk" if e.type == WRECKER else "growl"
	SimAudio.emit(sim, cue, e.pos, -int(e.id) - 1)

# FML-07: a hit on an intact door also hurts the generator, more as the door degrades; through a broken
# door the damage goes to the generator in full. Wreckers deal double damage to doors and towers.
static func damage_door(sim: GameSim, e, dmg, tell: bool = true) -> void:
	if tell:
		swung(sim, e)
	var d: float = float(dmg * (2.0 if e.type == WRECKER else 1.0))
	if e.state == 3:
		sim.base_hp -= d
	else:
		var x: float = float(1.0 - sim.doors[e.door] / DOOR_HP)
		sim.doors[e.door] = maxf(0.0, sim.doors[e.door] - d)
		sim.base_hp -= 0.3 * d * (1.0 + x)
		sim.door_pause[e.door] = 2.0
		e.state = 2
		if sim.doors[e.door] <= 0 and not sim.broken[e.door]:
			sim.broken[e.door] = true
			SimPlayers.say(sim, "Door %s broken!" % [GameSim.DOOR_NAMES[e.door]])
	# the result screen names the door where the generator took its last hit
	sim.last_door = e.door
	sim.base_hp = maxf(0.0, sim.base_hp)

# MEC-11: an enemy that cannot get past a built wall for a second attacks it (as it would a door).
static func tick_blocked(sim: GameSim, e, old_pos: Vector2, arrived, dt) -> void:
	var stuck: bool = not arrived and e.pos.distance_to(old_pos) < maxf(SimEnemies.movement_speed(sim, e) * dt * 0.3, 0.2)
	e.stuck_t = e.get("stuck_t", 0.0) + dt if stuck else 0.0
	if e.stuck_t < 1.0 or e.cd > 0:
		return
	var w = SimWalls.wall_touching(sim, e.pos, e.r)
	if w != null:
		swung(sim, e)
		SimWalls.damage_wall(sim, e, w, e.dmg)
		e.cd = attack_interval(e)

static func tower_attack(sim: GameSim, e, tw) -> void:
	if e.type == BOSS and (not SimBosses.boss_hits_doors(sim, e) or SimBosses.start_blow(sim, e)):
		return
	damage_tower(sim, e, tw, e.dmg)
	e.cd = attack_interval(e)

static func damage_tower(sim: GameSim, e, tw, dmg, tell: bool = true) -> void:
	if tell:
		swung(sim, e)
	tw.hp = maxf(0.0, tw.hp - dmg * (2.0 if e.type == WRECKER else 1.0))
	# FML-08: a hit blocks repair for 2 s
	tw.pause = 2.0
	if tw.hp <= 0 and not tw.wrecked:
		tw.wrecked = true
		SimPlayers.say(sim, "Tower destroyed")

static func enemy_near(sim: GameSim, pos, radius) -> Variant:
	for e in sim.enemies:
		if e.pos.distance_to(pos) <= radius:
			return true
	return false

static func start_night_windup(sim: GameSim, e, kind: String, target, duration: float) -> void:
	e.wind_kind = kind
	e.wind_target = target
	e.wind_left = duration
	swung(sim, e)
	e.swing = maxf(float(e.swing), duration + 0.15)

static func tick_night_windup(sim: GameSim, e, dt: float) -> void:
	var spit_target = sim.players.get(e.wind_target) if e.wind_kind == "player" else null
	if spit_target != null:
		observe_spit_target(sim, e, spit_target)
	e.wind_left -= dt
	if e.wind_left > 0.00001:
		return
	var kind: String = e.wind_kind
	var target = e.wind_target
	e.erase("wind_kind")
	if e.swing <= 0:
		return
	if kind == "melee":
		var p = sim.players.get(target)
		var valid: bool = p != null and p.state == 0 and (not p.inside or SimPhases.any_breach(sim)) and e.pos.distance_to(p.pos) <= e.r + 0.85 * T and SimWorld.line_clear(sim, e.pos, p.pos)
		if valid:
			SimPlayers.hurt(sim, p, e.dmg)
		e.cd = maxf(0.0, GRUNT_ATTACK_INTERVAL - MELEE_WINDUP) if valid else GRUNT_ATTACK_INTERVAL * 0.5
	elif kind == "player":
		var p = spit_target
		if p != null and p.state == 0 and (not p.inside or SimPhases.any_breach(sim)) and e.pos.distance_to(p.pos) <= 5.5 * T and SimWorld.line_clear(sim, e.pos, p.pos):
			var velocity: Vector2 = e.get("spit_tell_velocity", Vector2.INF)
			var aim: Vector2 = p.pos - e.pos
			if velocity.is_finite():
				var flight_time: float = aim.length() / SPIT_SPEED
				var speed_margin: float = SPIT_SPEED * SPIT_SPEED - velocity.length_squared()
				if speed_margin > 0.0:
					# Solve for when the projectile and the moving target would meet at full lead.
					var along: float = aim.dot(velocity)
					flight_time = (along + sqrt(along * along + speed_margin * aim.length_squared())) / speed_margin
				aim += velocity * minf(flight_time, 1.0) * SPITTER_LEAD
			sim.proj.append({"pos": e.pos, "vel": aim.normalized() * SPIT_SPEED, "dmg": e.dmg, "ttl": 1.0})
		e.cd = maxf(0.0, SPITTER_ATTACK_INTERVAL - SPIT_WINDUP)
	else:
		# shortcut: structure spits land immediately; add projectile target metadata to show travel.
		var dmg: float = e.dmg * SPITTER_STRUCTURE_DAMAGE_MUL
		if kind == "door" and sim.doors[e.door] > 0 and SimWorld.line_clear(sim, e.pos, GameSim.DOOR_POS[e.door] + GameSim.DOOR_DIR[e.door] * T):
			damage_door(sim, e, dmg, false)
		elif kind == "generator" and can_spit_generator(sim, e):
			damage_door(sim, e, dmg, false)
		elif kind == "tower" and target in sim.towers and target.hp > 0 and SimTowers.tower_in_light(sim, e.pos) == target and SimWorld.line_clear(sim, e.pos, target.pos, target.pos):
			damage_tower(sim, e, target, dmg, false)
		elif kind == "wall" and target in sim.built_walls:
			SimWalls.damage_wall(sim, e, target, dmg)
		e.cd = maxf(0.0, SPITTER_ATTACK_INTERVAL - SPIT_WINDUP)

static func observe_spit_target(sim: GameSim, e, p) -> Vector2:
	var velocity: Vector2 = Vector2.INF
	var since_last: float = sim.clock - float(e.get("spit_observed_at", -INF))
	if e.get("spit_observed_target", -1) == p.id and since_last > 0.0 and since_last <= 0.1:
		velocity = (p.pos - e.spit_observed_pos) / since_last
	e.spit_observed_target = p.id
	e.spit_observed_pos = p.pos
	e.spit_observed_at = sim.clock
	return velocity

static func can_spit_generator(sim: GameSim, e) -> bool:
	return e.state == 3 and e.pos.length_squared() <= 5.5 * T * 5.5 * T and SimWorld.inside_base(e.pos) and SimWorld.line_clear(sim, e.pos, Vector2.ZERO, Vector2(0, 0.3 * T - 6))

static func night_spitter_player(sim: GameSim, e) -> Variant:
	var best = nearest_player(sim, e.pos, 8.0 * T, false)
	# Keep a clear generator shot when pursuing a screened player would mean leaving the base.
	if best != null and not SimWorld.inside_base(best.pos) and can_spit_generator(sim, e) and not SimWorld.line_clear(sim, e.pos, best.pos):
		return nearest_player(sim, e.pos, 8.0 * T)
	return best

static func night_spitter_breach_waypoint(sim: GameSim, e, dt: float) -> Vector2:
	var pos: Vector2 = e.pos
	var offset: Vector2 = pos - GameSim.DOOR_POS[e.door]
	var outward: Vector2 = GameSim.DOOR_DIR[e.door]
	var depth: float = offset.dot(outward)
	if sim.active.size() < 2 or sim.doors[e.door] > 0 or depth < -e.r or offset.length_squared() > 9 * T * T:
		e.erase("spit_breach_wait")
		return breach_waypoint(sim, e, Vector2.ZERO)
	var wait: float = e.get("spit_breach_wait", 0.0)
	if wait < 2.0:
		# Include the crowd's separation pushes when measuring progress.
		if pos.distance_squared_to(e.get("spit_breach_origin", Vector2.INF)) > 0.0625 * T * T:
			e.spit_breach_origin = pos
			wait = 0.0
		else:
			wait += dt
		e.spit_breach_wait = wait
		if wait < 2.0:
			return breach_waypoint(sim, e, Vector2.ZERO)
	var visited: Array = e.get("spit_breach_visited", [])
	if e.door not in visited:
		visited.append(e.door)
		e.spit_breach_visited = visited
	var nearest: int = -1
	var distance: float = INF
	for door in sim.active:
		if door != e.door and door not in visited:
			var other_distance: float = pos.distance_squared_to(GameSim.DOOR_POS[door])
			if other_distance < distance:
				nearest = door
				distance = other_distance
	if nearest < 0:
		return breach_waypoint(sim, e, Vector2.ZERO)
	# Clear the old threshold before routing around the outpost to another door.
	if depth < e.r + GameSim.WALL_OUT + 2.0:
		return pos + outward * T
	e.door = nearest
	e.state = 0
	e.spitter_moving = false
	e.erase("spit_breach_wait")
	e.erase("nav_way")
	return pos

static func tick_night_spitter(sim: GameSim, e, dt: float) -> void:
	var in_base: bool = SimWorld.inside_base(e.pos, e.r + 2.0)
	if e.state != 3 and sim.doors[e.door] <= 0:
		e.state = 3
	elif e.state == 3 and not SimPhases.any_breach(sim) and not SimWorld.inside_base(e.pos):
		e.state = 0
		e.door = nearest_active_door(sim, e.pos)
	var best = night_spitter_player(sim, e)
	var goal: Vector2
	var kind: String = ""
	var target = null
	var arrived: bool = false
	var velocity: Vector2 = Vector2.INF
	if best != null:
		velocity = observe_spit_target(sim, e, best)
		goal = best.pos
		var distance: float = e.pos.distance_to(goal)
		arrived = distance <= 5.5 * T and SimWorld.line_clear(sim, e.pos, goal)
		if distance < SPITTER_RETREAT and (e.cd > 0 or not arrived):
			var front: Vector2 = GameSim.DOOR_POS[e.door] + GameSim.DOOR_DIR[e.door] * 4 * T
			var rear: Vector2 = e.pos + Vector2(goal).direction_to(e.pos) * movement_speed(sim, e) * dt
			var step_to: Vector2 = SimWorld.move_actor(sim, e.pos, rear, e.r)
			if step_to.distance_squared_to(front) <= 64 * T * T and step_to.distance_squared_to(goal) > distance * distance + 0.01:
				e.pos = step_to
				e.spitter_moving = false
				e.stuck_t = 0.0
				e.erase("spit_breach_wait")
				e.retreat_front = front
				return
		kind = "player"
		target = best.id
	else:
		var tower = SimTowers.tower_in_light(sim, e.pos)
		if tower != null and SimWorld.line_clear(sim, e.pos, tower.pos, tower.pos):
			goal = tower.pos
			kind = "tower"
			target = tower
			arrived = true
		elif e.state == 3:
			goal = Vector2.ZERO
			kind = "generator"
			arrived = can_spit_generator(sim, e)
		else:
			goal = Vector2(GameSim.DOOR_POS[e.door] + GameSim.DOOR_DIR[e.door] * T)
			kind = "door"
			arrived = e.pos.distance_to(goal) <= 5.5 * T and SimWorld.line_clear(sim, e.pos, goal)
	e.spitter_moving = not arrived
	if kind != "generator" or arrived:
		e.erase("spit_breach_wait")
	if arrived and kind in ["generator", "door"]:
		e.erase("spit_breach_visited")
	if arrived:
		e.stuck_t = 0.0
		if e.cd <= 0:
			if kind == "player":
				e.spit_tell_velocity = velocity
			start_night_windup(sim, e, kind, target, SPIT_WINDUP)
		return
	var use_base: bool = in_base or ((kind == "generator" or SimWorld.inside_base(goal, e.r + 2.0)) and SimPhases.any_breach(sim))
	var way: Vector2
	if kind == "generator":
		way = night_spitter_breach_waypoint(sim, e, dt)
	else:
		way = base_waypoint(sim, e.pos, goal, float(e.r), int(e.door), float(e.get("stuck_t", 0.0))) if use_base else Vector2(enemy_waypoint(sim, e, goal))
	var step_v: Vector2 = way - e.pos
	if step_v.length_squared() > 0.0001:
		e.pos += step_v.limit_length(movement_speed(sim, e) * dt)
	if not use_base:
		e.pos = SimWorld.push_out(e.pos, e.r)

static func tick_night_spitter_blocked(sim: GameSim, e, old: Vector2, dt: float) -> void:
	if not e.get("spitter_moving", false):
		return
	var stuck: bool = e.pos.distance_to(old) < maxf(SimEnemies.movement_speed(sim, e) * dt * 0.3, 0.2)
	e.stuck_t = e.get("stuck_t", 0.0) + dt if stuck else 0.0
	if e.stuck_t >= 1.0 and e.cd <= 0:
		var wall = SimWalls.wall_touching(sim, e.pos, e.r)
		if wall != null:
			start_night_windup(sim, e, "wall", wall, SPIT_WINDUP)

static func tick_spitter(sim: GameSim, e, dt) -> void:
	if sim.phase == "night" and not e.has("home"):
		tick_night_spitter(sim, e, dt)
		return
	var best = nearest_player(sim, e.pos, ROAM_SIGHT if e.state == 4 else 8.0 * T, false)
	var bd: float = best.pos.distance_to(e.pos) if best != null else INF
	var in_base_now: bool = SimWorld.inside_base(e.pos, e.r + 2.0)
	if best == null and e.state == 4:
		SimRoamers.wander(sim, e, dt)
	elif best == null:
		var front: Vector2 = Vector2(GameSim.DOOR_POS[e.door] + GameSim.DOOR_DIR[e.door] * 4 * T)
		if e.pos.distance_to(front) > 0.5 * T:
			var way: Vector2 = base_waypoint(sim, e.pos, front, float(e.r), int(e.door), float(e.get("stuck_t", 0.0))) if in_base_now else Vector2(enemy_waypoint(sim, e, front))
			var step_v: Vector2 = way - e.pos
			if step_v.length_squared() > 0.0001:
				e.pos += step_v.normalized() * SimEnemies.movement_speed(sim, e) * dt
			if not in_base_now:
				e.pos = SimWorld.push_out(e.pos, e.r)
	elif bd > 5.5 * T or not SimWorld.line_clear(sim, e.pos, best.pos):
		var use_base: bool = in_base_now or (SimWorld.inside_base(best.pos, e.r + 2.0) and SimPhases.any_breach(sim))
		var way: Vector2 = base_waypoint(sim, e.pos, best.pos, float(e.r), int(e.door), float(e.get("stuck_t", 0.0))) if use_base else Vector2(enemy_waypoint(sim, e, best.pos))
		var step_v: Vector2 = way - e.pos
		if step_v.length_squared() > 0.0001:
			e.pos += step_v.normalized() * SimEnemies.movement_speed(sim, e) * dt
		if not use_base:
			e.pos = SimWorld.push_out(e.pos, e.r)
	elif e.cd <= 0:
		e.cd = SPITTER_ATTACK_INTERVAL
		swung(sim, e)
		sim.proj.append({"pos": e.pos, "vel": (best.pos - e.pos).normalized() * 8 * T, "dmg": e.dmg, "ttl": 1.0})

static func nearest_player(sim: GameSim, pos, radius, require_sight: bool = true) -> Variant:
	var best = null
	var bd = radius
	for p in sim.players.values():
		# an Engineer inside the base can only be reached through a broken door
		if p.state == 0 and (not p.inside or SimPhases.any_breach(sim)):
			var d: float = float(p.pos.distance_to(pos))
			if d <= bd and (not require_sight or SimWorld.line_clear(sim, pos, p.pos)):
				bd = d
				best = p
	return best

static func nearest_active_door(sim: GameSim, pos) -> Variant:
	var best: int = int(sim.active[0])
	for i in sim.active:
		if pos.distance_to(GameSim.DOOR_POS[i]) < pos.distance_to(GameSim.DOOR_POS[best]):
			best = i
	return best

static func tick_proj(sim: GameSim, dt) -> void:
	for b in sim.proj:
		var start: Vector2 = Vector2(b.pos)
		var end_: Vector2 = start + b.vel * minf(dt, maxf(0.0, b.ttl))
		var first = SimWorld.obstacle_hit(sim, start, end_, 3.5)
		var victim = null
		for p in sim.players.values():
			if p.state != 0:
				continue
			var hit_ = WorldGeometry.circle_hit(start, end_, p.pos, 0.5 * T + 3.5)
			if hit_ < first:
				first = hit_
				victim = p
		b.pos = start.lerp(end_, first) if first < INF else end_
		b.ttl -= dt
		if first < INF:
			if victim != null:
				var hp_before: float = float(victim.hp)
				SimPlayers.hurt(sim, victim, b.dmg)
				if b.get("poison", false) and int(victim.state) == 0 and float(victim.hp) < hp_before:
					SimPlayers.apply_poison(sim, victim)
			b.ttl = 0.0
	sim.proj = sim.proj.filter(func(b): return b.ttl > 0)

static func tick_tele(sim: GameSim, dt) -> void:
	for tl in sim.tele:
		tl.t -= dt
		if tl.t <= 0 and tl.dmg > 0:
			if tl.get("reaction", "") == "slam":
				var boss_id: int = int(tl.get("boss_id", -1))
				for boss in sim.enemies:
					if int(boss.id) == boss_id:
						boss.slam_at = sim.clock
						break
				SimAudio.emit(sim, "boss_slam", Vector2(tl.pos), -boss_id - 1)
			for p in sim.players.values():
				var d: Vector2 = Vector2(p.pos - tl.pos)
				var in_: bool = d.length() <= tl.r
				if in_ and tl.kind == "arc":
					in_ = absf(angle_difference(float(tl.ang), d.angle())) <= tl.spread / 2
				if in_ and (tl.get("reaction", "") not in ["stun", "slam"] and tl.get("fx_style", "") != "phantom" or SimWorld.line_clear(sim, tl.pos, p.pos)):
					var hp_before: float = p.hp
					SimPlayers.hurt(sim, p, tl.dmg)
					if p.hp < hp_before and p.state == 0 and tl.get("reaction", "") in ["slam", "launch_short"]:
						SimPlayers.start_hit_reaction(sim, p, Cs.s(tl.get("reaction", "")), Vector2(p.pos - tl.pos))
					elif p.hp < hp_before and p.state == 0 and tl.get("reaction", "") == "stun":
						SimPlayers.start_hit_reaction(sim, p, "stun", Vector2.ZERO)
	sim.tele = sim.tele.filter(func(tl): return tl.t > 0)

static func separate(sim: GameSim) -> void:
	# Typed: with dozens of enemies at night this ran every tick on dynamic dictionaries. Same cells, same
	# pairs in the same order and the same pushes as before.
	var n: int = sim.enemies.size()
	if sim.sep_pos.size() < n:
		sim.sep_pos = Cs.arr(n, Vector2.ZERO)
		sim.sep_r = Cs.arr(n, 0.0)
	for i in range(n):
		var e = sim.enemies[i]
		sim.sep_pos[i] = Vector2(e.pos)
		sim.sep_r[i] = float(e.r)
	# Broad phase: circles cover every overlapping cell, including negative coordinates.
	for list in sim.sep_cells.values():
		list.clear()
	sim.sep_pairs.clear()
	sim.sep_seen.clear()
	for i in range(n):
		var lo = Vector2i(((sim.sep_pos[i] - Vector2.ONE * sim.sep_r[i]) / 64.0).floor())
		var hi = Vector2i(((sim.sep_pos[i] + Vector2.ONE * sim.sep_r[i]) / 64.0).floor())
		for y in range(lo.y, hi.y + 1):
			for x in range(lo.x, hi.x + 1):
				var cell = Vector2i(x, y)
				var in_ = sim.sep_cells.get(cell, null)
				if not sim.sep_cells.has(cell):
					in_ = []
					sim.sep_cells[cell] = in_
				for j in in_:
					if Cs.set_add(sim.sep_seen, [j, i]):
						sim.sep_pairs.append([j, i])
				in_.append(i)
	# cells nobody stood in this tick are dropped, so the table does not grow all night
	if sim.sep_cells.size() > 4 * n + 64:
		var empty = []
		for cell in sim.sep_cells:
			var list = sim.sep_cells[cell]
			if list.size() == 0:
				empty.append(cell)
		for cell in empty:
			sim.sep_cells.erase(cell)
	for _it1 in sim.sep_pairs:
		var a = _it1[0]
		var b = _it1[1]
		if SimBosses.ignores_scenery(sim.enemies[a]) or SimBosses.ignores_scenery(sim.enemies[b]):
			continue
		var d: Vector2 = sim.sep_pos[b] - sim.sep_pos[a]
		var need: float = sim.sep_r[a] + sim.sep_r[b]
		if d.length_squared() >= need * need:
			continue
		var length: float = d.length()
		var normal: Vector2 = d / length if length > 0.001 else Vector2.RIGHT
		var push: Vector2 = normal * (need - length) * 0.5
		sim.sep_pos[a] -= push
		sim.sep_pos[b] += push
	# Resolve scenery once per body after all pair corrections, not once per pair.
	for i in range(n):
		var e = sim.enemies[i]
		var separated: Vector2 = sim.sep_pos[i]
		if e.has("breach_outward"):
			# Preserve sideways spacing and forwards pushes as bodies move through the gap.
			var outward: Vector2 = e.breach_outward
			separated -= outward * maxf(0.0, (separated - e.pos).dot(outward))
			e.erase("breach_outward")
		if e.has("retreat_front"):
			if separated.distance_squared_to(e.retreat_front) > 64 * T * T:
				separated = e.pos
			e.erase("retreat_front")
		if sim.phase == "night" and e.get("hunting", false) and not e.has("home"):
			var door: Vector2 = GameSim.DOOR_POS[e.door]
			separated = door + (separated - door).limit_length(GRUNT_DOOR_LEASH)
		e.pos = SimWorld.move_actor(sim, separated, separated, sim.sep_r[i], SimBosses.ignores_scenery(e))

static func spawn_pos(sim: GameSim, door, dist_tiles, any_side) -> Variant:
	return spawn_position(sim, int(door), float(dist_tiles), any_side)

const NIGHT_SPAWN_MIN: float = 25.0 * T
const NIGHT_SPAWN_MAX: float = 35.0 * T
const NIGHT_SPAWN_TRIES: int = 48

static func night_spawn_position(sim: GameSim, door: int, type: int, min_distance: float = NIGHT_SPAWN_MIN, max_distance: float = NIGHT_SPAWN_MAX, off_camera: bool = false) -> Vector2:
	var centre: Vector2 = GameSim.DOOR_POS[door]
	var radius: float = (1.1 if type == BOSS else 0.625 if type == WRECKER else 0.5) * T
	var angle: float = sim.rng.randf_range(0.0, TAU)
	for i in NIGHT_SPAWN_TRIES:
		# Uniform area within the annulus, with a bounded search across all directions.
		var distance: float = max_distance if type == BOSS else sqrt(sim.rng.randf_range(min_distance * min_distance, max_distance * max_distance))
		var at: Vector2 = centre + Vector2.from_angle(angle + i * 2.399963) * distance
		if not IslandMap.on_land(at, radius + 4.0) or SimWorld.inside_base(at, radius): continue
		if WorldCave.is_cave_interior(sim.world, at) or WorldWeatherStation.is_weather_interior(sim.world, at): continue
		if Vector2(sim.world.resolve_fast(at, radius)).distance_squared_to(at) > 0.01: continue
		if sim.players.values().any(func(p): return p.state == 0 and Vector2(p.pos).distance_squared_to(at) < pow(1.5 * T, 2)): continue
		if off_camera and sim.players.values().any(func(p): return p.state == 0 and absf(p.pos.x - at.x) < SimRoamers.VIEW_HALF.x + 2 * T and absf(p.pos.y - at.y) < SimRoamers.VIEW_HALF.y + 2 * T): continue
		if sim.enemies.any(func(e): return e.hp > 0 and Vector2(e.pos).distance_squared_to(at) < pow(float(e.r) + radius + 4.0, 2)): continue
		if type != BOSS and not night_spawn_reachable(sim.world, at, centre + GameSim.DOOR_DIR[door] * 4 * T, radius): continue
		return at
	return Vector2.INF

static func night_spawn_reachable(world: WorldGeometry, at: Vector2, front: Vector2, radius: float) -> bool:
	var walls: Array = SimWorld.outside_navigation_walls
	if world.navigation_segment_clear(at, front, radius, walls, Vector2.INF):
		return true
	var grid: AStarGrid2D = world.get_navigation_grid(radius, walls).grid
	var start: Vector2i = world.open_cell_fast(grid, at)
	var finish: Vector2i = world.open_cell_fast(grid, front)
	# A fitting body can still be trapped on the wrong side of the nearest grid point.
	if not world.navigation_segment_clear(at, Vector2(start) * T, radius, walls, Vector2.INF):
		return false
	var path: PackedVector2Array = grid.get_point_path(start, finish)
	if path.is_empty():
		return false
	for i in range(1, path.size()):
		if not world.navigation_segment_clear(path[i - 1], path[i], radius, walls, Vector2.INF):
			return false
	return true

# Slow movement only; attack cooldowns and special timers still run in real time.
static func movement_speed(sim: GameSim, e) -> float:
	var mul: float = 0.75 if float(e.get("slow_until", 0.0)) > float(sim.clock) else 1.0
	if float(e.get("poison_slow_until", 0.0)) > float(sim.clock):
		mul = minf(mul, SimTacticalItems.POISON_SPEED_MUL)
	return float(e.spd) * mul

static func spawn_position(sim: GameSim, door: int, distance: float, any_side: bool) -> Vector2:
	var random = sim.rng
	if not any_side:
		var direction: Vector2 = Vector2(GameSim.DOOR_DIR[door])
		var at: Vector2 = Vector2(GameSim.DOOR_POS[door]) + direction * distance * T + Vector2(-direction.y, direction.x) * random.randf_range(-5.0, 5.0) * T
		return IslandMap.pull_inland(at, 2 * T)
	var dir: Vector2 = Vector2.from_angle(random.randf() * TAU)
	var pos: Vector2 = dir * (distance * T + Vector2(HALF).length())
	while float(SimWorld.wall_dist(pos)) < distance * T:
		pos += dir * T
	return pos

# Guided navigation through broken base doors and around interior furniture so enemies never wedge on door jambs or tables.
static func base_waypoint(sim: GameSim, from: Vector2, goal: Vector2, radius: float, preferred_door: int = -1, stuck_t: float = 0.0) -> Vector2:
	var from_in: bool = SimWorld.inside_base(from, -2.0)
	var goal_in: bool = SimWorld.inside_base(goal, 2.0)
	var walls = SimWorld.wall_rects(SimWorld.door_mask(sim))
	if from_in != goal_in:
		var door: int = -1
		if preferred_door >= 0 and preferred_door < 3 and float(sim.doors[preferred_door]) <= 0.0:
			door = preferred_door
		var best_d: float = INF
		if door < 0:
			for i in range(3):
				if float(sim.doors[i]) <= 0.0:
					var d_score: float = from.distance_to(GameSim.DOOR_POS[i]) + GameSim.DOOR_POS[i].distance_to(goal)
					if d_score < best_d:
						best_d = d_score
						door = i
		if door >= 0:
			var dp: Vector2 = Vector2(GameSim.DOOR_POS[door])
			var dd: Vector2 = Vector2(GameSim.DOOR_DIR[door])
			var side_offset: float = absf((from - dp).dot(dd.orthogonal()))
			var along_out: float = (from - dp).dot(dd)
			var outer_pt: Vector2 = dp + dd * (radius + 0.75 * T)
			var inner_pt: Vector2 = dp - dd * (radius + 0.9 * T)
			if not from_in:
				# Approach the exact centreline outside the broken doorway, then step straight through.
				if along_out > radius + 0.85 * T or side_offset > 0.45 * T:
					return SimWorld.navigate(sim, from, outer_pt, radius, true)
				return inner_pt
			else:
				# Exiting the base: line up with the interior threshold first, routing via open centre if furniture blocks.
				var along_in: float = -along_out
				if along_in > radius + 0.95 * T or side_offset > 0.45 * T:
					if sim.world.navigation_segment_clear(from, inner_pt, radius, walls, Vector2.INF):
						return inner_pt
					if from.length() > 1.0 * T:
						return Vector2.ZERO
					return SimWorld.navigate(sim, from, inner_pt, radius, false)
				return outer_pt
	# Both inside the base (or no broken door): steer cleanly around interior furniture.
	if sim.world.navigation_segment_clear(from, goal, radius, walls, goal):
		return goal
	if from_in and from.length() > 1.1 * T and sim.world.navigation_segment_clear(from, Vector2.ZERO, radius, walls, Vector2.INF):
		return Vector2.ZERO
	var way: Vector2 = Vector2(SimWorld.navigate(sim, from, goal, radius, false))
	if way.distance_squared_to(from) < 16.0 or stuck_t >= 0.35:
		# Unstick steering: nudge toward open base centre plus a gentle tangent toward the goal.
		var to_center: Vector2 = -from
		var to_goal: Vector2 = goal - from
		var dir: Vector2 = (to_center.normalized() * 0.65 + to_goal.normalized() * 0.55)
		if dir.length_squared() < 0.01:
			dir = Vector2.DOWN
		return from + dir.normalized() * T
	return way

static func enemy_waypoint(sim: GameSim, e, goal, outside = null) -> Variant:
	if outside == null: outside = true
	if e.get("nav_t", 0.0) <= 0 or not e.has("nav_way") or e.pos.distance_to(e.nav_way) < 4.0 or e.get("nav_revision", -1) != sim.world.revision or e.get("nav_outside", true) != outside or e.get("nav_goal", Vector2.INF).distance_to(goal) > T:
		if sim.limit_enemy_navigation and sim.enemy_navigation_updates_this_tick >= ENEMY_NAVIGATION_LIMIT:
			# Never follow an obsolete route through newly built walls; wait for a fair turn instead.
			return e.nav_way if e.has("nav_way") and e.get("nav_revision", -1) == sim.world.revision and e.get("nav_outside", true) == outside and e.pos.distance_to(e.nav_way) >= 4.0 else e.pos
		sim.enemy_navigation_updates_this_tick += 1
		e.nav_way = SimWorld.navigate(sim, e.pos, goal, e.r, outside)
		e.nav_goal = goal
		e.nav_revision = sim.world.revision
		e.nav_outside = outside
		e.nav_t = 0.4 + int(e.id) % 7 * 0.03
	return e.nav_way
