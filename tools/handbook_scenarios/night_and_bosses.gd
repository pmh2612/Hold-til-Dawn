## Cut from the door fight to the boss at 6 seconds.
extends HandbookScenario

# Door fight: the camera centre and the spot beside the lane where the Scout lets the Wrecker pass.
const FIGHT_CAMERA := Vector2(-100, -5)
const ASIDE := Vector2(-95, -20)
# Players keep this far from a Grunt: outside its swing, inside their own blade reach.
const SAFE_GAP := 50.0
const BLADE_GAP := 62.0
# When each player turns on the Wrecker, so it is still standing at the door at 3 seconds.
const WRECKER_FIGHT := {1: 3.2, 2: 3.7}
# Boss beat: the boss foot is relative to the door and the camera to the foot. The boss stands in
# the right-hand column of the frame, clear of the HUD, and marks a fissure towards the Scout, who
# steps sideways out of it.
const BOSS_FOOT := Vector2(-130, 77)
const BOSS_CAMERA := Vector2(-100, -77)
const MARK_ANGLE := PI + 0.436
const SCOUT_DISTANCE := 100.0
const STEP_ASIDE := 52.0
const ENGINEER_START := Vector2(40, -105)
const ENGINEER_POST := Vector2(40, -36)

var grunt: Dictionary
var wrecker: Dictionary
var boss_enemy: Dictionary
var door: Vector2
var saw_windup := false
var passed := false
var saw_mark := false
var mark_from: Vector2
var mark_to: Vector2
var mark_half_width: float
var landed_clear := false

func seconds() -> float:
	return 9.5

func crew() -> Array:
	return [{"role": 0, "name": "Scout"}, {"role": 2, "name": "Engineer"}]

func stage(_game: Main, _sim: GameSim) -> void:
	sim.k = 3
	sim.dawn()
	sim.night()
	sim.next_wave = INF
	sim.active = [0]
	game.zoom_i = 1
	door = GameSim.DOOR_POS[0]
	sim.teleport(sim.players[1], door + Vector2(-90, 0))
	sim.teleport(sim.players[2], door + Vector2(-48, 35))
	sim.players[1].inv[0] = ["titanium_blade", 1]
	sim.players[2].inv[0] = ["titanium_blade", 1]
	grunt = sim.spawn(GameSim.GRUNT, 0, 4, false)
	grunt.pos = door + Vector2(-125, 0)
	wrecker = sim.spawn(GameSim.WRECKER, 0, 6, false)
	wrecker.pos = door + Vector2(-215, 0)

func drive(t: float, dt: float) -> void:
	var scout: Dictionary = sim.players[1]
	assert(scout.hp == scout.maxhp and scout.taken == 0.0, "The Scout must never be hit")
	if t < 6.0:
		door_fight(t, dt)
		hold_camera(door + FIGHT_CAMERA)
		return
	if is_equal_approx(t, 6.0):
		stage_boss()
	boss_beat(t, dt)
	hold_camera(door + BOSS_FOOT + BOSS_CAMERA)

## The Scout dodges the Grunt's first swing, the crew kills the Grunt from beyond its reach,
## the Scout stands aside while the Wrecker walks to the door, and the crew kills the Wrecker.
func door_fight(t: float, dt: float) -> void:
	var scout: Dictionary = sim.players[1]
	var grunt_alive := sim.enemies.has(grunt)
	if grunt_alive and grunt.has("wind_kind"):
		saw_windup = true
	if is_equal_approx(t, 1.0):
		assert(saw_windup, "The Grunt must wind up")
	if Vector2(wrecker.pos).x > Vector2(scout.pos).x:
		passed = true
	var foe: Dictionary = grunt if grunt_alive else wrecker
	for id in [1, 2]:
		var player: Dictionary = sim.players[id]
		var gap: float = Vector2(player.pos).distance_to(foe.pos)
		var step := Vector2.INF
		var attack := false
		if grunt_alive:
			# Nobody strikes until the dodged swing has missed.
			if grunt.has("wind_kind"):
				step = keep_gap(1, grunt, dt) if id == 1 else Vector2.INF
			elif saw_windup:
				step = keep_gap(id, grunt, dt)
				attack = gap <= BLADE_GAP + 2.0
		elif t < WRECKER_FIGHT[id]:
			step = walk_toward(id, door + (ASIDE if id == 1 else Vector2(-40, 30)), dt)
		else:
			step = keep_gap(id, wrecker, dt)
			attack = gap <= BLADE_GAP + 6.0
		send_input(id, (Vector2(foe.pos) - Vector2(player.pos)).angle(), false, attack, step)

## Step away inside a Grunt's swing, close in beyond blade reach, and hold in between.
func keep_gap(id: int, enemy: Dictionary, dt: float) -> Vector2:
	var pos: Vector2 = sim.players[id].pos
	var away: Vector2 = pos - Vector2(enemy.pos)
	if away.length() < SAFE_GAP:
		return walk_toward(id, pos + away.normalized() * 24.0, dt)
	if away.length() > BLADE_GAP:
		return walk_toward(id, enemy.pos, dt)
	return Vector2.INF

func stage_boss() -> void:
	var scout: Dictionary = sim.players[1]
	var engineer: Dictionary = sim.players[2]
	assert(passed and not sim.enemies.has(wrecker), "Crew must kill the Wrecker")
	sim.enemies.clear()
	sim.proj.clear()
	sim.tele.clear()
	sim.acid_pools.clear()
	sim.boss_fx.clear()
	sim.drops.clear()
	sim.k = 2
	sim.boss_plan = [GameSim.EARTHSHAKER, GameSim.EARTHSHAKER]
	sim.night()
	sim.active = [0]
	sim.next_wave = INF
	sim.spawn_boss()
	boss_enemy = sim.boss()
	assert(sim.enemies.size() == 1 and boss_enemy.kind == GameSim.EARTHSHAKER, "Only the announced boss may spawn")
	var foot: Vector2 = door + BOSS_FOOT
	boss_enemy.pos = foot
	boss_enemy.sig_cd = 0.0
	sim.teleport(scout, foot + Vector2.from_angle(MARK_ANGLE) * SCOUT_DISTANCE)
	sim.teleport(engineer, foot + ENGINEER_START)
	game._on_snap(GameSim.snapshot_for(sim.snapshot(), game.my_id))

## The boss marks a fissure under the Scout, the Scout steps out sideways before it erupts,
## and the Engineer closes in so the boss turns on the Engineer instead of following the Scout.
func boss_beat(t: float, dt: float) -> void:
	var scout: Dictionary = sim.players[1]
	var foot: Vector2 = door + BOSS_FOOT
	if not saw_mark and not sim.tele.is_empty():
		saw_mark = true
		mark_from = sim.tele[0].pos
		mark_to = sim.tele[0].end
		mark_half_width = sim.tele[0].r
		assert(off_mark(scout.pos) < 0.0, "The Scout must start inside the marked area")
	for fx in sim.boss_fx:
		if fx.kind == "quake_fissure" and int(fx.fired) > 0 and not landed_clear:
			assert(off_mark(scout.pos) > 0.0, "The Scout must leave the marked area before it erupts")
			landed_clear = true
	if is_equal_approx(t, 9.0):
		assert(saw_mark and landed_clear, "The boss must mark the ground and erupt there")
		assert(sim.enemies.size() == 1 and sim.enemies.has(boss_enemy), "The boss must stay the only enemy")
	var aside: Vector2 = foot + Vector2.from_angle(MARK_ANGLE) * SCOUT_DISTANCE \
		+ Vector2.from_angle(MARK_ANGLE + PI / 2) * STEP_ASIDE
	var scout_step := walk_toward(1, aside, dt) if saw_mark and t >= 6.4 else Vector2.INF
	send_input(1, (Vector2(boss_enemy.pos) - Vector2(scout.pos)).angle(), false, false, scout_step)
	var engineer: Dictionary = sim.players[2]
	var engineer_step := walk_toward(2, foot + ENGINEER_POST, dt) if saw_mark else Vector2.INF
	var reach: bool = Vector2(engineer.pos).distance_to(boss_enemy.pos) < 80.0
	send_input(2, (Vector2(boss_enemy.pos) - Vector2(engineer.pos)).angle(), false, reach, engineer_step)

## Return how far a point lies outside the marked strip; negative means inside it.
func off_mark(point: Vector2) -> float:
	return Geometry2D.get_closest_point_to_segment(point, mark_from, mark_to).distance_to(point) - mark_half_width

## Hold the camera on a fixed point, including on the frame after a staged teleport.
func hold_camera(centre: Vector2) -> void:
	game.camera_tp = game.local_tp
	game.camera_focus = centre
	game.cam.position = centre
