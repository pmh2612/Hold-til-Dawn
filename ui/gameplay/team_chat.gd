class_name TeamChatUi
extends Control

## Native input handles Unicode/IME. Chat blocks actions, while WASD movement stays available.
const RECENT_SECONDS: float = 12.0
const PAPER := Color("F2F4F7")
const MUTED := Color("B9C1CC")
const GOLD := Color("D9A94A")

var main: Main
var composing: bool = false
var quick_open: bool = false
var release_pending: bool = false
var history: Array = []
var last_id: int = 0
var recent_until: float = 0.0
var local_sent_at: float = -10.0
var panel := PanelContainer.new()
var column := VBoxContainer.new()
var header := Label.new()
var log_view := RichTextLabel.new()
var input_row := HBoxContainer.new()
var entry := LineEdit.new()
var send_button := Button.new()
var quick_panel := PanelContainer.new()
var quick_buttons: Array[Button] = []
var last_expanded: bool = false
var last_recent: bool = false

func _init(host: Main) -> void:
	main = host
	name = "TeamChat"
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	visible = false

func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(panel)
	panel.add_theme_stylebox_override("panel", panel_style())
	panel.add_child(column)
	column.add_theme_constant_override("separation", 2)
	header.text = "TEAM CHAT"
	header.add_theme_color_override("font_color", GOLD)
	header.add_theme_font_size_override("font_size", 10)
	outline_text(header)
	column.add_child(header)
	column.add_child(log_view)
	log_view.size_flags_vertical = Control.SIZE_EXPAND_FILL
	log_view.custom_minimum_size.y = 28
	log_view.bbcode_enabled = false
	log_view.selection_enabled = true
	log_view.scroll_following = true
	log_view.add_theme_font_size_override("normal_font_size", 10)
	log_view.add_theme_stylebox_override("normal", text_only_style())
	log_view.add_theme_stylebox_override("focus", text_only_style())
	outline_text(log_view)
	log_view.add_theme_color_override("default_color", PAPER)
	column.add_child(input_row)
	entry.placeholder_text = "Message..."
	entry.max_length = SimChat.MAX_LENGTH
	entry.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	entry.add_theme_font_size_override("font_size", 10)
	for color_name in ["font_color", "font_selected_color", "font_uneditable_color", "font_placeholder_color", "caret_color"]:
		entry.add_theme_color_override(color_name, PAPER)
	entry.add_theme_color_override("font_placeholder_color", MUTED)
	for state in ["normal", "focus", "read_only"]:
		entry.add_theme_stylebox_override(state, text_only_style(2))
	outline_text(entry)
	input_row.add_child(entry)
	send_button.text = "SEND"
	send_button.focus_mode = Control.FOCUS_NONE
	send_button.add_theme_font_size_override("font_size", 10)
	text_only_button(send_button)
	input_row.add_child(send_button)
	send_button.pressed.connect(submit)
	entry.text_changed.connect(func(_value: String): update_send_button())
	entry.text_submitted.connect(func(_value: String): submit())
	build_quick_panel()
	refresh_log()

static func panel_style() -> StyleBoxFlat:
	var box := StyleBoxFlat.new()
	box.bg_color = Color.BLACK
	box.set_content_margin_all(4)
	return box

static func text_only_style(padding: int = 0) -> StyleBoxEmpty:
	var box := StyleBoxEmpty.new()
	box.set_content_margin_all(padding)
	return box

static func outline_text(control: Control) -> void:
	control.add_theme_color_override("font_outline_color", Color.BLACK)
	control.add_theme_constant_override("outline_size", 0)

static func text_only_button(button: Button) -> void:
	for state in ["normal", "hover", "pressed", "disabled", "focus"]:
		button.add_theme_stylebox_override(state, text_only_style(1))
	for color_name in ["font_color", "font_pressed_color", "font_focus_color", "font_disabled_color"]:
		button.add_theme_color_override(color_name, PAPER)
	button.add_theme_color_override("font_disabled_color", MUTED)
	button.add_theme_color_override("font_hover_color", GOLD)
	outline_text(button)

func build_quick_panel() -> void:
	add_child(quick_panel)
	quick_panel.add_theme_stylebox_override("panel", panel_style())
	var rows := VBoxContainer.new()
	rows.add_theme_constant_override("separation", 2)
	quick_panel.add_child(rows)
	var title := Label.new()
	title.text = "QUICK CHAT"
	title.add_theme_font_size_override("font_size", 10)
	title.add_theme_color_override("font_color", GOLD)
	outline_text(title)
	rows.add_child(title)
	var grid := GridContainer.new()
	grid.columns = 2
	grid.add_theme_constant_override("h_separation", 8)
	grid.add_theme_constant_override("v_separation", 1)
	rows.add_child(grid)
	for i in SimChat.QUICK.size():
		var button := Button.new()
		button.text = "%d  %s" % [i + 1, SimChat.QUICK[i][1]]
		button.alignment = HORIZONTAL_ALIGNMENT_LEFT
		button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		button.custom_minimum_size = Vector2(0, 16)
		button.focus_mode = Control.FOCUS_NONE
		button.add_theme_font_size_override("font_size", 10)
		button.add_theme_color_override("font_color", PAPER)
		text_only_button(button)
		button.pressed.connect(func(): send_quick(i))
		quick_buttons.append(button)
		grid.add_child(button)

func available() -> bool:
	return not main.loading_active() and main.my_id != 0 and main.snap.get("ph", "") in ["day", "dusk", "night"] \
		and main.snap.get("room", {}).get("state", "playing") == "playing" and main.snap.get("ps", {}).has(main.my_id)

func can_open() -> bool:
	return available() and not main.pause_menu.paused and not main.inventory.drop_prompt_open and not main.inventory.bag_open and not main.craft_open and not main.gameplay_hud.help_open and not main.minimap.map_big

func captures_input() -> bool:
	return composing or quick_open

func blocks_gameplay() -> bool:
	if captures_input():
		return true
	if release_pending:
		var held: bool = Input.is_mouse_button_pressed(MOUSE_BUTTON_LEFT) or Input.is_mouse_button_pressed(MOUSE_BUTTON_RIGHT)
		held = held or main.bindings.held(&"interact") or main.bindings.held(&"enter_door")
		release_pending = held
	return release_pending

func open_chat(quick: bool = false) -> void:
	if not can_open():
		return
	composing = not quick
	quick_open = quick
	release_pending = false
	main.build_menu.close_build()
	main.inventory.cancel_hotbar_drag()
	# Stop an attack or held interaction immediately, rather than waiting for the next 20 Hz input.
	if main.sim != null and main.sim.players.has(main.my_id):
		var p: Dictionary = main.sim.players[main.my_id]
		p.atk = false
		p.inter = false
		p.ent = false
	refresh_log()
	update_layout()
	if composing:
		entry.grab_focus()

func close_chat() -> void:
	if captures_input():
		release_pending = true
	composing = false
	quick_open = false
	if entry.is_inside_tree():
		entry.release_focus()
	entry.text = ""
	refresh_log()
	update_layout()

func reset() -> void:
	close_chat()
	history.clear()
	last_id = 0
	recent_until = 0
	local_sent_at = -10
	release_pending = false
	refresh_log()
	visible = false

func replace_history(records: Array) -> void:
	reset()
	ingest(records)

func ingest(records: Array) -> void:
	if records.is_empty() or int(records[-1].id) <= last_id:
		return
	var changed := false
	for record in records:
		if int(record.id) <= last_id:
			continue
		last_id = int(record.id)
		history.append(record)
		if history.size() > SimChat.HISTORY_LIMIT:
			history.pop_front()
		changed = true
	if changed:
		recent_until = now() + RECENT_SECONDS
		refresh_log()

func now() -> float:
	return Time.get_ticks_msec() / 1000.0

func send_ready() -> bool:
	if main.sim != null and main.sim.chat.remaining(main.my_id) > 0.00001:
		return false
	return now() - local_sent_at >= SimChat.SEND_INTERVAL

func submit() -> void:
	if not available():
		return
	var message: String = SimChat.clean_text(entry.text)
	if message.is_empty():
		close_chat()
		return
	if not send_ready():
		return
	main.act("chat", message)
	local_sent_at = now()
	close_chat()

func send_quick(index: int) -> void:
	if not available() or index < 0 or index >= SimChat.QUICK.size() or not send_ready():
		return
	main.act("quick_chat", SimChat.QUICK[index][0])
	local_sent_at = now()
	close_chat()

func _input(event: InputEvent) -> void:
	if handle_input(event):
		get_viewport().set_input_as_handled()

func handle_input(event: InputEvent) -> bool:
	if not available() or main.pause_menu.paused:
		return false
	if event is InputEventKey and event.pressed and not event.echo:
		var code: int = event.physical_keycode if event.physical_keycode != 0 else event.keycode
		var action: StringName = main.bindings.action_of(code)
		if captures_input():
			if code == KEY_ESCAPE or (quick_open and action == &"quick_chat"):
				close_chat()
				return true
			if code in [KEY_ENTER, KEY_KP_ENTER]:
				if composing:
					submit()
					# Enter always toggles the panel off, including during the send cooldown.
					if composing:
						close_chat()
				else:
					open_chat()
				return true
			if quick_open:
				if code >= KEY_1 and code <= KEY_8:
					send_quick(code - KEY_1)
				return true
		elif can_open() and (action == &"chat" or action == &"quick_chat"):
			open_chat(action == &"quick_chat")
			return true
	# LineEdit and the buttons receive GUI events; Main swallows any unhandled events while open.
	return false

func _process(_delta: float) -> void:
	if captures_input() and (not available() or main.pause_menu.paused):
		close_chat()
	update_layout()
	update_send_button()

func update_send_button() -> void:
	send_button.disabled = not send_ready() or SimChat.clean_text(entry.text).is_empty()
	for button in quick_buttons:
		button.disabled = not send_ready()

func update_layout() -> void:
	var obstructed: bool = main.pause_menu.paused or main.craft_open or main.inventory.bag_open or main.gameplay_hud.help_open or main.minimap.map_big
	var recent: bool = not history.is_empty() and now() < recent_until
	visible = available() and not obstructed and (captures_input() or recent)
	mouse_filter = Control.MOUSE_FILTER_STOP if captures_input() else Control.MOUSE_FILTER_IGNORE
	var width_: float = minf(250, size.x - 24)
	# Share the compact team list's bounds so chat also fits when the window is short.
	var roster: Rect2 = HudUi.team_list_rect(main.snap.get("ps", {}).size())
	var roster_bottom: float = roster.end.y
	var free_height: float = size.y - 100 - roster_bottom - 6
	panel.visible = composing or (recent and not quick_open)
	panel.mouse_filter = Control.MOUSE_FILTER_STOP if composing else Control.MOUSE_FILTER_IGNORE
	column.mouse_filter = Control.MOUSE_FILTER_IGNORE
	header.visible = composing
	input_row.visible = composing
	log_view.mouse_filter = Control.MOUSE_FILTER_STOP if composing else Control.MOUSE_FILTER_IGNORE
	log_view.scroll_active = composing
	log_view.selection_enabled = composing
	var height_: float = minf(112, maxf(panel.get_combined_minimum_size().y, free_height)) if composing else 64
	panel.size = Vector2(width_, height_)
	panel.position = Vector2(12 if panel.size.y <= free_height else roster.end.x + 8, size.y - panel.size.y - 100)
	quick_panel.visible = quick_open
	quick_panel.size = Vector2(width_, quick_panel.get_combined_minimum_size().y)
	# On short windows, shift beside the roster rather than cover a teammate's health.
	quick_panel.position = Vector2(12 if quick_panel.size.y <= free_height else roster.end.x + 8, size.y - quick_panel.size.y - 100)
	if composing != last_expanded or recent != last_recent:
		last_expanded = composing
		last_recent = recent
		refresh_log()

func refresh_log() -> void:
	log_view.clear()
	var start: int = 0 if composing else maxi(0, history.size() - 4)
	for i in range(start, history.size()):
		var record: Dictionary = history[i]
		var role: int = clampi(int(record.role), 0, 2)
		log_view.push_color(PAPER if role == 2 else Main.ROLE_COL[role])
		# add_text never interprets player text as markup, even text such as [color=red].
		log_view.add_text(str(record.name) + ": ")
		log_view.pop()
		log_view.push_color(GOLD if record.quick != "" else PAPER)
		log_view.add_text(str(record.text))
		log_view.pop()
		if record.location != "":
			log_view.push_color(MUTED)
			log_view.add_text("  [" + str(record.location) + "]")
			log_view.pop()
		log_view.add_text("\n")
