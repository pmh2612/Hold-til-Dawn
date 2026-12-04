class_name GeometryCheck
extends Node
var fails = 0

func check(ok, message) -> void:
	print(("ok   " if ok else "FAIL ") + Cs.s(message))
	if not ok:
		fails += 1

func fixture() -> Variant:
	var s = GameSim.new()
	s.add_player(1, "Engineer", 2)
	s.start_match()
	s.nodes.clear()
	s.towers = [null, null, null]
	s.world.static_solids = []
	s.world.rebuild([], [])
	return s

func _ready() -> void:
	# try (GDScript has no exceptions; the body runs unguarded)
	run_checks()
	# catch (Exception error) dropped

func check_prediction(full: WorldGeometry) -> void:
	var predicted := WorldGeometry.for_prediction()
	var other := WorldGeometry.for_prediction()
	var radius: float = 0.3 * GameSim.T
	var cave_wall: Vector2 = Vector2(full.cave_floor[3]).lerp(full.cave_floor[4], 0.5)
	var weather_wall: Vector2 = Vector2(full.weather_walls[0][0]).lerp(full.weather_walls[0][1], 0.5)
	var samples := [
		[cave_wall + Vector2(0, 65), cave_wall],
		[weather_wall + Vector2(0, 65), weather_wall],
		[full.cave_entrance + Vector2(48, 0), full.cave_entrance],
	]
	var equal_moves := predicted.cave_walls == full.cave_walls and predicted.weather_walls == full.weather_walls
	for sample in samples:
		var expected := full.move_body_fast(sample[0], sample[1], radius, [])
		equal_moves = equal_moves and predicted.move_body_fast(sample[0], sample[1], radius, []).is_equal_approx(expected)
	self.check(equal_moves, "prediction collision matches generation at cave and weather walls")
	# The first two destinations must actually exercise collision.
	self.check(not full.move_body_fast(samples[0][0], cave_wall, radius, []).is_equal_approx(cave_wall)
		and not full.move_body_fast(samples[1][0], weather_wall, radius, []).is_equal_approx(weather_wall),
		"prediction probes hit both generated walls")
	var tower_pos := Vector2(123, 204)
	var clear := other.resolve_fast(tower_pos, radius)
	predicted.rebuild([], [{"pos": tower_pos}], [])
	self.check(other.resolve_fast(tower_pos, radius).is_equal_approx(clear)
		and predicted.resolve_fast(tower_pos, radius).distance_to(clear) > 0.01,
		"prediction instances have independent dynamic colliders")

func check_walkable_navigation_gap() -> void:
	var sim := GameSim.new()
	sim.add_player(1, "Engineer", 2)
	sim.start_match(37)
	var w: WorldGeometry = sim.world
	var walls: Array = SimWorld.outside_navigation_walls
	var radius: float = 0.3 * GameSim.T
	var start := Vector2i(-80, 52)
	var gap := Vector2(-80, 51) * GameSim.T
	var end := Vector2i(-79, 51)
	var from := Vector2(start) * GameSim.T
	var to := Vector2(end) * GameSim.T
	check(w.move_body_fast(from, gap, radius, walls).is_equal_approx(gap)
		and w.move_body_fast(gap, to, radius, walls).is_equal_approx(to)
		and w.navigation_segment_clear(from, gap, radius, walls, Vector2.INF)
		and w.navigation_segment_clear(gap, to, radius, walls, Vector2.INF),
		"player body can walk both legs of the narrow gap")
	var day_walls: Array = SimWorld.wall_rects(SimWorld.door_mask(sim))
	w.prebuild_navigation([[radius, walls], [radius, day_walls]])
	var builds := w.navigation_grid_builds
	var grid: AStarGrid2D = w.get_navigation_grid(radius, walls).grid
	w.get_navigation_grid(radius, day_walls)
	check(builds >= 2 and w.navigation_grid_builds == builds, "prebuilt navigation grids serve their first queries from cache")
	check(not grid.get_id_path(start, end).is_empty(), "navigation routes through the walkable gap")
	for rail in IslandMap.bridge_rails:
		var barrier := rail.grow(radius)
		var lo := Vector2i((barrier.position / GameSim.T).ceil())
		var hi := Vector2i((barrier.end / GameSim.T).floor())
		for y in range(lo.y, hi.y + 1):
			for x in range(lo.x, hi.x + 1):
				var cell := Vector2i(x, y)
				var at := Vector2(cell) * GameSim.T
				if not grid.is_point_solid(cell) or w.navigation_segment_clear(at, at, radius, walls, Vector2.INF):
					check(false, "bridge rail blocks movement and navigation at %s" % cell)
					return
	check(true, "bridge rail barriers block the same cells in movement and navigation")
	w.rebuild(sim.nodes, [{"pos": gap}], sim.built_walls)
	var blocked: AStarGrid2D = w.get_navigation_grid(radius, walls).grid
	check(blocked.get_id_path(start, end).is_empty(), "adding a tower closes the cached navigation gap")
	w.rebuild(sim.nodes, sim.towers, sim.built_walls)
	var reopened: AStarGrid2D = w.get_navigation_grid(radius, walls).grid
	check(not reopened.get_id_path(start, end).is_empty(), "removing the tower reopens the navigation gap")

func run_checks() -> void:
	var first = WorldGeometry.new()
	var second = WorldGeometry.new()
	self.check_prediction(first)
	check_walkable_navigation_gap()
	self.check(first.deco == second.deco and first.solids == second.solids, "server and renderer build identical scenery/colliders")
	self.check(first.harvest_sites.any(func(s): return s.pos == Vector2(960, 320)), "Godot map scene supplies a harvestable hand-placed rock")
	self.check(first.harvest_sites.any(func(s): return s.pos == Vector2(960, 320) and s.radius == 18), "Inspector collider radius is preserved for the harvestable rock")
	self.check(absf(WorldGeometry.circle_hit(Vector2.ZERO, Vector2(100, 0), Vector2(50, 0), 10) - 0.4) < 0.0001, "swept collision catches a target between frame endpoints")
	self.check(WorldGeometry.circle_hit(Vector2.ZERO, Vector2(100, 0), Vector2(150, 0), 10) == INF, "segment does not hit objects beyond its endpoint")
	self.check(WorldGeometry.circle_hit(Vector2.ZERO, Vector2.ZERO, Vector2.ZERO, 10) == 0, "zero-length segment inside a collider is safe")
	var s = self.fixture()
	s.world.static_solids = [[Vector2(500, 0), 24.0, true]]
	s.world.rebuild([], [])
	var moved: Vector2 = Vector2(s.move_actor(Vector2(400, 0), Vector2(600, 0), 10))
	self.check(moved.x <= 466.01 and moved.distance_to(Vector2(500, 0)) >= 33.99, "large movement cannot tunnel through a rock")
	var pos = Vector2(400, 0)
	var clear = true
	for i in 160:
		var way: Vector2 = Vector2(s.navigate(pos, Vector2(650, 0), 10, false))
		pos = s.move_actor(pos, pos + (way - pos).normalized() * minf(4, pos.distance_to(way)), 10)
		clear = clear and pos.distance_to(Vector2(500, 0)) >= 33.9
	self.check(clear and pos.distance_to(Vector2(650, 0)) < 8, "navigation reaches the goal around a rock without entering it")
	var p = s.players[1]
	p.pos = Vector2(400, 0)
	p.move_credit = 30.0
	s.input(1, Vector2(1500, 0), 0, false, false, false, p.tp)
	self.check(p.pos.distance_to(Vector2(400, 0)) <= 30.01, "server limits an arbitrary client position jump")
	var before: Vector2 = Vector2(p.pos)
	s.input(1, Vector2(NAN, 0), NAN, false, false, false, p.tp)
	self.check(p.pos == before and is_finite(p.aim), "invalid network coordinates/aim do not poison the simulation")
	s = self.fixture()
	p = s.players[1]
	p.pos = Vector2(650, 0)
	p.hp = 100
	p.invuln = 0
	s.world.static_solids = [[Vector2(500, 0), 24.0, true]]
	s.world.rebuild([], [])
	s.proj = [{"pos": Vector2(400, 0), "vel": Vector2(400, 0), "dmg": 10.0, "ttl": 1.0}]
	s.tick_proj(0.8)
	self.check(p.hp == 100 and s.proj.is_empty(), "rock absorbs a projectile before it reaches the player")
	s.world.static_solids = []
	s.world.rebuild([], [])
	s.proj = [{"pos": Vector2(400, 0), "vel": Vector2(400, 0), "dmg": 10.0, "ttl": 1.0}]
	s.tick_proj(0.8)
	self.check(p.hp == 90 and s.proj.is_empty(), "projectile hits a player even when both endpoints are outside the hitbox")
	s.place_tower(0, Vector2(-400, 0))
	var target = s.spawn(GameSim.GRUNT, 0, 0, false)
	target.pos = Vector2(-550, 0)
	s.world.static_solids = [[Vector2(-475, 0), 24.0, true]]
	s.world.rebuild([], s.towers)
	s.tick_towers(0.5)
	self.check(target.hp == target.maxhp, "tower does not shoot through a rock")
	s.world.static_solids = []
	s.world.rebuild([], s.towers)
	s.tick_towers(0.5)
	self.check(absf(target.hp - target.maxhp + 4.0) < 0.01, "tower shoots normally when its line of sight clears")
	s.enemies.clear()
	s.towers = [null, null, null]
	s.world.rebuild([], [])
	s.phase = "night"
	p.pos = Vector2(150, 80)
	p.aim = 0
	var enemy = s.spawn(GameSim.GRUNT, 2, 0, false)
	enemy.pos = Vector2(210, 80)
	s.attack(p)
	self.check(enemy.hp == enemy.maxhp, "melee cannot damage an enemy through a closed base wall")
	p.pos = Vector2(215, 80)
	s.attack(p)
	self.check(enemy.hp < enemy.maxhp, "unobstructed melee still deals damage")
	s = self.fixture()
	p = s.players[1]
	p.pos = Vector2(400, 0)
	p.inter = true
	s.nodes = [{"type": 0, "pos": Vector2(432, 0), "amount": 5}]
	s.tick(0.1)
	self.check(p.activity == "gather" and s.snapshot().ps[1][22] == "gather", "gather animation state is authoritative and included in snapshots")
	p.inter = false
	s.tick(0.1)
	self.check(p.activity == "gather", "gather animation continues after interaction is released")
	p.pos += Vector2(4, 0)
	s.tick(0.1)
	self.check(p.activity == "idle", "moving stops the activity animation")
	s = self.fixture()
	s.world.static_solids = [[Vector2(500, 0), 24.0, true]]
	s.world.rebuild([], [])
	p = s.players[1]
	p.pos = Vector2(650, 0)
	enemy = s.spawn(GameSim.GRUNT, 2, 0, false)
	enemy.pos = Vector2(400, 0)
	enemy.state = 1
	enemy.target = 1
	enemy.anchor = enemy.pos
	clear = true
	for i in 90:
		s.tick_enemies(0.05)
		clear = clear and enemy.pos.distance_to(Vector2(500, 0)) >= 39.9
	self.check(clear and enemy.pos.x > 560, "enemy follows a route around scenery")
	var bot = s.players[1]
	bot.pos = Vector2(400, 0)
	bot.nav_t = 0.0
	clear = true
	for i in 100:
		bot.nav_t -= 0.05
		Bots.move(s, bot, Vector2(650, 0), 0.05)
		clear = clear and bot.pos.distance_to(Vector2(500, 0)) >= 33.5
	self.check(clear and bot.pos.distance_to(Vector2(650, 0)) < 12, "bot walks around the same obstacle as the player and enemy")
	print("GEOMETRY ALL OK" if fails == 0 else "GEOMETRY FAILED %d" % [fails])
	get_tree().quit(fails)
