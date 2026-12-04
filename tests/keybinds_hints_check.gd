extends Node

const TEMP_PATH := "user://keybinds_hints_check_tmp.cfg"

var checks: int = 0
var failed: bool = false
var game: Main

func check(ok: bool, label: String) -> void:
	if not ok:
		failed = true
		push_error("FAIL: " + label)
	else:
		checks += 1
		print("ok   " + label)

func hint(me, ph) -> String:
	return game.gameplay_hud.interaction_hint(me, ph).text

## The local player's snapshot row, with the first match fields replaced.
func player_row(overrides: Dictionary) -> Array:
	var me: Array = game.snap.ps[game.my_id].duplicate(true)
	for i in overrides:
		me[i] = overrides[i]
	return me

func _ready() -> void:
	game = Main.new()
	add_child(game)
	game.set_process(false)
	game.set_physics_process(false)
	game.start_local()
	game.sim.start_match()
	game.on_snap(game.sim.snapshot())
	var keys := KeyBindings.get_current()
	var help: KeyboardHelpUi = game.gameplay_hud.keyboard_help
	var saved_path: String = keys.config_path
	keys.config_path = TEMP_PATH

	# Defaults
	check(help.action_for("E")[0] == "Interact" and help.action_for("H")[3] == "H / Esc: close", "the diagram shows the default Interact key and the default help text")
	check(help.move_keys() == "WASD" and help.action_for("W")[3] == "WASD: move\nMouse: aim", "the move keys read WASD by default")
	check(help.undrawn_actions().is_empty(), "every default key is on the diagram")
	check(hint(player_row({16: "{build}: tower"}), "day") == "T: tower", "a server note shows the default build key")

	# Rebind
	keys.rebind(&"interact", KEY_R)
	check(help.action_for("R")[0] == "Interact" and help.action_for("R")[3].contains("Hold: revive ally"), "rebinding Interact to R moves its entry to the R cap")
	check(help.action_for("E").is_empty(), "the old key has no entry")
	keys.rebind(&"move_up", KEY_INSERT)
	keys.rebind(&"bag", KEY_UP)
	check(help.action_for("Tab").is_empty() and help.undrawn_actions() == ["Insert = Move up", "Up = Bag / storage"], "actions on keys the diagram does not draw are listed in action order")
	check(help.move_keys() == "Insert A S D" and help.action_for("S")[3] == "Insert A S D: move\nMouse: aim", "the move text is built from the four move keys")
	keys.rebind(&"enter_door", KEY_L)
	check(help.action_for("L")[3] == "Engineer | Night only\nHold L at intact door", "detail text follows the bound key")
	check(help.action_for("Enter")[0] == "Chat" and keys.label(&"enter_door") == "L", "the vacated Enter cap still belongs to chat")
	game.local_pos = GameSim.HALF * 2.0
	check(hint(player_row({19: 1}), "night") == "L: leave at door", "the enter-door hint shows the rebound key")
	keys.rebind(&"build", KEY_B)
	check(hint(player_row({16: "{build}: tower"}), "day") == "B: tower", "a server note shows the rebound key")
	keys.rebind(&"pickup", KEY_P)
	game.snap["drops"] = [[game.local_pos, "wood", 2, -1.0]]
	check(hint(player_row({}), "day") == "P: pick up Wood x2", "the pick-up hint shows the rebound key")
	game.snap["drops"] = []
	game.local_pos = SimWorld.STORAGE_POS
	var at_storage: Array = player_row({})
	check(game.inventory.at_storage_local(at_storage) and hint(at_storage, "day") == "Up: storage", "the storage hint shows the rebound key")

	keys.rebind(&"help", KEY_F5)
	check(help.action_for("F5")[0] == "Help" and help.action_for("F5")[3] == "F5 / Esc: close", "rebinding help to F5 moves its entry to the F5 cap")
	check(help.action_for("F4").is_empty() and help.action_for("F6").is_empty() and help.action_for("H").is_empty(), "the neighbouring function keys and the old key stay empty")
	keys.rebind(&"chat", KEY_J)
	check(help.action_for("J")[3] == "J: open | Enter: send & close\nInsert A S D: move | Esc: cancel", "chat detail names the bound key and the fixed Enter key")

	# Reset
	keys.reset_defaults()
	var restored := true
	for row in KeyBindings.ACTIONS:
		restored = restored and keys.key_of(row[0]) == row[3]
	check(restored, "reset_defaults restores every key")
	check(help.action_for("E")[0] == "Interact" and help.action_for("R").is_empty() and help.undrawn_actions().is_empty(), "the diagram returns to the default caps")
	check(help.move_keys() == "WASD" and help.action_for("W")[3] == "WASD: move\nMouse: aim", "the move keys read WASD again")
	check(hint(player_row({16: "{build}: tower"}), "day") == "T: tower", "the server note shows the default build key again")

	# Never touches the real file
	keys.config_path = saved_path
	if FileAccess.file_exists(TEMP_PATH):
		DirAccess.remove_absolute(ProjectSettings.globalize_path(TEMP_PATH))
	check(not FileAccess.file_exists(TEMP_PATH), "the temporary file is removed")
	check(not FileAccess.file_exists("user://keybinds.cfg") or saved_path != "user://keybinds.cfg", "the real bindings file was never written")
	print("KEYBINDS HINTS FAILED" if failed else "KEYBINDS HINTS ALL OK: %d checks" % checks)
	get_tree().quit(1 if failed else 0)
