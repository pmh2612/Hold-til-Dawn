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
