class_name KeyboardHelpUi
extends RefCounted

# A code-drawn keyboard keeps keycaps, arrow labels and hover targets aligned at every HUD size.
const SIZE = Vector2(900, 480)
const UNIT = 39.0
const MUTED = Color("89939E")
const PAPER = Color("E7EDF2")
const MOVE = Color("59C9BD")
const ACTION = Color("D9B36B")
const SUPPORT = Color("91C985")
const ENGINEER = Color("E9A373")
const MENU = Color("9DAFE4")

# Rebindable actions by action id: [name, colour, title, detail]. "{action_id}" takes the current key and
# "{move}" the four move keys; fill() is applied when a key is looked up. Keys that cannot be rebound stay in FIXED.
const ACTIONS = {
	&"chat": ["Chat", MENU, "TEAM CHAT", "{chat}: open | Enter: send & close\n{move}: move | Esc: cancel"],
	&"quick_chat": ["Quick chat", MENU, "QUICK CHAT", "{quick_chat}: open / close\n1-8 / click: send"],
	&"bag": ["Bag", MENU, "BAG / STORAGE", "Bag / nearby chest.\nDrag outside: drop item."],
	&"bandage": ["Bandage", SUPPORT, "BANDAGE", "+30 HP"],
	&"move_up": ["Move", MOVE, "MOVE FORWARD", "{move}: move\nMouse: aim"],
	&"move_left": ["Move", MOVE, "MOVE LEFT", "{move}: move\nMouse: aim"],
	&"move_down": ["Move", MOVE, "MOVE BACK", "{move}: move\nMouse: aim"],
	&"move_right": ["Move", MOVE, "MOVE RIGHT", "{move}: move\nMouse: aim"],
	&"interact": ["Interact", ACTION, "INTERACT", "Tap: gather / repair\nChest: reusable key + hold 2s\nHealer carrying flasks: aim\nHold: revive ally"],
	&"build": ["Tower", ENGINEER, "PLACE TOWER", "Engineer | Build: 6s\nLMB: place; stay still\nRMB / Esc: cancel"],
	&"enter_door": ["Enter", ENGINEER, "ENTER / LEAVE", "Engineer | Night only\nHold {enter_door} at intact door"],
	&"pickup": ["Pick up", ACTION, "PICK UP", "Pick up nearby dropped\nitems (enemy or player)."],
	&"help": ["Help", MENU, "CONTROLS", "{help} / Esc: close"],
	&"craft": ["Craft", SUPPORT, "CRAFT / RADIO", "Workbench / radio nearby\nRevival kit: anywhere"],
	&"vote": ["Vote", ACTION, "SKIP DAY", "Vote when available"],
	&"map": ["Map", MENU, "ISLAND MAP", "{map}: open / close"]
}
const FIXED := {
	"Esc": ["Pause", MENU, "PAUSE / CLOSE", "Close panel / pause."],
	"Ctrl": ["Zoom", MENU, "ZOOM", "Ctrl + wheel"]
}
const MOVE_ACTIONS := ["move_up", "move_left", "move_down", "move_right"]
const UNDRAWN_LINES := 2

var main: Main
var keys: Array = []
var codes := {}  # cap name -> physical key

func _init(host: Main) -> void:
	main = host
	# [cap, width in units, physical key]
	var functions: Array = [["Esc", 1, KEY_ESCAPE], ["", 0.5]]
	for i in range(1, 13):
		functions.append(["F%d" % i, 1, KEY_F1 + i - 1])
	add_row(functions, 100)
	add_row([["`", 1, KEY_QUOTELEFT], ["1", 1, KEY_1], ["2", 1, KEY_2], ["3", 1, KEY_3], ["4", 1, KEY_4], ["5", 1, KEY_5], ["6", 1, KEY_6], ["7", 1, KEY_7], ["8", 1, KEY_8], ["9", 1, KEY_9], ["0", 1, KEY_0], ["-", 1, KEY_MINUS], ["=", 1, KEY_EQUAL], ["Back", 2, KEY_BACKSPACE]], 155)
	add_row([["Tab", 1.5, KEY_TAB], ["Q", 1, KEY_Q], ["W", 1, KEY_W], ["E", 1, KEY_E], ["R", 1, KEY_R], ["T", 1, KEY_T], ["Y", 1, KEY_Y], ["U", 1, KEY_U], ["I", 1, KEY_I], ["O", 1, KEY_O], ["P", 1, KEY_P], ["[", 1, KEY_BRACKETLEFT], ["]", 1, KEY_BRACKETRIGHT], ["\\", 1.5, KEY_BACKSLASH]], 210)
	add_row([["Caps", 1.75, KEY_CAPSLOCK], ["A", 1, KEY_A], ["S", 1, KEY_S], ["D", 1, KEY_D], ["F", 1, KEY_F], ["G", 1, KEY_G], ["H", 1, KEY_H], ["J", 1, KEY_J], ["K", 1, KEY_K], ["L", 1, KEY_L], [";", 1, KEY_SEMICOLON], ["'", 1, KEY_APOSTROPHE], ["Enter", 2.25, KEY_ENTER]], 265)
	add_row([["Shift", 2.25, KEY_SHIFT], ["Z", 1, KEY_Z], ["X", 1, KEY_X], ["C", 1, KEY_C], ["V", 1, KEY_V], ["B", 1, KEY_B], ["N", 1, KEY_N], ["M", 1, KEY_M], [",", 1, KEY_COMMA], [".", 1, KEY_PERIOD], ["/", 1, KEY_SLASH], ["Shift", 2.75, KEY_SHIFT]], 320)
	add_row([["Ctrl", 1.25, KEY_CTRL], ["Win", 1.25, KEY_META], ["Alt", 1.25, KEY_ALT], ["Space", 6.25, KEY_SPACE], ["Alt", 1.25, KEY_ALT], ["Fn", 1.25], ["Ctrl", 1.5, KEY_CTRL]], 375)

func add_row(row: Array, y: float) -> void:
	var x := 36.0
	for entry in row:
		if entry[0] != "":
			keys.append({"name": entry[0], "box": Rect2(x, y, float(entry[1]) * UNIT - 4, 29)})
		if entry.size() > 2:
			codes[entry[0]] = entry[2]
		x += float(entry[1]) * UNIT

func action_for(key: String) -> Array:
	if key.is_valid_int() and int(key) >= 1 and int(key) <= 6:
		var n := int(key)
		var detail := "Hotbar: slot %d\nWorkbench: craft %d" % [n, n] if n <= 4 else "Workbench: craft %d" % n
		return [("Slot %d" if n <= 4 else "Craft %d") % n, ACTION, "HOTBAR / CRAFT" if n <= 4 else "CRAFT RECIPE", detail]
	var action: StringName = KeyBindings.get_current().action_of(codes.get(key, KEY_NONE))
	if action == &"":
		return FIXED.get(key, [])
	var entry: Array = ACTIONS[action]
	return [entry[0], entry[1], entry[2], KeyBindings.get_current().fill(entry[3]).replace("{move}", move_keys())]

## The four move keys side by side: "WASD" while every key is one letter.
func move_keys() -> String:
	var labels: Array = MOVE_ACTIONS.map(func(id): return KeyBindings.get_current().label(id))
	return "".join(labels) if labels.all(func(k): return k.length() == 1) else " ".join(labels)

## Actions on keys the diagram does not draw, as "Up = Move up".
func undrawn_actions() -> Array:
	var out := []
	for row in KeyBindings.ACTIONS:
		if not KeyBindings.get_current().key_of(row[0]) in codes.values():
			out.append("%s = %s" % [KeyBindings.get_current().label(row[0]), row[1]])
	return out

func help_close_button_local() -> Rect2:
	return Rect2(SIZE.x - 44.0, 14.0, 26.0, 26.0)

func help_mouse(ev) -> bool:
	if not main.gameplay_hud.help_open or ev.button_index != MOUSE_BUTTON_LEFT:
		return false
	if ev.pressed:
		var viewport: Vector2 = Vector2(main.hud.size)
		var scale_: float = minf((viewport.x - 24) / SIZE.x, (viewport.y - 24) / SIZE.y)
		var origin: Vector2 = (viewport - SIZE * scale_) * 0.5
		var mouse: Vector2 = (Vector2(main.hud.get_local_mouse_position()) - origin) / scale_
		if help_close_button_local().has_point(mouse):
			main.gameplay_hud.help_open = false
			return true
	return true

func draw_guide(c: Control, viewport: Vector2) -> void:
	var scale_: float = minf((viewport.x - 24) / SIZE.x, (viewport.y - 24) / SIZE.y)
	var origin: Vector2 = (viewport - SIZE * scale_) * 0.5
	var mouse: Vector2 = (c.get_local_mouse_position() - origin) / scale_
	c.draw_rect(Rect2(Vector2.ZERO, viewport), Color(0, 0, 0, 0.66))
	c.draw_set_transform(origin, 0, Vector2.ONE * scale_)
	c.draw_rect(Rect2(Vector2.ZERO, SIZE), Color("10171F"))
	c.draw_rect(Rect2(Vector2.ZERO, SIZE), Main.GOLD, false, 2)
	main.text(c, Vector2(24, 33), "KEYBOARD & MOUSE", 23, PAPER, 0, -1, true)
	main.text(c, Vector2(24, 58), "Hover a key for details", 11, MUTED)
	main.text(c, Vector2(652, 33), "%s / ESC  CLOSE" % KeyBindings.get_current().label(&"help").to_upper(), 12, Main.GOLD, 2, 184)
	main.text(c, Vector2(652, 58), "Change keys: Esc > Controls", 11, MUTED, 2, 184)
	var close_r: Rect2 = help_close_button_local()
	InventoryUi.draw_close_button(c, close_r, close_r.has_point(mouse))
	c.draw_line(Vector2(24, 73), Vector2(876, 73), Color("34404D"), 1)
	# The full keyboard silhouette, including unused keys, makes physical positions easy to recognize.
	c.draw_rect(Rect2(24, 88, 610, 350), Color("090E14"))
	c.draw_rect(Rect2(24, 88, 610, 350), Color("34404D"), false, 1)
	var hovered: Array = []
	for key in keys:
		var action := action_for(key.name)
		var hit: bool = not action.is_empty() and key.box.grow(3).has_point(mouse)
		if hit:
			hovered = action
		draw_key(c, key, action, hit)
	draw_mouse(c)
	draw_details(c, hovered)
	var undrawn: Array = undrawn_actions()
	for i in mini(undrawn.size(), UNDRAWN_LINES):
		var extra: int = undrawn.size() - UNDRAWN_LINES if i == UNDRAWN_LINES - 1 else 0
		main.text(c, Vector2(650, 424 + i * 15), ("Not on diagram: " if i == 0 else "") + undrawn[i] + ("  +%d more" % extra if extra > 0 else ""), 10, MUTED, 0, 226)
	main.text(c, Vector2(24, 461), "%s  MOVE" % move_keys(), 10, MOVE)
	main.text(c, Vector2(185, 461), "GOLD  ACTIONS", 10, ACTION)
	main.text(c, Vector2(371, 461), "GREEN  SUPPORT", 10, SUPPORT)
	main.text(c, Vector2(578, 461), "ORANGE  ENGINEER", 10, ENGINEER)
	main.text(c, Vector2(766, 461), "BLUE  PANELS", 10, MENU)
	c.draw_set_transform(Vector2.ZERO)

func draw_key(c: Control, key: Dictionary, action: Array, hovered: bool) -> void:
	var box_: Rect2 = key.box
	var active := not action.is_empty()
	var col: Color = action[1] if active else Color("434C58")
	c.draw_rect(Rect2(box_.position + Vector2(0, 3), box_.size), Color("04080D"))
	c.draw_rect(box_, col.darkened(0.48 if hovered else 0.73) if active else Color("171F29"))
	c.draw_rect(box_, col if active else Color("2B3541"), false, 2 if hovered else 1)
	c.draw_line(box_.position + Vector2(4, 3), box_.position + Vector2(box_.size.x - 4, 3), Color(col, 0.5), 1)
	main.text(c, box_.position + Vector2(0, 19), key.name, 11, PAPER if active else Color("636E7C"), 1, box_.size.x)
	if active:
		var mid: Vector2 = box_.get_center()
		# Every used key has its own arrow, rather than a shared line crossing other keycaps.
		arrow(c, Vector2(mid.x, box_.end.y + 13), Vector2(mid.x, box_.end.y + 3), col)
		main.text(c, Vector2(box_.position.x - 4, box_.end.y + 23), action[0], 8, col, 1, box_.size.x + 8)

func arrow(c: Control, from: Vector2, to: Vector2, colour: Color) -> void:
	c.draw_line(from, to, colour, 1.4)
	var dir: Vector2 = (to - from).normalized()
	c.draw_colored_polygon(PackedVector2Array([to, to - dir * 5 + dir.orthogonal() * 3, to - dir * 5 - dir.orthogonal() * 3]), colour)

func draw_mouse(c: Control) -> void:
	main.text(c, Vector2(658, 102), "MOUSE", 12, PAPER, 1, 218, true)
	var body := PackedVector2Array([Vector2(735, 126), Vector2(747, 114), Vector2(787, 114), Vector2(799, 126), Vector2(799, 195), Vector2(787, 209), Vector2(747, 209), Vector2(735, 195)])
	c.draw_colored_polygon(body, Color("222D39"))
	c.draw_polyline(body + PackedVector2Array([body[0]]), Color("667688"), 2)
	c.draw_rect(Rect2(740, 122, 24, 37), Color("785C35"))
	c.draw_rect(Rect2(770, 122, 24, 37), Color("455C86"))
	c.draw_line(Vector2(767, 115), Vector2(767, 164), Color("10171F"), 3)
	c.draw_rect(Rect2(762, 129, 10, 23), PAPER)
	main.text(c, Vector2(656, 139), "LMB", 12, ACTION, 1, 60)
	arrow(c, Vector2(710, 138), Vector2(749, 138), ACTION)
	main.text(c, Vector2(814, 139), "RMB", 12, MENU, 1, 65)
	arrow(c, Vector2(821, 148), Vector2(789, 148), MENU)
	main.text(c, Vector2(649, 178), "Attack /", 10, ACTION, 1, 82)
	main.text(c, Vector2(649, 193), "use item", 10, ACTION, 1, 82)
	main.text(c, Vector2(804, 178), "Switch arrow /", 10, MENU, 1, 84)
	main.text(c, Vector2(804, 193), "flask / item", 10, MENU, 1, 84)
	arrow(c, Vector2(767, 229), Vector2(767, 155), PAPER)
	main.text(c, Vector2(649, 246), "Click slot / wheel: select", 10, PAPER, 1, 235)
	main.text(c, Vector2(649, 263), "Ctrl + wheel: zoom", 10, MUTED, 1, 235)

func draw_details(c: Control, action: Array) -> void:
	var col: Color = action[1] if not action.is_empty() else MENU
	c.draw_rect(Rect2(650, 283, 226, 125), Color("18222D"))
	c.draw_rect(Rect2(650, 283, 3, 125), col)
	main.text(c, Vector2(665, 307), action[2] if not action.is_empty() else "POINT TO A KEY", 12, col, 0, -1, true)
	var detail: String = action[3] if not action.is_empty() else "Hover a highlighted key"
	var lines := detail.split("\n")
	for i in lines.size():
		main.text(c, Vector2(665, 332 + i * 18), lines[i], 10, PAPER)
