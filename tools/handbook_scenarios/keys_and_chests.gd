extends HandbookScenario

const SCOUT := 1
const ENGINEER := 2
const CHEST_CUT := 4.5
const HOLD_INTERACT := 5.0

var key_recipe := GameSim.recipe_idx("chest_key")
var chest: SimSupplies.ExplorationChest
var chest_stand: Vector2
var part_slot := -1
var part := ""

func seconds() -> float:
	return 9.5

func crew() -> Array:
	return [{"role": 0, "name": "Scout"}, {"role": 2, "name": "Engineer"}]

func stage(_game: Main, _sim: GameSim) -> void:
	var scout: Dictionary = sim.players[SCOUT]
	sim.teleport(scout, GameSim.WORKBENCH_POS + Vector2(0, 24))
	sim.teleport(sim.players[ENGINEER], Vector2(48, 48))
	sim.set_count(scout, "wood", 4)
	sim.set_count(scout, "stone", 4)
	# Stage a quiet chest approach so a patrol cannot interrupt the unlock demonstration.
	sim.chest_roam_spawn_left = seconds()
	for candidate in sim.exploration_chests:
		var slot: int = candidate.slots.find_custom(func(stack): return stack != null and stack[0] in GameSim.COMPONENT_IDS)
		if slot < 0:
			continue
		for direction in [Vector2.LEFT, Vector2.RIGHT, Vector2.DOWN, Vector2.UP]:
			var stand: Vector2 = candidate.pos + direction * 38.0
			if SimWorld.move_actor(sim, stand, stand, Main.BODY_R).is_equal_approx(stand) and sim.line_clear(stand, candidate.pos):
				chest = candidate
				chest_stand = stand
				part_slot = slot
				part = candidate.slots[slot][0]
				return
	assert(chest != null, "Need a reachable locked chest containing a radio part")

func drive(t: float, _dt: float) -> void:
	var scout: Dictionary = sim.players[SCOUT]
	if is_equal_approx(t, 0.5):
		game.gameplay_hud.gameplay_key(game.bindings.key_of(&"craft"))
		game.craft_panel.select_craft_category(CraftPanelUi.category_of(key_recipe))
		game.craft_panel.craft_sel = key_recipe
	elif is_equal_approx(t, 1.0):
		assert(game.craft_open, "The Scout must be in workbench reach")
		game.act("craft", key_recipe)
	elif is_equal_approx(t, CHEST_CUT):
		assert(sim.count(scout, "chest_key") == 1, "The Scout must craft the key before leaving")
		game.gameplay_hud.gameplay_key(game.bindings.key_of(&"craft"))
		sim.teleport(scout, chest_stand)
	elif is_equal_approx(t, 8.0):
		assert(chest.opened and game.inventory.bag_open, "Holding interact must unlock the chest and open its panel")
		var bag_slot: int = scout.inv.find(null)
		game.act("move_item", ["chest:%d" % chest.id, part_slot, "inv", bag_slot])
		assert(sim.count(scout, part) == 1, "The radio part must reach the Scout's bag")
	elif is_equal_approx(t, 9.0):
		game.gameplay_hud.gameplay_key(game.bindings.key_of(&"bag"))
	var target: Vector2 = GameSim.WORKBENCH_POS if t < CHEST_CUT else chest.pos
	send_input(SCOUT, (target - Vector2(scout.pos)).angle(), t >= HOLD_INTERACT and not chest.opened)
	send_input(ENGINEER, PI / 2.0)
