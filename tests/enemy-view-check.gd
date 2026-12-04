extends SceneTree

# Enemy and swing view bookkeeping: a corpse falls where the enemy actually was, each enemy's fall
# record is built once and updated in place, and swing records leave with their units.

var checks: int = 0
var failed: bool = false

func check(ok: bool, label: String) -> void:
	checks += 1
	if not ok:
		failed = true
		push_error("FAIL (exception): " + label)
	else:
		print("ok   " + label)

# The fall record of an enemy id, whichever way the view stores it.
func fallen_of(ev: EnemyView, id: int) -> Variant:
	var entry = ev.en_seen.get(id)
	if entry != null:
		return entry
	entry = ev.en_seen.get("e%d" % id)
	return entry[1] if entry != null else null

func _initialize() -> void:
	# No character sheets are loaded, so drawing stops after its bookkeeping and runs no canvas calls.
	var game := Main.new()
	game.cinfo = JSON.parse_string(FileAccess.get_file_as_string(Main.CHARS + "chars.json"))
	game.snap = {"ph": "day"}
	game.my_id = 1
	game.local_pos = Vector2.ZERO
	var ev: EnemyView = game.enemy_view
	var grunt: Array = [7, GameSim.GRUNT, Vector2(100, 100), 50.0, 50.0, 16.0, -1, "", 0.0, false, false, false]
	game.clock = 1.0
	ev.draw_enemy(grunt, Vector2(100, 100))
	var first = fallen_of(ev, 7)
	check(first != null, "a drawn enemy holds a fall record")
	ev.draw_enemy(grunt, Vector2(120, 140))
	var second = fallen_of(ev, 7)
	check(first == second, "the fall record is built once per enemy and updated in place")
	check(second.foot == Vector2(120, 140), "the fall record tracks where the enemy was drawn")

	# The enemy moved on where it was not drawn; the smoothed position cache still knows where it is.
	game.shown_e = {7: Vector2(400, 300)}
	game.clock = 2.0
	ev.note_fallen({})
	check(ev.corpses.size() == 1, "an enemy gone from the snapshot falls over")
	check(ev.corpses[0].foot == Vector2(400, 300), "a corpse lies at the enemy's last known position, not the last drawn one")
	var depth: Array = []
	ev.corpse_items(depth)
	check(depth.size() == 1, "the corpse enters the depth list while it shows")
	ev.draw_corpse(0)

	ev.corpses.clear()
	var far: Array = [8, GameSim.GRUNT, Vector2(60, 60), 50.0, 50.0, 16.0, -1, "", 0.0, false, false, false]
	ev.draw_enemy(far, Vector2(60, 60))
	game.shown_e = {}
	game.clock = 3.0
	ev.note_fallen({})
	check(ev.corpses.size() == 1 and ev.corpses[0].foot == Vector2(60, 60), "without a tracked position the corpse falls where it was last drawn")

	var attacker: Array = [9, GameSim.GRUNT, Vector2(10, 10), 50.0, 50.0, 16.0, -1, "", 0.0, true, false, false]
	ev.draw_enemy(attacker, Vector2(10, 10))
	check(game.anim.swings.has("e9"), "an attacking enemy holds a swing record")
	game.shown_e = {9: Vector2(12, 14)}
	game.clock = 3.5
	ev.note_fallen({})
	check(not game.anim.swings.has("e9"), "the swing record is erased when its enemy falls")
	check(ev.corpses[1].foot == Vector2(12, 14), "the second corpse also lies at its tracked position")
	ev.corpses.clear()

	# Hidden enemies hold no fall record while cloaked or burrowed, so leaving must drop the swing by presence.
	var ghost: Array = [10, GameSim.GRUNT, Vector2(1000, 1000), 50.0, 50.0, 16.0, -1, "", 0.0, false, false, false]
	ev.draw_enemy(ghost, Vector2(1000, 1000))
	ghost[7] = "cloak"
	ev.draw_enemy(ghost, Vector2(1000, 1000))
	ev.note_fallen({10: true})
	check(game.anim.swings.has("e10") and ev.corpses.is_empty(), "an enemy hidden but still present keeps its swing record and adds no corpse")
	ev.note_fallen({})
	check(not game.anim.swings.has("e10"), "the swing record leaves with an enemy that vanished while cloaked")
	var diver: Array = [11, GameSim.GRUNT, Vector2(200, 200), 50.0, 50.0, 16.0, -1, "", 0.0, false, false, false]
	ev.draw_enemy(diver, Vector2(200, 200))
	diver[7] = "burrow"
	ev.draw_enemy(diver, Vector2(200, 200))
	ev.note_fallen({})
	check(not game.anim.swings.has("e11"), "the swing record leaves with an enemy that vanished while burrowed")
	check(ev.corpses.is_empty(), "an enemy that vanished hidden leaves no corpse")

	# Players keep their swing record while on the roster and lose it when they leave it.
	game.snap = {"ph": "day", "ps": {1: [], 2: []}}
	game.anim.swing_start(Cs.s(2), true)
	game.clock = 4.0
	ev.note_fallen({})
	check(game.anim.swings.has("2"), "a player on the roster keeps their swing record")
	game.snap = {"ph": "day", "ps": {1: []}}
	ev.note_fallen({})
	check(not game.anim.swings.has("2"), "the swing record leaves with a player removed from the roster")

	game.anim.swing_start("probe", true)
	var swing_a = game.anim.swings.get("probe")
	game.clock = 4.1
	game.anim.swing_start("probe", true)
	var swing_b = game.anim.swings.get("probe")
	check(swing_a != null and swing_a == swing_b and game.anim.swings.size() == 1, "one swing record per unit is reused while it is present")

	game.anim.swing_start(Cs.s(1), true)
	check(game.anim.swings.has("1"), "a swinging player holds a swing record")
	ev.forget_fallen()
	check(game.anim.swings.is_empty(), "out of a match no swing record carries over")
	check(game.anim.swing_start("e9", false) == -1.0, "a later enemy with a reused id starts with no stale swing")
	check(ev.en_seen.is_empty() and ev.corpses.is_empty() and ev.winding.is_empty() and ev.strike_at.is_empty(), "out of a match no enemy record carries over")
	for orphan in [game.hud, game.cam, game.tint, game.my_light, game.beacon, game.menu_panel, game.role_opt, game.status, game.lobby_panel, game.banner, game.front]:
		if orphan:
			orphan.free()
	game.free()
	print(("ENEMY VIEW FAILED" if failed else "ENEMY VIEW ALL OK") + ": %d checks" % checks)
	quit(1 if failed else 0)
