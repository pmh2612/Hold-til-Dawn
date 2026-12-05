class_name SimNightSpawns
extends RefCounted

# Part of GameSim (game_sim.gd); in the C# version this was src/ai/GameSim.NightSpawns.cs.
# Rules only: the match state lives on GameSim, passed in as `sim`.
static var SPAWN_MUL: float = AiSettings.get_current().spawn_multiplier
static var NIGHT_ALIVE_CAP = [12, 16, 20, 24, 28]

# constants shared with GameSim
const BOSS = GameSim.BOSS

static var REGULAR_QUOTA = AiSettings.get_current().night_regular_quota
static var CREW_FACTOR = AiSettings.get_current().crew_budget_factor
static var MAX_ACTIVE_DOORS = AiSettings.get_current().max_active_doors_by_crew
static var TYPE_WEIGHTS = [AiSettings.get_current().grunt_weight, AiSettings.get_current().spitter_weight, AiSettings.get_current().wrecker_weight]
static var STREAM_RAMP: float = AiSettings.get_current().stream_ramp
static var MIN_SPACING: float = AiSettings.get_current().stream_min_spacing
static var EN_ROUTE_FLOOR_BY_CREW = AiSettings.get_current().en_route_floor_by_crew
static var CONTACT_RADIUS: float = AiSettings.get_current().contact_radius_tiles * GameSim.T
static var TOPUP_MIN: float = AiSettings.get_current().topup_ring_min_tiles * GameSim.T
static var TOPUP_MAX: float = AiSettings.get_current().topup_ring_max_tiles * GameSim.T

static func plan_night_quota(sim: GameSim) -> void:
	var crew: int = clampi(sim.players.size(), 1, 5) - 1
	sim.regular_quota = maxi(1, roundi(float(REGULAR_QUOTA[sim.night_index]) * float(CREW_FACTOR[crew]) / float(CREW_FACTOR[2]) * SimBalance.wave_multiplier(int(sim.mode)) * SPAWN_MUL))
	sim.night_quota = sim.regular_quota + (1 if sim.boss_night else 0)
	sim.night_spawned = 0
	sim.boss_quota_spawned = 0

# Invert the integral of a linearly increasing birth rate.
static func birth_time(index: int, quota: int, start: float, length: float, ramp: float) -> float:
	if quota <= 1: return start
	var fraction: float = float(index) / float(quota - 1)
	var growth: float = maxf(0.0, ramp - 1.0)
	if growth < 0.00001: return start + length * fraction
	return start + length * (sqrt(1.0 + growth * (growth + 2.0) * fraction) - 1.0) / growth

static func regular_spawned(sim: GameSim) -> int:
	return maxi(0, sim.night_spawned - sim.boss_quota_spawned)

# Quota enemies (the night's own, not daytime roamers or a boss's brood) still alive.
static func night_alive(sim: GameSim) -> int:
	var n: int = 0
	for enemy in sim.enemies:
		if enemy.get("quota", false) and float(enemy.get("hp")) > 0:
			n += 1
	return n

static func night_killed(sim: GameSim) -> int:
	return maxi(0, sim.night_spawned - night_alive(sim))

static func night_all_down(sim: GameSim) -> bool:
	return sim.night_quota > 0 and sim.night_spawned >= sim.night_quota and night_alive(sim) == 0

const CLEARED_BOSS_DELAY: float = 5.0

static func pull_night_forward(sim: GameSim) -> void:
	if sim.night_spawned > 0 and regular_spawned(sim) >= sim.regular_quota and night_alive(sim) == 0 and sim.boss_night and not sim.boss_spawned:
		sim.boss_at = minf(sim.boss_at, float(sim.elapsed) + CLEARED_BOSS_DELAY)

static func reset_night_spawns(sim: GameSim) -> void:
	sim.pending_wave_budget = 0
	sim.next_enemy_spawn_at = 0
	sim.wave_spawn_ends_at = 0
	sim.wave_spawn_ordinal = 0
	sim.carry = 0.0
	sim.wave = 0
	sim.next_wave = INF

static func plan_night_wave(sim: GameSim) -> void:
	if (sim.wave != 0 and not is_inf(float(sim.next_wave))) or regular_spawned(sim) >= sim.regular_quota: return
	sim.wave = 1
	sim.next_wave = float(sim.elapsed)
	sim.pending_wave_budget = 1.0
	sim.next_enemy_spawn_at = float(sim.elapsed)
	sim.wave_spawn_ends_at = maxf(float(sim.elapsed), float(GameSim.NIGHT_LEN[sim.night_index]) - 60.0)
	sim.carry = -INF

static func en_route(sim: GameSim) -> int:
	var count_: int = 0
	var players = sim.players.values()
	var radius_squared: float = CONTACT_RADIUS * CONTACT_RADIUS
	for e in sim.enemies:
		if not e.get("quota", false) or int(e.type) == BOSS or float(e.hp) <= 0: continue
		var pos: Vector2 = e.pos
		var contact: bool = false
		for door in sim.active:
			if pos.distance_squared_to(GameSim.DOOR_POS[door]) <= radius_squared:
				contact = true
				break
		if not contact:
			for player in players:
				if player.state == 0 and pos.distance_squared_to(player.pos) <= radius_squared:
					contact = true
					break
		if not contact: count_ += 1
	return count_

static func weighted_type(night_index: int, night: int, roll: float) -> int:
	var total: float = 0.0
	for type in range(3):
		if int(GameSim.ENEMY[type][4]) <= night: total += maxf(0.0, float(TYPE_WEIGHTS[type][night_index]))
	if total <= 0: return -1
	var pick: float = roll * total
	var kind: int = -1
	for type in range(3):
		if int(GameSim.ENEMY[type][4]) > night or float(TYPE_WEIGHTS[type][night_index]) <= 0: continue
		kind = type
		pick -= float(TYPE_WEIGHTS[type][night_index])
		if pick < 0: break
	return kind

static func tick_pending_night_spawn(sim: GameSim) -> void:
	if sim.phase != "night" or is_inf(float(sim.next_wave)) or sim.wave == 0 or sim.pending_wave_budget <= 0 or regular_spawned(sim) >= sim.regular_quota: return
	var now: float = float(sim.elapsed)
	if now < float(sim.carry) + MIN_SPACING: return
	if sim.enemies.size() >= sim.night_enemy_limit or sim.active.is_empty(): return
	var topup: bool = false
	if now < float(sim.next_enemy_spawn_at):
		topup = regular_spawned(sim) > 0 and en_route(sim) < EN_ROUTE_FLOOR_BY_CREW[clampi(sim.players.size(), 1, 5) - 1]
		if not topup: return
	var boss_scale: float = 3.0 if sim.enemies.any(func(e): return int(e.type) == BOSS and float(e.hp) > 0) else 1.0
	var start: float = float(sim.next_wave)
	var length: float = maxf(0.0, float(sim.wave_spawn_ends_at) - start)
	var progress: float = clampf((now - start) / maxf(length, 0.001), 0.0, 1.0)
	var growth: float = maxf(0.0, STREAM_RAMP - 1.0)
	var fraction: float = (progress + 0.5 * growth * progress * progress) / (1.0 + 0.5 * growth)
	var index: int = regular_spawned(sim)
	var gap_index: int = clampi(maxi(index - 1, floori(fraction * maxi(1, sim.regular_quota - 1))), 0, maxi(0, sim.regular_quota - 2))
	var gap: float = maxf(MIN_SPACING, birth_time(gap_index + 1, sim.regular_quota, start, length, STREAM_RAMP) - birth_time(gap_index, sim.regular_quota, start, length, STREAM_RAMP))
	var minimum: float = gap * boss_scale if boss_scale > 1.0 else MIN_SPACING
	if now < float(sim.carry) + minimum: return
	if now >= float(sim.next_enemy_spawn_at):
		topup = regular_spawned(sim) > 0 and en_route(sim) < EN_ROUTE_FLOOR_BY_CREW[clampi(sim.players.size(), 1, 5) - 1]
	var kind: int = weighted_type(sim.night_index, sim.k, sim.rng.randf())
	if kind < 0: return
	var door: int = int(sim.active[sim.wave_spawn_ordinal % sim.active.size()])
	var position: Vector2 = Vector2.INF
	if topup: position = SimEnemies.night_spawn_position(sim, door, kind, TOPUP_MIN, TOPUP_MAX, true)
	if not position.is_finite(): position = SimEnemies.night_spawn_position(sim, door, kind)
	if not position.is_finite():
		sim.wave_spawn_ordinal += 1
		return
	var enemy = SimEnemies.spawn_enemy(sim, kind, door, 0.0, false, position)
	enemy["quota"] = true
	sim.night_spawned += 1
	sim.wave_spawn_ordinal += 1
	sim.carry = now
	var scheduled: float = birth_time(regular_spawned(sim), sim.regular_quota, start, length, STREAM_RAMP)
	sim.next_enemy_spawn_at = maxf(scheduled, now + gap * boss_scale)
