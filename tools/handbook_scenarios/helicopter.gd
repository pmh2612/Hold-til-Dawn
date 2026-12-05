## Cut from the start of the clear-pad countdown to its last seconds at 4 seconds.
extends HandbookScenario

var pad: Vector2
var attackers: Array = []

func seconds() -> float:
	return 9.5

func crew() -> Array:
	return [{"role": 0, "name": "Scout"}, {"role": 2, "name": "Engineer"}]

func stage(_game: Main, _sim: GameSim) -> void:
	sim.k = 5
	sim.rescue_components = [1, 1, 1]
	sim.radio_parts_placed = [1, 1, 1]
	sim.radio_built = true
	sim.dawn()
	sim.night()
	sim.t = 0.0
	sim.elapsed = GameSim.NIGHT_LEN[4]
	sim.ext = -1.0
	sim.pad_clear = [0.0, 0.0, 0.0]
	sim.night_quota = 0
	SimNightSpawns.reset_night_spawns(sim)
	sim.next_wave = INF
	for i in [1, 2]:
		var guard: Dictionary = sim.spawn(GameSim.GRUNT, i, 10)
		guard.pos = SimWorld.pad_pos(i)
		guard.stun_until = INF
	pad = SimWorld.pad_pos(0)
	for offset in [Vector2(-15, 0), Vector2(15, 0)]:
		var enemy: Dictionary = sim.spawn(GameSim.GRUNT, 0, 10)
		enemy.pos = pad + offset
		attackers.append(enemy)
	sim.teleport(sim.players[1], pad + Vector2(-45, 0))
	sim.teleport(sim.players[2], pad + Vector2(45, 0))
	sim.players[1].inv[0] = ["titanium_blade", 1]
	sim.players[2].inv[0] = ["titanium_blade", 1]
	game.zoom_i = 0

func drive(t: float, _dt: float) -> void:
	var scout: Dictionary = sim.players[1]
	var engineer: Dictionary = sim.players[2]
	if is_equal_approx(t, 4.0):
		assert(sim.pad_is_clear(0) and sim.pad_clear[0] > 0.0, "Crew must clear pad A and start its countdown")
		sim.pad_clear[0] = 7.0
	if is_equal_approx(t, 8.0):
		var event := InputEventKey.new()
		event.keycode = KEY_SPACE
		event.pressed = true
		game.get_viewport().push_input(event)
	if is_equal_approx(t, 9.0):
		assert(sim.phase == "result" and sim.result_info[1] == "Helicopter landed at pad A", "The clear pad must trigger the rescue")
	var target: Vector2 = pad
	for enemy in attackers:
		if sim.enemies.has(enemy):
			target = enemy.pos
			break
	send_input(1, (target - Vector2(scout.pos)).angle(), false, t < 4.0)
	send_input(2, (target - Vector2(engineer.pos)).angle(), false, t < 4.0)
