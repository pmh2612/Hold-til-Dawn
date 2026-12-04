class_name ResourceLayoutCheck
extends Node

func _ready() -> void:
	var previous_failures := Cs.failures
	check_layout()
	get_tree().quit(1 if Cs.failures > previous_failures else 0)

func check_layout() -> void:
	# try (GDScript has no exceptions; the body runs unguarded)
	var s = GameSim.new()
	s.add_player(1, "Engineer", 2)
	s.add_player(2, "Scout", 0)
	s.start_match(42)
	if s.seed_at_start != 42:
		Cs.fail("Match did not use the requested layout seed")
	var w = s.world
	# The first bot and enemy route plans must find their navigation grids already built by start_match.
	var builds: int = w.navigation_grid_builds
	var searches: int = w.navigation_path_searches
	for query in [[Vector2(-400, 80), Vector2(400, 80), 0.3 * GameSim.T, false], [Vector2(-400, 0), Vector2(400, 0), 0.5 * GameSim.T, true], [Vector2(-400, 0), Vector2(400, 0), 0.625 * GameSim.T, true], [Vector2(-400, 0), Vector2(400, 0), 1.1 * GameSim.T, true]]:
		s.navigate(query[0], query[1], query[2], query[3])
	if w.navigation_grid_builds != builds or w.navigation_path_searches <= searches:
		Cs.fail("The first bot and enemy path queries after start_match built %s new navigation grids" % [w.navigation_grid_builds - builds])
	for b in range(IslandMap.bridges.size()):
		var c: Vector2 = IslandMap.bridges[b][1]
		for radius in [9.6, 16.0, 35.0]:
			# Both directions, including the large boss body, can still cross the whole bridge.
			for sign_ in [-1, 1]:
				var start: Vector2 = c + Vector2(sign_ * (IslandMap.BRIDGE_HALF_LEN + 36), 0)
				var goal: Vector2 = c - Vector2(sign_ * (IslandMap.BRIDGE_HALF_LEN + 36), 0)
				var p: Vector2 = start
				for i in range(140):
					p = Vector2(s.move_actor(p, p.move_toward(goal, 3), radius))
				if p.distance_to(goal) > 4:
					Cs.fail("Bridge %s no longer supports radius %s: %s -> %s" % [b, Cs.s(radius), Cs.s(p / 32), Cs.s(goal / 32)])
					return
		for x in [-IslandMap.BRIDGE_HALF_LEN + 24, 0, IslandMap.BRIDGE_HALF_LEN - 24]:
			for side in [-1, 1]:
				var p: Vector2 = c + Vector2(x, 0)
				for i in range(100):
					p = w.move_body_fast(p, p + Vector2(0, side * 6), 9.6, [])
				var limit: float = IslandMap.BRIDGE_RAIL_OFFSET - IslandMap.BRIDGE_RAIL_RADIUS - 9.6
				if side * (p.y - c.y) > limit + 1.5:
					Cs.fail("Bridge %s rail can be crossed at %s" % [b, Cs.s(x)])
					return
				# Entering sideways from the bank must also stop at the rail.
				p = c + Vector2(x, side * (IslandMap.BRIDGE_RAIL_OFFSET + 36))
				for i in range(50):
					p = w.move_body_fast(p, p + Vector2(0, -side * 4), 9.6, [])
				if side * (p.y - c.y) < IslandMap.BRIDGE_RAIL_OFFSET + 16:
					Cs.fail("Bridge %s can be entered through a side rail at x=%s side=%s offset=%s" % [b, x, side, p - c])
					get_tree().quit(1)
					return
	print("BRIDGE RAILS ALL OK: all four bridges, both sides, dry abutments and boss crossings")
	var nodes = Array(s.nodes).duplicate()
	var minimum = [36, 32, 36]
	for type in range(3):
		var c: Vector2 = WorldHomeFarms.home_farm_centre(type)
		var here = Array(nodes.filter(func(n): return int(n["type"]) == type and WorldHomeFarms.in_home_farm_2(Vector2(n["pos"]), type))).duplicate()
		var soil = Cs.first_or_default(WorldGeometry.landmark_soils, func(p): return p.id == type + 2)
		if here.size() < minimum[type] or w.lm_at[type + 2] != c or w.soil_centre(soil) != c:
			Cs.fail("Home farm and its soil have different centres or insufficient resources")
			return
		if here.filter(func(n): return not n.get("ambient", true)).size() != 10 * GameSim.NODE_MUL:
			Cs.fail("Primary home resources were duplicated or lost")
			return
		for n in here:
			var p: Vector2 = Vector2(n["pos"])
			for offset in [Vector2.ZERO, Vector2.LEFT, Vector2.RIGHT, Vector2.UP, Vector2.DOWN]:
				if WorldLandmarkDetails.soil_coverage(soil, p - c + offset * (Harvestables.radius(n) + 3)) < 0.999:
					Cs.fail("Home %s resource has exposed grass around its footprint at %s" % [type, Cs.s(p / 32)])
					return
		var walker: Vector2 = c - Vector2(WorldGeometry.home_farm_radii.x + 24, 0)
		var goal: Vector2 = c + Vector2(WorldGeometry.home_farm_radii.x + 24, 0)
		for i in range(150):
			walker = Vector2(s.move_actor(walker, walker.move_toward(goal, 3), 9.6))
		if walker.distance_to(goal) > 3:
			Cs.fail("Home farm %s central aisle is blocked" % [type])
			return
		var outside: int = nodes.filter(func(n): return int(n["type"]) == type and not WorldHomeFarms.in_home_farm(Vector2(n["pos"]))).size()
		var expected_outside: int = w.outside_after[type]
		if type == 0 and "--force-layout-failure" in OS.get_cmdline_user_args():
			expected_outside = outside + 1
		if outside != expected_outside or absf(w.outside_after[type] - w.outside_before[type] * 0.75) > 3.5:
			Cs.fail("Outer material %s did not decrease by 25 percent" % [type])
			return
		print("HOME FARM %s: %s nodes, opaque ground, clear aisle; outer %s -> %s" % [type, here.size(), w.outside_before[type], w.outside_after[type]])
	if w.harvest_sites.filter(func(p): return p.type == 3 and w.in_cave_floor(p.pos)).size() != 19:
		Cs.fail("The wood/stone/herb reduction changed titanium veins")
		return
	var sprite_index = JSON.parse_string(FileAccess.get_file_as_string("res://art/nature/index.json"))
	for ore in w.harvest_sites.filter(func(p): return p.type == 3 and w.in_cave_floor(p.pos)):
		for stage in range(5):
			var sprite: String = ore.sprite if stage == 0 else Harvestables.stage_sprite(ore.sprite, stage)
			var tex: Texture2D = load("res://art/nature/" + sprite + ".png")
			var meta = sprite_index[sprite]
			# Use actual art dimensions and anchors, not the collision radius or placement helper.
			var r: Rect2 = Rect2(ore.pos - Vector2(meta[0], meta[1]), tex.get_size()).grow(6)
			var outline = PackedVector2Array([r.position, Vector2(r.end.x, r.position.y), r.end, Vector2(r.position.x, r.end.y)])
			for point in outline:
				if not w.in_cave_floor(point):
					Cs.fail("Titanium sprite extends outside the chamber: " + sprite)
					return
			for wall in w.cave_walls:
				for polygon in [wall[0], wall[1]]:
					if not Geometry2D.intersect_polygons(outline, PackedVector2Array(polygon)).is_empty():
						Cs.fail("Titanium overlaps a raised cave wall: " + sprite)
						return
	print("CAVE ORE ALL OK: 19 veins, all five sprite stages clear the floor edge and raised walls")
	if w.garden_beds.any(func(b): return w.harvest_sites.filter(func(p): return p.type == 2 and b.has_point(p.pos)).size() != 6):
		Cs.fail("The outer herb reduction did not preserve all six garden beds")
		return
	var titanium = Array(nodes.filter(func(n): return int(n["type"]) == 3 and not n.get("ambient", false))).duplicate()
	var sites = [5, 6, 7, 13, 14]
	for i in range(titanium.size()):
		var id: int = sites[i % sites.size()]
		if not (id == 5 or id == 7):
			continue
		var p: Vector2 = Vector2(titanium[i]["pos"])
		var soil = Cs.first_or_default(WorldGeometry.landmark_soils, func(s): return s.id == id)
		if WorldLandmarkDetails.soil_coverage(soil, p - w.lm_at[id]) < 0.95 or w.in_expedition_aisle(p):
			Cs.fail("Titanium at site %s follows the old map centre or blocks a passage" % [id])
			return
	for id in [5, 7, 11]:
		var site = w.expedition_sites[id]
		var p: Vector2 = site.centre + Vector2(0, site.half.y + 8) if id == 11 else site.centre + Vector2(-site.half.x - 5, 60 if id == 5 else 4)
		var goal: Vector2 = site.centre - Vector2(0, site.half.y + 8) if id == 11 else site.centre + Vector2(site.half.x + 5, 60 if id == 5 else 4)
		var i: int = 0
		while i < 500 and p.distance_to(goal) > 2:
			p = Vector2(s.move_actor(p, p.move_toward(goal, 3), 9.6))
			i += 1
		if p.distance_to(goal) > 3:
			Cs.fail("Resources block expedition passage %s at %s" % [id, Cs.s(p / 32)])
			return
	for id in [6, 13]:
		if not walk_compound_gate(s, id):
			return
	print("COMPOUND RESOURCE ACCESS ALL OK: both enclosed compounds can be entered and exited with all resources present")
	for id in [12, 17]:
		var p: Vector2 = w.compound_entrances[id]
		var goal: Vector2 = w.lm_at[id]
		var i: int = 0
		while i < 180 and p.distance_to(goal) > 2:
			p = Vector2(s.move_actor(p, p.move_toward(goal, 3), 9.6))
			i += 1
		if p.distance_to(goal) > 3:
			Cs.fail("Resources block lookout %s entrance" % [id])
			return
		goal = w.compound_entrances[id]
		i = 0
		while i < 180 and p.distance_to(goal) > 2:
			p = Vector2(s.move_actor(p, p.move_toward(goal, 3), 9.6))
			i += 1
		if p.distance_to(goal) > 3:
			Cs.fail("Resources block lookout %s exit" % [id])
			return
	print("LOOKOUT RESOURCE ACCESS ALL OK: both observation decks remain accessible with all resources present")
	# The gate sweep shares this world and rebuilds its colliders, so it stays after every walk above.
	for seed_ in [3, 4, 5, 42]:
		var solo = GameSim.new(w)
		solo.add_player(1, "Engineer", 2)
		solo.start_match(seed_)
		check_titanium_count(solo, seed_, 1)
		for id in [6, 13]:
			if not walk_compound_gate(solo, id):
				return
	print("SOLO COMPOUND GATES OK: seeds 3, 4, 5 and 42 keep both compound gates clear for a single Engineer")
	for seed_ in [20, 22, 41, 73]:
		for team in range(1, 6):
			var sim = GameSim.new(w)
			sim.add_player(1, "Engineer", 2)
			for j in range(2, team + 1):
				sim.add_player(j, "Scout", 0)
			sim.start_match(seed_)
			check_titanium_count(sim, seed_, team)
			for id in [6, 13]:
				if not compound_interior_routed(sim, id):
					Cs.fail("Compound %s interior is sealed off the navigation grid on seed %s with %s players" % [id, seed_, team])
					return
	print("COMPOUND INTERIORS OK: seeds 20, 22, 41 and 73 keep every enclosed compound routable at every team size")
	print("EXPEDITION RESOURCE ACCESS ALL OK: titanium follows rebuilt scenes and every passage remains clear with all resources present")
	print("RESOURCE LAYOUT ALL OK")
	# catch (Exception E) dropped

func walk_compound_gate(sim, id) -> bool:
	var gate: Vector2 = sim.world.compound_gates[id]
	var goal: Vector2 = sim.world.lm_at[id] + Vector2(0, -35)
	var p: Vector2 = gate + Vector2(0, 48)
	var i: int = 0
	while i < 200 and p.distance_to(goal) > 2:
		p = Vector2(sim.move_actor(p, p.move_toward(goal, 3), 9.6))
		i += 1
	if p.distance_to(goal) > 3:
		Cs.fail("Resources obstruct compound %s entrance at %s" % [id, Cs.s(p / 32)])
		return false
	goal = gate + Vector2(0, 48)
	i = 0
	while i < 200 and p.distance_to(goal) > 2:
		p = Vector2(sim.move_actor(p, p.move_toward(goal, 3), 9.6))
		i += 1
	if p.distance_to(goal) > 3:
		Cs.fail("Resources obstruct compound %s exit" % [id])
		return false
	return true

func compound_interior_routed(sim, id) -> bool:
	# The grid the bots plan on: the bot body radius against the day door-mask walls.
	var w: WorldGeometry = sim.world
	var radius: float = 0.3 * GameSim.T
	var walls: Array = SimWorld.wall_rects(SimWorld.door_mask(sim))
	var grid: AStarGrid2D = w.get_navigation_grid(radius, walls).grid
	var inside: Vector2i = WorldGeometry.open_cell_fast(grid, w.lm_at[id])
	if not Cs.has_point(w.compounds[id].grow(-24), Vector2(inside) * 32):
		Cs.fail("Compound %s interior centre is buried under navigation obstacles" % id)
		return false
	var outside: Vector2i = WorldGeometry.open_cell_fast(grid, w.compound_gates[id] + Vector2(0, 96))
	return grid.get_id_path(outside, inside).size() > 0

func check_titanium_count(sim, seed_: int, team: int) -> void:
	var count: int = sim.nodes.filter(func(n): return int(n.type) == 3).size()
	var expected: int = 19 + (8 + 8 * team) * GameSim.NODE_MUL
	if count != expected:
		Cs.fail("Titanium count %s instead of %s on seed %s with %s players" % [count, expected, seed_, team])
