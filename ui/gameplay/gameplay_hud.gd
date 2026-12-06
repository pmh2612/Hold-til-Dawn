class_name GameplayHudUi
extends RefCounted

# Part of Main (main.gd); in the C# version this was ui/gameplay/Main.GameplayHud.cs.

# constants shared with Main
const GOLD = Main.GOLD
const T = Main.T

var main: Main
var help_open: bool = false
var keyboard_help: KeyboardHelpUi
var heal_aiming: bool = false
# Keep a held E from starting farming/revival after confirming or cancelling a throw.
var heal_interact_held: bool = false

func _init(host: Main) -> void:
	main = host
	keyboard_help = KeyboardHelpUi.new(host)

# Owner: Pham Minh Hieu. Gameplay widgets and keys plugged into the HUD shell of Main.cs:
# context hints and gameplay key bindings.

# Context hint above the hotbar: towers, gathering, door repair and night entry.
# Returns the line plus two facts for drawing it: whether it is a drop hint and whether a harvestable node is near.
func interaction_hint(me, ph) -> Dictionary:
	var drop_hint = false
	var gathering_hint = false
	# The server writes "{build}" style tokens; they become this player's keys here.
	var hint: String = me[16]
	for job in main.snap.get("construction", []):
		if job[2] == main.my_id:
			hint = "Building %.0f%%" % [float(job[1]) * 100]
	if hint == "" and main.build_menu.local_note_t > 0:
		hint = main.build_menu.local_note
	# a downed teammate, or a dead one (with a Revival kit in the bag)
	if hint == "" and me[5] == 0:
		for qid in main.snap.ps:
			var q = main.snap.ps[qid]
			if qid == main.my_id or q[5] == 0 or main.local_pos.distance_to(Vector2(main.shown_p.get(qid, q[2]))) > 1.5 * T:
				continue
			if q[5] == 1:
				hint = "{interact}: revive"
			else:
				hint = "{interact}: revive (kit)" if InventoryUi.carried(me, "revive") > 0 else "Need revival kit"
			break
	# standing at the base furniture
	if hint == "" and me[5] == 0:
		if main.inventory.in_base_local(me) and SimWorld.near_radio(Vector2(main.local_pos)):
			hint = "{craft}: radio (insert parts)" if not main.craft_panel.radio_carried_unplaced(me).is_empty() else "{craft}: radio"
		elif main.inventory.at_bench_local(me):
			hint = "{craft}: craft"
		elif main.inventory.at_storage_local(me):
			hint = "{bag}: storage"
	if hint == "" and me[1] == 2 and me[5] == 0:
		if (me[19] or SimWorld.inside_base(main.local_pos)) and Vector2(main.local_pos).length() <= 2.4 * T and float(main.snap.get("base", GameSim.BASE_HP)) < float(GameSim.BASE_HP):
			hint = "{interact} / Kit: repair base (+100 HP)" if InventoryUi.carried(me, "repair_kit") > 0 else "Need repair kit"
	if hint == "" and me[1] == 2 and me[5] == 0 and not me[19]:
		var tws = main.snap.get("tw", [])
		for tw in tws:
			if main.local_pos.distance_to(tw[1]) <= 1.5 * T:
				var tcap: float = float(GameSim.TOWER_HP * (0.3 if tw[3] else 1.0))
				if tw[2] < tcap:
					hint = "Tower %d/%d  |  %s" % [tw[2], tcap, "{interact} / Kit: repair (+100 HP)" if InventoryUi.carried(me, "repair_kit") > 0 else "Need repair kit"]
				else:
					hint = "Tower %d/%d" % [tw[2], tcap]
				break
		if hint == "" and main.free_tower_here():
			hint = "{build}: tower"
	if hint == "" and me[5] == 0:
		var best_drop = null
		var best_d: float = SimInventory.PICKUP_REACH
		for d in main.snap.get("drops", []):
			var is_player_drop: bool = float(d[3]) < 0.0
			if not is_player_drop and SimWorld.inside_base(main.local_pos):
				continue
			var dist: float = main.local_pos.distance_to(Vector2(d[0]))
			if dist <= best_d:
				best_d = dist
				best_drop = d
		if best_drop != null:
			var label: String = SimInventory.item_name(best_drop[1])
			hint = "{pickup}: pick up %s x%d" % [label, int(best_drop[2])] if int(best_drop[2]) > 1 else "{pickup}: pick up %s" % [label]
			drop_hint = true
	if hint == "" and ph in ["day", "dusk"] and me[5] == 0:
		for nd in main.snap.get("nodes", []):
			if nd[2] > 0 and main.local_pos.distance_to(nd[1]) <= 1.5 * T:
				gathering_hint = true
				break
	if hint == "" and ph in ["day", "dusk", "night"] and me[1] == 2 and me[5] == 0 and not me[19] and not SimWorld.inside_base(main.local_pos):
		for i in 3:
			if main.local_pos.distance_to(GameSim.DOOR_POS[i]) > 1.5 * T:
				continue
			var dn = GameSim.DOOR_NAMES[i]
			var cap: float = float(GameSim.DOOR_HP * (0.3 if main.snap.broken[i] else 1.0))
			var dur: float = float(main.snap.doors[i])
			if dur >= cap:
				hint = ""
			elif main.snap.broken[i] and main.snap.inside_en:
				hint = "Enemies inside"
			elif InventoryUi.carried(me, "repair_kit") <= 0:
				hint = "Need repair kit"
			elif main.snap.dpause[i]:
				hint = "Interrupted!"
			else:
				hint = "{interact} / Kit: repair door %s (+100 HP)" % [dn]
			if ph == "night" and dur > 0:
				hint += "{enter_door}: enter" if hint == "" else "  |  {enter_door}: enter"
			break
	if hint == "" and ph == "night" and me[1] == 2 and me[5] == 0:
		if me[19]:
			hint = "{enter_door}: leave at door"
		else:
			for i in 3:
				if main.snap.doors[i] > 0 and main.local_pos.distance_to(GameSim.DOOR_POS[i]) <= 2.0 * T:
					hint = "{enter_door}: enter"
	return {"text": KeyBindings.get_current().fill(hint), "drop": drop_hint, "gather": gathering_hint}

func draw_interaction_hint(c, vs, me, ph) -> void:
	if help_open:
		return
	var out: Dictionary = interaction_hint(me, ph)
	var hint: String = out.text
	if hint != "":
		if out.drop or (not out.gather and me[22] != "gather"):
			var at := Vector2(0, vs.y - 74)
			c.draw_string_outline(main.font_ui, at, hint, HORIZONTAL_ALIGNMENT_CENTER, vs.x, 13, 3, Color.BLACK)
			c.draw_string(main.font_ui, at, hint, HORIZONTAL_ALIGNMENT_CENTER, vs.x, 13, GOLD if out.drop else Color("FF4C42"))

# Gameplay keys (F3 and zoom stay in Main.cs). Each key sends one action string to GameSim.Action.
func gameplay_key(code) -> void:
	var action: StringName = main.bindings.action_of(code)
	if help_open and action != &"help":
		return
	if action == &"interact":
		if main.craft_open and main.craft_panel.radio_mode:
			main.craft_panel.repair_radio()
		elif heal_aiming:
			heal_aiming = false
			heal_interact_held = true
		elif can_aim_heal() and not main.inventory.ui_captures_mouse() and not has_interact_target():
			heal_aiming = true
			heal_interact_held = true
		elif not main.inventory.ui_captures_mouse():
			main.act("interact_tap")
		return
	if action == &"help":
		help_open = not help_open
		if help_open:
			main.build_menu.close_build()
			main.inventory.bag_open = false
			main.craft_open = false
			main.minimap.map_big = false
	elif action == &"bandage":
		main.act("bandage")
	elif action == &"build":
		main.build_menu.toggle_build()
	elif action == &"vote":
		main.act("vote")
	elif action == &"pickup":
		main.act("pickup")
	elif action == &"map":
		main.minimap.toggle_map()
	elif action == &"craft":
		if main.craft_open:
			main.craft_open = false
			main.craft_panel.radio_mode = false
			main.craft_panel.field_mode = false
			main.inventory.drag_from = null
			return
		# Never allow opening C while Tab (bag/storage) is already open.
		if main.inventory.bag_open:
			return
		var me = main.snap.ps.get(main.my_id)
		if me == null or int(me[5]) != 0:
			return
		var at_radio: bool = main.inventory.in_base_local(me) and SimWorld.near_radio(Vector2(main.local_pos))
		var at_bench: bool = main.inventory.at_bench_local(me)
		if not at_radio and not at_bench:
			main.build_menu.note("Stand close to workbench")
			return
		main.craft_panel.radio_mode = at_radio
		main.craft_panel.field_mode = false
		if at_radio:
			main.act("radio_open")
		main.craft_open = true
		main.build_menu.close_build()
		main.minimap.map_big = false
		main.craft_panel.select_craft_category(main.craft_panel.craft_category)
		main.inventory.bag_open = false
		main.exploration_chests.bag_exploration_chest = -1
		main.inventory.drag_from = null
	elif action == &"bag":
		# Never allow opening Tab while C (workbench/radio) is already open.
		if main.craft_open:
			return
		# the bag opens anywhere; the 40-slot shared storage only appears when standing right next to the chest
		main.inventory.bag_open = not main.inventory.bag_open
		main.exploration_chests.bag_exploration_chest = -1
		if main.inventory.bag_open:
			for chest in main.supplies.supply_rows():
				if chest[4] and Vector2(main.local_pos).distance_squared_to(Vector2(chest[1])) <= GameSim.CHEST_REACH * GameSim.CHEST_REACH:
					main.act("open_chest", int(chest[0]))
					break
		main.inventory.bag_at_chest = main.inventory.bag_open and main.inventory.at_storage_local(main.snap.ps.get(main.my_id))
		main.inventory.drag_from = null
	elif code == 4194340 and OS.is_debug_build():
		main.act("skip")
	else:
		var n: int = int(code - 49)
		if code == 48:
			n = 9
		if main.craft_open:
			if main.craft_panel.radio_mode:
				return
			# a number key shows that recipe and crafts it at once (ui/gameplay/craft_panel.gd)
			var choices = main.craft_panel.craft_choices()
			if n >= 0 and n < choices.size():
				main.craft_panel.craft_sel = choices[n]
				var me = main.snap.ps.get(main.my_id)
				if main.craft_panel.craft_block(me, main.craft_panel.craft_sel) == "":
					main.act("craft", main.craft_panel.craft_sel)
		elif n >= 0 and n < GameSim.HOTBAR:
			main.act("select", n)

# Mouse wheel picks the hotbar slot (MEC-09).
func hotbar_wheel(step: int) -> void:
	var me = main.snap.ps.get(main.my_id)
	if me != null:
		main.act("select", (int(me[25]) + step + GameSim.HOTBAR) % GameSim.HOTBAR)

func gameplay_right_click() -> void:
	if heal_aiming:
		heal_aiming = false
		return
	if main.inventory.ui_captures_mouse():
		return
	var me = main.snap.ps.get(main.my_id)
	var slot = null if me == null else me[7][int(me[25])]
	if slot != null and SimInventory.is_any_bow(slot):
		main.act("toggle_bow_ammo", int(me[25]))
		return
	if can_aim_heal():
		heal_aiming = true
		return
	var use: bool = slot != null and SimTacticalItems.is_tactical_use(Cs.s(slot[0]))
	main.act("use_item" if use else "use_healing_flask", main.get_global_mouse_position())

func can_aim_heal() -> bool:
	var me = main.snap.get("ps", {}).get(main.my_id)
	return me != null and int(me[1]) == 1 and int(me[5]) == 0 and not me[19] and int(me[26]) < 0 and InventoryUi.carried(me, "healing_flask") > 0 and main.snap.get("ph", "") in ["day", "dusk", "night"]

func has_interact_target() -> bool:
	# Use the replicated world, so the same E priority works in solo and hosted matches.
	var me = main.snap.get("ps", {}).get(main.my_id)
	if me == null:
		return false
	for id in main.snap.ps:
		var ally = main.snap.ps[id]
		if id != main.my_id and int(ally[5]) in [1, 2] and main.local_pos.distance_squared_to(Vector2(ally[2])) <= pow(1.5 * T, 2) and interaction_line_clear(Vector2(ally[2])):
			return true
	for chest in main.snap.get("sup", []):
		if main.local_pos.distance_squared_to(Vector2(chest[1])) <= GameSim.CHEST_REACH * GameSim.CHEST_REACH and interaction_line_clear(Vector2(chest[1])):
			return true
	for node in main.snap.get("nodes", []):
		if int(node[2]) > 0 and main.local_pos.distance_squared_to(Vector2(node[1])) <= pow(1.5 * T, 2) and interaction_line_clear(Vector2(node[1]), Vector2(node[1])):
			return true
	return false

func interaction_line_clear(at: Vector2, ignore: Vector2 = Vector2.INF) -> bool:
	if main.geometry.first_hit(main.local_pos, at, 0.0, true, ignore) != INF:
		return false
	for wall in SimWorld.wall_rects(SimWorld.open_mask(main.doors_open())):
		if WorldGeometry.segment_box(main.local_pos, at, wall) < INF:
			return false
	return true

func update_heal_aim() -> void:
	if not main.bindings.held(&"interact"):
		heal_interact_held = false
	if heal_aiming and (not can_aim_heal() or main.inventory.ui_captures_mouse() or main.snap.get("room", {}).get("state", "playing") != "playing"):
		heal_aiming = false

func heal_aim_point() -> Vector2:
	return main.local_pos + (main.get_global_mouse_position() - main.local_pos).limit_length(5.5 * T)

func heal_aim_mouse(ev: InputEventMouseButton) -> bool:
	if not heal_aiming or not ev.pressed:
		return false
	if ev.button_index == MOUSE_BUTTON_RIGHT:
		heal_aiming = false
		return true
	if ev.button_index != MOUSE_BUTTON_LEFT:
		return false
	if can_aim_heal():
		main.act("use_healing_flask", heal_aim_point())
	heal_aiming = false
	main.panel_click_held = true
	return true

func draw_heal_aim() -> void:
	if not heal_aiming:
		return
	var at: Vector2 = heal_aim_point()
	var valid: bool = IslandMap.on_land(at, 8.0) and main.geometry.navigation_segment_clear(main.local_pos, at, 0.0, SimWorld.wall_rects(SimWorld.open_mask(main.doors_open())), Vector2.INF)
	var col := Color("7FD38A") if valid else Color("FF4C42")
	main.draw_circle(at, SimTacticalItems.HEAL_RADIUS, Color(col, 0.14))
	main.draw_arc(at, SimTacticalItems.HEAL_RADIUS, 0, TAU, 48, col, 1.5)
	main.draw_dashed_line(main.local_pos - Vector2(0, Main.LIFT), at, Color(col, 0.65), 1.0, 6.0)
	main.inventory.draw_item_icon(main, "healing_flask", at - Vector2(0, 10), 1.0)

func draw_controls(c, vs: Vector2, _me) -> void:
	if help_open:
		keyboard_help.draw_guide(c, vs)
