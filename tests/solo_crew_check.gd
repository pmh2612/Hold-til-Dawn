extends Node

var game: Main
var checks := 0
var failed := false

func check(ok: bool, label: String) -> void:
	checks += 1
	if ok: print("ok ", label)
	else:
		failed = true
		push_error("FAIL: " + label)

func refresh() -> void:
	game.on_snap(GameSim.snapshot_for(game.sim.snapshot(), game.my_id))
	game.front_end.lobby_ui()
	game._process(0.016)

func choose_bot(slot: int, role: int) -> void:
	var picker: OptionButton = game.front_end.roster[slot].solo_role
	picker.select(role + 1)
	picker.item_selected.emit(role + 1)
	refresh()

func _ready() -> void:
	game = Main.new()
	add_child(game)
	game.set_process(false)
	game.set_physics_process(false)
	game.start_solo()
	refresh()
	check(game.solo and game.sim.phase == "lobby" and game.sim.players.size() == 1, "Play Solo opens setup without adding bots or starting a match")
	check(game.front_end.roster[1].solo_role.visible and not game.front_end.roster[0].solo_role.visible and not game.front_end.bot_row.visible, "solo uses four individual teammate selectors")
	game.act("role", 0)
	refresh()
	check(game.front_end.start_btn.disabled, "existing Engineer requirement is visible in setup")
	choose_bot(1, 2)
	check(game.sim.players.size() == 2 and game.sim.players[-1].bot and game.sim.players[-1].role == 2 and not game.front_end.start_btn.disabled, "choosing Engineer adds that role and enables Start")
	choose_bot(2, 1)
	choose_bot(3, 0)
	choose_bot(4, 2)
	check(game.sim.players.size() == 5 and game.sim.players[-2].role == 1 and game.sim.players[-3].role == 0 and game.sim.players[-4].role == 2, "all four slots support independent and duplicate roles")
	choose_bot(2, -1)
	check(game.sim.players.size() == 4 and not game.sim.players.has(-2) and game.sim.players[-4].role == 2 and game.front_end.roster[4].solo_role.selected == 3, "removing a middle slot leaves other slot identities unchanged")
	choose_bot(2, 0)
	choose_bot(3, 1)
	check(game.sim.players[-2].role == 0 and game.sim.players[-3].role == 1 and game.sim.players[-3].hp == SimPlayers.ROLE_HP[1], "refilling and changing roles reset the correct character")
	game.set_solo_bot(0, 2)
	game.set_solo_bot(5, 2)
	game.set_solo_bot(1, 7)
	check(game.sim.players.size() == 5 and game.sim.players[-1].role == 2, "invalid slots and roles cannot add extra characters")
	await get_tree().process_frame
	await get_tree().process_frame
	var last_picker: OptionButton = game.front_end.roster[4].solo_role
	check(last_picker.get_global_rect().end.y <= game.front.size.y and game.lobby_panel.get_global_rect().end.y <= game.front.size.y, "solo crew controls fit inside the viewport")
	if DisplayServer.get_name() != "headless":
		await RenderingServer.frame_post_draw
		var picture := get_viewport().get_texture().get_image()
		picture.convert(Image.FORMAT_RGBA8)
		picture.linear_to_srgb()
		picture.save_png("res://.tmp/solo-crew-setup.png")
	game.front_end.start_btn.pressed.emit()
	check(game.sim.phase == "day" and game.sim.players.size() == 5 and game.sim.players[-3].role == 1, "Start uses the exact configured crew")
	game.set_solo_bot(3, -1)
	check(game.sim.players.has(-3), "crew cannot be edited mid-match")
	game.back_to_menu("")
	game.role_opt.select(2)
	game.start_solo()
	refresh()
	check(game.sim.players.size() == 1 and not game.front_end.start_btn.disabled, "Engineer can prepare a match with zero bots")
	game.front_end.start_btn.pressed.emit()
	check(game.sim.phase == "day" and game.sim.players.size() == 1, "zero-bot solo starts without silently inserting teammates")
	game.back_to_menu("")
	game.start_solo()
	game.solo = false
	game.snap.room = {"ready": [], "bots": [], "noEngineer": false, "development": true}
	game.front_end.lobby_ui()
	check(not game.front_end.roster[1].solo_role.visible and game.front_end.bot_row.visible, "online lobby retains its separate bot controls")
	game.set_solo_bot(1, 2)
	check(game.sim.players.size() == 1, "solo controls cannot modify an online crew")
	game.back_to_menu("")
	print("SOLO CREW %s: %d checks" % ["FAILED" if failed else "ALL OK", checks])
	get_tree().quit(1 if failed else 0)
