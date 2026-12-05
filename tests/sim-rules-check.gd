extends SceneTree

var failures := 0

func check(ok: bool, label: String) -> void:
	if not ok:
		failures += 1
		print("FAIL: " + label)
	else:
		print("ok: " + label)

func check_tuning_defaults() -> void:
	var s := AiSettings.new()
	check(s.night_regular_quota == PackedInt32Array([40, 55, 75, 90, 120]), "night quota default")
	check(s.crew_budget_factor == PackedFloat64Array([0.75, 1.15, 1.7, 2.4, 3.1]), "crew budget factor default")
	check(s.max_active_doors_by_crew == PackedInt32Array([2, 2, 3, 3, 3]), "active doors default")
	check(s.grunt_weight == PackedFloat64Array([1, 1, 1, 1, 1]), "grunt weight default")
	check(s.spitter_weight == PackedFloat64Array([0, 1, 1, 1, 1]), "spitter weight default")
	check(s.wrecker_weight == PackedFloat64Array([0, 0, 1, 1, 1]), "wrecker weight default")
	check(s.stream_ramp == 3.0 and s.stream_min_spacing == 0.5 and s.en_route_floor_by_crew == PackedInt32Array([1, 2, 2, 3, 3]) and s.contact_radius_tiles == 8.0, "stream and contact defaults")
	check(s.topup_ring_min_tiles == 18.0 and s.topup_ring_max_tiles == 24.0, "top-up ring defaults")
	check(s.melee_windup == 0.35 and s.spit_windup == 0.35 and s.spitter_structure_damage_mul == 0.5, "windup defaults")
	check(s.grunt_hunt_sight_tiles == 6.0 and s.grunt_door_leash_tiles == 12.0 and s.max_hunters_per_player == 2 and s.grunt_reacquire_delay == 3.0, "grunt hunting defaults")
	check(s.spitter_retreat_tiles == 2.5 and s.spitter_lead == 0.6, "spitter defaults")
	var cur = AiSettings.get_current()
	check(cur.night_regular_quota.size() == 5 and cur.crew_budget_factor.size() == 5 and cur.max_active_doors_by_crew.size() == 5, "live resource has five-entry arrays")
	check(cur.grunt_weight.size() == 5 and cur.spitter_weight.size() == 5 and cur.wrecker_weight.size() == 5, "live resource has five-entry weights")

func check_day_guard() -> void:
	var solo := GameSim.new()
	solo.add_player(1, "Engineer", 2)
	solo.players[1].bot = true
	check(solo.start_match(37).is_empty(), "bots-only fixture starts")
	solo.t = GameSim.DAY_MAX - GameSim.DAY_MIN - 1.0
	solo.tick(0.02)
	check(solo.phase == "day", "bots-only crew keeps playing after the day minimum")
	var crew := GameSim.new()
	crew.add_player(1, "Engineer", 2)
	check(crew.start_match(37).is_empty(), "voting fixture starts")
	crew.action(1, "vote", 0)
	crew.t = GameSim.DAY_MAX - GameSim.DAY_MIN - 1.0
	crew.tick(0.02)
	check(crew.phase == "dusk", "a human crew vote reaches dusk after the day minimum")

func _initialize() -> void:
	check_tuning_defaults()
	check_day_guard()
	var sim = GameSim.new()
	sim.add_player(1, "Engineer", 2)
	sim.start_match(37)
	var p = sim.players[1]
	sim.doors = [0.0, 10.0, 500.0]
	sim.broken = [true, true, false]
	SimPhases.dawn(sim)
	check(sim.broken == [true, false, false] and sim.field_door_cap(0) == GameSim.DOOR_HP * 0.3, "dawn preserves broken zero-HP door cap")
	p.pos = GameSim.DOOR_POS[0] + GameSim.DOOR_DIR[0] * 50
	sim.set_count(p, "repair_kit", 2)
	check(sim.use_tactical_item(p, "repair_kit", GameSim.DOOR_POS[0]), "begin repairing broken door")
	sim.tick_field_repair(p, 3.1)
	check(sim.doors[0] == 100.0 and sim.broken[0] and sim.field_door_cap(0) == GameSim.DOOR_HP * 0.3, "partial repair keeps broken flag and reduced cap")
	check(sim.use_tactical_item(p, "repair_kit", GameSim.DOOR_POS[0]), "continue repairing broken door")
	sim.tick_field_repair(p, 3.1)
	check(sim.doors[0] == GameSim.DOOR_HP * 0.3 and not sim.broken[0], "reaching reduced cap clears broken flag")
	check(sim.field_door_cap(0) == GameSim.DOOR_HP, "reaching reduced cap restores full repair cap")
	var e = sim.spawn(GameSim.GRUNT, 0, 1.0)
	sim.msg = ""
	SimEnemies.damage_door(sim, e, GameSim.DOOR_HP)
	check(sim.broken[0] and sim.msg == "Door %s broken!" % GameSim.DOOR_NAMES[0], "repaired door announces a subsequent break")
	sim.boss_dead = true
	sim.breach_end_t = 1.0
	sim.start_match(37)
	check(not sim.boss_dead and sim.breach_end_t == -1.0, "new match resets boss and breach state")
	for phase in ["day", "dusk"]:
		sim.start_match(37)
		sim.phase = phase
		sim.base_hp = 0.0
		sim.tick(0.01)
		check(sim.phase == "result" and not sim.result_info[0], "destroyed generator ends match during " + phase)
	sim.start_match(37)
	p = sim.players[1]
	p.hp = 1.0
	p.poison_until = 10.0
	p.poison_next = 0.0
	p.poison_dmg = 2.0
	p.channel = 1.0
	p.repair_kit_t = 1.0
	p.tower_build_t = 1.0
	p.revive_p = 1.0
	p.revive_target = 2
	p.gather_acc = 1.0
	p.gathering = true
	p.gather_pos = Vector2.ONE
	p.craft_idx = 1
	p.unlock_chest = 123
	p.unlock_t = 1.0
	sim.radio_builder = p.id
	sim.radio_build_t = 1.0
	SimPlayers.tick_poison(sim, p)
	check(p.state == 1 and p.channel == 0 and p.repair_kit_t == 0 and p.tower_build_t == 0 and p.revive_p == 0 and p.revive_target == null and p.gather_acc == 0 and not p.gathering and p.gather_pos == Vector2.ZERO and p.craft_idx == -1 and p.unlock_chest == -1 and p.unlock_t == 0 and sim.radio_builder == null and sim.radio_build_t == 0, "poison down cancels ongoing actions")
	sim.start_match(37)
	p = sim.players[1]
	p.inv[0] = ["wood", 5]
	sim.action(1, "drop_slot", "0")
	check(p.inv[0] != null and p.inv[0][1] == 5, "drop ignores non-integer slot")
	p.inv[0] = ["wood", 5]
	sim.action(1, "drop_slot", ["0", 2])
	check(p.inv[0] != null and p.inv[0][1] == 5, "drop ignores non-integer array slot")
	p.inv[0] = ["wood", 5]
	sim.action(1, "drop_slot", [0, "2"])
	check(p.inv[0] != null and p.inv[0][1] == 5, "drop ignores non-integer amount")
	p.inv[0] = SimInventory.bow_slot(0, 2, 0, "starter_bow")
	sim.action(1, "toggle_bow_ammo", "0")
	check(SimInventory.bow_mode(p.inv[0]) == 0, "bow toggle ignores non-integer slot")
	p.pos = GameSim.RADIO_POS
	p.inv[0] = [GameSim.COMPONENT_IDS[0], 1]
	sim.action(1, "radio_insert", "0")
	check(sim.radio_parts_placed[0] == 0, "radio insertion ignores non-integer part")
	sim.action(1, "radio_insert", {})
	sim.action(1, "drop_slot", {})
	sim.action(1, "drop_slot", [{}, 1])
	sim.action(1, "drop_slot", [0, {}])
	sim.action(1, "toggle_bow_ammo", {})
	check(sim.radio_parts_placed[0] == 0 and p.inv[0] != null, "invalid action types do not change inventory")
	sim.action(1, "radio_insert", null)
	check(sim.radio_parts_placed[0] == 1, "radio insertion retains null default")
	p.inv[0] = SimInventory.bow_slot(0, 2, 0, "starter_bow")
	p.sel = 0
	sim.action(1, "toggle_bow_ammo", null)
	check(SimInventory.bow_mode(p.inv[0]) == 1, "bow toggle retains null default")
	print("sim-rules-check: %d failures" % failures)
	quit(int(failures > 0))
