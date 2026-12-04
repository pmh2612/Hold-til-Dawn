class_name ControlsPanel
extends Control
## Controls panel: rebind, reset and review the keyboard controls. One instance is shared by the title screen and the
## pause screen. The frame is in ui/menu/controls_panel.tscn; the rows are built from KeyBindings.ACTIONS and FIXED.
## Esc closes it through the panel's own key handling, so no other Esc rule has to know about it.

const INFO_COLOR := Color("9CB9B2")
const WARN_COLOR := Color("F2B544")
const LISTENING_TEXT := "Press a key..."
const HINT := "Click a key to change it."

var main: Main
var bindings: KeyBindings
## Pressed-key button of each action, by action id.
var _buttons := {}
var _names := {}
## Action id waiting for its next key press, or &"".
var _listening: StringName = &""


func setup(host: Main) -> void:
	main = host
	bindings = KeyBindings.get_current()
	HudLabels.style_title(%Title, main)
	HudLabels.style_title(%FixedTitle, main)
	HudLabels.style_title(%Reset, main)
	HudLabels.style_title(%Close, main)
	HudLabels.style_text(%Status, main)
	build_actions()
	build_fixed()
	bindings.changed.connect(refresh)
	%Reset.pressed.connect(func():
		bindings.reset_defaults()
		show_status("Defaults restored", INFO_COLOR)
	)
	%Close.pressed.connect(close)
	refresh()


func open() -> void:
	stop_listening()
	show_status(HINT, INFO_COLOR)
	%Scroll.scroll_vertical = 0
	show()


func close() -> void:
	stop_listening()
	hide()


func is_open() -> bool:
	return visible


func key_button(action: StringName) -> Button:
	return _buttons.get(String(action))


func status_text() -> String:
	return %Status.text


func build_actions() -> void:
	var group := ""
	for row in KeyBindings.ACTIONS:
		if row[2] != group:
			group = row[2]
			var heading := Label.new()
			heading.text = group.to_upper()
			heading.add_theme_color_override("font_color", INFO_COLOR)
			heading.add_theme_font_size_override("font_size", 11)
			HudLabels.style_title(heading, main)
			%ActionList.add_child(heading)
		var line := HBoxContainer.new()
		%ActionList.add_child(line)
		line.add_child(row_label(row[1]))
		var button := Button.new()
		button.focus_mode = Control.FOCUS_NONE
		button.custom_minimum_size = Vector2(150, 26)
		button.add_theme_font_size_override("font_size", 13)
		for state in ["normal", "hover", "pressed"]:
			button.add_theme_stylebox_override(state, %Close.get_theme_stylebox(state))
		HudLabels.style_text(button, main)
		var id: String = row[0]
		button.name = id
		button.pressed.connect(start_listening.bind(StringName(id)))
		line.add_child(button)
		_buttons[id] = button
		_names[id] = row[1]


func build_fixed() -> void:
	for row in KeyBindings.FIXED:
		var line := HBoxContainer.new()
		%FixedList.add_child(line)
		line.add_child(row_label(row[0]))
		var control := row_label(row[1])
		control.size_flags_horizontal = Control.SIZE_SHRINK_END
		control.add_theme_color_override("font_color", INFO_COLOR)
		line.add_child(control)


func row_label(text: String) -> Label:
	var label := Label.new()
	label.text = text
	label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	label.add_theme_font_size_override("font_size", 12)
	HudLabels.style_text(label, main)
	return label


## Key texts follow the bindings; the row being rebound keeps its prompt.
func refresh() -> void:
	for id in _buttons:
		if StringName(id) != _listening:
			_buttons[id].text = bindings.label(StringName(id))


func show_status(text: String, color: Color) -> void:
	%Status.text = text
	%Status.add_theme_color_override("font_color", color)


func start_listening(action: StringName) -> void:
	stop_listening()
	_listening = action
	_buttons[String(action)].text = LISTENING_TEXT
	show_status("Press a key for %s. Esc cancels." % _names[String(action)], INFO_COLOR)


func stop_listening() -> void:
	var action := _listening
	_listening = &""
	if action != &"":
		refresh()


func _input(event: InputEvent) -> void:
	if not visible:
		return
	if event is InputEventMouseButton:
		if event.pressed and _listening != &"" and not _buttons[String(_listening)].get_global_rect().has_point(event.position):
			stop_listening()
			show_status(HINT, INFO_COLOR)
		return
	if not event is InputEventKey:
		return
	# No gameplay shortcut may see a key while the panel is open.
	get_viewport().set_input_as_handled()
	if not event.pressed or event.echo:
		return
	if event.physical_keycode == KEY_ESCAPE:
		if _listening != &"":
			stop_listening()
			show_status(HINT, INFO_COLOR)
		else:
			close()
	elif _listening != &"" and event.physical_keycode != KEY_NONE:
		apply_key(event.physical_keycode)


func apply_key(code: int) -> void:
	var action := _listening
	stop_listening()
	var problem := bindings.rebind(action, code)
	if problem.is_empty():
		show_status("%s is now %s" % [_names[String(action)], bindings.label(action)], INFO_COLOR)
	else:
		show_status(problem, WARN_COLOR)
