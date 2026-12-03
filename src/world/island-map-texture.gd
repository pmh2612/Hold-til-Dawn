class_name IslandMapTexture
extends RefCounted

# ---- src/world/IslandMapTexture.cs
# Owner: Mai Thien Ngon. The terrain image both map sizes draw: sea and shallows, beach, grass, the safe zone,
# woods, hills, pond, swamp, the base floor, landmark soils, the rivers with their bridges, and the flat floors and
# docks stamped over them. Landmark dots, towers, doors, pads, teammates and the camera view are drawn live on top
# by the HUD (main.gd draw_minimap).
#
# The painting is strictly offline: tools/bake-island-map.gd writes art/maps/island_map.png and the client only
# loads that packaged image. Joining a match used to bake these 129,600 terrain pixels on the render thread and
# froze the first HUD frame for about 2.8 s. tests/LandmarkGroundCheck.tscn re-bakes and compares every pixel, so a
# terrain change that outdates the PNG fails that check.
#
# This script holds no reference to the image it produces: the gameplay client preloads it (main.gd) and the
# freshness check loads it, so the generator still runs from a checkout where the PNG is missing or stale.
const SIZE: int = 360
const PATH: String = "res://art/maps/island_map.png"
# Printed by the freshness check when the packaged image cannot be used.
const REGENERATE: String = "godot --headless --path . tools/BakeIslandMap.tscn"
const T: float = GameSim.T

# world half-width covered by the map: the island plus a strip of sea
static func reach() -> float:
	return 82.0 * IslandMap.SCALE * T

# The complete terrain image, from the fixed world layout (WorldGeometry). No SceneTree and no rendering needed.
static func paint(world) -> Image:
	var im = Image.create_empty(SIZE, SIZE, false, Image.FORMAT_RGBA8)
	var reach_: float = reach()
	var per: float = 2 * reach_ / SIZE
	var half: Vector2 = Vector2(GameSim.HALF)
	var safe: float = float(GameSim.SAFE_D)
	var tile: float = float(T)
	var sc: float = IslandMap.SCALE
	var deep: Color = Color("163346")
	var sand: Color = Color("CDB688")
	var shallow = [Color("1E4256"), Color("27546A"), Color("33707F")]
	var outer: Color = Color("5A6F3A")
	var inner: Color = Color("6E8548")
	var woods: Color = Color("4C6230")
	var floor_: Color = Color("4F4B42")
	var wall_: Color = Color("CFC5AC")
	var terrain = world
	var shade_box = IslandMap.shade.map(func(s): return _box(s, 0))
	var ground_mask = LandmarkGroundMask.new(terrain, Rect2(Vector2.ONE * -reach_, Vector2.ONE * (2 * reach_)), 3)
	for y in range(SIZE):
		for x in range(SIZE):
			var p = Vector2((x + 0.5) * per - reach_, (y + 0.5) * per - reach_)
			var d: float = IslandMap.depth(p)
			var col: Color = Color(0, 0, 0, 0)
			if d < 0:
				col = shallow[2] if d > -2 * sc * tile else shallow[1] if d > -5 * sc * tile else shallow[0] if d > -9 * sc * tile else deep
			elif not IslandMap.on_grass(p):
				col = sand
			elif absf(p.x) < half.x and absf(p.y) < half.y:
				col = wall_ if absf(p.x) > half.x - per or absf(p.y) > half.y - per else floor_
			else:
				col = inner if float(WorldGeometry.wall_dist(p)) < safe else outer
				for i in range(IslandMap.shade.size()):
					if shade_box[i].has_point(p) and IslandMap.in_polygon(IslandMap.shade[i], p):
						col = col.lerp(woods, 0.6)
				for h in IslandMap.hills:
					for k in range(h.rings.size()):
						if p.distance_to(h.top) < 14 * sc * tile and IslandMap.in_polygon(h.rings[k], p):
							col = Color("6E8048").lerp(Color("A49C7E"), float(k) / maxi(1, h.rings.size() - 1))
				if p.distance_to(terrain.swamp_centre) < terrain.swamp_r * 0.85:
					col = Color("55583A")
				for pd in terrain.ponds:
					if IslandMap.in_polygon(pd.edge, p):
						col = Color("3B6A86")
			if d >= 0:
				for soil in WorldGeometry.landmark_soils:
					if not terrain.lm_at.has(soil.id):
						continue
					var coverage: float = WorldLandmarkDetails.soil_coverage(soil, p - terrain.soil_centre(soil))
					if coverage > 0 and ground_mask.can_paint(p, 3, true, false):
						col = col.lerp(terrain.cave_ground_colour(p) if soil.id == 16 else Color(soil.hex), coverage)
			# the rivers, and their bridges across them
			if d >= 0 and IslandMap.in_river(p):
				col = Color("9C7A4E") if IslandMap.on_bridge(p) else shallow[2]
			elif d >= 0 and IslandMap.in_river(p, IslandMap.RIVER_BANK):
				col = Color("6B6A45")
			im.set_pixel(x, y, col)
	for _it1 in terrain.floors:
		var f = _it1[0]
		var surface: Color = Color("A9A79C")
		for site in terrain.lookouts.values():
			if site.deck == f:
				surface = Color("B4B69A" if site.id == 12 else "A8B9B0")
		_fill(f, surface, im, per, reach_)
	for d in IslandMap.docks:
		_fill(d, Color("8C7150"), im, per, reach_)
	return im

# The stamped floors and docks of paint(), one flat rectangle each.
static func _fill(f: Rect2, col: Color, im, per, reach_) -> void:
	for py in range(int((f.position.y + reach_) / per), int((f.end.y + reach_) / per) + 1):
		for px_ in range(int((f.position.x + reach_) / per), int((f.end.x + reach_) / per) + 1):
			if px_ >= 0 and py >= 0 and px_ < SIZE and py < SIZE:
				im.set_pixel(px_, py, col)

static func _box(pts, grow: float) -> Rect2:
	var r = Rect2(Vector2.INF, Vector2.ZERO)
	var first: bool = true
	for p in pts:
		if first:
			r = Rect2(p, Vector2.ZERO)
			first = false
		else:
			r = r.expand(p)
	return r.grow(grow)
