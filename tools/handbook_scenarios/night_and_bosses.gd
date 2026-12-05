## Cut from the door fight to the boss at 6 seconds.
extends HandbookScenario

var grunt: Dictionary
var wrecker: Dictionary
var boss_enemy: Dictionary
var saw_windup := false
var saw_telegraph := false
var passed := false
var boss_hp: float
var door: Vector2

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
	game.zoom_i = 0
	door = GameSim.DOOR_POS[0]
	sim.teleport(sim.players[1], door + Vector2(-90, 0))
	sim.teleport(sim.players[2], door + Vector2(-48, 35))
	sim.players[1].inv[0] = ["titanium_blade", 1]
	sim.players[2].inv[0] = ["titanium_blade", 1]
	grunt = sim.spawn(GameSim.GRUNT, 0, 4, false)
	grunt.pos = door + Vector2(-125, 0)
	wrecker = sim.spawn(GameSim.WRECKER, 0, 6, false)
	wrecker.pos = door + Vector2(-190, 0)

func drive(t: float, dt: float) -> void:
	var scout: Dictionary = sim.players[1]
	var engineer: Dictionary = sim.players[2]
	if t < 6.0:
		if grunt.has("wind_kind"):
			saw_windup = true
		var step := Vector2.INF
		if saw_windup and t < 1.4:
			step = walk_toward(1, door + Vector2(-35, 0), dt)
		if is_equal_approx(t, 1.4):
			assert(saw_windup and scout.hp == scout.maxhp, "Scout must dodge the Grunt windup")
		if t >= 1.4 and not passed:
			step = walk_toward(1, door + Vector2(-130, -55), dt)
		if Vector2(wrecker.pos).x > Vector2(scout.pos).x:
			passed = true
		if passed and not sim.enemies.has(grunt):
			step = walk_toward(1, Vector2(wrecker.pos), dt)
		var target: Vector2 = Vector2(grunt.pos) if sim.enemies.has(grunt) else Vector2(wrecker.pos)
		send_input(1, (target - Vector2(scout.pos)).angle(), false, t >= 1.4, step)
		send_input(2, (Vector2(wrecker.pos) - Vector2(engineer.pos)).angle(), false, passed, walk_toward(2, Vector2(wrecker.pos), dt) if passed else Vector2.INF)
		return
	if is_equal_approx(t, 6.0):
		assert(passed and not sim.enemies.has(wrecker), "Crew must kill the Wrecker")
		sim.enemies.clear()
		sim.k = 2
		sim.boss_plan = [GameSim.BURROWER, GameSim.BURROWER]
		sim.night()
		sim.active = [0]
		sim.next_wave = INF
		sim.spawn_boss()
		boss_enemy = sim.boss()
		assert(boss_enemy != null, "Boss must spawn")
		boss_enemy.pos = door + Vector2(-230, 0)
		boss_enemy.sig_cd = 0.8
		boss_enemy.next_burrow_skill = "spines"
		boss_hp = scout.hp
		sim.teleport(scout, door + Vector2(-90, 0))
		sim.teleport(engineer, door + Vector2(-30, 50))
	if not sim.tele.is_empty():
		saw_telegraph = true
	if is_equal_approx(t, 8.5):
		assert(saw_telegraph, "Boss must mark an attack")
		assert(scout.hp == boss_hp, "Scout must avoid the boss attack")
	var step := walk_toward(1, door + Vector2(-90, 145), dt) if saw_telegraph else Vector2.INF
	send_input(1, (Vector2(boss_enemy.pos) - Vector2(scout.pos)).angle(), false, false, step)
	send_input(2, PI)
