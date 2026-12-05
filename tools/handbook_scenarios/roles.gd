extends HandbookScenario

## The three roles act in sequence within one continuous framing.
const SCOUT := 1
const HEALER := 2
const ENGINEER := 3

var tower_spot: Vector2
var enemy: Dictionary

func seconds() -> float:
	return 9.5

func crew() -> Array:
	return [{"role": 0, "name": "Scout"}, {"role": 1, "name": "Healer"}, {"role": 2, "name": "Engineer"}]

func stage(_game: Main, _sim: GameSim) -> void:
	var scout: Dictionary = sim.players[SCOUT]
	var healer: Dictionary = sim.players[HEALER]
	var engineer: Dictionary = sim.players[ENGINEER]
	tower_spot = sim.free_tower_spot(2)
	sim.teleport(scout, tower_spot + Vector2(-56, -20))
	sim.teleport(healer, tower_spot + Vector2(-32, -44))
	sim.teleport(engineer, tower_spot + Vector2(40, -36))
	sim.set_count(engineer, "wood", 10)
	sim.set_count(engineer, "titanium", 5)
	sim.hurt(engineer, 35)
	enemy = sim.spawn(GameSim.GRUNT, 2, 0)
	enemy.pos = sim.world.resolve_fast(Vector2(scout.pos) + Vector2(112, 0), enemy.r)
	# Keep the daytime target stationary and harmless so each role's beat stays readable.
	enemy.spd = 0.0
	enemy.dmg = 0.0

func drive(t: float, _dt: float) -> void:
	var scout: Dictionary = sim.players[SCOUT]
	var healer: Dictionary = sim.players[HEALER]
	var engineer: Dictionary = sim.players[ENGINEER]
	if is_equal_approx(t, 3.0):
		sim.build_tower(engineer, tower_spot)
		assert(sim.construction.size() == 1, "The Engineer must start a tower in the shared framing")
	elif is_equal_approx(t, 6.5):
		sim.action(HEALER, "use_healing_flask", engineer.pos)
		assert(sim.tactical_areas.any(func(area): return area.kind == "heal"), "The Healer must throw a real healing flask")
	elif is_equal_approx(t, 9.0):
		assert(engineer.hp > engineer.maxhp - 35.0, "The healing area must restore the hurt Engineer")
		assert(sim.construction.size() == 1, "The tower must keep building during the healing beat")
	var aim_target: Vector2 = enemy.pos if enemy.hp > 0 else tower_spot
	send_input(SCOUT, (aim_target - Vector2(scout.pos)).angle(), false, t >= 0.5 and t < 3.0 and enemy.hp > 0)
	send_input(HEALER, (Vector2(engineer.pos) - Vector2(healer.pos)).angle())
	send_input(ENGINEER, (tower_spot - Vector2(engineer.pos)).angle())
