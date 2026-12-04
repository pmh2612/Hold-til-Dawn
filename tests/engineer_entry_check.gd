extends Node

var checks: int = 0
var failed: bool = false

func check(ok: bool, label: String) -> void:
	checks += 1
	if ok:
		print("ok   " + label)
	else:
		failed = true
		push_error("FAIL: " + label)

func _ready() -> void:
	var s = GameSim.new()
	s.add_player(1, "Engineer", 2)
	s.start_match()
	s.nodes.clear()
	s.enemies.clear()
	s.world.rebuild([], s.towers, [])
	s.phase = "night"
	var p = s.players[1]
	p.pos = GameSim.DOOR_POS[0] + GameSim.DOOR_DIR[0] * GameSim.T
	p.ent = true
	for i in range(21):
		s.tick_players(0.1)
	p.ent = false
	check(p.inside and p.pos.is_equal_approx(GameSim.DOOR_POS[0] - GameSim.DOOR_DIR[0] * 1.2 * GameSim.T) and p.note == "Inside the base", "intact door channel teleports Engineer inside and reports entry")
	p.pos = GameSim.DOOR_POS[0] - GameSim.DOOR_DIR[0] * 0.01
	s.tick_players(0.1)
	check(p.inside, "inside flag remains set just inside the base footprint")
	s.doors[0] = 0.0
	var target: Vector2 = GameSim.DOOR_POS[0] + GameSim.DOOR_DIR[0] * 3.0 * GameSim.T
	for i in range(50):
		s.input(1, target, 0.0, false, false, false, p.tp)
		s.tick_players(0.1)
		if p.pos.distance_to(target) < 1.0:
			break
	check(not SimWorld.inside_base(p.pos), "Engineer walks outside through broken door")
	var grunt = s.spawn(GameSim.GRUNT, 0, 0.0)
	grunt.pos = p.pos + Vector2.RIGHT * GameSim.T
	var hp: float = grunt.hp
	s.input(1, p.pos, 0.0, true, false, false, p.tp)
	s.tick_players(0.1)
	check(grunt.hp < hp, "Engineer can attack a grunt after walking out through broken door")
	check(not p.inside, "outside Engineer no longer has inside flag")
	s.doors[0] = GameSim.DOOR_HP
	SimPhases.tick_breach_end(s, 0.1)
	check(s.breach_end_t < 0, "outside Engineer does not trigger breach-end evacuation")
	p.pos = Vector2.ZERO
	SimPhases.tick_breach_end(s, 5.1)
	check(not SimWorld.inside_base(p.pos), "Engineer without inside flag is evacuated when breach ends")
	p.pos = Vector2.ZERO
	p.inside = true
	SimPhases.night(s)
	check(not p.inside and not SimWorld.inside_base(p.pos), "night transition clears inside flag and pushes player out")
	print(("ENGINEER ENTRY FAILED" if failed else "ENGINEER ENTRY ALL OK") + ": %d checks" % checks)
	get_tree().quit(1 if failed else 0)
