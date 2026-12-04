extends Node

const TEMP_PATH := "user://keybinds_check_tmp.cfg"

var checks: int = 0
var failed: bool = false
var changes: int = 0

func check(ok: bool, label: String) -> void:
	if not ok:
		failed = true
		push_error("FAIL: " + label)
	else:
		checks += 1
		print("ok   " + label)

func fresh() -> KeyBindings:
	var kb := KeyBindings.new()
	kb.config_path = TEMP_PATH
	kb.changed.connect(func(): changes += 1)
	return kb

func remove_temp() -> void:
	if FileAccess.file_exists(TEMP_PATH):
		DirAccess.remove_absolute(ProjectSettings.globalize_path(TEMP_PATH))

func write_file(entries: Dictionary) -> void:
	var cfg := ConfigFile.new()
	for id in entries:
		cfg.set_value("keys", id, entries[id])
	cfg.save(TEMP_PATH)

## Loads a hand-written file into a new instance and reports whether every action kept its default.
func loads_as_defaults(entries: Dictionary) -> bool:
	write_file(entries)
	var kb := fresh()
	kb.load_preferences()
	for row in KeyBindings.ACTIONS:
		if kb.key_of(row[0]) != row[3]:
			return false
	return true

func _ready() -> void:
	remove_temp()
	var kb := fresh()
	var actions: Array = KeyBindings.ACTIONS

	# Defaults
	var seen := {}
	var distinct := true
	var unreserved := true
	var defaults_match := true
	for row in actions:
		distinct = distinct and not seen.has(kb.key_of(row[0]))
		seen[kb.key_of(row[0])] = true
		unreserved = unreserved and not (kb.key_of(row[0]) in KeyBindings.RESERVED)
		defaults_match = defaults_match and kb.key_of(row[0]) == row[3]
	check(actions.size() == 16, "there are 16 rebindable actions")
	check(distinct, "no two default actions share a key")
	check(unreserved, "no default key is reserved")
	check(defaults_match, "key_of returns each default key")
	check(kb.action_of(KEY_KP_ENTER) == &"chat" and kb.action_of(KEY_ENTER) == &"chat", "keypad Enter and Enter both belong to chat by default")
	check(kb.action_of(KEY_F) == &"enter_door" and kb.action_of(KEY_P) == &"", "action_of names the owner and returns an empty name for a free key")

	# Labels
	var labels_ok := true
	for row in actions:
		labels_ok = labels_ok and not kb.label(row[0]).is_empty()
	check(labels_ok, "label is non-empty for all 16 actions")
	check(KeyBindings.key_label(KEY_ESCAPE) == "Esc", "Escape is shortened to Esc")
	var physical := ""
	if DisplayServer.get_name() != "headless":
		physical = OS.get_keycode_string(DisplayServer.keyboard_get_label_from_physical(KEY_E))
	print("info physical label for KEY_E under %s: '%s'" % [DisplayServer.get_name(), physical])
	check(KeyBindings.key_label(KEY_E) == (physical if not physical.is_empty() else "E"), "key_label uses the layout label, else the key name")

	# Rebind
	changes = 0
	check(kb.rebind(&"pickup", KEY_R) == "", "rebind pickup to R succeeds")
	check(kb.action_of(KEY_R) == &"pickup" and kb.action_of(KEY_G) == &"" and kb.key_of(&"pickup") == KEY_R, "R now owns pickup and G is free")
	check(changes == 1, "changed fires once for a successful rebind")
	check(FileAccess.file_exists(TEMP_PATH), "a successful rebind is saved at once")
	var msg := kb.rebind(&"pickup", KEY_E)
	check(msg.contains("Interact / gather / revive") and msg.contains("E"), "a key owned by another action is refused naming the owner")
	check(kb.key_of(&"pickup") == KEY_R and kb.key_of(&"interact") == KEY_E and changes == 1, "a refused rebind changes nothing and emits nothing")
	check(not kb.rebind(&"pickup", KEY_ESCAPE).is_empty() and kb.key_of(&"pickup") == KEY_R, "Esc is refused")
	check(kb.rebind(&"pickup", KEY_ESCAPE).contains("Esc is a fixed key"), "the reserved-key message says the key is fixed")
	check(not kb.rebind(&"pickup", KEY_1).is_empty() and kb.key_of(&"pickup") == KEY_R, "a number key is refused")
	check(not kb.rebind(&"pickup", KEY_F3).is_empty() and not kb.rebind(&"pickup", KEY_CTRL).is_empty(), "debug keys and Ctrl are refused")
	check(not kb.rebind(&"no_such_action", KEY_P).is_empty() and kb.action_of(KEY_P) == &"", "an unknown action is refused")
	check(kb.rebind(&"pickup", KEY_R) == "" and changes == 1, "rebinding to the current key succeeds and does nothing")
	check(kb.rebind(&"pickup", KEY_KP_ENTER).contains("Team chat"), "keypad Enter is refused while chat owns Enter")

	# Save and load
	var second := KeyBindings.new()
	second.config_path = TEMP_PATH
	second.load_preferences()
	var same := true
	for row in actions:
		same = same and second.key_of(row[0]) == kb.key_of(row[0])
	check(same and second.key_of(&"pickup") == KEY_R, "a second instance loads the saved keys")
	var loaded_signal := [0]
	second.changed.connect(func(): loaded_signal[0] += 1)
	second.load_preferences()
	check(loaded_signal[0] == 1, "changed fires after a load")

	# Rejected files
	var defaults := KeyBindings._defaults()
	var dup := defaults.duplicate()
	dup["pickup"] = KEY_E
	check(loads_as_defaults(dup), "a file with two actions on one key loads as all defaults")
	var reserved := defaults.duplicate()
	reserved["pickup"] = KEY_ESCAPE
	check(loads_as_defaults(reserved), "a file with a reserved key loads as all defaults")
	var text := defaults.duplicate()
	text["pickup"] = "R"
	check(loads_as_defaults(text), "a file with a string value loads as all defaults")
	var clash := {"pickup": KEY_E}
	check(loads_as_defaults(clash), "a saved key that collides with a default of a missing entry loads as all defaults")
	write_file({"pickup": KEY_R, "not_an_action": KEY_P})
	var partial := fresh()
	partial.load_preferences()
	check(partial.key_of(&"pickup") == KEY_R and partial.key_of(&"interact") == KEY_E and partial.action_of(KEY_P) == &"", "missing entries keep defaults and unknown ids are ignored")
	remove_temp()
	var missing := fresh()
	missing.load_preferences()
	check(missing.key_of(&"pickup") == KEY_G, "a missing file keeps every default")

	# Reset
	changes = 0
	kb.reset_defaults()
	var restored := true
	for row in actions:
		restored = restored and kb.key_of(row[0]) == row[3]
	check(restored and changes == 1, "reset_defaults restores every default and emits changed once")
	var after_reset := KeyBindings.new()
	after_reset.config_path = TEMP_PATH
	after_reset.load_preferences()
	check(after_reset.key_of(&"pickup") == KEY_G, "reset_defaults rewrites the file")

	# fill
	check(kb.fill("{interact} / Kit") == "E / Kit", "fill replaces a token with the current key")
	check(kb.fill("{unknown} and {pickup}") == "{unknown} and G", "fill keeps an unknown token as written")
	kb.rebind(&"interact", KEY_X)
	check(kb.fill("{interact}") == "X", "fill follows a rebind")

	# Never touches the real file
	check(kb.config_path == TEMP_PATH, "the test works on its temporary path only")
	remove_temp()
	check(not FileAccess.file_exists(TEMP_PATH), "the temporary file is removed")
	print("KEYBINDS FAILED" if failed else "KEYBINDS ALL OK: %d checks" % checks)
	get_tree().quit(1 if failed else 0)
