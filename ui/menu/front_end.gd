class_name FrontEndUi
extends RefCounted

# Part of Main (main.gd); in the C# version this was in Main.cs.
# Owner: Mai Thien Ngon.
# Fonts (GDD table 6.1, SIL OFL 1.1, fonts/): Noto Sans for text, Oswald for titles, the timer and big numbers.
# Both are variable fonts; the UI is drawn at the window's resolution, so letters stay sharp (not pixel-scaled).
const FONT_UI = "res://fonts/NotoSans.ttf"
const FONT_TITLE = "res://fonts/Oswald.ttf"
var menu = VBoxContainer.new()
var name_edit = LineEdit.new()
var lobby = VBoxContainer.new()
var lobby_text = Label.new()
var lobby_role = OptionButton.new()
var mode_opt = OptionButton.new()
var start_btn = Button.new()
var bot_row = HBoxContainer.new()
var roster = []
# build_ui creates and parents this label; allocating here would leave an orphan when it is replaced.
var lobby_count: Label
var bot_buttons = []
var portraits = {}
var play_btn: Button
var solo_btn: Button
var directory_controls := VBoxContainer.new()
var create_btn := Button.new()
var refresh_btn := Button.new()
var cancel_btn := Button.new()
var room_rows: Array = []
var ready_btn := Button.new()
var browser_panel := PanelContainer.new()
var browser_name := LineEdit.new()
var browser_notice := Label.new()
var connection_label := Label.new()
var room_list := VBoxContainer.new()
var pickers: Array = []

var lobby_title: Label
var room_kind: Label
var ready_count: Label
var lobby_role_heading := Label.new()
var lobby_role_detail := Label.new()
var lobby_checklist := VBoxContainer.new()
var engineer_check := Label.new()
var ready_check := Label.new()
var access_check := Label.new()
var waiting_label := Label.new()
var waiting_panel: PanelContainer
var mode_note: Label
var mode_buttons: Array = []
var shown_mode := -1
var shown_mode_enabled := true
var ready_is_primary := false

class DashedPanel extends PanelContainer:
	var dashed := false
	var dash_color := Color("2C4050")

	func _draw() -> void:
		if not dashed:
			return
		var w := size.x
		var h := size.y
		for x in range(0, int(w), 8):
			draw_line(Vector2(x, 0), Vector2(minf(x + 5, w), 0), dash_color)
			draw_line(Vector2(x, h - 1), Vector2(minf(x + 5, w), h - 1), dash_color)
		for y in range(0, int(h), 8):
			draw_line(Vector2(0, y), Vector2(0, minf(y + 5, h)), dash_color)
			draw_line(Vector2(w - 1, y), Vector2(w - 1, minf(y + 5, h)), dash_color)

var audio_credits: AcceptDialog
var credits: AcceptDialog
## The one Controls panel, shared by the title screen and the pause screen; build_ui creates it.
var controls_panel: ControlsPanel
var how_to_play_panel: HowToPlayPanel
static var ROLE_INFO = [["MOBILITY", "Fast movement & attacks"], ["SUPPORT", "5 Healing flasks & fast revives"], ["DEFENCE", "Towers & repairs"]]

# constants shared with Main
const GOLD = Main.GOLD
const INK = Main.INK

var main: Main

func _init(host: Main) -> void:
	main = host

func directory_ui() -> void:
	if main.directory == null or play_btn == null:
		return
	var online: bool = main.directory.state == Main.LobbyClient.State.ONLINE
	var offline: bool = main.directory.state in [Main.LobbyClient.State.CLOSED, Main.LobbyClient.State.OFFLINE, Main.LobbyClient.State.DEGRADED]
	var idle: bool = main.connection == Main.Connection.DIRECTORY
	play_btn.visible = true
	# Play Solo stays on the title screen in every main.directory state, so an offline server never blocks a crew
	if solo_btn:
		solo_btn.visible = not main.solo
	directory_controls.visible = true
	create_btn.visible = true
	create_btn.disabled = not idle or not main.directory.create_available
	refresh_btn.visible = online or offline
	refresh_btn.disabled = not idle
	refresh_btn.text = "Refresh" if online else "Retry"
	cancel_btn.visible = main.directory_open and main.connection <= Main.Connection.ADMITTED
	cancel_btn.text = "<  BACK" if idle else "CANCEL JOIN"
	var detail := main.notice
	if main.directory_open and idle:
		if offline:
			detail = "Server offline" if main.notice.is_empty() or main.notice == "Server offline" else main.notice + "\nServer offline"
		elif main.directory.state == Main.LobbyClient.State.CONNECTING:
			detail = "Connecting…"
		elif main.directory.create_code == "server_full" and detail != "Server full":
			detail = "Server full" if main.notice.is_empty() else "Server full\n" + main.notice
		elif main.directory.create_code == "server_draining" and detail != "Server maintenance":
			detail = "Server maintenance" if main.notice.is_empty() else "Server maintenance\n" + main.notice
		elif online and main.directory.rooms.is_empty() and main.notice.is_empty():
			detail = "No rooms available."
	main.status.text = detail
	browser_notice.text = detail
	connection_label.text = "●  Server online  ·  %d rooms" % main.directory.rooms.size() if online else ("●  Connecting…" if not offline else "●  Server offline")
	connection_label.add_theme_color_override("font_color", Color("7FD6A8") if online else Color("F2B544"))
	var ids: Array = []
	if online:
		for joinable in [true, false]:
			for id in main.directory.rooms:
				if main.directory.rooms[id].joinable == joinable:
					ids.append(id)
	while room_rows.size() < ids.size():
		add_room_row()
	for i in room_rows.size():
		var row: Dictionary = room_rows[i]
		row.panel.visible = i < ids.size()
		row.id = ids[i] if row.panel.visible else ""
		if row.panel.visible:
			var room: Dictionary = main.directory.rooms[row.id]
			var state := str({"waiting": "WAITING", "playing": "RUNNING", "timeout": "PAUSED", "result": "RESULTS", "recovering": "RECOVERING"}.get(room.state, room.state)).to_upper()
			if room.state == "waiting" and room.available == 0:
				state = "FULL"
			row.heading.text = room.name
			row.crew.text = "%d/5" % room.humans
			for pip in row.pips.size():
				row.pips[pip].color = (GOLD if room.joinable else Color("8499AC")) if pip < room.humans else Color("334955")
			row.difficulty.text = GameSim.MODES[room.mode]
			row.info.text = state
			var state_color = Color("7FD6A8") if state == "WAITING" else Color("F2B544") if state in ["RUNNING", "PAUSED", "RECOVERING"] else Color("A8B7C4")
			row.info.add_theme_color_override("font_color", state_color)
			row.chip.add_theme_stylebox_override("panel", self.ui_style(Color("101B25"), state_color.darkened(0.45), 1, 3))
			row.panel.add_theme_stylebox_override("panel", self.ui_style(Color("152330") if room.joinable else Color("101B25"), Color("2C4050") if room.joinable else Color("263541"), 1, 5))
			row.join.disabled = not idle or not room.joinable

func lobby_ui() -> void:
	var eng: bool = false
	var ids: Array = [main.my_id, -1, -2, -3, -4] if main.solo else main.snap.ps.keys()
	var managed: bool = main.connection == Main.Connection.CREW or main.snap.has("room")
	var room: Dictionary = main.snap.get("room", {})
	var development: bool = room.get("development", false)
	var leader: bool = main.my_id == main.snap.leader
	var can_manage_bots := leader and (not managed or development)
	var ready_peers: Array = room.get("ready", [])
	var bots: Array = room.get("bots", [])
	var humans: int = main.snap.ps.size() - bots.size()
	for i in roster.size():
		var row = roster[i]
		var occupied: bool = i < ids.size() and main.snap.ps.has(ids[i])
		var id: int = int(ids[i]) if occupied else 0
		var bot: bool = occupied and (id < 0 or id in bots)
		var own: bool = occupied and id == main.my_id
		row.solo_role.visible = main.solo and i > 0
		if row.solo_role.visible:
			row.solo_role.select(int(main.snap.ps[id][1]) + 1 if occupied else 0)
		row.icon.visible = occupied
		row.slot_number.visible = not occupied
		row.slot_number.text = "%02d" % [i + 1]
		row.state.visible = occupied and not main.solo
		row.leader.visible = occupied and id == main.snap.leader
		row.you.visible = own
		row.card.dashed = not occupied
		if occupied:
			var p = main.snap.ps[id]
			eng = eng or p[1] == 2
			row.name.text = Cs.s(p[0])
			row.meta.text = Cs.s(GameSim.ROLES[p[1]])
			row.badge.text = "BOT" if bot else (("✓ READY" if id in ready_peers else "NOT READY") if managed else "CREW")
			row.icon.texture = self.portrait(p[1])
			row.name.modulate = Color.WHITE
			row.face.add_theme_stylebox_override("panel", self.ui_style(Color("101B25"), Main.ROLE_COL[p[1]], 1, 1))
		else:
			row.name.text = "Open crew slot"
			row.name.modulate = Color("8499AC")
			row.meta.text = "Add a bot to fill this slot" if can_manage_bots else "Waiting for a crewmate"
			row.badge.text = ""
			row.face.add_theme_stylebox_override("panel", self.ui_style(Color.TRANSPARENT, Color("2C4050"), 1, 1))
		row.card.add_theme_stylebox_override("panel", self.ui_style(Color("2A2118") if own else (Color("152330") if occupied else Color.TRANSPARENT), Color("F2B544") if own else (Color("2C4050") if occupied else Color.TRANSPARENT), 1, 6))
		row.card.queue_redraw()
		var ready: bool = occupied and managed and id in ready_peers and not bot
		var waiting: bool = occupied and managed and not ready and not bot
		row.state.add_theme_stylebox_override("panel", self.ui_style(Color("7FD6A8") if ready else Color("101B25") if bot else Color.TRANSPARENT, Color("7FD6A8") if ready else Color("8499AC") if bot else Color("F2B544") if waiting else Color("435768"), 1, 2))
		row.badge.add_theme_color_override("font_color", Color("0D1823") if ready else Color("A8B7C4") if bot or not managed else Color("F2B544"))
	lobby_title.text = str(room.get("name", "CREW")) if managed and not str(room.get("name", "")).is_empty() else "CREW"
	room_kind.text = "Crew room" if managed else ""
	lobby_count.text = "%d / 5 CREW" % [main.snap.ps.size()]
	ready_count.text = "%d OF %d READY" % [ready_peers.size(), humans]
	ready_count.visible = managed
	lobby_text.text = main.snap.get("msg", "")
	start_btn.text = "START EXPEDITION  >"
	var reason := ""
	var ready_reason := ""
	# A development room with a bot may start from one Ready human.
	var dev_start := development and not bots.is_empty() and not ready_peers.is_empty()
	if dev_start:
		start_btn.text = "DEVELOPMENT START  >"
	if managed and ready_peers.size() != humans and not dev_start:
		var waiting: int = humans - ready_peers.size()
		ready_reason = "1 player still needs to mark Ready." if waiting == 1 else "%d players still need to mark Ready." % waiting
	if not eng:
		reason = "An Engineer is required to start."
	elif not ready_reason.is_empty():
		reason = ready_reason
	start_btn.visible = leader
	start_btn.disabled = not leader or not reason.is_empty()
	engineer_check.text = "✓  Engineer in the crew" if eng else "○  An Engineer is required to start."
	engineer_check.add_theme_color_override("font_color", Color("7FD6A8") if eng else Color("F2B544"))
	ready_check.visible = managed
	var everyone_ready: bool = ready_reason.is_empty()
	ready_check.text = ("✓  Development start is available" if dev_start else "✓  Every human is marked Ready") if everyone_ready else "○  " + ready_reason
	ready_check.add_theme_color_override("font_color", Color("7FD6A8") if everyone_ready else Color("F2B544"))
	access_check.visible = not main.snap.ps.has(main.my_id)
	access_check.text = "Lobby full or match running. Rejoin later."
	lobby_role.disabled = not main.snap.ps.has(main.my_id)
	if main.snap.ps.has(main.my_id) and not lobby_role.has_focus():
		lobby_role.selected = main.snap.ps[main.my_id][1]
	var selected_role: int = lobby_role.selected
	lobby_role_heading.text = ROLE_INFO[selected_role][0]
	lobby_role_heading.add_theme_color_override("font_color", Main.ROLE_COL[selected_role])
	lobby_role_detail.text = "·  " + ROLE_INFO[selected_role][1]
	mode_opt.disabled = not leader
	mode_note.visible = not leader
	mode_opt.selected = main.snap.mode
	self.update_mode_segments()
	ready_btn.visible = managed
	ready_btn.disabled = not main.snap.ps.has(main.my_id)
	var self_ready: bool = main.my_id in ready_peers
	ready_btn.text = ("Mark not ready" if self_ready else "Mark ready") if leader else ("Mark not ready" if self_ready else "MARK READY")
	self.set_ready_primary(managed and not leader and not self_ready)
	waiting_panel.visible = not leader
	bot_row.visible = can_manage_bots and not main.solo
	if bot_buttons.size() == 2:
		bot_buttons[0].disabled = ids.size() >= 5
		bot_buttons[1].disabled = not ids.any(func(id): return id < 0 or id in bots)
	self.update_role_pickers()
	for picker in pickers:
		if picker.option == lobby_role:
			for button in picker.buttons:
				button.disabled = lobby_role.disabled

func add_room_row() -> void:
	var panel := PanelContainer.new()
	room_list.add_child(panel)
	var line := HBoxContainer.new()
	line.add_theme_constant_override("separation", 8)
	panel.add_child(line)
	var heading = self.ui_label("", 12)
	heading.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	heading.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	line.add_child(heading)
	var crew_box := HBoxContainer.new()
	crew_box.custom_minimum_size.x = 82
	crew_box.add_theme_constant_override("separation", 2)
	crew_box.alignment = BoxContainer.ALIGNMENT_CENTER
	line.add_child(crew_box)
	var pips := []
	for i in 5:
		var pip := ColorRect.new()
		pip.custom_minimum_size = Vector2(5, 8)
		pip.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		crew_box.add_child(pip)
		pips.append(pip)
	var crew = self.ui_label("", 10, Color("A8B7C4"))
	crew_box.add_child(crew)
	var difficulty = self.ui_label("", 11, Color("A8B7C4"))
	difficulty.custom_minimum_size.x = 65
	line.add_child(difficulty)
	var chip := PanelContainer.new()
	chip.custom_minimum_size.x = 75
	chip.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	line.add_child(chip)
	var info = self.ui_label("", 10, Color("A8B7C4"))
	chip.add_child(info)
	var join = self.ui_button("Join")
	join.custom_minimum_size = Vector2(54, 28)
	line.add_child(join)
	var row = {"id": "", "panel": panel, "heading": heading, "crew": crew, "pips": pips, "difficulty": difficulty, "info": info, "chip": chip, "join": join}
	join.pressed.connect(func():
		if not row.id.is_empty(): main._request_room(row.id)
	)
	room_rows.append(row)

func build_directory_ui() -> void:
	browser_panel.add_theme_stylebox_override("panel", self.ui_style(Color("0D1823"), Color("3C505A"), 1, 16))
	main.front.add_child(browser_panel)
	browser_panel.add_child(directory_controls)
	directory_controls.add_theme_constant_override("separation", 8)
	var header := HBoxContainer.new()
	directory_controls.add_child(header)
	var title = self.ui_label("ROOMS", 30, Color.WHITE, true)
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	header.add_child(title)
	refresh_btn.text = "Refresh"
	refresh_btn.pressed.connect(func():
		if main.directory.state != Main.LobbyClient.State.ONLINE: main._open_directory()
		else:
			main._set_notice("")
			main.directory.refresh()
	)
	header.add_child(refresh_btn)
	create_btn.text = "Create room  >"
	self.style_primary(create_btn)
	create_btn.pressed.connect(func(): main._request_room())
	header.add_child(create_btn)
	directory_controls.add_child(HSeparator.new())
	var columns := HBoxContainer.new()
	columns.add_theme_constant_override("separation", 20)
	directory_controls.add_child(columns)
	var left := VBoxContainer.new()
	left.custom_minimum_size.x = 232
	left.add_theme_constant_override("separation", 5)
	columns.add_child(left)
	left.add_child(self.ui_label("CALLSIGN", 10, Color("8499AC")))
	browser_name.max_length = 16
	browser_name.text = name_edit.text
	name_edit.text_changed.connect(func(value): browser_name.text = value)
	browser_name.text_changed.connect(func(value): name_edit.text = value)
	left.add_child(browser_name)
	left.add_child(self.ui_label("JOIN AS", 10, Color("8499AC")))
	left.add_child(create_role_picker(main.role_opt, false))
	var right := VBoxContainer.new()
	right.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	columns.add_child(right)
	var scroll := ScrollContainer.new()
	scroll.custom_minimum_size.y = 300
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	right.add_child(scroll)
	room_list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	room_list.add_theme_constant_override("separation", 5)
	scroll.add_child(room_list)
	var labels_panel := PanelContainer.new()
	labels_panel.add_theme_stylebox_override("panel", self.ui_style(Color.TRANSPARENT, Color.TRANSPARENT, 1, 5))
	room_list.add_child(labels_panel)
	var labels := HBoxContainer.new()
	labels.add_theme_constant_override("separation", 8)
	labels_panel.add_child(labels)
	for item in [["ROOM", 0], ["CREW", 82], ["DIFFICULTY", 65], ["STATE", 75], ["", 54]]:
		var label = self.ui_label(item[0], 10, Color("8499AC"))
		label.custom_minimum_size.x = item[1]
		if item[1] == 0: label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		labels.add_child(label)
	directory_controls.add_child(HSeparator.new())
	var footer := HBoxContainer.new()
	directory_controls.add_child(footer)
	cancel_btn.text = "<  BACK"
	cancel_btn.pressed.connect(func():
		if main.connection == Main.Connection.DIRECTORY:
			main.directory_open = false
			main.directory.close()
			main._set_notice("")
		else:
			main._back_to_menu("Join cancelled")
	)
	footer.add_child(cancel_btn)
	browser_notice.add_theme_font_size_override("font_size", 11)
	browser_notice.add_theme_color_override("font_color", Color("F2B544"))
	browser_notice.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	browser_notice.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	footer.add_child(browser_notice)
	connection_label.add_theme_font_size_override("font_size", 11)
	connection_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	connection_label.size = Vector2(308, 20)
	main.front.add_child(connection_label)
	browser_panel.hide()


func build_ui() -> void:
	# variable fonts: a semi-bold weight reads better over the dark HUD and the busy ground
	var wght: int = TextServerManager.get_primary_interface().name_to_tag("wght")
	var ui_var = Cs.init(FontVariation.new(), {"base_font": load(FONT_UI)})
	ui_var.variation_opentype = {wght: 600}
	main.font_ui = ui_var
	var title_var = Cs.init(FontVariation.new(), {"base_font": load(FONT_TITLE)})
	title_var.variation_opentype = {wght: 600}
	main.font_title = title_var
	# every Control and world label
	ThemeDB.fallback_font = main.font_ui
	var ui = CanvasLayer.new()
	main.add_child(ui)
	var root = Control.new()
	root.set_anchors_preset(Control.PRESET_FULL_RECT)
	root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.theme = self.theme()
	ui.add_child(root)
	main.hud.set_anchors_preset(Control.PRESET_FULL_RECT)
	# The HUD and the menus filter linearly: the UI is drawn at 960 x 540 and scaled 1.5x, and nearest filtering
	# made every glyph land on a different screen pixel (letters jumping up and down, uneven gaps).
	# Pixel-art textures drawn here keep their hard pixels through Pixel() and TextureRect filters.
	main.hud.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR
	main.hud.mouse_filter = Control.MOUSE_FILTER_IGNORE
	# the HUD layers and the pause / result screens (ui/gameplay/hud.tscn)
	main.hud_ui.setup(main.hud)
	root.add_child(main.hud)
	main.front.set_anchors_preset(Control.PRESET_FULL_RECT)
	main.front.mouse_filter = Control.MOUSE_FILTER_IGNORE
	main.front.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR
	main.front.draw.connect(func():
		var signal_args = []
		draw_frontend()
	)
	root.add_child(main.front)
	main.front.add_child(main.menu_panel)
	main.front.add_child(main.lobby_panel)
	main.menu_panel.add_child(menu)
	main.lobby_panel.add_child(lobby)
	menu.add_theme_constant_override("separation", 4)
	lobby.add_theme_constant_override("separation", 8)
	main.lobby_panel.add_theme_stylebox_override("panel", self.ui_style(Color("0D1823"), Color("3C505A"), 1, 16))
	menu.add_child(self.ui_label("NEW GAME", 32, Color.WHITE, true))
	menu.add_child(self.ui_label("CALLSIGN", 10, Color("8499AC")))
	name_edit.placeholder_text = "Your name"
	name_edit.text = "Player%d" % [randi_range(1, 99)]
	name_edit.max_length = 16
	menu.add_child(name_edit)
	for opt in [main.role_opt, lobby_role]:
		for r in GameSim.ROLES:
			opt.add_item(r)
	main.role_opt.selected = 2
	menu.add_child(self.ui_label("ROLE", 10, Color("8499AC")))
	menu.add_child(main.role_opt)
	main.role_opt.hide()
	menu.add_child(create_role_picker(main.role_opt, false))
	play_btn = self.ui_button("PLAY  >", true)
	play_btn.pressed.connect(func():
		browser_name.text = name_edit.text
		main._open_directory()
	)
	menu.add_child(play_btn)
	solo_btn = self.ui_button("PLAY SOLO")
	solo_btn.pressed.connect(main.start_solo)
	menu.add_child(solo_btn)
	build_directory_ui()
	var small_buttons := HBoxContainer.new()
	menu.add_child(small_buttons)
	for entry in [["CONTROLS", func(): controls_panel.open()], ["HOW TO PLAY", func(): how_to_play_panel.open()], ["CREDITS", show_credits], ["AUDIO CREDITS", show_audio_credits]]:
		var small_btn = self.ui_button(entry[0])
		small_btn.custom_minimum_size.y = 26
		small_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		small_btn.add_theme_font_size_override("font_size", 11)
		small_btn.pressed.connect(entry[1])
		small_buttons.add_child(small_btn)
	main.status.add_theme_font_size_override("font_size", 11)
	main.status.add_theme_color_override("font_color", Color("F2B544"))
	main.status.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	var component3 = main.status.custom_minimum_size
	component3.y = 16
	main.status.custom_minimum_size = component3
	menu.add_child(main.status)
	main.role_opt.item_selected.connect(func(a0):
		var signal_args = [a0]
		self.update_role_pickers()
	)
	var lobby_header = HBoxContainer.new()
	lobby_header.add_theme_constant_override("separation", 12)
	lobby_title = self.ui_label("CREW", 30, Color.WHITE, true)
	lobby_header.add_child(lobby_title)
	room_kind = self.ui_label("Crew room", 11, Color("8499AC"))
	room_kind.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	room_kind.size_flags_vertical = Control.SIZE_SHRINK_END
	lobby_header.add_child(room_kind)
	lobby_count = self.ui_label("0 / 5 CREW", 12, Color("9CB9B2"))
	lobby_count.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	lobby_header.add_child(lobby_count)
	lobby.add_child(lobby_header)
	lobby.add_child(HSeparator.new())
	var columns = HBoxContainer.new()
	columns.add_theme_constant_override("separation", 20)
	lobby.add_child(columns)
	var crew = VBoxContainer.new()
	crew.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	crew.add_theme_constant_override("separation", 6)
	columns.add_child(crew)
	var crew_heading = HBoxContainer.new()
	crew.add_child(crew_heading)
	var crew_label = self.ui_label("THE CREW", 10, Color("8499AC"))
	crew_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	crew_heading.add_child(crew_label)
	ready_count = self.ui_label("", 10, Color("8499AC"))
	crew_heading.add_child(ready_count)
	for i in 5:
		var card = DashedPanel.new()
		card.custom_minimum_size.y = 48
		card.add_theme_stylebox_override("panel", self.ui_style(Color("152330"), Color("2C4050"), 1, 6))
		var row = HBoxContainer.new()
		row.add_theme_constant_override("separation", 9)
		card.add_child(row)
		var face = PanelContainer.new()
		face.custom_minimum_size = Vector2(32, 32)
		face.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		row.add_child(face)
		var icon = TextureRect.new()
		icon.custom_minimum_size = Vector2(30, 30)
		icon.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
		icon.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		icon.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		face.add_child(icon)
		var slot_number = self.ui_label(("%02d" % [i + 1]), 11, Color("8499AC"))
		slot_number.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		slot_number.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		face.add_child(slot_number)
		var names = VBoxContainer.new()
		names.add_theme_constant_override("separation", 1)
		names.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		names.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		var name_line = HBoxContainer.new()
		name_line.add_theme_constant_override("separation", 7)
		names.add_child(name_line)
		var pname = self.ui_label("Empty slot", 13)
		name_line.add_child(pname)
		var leader_tag = PanelContainer.new()
		leader_tag.add_theme_stylebox_override("panel", self.ui_style(GOLD, GOLD, 0, 1))
		var leader_text = self.ui_label("LEADER", 9, Color("14212C"))
		leader_tag.add_child(leader_text)
		name_line.add_child(leader_tag)
		var you_tag = self.ui_label("YOU", 9, Color("F1CC76"))
		name_line.add_child(you_tag)
		var meta = self.ui_label("Waiting for a crewmate", 10, Color("8499AC"))
		names.add_child(meta)
		row.add_child(names)
		var state = PanelContainer.new()
		state.custom_minimum_size = Vector2(104, 26)
		state.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		var badge = self.ui_label("", 10, GOLD)
		badge.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		state.add_child(badge)
		row.add_child(state)
		var solo_role := OptionButton.new()
		for title in ["Empty", "Scout", "Healer", "Engineer"]: solo_role.add_item(title)
		solo_role.custom_minimum_size = Vector2(110, 26)
		solo_role.hide()
		solo_role.item_selected.connect(func(choice): main.set_solo_bot(i, int(choice) - 1))
		row.add_child(solo_role)
		crew.add_child(card)
		roster.append({"card": card, "face": face, "icon": icon, "slot_number": slot_number, "name": pname, "meta": meta, "leader": leader_tag, "you": you_tag, "state": state, "badge": badge, "solo_role": solo_role})
	var setup = VBoxContainer.new()
	setup.custom_minimum_size.x = 272
	setup.add_theme_constant_override("separation", 6)
	columns.add_child(setup)
	setup.add_child(self.ui_label("YOUR ROLE", 10, Color("8499AC")))
	lobby_role.item_selected.connect(func(a0):
		var signal_args = [a0]
		main.act("role", signal_args[0])
	)
	setup.add_child(lobby_role)
	lobby_role.hide()
	setup.add_child(create_role_picker(lobby_role, true))
	var role_info = HBoxContainer.new()
	role_info.add_theme_constant_override("separation", 7)
	lobby_role_heading.add_theme_font_size_override("font_size", 10)
	role_info.add_child(lobby_role_heading)
	lobby_role_detail.add_theme_font_size_override("font_size", 11)
	lobby_role_detail.add_theme_color_override("font_color", Color("9AAEBB"))
	role_info.add_child(lobby_role_detail)
	setup.add_child(role_info)
	var difficulty_heading = HBoxContainer.new()
	setup.add_child(difficulty_heading)
	var difficulty_label = self.ui_label("DIFFICULTY", 10, Color("8499AC"))
	difficulty_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	difficulty_heading.add_child(difficulty_label)
	mode_note = self.ui_label("SET BY LEADER", 9, Color("8499AC"))
	difficulty_heading.add_child(mode_note)
	for m in GameSim.MODES:
		mode_opt.add_item(m)
	mode_opt.item_selected.connect(func(a0):
		var signal_args = [a0]
		main.act("mode", signal_args[0])
	)
	setup.add_child(mode_opt)
	mode_opt.hide()
	var segments = HBoxContainer.new()
	segments.add_theme_constant_override("separation", 0)
	setup.add_child(segments)
	for i in GameSim.MODES.size():
		var segment = self.ui_button(GameSim.MODES[i])
		segment.toggle_mode = true
		segment.custom_minimum_size.y = 28
		segment.add_theme_font_size_override("font_size", 12)
		segment.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		segment.pressed.connect(func():
			mode_opt.select(i)
			mode_opt.item_selected.emit(i)
			shown_mode = -1
			update_mode_segments()
		)
		segments.add_child(segment)
		mode_buttons.append(segment)
	var checklist_panel = PanelContainer.new()
	checklist_panel.add_theme_stylebox_override("panel", self.ui_style(Color("101B25"), Color("263541"), 1, 7))
	lobby_checklist.add_theme_constant_override("separation", 4)
	checklist_panel.add_child(lobby_checklist)
	setup.add_child(checklist_panel)
	for line in [engineer_check, ready_check, access_check]:
		line.add_theme_font_size_override("font_size", 11)
		line.add_theme_color_override("font_color", Color("F2B544"))
		lobby_checklist.add_child(line)
	access_check.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	self.style_primary(start_btn)
	start_btn.custom_minimum_size.y = 36
	start_btn.pressed.connect(func():
		var signal_args = []
		main.act("start")
	)
	setup.add_child(start_btn)
	ready_btn.text = "Mark ready"
	ready_btn.custom_minimum_size.y = 32
	ready_btn.pressed.connect(func():
		var ready: Array = main.snap.get("room", {}).get("ready", [])
		main.act("ready", main.my_id not in ready)
	)
	ready_btn.hide()
	setup.add_child(ready_btn)
	waiting_label.text = "WAITING FOR LEADER TO START"
	waiting_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	waiting_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	waiting_label.custom_minimum_size.y = 28
	waiting_label.add_theme_font_size_override("font_size", 10)
	waiting_label.add_theme_color_override("font_color", Color("8499AC"))
	waiting_panel = PanelContainer.new()
	waiting_panel.custom_minimum_size.y = 28
	waiting_panel.add_theme_stylebox_override("panel", self.ui_style(Color.TRANSPARENT, Color("263541"), 1, 2))
	waiting_label.custom_minimum_size.y = 0
	waiting_panel.add_child(waiting_label)
	setup.add_child(waiting_panel)
	lobby.add_child(HSeparator.new())
	var bottom = HBoxContainer.new()
	bottom.add_theme_constant_override("separation", 12)
	var leave = self.ui_button("<  LEAVE")
	leave.custom_minimum_size.y = 28
	leave.pressed.connect(func():
		var signal_args = []
		main.back_to_menu("Left the lobby")
	)
	bottom.add_child(leave)
	lobby_text.add_theme_font_size_override("font_size", 11)
	lobby_text.add_theme_color_override("font_color", Color("F2B544"))
	lobby_text.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	lobby_text.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	bottom.add_child(lobby_text)
	bot_row.alignment = BoxContainer.ALIGNMENT_END
	for b in [["Add bot", "add_bot"], ["Remove bot", "remove_bot"]]:
		var bb = self.ui_button(b[0])
		bb.custom_minimum_size.y = 28
		bb.add_theme_font_size_override("font_size", 11)
		bb.pressed.connect(func():
			var signal_args = []
			main.act(b[1])
		)
		bot_row.add_child(bb)
		bot_buttons.append(bb)
	bottom.add_child(bot_row)
	lobby.add_child(bottom)
	self.update_role_pickers()
	self.update_mode_segments()
	main.banner.set_anchors_preset(Control.PRESET_TOP_WIDE)
	main.banner.offset_top = 86
	main.banner.horizontal_alignment = 1
	main.banner.mouse_filter = Control.MOUSE_FILTER_IGNORE
	main.banner.add_theme_font_override("font", main.font_title)
	main.banner.add_theme_font_size_override("font_size", 24)
	main.banner.add_theme_color_override("font_color", Color("FF4C42"))
	main.banner.add_theme_constant_override("outline_size", 5)
	main.banner.add_theme_color_override("font_outline_color", Color.BLACK)
	root.add_child(main.banner)
	main.pause_menu.setup_timeout(root)
	controls_panel = load("res://ui/menu/controls_panel.tscn").instantiate()
	root.add_child(controls_panel)
	controls_panel.setup(main)
	how_to_play_panel = load("res://ui/menu/how_to_play_panel.tscn").instantiate()
	root.add_child(how_to_play_panel)
	how_to_play_panel.setup(main)

func theme() -> Variant:
	var th = Theme.new()
	var sb = self.ui_style(Color("111E2A"), Color("344957"), 1, 9)
	var hov = self.ui_style(Color("203444"), Color("8AA6AE"), 1, 9)
	var focus = self.ui_style(Color(0, 0, 0, 0), GOLD, 2, 9)
	for cls in ["Button", "OptionButton", "LineEdit"]:
		th.set_stylebox("normal", cls, sb)
		th.set_stylebox("focus", cls, focus)
		th.set_stylebox("hover", cls, hov)
		th.set_stylebox("pressed", cls, hov)
		th.set_stylebox("disabled", cls, self.ui_style(Color("101B25"), Color("263541"), 1, 9))
		th.set_color("font_hover_color", cls, GOLD)
		th.set_color("font_disabled_color", cls, Color("607483"))
	th.set_stylebox("panel", "PanelContainer", self.ui_style(Color("0D1823"), Color("3C505A"), 1, 20))
	th.set_color("font_placeholder_color", "LineEdit", Color("627989"))
	th.set_stylebox("panel", "PopupMenu", self.ui_style(Color("111E2A"), Color("526D78"), 1, 8))
	th.set_stylebox("hover", "PopupMenu", hov)
	var line = StyleBoxLine.new()
	line.color = Color("2A3C49")
	line.thickness = 1
	th.set_stylebox("separator", "HSeparator", line)
	th.default_font = main.font_ui
	th.default_font_size = 13
	return th

func ui_style(bg, border, width, padding) -> Variant:
	var sb = StyleBoxFlat.new()
	sb.bg_color = bg
	sb.border_color = border
	sb.set_border_width_all(width)
	sb.set_corner_radius_all(3)
	sb.set_content_margin_all(padding)
	return sb

func ui_label(value, size, col = null, title = null) -> Variant:
	if col == null: col = Color.WHITE
	if title == null: title = false
	var label = Label.new()
	label.text = value
	label.add_theme_font_size_override("font_size", size)
	label.add_theme_color_override("font_color", col)
	if title:
		label.add_theme_font_override("font", main.font_title)
	return label

func ui_button(value, primary = null) -> Variant:
	if primary == null: primary = false
	var button = Button.new()
	button.text = value
	var component8 = button.custom_minimum_size
	component8.y = 32
	button.custom_minimum_size = component8
	button.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	if primary:
		self.style_primary(button)
	return button

func show_credits() -> void:
	if credits == null:
		credits = AcceptDialog.new()
		credits.title = "Credits"
		credits.dialog_text = "HOLD 'TIL DAWN\n\nTeam\nMai Thien Ngon\nPham Minh Hieu\nVu Duc Viet Anh\n\nAudio and font licences: see AUDIO CREDITS\non the title screen."
		main.add_child(credits)
	credits.popup_centered(Vector2i(520, 320))

func show_audio_credits() -> void:
	if audio_credits == null:
		audio_credits = AcceptDialog.new()
		audio_credits.title = "Audio credits"
		audio_credits.dialog_text = "Vault — Alexandr Zhelanov (CC BY 3.0)\nApocalyptic Loops G / D — RUOK (CC BY 4.0)\nBlackmoor Colossus — Matthew Pablo (CC BY 3.0)\nAmbience of a Fallen Age — Umplix (CC0)\nDetermined Pursuit / Bittersweet — Emma_MA (CC0)\nFoley — Kenney (CC0)\nBeacon Home / creature & island sound design — original game audio\n\nScores: loudness-adjusted, Ogg conversion. Foley: edited and layered.\nFull sources and licences: art/audio/CREDITS.md\nopengameart.org · kenney.nl\ncreativecommons.org/licenses/by/3.0\ncreativecommons.org/licenses/by/4.0"
		main.add_child(audio_credits)
	audio_credits.popup_centered(Vector2i(690, 360))

func style_primary(button) -> void:
	button.add_theme_stylebox_override("normal", self.ui_style(Color("D9A94A"), Color("F1CC76"), 1, 10))
	button.add_theme_stylebox_override("hover", self.ui_style(Color("F1CC76"), Color("FFE4A3"), 1, 10))
	button.add_theme_stylebox_override("pressed", self.ui_style(Color("B98A35"), Color("F1CC76"), 1, 10))
	button.add_theme_color_override("font_color", Color("14212C"))
	button.add_theme_color_override("font_hover_color", Color("14212C"))
	button.add_theme_color_override("font_pressed_color", Color("14212C"))
	button.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND

func portrait(role) -> Variant:
	if portraits.has(role):
		return portraits[role]
	var atlas = AtlasTexture.new()
	atlas.atlas = main.csheet[Main.ROLE_SKIN[role]]
	# first idle frame, facing the camera: the body in the middle of its sheet cell (row 1)
	var c = main.cinfo.chars[Main.ROLE_SKIN[role]]
	var cell: float = float(c.size)
	var body: float = float(c.get("body", c.size))
	var pad: float = (cell - body) / 2.0
	atlas.region = Rect2(pad, cell + pad, body, body)
	portraits[role] = atlas
	return atlas

func set_ready_primary(primary: bool) -> void:
	if ready_is_primary == primary:
		return
	ready_is_primary = primary
	if primary:
		self.style_primary(ready_btn)
		return
	for style in ["normal", "hover", "pressed"]:
		ready_btn.remove_theme_stylebox_override(style)
	for color in ["font_color", "font_hover_color", "font_pressed_color"]:
		ready_btn.remove_theme_color_override(color)

func update_mode_segments() -> void:
	var enabled: bool = not mode_opt.disabled
	if shown_mode == mode_opt.selected and shown_mode_enabled == enabled:
		return
	shown_mode = mode_opt.selected
	shown_mode_enabled = enabled
	for i in mode_buttons.size():
		var button: Button = mode_buttons[i]
		var selected: bool = i == shown_mode
		button.button_pressed = selected
		button.disabled = not enabled
		var normal = self.ui_style(Color("203444") if selected else Color("101B25"), Color("344957") if selected else Color("263541"), 1, 3)
		button.add_theme_stylebox_override("normal", normal)
		button.add_theme_stylebox_override("pressed", normal)
		button.add_theme_stylebox_override("disabled", normal)
		var color = Color.WHITE if selected else Color("8499AC")
		button.add_theme_color_override("font_color", color)
		button.add_theme_color_override("font_pressed_color", color)
		button.add_theme_color_override("font_disabled_color", color)

# The option is the selection source; card clicks emit item_selected just like an OptionButton.
func create_role_picker(option: OptionButton, compact: bool) -> Control:
	var box: BoxContainer = HBoxContainer.new() if compact else VBoxContainer.new()
	box.add_theme_constant_override("separation", 4)
	var picker = {"option": option, "buttons": [], "compact": compact}
	for role in GameSim.ROLES.size():
		var button := Button.new()
		button.toggle_mode = true
		button.focus_mode = Control.FOCUS_ALL
		button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		var content: BoxContainer = VBoxContainer.new() if compact else HBoxContainer.new()
		content.mouse_filter = Control.MOUSE_FILTER_IGNORE
		content.add_theme_constant_override("separation", 7)
		button.add_child(content)
		content.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT, Control.PRESET_MODE_MINSIZE, 4)
		var icon := TextureRect.new()
		icon.mouse_filter = Control.MOUSE_FILTER_IGNORE
		icon.custom_minimum_size = Vector2(30, 30) if not compact else Vector2(28, 28)
		icon.texture = portrait(role)
		icon.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
		icon.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		icon.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		content.add_child(icon)
		var words := VBoxContainer.new()
		words.mouse_filter = Control.MOUSE_FILTER_IGNORE
		words.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		var role_name = self.ui_label(GameSim.ROLES[role], 12)
		role_name.mouse_filter = Control.MOUSE_FILTER_IGNORE
		words.add_child(role_name)
		if compact:
			role_name.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		else:
			var perk = self.ui_label(ROLE_INFO[role][1], 10, Color("9AAEBB"))
			perk.mouse_filter = Control.MOUSE_FILTER_IGNORE
			words.add_child(perk)
		content.add_child(words)
		button.custom_minimum_size.y = 44 if not compact else 68
		button.pressed.connect(func():
			option.select(role)
			option.item_selected.emit(role)
			update_role_pickers()
		)
		box.add_child(button)
		picker.buttons.append(button)
	pickers.append(picker)
	return box

func update_role_pickers() -> void:
	for picker in pickers:
		for i in picker.buttons.size():
			var button: Button = picker.buttons[i]
			var selected: bool = picker.option.selected == i
			button.button_pressed = selected
			button.add_theme_stylebox_override("normal", self.ui_style(Color("2A2118") if selected else Color("152530"), Main.ROLE_COL[i] if selected else Color("2B4552"), 2 if selected else 1, 4))
			button.add_theme_stylebox_override("pressed", self.ui_style(Color("2A2118"), Main.ROLE_COL[i], 2, 4))

func layout_frontend() -> void:
	var vs = main.front.size
	update_role_pickers()
	connection_label.visible = browser_panel.visible
	browser_panel.size = Vector2(minf(856, vs.x - 64), browser_panel.get_combined_minimum_size().y)
	browser_panel.position = Vector2((vs.x - browser_panel.size.x) / 2.0, 62)
	connection_label.position = Vector2(browser_panel.position.x + browser_panel.size.x - connection_label.size.x, 26)
	main.menu_panel.position = Vector2(vs.x - 368, maxf(66, (vs.y - main.menu_panel.size.y) / 2.0 + 4))
	var component9 = main.menu_panel.size
	component9.x = 328
	main.menu_panel.size = component9
	main.lobby_panel.size = Vector2(minf(856, vs.x - 64), main.lobby_panel.get_combined_minimum_size().y)
	main.lobby_panel.position = Vector2((vs.x - main.lobby_panel.size.x) / 2.0, maxf(64, (vs.y - main.lobby_panel.size.y) / 2.0 + 8))

func front_sprite(n, at, scale, col) -> void:
	if not main.spr.has(n):
		return
	var tex = main.spr[n][0]
	main.front.draw_texture_rect(main.pixel(tex), Rect2(at - main.spr[n][1] * scale, tex.get_size() * scale), false, col)

func draw_frontend() -> void:
	var c = main.front
	var vs = c.size
	var w = vs.x
	var h = vs.y
	c.draw_rect(Rect2(Vector2.ZERO, vs), Color("0B1420"))
	# A quiet sea and distant islands, drawn in the same hard-edged language as the sprites.
	c.draw_rect(Rect2(0, h * 0.48, w, h * 0.52), Color("102230"))
	c.draw_colored_polygon(PackedVector2Array([Vector2(0, h * 0.55), Vector2(w * 0.15, h * 0.38), Vector2(w * 0.23, h * 0.5), Vector2(w * 0.4, h * 0.34), Vector2(w * 0.59, h * 0.55)]), Color("152936"))
	for i in 38:
		var x = fmod(i * 139.0 + main.clock * (3 + i % 3), w)
		var y = h * 0.52 + fmod(i * 43.0, h * 0.48)
		c.draw_line(Vector2(x, y), Vector2(x + 12 + i % 5 * 8, y), Color(0.3, 0.5, 0.57, 0.12), 1)
	var moon = Vector2(w * 0.47, h * 0.25)
	c.draw_circle(moon, 38, Color(0.58, 0.72, 0.76, 0.035))
	c.draw_circle(moon, 27, Color("A0B4B8"))
	c.draw_circle(moon + Vector2(10, -7), 25, Color("0B1420"))
	# A small island vignette uses the actual in-game lighthouse and nature art.
	var foot = Vector2(w * 0.32, h * 0.88)
	c.draw_colored_polygon(PackedVector2Array([foot + Vector2(-200, 9), foot + Vector2(-125, -23), foot + Vector2(4, -33), foot + Vector2(130, -12), foot + Vector2(190, 11), foot + Vector2(90, 32), foot + Vector2(-95, 29)]), Color("1A3037"))
	# the lamp sits 7 px below the top of the lighthouse sprite
	var lamp = foot - Vector2(0, (main.prop.lighthouse[1].y - 7) * 2.4) if main.prop.has("lighthouse") else foot + Vector2(0, -159)
	var sweep = sin(main.clock * 0.25) * 30
	c.draw_colored_polygon(PackedVector2Array([lamp, lamp + Vector2(240, -105 + sweep), lamp + Vector2(245, -12 + sweep)]), Color(0.92, 0.72, 0.32, 0.055))
	c.draw_colored_polygon(PackedVector2Array([lamp, lamp + Vector2(-245, -70 - sweep), lamp + Vector2(-245, -8 - sweep)]), Color(0.92, 0.72, 0.32, 0.04))
	self.front_sprite("pine_2", foot + Vector2(-112, -15), 2.4, Color("577276"))
	self.front_sprite("pine_3", foot + Vector2(106, -5), 2.4, Color("52656A"))
	if main.prop.has("lighthouse"):
		var p = main.prop.lighthouse
		var tex = p[0]
		c.draw_texture_rect(main.pixel(tex), Rect2(foot - p[1] * 2.4, tex.get_size() * 2.4), false, Color("B1C0BD"))
	c.draw_circle(lamp, 14, Color(1.0, 0.7, 0.25, 0.05))
	c.draw_circle(lamp, 4, Color("F3CC76"))
	for i in 10:
		var spark = foot + Vector2(sin(i * 7.2 + main.clock * 0.3) * 150, -fmod(i * 29 + main.clock * 9, 150))
		c.draw_rect(Rect2(spark, Vector2(2, 2)), Color(0.85, 0.72, 0.4, 0.18 + 0.12 * sin(main.clock + i)))
	# Masthead and footer frame both connection and crew screens.
	c.draw_rect(Rect2(32, 25, 20, 24), GOLD)
	c.draw_rect(Rect2(40, 29, 4, 13), Color("14212C"))
	c.draw_rect(Rect2(37, 33, 10, 4), Color("14212C"))
	main.text(c, Vector2(62, 36), "HOLD 'TIL DAWN", 15, Color("D6DFDD"), 0, -1, true)
	main.text(c, Vector2(62, 49), "SURVIVAL", 9, Color("6F8A99"))
	if not browser_panel.visible:
		for i in 5:
			c.draw_rect(Rect2(w - 105 + i * 14, 44, 8, 3), GOLD if i == 0 else Color("334955"))
	if main.menu_panel.visible:
		main.text(c, Vector2(40, 160), "HOLD 'TIL", 60, Color("E7E4D8"), 0, -1, true)
		main.text(c, Vector2(40, 240), "DAWN", 76, GOLD, 0, -1, true)

func get_player_name() -> Variant:
	return name_edit.text.strip_edges() if name_edit.text.strip_edges() != "" else "Player"
