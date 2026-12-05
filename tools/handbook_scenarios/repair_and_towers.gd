extends HandbookScenario

## A cut at 4 seconds moves the Engineer from the repaired door to a free tower site.
const ENGINEER := 1
const DOOR := 0
const SITE_CUT := 4.0

var tower_spot: Vector2
var damaged_hp := 0.0

func seconds() -> float:
	return 9.5

func crew() -> Array:
	return [{"role": 2, "name": "Engineer"}]

func stage(_game: Main, _sim: GameSim) -> void:
	var engineer: Dictionary = sim.players[ENGINEER]
	sim.teleport(engineer, GameSim.DOOR_POS[DOOR] + GameSim.DOOR_DIR[DOOR] * GameSim.T)
	damaged_hp = GameSim.DOOR_HP - 150.0
	sim.doors[DOOR] = damaged_hp
	sim.set_count(engineer, "repair_kit", 1)
	sim.set_count(engineer, "wood", 10)
	sim.set_count(engineer, "titanium", 5)
	tower_spot = sim.free_tower_spot(DOOR)

func drive(t: float, _dt: float) -> void:
	var engineer: Dictionary = sim.players[ENGINEER]
	if is_equal_approx(t, 0.5):
		game.act("interact_tap")
		assert(engineer.repair_kit_t > 0.0, "The Repair kit must start the door repair")
	elif is_equal_approx(t, SITE_CUT):
		assert(is_equal_approx(sim.doors[DOOR], damaged_hp + 100.0), "The door must gain 100 HP after three seconds")
		assert(sim.count(engineer, "repair_kit") == 0, "The completed repair must consume its kit")
		sim.teleport(engineer, tower_spot + Vector2(1.5 * GameSim.T, 0))
	elif is_equal_approx(t, 4.5):
		sim.build_tower(engineer, tower_spot)
		assert(sim.construction.size() == 1, "The free site must accept the tower foundation")
	elif is_equal_approx(t, 9.0):
		assert(sim.construction.size() == 1 and engineer.tower_build_t > 0.0, "The tower build must continue while the Engineer stands still")
	var target: Vector2 = GameSim.DOOR_POS[DOOR] if t < SITE_CUT else tower_spot
	send_input(ENGINEER, (target - Vector2(engineer.pos)).angle())
