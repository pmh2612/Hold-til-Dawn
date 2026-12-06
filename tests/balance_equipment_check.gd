extends Node

var checks := 0
var failed := false

class HealPreview extends GameplayHudUi:
	var target := Vector2.ZERO
	func heal_aim_point() -> Vector2:
		return target

func check(ok: bool, label: String) -> void:
	checks += 1
	if not ok:
		failed = true
		push_error("FAIL: " + label)
	else:
		print("ok ", label)

func _ready() -> void:
	var sim := GameSim.new()
	sim.add_player(1, "Engineer", 2)
	sim.add_player(2, "Healer", 1)
	sim.start_match(743)
	var p = sim.players[1]
	var healer = sim.players[2]
	sim.unlock = 2
	var costs := {
		"titanium_blade": {"wood": 18, "stone": 16, "titanium": 24},
		"long_spear": {"wood": 20, "stone": 22, "titanium": 4},
		"stun_maul": {"wood": 22, "stone": 18, "titanium": 15},
		"healing_flask": {"herb": 6, "stone": 3},
		"stone_armour": {"wood": 10, "stone": 10},
		"titanium_armour": {"wood": 12, "stone": 12, "titanium": 15},
		"explosive_arrow": {"wood": 3, "stone": 3},
		"chest_key": {"wood": 10, "stone": 10},
	}
	for id in costs:
		p.pos = GameSim.WORKBENCH_POS + Vector2(0, 24)
		p.inv = SimInventory.empty_slots(12)
		p.armour = 0
		p.role = 1 if id == "healing_flask" else 2
		var recipe: int = GameSim.recipe_idx(id)
		for material in costs[id]:
			sim.set_count(p, material, costs[id][material])
		check(sim.can_craft(p, recipe, false), id + " accepts the requested materials")
		sim.craft(p, recipe)
		sim.tick_craft(p, 3.01)
		var made: bool = p.armour == GameSim.ARMOUR_ITEMS.find(id) if SimInventory.kind_of(id) == "armour" else sim.count(p, id) == 1
		check(made and costs[id].keys().all(func(material): return sim.count(p, material) == 0), id + " completes and spends exactly the requested materials")
	check(GameSim.recipe_idx("arrow") == -1 and GameSim.recipe_idx("bow") >= 0, "normal arrows have no recipe; the bow remains craftable")
	# Every role can keep shooting an empty bow; one explosive switches back to infinite normals.
	p.pos = Vector2(0, 640)
	sim.world.rebuild([], [], [])
	for role in range(3):
		p.role = role
		p.inv = SimInventory.empty_slots(8)
		p.inv[0] = ["bow", 1]
		p.sel = 0
		p.weapon = "bow"
		p.aim = 0
		sim.arrows.clear()
		for i in range(40):
			p.atk_cd = 0
			sim.attack(p)
		check(sim.arrows.size() == 40 and sim.arrows.all(func(a): return a.dmg == 18.0) and sim.count(p, "arrow") == 0, GameSim.ROLES[role] + " fires 40 normal shots without ammunition")
		check(SimPlayers.attack_interval("bow", role) <= 0.445, "bow interval is shorter than the old 0.667 s")
	p.inv[0] = SimInventory.bow_slot(0, 1, 1)
	check(SimInventory.consume_bow_ammo(p) == "explosive_arrow" and SimInventory.loaded_explosive(p.inv[0]) == 0 and SimInventory.consume_bow_ammo(p) == "arrow", "last explosive is consumed and next shot is an infinite normal arrow")
	p.inv[0] = SimInventory.bow_slot(0, 2, 1)
	check(SimInventory.toggle_bow_ammo(sim, p) and SimInventory.consume_bow_ammo(p) == "arrow" and SimInventory.loaded_explosive(p.inv[0]) == 2, "normal mode preserves loaded explosives even with zero normal ammunition")
	var e = sim.spawn(GameSim.GRUNT, 0, 0.0)
	e.pos = p.pos + Vector2(64, 0)
	e.hp = 200.0
	SimTacticalItems.explode_arrow(sim, {"pos": e.pos, "owner": p.id})
	check(e.hp == 150.0, "explosive impact deals exactly 50 damage")
	sim.enemies.clear()
	# Exercise the actual gathering loop on an isolated node, not only the multiplier table.
	var node = sim.nodes[0]
	var original_node_pos: Vector2 = node.pos
	var original_nodes: Array = sim.nodes
	sim.nodes = [node]
	node.pos = Vector2(0, 640)
	p.pos = node.pos + Vector2(0, 32)
	p.atk = false
	var durations := []
	for weapon in ["fists", "hammer", "stone_spear", "long_spear", "titanium_blade"]:
		p.inv = SimInventory.empty_slots(8)
		if weapon != "fists": p.inv[0] = [weapon, 1]
		p.gather_acc = 0
		p.gathering = true
		p.gather_pos = p.pos
		node.amount = 5
		var seconds := 0.0
		while node.amount == 5 and seconds < 4.0:
			SimPlayers.tick_gather(sim, p, 0.05)
			seconds += 0.05
		durations.append(seconds)
	check(durations[0] > durations[1] and durations[1] > durations[2] and durations[2] > durations[3] and durations[3] > durations[4], "better held melee weapons actually harvest faster")
	sim.nodes = original_nodes
	node.pos = original_node_pos
	p.role = 2
	p.inv = SimInventory.empty_slots(8)
	sim.set_count(p, "chest_key", 1)
	for i in range(2):
		var chest := SimSupplies.ExplorationChest.new()
		chest.id = 900 + i
		chest.pos = Vector2(0, 640) + Vector2(i * 256, 0)
		sim.exploration_chests = [chest]
		p.pos = chest.pos + Vector2(0, 40)
		p.inter = true
		p.gathering = false
		SimSupplies.try_loot_chest(sim, p, 1.0)
		check(not chest.opened, "reusable key still requires the 2-second unlock")
		SimSupplies.try_loot_chest(sim, p, 1.01)
		check(chest.opened and sim.count(p, "chest_key") == 1, "the same key unlocks chest %d without consumption" % (i + 1))
	p.pos = GameSim.WORKBENCH_POS + Vector2(0, 24)
	check(not sim.can_craft(p, GameSim.recipe_idx("chest_key"), false), "a player who owns the permanent key cannot craft a duplicate")
	p.inter = false
	p.inv = SimInventory.empty_slots(8)
	p.inv[0] = ["hammer", 1]
	p.sel = 0
	var pad: Vector2 = SimWorld.pad_pos(2)
	healer.pos = Vector2(0, 640)
	p.pos = pad + Vector2(0, 64)
	for resource in GameSim.TOWER_COST: sim.set_count(p, resource, GameSim.TOWER_COST[resource])
	SimTowers.build_tower(sim, p, pad)
	check(sim.construction.size() == 1, "Engineer can start construction on a helipad")
	SimConstruction.tick_tower_construction(sim, p, 6.01)
	check(sim.towers[0] != null and Vector2(sim.towers[0].pos).is_equal_approx(pad), "tower finishes on the helipad after its normal build time")
	# Deliberately scramble the equal-depth items, as camera culling does during play.
	for i in range(12):
		var wall := [100.00000001, 1]
		var pillar := [100.0, 8]
		var items: Array = [wall, pillar] if i % 2 == 0 else [pillar, wall]
		items.sort_custom(Main.depth_item_less)
		check(items[1][1] == 8, "gate pillar remains in front of its wall at equal depth")
	# Client input must arm a preview, consume only on click, and preserve normal interaction.
	var game := Main.new()
	game.animated_loading = false
	game.geometry = sim.world
	add_child(game)
	game.set_process(false)
	game.set_physics_process(false)
	game.sim = sim
	game.my_id = 2
	healer.inv = SimInventory.empty_slots(8)
	healer.inv[0] = ["hammer", 1]
	healer.inv[6] = ["healing_flask", 3]
	healer.sel = 0
	healer.pos = SimWorld.pad_pos(0)
	game.local_pos = healer.pos
	game.on_snap(sim.snapshot())
	var hud := HealPreview.new(game)
	hud.target = healer.pos
	game.gameplay_hud = hud
	hud.gameplay_key(KEY_E)
	check(hud.heal_aiming and sim.count(healer, "healing_flask") == 3 and healer.sel == 0 and healer.inv[0][0] == "hammer", "E opens heal aim from the inner bag without changing the selected hammer or spending a flask")
	game.pause_menu.escape_key()
	check(not hud.heal_aiming and not game.pause_menu.paused and sim.count(healer, "healing_flask") == 3, "Esc cancels heal aim without pausing or spending")
	hud.gameplay_key(KEY_E)
	var click := InputEventMouseButton.new()
	click.pressed = true
	click.button_index = MOUSE_BUTTON_LEFT
	check(hud.heal_aim_mouse(click) and not hud.heal_aiming and game.panel_click_held, "confirming the heal preview consumes the click, never a weapon attack")
	check(sim.count(healer, "healing_flask") == 2 and sim.tactical_areas.any(func(area): return area.kind == "heal"), "one preview confirmation throws exactly one healing flask")
	game.on_snap(sim.snapshot())
	hud.gameplay_key(KEY_E)
	hud.gameplay_key(KEY_E)
	check(not hud.heal_aiming, "E toggles the preview off on a second press")
	for weapon in ["hammer", "bow", ""]:
		healer.inv = SimInventory.empty_slots(8)
		healer.inv[0] = null if weapon == "" else [weapon, 1]
		healer.inv[6] = ["healing_flask", 3]
		sim.clock += 1.0
		game.panel_click_held = false
		game.on_snap(sim.snapshot())
		hud.gameplay_key(KEY_E)
		check(hud.heal_aiming and healer.sel == 0 and sim.count(healer, "healing_flask") == 3, "E aims from bag slot 7 with selected " + ("empty slot" if weapon == "" else weapon))
		var arrows_before: int = sim.arrows.size()
		game._unhandled_input(click)
		check(not hud.heal_aiming and sim.count(healer, "healing_flask") == 2 and game.panel_click_held and sim.arrows.size() == arrows_before, "world click throws exactly one flask without firing the held weapon")
	# Interaction priority uses snapshots, including when there is no local simulation.
	var nearby_chest := SimSupplies.ExplorationChest.new()
	nearby_chest.id = 0
	nearby_chest.pos = healer.pos + Vector2(0, 40)
	sim.exploration_chests = [nearby_chest]
	healer.inv[1] = ["chest_key", 1]
	game.on_snap(sim.snapshot())
	game.sim = null
	check(hud.has_interact_target(), "nearby chest priority also works with snapshot-only online state")
	game.sim = sim
	hud.gameplay_key(KEY_E)
	check(not hud.heal_aiming, "nearby chest interaction takes priority over the carried flask")
	healer.inter = true
	sim.try_loot_chest(healer, 2.01)
	check(nearby_chest.opened and sim.count(healer, "healing_flask") == 2, "held E still unlocks a chest without throwing a flask")
	healer.inter = false
	healer.open_chest = -1
	game.inventory.bag_open = false
	sim.exploration_chests = []
	p.pos = healer.pos + Vector2(32, 0)
	p.state = 1
	game.on_snap(sim.snapshot())
	hud.gameplay_key(KEY_E)
	check(not hud.heal_aiming and hud.has_interact_target(), "downed teammate takes priority over heal aiming")
	healer.inter = true
	SimPlayers.interact(sim, healer, 0.2)
	check(healer.revive_p > 0 and sim.count(healer, "healing_flask") == 2, "held E still revives while a flask is carried in the inner bag")
	healer.inter = false
	p.state = 0
	p.pos = Vector2.ZERO
	var gather_node := {"type": 0, "pos": healer.pos + Vector2(0, 36), "amount": 5}
	var saved_nodes: Array = sim.nodes
	sim.nodes = [gather_node]
	sim.reset_node_state()
	sim.world.rebuild(sim.nodes, sim.towers, [])
	game.on_snap(sim.snapshot())
	hud.gameplay_key(KEY_E)
	check(not hud.heal_aiming and healer.gathering, "nearby harvestable resource keeps E farming instead of aiming a heal")
	healer.gathering = false
	sim.nodes = saved_nodes
	sim.reset_node_state()
	sim.world.rebuild(sim.nodes, sim.towers, [])
	game.on_snap(sim.snapshot())
	healer.inv[6] = null
	game.on_snap(sim.snapshot())
	hud.gameplay_key(KEY_E)
	check(not hud.heal_aiming, "E never opens healing aim without a carried flask")
	game.queue_free()
	await get_tree().process_frame
	await get_tree().process_frame
	print("BALANCE EQUIPMENT %s: %d checks" % ["FAILED" if failed else "ALL OK", checks])
	get_tree().quit(1 if failed else 0)
