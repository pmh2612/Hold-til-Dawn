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

func escape_key() -> void:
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
	if main.snap.get("ph", "") == "result":
		return
	if main.multiplayer.multiplayer_peer != null:
		main.back_to_menu("Left the room")
		return
	paused = not paused
