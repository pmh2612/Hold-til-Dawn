class_name BalanceSweep
extends Node
# Balance sweep: plays bots-only matches headless and prints one BALANCE_NIGHT line per night and one
# BALANCE_MATCH line per match (JSON), for tools/balance_sweep_report.py to tabulate.
#
# Run: godot --headless --path . tools/BalanceSweep.tscn -- --mode=0|1|2 --crew=1..5 --seeds=A-B|--seed=N
#                                      [--night=N] [--no-boss] [--out=<file>]
# Each match gets a GameSim with `crew` bots added with Bots.add and nothing else: no human player is
# added and sim.bot_squad stays unset, so the bots run the default brain in src/ai/bots.gd, which is what
# an ordinary match uses. The harness only reads the simulation. It writes simulation state in two
# places: the setup of an isolated night (--night=N) and the boss switch (--no-boss).
# Every accumulator is kept per match, so two matches with one seed give the same lines in one process.

const Bots = preload("res://src/ai/bots.gd")
const STEP: float = 1.0 / 60.0
const T: float = GameSim.T
const BUCKET: float = 30.0
const DEFAULT_CONTACT_TILES: float = 8.0
const IDLE_SAMPLE: float = 0.25
const IDLE_WINDOW: float = 5.0
const IDLE_RADIUS: float = 0.25 * T
const QUEUE_RADIUS: float = 3.0 * T
const MAX_STEPS: int = 3 * 60 * 60 * 60
const NIGHT_KEYS = ["seed", "mode", "crew", "night", "isolated", "no_boss", "survived", "duration_s", "generator_damage", "door_damage", "pressure_per_min", "door_breaches", "downs", "deaths", "first_contact_s", "max_contact_gap_s", "idle_enemies", "queued_enemies", "regular_quota", "regular_spawned", "births_per_30s", "quota_cleared_s"]
const MATCH_KEYS = ["seed", "mode", "crew", "no_boss", "isolated", "night_reached", "won", "result_text", "sim_seconds", "wall_seconds"]


static func parse_args(args: PackedStringArray) -> Dictionary:
	var opts = {"mode": 1, "crew": 3, "seeds": [], "night": 0, "no_boss": false, "out": ""}
	for arg in args:
		var value: String = arg.get_slice("=", 1) if arg.contains("=") else ""
		if arg == "--no-boss":
			opts.no_boss = true
		elif arg.begins_with("--mode="):
			opts.mode = value.to_int()
		elif arg.begins_with("--crew="):
			opts.crew = value.to_int()
		elif arg.begins_with("--seed="):
			opts.seeds.append(value.to_int())
		elif arg.begins_with("--seeds="):
			var span = value.split("-")
			if span.size() == 2 and span[0].is_valid_int() and span[1].is_valid_int():
				for seed in range(span[0].to_int(), span[1].to_int() + 1):
					opts.seeds.append(seed)
		elif arg.begins_with("--night="):
			opts.night = value.to_int()
		elif arg.begins_with("--out="):
			opts.out = value
	if opts.seeds.is_empty():
		opts.seeds.append(1)
	return opts


func _ready() -> void:
	var opts = parse_args(OS.get_cmdline_user_args())
	var file = null
	if opts.out != "":
		DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(opts.out.get_base_dir()))
		if FileAccess.file_exists(opts.out):
			file = FileAccess.open(opts.out, FileAccess.READ_WRITE)
			if file != null:
				file.seek_end()
		else:
			file = FileAccess.open(opts.out, FileAccess.WRITE)
		if file == null:
			print("BALANCE_SWEEP_ERROR cannot write %s" % opts.out)
			get_tree().quit(2)
			return
	for seed in opts.seeds:
		var result = run_match({"seed": seed, "mode": opts.mode, "crew": opts.crew, "night": opts.night, "no_boss": opts.no_boss})
		for line in result.lines:
			print(line)
			if file != null:
				file.store_string(line + "\n")
		if file != null:
			file.flush()
	if file != null:
		file.close()
	get_tree().quit(0)


# Plays one match and returns {"lines": [BALANCE_NIGHT..., BALANCE_MATCH], "boss_seen": bool,
# "nights": [the night dictionaries], "match": the match dictionary, "boss_switch": null, or
# whether the boss switch held on every step of a boss night played without a boss}.
static func run_match(opts: Dictionary) -> Dictionary:
	var seed: int = int(opts.seed)
	var crew: int = int(opts.crew)
	var night: int = int(opts.get("night", 0))
	var no_boss: bool = bool(opts.get("no_boss", false))
	var sim = GameSim.new()
	for i in range(crew):
		Bots.add(sim)
	sim.mode = int(opts.get("mode", 1))
	sim.start_match(seed)
	if night > 0:
		# After start_match, which resets the night number and the radio state. Dawn then picks the
		# attacked doors the normal way for that night.
		sim.k = night
		sim.unlock = 0 if night == 1 else 1 if night == 2 else 2
		if night == 5:
			sim.rescue_components = [1, 1, 1]
			sim.radio_parts_placed = [1, 1, 1]
			sim.radio_built = true
		sim.dawn()
	var settings = AiSettings.get_current()
	var radius: float = (DEFAULT_CONTACT_TILES if settings.get("contact_radius_tiles") == null else float(settings.get("contact_radius_tiles"))) * T
	var started: int = Time.get_ticks_usec()
	var nights: Array = []
	var meter: NightMeter = null
	var night_reached: int = 0
	var boss_seen := false
	# null when no boss night was played without a boss; otherwise whether the boss switch held on
	# every step of the night from the one it fired on
	var boss_switch: Variant = null
	var steps: int = 0
	while sim.phase != "result" and steps < MAX_STEPS:
		# the meter only covers whole night steps, so the step that turns dusk into night is not observed
		var was_night: bool = sim.phase == "night"
		var prev = _before(sim)
		sim.tick(STEP)
		steps += 1
		if sim.phase == "night":
			night_reached = maxi(night_reached, int(sim.k))
			for e in sim.enemies:
				if e.type == GameSim.BOSS:
					boss_seen = true
		if not was_night and sim.phase == "night":
			meter = NightMeter.new()
			meter.night = int(sim.k)
			if no_boss and sim.boss_night:
				# No boss comes, and the night no longer waits for one to die.
				sim.boss_spawned = true
				sim.night_quota = sim.regular_quota
				sim.boss_down_tonight = true
		if was_night and meter != null:
			meter.observe(sim, prev, radius)
		if meter != null and no_boss and (meter.night == 2 or meter.night == 4):
			var holds: bool = boss_switch_holds(sim)
			boss_switch = holds if boss_switch == null else bool(boss_switch) and holds
		if meter != null and sim.phase != "night" or meter != null and meter.night == 5 and sim.t <= 0:
			var survived: bool = sim.base_hp > 0 and not SimPhases.team_wiped(sim)
			if no_boss and (meter.night == 2 or meter.night == 4) and survived:
				sim.unlock = maxi(sim.unlock, 2)
			var line = meter.result(sim, seed, crew, night > 0, no_boss, survived)
			nights.append(line)
			meter = null
			if night > 0:
				break
	var match = {"seed": seed, "mode": int(sim.mode), "crew": crew, "no_boss": no_boss, "isolated": night > 0, "night_reached": night_reached, "won": sim.phase == "result" and bool(sim.result_info[0]), "result_text": str(sim.result_info[1]) if sim.phase == "result" else "", "sim_seconds": snappedf(sim.clock, 0.01), "wall_seconds": snappedf((Time.get_ticks_usec() - started) / 1000000.0, 0.01)}
	var lines: Array = []
	for n in nights:
		lines.append("BALANCE_NIGHT " + JSON.stringify(n))
	lines.append("BALANCE_MATCH " + JSON.stringify(match))
	return {"lines": lines, "nights": nights, "match": match, "boss_seen": boss_seen, "boss_switch": boss_switch}


# Whether the simulation still runs the night as one that has no boss left to wait for.
static func boss_switch_holds(sim: GameSim) -> bool:
	return sim.night_quota == sim.regular_quota and sim.boss_spawned and sim.boss_down_tonight


static func _before(sim: GameSim) -> Dictionary:
	var states = {}
	for p in sim.players.values():
		states[p.id] = p.state
	return {"t": sim.t, "base_hp": sim.base_hp, "doors": [sim.doors[0], sim.doors[1], sim.doors[2]], "broken": [sim.broken[0], sim.broken[1], sim.broken[2]], "states": states, "spawned": sim.night_spawned - sim.boss_quota_spawned}


# One night's measurements, filled after every step while the phase is "night".
class NightMeter extends RefCounted:
	var night: int = 1
	var duration: float = 0.0
	var generator_damage: float = 0.0
	var door_damage: float = 0.0
	var breaches: int = 0
	var downs: int = 0
	var deaths: int = 0
	var first_contact: float = -1.0
	var last_contact: float = 0.0
	var max_contact_gap: float = 0.0
	var contact_open := false
	var quota_cleared: float = -1.0
	var births: Array = []
	# enemy id -> [position at the start of the stillness window, time of that start]
	var watch: Dictionary = {}
	var idle: Dictionary = {}
	var queued: Dictionary = {}
	# door -> night time of the last swing by an enemy assigned to it
	var door_swing: Dictionary = {}
	var next_sample: float = 0.0

	func observe(sim: GameSim, prev: Dictionary, radius: float) -> void:
		var before: float = duration
		duration += STEP
		generator_damage += maxf(0.0, prev.base_hp - sim.base_hp)
		for i in 3:
			door_damage += maxf(0.0, prev.doors[i] - sim.doors[i])
			if sim.broken[i] and not prev.broken[i]:
				breaches += 1
		for p in sim.players.values():
			if p.state == 1 and prev.states.get(p.id, 1) == 0:
				downs += 1
			elif p.state == 2 and prev.states.get(p.id, 0) != 2:
				deaths += 1
		var born: int = sim.night_spawned - sim.boss_quota_spawned - int(prev.spawned)
		while births.size() < int(before / BUCKET) + 2:
			births.append(0)
		births[int(before / BUCKET)] += born
		var radius_squared: float = radius * radius
		var contact := false
		var alive: int = 0
		var standing: Array = []
		for p in sim.players.values():
			if p.state == 0:
				standing.append(p.pos)
		for e in sim.enemies:
			if e.get("swing", 0.0) > 0:
				door_swing[e.door] = duration
			if not e.get("quota", false) or e.hp <= 0 or e.type == GameSim.BOSS:
				continue
			alive += 1
			if not contact:
				for i in sim.active:
					if e.pos.distance_squared_to(GameSim.DOOR_POS[i]) <= radius_squared:
						contact = true
						break
				for pos in standing:
					if e.pos.distance_squared_to(pos) <= radius_squared:
						contact = true
						break
			# a still enemy is only idle while it attacks nothing and is not held in place
			var window = watch.get(e.id)
			if window == null or e.get("swing", 0.0) > 0 or e.get("stun_until", 0.0) > sim.clock or e.get("root_until", 0.0) > sim.clock:
				watch[e.id] = [e.pos, duration]
		if contact:
			if not contact_open:
				contact_open = true
				first_contact = duration
			last_contact = duration
		elif contact_open:
			max_contact_gap = maxf(max_contact_gap, duration - last_contact)
		# Leaving the night clears the enemy list, so an empty list proves nothing on a lost or timed-out
		# night; the quota counts as exhausted while the night runs, or on the step that brings dawn early.
		var night_goes_on: bool = sim.phase == "night" or sim.phase == "day" and prev.t > 0.0
		if night_goes_on and sim.regular_quota > 0 and alive == 0 and sim.night_spawned - sim.boss_quota_spawned >= sim.regular_quota:
			if quota_cleared < 0.0:
				quota_cleared = duration
			contact_open = false
		while next_sample <= duration + 0.000001:
			sample(sim, next_sample)
			next_sample += IDLE_SAMPLE

	func sample(sim: GameSim, now: float) -> void:
		var live: Dictionary = {}
		for e in sim.enemies:
			if e.get("quota", false) and e.hp > 0 and e.type != GameSim.BOSS:
				live[e.id] = e
		for id in watch.keys():
			if not live.has(id):
				watch.erase(id)
		for id in watch.keys():
			var e = live[id]
			var window: Array = watch[id]
			if e.pos.distance_squared_to(window[0]) > IDLE_RADIUS * IDLE_RADIUS:
				watch[id] = [e.pos, now]
			elif now - window[1] >= IDLE_WINDOW - 0.000001:
				watch.erase(id)
				# a Grunt or Wrecker waiting its turn at a door under attack is queued, not idle
				var waits: bool = (e.type == GameSim.GRUNT or e.type == GameSim.WRECKER) and e.pos.distance_to(GameSim.DOOR_POS[e.door]) <= QUEUE_RADIUS and float(door_swing.get(e.door, -1.0)) >= window[1]
				if waits:
					queued[id] = true
				else:
					idle[id] = true

	func result(sim: GameSim, seed: int, crew: int, isolated: bool, no_boss: bool, survived: bool) -> Dictionary:
		var structure: float = generator_damage + door_damage
		births.resize(maxi(1, ceili(duration / BUCKET)))
		return {"seed": seed, "mode": int(sim.mode), "crew": crew, "night": night, "isolated": isolated, "no_boss": no_boss, "survived": survived, "duration_s": snappedf(duration, 0.01), "generator_damage": snappedf(generator_damage, 0.1), "door_damage": snappedf(door_damage, 0.1), "pressure_per_min": snappedf(structure / (duration / 60.0), 0.01), "door_breaches": breaches, "downs": downs, "deaths": deaths, "first_contact_s": snappedf(first_contact, 0.01) if first_contact >= 0.0 else null, "max_contact_gap_s": snappedf(max_contact_gap, 0.01) if first_contact >= 0.0 else null, "idle_enemies": idle.size(), "queued_enemies": queued.size(), "regular_quota": sim.regular_quota, "regular_spawned": sim.night_spawned - sim.boss_quota_spawned, "births_per_30s": births, "quota_cleared_s": snappedf(quota_cleared, 0.01) if quota_cleared >= 0.0 else null}
