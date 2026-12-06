extends Node

var checks: int = 0
var failed: bool = false

func check(ok: bool, label: String) -> void:
	if not ok:
		failed = true
		push_error("FAIL: " + label)
	else:
		checks += 1
		print("ok   " + label)

func press(game: Main, key: int) -> void:
	var event = InputEventKey.new()
	event.pressed = true
	event.keycode = key
	event.physical_keycode = key
	game._unhandled_input(event)

func refresh(game: Main, p) -> void:
	game.local_pos = p.pos
	game.local_tp = p.tp
	game.pending_inputs.clear()
	game.on_snap(game.sim.snapshot())
	# Main normally calls this from _process, which this fixture disables.
	game.inventory.keep_panels_in_reach(game.snap.ps.get(game.my_id))

func _ready() -> void:
	var game = Main.new()
	add_child(game)
	game.set_process(false)
	game.set_physics_process(false)
	game.sim = GameSim.new()
	var s: GameSim = game.sim
	s.add_player(1, "Engineer", 2)
	s.start_match()
	game.my_id = 1
	var p = s.players[1]
	p.pos = GameSim.RADIO_POS + Vector2(0, 24)
	refresh(game, p)
	press(game, KEY_E)
	check(s.radio_builder == null, "E beside a closed radio panel does not start repairs")
	press(game, KEY_C)
	refresh(game, p)
	check(game.craft_open and game.craft_panel.radio_mode, "C beside the radio opens its crafting-style panel")
	check(not game.craft_panel.radio_block(game.snap.ps[1]).is_empty(), "the repair button is disabled with missing components")
	press(game, KEY_E)
	check(s.radio_builder == null, "E cannot repair with missing components")
	press(game, KEY_1)
	check(p.craft_idx < 0, "radio panel number keys cannot trigger workbench recipes")
	game.inventory.keep_panels_in_reach(game.snap.ps[1])
	check(game.craft_open, "the radio panel stays open at its own table")
	press(game, KEY_C)
	check(not game.craft_open, "C closes the radio panel")
	s.set_count(p, GameSim.COMPONENT_IDS[0], 1)
	press(game, KEY_C)
	refresh(game, p)
	check(s.radio_parts_placed == [0, 0, 0] and s.count(p, GameSim.COMPONENT_IDS[0]) == 1 and s.radio_builder == null, "opening C does not auto-install carried parts")
	press(game, KEY_E)
	refresh(game, p)
	check(s.radio_parts_placed == [1, 0, 0] and s.count(p, GameSim.COMPONENT_IDS[0]) == 0 and s.radio_builder == null, "pressing E at radio panel inserts carried parts without starting repair")
	press(game, KEY_C)
	s.set_count(p, GameSim.COMPONENT_IDS[1], 1)
	s.set_count(p, GameSim.COMPONENT_IDS[2], 1)
	press(game, KEY_C)
	refresh(game, p)
	check(s.radio_parts_placed == [1, 0, 0], "remaining carried parts wait for explicit insertion")
	press(game, KEY_E)
	refresh(game, p)
	check(s.radio_parts_placed == [1, 1, 1] and s.count(p, GameSim.COMPONENT_IDS[1]) == 0 and s.count(p, GameSim.COMPONENT_IDS[2]) == 0 and game.craft_panel.radio_block(game.snap.ps[1]) == "", "inserting all three parts enables E repair")
	press(game, KEY_E)
	check(s.radio_builder == 1 and s.radio_build_t == 0 and not p.inter, "one E press starts the five-second job without held interaction")
	for i in range(20):
		s.tick_players(0.1)
	check(not s.radio_built and is_equal_approx(s.radio_build_t, 2), "repair advances automatically while E is released")
	s.action(1, "radio_repair", null)
	check(is_equal_approx(s.radio_build_t, 2), "repeated E cannot accelerate or restart the current job")
	p.pos += Vector2(8, 0)
	s.tick_players(0.1)
	check(s.radio_builder == null and s.radio_build_t == 0 and s.radio_parts_placed == [1, 1, 1], "movement cancels progress and preserves installed components")
	refresh(game, p)
	press(game, KEY_E)
	s.tick_players(0.5)
	p.invuln = 0
	s.hurt(p, 2)
	check(s.radio_builder == null and not s.radio_built, "taking damage interrupts radio repairs")
	refresh(game, p)
	press(game, KEY_E)
	p.atk = true
	s.tick_players(0.1)
	check(s.radio_builder == null, "attacking interrupts radio repairs")
	p.atk = false
	refresh(game, p)
	press(game, KEY_E)
	for i in range(49):
		s.tick_players(0.1)
	check(not s.radio_built, "radio does not complete before five seconds")
	s.tick_players(0.1)
	refresh(game, p)
	check(s.radio_built and s.radio_builder == null, "radio comes online after five seconds without holding E")
	check(game.craft_panel.radio_block(game.snap.ps[1]) == "Radio online", "completed radio disables further repairs")
	press(game, KEY_ESCAPE)
	check(not game.craft_open and not game.pause_menu.paused, "Esc closes the station panel before pausing")
	p.pos = GameSim.WORKBENCH_POS + Vector2(0, 24)
	refresh(game, p)
	press(game, KEY_C)
	check(game.craft_open and not game.craft_panel.radio_mode, "C at the workbench still opens ordinary recipes")
	var panel = game.craft_panel
	var seen: Array = []
	var vs = Vector2(960, 540)
	for category in range(3):
		panel.select_craft_category(category)
		var choices: Array = panel.craft_choices()
		check(not choices.is_empty() and choices.has(panel.craft_sel), "category %d selects a visible recipe" % category)
		for k in range(choices.size()):
			var i: int = choices[k]
			var kind: String = SimInventory.kind_of(GameSim.RECIPES[i][3])
			check(CraftPanelUi.category_of(i) == category and not seen.has(i), "recipe %d appears once in its correct category" % i)
			seen.append(i)
			check(panel.key_of(i) == str(k + 1), "recipe %d shortcut matches its visible position" % i)
			var rect: Rect2 = panel.craft_card(vs, i)
			check(rect.position.y > panel.craft_category_button(vs, category).end.y and rect.end.y < panel.craft_panel_rect(vs).position.y + 330 and rect.end.x < panel.craft_detail(panel.craft_panel_rect(vs)).position.x, "recipe %d fits between the two tabs and bag" % i)
			for other in choices:
				check(other == i or not rect.intersects(panel.craft_card(vs, other)), "recipe %d does not overlap recipe %d" % [i, other])
	check(seen.size() == GameSim.RECIPES.size() and seen.size() == 16, "all 16 recipes are visible across Weapons, Equipment and Armor, independent of unlock level")
	check(game.inventory.item_label(["starter_bow", 1]).contains("INF") and game.inventory.item_label(["starter_bow", 1]).contains("Explosive: 0") and game.inventory.item_label(["bow", 1, 7, 3, 1]).contains("Explosive: 3") and game.inventory.item_label(["bow", 1, 7, 3, 1]).contains("Normal: INF"), "both bows display infinite normals and the actual explosive count")
	check(game.inventory.item_label(["explosive_arrow", 3]).contains("Drag onto any Bow") and panel.craft_desc("explosive_arrow").size() >= 2, "explosive ammo explains bow loading and RMB switching")
	panel.select_craft_category(0)
	p.inv = SimInventory.empty_slots(8)
	p.note = ""
	p.note_t = 0
	s.unlock = 0
	refresh(game, p)
	press(game, KEY_1)
	check(p.craft_idx < 0 and p.note == "", "unaffordable craft shortcut stays disabled without a Need-materials message")
	s.action(1, "craft", 0)
	check(p.craft_idx < 0 and p.note == "", "a stale craft request is rejected silently without spending materials")
	for id in GameSim.RES:
		s.set_count(p, id, 20)
	refresh(game, p)
	press(game, KEY_6)
	check(p.craft_idx < 0 and p.note == "" and s.count(p, "wood") == 20, "locked-day recipe cannot be crafted by its shortcut even with enough materials")
	s.unlock = 0
	refresh(game, p)
	press(game, KEY_1 + panel.craft_choices().find(GameSim.recipe_idx("bow")))
	check(p.craft_idx == GameSim.recipe_idx("bow"), "bow is craftable from day one without titanium")
	s.tick_craft(p, 3)
	check(s.count(p, "bow") == 1 and s.count(p, "wood") == 20 - GameSim.RECIPES[GameSim.recipe_idx("bow")][1].wood and s.count(p, "stone") == 20 - GameSim.RECIPES[GameSim.recipe_idx("bow")][1].stone and s.count(p, "titanium") == 20, "bow charges its recipe cost and zero titanium")
	p.note = ""
	p.note_t = 0
	refresh(game, p)
	game.craft_panel.select_craft_category(1)
	var flask_pos: int = panel.craft_choices().find(GameSim.recipe_idx("healing_flask"))
	press(game, KEY_1 + flask_pos)
	check(p.craft_idx < 0 and p.note == "" and s.count(p, "herb") == 20, "Engineer flask shortcut stays disabled silently despite sufficient materials")
	p.role = 1
	refresh(game, p)
	var flask_stone_before: int = s.count(p, "stone")
	press(game, KEY_1 + flask_pos)
	check(p.craft_idx == GameSim.recipe_idx("healing_flask"), "Healer flask shortcut enables at the unlocked workbench")
	s.tick_craft(p, 3)
	check(s.count(p, "healing_flask") == 1 and s.count(p, "herb") == 20 - GameSim.RECIPES[GameSim.recipe_idx("healing_flask")][1].herb and s.count(p, "stone") == flask_stone_before - 3 and s.count(p, "titanium") == 20, "Healer crafts one flask using herbs and stone, without titanium")
	p.role = 2
	p.inv = SimInventory.empty_slots(8)
	s.set_count(p, "wood", 7)
	s.set_count(p, "stone", 5)
	check(p.inv[0] == null and p.inv[4] == ["wood", 7] and p.inv[5] == ["stone", 5], "raw resources land in the inner bag rather than hotbar slots 1-4")
	refresh(game, p)
	var slots = game.craft_panel.craft_bag_slots(Vector2(960, 540))
	check(slots.size() == 8 and slots[7].end.x < game.craft_panel.craft_detail(game.craft_panel.craft_panel_rect(Vector2(960, 540))).position.x, "craft panel fits all eight bag slots beside the recipe detail")
	game.craft_panel.craft_bag_mouse(Vector2(960, 540), slots[4].get_center(), true)
	game.craft_panel.craft_bag_mouse(Vector2(960, 540), slots[5].get_center(), false)
	check(p.inv[4] == ["stone", 5] and p.inv[5] == ["wood", 7] and game.inventory.drag_from == null, "dragging inside the craft panel reorders actual inventory without losing materials")
	game.craft_panel.craft_bag_mouse(Vector2(960, 540), slots[1].get_center(), true)
	game.craft_panel.craft_bag_mouse(Vector2(960, 540), slots[1].get_center(), false)
	check(p.sel == 1, "clicking an embedded hotbar slot selects it")
	panel.select_craft_category(0)
	p.inv = SimInventory.empty_slots(8)
	s.unlock = 0
	s.set_count(p, "wood", GameSim.RECIPES[GameSim.recipe_idx("hammer")][1].wood)
	s.set_count(p, "stone", GameSim.RECIPES[GameSim.recipe_idx("hammer")][1].stone)
	refresh(game, p)
	press(game, KEY_1)
	check(p.craft_idx == GameSim.recipe_idx("hammer"), "first Weapons shortcut starts the day-one hammer recipe")
	s.tick_craft(p, 3)
	check(s.count(p, "hammer") == 1 and s.count(p, "wood") == 0 and s.count(p, "stone") == 0, "hammer crafts in three seconds for its recipe cost")
	panel.select_craft_category(1)
	p.inv = SimInventory.empty_slots(8)
	s.set_count(p, "wood", GameSim.RECIPES[GameSim.recipe_idx("chest_key")][1].wood)
	s.set_count(p, "stone", GameSim.RECIPES[GameSim.recipe_idx("chest_key")][1].stone)
	refresh(game, p)
	var key_pos: int = panel.craft_choices().find(GameSim.recipe_idx("chest_key"))
	press(game, KEY_1 + key_pos)
	check(p.craft_idx == GameSim.recipe_idx("chest_key"), "Equipment chest key shortcut starts the chest key recipe")
	s.tick_craft(p, 3)
	# X close button closes workbench, radio, and bag/storage panels cleanly
	check(panel.craft_close_button(vs).has_area(), "craft panel exposes an X close button")
	panel.close_craft()
	check(not game.craft_open, "closing craft panel via X clears craft_open")
	p.pos = GameSim.RADIO_POS + Vector2(0, 24)
	refresh(game, p)
	press(game, KEY_C)
	check(game.craft_open and panel.radio_mode and panel.craft_close_button(vs).has_area(), "radio panel exposes an X close button")
	p.pos = Vector2(0, 300)
	refresh(game, p)
	check(not game.craft_open, "walking away closes the radio panel")
	s.radio_built = false
	s.radio_parts_placed = [0, 0, 0]
	s.action(1, "radio_open", null)
	s.action(1, "radio_repair", null)
	check(s.radio_parts_placed == [0, 0, 0] and s.radio_builder == null, "remote requests cannot install parts or start repairs")
	s.k = 1
	s.dawn()
	check(s.snapshot().msg == "", "dawn uses the clock instead of a duplicate phase banner")
	SimPhases.dusk(s)
	check(s.snapshot().msg == "", "dusk does not add phase chatter")
	s.night()
	s.night_spawned = s.night_quota
	s.enemies.clear()
	s.check_end(0.05)
	check(s.phase == "day" and s.k == 2 and s.snapshot().msg == "", "clearing a night still advances dawn without Dawn comes early text")
	check_inventory_upgrades(game, p)
	game.rivers.build_river_looks()
	for r in game.rivers.river_looks:
		var points = r.water_mesh.points
		var colors = r.water_mesh.colors
		var transparent_caps: bool = true
		for i in range(5):
			transparent_caps = transparent_caps and colors[i].a == 0 and colors[colors.size() - 1 - i].a == 0
		check(transparent_caps, "both sea endpoints fade fully before the river mesh ends")
		var transition_samples: int = 0
		var dry_land_clear: bool = true
		for i in range(points.size()):
			if colors[i].a > 0 and colors[i].a < 1:
				transition_samples += 1
			if IslandMap.depth(points[i]) > 0 and IslandMap.river_dist(points[i]) > IslandMap.RIVER_HALF + 8:
				dry_land_clear = dry_land_clear and colors[i].a < 0.01
		check(transition_samples > 10 and dry_land_clear, "estuary water blends into the sea without widening the walkable land channel")
	game.queue_free()
	await get_tree().process_frame
	print("RADIO PANEL FAILED" if failed else "RADIO PANEL ALL OK: %d checks" % checks)
	get_tree().quit(1 if failed else 0)

func check_inventory_upgrades(game: Main, p) -> void:
	var s: GameSim = game.sim
	var panel = game.craft_panel
	s.phase = "day"
	s.unlock = 0
	p.pos = GameSim.WORKBENCH_POS + Vector2(0, 24)
	p.role = 2
	p.inv = SimInventory.empty_slots(8)
	p.bag_tier = 0
	p.inv[0] = ["bandage", 3]
	for res in GameSim.RES:
		s.set_count(p, res, 20)
	var cargo_idx: int = GameSim.recipe_idx("cargo_frame")
	s.craft(p, cargo_idx)
	s.tick_craft(p, 3)
	check(p.bag_tier == 1 and p.inv.size() == 12, "cargo frame expands inventory from eight to twelve slots")
	check(p.inv[0] == ["bandage", 3] and s.count(p, "cargo_frame") == 0, "cargo frame equips without losing items or consuming a slot")
	check(GameSim.BAG_ITEMS == ["", "cargo_frame"] and GameSim.ITEMS.keys().filter(func(id): return SimInventory.kind_of(id) == "bag").size() == 1, "exactly one bag upgrade (cargo_frame) exists in the item catalog")
	check(not s.can_craft(p, cargo_idx, false), "equipped cargo frame cannot be crafted repeatedly")
	var contents: Array = p.inv.duplicate(true)
	SimInventory.equip_bag(p, "cargo_frame")
	check(p.inv.size() == 12 and p.inv == contents, "equipping the cargo frame twice adds no slots and changes no items")
	# Hotbar priority check: weapons/equipment prefer 1-4, raw resources prefer inner bag 5+.
	p.inv = SimInventory.empty_slots(12)
	s.add_item(p, "wood", 5)
	s.add_item(p, "stone", 4)
	s.add_item(p, "herb", 3)
	s.add_item(p, "titanium", 2)
	check(p.inv[0] == null and p.inv[1] == null and p.inv[2] == null and p.inv[3] == null and p.inv[4] == ["wood", 5] and p.inv[5] == ["stone", 4] and p.inv[6] == ["herb", 3] and p.inv[7] == ["titanium", 2], "farming wood, stone, herb, titanium routes them into the inner bag")
	s.add_item(p, "stone_spear", 1)
	s.add_item(p, "bandage", 2)
	s.add_item(p, "chest_key", 1)
	check(p.inv[0] == ["stone_spear", 1] and p.inv[1] == ["bandage", 2] and p.inv[2] == ["chest_key", 1], "weapons and equipment fill hotbar slots 1-4 first")
	refresh(game, p)
	var slots: Array = panel.craft_bag_slots(Vector2(960, 540))
	check(slots.size() == 12 and slots[-1].end.y < panel.craft_panel_rect(Vector2(960, 540)).end.y, "craft panel fits all twelve backpack slots")
	game.inventory.bag_open = true
	var bag_slots: Array = game.inventory.bag_slots(Vector2(960, 540), game.snap.ps[1])
	check(bag_slots.filter(func(slot): return slot[0] == "inv").size() == 12, "Tab bag shows all twelve slots")
	game.inventory.bag_open = false
	p.inv[11] = ["herb", 1]
	p.inv[10] = null
	s.move_slot(p, ["inv", 11, "inv", 10])
	check(p.inv[10] == ["herb", 1] and p.inv[11] == null, "the last expanded slot supports actual transfers")
	p.inv = SimInventory.empty_slots(12)
	p.inv[0] = ["bow", 1, 12, 0, 0]
	p.inv[1] = ["arrow", 20]
	s.move_slot(p, ["inv", 1, "inv", 0])
	check(SimInventory.loaded(p.inv[0]) == 32 and p.inv[1] == null, "crafted bow loads unlimited normal arrows without a 30 cap")
	p.inv[1] = ["explosive_arrow", 12]
	s.move_slot(p, ["inv", 1, "inv", 0])
	p.inv[1] = ["explosive_arrow", 8]
	s.move_slot(p, ["inv", 1, "inv", 0])
	check(SimInventory.loaded_explosive(p.inv[0]) == 20 and p.inv[1] == null, "crafted bow loads unlimited explosive arrows beyond old 12 cap")
	p.sel = 0
	p.weapon = "bow"
	p.atk_cd = 0
	s.action(1, "toggle_bow_ammo", 0)
	check(SimInventory.bow_mode(p.inv[0]) == 0, "RMB toggles crafted bow to normal arrows")
	s.attack(p)
	check(SimInventory.loaded(p.inv[0]) == 32 and SimInventory.loaded_explosive(p.inv[0]) == 20, "normal shots are infinite and preserve loaded explosives")
	p.inv[0] = ["starter_bow", 1]
	p.inv[1] = ["arrow", 2]
	s.move_slot(p, ["inv", 1, "inv", 0])
	check(p.inv[0] == ["starter_bow", 1] and p.inv[1] == ["arrow", 2], "Scout starter bow never accepts or swaps with normal arrows")
	p.weapon = "starter_bow"
	p.atk_cd = 0
	s.attack(p)
	check(p.inv[1] == ["arrow", 2], "Scout infinite bow does not consume normal arrows")
	# Drop quantity prompt: opens for stacks > 1, drops exact typed quantity, skips bows with loaded arrows
	p.inv[2] = ["wood", 20]
	p.inv[3] = SimInventory.bow_slot(10, 5, 1, "bow")
	s.drops.clear()
	refresh(game, p)
	game.inventory.request_drop_slot(2)
	check(game.inventory.drop_prompt_open and game.inventory.drop_prompt_max == 20, "dropping a stack of 20 wood opens the quantity prompt")
	var k1 := InputEventKey.new()
	k1.pressed = true
	k1.keycode = KEY_1
	game.inventory.drop_prompt_key(k1)
	var k0 := InputEventKey.new()
	k0.pressed = true
	k0.keycode = KEY_0
	game.inventory.drop_prompt_key(k0)
	var kent := InputEventKey.new()
	kent.pressed = true
	kent.keycode = KEY_ENTER
	game.inventory.drop_prompt_key(kent)
	check(not game.inventory.drop_prompt_open and p.inv[2] == ["wood", 10] and s.drops.any(func(d): return d.item == "wood" and int(d.n) == 10), "typing 10 + Enter drops exactly 10 wood and keeps 10 in bag")
	s.drops.clear()
	refresh(game, p)
	game.inventory.request_drop_slot(3)
	check(not game.inventory.drop_prompt_open and p.inv[3] == null and s.drops.size() == 3, "dropping a loaded bow bypasses quantity prompt and drops whole bow + all arrows")
	var result_screen: ResultScreen = game.hud.get_node("ResultScreen")
	result_screen.visible = true
	result_screen.active = true
	result_screen.elapsed = ResultScreen.SKIP_UNLOCK_TIME
	result_screen.get_node("Box").visible = false
	var result_click := InputEventMouseButton.new()
	result_click.button_index = MOUSE_BUTTON_LEFT
	result_click.pressed = true
	result_click.position = Vector2(10, 10)
	get_viewport().push_input(result_click)
	check(result_screen.elapsed >= result_screen.stats_shown_at, "clicking the result backdrop skips the intro")
	result_screen.visible = false
	check(is_equal_approx(ResultScreen.INTRO_DURATION, 4.0), "Victory/Defeat intro animation is extended by +1s to 4.0s")
	check(ResultScreen.short_cause(true, "Helicopter landed at pad A") == "Helicopter landed at pad A" and ResultScreen.short_cause(false, "Team wiped") == "Team wiped" and ResultScreen.short_cause(true, "") == "Rescue complete" and ResultScreen.short_cause(false, "") == "Beacon lost", "ResultScreen formats short English win/loss reasons for stats panel")
	game.craft_open = false
	refresh(game, p)
	for slot in range(4):
		var centre := Vector2((960 - 188) / 2.0 + slot * 48 + 22, 540 - 32)
		check(game.inventory.begin_hotbar_selection(Vector2(960, 540), centre) and p.sel == slot, "clicking hotbar slot %d selects it" % (slot + 1))
		check(not game.inventory.filter_primary_attack(true), "holding a hotbar click cannot attack or use an item")
		game.inventory.filter_primary_attack(false)
		check(game.inventory.filter_primary_attack(true), "a fresh world click can attack after releasing the hotbar")
	game.craft_open = true
	check(not game.inventory.begin_hotbar_selection(Vector2(960, 540), Vector2(408, 508)), "craft panel captures clicks before the world hotbar")
	game.craft_open = false
	p.pos = Vector2(0, 640)
	for phase_ in ["day", "dusk", "night"]:
		for role in range(3):
			s.phase = phase_
			p.role = role
			p.inv = SimInventory.empty_slots(12)
			s.set_count(p, "herb", GameSim.RECIPES[GameSim.recipe_idx("revive")][1].herb)
			s.set_count(p, "titanium", GameSim.RECIPES[GameSim.recipe_idx("revive")][1].titanium)
			refresh(game, p)
			press(game, KEY_C)
			check(not game.craft_open, "C outside base does not open crafting for %s during %s" % [GameSim.ROLES[role], phase_])
			check(panel.craft_block(game.snap.ps[1], GameSim.recipe_idx("revive")) == "Move to workbench" and not s.can_craft(p, GameSim.recipe_idx("revive"), false) and not s.can_craft(p, GameSim.recipe_idx("cargo_frame"), false), "crafting outside base is blocked for all recipes")
			s.craft(p, GameSim.recipe_idx("revive"))
			s.tick_craft(p, 3)
			check(s.count(p, "revive") == 0 and s.count(p, "herb") == GameSim.RECIPES[GameSim.recipe_idx("revive")][1].herb, "no craft completes outside base")
	# Standing right at workbench allows crafting Revival kit, and Tab cannot open simultaneously with C.
	s.phase = "day"
	p.pos = GameSim.WORKBENCH_POS + Vector2(0, 24)
	refresh(game, p)
	press(game, KEY_C)
	check(game.craft_open and not panel.radio_mode and not panel.field_mode, "C right beside workbench opens workbench panel")
	press(game, KEY_TAB)
	check(game.craft_open and not game.inventory.bag_open, "Tab cannot open while workbench C panel is open")
	press(game, KEY_C)
	check(not game.craft_open, "C closes workbench panel")
	# Standing right beside storage shows the 40-slot shared storage and blocks C while open.
	p.pos = GameSim.STORAGE_POS + Vector2(0, 24)
	refresh(game, p)
	press(game, KEY_TAB)
	check(game.inventory.bag_open and game.inventory.bag_at_chest and game.inventory.bag_slots(Vector2(960, 540), game.snap.ps[1]).size() == p.inv.size() + GameSim.STORAGE_SLOTS, "Tab right beside storage opens the 40-slot shared storage")
	check(game.inventory.bag_close_button(Vector2(960, 540), game.snap.ps[1]).has_area(), "shared storage panel exposes an X close button")
	press(game, KEY_C)
	check(not game.craft_open and game.inventory.bag_open, "C cannot open while Tab bag/storage panel is open")
	game.inventory.close_bag()
	check(not game.inventory.bag_open and not game.inventory.bag_at_chest, "closing shared storage via X closes the panel")
	# Looting a radio component from a chest announces count and name without "(bring to radio)"
	if not s.exploration_chests.is_empty():
		var rc = s.exploration_chests[0]
		rc.opened = true
		rc.slots[0] = [GameSim.COMPONENT_IDS[0], 1]
		p.pos = rc.pos + Vector2(12, 0)
		s.move_slot(p, ["chest:" + str(rc.id), 0, "inv", 4])
		check(s.msg.contains(GameSim.SUPPLY_NAMES[0]) and not s.msg.contains("bring to radio"), "looting radio component omits (bring to radio) text")
	# Standing in the middle of the base (too far from both workbench and storage) blocks C and hides shared storage.
	p.pos = Vector2.ZERO
	refresh(game, p)
	press(game, KEY_C)
	check(not game.craft_open, "C in centre of base is blocked when not close to workbench or radio")
	press(game, KEY_TAB)
	check(game.inventory.bag_open and not game.inventory.bag_at_chest and game.inventory.bag_slots(Vector2(960, 540), game.snap.ps[1]).size() == p.inv.size(), "Tab away from storage shows personal bag only without 40-slot chest")
	press(game, KEY_TAB)
	s.craft(p, GameSim.recipe_idx("revive"))
	SimPlayers.reset_player(s, p)
	check(p.bag_tier == 0 and p.inv.size() == 8, "new player reset restores the starting eight-slot bag")
