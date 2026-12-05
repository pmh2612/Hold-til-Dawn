## Cuts from gathering to dusk at 3 seconds, then to night at 5 seconds.
extends HandbookScenario

# The night camera, relative to door A: the door fight on the left, the base interior on the right.
const NIGHT_CAMERA := Vector2(46, -8)

var node: Dictionary
var initial_amount: int

func seconds() -> float:
	return 9.0

func crew() -> Array:
	return [{"role": 0, "name": "Scout"}, {"role": 2, "name": "Engineer"}]

func stage(_game: Main, _sim: GameSim) -> void:
	node = sim.nodes[0]
	for candidate in sim.nodes:
		if Vector2(candidate.pos).length_squared() < Vector2(node.pos).length_squared():
			node = candidate
	initial_amount = node.amount
	sim.teleport(sim.players[1], Vector2(node.pos) + Vector2(0, 40))
	sim.teleport(sim.players[2], Vector2(node.pos) + Vector2(55, 40))

func drive(t: float, _dt: float) -> void:
	if is_equal_approx(t, 3.0):
		assert(node.amount < initial_amount, "Scout must gather a resource")
		game.act("skip")
	elif is_equal_approx(t, 5.0):
		sim.night()
		game.zoom_i = 1
		sim.next_wave = INF
		sim.active = [0]
		var door: Vector2 = GameSim.DOOR_POS[0]
		sim.teleport(sim.players[1], door + Vector2(-25, -8))
		sim.teleport(sim.players[2], door + Vector2(-30, 22))
		var enemy: Dictionary = sim.spawn(GameSim.GRUNT, 0, 4, false)
		enemy.pos = door + Vector2(-60, 10)
		var second: Dictionary = sim.spawn(GameSim.GRUNT, 0, 4, false)
		second.pos = door + Vector2(-70, -5)
	var scout: Dictionary = sim.players[1]
	var target: Vector2 = Vector2(node.pos) if t < 5.0 else GameSim.DOOR_POS[0] + Vector2(-150, 0)
	send_input(1, (target - Vector2(scout.pos)).angle(), t < 3.0, t >= 5.0)
	send_input(2, PI, false, t >= 5.0)
	if t >= 5.0:
		hold_camera(GameSim.DOOR_POS[0] + NIGHT_CAMERA)

## Hold the camera on a fixed point, including on the frame after a staged teleport.
func hold_camera(centre: Vector2) -> void:
	game.camera_tp = game.local_tp
	game.camera_focus = centre
	game.cam.position = centre
