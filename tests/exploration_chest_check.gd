class_name ExplorationChestCheck
extends Node
const PLAYER_RADIUS: float = 0.3 * GameSim.T
const CHEST_SWEEP_SEEDS: int = 128
var checks: int = 0

func check(pass_: bool, label) -> void:
	if not pass_:
		Cs.fail(label)
		return
	checks += 1
	print("ok   " + label)

func _ready() -> void:
	# try (GDScript has no exceptions; the body runs unguarded)
	run()
	print("EXPLORATION CHESTS %s: %s checks" % ["FAILED" if Cs.failures else "ALL OK", checks])
	get_tree().quit(1 if Cs.failures else 0)
	# catch (Exception E) dropped

func reachable_cells(w: WorldGeometry) -> Dictionary:
	return w.reachable_navigation_cells(Vector2(400, 0), PLAYER_RADIUS, SimWorld.outside_navigation_walls)

func check_chest_positions(sim: GameSim, reachable: Dictionary, label: String) -> bool:
	if sim.exploration_chests.size() != 20:
		Cs.fail("%s: expected twenty chests" % label)
		return false
	var w: WorldGeometry = sim.world
	var walls: Array = SimWorld.outside_navigation_walls
	var grid: AStarGrid2D = w.get_navigation_grid(PLAYER_RADIUS, walls).grid
	for c in sim.exploration_chests:
		if c.pos == Vector2.ZERO:
			Cs.fail("%s: chest %d is at (0, 0)" % [label, c.id])
			return false
		var cell := WorldGeometry.open_cell_fast(grid, c.pos)
		if not reachable.has(cell) or not IslandMap.on_land(c.pos, 32) \
				or not w.navigation_segment_clear(Vector2(cell) * GameSim.T, c.pos, PLAYER_RADIUS, walls, Vector2.INF):
			Cs.fail("%s: chest %d at %s is unreachable" % [label, c.id, c.pos])
			return false
	return true

func check_seed_sweep(sim: GameSim) -> void:
	var started := Time.get_ticks_msec()
	var reachable := reachable_cells(sim.world)
	var failures_before := Cs.failures
	for seed_ in range(CHEST_SWEEP_SEEDS) + [743]:
		sim.rng.seed = seed_
		sim.place_supplies()
		if not check_chest_positions(sim, reachable, "Chest RNG seed %d" % seed_):
			return
	check(Cs.failures == failures_before, "%d chest RNG seeds plus 743 checked in %d ms" % [CHEST_SWEEP_SEEDS, Time.get_ticks_msec() - started])
	sim.rng.seed = 743
	SimSupplies.place_supplies(sim, 1)
	if check_chest_positions(sim, reachable, "Exhausted chest placement retry budget"):
		check(Cs.failures == failures_before, "exhausted retries still place 20 reachable chests without errors")
	var parts: Array = sim.exploration_chests.filter(func(c): return c.component >= 0)
	check(parts.size() == GameSim.COMPONENT_IDS.size(), "exhausted retries keep the radio parts in distinct chests")
	for part in GameSim.COMPONENT_IDS:
		check(parts.any(func(c): return SimInventory.count_in(c.slots, part) == 1),
			"exhausted retries still place radio part %s" % part)

func check_match_seeds(world: WorldGeometry) -> void:
	var sim := GameSim.new(world)
	sim.add_player(1, "Engineer", 2)
	for seed_ in [67, 346, 422, 515, 1040]:
		var failures_before := Cs.failures
		var error := sim.start_match(seed_)
		if check_chest_positions(sim, reachable_cells(sim.world), "Match seed %d" % seed_):
			check(error.is_empty() and failures_before == Cs.failures, "match seed %d generates reachable chests without errors" % seed_)
	# Seed 0 was the historic two-player failure: both roles must join before the match starts.
	var duo := GameSim.new(world)
	duo.add_player(1, "Engineer", 2)
	duo.add_player(2, "Scout", 0)
	check(duo.players.size() == 2 and duo.players.has(1) and duo.players.has(2), "the Engineer and the Scout both join the two-player seed 0 match")
	var failures_before := Cs.failures
	var error := duo.start_match(0)
	check(duo.players.size() == 2, "the two-player seed 0 match keeps both players")
	if check_chest_positions(duo, reachable_cells(duo.world), "Match seed 0"):
		check(error.is_empty() and failures_before == Cs.failures, "two-player match seed 0 generates reachable chests without errors")

func run() -> void:
	var s = GameSim.new()
	s.add_player(1, "Scout", 0)
	s.add_player(2, "Engineer", 2)
	s.add_player(-1, "Bot helper", 1)
	s.start_match(37)
	check_seed_sweep(s)
	check_match_seeds(s.world)
	s.start_match(37)
	var w = s.world
	var seen = {}
	var amounts = {}
	var smallest_gap: float = INF
	var smallest_base_dist: float = INF
	var part_min_pair_tiles: float = INF
	var far_part_seeds: int = 0
	var layouts: Array = []
	var longest_placement_ms: int = 0
	var most_coastal: int = 0
	check(w.lm_at.keys().filter(func(id): return id != 1).size() == 17, "all 17 expedition and farm landmarks remain built outside the outpost")
	var resource_positions = Array(s.nodes.map(func(n): return Vector2(n.get("pos")))).duplicate()
	var excluded_loot = ["revive", "bandage", "light_armour", "stone_armour", "titanium_armour", "healing_flask", "repair_kit"]
	check(GameSim.CHEST_SUPPORT.size() == 3 and ["vine_trap", "poison_flask", "haste_tonic"].all(func(id): return GameSim.CHEST_SUPPORT.has(id)), "chest support pool contains only traps, poison and haste")
	for seed_ in range(64):
		s.rng.seed = seed_
		var started: int = Time.get_ticks_msec()
		s.place_supplies()
		longest_placement_ms = maxi(longest_placement_ms, Time.get_ticks_msec() - started)
		if s.exploration_chests.size() != 20 or s.exploration_chests.filter(func(c): return c.landmark == 0).size() != 10 or s.exploration_chests.filter(func(c): return c.landmark > 4).size() != 10 or Cs.group_by(s.exploration_chests.filter(func(c): return c.landmark != 0), func(c): return c.landmark).any(func(g): return g.size() != 1 or g.key <= 4):
			Cs.fail("Expected ten distinct remote landmark chests and ten scattered chests")
			return
		var regions = [0, 0, 0, 0, 0, 0, 0, 0, 0]
		var scattered_regions = regions.duplicate()
		var positions: Array = []
		var coastal: int = 0
		for c in s.exploration_chests:
			var bdist: float = float(SimWorld.wall_dist(c.pos))
			smallest_base_dist = minf(smallest_base_dist, bdist)
			if bdist < SimSupplies.CHEST_BASE_CLEARANCE - 0.01:
				Cs.fail("Seed %d: chest %d is inside central circle (%.2f tiles from base wall)" % [seed_, c.id, bdist / GameSim.T])
				return
			if IslandMap.depth(c.pos) <= 10 * GameSim.T:
				coastal += 1
			# Compute the region independently of the placement helper.
			var fraction: Vector2 = (c.pos - IslandMap.box.position) / IslandMap.box.size
			var region: int = clampi(int(fraction.y * 3), 0, 2) * 3 + clampi(int(fraction.x * 3), 0, 2)
			regions[region] += 1
			if c.landmark == 0:
				scattered_regions[region] += 1
			positions.append([c.pos.x, c.pos.y, c.landmark])
			for other in s.exploration_chests:
				if other.id <= c.id:
					continue
				var gap: float = c.pos.distance_to(other.pos)
				smallest_gap = minf(smallest_gap, gap)
				if gap < 20 * GameSim.T:
					Cs.fail("Seed %d: chests %d / %d are only %.2f tiles apart" % [seed_, c.id, other.id, gap / GameSim.T])
					return
		if regions.any(func(count_): return count_ < 2 or count_ > 3) or scattered_regions.any(func(count_): return count_ < 1):
			Cs.fail("Seed %d: island coverage is uneven: %s; scattered %s" % [seed_, regions, scattered_regions])
			return
		if coastal > 3:
			Cs.fail("Seed %d: %d coastal chests exceeds the limit of three" % [seed_, coastal])
			return
		most_coastal = maxi(most_coastal, coastal)
		layouts.append({"seed": seed_, "counts": regions, "coastal": coastal, "positions": positions})
		var parts = Array(s.exploration_chests.filter(func(c): return c.component >= 0)).duplicate()
		if parts.size() != 3 or Cs.distinct(parts.map(func(c): return c.component)).size() != 3 or Cs.distinct(parts.map(func(c): return c.id)).size() != 3:
			Cs.fail("Radio parts must belong to three distinct chests")
			return
		var pd01: float = parts[0].pos.distance_to(parts[1].pos) / GameSim.T
		var pd02: float = parts[0].pos.distance_to(parts[2].pos) / GameSim.T
		var pd12: float = parts[1].pos.distance_to(parts[2].pos) / GameSim.T
		var pmin: float = minf(pd01, minf(pd02, pd12))
		var pmax: float = maxf(pd01, maxf(pd02, pd12))
		part_min_pair_tiles = minf(part_min_pair_tiles, pmin)
		if pmin < SimSupplies.PART_MIN_PAIR_TILES - 0.01 or pmax < SimSupplies.PART_MIN_SPAN_TILES - 0.01:
			Cs.fail("Seed %d: radio parts too clustered (min %.1f, max %.1f tiles)" % [seed_, pmin, pmax])
			return
		var preg = Cs.distinct(parts.map(func(c): return SimSupplies.chest_region(c.pos)))
		if pmin >= SimSupplies.PART_FAR_PAIR_TILES and preg.size() == 3:
			far_part_seeds += 1
		for c in s.exploration_chests:
			if excluded_loot.any(func(id): return SimInventory.count_in(c.slots, id) > 0):
				Cs.fail("Removed armour, medicine or repair loot spawned in seed %d chest %d" % [seed_, c.id])
				return
			if not IslandMap.on_land(c.pos, 32) or not w.resolve_fast(c.pos, 26).is_equal_approx(c.pos) or Cs.has_point(w.weather_room.grow(48), c.pos) or IslandMap.in_bridge_approach(c.pos, 32):
				Cs.fail("Chest obstructed, wet, inside the weather display or on a bridge approach")
				return
			if resource_positions.any(func(p): return p.distance_squared_to(c.pos) < 44 * 44):
				Cs.fail("Chest overlaps a harvestable resource")
				return
			if c.slots.size() != 8 or c.slots.any(func(a):
				var item = a
				return a is Array and int(item[1]) > SimInventory.stack_of(item[0])
			):
				Cs.fail("Eight bounded storage slots required")
				return
			for id in ["wood", "stone", "herb", "titanium"]:
				if SimInventory.count_in(c.slots, id) < 1:
					Cs.fail("Every chest needs all four resources")
					return
			if c.landmark == 0 and w.lm_at.values().any(func(at): return at.distance_squared_to(c.pos) < 520 * 520):
				Cs.fail("Scattered chest too near a landmark or home farm")
				return
			if c.component >= 0 and SimInventory.count_in(c.slots, GameSim.COMPONENT_IDS[c.component]) != 1:
				Cs.fail("Part missing from physical storage")
				return
			Cs.set_add(amounts, SimInventory.count_in(c.slots, "wood"))
		if not GameSim.CHEST_SUPPORT.all(func(id): return s.exploration_chests.any(func(c): return SimInventory.count_in(c.slots, id) > 0)):
			Cs.fail("Every loot-only support item must have a source")
			return
		for c in parts:
			Cs.set_add(seen, c.landmark)
		for row in s.supply_snapshot():
			if row.size() != 7 or int(row[0]) != s.exploration_chests[int(row[0])].id or row.any(func(a): return a is Array):
				Cs.fail("Public chest snapshot leaks loot")
				return
		if s.chest_contents_snapshot().size() != 0:
			Cs.fail("Locked contents leaked into the UI")
			return
	check(seen.size() == 15 and amounts.size() > 4, "64 seeds: 20 accessible eight-slot chests, ten named / ten scattered, parts visit all named sites and scattered chests")
	check(smallest_gap >= 20 * GameSim.T, "64 seeds: every chest pair stays at least twenty tiles apart")
	check(smallest_base_dist >= SimSupplies.CHEST_BASE_CLEARANCE - 0.01 and smallest_base_dist > GameSim.SAFE_D, "64 seeds: no chest spawns inside the central base circle (min %.1f tiles)" % [smallest_base_dist / GameSim.T])
	check(part_min_pair_tiles >= SimSupplies.PART_MIN_PAIR_TILES - 0.01 and far_part_seeds >= 48, "64 seeds: radio parts spread far apart (min %.1f tiles; %d/64 widely separated across 3 regions)" % [part_min_pair_tiles, far_part_seeds])
	check(layouts.size() == 64, "64 seeds: all nine island regions have two or three chests and at least one scattered chest")
	check(layouts.size() == 64 and most_coastal <= 3, "64 seeds: no more than three chests within ten tiles of the sea, including named sites and docks")
	check(layouts.size() == 64, "64 seeds: no Revival kit, armour, bandage, healing flask or field repair kit in any chest")
	# Same seed and world must produce the same plan, independent of previous chest placements.
	s.rng.seed = 63
	s.place_supplies()
	check(s.exploration_chests.map(func(c): return [c.pos.x, c.pos.y, c.landmark]) == layouts[-1].positions, "same seed reproduces the complete regional chest plan")
	DirAccess.make_dir_recursive_absolute("res://.tmp")
	FileAccess.open("res://.tmp/chest-layout-after.json", FileAccess.WRITE).store_string(JSON.stringify(layouts))
	print("CHEST DISTRIBUTION: minimum %.2f tiles; coastal maximum %d; slowest placement %d ms" % [smallest_gap / GameSim.T, most_coastal, longest_placement_ms])
	check(s.exploration_chests.all(func(c): return not c.opened), "walking near a chest never unlocks or collects it")
	var p = s.players[1]
	var q = s.players[2]
	var part_chest = s.exploration_chests.filter(func(c): return c.component >= 0)[0]
	var part: int = part_chest.component
	p.pos = part_chest.pos + Vector2(100, 0)
	p.inter = true
	check(not s.try_loot_chest(p, 3), "holding E cannot unlock a distant chest")
	p.pos = part_chest.pos
	p.inv = SimInventory.empty_slots(8)
	p.inter = true
	s.try_loot_chest(p, 3)
	check(not part_chest.opened and s.chest_contents_snapshot().size() == 0, "a key is mandatory and locked contents stay hidden")
	s.set_count(p, "chest_key", 1)
	p.inter = true
	s.try_loot_chest(p, 1)
	check(not part_chest.opened and p.unlock_t == 1 and s.count(p, "chest_key") == 1, "first second only progresses the lock without consuming a key")
	q.pos = part_chest.pos
	q.inter = true
	s.set_count(q, "chest_key", 1)
	s.try_loot_chest(q, 2)
	check(not part_chest.opened and p.unlock_t == 1 and s.count(q, "chest_key") == 1, "another teammate cannot accelerate or pay for the same lock")
	q.pos = GameSim.WORKBENCH_POS
	q.inter = false
	p.inter = false
	s.tick_players(0.01)
	check(p.unlock_t == 0 and part_chest.unlocker == null and s.count(p, "chest_key") == 1, "release E cancels lock progress and keeps the key")
	p.inter = true
	s.try_loot_chest(p, 1)
	p.pos += Vector2(8, 0)
	s.tick_players(0.01)
	check(p.unlock_t == 0 and not part_chest.opened, "moving interrupts unlocking")
	p.pos = part_chest.pos
	p.inter = true
	s.try_loot_chest(p, 1)
	p.invuln = 0
	s.hurt(p, 1)
	check(p.unlock_t == 0 and s.count(p, "chest_key") == 1, "damage cancels unlocking without spending keys")
	p.inter = true
	s.try_loot_chest(p, 1)
	p.atk = true
	s.tick_players(0.01)
	p.atk = false
	check(p.unlock_t == 0 and not part_chest.opened, "attacking interrupts unlocking")
	p.inter = true
	s.phase = "night"
	s.try_loot_chest(p, 1.99)
	check(not part_chest.opened and s.count(p, "chest_key") == 1, "lock requires the full two seconds, including at night")
	s.try_loot_chest(p, 0.01)
	check(part_chest.opened and s.count(p, "chest_key") == 1 and p.open_chest == part_chest.id, "two seconds keeps the permanent key and opens the selection panel")
	check(s.supplies_got() == 0 and s.count(p, "wood") == 0 and SimInventory.count_in(part_chest.slots, "wood") > 0, "unlocking takes no resources or radio parts automatically")
	var view = s.chest_contents_snapshot().get(1)
	check(view != null and view[1].size() == 8, "reachable unlocked chest publishes exactly eight slots")
	view[1][0] = null
	check(part_chest.slots[0] != null, "UI snapshot cannot mutate the chest inventory")
	var wood: int = SimInventory.count_in(part_chest.slots, "wood")
	s.move_slot(p, ["chest:" + str(part_chest.id), 0, "inv", 4])
	check(s.count(p, "wood") == wood and SimInventory.count_in(part_chest.slots, "wood") == 0 and s.count(p, "stone") == 0, "dragging takes only the selected stack")
	s.move_slot(p, ["inv", 4, "chest:" + str(part_chest.id), 0])
	check(s.count(p, "wood") == 0 and SimInventory.count_in(part_chest.slots, "wood") == wood, "items can be stored back in a chest")
	p.inv = SimInventory.empty_slots(8)
	p.inv[4] = ["wood", 20]
	var part_slot: int = range(8).filter(func(i):
		var a = part_chest.slots[i]
		return part_chest.slots[i] is Array and Cs.s(a[0]) == GameSim.COMPONENT_IDS[part]
	)[0]
	s.move_slot(p, ["chest:" + str(part_chest.id), part_slot, "inv", 5])
	check(s.count(p, GameSim.COMPONENT_IDS[part]) == 1 and s.rescue_components[part] == 1 and part_chest.component == -1 and s.count(p, "wood") == 20, "taking a radio part stores it physically in the player's inventory")
	check(s.snapshot().msg.begins_with("1/3 - " + GameSim.SUPPLY_NAMES[part]), "radio pickup announcement reports the collected count and component name")
	s.move_slot(p, ["chest:" + str(part_chest.id), part_slot, "inv", 6])
	check(s.count(p, GameSim.COMPONENT_IDS[part]) == 1 and SimInventory.count_in(part_chest.slots, "stone") > 0, "repeat drags cannot duplicate parts or take unrelated loot")
	p.inv = SimInventory.empty_slots(8)
	p.inv[5] = [GameSim.COMPONENT_IDS[part], 1]
	p.inter = true
	s.try_loot_chest(p, 10)
	check(part_chest.opened and s.count(p, "chest_key") == 0, "unlocked chests reopen instantly without another key")
	p.pos += Vector2(100, 0)
	s.move_slot(p, ["chest:" + str(part_chest.id), 0, "inv", 0])
	check(s.count(p, "wood") == 0 and s.chest_contents_snapshot().size() == 0, "walking away hides contents and denies remote transfers")
	var other = s.exploration_chests.filter(func(c): return c.component >= 0)[0]
	p.state = 1
	p.pos = other.pos
	check(not s.try_loot_chest(p, 3) and not other.opened, "downed players cannot unlock chests")
	p.state = 0
	s.phase = "day"
	s.move_slot(p, ["chest:" + str(other.id), 0, "inv", 0])
	check(s.count(p, "wood") == 0, "a crafted transfer request cannot bypass the lock")
	s.move_slot(p, ["nonsense", 0, "inv", 1])
	check(s.count(p, "wood") == 0, "unknown container names cannot fall back to the bag")
	var next_slot: int = 6
	for c in Array(s.exploration_chests.filter(func(c): return c.component >= 0)).duplicate():
		p.pos = c.pos
		s.set_count(p, "chest_key", 1)
		p.inter = true
		s.try_loot_chest(p, 2)
		var slot: int = range(8).filter(func(i):
			var a = c.slots[i]
			return c.slots[i] is Array and GameSim.COMPONENT_IDS.find(Cs.s(a[0])) >= 0
		)[0]
		s.move_slot(p, ["chest:" + str(c.id), slot, "inv", next_slot])
		next_slot += 1
	check(s.supplies_got() == 3 and not s.radio_built and s.radio_parts_placed.count(1) == 0, "collected parts stay carried in the player's bag until manually placed at the radio table")
	s.dawn()
	check(s.supplies_got() == 3 and part_chest.opened and SimInventory.count_in(part_chest.slots, "wood") == wood, "dawn preserves unlocked storage, remaining loot and carried radio parts")
	var helper = s.players[-1]
	q.pos = GameSim.WORKBENCH_POS + Vector2(0, 24)
	s.try_build_radio(q, 10)
	check(not s.radio_built and s.radio_parts_placed.count(1) == 0, "the crafting workbench cannot install or assemble radio parts")
	helper.pos = GameSim.RADIO_POS + Vector2(-12, 24)
	helper.inter = true
	q.pos = GameSim.RADIO_POS + Vector2(0, 24)
	# Teammate at radio without carrying the parts cannot auto-insert parts held by another player.
	s.action(helper.id, "radio_open", null)
	s.action(helper.id, "radio_insert", -1)
	check(s.radio_parts_placed == [0, 0, 0], "standing at radio without carrying parts never auto-installs parts held elsewhere")
	# Give helper one part physically, verify radio_open does not auto-insert, and radio_insert does.
	helper.inv = SimInventory.empty_slots(8)
	p.inv = SimInventory.empty_slots(8)
	s.set_count(helper, GameSim.COMPONENT_IDS[0], 1)
	s.action(helper.id, "radio_open", null)
	check(s.radio_parts_placed == [0, 0, 0] and s.count(helper, GameSim.COMPONENT_IDS[0]) == 1, "opening the radio panel does not auto-insert carried parts")
	s.action(helper.id, "radio_insert", -1)
	s.try_build_radio(helper, 10)
	check(s.radio_parts_placed == [1, 0, 0] and s.count(helper, GameSim.COMPONENT_IDS[0]) == 0 and not s.radio_built and s.radio_build_t == 0, "partial delivery fills one table slot from bag but cannot start assembly")
	s.set_count(helper, GameSim.COMPONENT_IDS[1], 1)
	s.set_count(helper, GameSim.COMPONENT_IDS[2], 1)
	s.action(helper.id, "radio_insert", -1)
	s.try_build_radio(helper, 1)
	s.try_build_radio(q, 1)
	check(s.radio_parts_placed.count(1) == 3 and s.snapshot().rescue[3] == [1, 1, 1], "inserting carried parts at the radio consumes them from bag and occupies all three slots")
	check(s.radio_builder == -1 and s.radio_build_t == 1, "negative bot IDs own the channel and a second teammate cannot speed it up")
	s.set_count(helper, "wood", GameSim.RECIPES[GameSim.recipe_idx("hammer")][1].wood)
	s.set_count(helper, "stone", GameSim.RECIPES[GameSim.recipe_idx("hammer")][1].stone)
	s.set_count(q, "wood", GameSim.RECIPES[GameSim.recipe_idx("hammer")][1].wood)
	s.set_count(q, "stone", GameSim.RECIPES[GameSim.recipe_idx("hammer")][1].stone)
	q.pos = GameSim.WORKBENCH_POS + Vector2(0, 24)
	check(not s.can_craft(helper, GameSim.recipe_idx("hammer"), false) and s.can_craft(q, GameSim.recipe_idx("hammer"), false), "only the radio builder is prevented from crafting another item at the same time")
	helper.inter = false
	s.tick_players(0.01)
	check(s.radio_builder == -1 and s.radio_build_t > 1, "radio repair continues without holding E")
	helper.pos += Vector2(8, 0)
	s.tick_players(0.01)
	check(s.radio_builder == null and s.radio_build_t == 0, "moving cancels the shared assembly channel")
	q.pos = GameSim.RADIO_POS + Vector2(0, 24)
	s.phase = "night"
	q.inside = true
	s.try_build_radio(q, 10)
	check(not s.radio_built and s.radio_build_t == 0, "radio cannot be assembled at night")
	s.phase = "day"
	q.inside = false
	q.inter = true
	s.interact(q, 1)
	check(s.radio_build_t == 0 and s.radio_builder == null, "ordinary world interaction does not start radio repairs")
	s.action(q.id, "radio_repair", null)
	s.tick_players(1)
	q.inter = false
	s.tick_players(0.01)
	check(s.radio_build_t > 1 and s.supplies_got() == 3 and s.radio_parts_placed.count(1) == 3, "one repair action keeps running after E is released without losing installed parts")
	q.pos += Vector2(8, 0)
	s.tick_players(0.01)
	check(s.radio_build_t == 0, "moving cancels radio assembly")
	q.pos = GameSim.RADIO_POS + Vector2(0, 24)
	s.action(q.id, "radio_repair", null)
	s.tick_players(1)
	q.invuln = 0
	s.hurt(q, 2)
	check(s.radio_build_t == 0 and not s.radio_built, "damage interrupts assembly")
	s.k = 5
	s.phase = "day"
	q.inter = false
	s.action(q.id, "radio_repair", null)
	for i in range(49):
		s.tick_players(0.1)
	check(not s.radio_built, "day 5 is allowed but assembly takes its full five seconds")
	s.tick_players(0.1)
	check(s.radio_built and s.radio_build_t == 0, "one assembled radio uses all three team parts")
	s.interact(q, 10)
	check(s.radio_built and s.supplies_got() == 3, "assembled radio cannot be duplicated or lose parts")
	s.night()
	check(s.phase == "night", "an online radio allows the final night to begin")
	s.enemies = []
	s.t = 0
	s.check_end(0.05)
	check(s.phase == "night" and s.ext == 60.0, "radio plus a clear pad starts the ten-second rescue countdown")
	s.check_end(SimPhases.LANDING_HOLD)
	check(s.phase == "result" and s.result[0], "radio plus a clear pad leads to rescue")
	s.start_match()
	s.k = 5
	s.night()
	check(s.phase == "result" and not s.result[0], "night 5 enforces the radio deadline")
	s.start_match()
	check(not s.radio_built and s.supplies_got() == 0 and s.radio_parts_placed.count(1) == 0 and s.exploration_chests.all(func(c): return not c.opened), "new match resets the radio table and rerolls sealed chests")
	var allowed = ["light_armour", "stone_armour", "titanium_armour", "bandage", "revive", "healing_flask", "repair_kit", "chest_key"]
	check(allowed.all(func(id): return GameSim.RECIPES.any(func(r): return Cs.s(r[3]) == id)) and GameSim.recipe_idx("base") < 0, "armour, medicine, unified repair kit and keys remain craftable")
	check(["gathering_kit", "crafting_kit"].all(func(id): return not GameSim.ITEMS.has(id) and not GameSim.CHEST_SUPPORT.has(id) and not GameSim.RECIPES.any(func(r): return r[3] == id)), "gathering and crafting kits have no item, recipe or chest loot entry")
	check(["haste_tonic", "poison_flask", "vine_trap"].all(func(id): return not GameSim.RECIPES.any(func(r): return Cs.s(r[3]) == id)), "speed, poison and traps remain loot only")
	q.pos = GameSim.WORKBENCH_POS + Vector2(0, 24)
	q.inv = SimInventory.empty_slots(8)
	s.unlock = 0
	s.set_count(q, "wood", 18)
	s.set_count(q, "stone", 12)
	s.finish_craft(q, GameSim.recipe_idx("bow"))
	check(s.count(q, "bow") == 1 and s.count(q, "arrow") == 0, "crafting a day-one bow needs no titanium and gives no free arrows")
	q.sel = range(q.inv.size()).filter(func(i): return SimInventory.is_bow(q.inv[i]))[0]
	check(GameSim.recipe_idx("arrow") < 0 and SimInventory.consume_bow_ammo(q) == "arrow", "crafted bow fires infinite normal arrows without a normal-arrow recipe")
	var rk_idx: int = GameSim.recipe_idx("repair_kit")
	check(is_equal_approx(s.player_craft_duration(q, 0), 3.0) and is_equal_approx(s.player_craft_duration(q, rk_idx), 3.0), "crafting uses normal three-second recipes including unified repair kit")
	q.role = 2
	s.base_hp = 500
	s.set_count(q, "wood", 6)
	s.set_count(q, "stone", 5)
	s.set_count(q, "titanium", 2)
	s.finish_craft(q, rk_idx)
	check(s.count(q, "repair_kit") == 1 and s.count(q, "wood") == 0 and s.count(q, "stone") == 0 and s.count(q, "titanium") == 0, "unified repair kit crafts cleanly")
	q.pos = Vector2(0, 48)
	check(s.use_tactical_item(q, "repair_kit", Vector2.ZERO), "unified repair kit starts base generator repair")
	s.tick_field_repair(q, 3.1)
	check(s.base_hp == 600 and s.count(q, "repair_kit") == 0, "unified repair kit restores +100 base HP and consumes 1 kit")
	q.role = 0
	q.pos = GameSim.WORKBENCH_POS + Vector2(0, 24)
	q.inv = SimInventory.empty_slots(8)
	s.set_count(q, "wood", 10)
	s.set_count(q, "stone", 10)
	check(Bots.fetch_rescue_by_day(s, q, 0.05) and q.craft_idx >= 0 and GameSim.RECIPES[q.craft_idx][3] == "chest_key", "Scout bot still starts the chest key recipe after kit removal")
	s.tick_craft(q, 3.0)
	check(s.count(q, "chest_key") == 1 and s.count(q, "wood") == 0 and s.count(q, "stone") == 0, "bot chest key craft completes and spends the correct materials")
