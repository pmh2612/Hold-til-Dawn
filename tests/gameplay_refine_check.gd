extends Node

var checks: int = 0
var failed: bool = false

# Fix the cursor in world space while exercising the actual Main mouse/input path.
class PlacementMenu extends BuildMenuUi:
	var spot: Vector2
	func _init(host: Main, target: Vector2) -> void:
		super(host)
		spot = target
	func build_spot() -> Vector2:
		return spot

func check(ok: bool, label: String) -> void:
	if not ok:
		failed = true
		push_error("FAIL: " + label)
		get_tree().quit(1)
		return
	checks += 1
	print("ok   " + label)

func _ready() -> void:
	var s = GameSim.new()
	s.add_player(1, "Engineer", 2)
	s.add_player(2, "Healer", 1)
	s.start_match()
	var p = s.players[1]
	var q = s.players[2]
	SimPhases.dusk(s)
	check(s.towers.all(func(tw): return tw == null), "dusk never builds a tower automatically")
	s.phase = "day"
	s.nodes.clear()
	s.enemies.clear()
	s.world.rebuild([], s.towers, [])
	p.pos = s.free_tower_spot(0) + Vector2(0, 80)
	q.pos = GameSim.HALF * -0.5
	var at = s.free_tower_spot(0)
	s.action(1, "build", ["tower", at, false])
	check(s.construction.is_empty() and s.towers.all(func(tw): return tw == null), "tower placement is rejected without 10 wood and 5 titanium")
	s.set_count(p, "wood", 10)
	s.set_count(p, "titanium", 5)
	s.action(1, "build", ["tower", at, false])
	check(s.construction.size() == 1 and s.towers.all(func(tw): return tw == null), "confirming a position starts the six-second channel without an instant tower")
	s.tick_tower_construction(p, 6.1)
	check(s.towers[0] != null and s.count(p, "wood") == 0 and s.count(p, "titanium") == 0, "manual construction completes the tower and consumes 10 wood + 5 titanium")
	s.set_count(p, "wood", 20)
	s.set_count(p, "stone", 20)
	for kind in ["wood", "stone"]:
		s.action(1, "build", [kind, p.pos + Vector2(0, 100), false])
	check(s.built_walls.is_empty() and s.count(p, "wood") == 20 and s.count(p, "stone") == 20, "wall building is rejected without spending materials")

	# A nearly expired downed player is inserted first: pausing must not depend on dictionary order.
	p.pos = Vector2(0, -30 * GameSim.T)
	q.pos = p.pos + Vector2(24, 0)
	p.state = 1
	p.bleed = 0.25
	q.inter = true
	for i in range(20):
		s.tick_players(0.1)
	check(p.state == 1 and is_equal_approx(p.bleed, 0.25) and q.revive_p > 0, "reviving pauses even a nearly exhausted bleed timer")
	q.inter = false
	s.tick_players(0.1)
	check(p.bleed < 0.25 and is_zero_approx(q.revive_p), "release resumes bleeding and clears rescue progress")
	q.inter = true
	q.pos += Vector2(300, 0)
	s.tick_players(0.1)
	check(p.bleed < 0.15, "out-of-range helpers cannot freeze bleeding")
	p.bleed = 0.25
	q.pos = p.pos + Vector2(24, 0)
	q.atk = true
	s.tick_players(0.1)
	check(p.bleed < 0.25, "attacking does not count as rescuing")
	q.atk = false
	p.bleed = 0.25
	for i in range(105):
		s.tick_players(0.1)
	check(p.state == 0 and p.hp > 0, "a healer can complete rescue with less than a second of bleed remaining")

	var game = Main.new()
	add_child(game)
	game.set_process(false)
	game.set_physics_process(false)
	game.snap = s.snapshot()
	game.my_id = 1
	game.local_pos = p.pos
	check(not game.build_menu.build_open, "tower preview starts hidden")
	game.gameplay_hud.gameplay_key(KEY_T)
	check(game.build_menu.build_open and game.build_menu.build_kind == "tower", "T opens tower placement without issuing a build")
	var cancel = InputEventMouseButton.new()
	cancel.button_index = MOUSE_BUTTON_RIGHT
	cancel.pressed = true
	game.build_menu.build_mouse(cancel)
	check(not game.build_menu.build_open, "right click cancels placement completely")
	game.snap.ps[1][1] = 1
	game.gameplay_hud.gameplay_key(KEY_T)
	check(not game.build_menu.build_open, "healers cannot open tower placement")
	game.gameplay_hud.gameplay_key(KEY_H)
	check(game.gameplay_hud.help_open and game.inventory.ui_captures_mouse(), "H shows controls and blocks world clicks")
	game.pause_menu.escape_key()
	check(not game.gameplay_hud.help_open and not game.pause_menu.paused, "Esc closes instructions before pausing")
	game.snap.ph = "night"
	check(Main.night_sight_radius(1) == 5 * GameSim.T and Main.night_sight_radius(0) > Main.night_sight_radius(2), "healer / engineer sight grows to five tiles; Scout keeps an advantage")
	check(game.enemy_visible_at(p.pos + Vector2(4.9 * GameSim.T, 0)), "nearby enemies are visible to non-Scouts")
	check(not game.enemy_visible_at(p.pos + Vector2(7.0 * GameSim.T, 0)), "distant enemies remain hidden outside night sight")
	for role in range(3):
		game.snap.ps[1][1] = role
		check(game.enemy_visible_at(p.pos + Vector2(20 * GameSim.T, 0), GameSim.BOSS), "%s sees bosses beyond personal night sight" % GameSim.ROLES[role])
		check(not game.enemy_visible_at(p.pos + Vector2(20 * GameSim.T, 0), GameSim.GRUNT), "%s still needs light to see distant ordinary enemies" % GameSim.ROLES[role])
	game.snap.ps[1][1] = p.role
	game.snap.ph = "day"
	check(game.enemy_visible_at(p.pos + Vector2(20.0 * GameSim.T, 0)), "daytime enemy visibility is unchanged")

	# Regression: closing placement while the confirming LMB is held used to attack and cancel it.
	s.towers = [null, null, null]
	s.set_count(p, "wood", 10)
	s.set_count(p, "titanium", 5)
	s.world.rebuild([], s.towers, [])
	at = s.free_tower_spot(0)
	p.pos = at + Vector2(0, 80)
	p.role = 2
	p.state = 0
	p.inter = false
	p.atk = true
	q.inter = false
	q.pos = Vector2.ZERO
	game.sim = s
	game.geometry = s.world
	game.snap = s.snapshot()
	game.local_pos = p.pos
	game.local_tp = p.tp
	game.pending_inputs.clear()
	# This harness never advances UI frames; hide its initially visible menu/overlay scenes.
	game.front.visible = false
	game.menu_panel.visible = false
	game.lobby_panel.visible = false
	game.hud.visible = false
	game.build_menu = PlacementMenu.new(game, at)
	game.gameplay_hud.gameplay_key(KEY_T)
	var click = InputEventMouseButton.new()
	click.button_index = MOUSE_BUTTON_LEFT
	click.pressed = true
	game._unhandled_input(click)
	check(not game.build_menu.build_open and s.construction.size() == 1 and not p.atk, "placement click starts construction and clears stale attack input")
	Input.parse_input_event(click.duplicate())
	Input.flush_buffered_events()
	check(Input.is_mouse_button_pressed(MOUSE_BUTTON_LEFT), "test holds the actual left mouse state")
	for i in range(121):
		game.move(0.05)
		s.tick_players(0.05)
	check(s.towers[0] != null and s.construction.is_empty() and not p.atk, "holding the confirming mouse click for six seconds does not cancel the tower")
	click.pressed = false
	Input.parse_input_event(click.duplicate())
	Input.flush_buffered_events()
	game.move(0.05)
	click.pressed = true
	Input.parse_input_event(click.duplicate())
	Input.flush_buffered_events()
	game.move(0.05)
	check(p.atk, "releasing then clicking again restores normal combat")
	click.pressed = false
	Input.parse_input_event(click.duplicate())
	# Regression: enemies moving into and inside the base through a broken door must not get stuck.
	var bs = GameSim.new()
	bs.add_player(1, "Eng", 2)
	bs.start_match()
	bs.nodes.clear()
	bs.enemies.clear()
	bs.world.rebuild([], bs.towers, [])
	bs.phase = "night"
	bs.active = [0]
	bs.next_wave = INF
	bs.doors[0] = 0.0
	bs.broken[0] = true
	var bp = bs.players[1]
	bp.pos = Vector2(3.0 * GameSim.T, 0.5 * GameSim.T)
	bp.inside = true
	var g_in = bs.spawn(GameSim.GRUNT, 0, 0.0)
	g_in.pos = GameSim.DOOR_POS[0] + GameSim.DOOR_DIR[0] * 3.0 * GameSim.T
	var w_corner = bs.spawn(GameSim.WRECKER, 0, 0.0)
	w_corner.pos = GameSim.WORKBENCH_POS + Vector2(-12.0, 26.0)
	w_corner.state = 3
	var start_base_hp: float = float(bs.base_hp)
	for _i in range(140):
		bs.tick_enemies(0.05)
	check(SimWorld.inside_base(g_in.pos) and bs.base_hp < start_base_hp, "breaching enemies enter through broken door and damage the generator without getting stuck")
	check(w_corner.pos.length() < 3.0 * GameSim.T, "interior enemies navigate around base furniture toward the generator without getting stuck")
	# Regression: AI Engineer bot builds towers when holding materials, repairs towers, and dodges line/acid/proj hazards.
	var ais = GameSim.new()
	ais.add_player(1, "Scout", 0)
	ais.action(1, "add_bot", 0)
	ais.start_match()
	ais.nodes.clear()
	ais.enemies.clear()
	ais.world.rebuild([], ais.towers, [])
	var eng_bot = ais.players.values().filter(func(x): return x.bot and x.role == 2)[0]
	ais.active = [0]
	ais.players[1].pos = Vector2.ZERO
	eng_bot.pos = ais.free_tower_spot(0) + Vector2(0, 72)
	ais.set_count(eng_bot, "wood", 15)
	ais.set_count(eng_bot, "titanium", 5)
	for _i in range(160):
		ais.tick(0.05)
	check(ais.towers[0] != null and ais.count(eng_bot, "titanium") == 0, "Engineer bot builds a defence tower automatically when carrying materials")
	ais.towers[0].hp = 120.0
	ais.towers[0].pause = 0.0
	ais.set_count(eng_bot, "repair_kit", 2)
	for _i in range(100):
		ais.tick(0.05)
	check(ais.towers[0].hp >= 220.0 and ais.count(eng_bot, "repair_kit") == 1, "Engineer bot repairs damaged defence towers automatically using a repair kit (+100 HP)")
	var dodge_start: Vector2 = eng_bot.pos
	ais.tele.append({"kind": "line", "pos": dodge_start - Vector2(64, 0), "end": dodge_start + Vector2(180, 0), "r": 24.0, "t": 1.0, "dur": 1.0, "dmg": 35.0})
	var dg = Bots.dodge_goal(ais, eng_bot)
	check(dg != null and absf(Vector2(dg).y - dodge_start.y) > 28.0, "AI teammates sidestep boss line telegraphs perpendicularly")
	ais.tele.clear()
	ais.acid_pools.append({"pos": dodge_start, "r": 64.0, "until": ais.clock + 5.0})
	var ag = Bots.dodge_goal(ais, eng_bot)
	check(ag != null and Vector2(ag).distance_to(dodge_start) > 64.0, "AI teammates move out of boss acid pools")
	ais.acid_pools.clear()
	ais.proj.append({"pos": dodge_start - Vector2(96, 0), "vel": Vector2(256, 0), "dmg": 6.0, "ttl": 1.0})
	var pg = Bots.dodge_goal(ais, eng_bot)
	check(pg != null and absf(Vector2(pg).y - dodge_start.y) > 24.0, "AI teammates sidestep incoming enemy projectiles")
	# Regression: every bot crafts bandages & self-heals; only 1 bot rescues a downed ally; all bots upgrade gear/backpack & never idle by day.
	var team_s = GameSim.new()
	team_s.add_player(1, "Human", 1)
	team_s.action(1, "add_bot", 0)  # Engineer
	team_s.action(1, "add_bot", 0)  # Scout
	team_s.action(1, "add_bot", 0)  # Healer
	team_s.start_match()
	team_s.enemies.clear()
	var b_eng = team_s.players.values().filter(func(x): return x.bot and x.role == 2)[0]
	var b_heal = team_s.players.values().filter(func(x): return x.bot and x.role == 1)[0]
	var b_scout = team_s.players.values().filter(func(x): return x.bot and x.role == 0)[0]
	# 1) Single designated rescuer when 1 teammate goes down (Healer preferred; others do NOT abandon posts).
	var human = team_s.players[1]
	team_s.phase = "night"
	team_s.t = 300.0
	team_s.next_wave = INF
	team_s.active = [0]
	human.pos = GameSim.DOOR_POS[0] + Vector2(-96, 0)
	b_eng.pos = GameSim.DOOR_POS[0] + Vector2(-64, -48)
	b_heal.pos = GameSim.DOOR_POS[0] + Vector2(-128, 48)
	b_scout.pos = GameSim.DOOR_POS[0] + Vector2(-64, 48)
	human.state = 1
	human.bleed = 60.0
	var rescue_map: Dictionary = Bots.assign_rescuers(team_s)
	check(rescue_map.size() == 1 and rescue_map.has(b_heal.id), "only 1 bot (preferring Healer) is assigned to rescue a downed teammate")
	# 2) Every bot self-heals with a bandage when injured.
	human.state = 0
	for b in [b_eng, b_heal, b_scout]:
		team_s.set_count(b, "bandage", 2)
		b.hp = b.maxhp * 0.45
		b.channel = 0.0
	for _i in range(60):
		team_s.tick(0.05)
	check(b_eng.hp > b_eng.maxhp * 0.65 and b_heal.hp > b_heal.maxhp * 0.65 and b_scout.hp > b_scout.maxhp * 0.65, "all bot roles self-heal with bandages when low HP")
	# 3) Daytime upgrades (bandage, weapon, armour, backpack Cargo frame) & active non-idle behavior.
	team_s.dawn()
	team_s.enemies.clear()
	for b in [b_eng, b_heal, b_scout]:
		b.pos = GameSim.WORKBENCH_POS + Vector2(0, 28)
		b.hp = b.maxhp
		b.channel = 0.0
		b.craft_idx = -1
		team_s.set_count(b, "bandage", 0)
		team_s.set_count(b, "herb", 2 * int(GameSim.RECIPES[GameSim.recipe_idx("bandage")][1].herb))
		team_s.set_count(b, "wood", int(GameSim.RECIPES[GameSim.recipe_idx("light_armour")][1].wood) + int(GameSim.RECIPES[GameSim.recipe_idx("cargo_frame")][1].wood) + int(GameSim.RECIPES[GameSim.recipe_idx("bow")][1].wood) + int(GameSim.RECIPES[GameSim.recipe_idx("stone_spear")][1].wood))
		team_s.set_count(b, "stone", int(GameSim.RECIPES[GameSim.recipe_idx("cargo_frame")][1].stone) + int(GameSim.RECIPES[GameSim.recipe_idx("bow")][1].stone) + int(GameSim.RECIPES[GameSim.recipe_idx("stone_spear")][1].stone))
		team_s.set_count(b, "titanium", int(GameSim.RECIPES[GameSim.recipe_idx("cargo_frame")][1].titanium) + int(GameSim.TOWER_COST.titanium))
	# Give Engineer enough time to build a tower AND craft gear/backpack/bandages; Healer & Scout craft gear/backpack/bandages.
	for _i in range(600):
		team_s.tick(0.05)
	check(team_s.towers.any(func(tw): return tw != null), "Engineer bot builds a defence tower during the day")
	check(team_s.count(b_eng, "bandage") >= 2 and team_s.count(b_heal, "bandage") >= 2 and team_s.count(b_scout, "bandage") >= 2, "all bot roles craft bandages for themselves")
	check(int(b_eng.get("bag_tier", 0)) >= 1 and int(b_heal.get("bag_tier", 0)) >= 1 and int(b_scout.get("bag_tier", 0)) >= 1, "all bot roles upgrade their backpack (Cargo frame)")
	check(team_s.armour_tier(b_eng) >= 1 and team_s.armour_tier(b_heal) >= 1 and team_s.armour_tier(b_scout) >= 1, "all bot roles upgrade their armour")
	check(team_s.count(b_heal, "stone_spear") > 0 and team_s.count(b_scout, "bow") > 0, "bots upgrade their weapons during the day")
	# 4) Verify bots never stand idle when bag is full during the day (they deposit to shared storage and resume gathering).
	var full_bot = b_heal
	full_bot.pos = GameSim.STORAGE_POS + Vector2(0, 28)
	full_bot.craft_idx = -1
	team_s.set_count(full_bot, "bandage", 4)
	team_s.set_count(full_bot, "healing_flask", 4)
	full_bot.armour = 2
	for s_i in range(full_bot.inv.size()):
		if full_bot.inv[s_i] == null:
			full_bot.inv[s_i] = ["stone", SimInventory.STACK]
	var start_pos_idle: Vector2 = full_bot.pos
	var moved_or_deposited: bool = false
	for _i in range(120):
		team_s.tick(0.05)
		if SimInventory.count_in(team_s.storage, "stone") > 0 or full_bot.pos.distance_to(start_pos_idle) > 2.5 * GameSim.T:
			moved_or_deposited = true
	check(moved_or_deposited, "bots deposit surplus to storage and keep moving instead of standing idle with a full bag")
	# 5) Regression: Healer (even bare-handed with healing_flask in slot 0) & Engineer bots actively fight Wreckers/Bosses instead of endlessly dodging.
	team_s.phase = "night"
	team_s.t = 300.0
	team_s.next_wave = INF
	team_s.active = [0]
	team_s.enemies.clear()
	human.pos = Vector2.ZERO
	human.inside = true
	b_scout.pos = Vector2(0, 900)  # keep Scout out of fight so Healer & Engineer must deal the damage
	b_heal.inv = SimInventory.empty_slots(8)
	b_heal.inv[0] = ["healing_flask", 5]
	b_heal.sel = 0
	b_heal.hp = b_heal.maxhp
	b_heal.pos = GameSim.DOOR_POS[0] + Vector2(-96, -24)
	b_eng.inv = SimInventory.empty_slots(8)
	b_eng.inv[0] = ["hammer", 1]
	b_eng.sel = 0
	b_eng.hp = b_eng.maxhp
	b_eng.pos = GameSim.DOOR_POS[0] + Vector2(-96, 24)
	b_heal.dmg = 0.0
	b_eng.dmg = 0.0
	var wrecker = team_s.spawn(GameSim.WRECKER, 0, 0.0)
	wrecker.pos = GameSim.DOOR_POS[0] + Vector2(-150, 0)
	wrecker.hp = 600.0
	wrecker.maxhp = 600.0
	wrecker.spd = 0.0
	wrecker.cd = 0.0  # cd == 0 used to trigger eternal should_weave retreat!
	for _i in range(80):
		team_s.tick(0.05)
	check(float(b_heal.dmg) > 20.0 and float(b_eng.dmg) > 20.0, "Healer (even unarmed with flasks) and Engineer bots actively fight heavy enemies instead of endlessly dodging (heal_dmg=%.0f, eng_dmg=%.0f)" % [b_heal.dmg, b_eng.dmg])
	# 6) Regression: tower limit scales by day (Day 1 = 1, Day 2 = 2, Day 3 = 3).
	check(SimTowers.max_towers_for_day(1) == 1 and SimTowers.max_towers_for_day(2) == 2 and SimTowers.max_towers_for_day(3) == 3, "tower cap unlocks 1 on Day 1, 2 on Day 2, and 3 on Day 3")
	game.queue_free()
	await get_tree().process_frame
	print(("GAMEPLAY REFINE FAILED" if failed else "GAMEPLAY REFINE ALL OK") + ": %d checks" % checks)
	get_tree().quit(1 if failed else 0)
