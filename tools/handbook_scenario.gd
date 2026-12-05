class_name HandbookScenario
extends RefCounted

var game: Main
var sim: GameSim

## Return the clip length in seconds, between 6 and 10.
func seconds() -> float:
	return 8.0

## List the lobby crew as {role, name} dictionaries, with player 1 first.
func crew() -> Array:
	return [{"role": 2, "name": "Engineer"}]

## Set up the situation after the match starts and before the first frame.
func stage(_game: Main, _sim: GameSim) -> void:
	pass

## Send each player's input for this physics tick. The clip starts at t = 0.
func drive(_t: float, _dt: float) -> void:
	pass

## Return a reachable step toward the goal for use with send_input().
func walk_toward(id: int, goal: Vector2, dt: float) -> Vector2:
	var player: Dictionary = sim.players[id]
	var pos: Vector2 = player.pos
	var waypoint: Vector2 = GameSim.Bots.waypoint(sim, pos, goal)
	waypoint = sim.navigate(pos, waypoint, Main.BODY_R, false)
	return pos.move_toward(waypoint, sim.player_speed(player) * dt)

## Submit the same input a player would send, standing still unless given a step.
func send_input(id: int, aim: float, interact := false, attack := false,
		position := Vector2.INF, enter := false) -> void:
	var player: Dictionary = sim.players[id]
	var pos: Vector2 = player.pos if position == Vector2.INF else position
	sim.input(id, pos, aim, attack, interact, enter, player.tp, player.input_sequence + 1)
	if id == game.my_id:
		game.local_pos = player.pos

## Hold the camera on a fixed point, including on the frame after a staged teleport.
func hold_camera(centre: Vector2) -> void:
	game.camera_tp = game.local_tp
	game.camera_focus = centre
	game.cam.position = centre
