class_name KeyBindings
extends RefCounted
## Every rebindable keyboard action: its default physical key, current key, label, conflict rules and saved file (client only).

## Emitted after a rebind, a reset or a load.
signal changed

## [id, label, group, default physical key]
const ACTIONS := [
	["move_up", "Move up", "Movement", KEY_W], ["move_left", "Move left", "Movement", KEY_A],
	["move_down", "Move down", "Movement", KEY_S], ["move_right", "Move right", "Movement", KEY_D],
	["interact", "Interact / gather / revive", "Actions", KEY_E], ["enter_door", "Enter or leave door", "Actions", KEY_F],
	["pickup", "Pick up", "Actions", KEY_G], ["bandage", "Bandage", "Actions", KEY_Q],
	["vote", "Vote to skip day", "Actions", KEY_V], ["build", "Place tower", "Actions", KEY_T],
	["bag", "Bag / storage", "Panels", KEY_TAB], ["craft", "Craft / radio", "Panels", KEY_C],
	["map", "Island map", "Panels", KEY_M], ["help", "Controls help", "Panels", KEY_H],
	["chat", "Team chat", "Chat", KEY_ENTER], ["quick_chat", "Quick chat", "Chat", KEY_Z],
]
## Read-only rows for the panel and the help diagram: [label, control text]
const FIXED := [
	["Attack", "Left mouse"], ["Use item / switch arrows / flask", "Right mouse"],
	["Hotbar slot", "1-0 or wheel"], ["Craft recipe / tower choice / quick chat line", "Number keys"],
	["Zoom", "Ctrl + wheel"], ["Close panel / pause", "Esc"], ["Send chat", "Enter"],
]
## Keys that no action may take.
const RESERVED := [
	KEY_ESCAPE, KEY_CTRL, KEY_META, KEY_F3, KEY_F9,
	KEY_0, KEY_1, KEY_2, KEY_3, KEY_4, KEY_5, KEY_6, KEY_7, KEY_8, KEY_9,
]
const SECTION := "keys"

static var _current: KeyBindings = null

var config_path := "user://keybinds.cfg"
## action id -> physical key code
var _keys := {}

func _init() -> void:
	_keys = _defaults()

## The shared bindings, loaded once. Headless runs stay on defaults so a developer's own keys cannot change tests.
static func get_current() -> KeyBindings:
	if _current == null:
		_current = KeyBindings.new()
		if DisplayServer.get_name() != "headless":
			_current.load_preferences()
	return _current

func key_of(action: StringName) -> Key:
	return _keys.get(String(action), KEY_NONE) as Key

## The action that owns this key, or &"" when none does. Keypad Enter counts as Enter.
func action_of(code: int) -> StringName:
	code = _normal(code)
	for id in _keys:
		if _keys[id] == code:
			return StringName(id)
	return &""

## Whether the key bound to this action is down right now.
func held(action: StringName) -> bool:
	var code: int = key_of(action)
	if code == KEY_NONE:
		return false
	return Input.is_physical_key_pressed(code as Key) or (code == KEY_ENTER and Input.is_physical_key_pressed(KEY_KP_ENTER))

## Key cap text in the player's layout, e.g. "E", "Tab", "Enter".
func label(action: StringName) -> String:
	return key_label(key_of(action))

static func key_label(code: int) -> String:
	var text := ""
	# The headless display server reports an error for this call, so it falls straight to the key name.
	if DisplayServer.get_name() != "headless":
		text = OS.get_keycode_string(DisplayServer.keyboard_get_label_from_physical(code as Key))
	if text.is_empty():
		text = OS.get_keycode_string(code as Key)
	return "Esc" if text == "Escape" else text

## Replaces "{interact}" style tokens with the current key; unknown tokens stay as written.
func fill(text: String) -> String:
	for row in ACTIONS:
		text = text.replace("{%s}" % row[0], label(row[0]))
	return text

## "" on success, else the message for the player. A refused change leaves everything as it was.
func rebind(action: StringName, code: int) -> String:
	var id := String(action)
	if not _keys.has(id):
		return "Unknown action"
	code = _normal(code)
	if _keys[id] == code:
		return ""
	if code in RESERVED:
		return "%s is a fixed key" % key_label(code)
	var owner := action_of(code)
	if owner != &"":
		return "%s is already used by %s" % [key_label(code), _name_of(owner)]
	_keys[id] = code
	save()
	changed.emit()
	return ""

func reset_defaults() -> void:
	_keys = _defaults()
	save()
	changed.emit()

## Reads the file as a whole: any bad entry means the file is ignored and every default stays.
func load_preferences() -> void:
	_keys = _read_file()
	changed.emit()

func save() -> void:
	var cfg := ConfigFile.new()
	for id in _keys:
		cfg.set_value(SECTION, id, _keys[id])
	cfg.save(config_path)

func _read_file() -> Dictionary:
	var defaults := _defaults()
	var cfg := ConfigFile.new()
	if cfg.load(config_path) != OK or not cfg.has_section(SECTION):
		return defaults
	var loaded := _defaults()
	var seen := {}
	for id in defaults:
		if cfg.has_section_key(SECTION, id):
			var value: Variant = cfg.get_value(SECTION, id)
			if typeof(value) != TYPE_INT:
				return defaults
			loaded[id] = _normal(value)
		if loaded[id] in RESERVED or seen.has(loaded[id]):
			return defaults
		seen[loaded[id]] = true
	return loaded

static func _defaults() -> Dictionary:
	var keys := {}
	for row in ACTIONS:
		keys[row[0]] = row[3]
	return keys

static func _normal(code: int) -> int:
	return KEY_ENTER if code == KEY_KP_ENTER else code

static func _name_of(action: StringName) -> String:
	for row in ACTIONS:
		if row[0] == String(action):
			return row[1]
	return String(action)
