class_name HowToPlayPanel
extends Control

var main: Main
var bindings: KeyBindings
var _selected := ""
var _buttons := {}


func setup(host: Main) -> void:
	main = host
	bindings = KeyBindings.get_current()
	HudLabels.style_title(%Title, main)
	HudLabels.style_title(%TopicTitle, main)
	HudLabels.style_title(%Close, main)
	HudLabels.style_text(%Text, main)
	%Clip.volume_db = -80.0
	for topic in HowToPlayTopics.TOPICS:
		var id: String = topic.id
		var button := Button.new()
		button.name = id
		button.text = topic.title
		button.focus_mode = Control.FOCUS_NONE
		button.toggle_mode = true
		button.custom_minimum_size = Vector2(200, 38)
		button.add_theme_font_size_override("font_size", 12)
		for state in ["normal", "hover", "pressed"]:
			button.add_theme_stylebox_override(state, %Close.get_theme_stylebox(state))
		button.add_theme_stylebox_override("focus", %Close.get_theme_stylebox("focus"))
		HudLabels.style_text(button, main)
		button.pressed.connect(select.bind(id))
		%TopicList.add_child(button)
		_buttons[id] = button
	%Close.pressed.connect(close)
	bindings.changed.connect(_refresh_text)
	select(HowToPlayTopics.TOPICS[0].id)


func open() -> void:
	show()
	_load_clip()


func close() -> void:
	hide()
	%Clip.stop()
	%Clip.stream = null


func is_open() -> bool:
	return visible


func select(id: String) -> void:
	var topic := _topic(id)
	if topic.is_empty():
		return
	_selected = id
	for topic_id in _buttons:
		_buttons[topic_id].button_pressed = topic_id == id
	%TopicTitle.text = topic.title
	%Text.text = bindings.fill(topic.text)
	if visible:
		_load_clip()


func selected_id() -> String:
	return _selected


func shown_text() -> String:
	return %Text.text


func clip_player() -> VideoStreamPlayer:
	return %Clip


func topic_button(id: String) -> Button:
	return _buttons.get(id) as Button


func _topic(id: String) -> Dictionary:
	for topic in HowToPlayTopics.TOPICS:
		if topic.id == id:
			return topic
	return {}


func _refresh_text() -> void:
	%Text.text = bindings.fill(_topic(_selected).text)


func _load_clip() -> void:
	%Clip.stop()
	var path := HowToPlayTopics.clip_path(_selected)
	if ResourceLoader.exists(path):
		%Clip.stream = load(path)
		%Clip.loop = true
		%Clip.play()
	else:
		%Clip.stream = null


func _input(event: InputEvent) -> void:
	if not visible or not event is InputEventKey:
		return
	# No gameplay shortcut may see a key while the panel is open.
	get_viewport().set_input_as_handled()
	if event.pressed and not event.echo and event.physical_keycode == KEY_ESCAPE:
		close()
