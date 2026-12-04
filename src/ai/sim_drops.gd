class_name SimDrops
extends RefCounted

# Part of GameSim (game_sim.gd); in the C# version this was src/ai/GameSim.Drops.cs.
# Rules only: the match state lives on GameSim, passed in as `sim`.
const DROP_TTL = 30.0
# Only the 4 crafting resources may drop from enemies/bosses (wood, stone, herb, titanium); bandages never drop.
static var DROPS = [[0.1, ["wood", "stone", "herb"], 1, 2], [0.15, ["wood", "stone", "herb"], 1, 2], [0.2, ["titanium"], 2, 2]]

# constants shared with GameSim
const BOSS = GameSim.BOSS
const T = GameSim.T

static func drop(sim: GameSim, e) -> void:
	# summoned Grunts drop nothing (BAL-43)
	if e.get("summon", false):
		return
	# Night 5 is the final night: enemies drop nothing since no more crafting is needed.
	if sim.phase == "night" and int(sim.k) >= 5:
		return
	if e.type == BOSS:
		add_drop(sim, e.pos, "titanium", 15)
		return
	var d = DROPS[e.type]
	if sim.rng.randf() < minf(1.0, d[0] * GameSim.DROP_MUL):
		add_drop(sim, e.pos, d[1][sim.rng.randi() % d[1].size()], sim.rng.randi_range(d[2], d[3]))

static func add_drop(sim: GameSim, pos, item, n) -> void:
	sim.drops.append({"pos": pos, "item": item, "n": n, "ttl": DROP_TTL})
	SimAudio.emit(sim, "drop_spawn", pos)

static func tick_drops(sim: GameSim, dt) -> void:
	for d in sim.drops:
		# Player-dropped items never vanish; enemy/boss drops expire after DROP_TTL.
		# All drops (enemy, boss, player, bot) require pressing G to pick up (SimInventory.pick_up).
		if d.get("player", false):
			continue
		d.ttl -= dt
	sim.drops = sim.drops.filter(func(d): return d.get("player", false) or d.ttl > 0)
