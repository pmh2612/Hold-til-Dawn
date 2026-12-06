class_name PauseMenuUi
extends RefCounted

# Part of Main (main.gd); in the C# version this was ui/menu/Main.PauseMenu.cs.
# Owner: Mai Thien Ngon. Pause state and the Esc key (section 6.3). The pause overlay and the result screen
# (section 2.5) are scenes: ui/menu/pause_screen.tscn and ui/menu/result_screen.tscn.
# A solo match pauses while the overlay is open; a network match will keep running (FTR-04).
var paused = false

var vote_panel := PanelContainer.new()
var vote_title := Label.new()
var vote_details := Label.new()
var vote_warning := Label.new()
var vote_buttons: Array[Button] = []
var vote_choice := -1

var main: Main

func _init(host: Main) -> void:
	main = host

# Esc closes an open panel first, then toggles the pause overlay.
func cast_timeout_vote(yes: bool) -> void:
	var step: String = main.snap.get("room", {}).get("timeout", "")
	if step in ["continue", "bot"]:
		vote_choice = 1 if yes else 0
		main.act("timeout_vote", [step, yes])

func setup_timeout(root: Control) -> void:
	vote_panel.custom_minimum_size.x = 330
	vote_panel.add_theme_stylebox_override("panel", main.front_end.ui_style(Color("0D1823"), Main.GOLD, 1, 16))
	vote_panel.hide()
	root.add_child(vote_panel)
	var content = VBoxContainer.new()
	content.add_theme_constant_override("separation", 9)
	vote_panel.add_child(content)
	vote_title.text = ""
	vote_title.add_theme_font_size_override("font_size", 28)
	vote_title.add_theme_color_override("font_color", Main.GOLD)
	vote_title.add_theme_font_override("font", main.font_title)
	vote_details.add_theme_font_size_override("font_size", 14)
	vote_details.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	vote_warning.text = "No Engineer remains in the crew."
	vote_warning.add_theme_font_size_override("font_size", 13)
	vote_warning.add_theme_color_override("font_color", Main.GOLD)
	for label in [vote_title, vote_details, vote_warning]:
		label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		content.add_child(label)
	var choices = HBoxContainer.new()
	content.add_child(choices)
	for yes in [true, false]:
		var button = main.front_end.ui_button("")
		button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		button.pressed.connect(func():
			main._cast_timeout_vote(yes)
		)
		choices.add_child(button)
		vote_buttons.append(button)

func timeout_ui() -> void:
	if not vote_panel.is_inside_tree():
		return
	var room: Dictionary = main.snap.get("room", {})
	var step: String = room.get("timeout", "")
	vote_panel.visible = not step.is_empty()
	if not vote_panel.visible:
		return
	if main.front_end.how_to_play_panel != null:
		main.front_end.how_to_play_panel.close()
	var seconds: int = ceili(float(room.get("remainingMs", 0)) / 1000.0)
	var names: String = ", ".join(PackedStringArray(room.get("vacancies", [])))
	var choosing: bool = step in ["continue", "bot"]
	if step == "connection":
		vote_title.text = "Waiting for connection"
		vote_details.text = "The match is paused while a crew member's connection recovers."
	else:
		vote_title.text = ("Technical timeout  ·  %ds" % seconds) if choosing else ("Resume in %ds" % seconds)
		vote_details.text = "Disconnected players\n" + names
	vote_warning.visible = room.get("noEngineer", false) and step != "connection"
	var labels: Array = ["Continue", "End match"] if step == "continue" else ["Bot", "No bot"]
	var counts: Array = [room.get("votes", 0), int(room.get("votesCast", 0)) - int(room.get("votes", 0))]
	for i in vote_buttons.size():
		var button: Button = vote_buttons[i]
		button.visible = choosing
		button.text = "%s  (%d)" % [labels[i], counts[i]]
		button.modulate = Color("E7C27B") if vote_choice == 1 - i else Color.WHITE
	vote_panel.size.y = 0
	vote_panel.position = ((main.get_viewport_rect().size - vote_panel.size) * 0.5).round()

func escape_key() -> void:
	if main.gameplay_hud.heal_aiming:
		main.gameplay_hud.heal_aiming = false
		return
	var controls: ControlsPanel = main.front_end.controls_panel
	if controls != null and controls.is_open():
		controls.close()
		return
	if main.inventory.drop_prompt_open:
		main.inventory.close_drop_prompt()
		return
	if main.gameplay_hud.help_open:
		main.gameplay_hud.help_open = false
		return
	if main.minimap.map_big:
		main.minimap.map_big = false
		return
	if main.inventory.bag_open or main.craft_open or main.build_menu.build_open:
		main.inventory.bag_open = false
		main.craft_open = false
		main.build_menu.close_build()
		main.inventory.drag_from = null
		return
	var phase: String = main.snap.get("ph", "")
	# Esc leaves online lobbies and results. During play, the pause overlay provides the Leave button.
	if main.networked():
		if phase not in ["day", "dusk", "night"]:
			main.back_to_menu("Left the room")
			return
	elif phase == "result":
		return
	paused = not paused
