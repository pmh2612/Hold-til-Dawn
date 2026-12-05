extends HandbookScenario

const ENGINEER := 1
const LAST_PART := 2

func seconds() -> float:
	return 9.0

func crew() -> Array:
	return [{"role": 2, "name": "Engineer"}]

func stage(_game: Main, _sim: GameSim) -> void:
	var engineer: Dictionary = sim.players[ENGINEER]
	sim.teleport(engineer, GameSim.RADIO_POS + Vector2(0, 24))
	sim.radio_parts_placed = [1, 1, 0]
	sim.set_count(engineer, GameSim.COMPONENT_IDS[LAST_PART], 1)

func drive(t: float, _dt: float) -> void:
	var engineer: Dictionary = sim.players[ENGINEER]
	if is_equal_approx(t, 0.5):
		game.craft_open = true
		game.craft_panel.radio_mode = true
	elif is_equal_approx(t, 1.5):
		game.act("radio_insert", -1)
		assert(sim.radio_parts_placed == [1, 1, 1], "The Engineer must install the last radio part")
	elif is_equal_approx(t, 2.5):
		game.act("radio_repair")
		assert(sim.radio_builder == ENGINEER, "The five-second radio repair must start")
	elif is_equal_approx(t, 8.0):
		assert(sim.radio_built, "The radio must come online after the uninterrupted repair")
	send_input(ENGINEER, (GameSim.RADIO_POS - Vector2(engineer.pos)).angle())
