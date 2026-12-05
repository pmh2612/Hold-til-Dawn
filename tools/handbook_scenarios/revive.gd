extends HandbookScenario

## A cut at 3.5 seconds skips the middle of the ten-second revive hold.
const HEALER := 1
const ENGINEER := 2
const REVIVE_CUT := 3.5

func seconds() -> float:
	return 8.5

func crew() -> Array:
	return [{"role": 1, "name": "Healer"}, {"role": 2, "name": "Engineer"}]

func stage(_game: Main, _sim: GameSim) -> void:
	var healer: Dictionary = sim.players[HEALER]
	var engineer: Dictionary = sim.players[ENGINEER]
	sim.teleport(healer, GameSim.DOOR_POS[2] + Vector2(GameSim.T, 0))
	sim.teleport(engineer, GameSim.DOOR_POS[2] + Vector2(2.0 * GameSim.T, 0))
	sim.hurt(engineer, 500)
	assert(engineer.state == 1, "The Engineer must start downed beside the Healer")

func drive(t: float, _dt: float) -> void:
	var healer: Dictionary = sim.players[HEALER]
	var engineer: Dictionary = sim.players[ENGINEER]
	if is_equal_approx(t, REVIVE_CUT):
		assert(healer.revive_target == ENGINEER and healer.revive_p > 0.0, "The Healer must be reviving before the cut")
		healer.revive_p = 0.75
	elif is_equal_approx(t, 7.0):
		assert(engineer.state == 0, "The interrupted hold must finish with the Engineer standing")
	send_input(HEALER, (Vector2(engineer.pos) - Vector2(healer.pos)).angle(), t >= 0.5 and engineer.state == 1)
	send_input(ENGINEER, PI / 2.0)
