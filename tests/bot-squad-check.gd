extends SceneTree

const Squad = preload("res://src/ai/bot-squad.gd")
const Policy = preload("res://src/ai/bot-door-policy.gd")
var failures := 0


func _check_replacement_day() -> void:
	var sim := GameSim.new()
	sim.add_player(1, "Crew", 2)
	sim.add_player(2, "Replacement Engineer", 2)
	sim.add_player(3, "Replacement Scout", 0)
	sim.action(1, "add_bot", 0)
	_check(sim.start_match(37).is_empty(), "Replacement day fixture starts")
	for id in [2, 3]:
		sim.mark_vacant(id)
		sim.resolve_vacancy(id, true, true)
	var engineer: Dictionary = sim.players[2]
	var scout: Dictionary = sim.players[3]
	var ordinary: Dictionary = sim.players[-1]
	var human: Dictionary = sim.players[1]
	sim.set_count(engineer, "titanium", 2)
	human.state = 1
	human.bleed = 30.0
	human.pos = scout.pos + Vector2(12, 0)
	ordinary.pos = scout.pos + Vector2(24, 0)
	var assigned := Bots.assign_rescuers(sim)
	_check(assigned.get(ordinary.id) == human and not assigned.has(scout.id),
		"A nearby downed teammate goes to the ordinary bot instead of the replacement Scout")
	human.state = 0
	var initial_towers: Array = sim.towers.duplicate(true)
	var kit := [sim.count(engineer, "hammer"), sim.count(scout, "starter_bow")]
	var last := {2: engineer.pos, 3: scout.pos}
	var still := {2: 0.0, 3: 0.0}
	var mobile := true
	var did_move := {2: false, 3: false}
	var did_work := false
	while sim.phase == "day":
		sim.tick(0.1)
		for actor in [engineer, scout]:
			var id: int = actor.id
			var origin: Vector2 = last[id]
			var moving: bool = origin.distance_to(actor.pos) > 4.0
			if moving:
				last[id] = actor.pos
				did_move[id] = true
			var working: bool = actor.activity in ["gather", "heal", "repair", "revive"] or actor.atk
			var holding: bool = Vector2(actor.pos).distance_to(Bots.replacement_post(sim, actor)) <= GameSim.T
			still[id] = 0.0 if moving or working or holding else still[id] + 0.1
			mobile = mobile and still[id] <= 10.0
			did_work = did_work or actor.craft_idx >= 0 or actor.tower_build_t > 0.0
	_check(mobile and did_move[2] and did_move[3], "Replacement Engineer and Scout keep working or move to a safe hold point")
	_check(not did_work and sim.towers == initial_towers and sim.count(engineer, "titanium") == 2
		and sim.count(engineer, "hammer") == kit[0] and sim.count(scout, "starter_bow") == kit[1],
		"Replacement bots neither craft nor build during the simulated day")

func _check_replacement_storage() -> void:
	var sim := GameSim.new()
	sim.add_player(1, "Engineer", 2)
	sim.add_player(2, "Replacement", 0)
	_check(sim.start_match(37).is_empty(), "Replacement storage fixture starts")
	var player: Dictionary = sim.players[2]
	sim.mark_vacant(2)
	sim.resolve_vacancy(2, true, true)
	var starts := [
		Vector2(96, 64), Vector2(-96, 64),
		GameSim.DOOR_POS[0] + GameSim.DOOR_DIR[0] * 3.0 * GameSim.T,
		GameSim.DOOR_POS[1] + GameSim.DOOR_DIR[1] * 3.0 * GameSim.T,
	]
	var all_deposited := true
	for start in starts:
		sim.storage = SimInventory.empty_slots(GameSim.STORAGE_SLOTS)
		player.inv = SimInventory.empty_slots(GameSim.INV_SLOTS)
		for index in player.inv.size():
			player.inv[index] = ["wood", SimInventory.stack_of("wood")]
		player.pos = sim.world.resolve(start, 0.3 * GameSim.T)
		player.nav_t = 0.0
		var original_tp: int = player.tp
		var deposited := false
		for step in 300:
			sim.tick(0.1)
			if SimInventory.count_in(sim.storage, "wood") > 0:
				deposited = sim.at_storage(player) and player.tp == original_tp
				break
		if not deposited:
			print("Replacement storage probe from ", start, " ended at ", player.pos)
		all_deposited = all_deposited and deposited
	_check(all_deposited, "Full replacement bags bank from four starts in 30 seconds at the storage chest")

func _check_prepare_and_chest_failures() -> void:
	var sim := GameSim.new()
	sim.bot_squad = Squad.new()
	var squad = sim.bot_squad
	sim.add_player(1, "Scout", 0)
	sim.action(1, "add_bot", 0)
	_check(sim.start_match(37).is_empty(), "Prepare and chest fixture starts")
	var engineer: Dictionary = sim.players[-1]
	engineer.inv = SimInventory.empty_slots(GameSim.INV_SLOTS)
	for i in engineer.inv.size():
		engineer.inv[i] = ["bandage", SimInventory.stack_of("bandage")]
	sim.base_hp = GameSim.BASE_HP - 150
	var job := {"kind": "prepare", "target": -1}
	squad.jobs[engineer.id] = job
	squad.run(sim, engineer, 0.05)
	_check(not squad.jobs.has(engineer.id) and squad.metrics.get("stalled", 0) == 1, "A blocked repair kit fails the prepare job once")
	engineer.inv = SimInventory.empty_slots(GameSim.INV_SLOTS)
	sim.storage = SimInventory.empty_slots(GameSim.STORAGE_SLOTS)
	engineer.pos = Squad.BENCH
	var origin: Vector2 = engineer.pos
	job = {"kind": "prepare", "target": -1}
	squad.jobs[engineer.id] = job
	squad.run(sim, engineer, 0.05)
	engineer.pos = origin
	sim.clock += 8.1
	squad.run(sim, engineer, 0.05)
	_check(not squad.jobs.has(engineer.id) and squad.metrics.get("stalled", 0) == 2, "A stuck repair kit gathering trip fails after eight seconds")
	var scout: Dictionary = sim.players[1]
	scout.bot = true
	scout.inv = SimInventory.empty_slots(GameSim.INV_SLOTS)
	for i in scout.inv.size():
		scout.inv[i] = ["wood", SimInventory.stack_of("wood")]
	var chest = sim.exploration_chests[0]
	chest.opened = true
	chest.slots[0] = [GameSim.COMPONENT_IDS[0], 1]
	scout.pos = chest.pos
	scout.open_chest = chest.id
	var trip := {"kind": "expedition", "target": chest.landmark, "chest": chest.id, "unlock_committed": true}
	squad.jobs[scout.id] = trip
	squad._trip(sim, scout, trip, 0.05)
	_check(sim.count(scout, GameSim.COMPONENT_IDS[0]) > 0 or not squad._visited.has(chest.landmark), "A full bag cannot mark an unlooted radio part visited")
	for i in scout.inv.size():
		scout.inv[i] = ["bandage", SimInventory.stack_of("bandage")]
	chest.slots[0] = [GameSim.COMPONENT_IDS[0], 1]
	squad._visited.erase(chest.landmark)
	squad._trip(sim, scout, trip, 0.05)
	_check(not squad._visited.has(chest.landmark), "A chest stays unvisited when no inventory slot can take its radio part")

	engineer.inv = SimInventory.empty_slots(GameSim.INV_SLOTS)
	engineer.pos = chest.pos
	engineer.open_chest = -1
	for landmark in IslandMap.landmarks:
		if landmark.id != chest.landmark:
			squad._visited[landmark.id] = true
	squad._seen[chest.id] = true
	_check(Bots._find_inv_slot_for(scout, GameSim.COMPONENT_IDS[0], true) == -1, "The full bag has no destination for the radio part")
	_check(not squad._can_unlock(sim, scout, chest), "A full bag cannot retrieve an opened chest radio part")
	var full_bag_trip: Dictionary = squad._expedition(sim, scout)
	_check(full_bag_trip.is_empty() or full_bag_trip.chest != chest.id, "A full bag does not target an opened chest radio part")
	_check(squad._can_unlock(sim, engineer, chest), "A bot with room can retrieve an opened chest radio part")
	var opened_before: int = squad.metrics.get("chests_opened", 0)
	var revisit: Dictionary = squad._expedition(sim, engineer)
	_check(not revisit.is_empty() and revisit.chest == chest.id, "A bot selects an opened chest containing a radio part")
	if not revisit.is_empty() and revisit.chest == chest.id:
		_check(squad._valid(sim, engineer, revisit), "A radio part retrieval remains a valid expedition")
		squad._trip(sim, engineer, revisit, 0.05)
		if engineer.inter:
			sim.try_loot_chest(engineer)
		squad._trip(sim, engineer, revisit, 0.05)
		_check(sim.count(engineer, GameSim.COMPONENT_IDS[0]) == 1 and squad._visited.has(chest.landmark), "A bot with room retrieves the radio part left by a full bag")
		_check(sim.count(engineer, "chest_key") == 0, "Retrieving from an opened chest does not require a key")
		_check(squad.metrics.get("chests_opened", 0) == opened_before, "Revisiting an opened chest does not count as another opening")
		_check(not squad._can_unlock(sim, engineer, chest), "An opened chest without a radio part is not a retrieval target")


func _initialize() -> void:
	if "--prepare-chest-only" in OS.get_cmdline_user_args():
		_check_prepare_and_chest_failures()
		quit(int(failures > 0))
		return
	if "--replacement-storage-only" in OS.get_cmdline_user_args():
		_check_replacement_storage()
		print("bot-squad-check: %d failures" % failures)
		quit(int(failures > 0))
		return
	_run.call_deferred()


func _run() -> void:
	_check_prepare_and_chest_failures()
	_check_replacement_day()
	_check_replacement_storage()
	var sim := GameSim.new()
	sim.bot_squad = Squad.new()
	var squad: RefCounted = sim.bot_squad
	sim.add_player(1, "Private test callsign", 0)
	sim.action(1, "add_bot", 0)
	sim.action(1, "add_bot", 0)
	_check(sim.start_match(37).is_empty(), "A solo match with Scout and two AI teammates starts normally")
	var engineer: Dictionary = sim.players[-1]
	var healer: Dictionary = sim.players[-2]
	squad.update(sim)
	_check(squad.jobs[engineer.id].kind == "prepare" and squad.jobs[healer.id].kind == "expedition", "One bot prepares while the other scouts for chests")
	_check(squad._plans.size() >= 2 and squad._plans.size() <= 4, "The decision contains a bounded list of complete team plans")
	_check_reply(squad, sim)
	_check_request_context(squad, sim)
	if "--live-openrouter" in OS.get_cmdline_user_args():
		await _check_live_reply(squad, sim)
	_check_human_claim(squad, sim, healer)
	for step in 60 * 85:
		sim.tick(1.0 / 60.0)
		if squad.metrics.get("chests_opened", 0) > 0 and sim.count(engineer, "wood") >= 8:
			break
	_check(squad.metrics.get("chests_opened", 0) > 0, "A bot gathers, crafts a key and opens a real chest while the Scout stands still")
	_check(sim.count(engineer, "wood") >= 8, "Engineer prepares a wood reserve using real gathering")
	for i in sim.rescue_components.size():
		sim.radio_parts_placed[i] = 1
	for step in 60 * 40:
		sim.tick(1.0 / 60.0)
		if sim.radio_built:
			break
	_check(sim.radio_built, "The team assigns one builder and completes radio assembly through GameSim")
	sim.t = 0.01
	sim.tick(1.0 / 60.0)
	sim.tick_bots(0.05)
	_check(sim.phase == "dusk" and squad.jobs.values().all(func(j): return j.kind != "expedition"), "Dusk invalidates expedition assignments immediately")
	sim.night()
	sim.active = [0, 1]
	sim.doors[0] = 210.0
	sim.set_count(engineer, "repair_kit", 1)
	sim.teleport(engineer, GameSim.DOOR_POS[0] + GameSim.DOOR_DIR[0] * GameSim.T)
	sim.teleport(healer, GameSim.DOOR_POS[0] + GameSim.DOOR_DIR[0] * 2.0 * GameSim.T)
	sim.enemies.clear()
	var before: float = sim.doors[0]
	var covered := false
	for step in 60 * 4:
		sim.tick(1.0 / 60.0)
		covered = covered or (engineer.repair_kit_t > 0 and squad.jobs.get(healer.id, {}).get("kind") == "cover")
	_check(sim.doors[0] > before and sim.count(engineer, "repair_kit") == 0, "Assigned Engineer repairs the damaged gate and spends a real kit")
	_check(covered, "The second bot covers the repair")
	sim.k = 2
	sim.night()
	var night_context: Dictionary = squad.match_context(sim)
	_check(night_context.night.quota == sim.night_quota and night_context.boss.status == "pending", "Night context includes the current quota and announced boss")
	sim.spawn_boss()
	var boss = sim.boss()
	night_context = squad.match_context(sim)
	_check(night_context.boss.status == "active" and night_context.boss.max_hp == roundi(boss.maxhp) and night_context.boss.lane == GameSim.DOOR_NAMES[boss.door], "An active boss includes actual HP and its lane")
	var version: int = squad._revision
	squad.reset()
	_check(squad._revision > version and squad.jobs.is_empty(), "A rematch cannot reuse assignments or a prior reply's version")
	_check_model_first(squad, sim)
	_check_local_survival(squad, sim)
	_check_rescue_log(squad, sim)
	print("bot-squad-check: %d failures" % failures)
	quit(int(failures > 0))


func _check_reply(squad: RefCounted, sim: GameSim) -> void:
	var actor: Dictionary = sim.players.values().filter(func(p): return squad.jobs.get(p.id, {}).get("kind") == "expedition").front()
	var keep: Dictionary = squad.jobs.duplicate(true)
	var replace: Dictionary = keep.duplicate(true)
	replace[actor.id] = {"kind": "prepare", "target": -1}
	var craft: int = actor.craft_idx
	actor.craft_idx = GameSim.recipe_idx("chest_key")
	_check(squad._can_switch(sim, keep) and not squad._can_switch(sim, replace), "A reply cannot reassign a bot that is already channeling a task")
	actor.craft_idx = craft
	var policy := Policy.new("local")
	root.add_child(policy)
	policy._http = HTTPRequest.new()
	policy.add_child(policy._http)
	var context := [sim.get_instance_id(), squad._revision]
	var options := {"0": "Prepare", "1": "Expedition"}
	policy._in_flight = {"squad_plan": {"slot": Policy.SQUAD_SLOT, "context": context,
		"targets": [0, 1], "criteria": options}}
	var reply := JSON.stringify({"answers": {"squad_plan": {"type": "choice", "choice": "1"}}}).to_utf8_buffer()
	policy._sent_at = Time.get_ticks_msec()
	policy._completed(HTTPRequest.RESULT_SUCCESS, 200, PackedStringArray(), reply)
	var plans: Array[Dictionary] = [{"summary": []}, {"summary": []}]
	_check(policy.choose_squad(context, Callable(), plans) == 1, "A matching typed reply identifies the offered team plan")
	policy._next_request_at = Time.get_ticks_msec() + 5000
	_check(policy.choose_squad([sim.get_instance_id(), squad._revision + 1], Callable(), plans) == -1, "A different assignment version discards the earlier reply")
	policy._cache[Policy.SQUAD_SLOT].expires = Time.get_ticks_msec() - 1
	_check(policy.choose_squad(context, Callable(), plans) == -1, "Expired advice leaves the team on its local plan")
	policy.queue_free()


func _check_request_context(squad: RefCounted, sim: GameSim) -> void:
	var policy := Policy.new("local")
	root.add_child(policy)
	policy._http = HTTPRequest.new()
	policy.add_child(policy._http)
	var phase_time: float = sim.t
	sim.t -= 10.0
	var source: Callable = squad.match_context.bind(sim)
	policy.choose_squad([sim.get_instance_id(), squad._revision], source, squad._plans)
	var wire := JSON.stringify(policy._build_request())
	sim.t = phase_time
	var payload: Dictionary = JSON.parse_string(wire)
	var context: Dictionary = payload.state.squad_plan.match
	var candidates: Dictionary = payload.state.squad_plan.candidates
	_check(payload.questions.squad_plan.type == "choice" and payload.questions.squad_plan.criteria.keys() == candidates.keys(), "OpenRouter sees only complete offered plans")
	_check("before night 5 starts" in payload.state.gameplay_rules and "Default control" not in payload.state.gameplay_rules, "Requests include the shared gameplay guide rules without the controls chapter")
	_check(context.phase_seconds_left == phase_time - 10 and context.radio.parts_found.is_empty() and context.generator.hp == GameSim.BASE_HP, "Request uses actual match state at dispatch")
	_check(context.crew.size() == 3 and context.crew[0].human and context.crew[1].crew_slot == 1 and context.doors.size() == 3, "The model sees human coverage, anonymous bot slots and every door")
	_check("Private test callsign" not in wire and "locator_circuit" not in wire, "The request excludes player names and unopened chest contents")
	policy.queue_free()


func _check_live_reply(squad: RefCounted, sim: GameSim) -> void:
	var policy := Policy.new("openrouter")
	root.add_child(policy)
	_check(policy.mode == "openrouter", "The live squad request requires OPENROUTER_API_KEY")
	if policy.mode == "openrouter":
		var context := [sim.get_instance_id(), squad._revision]
		var source: Callable = squad.match_context.bind(sim)
		policy.choose_squad(context, source, squad._plans)
		var deadline := Time.get_ticks_msec() + Policy.MAX_AGE_MS + 500
		while not (policy._queued.is_empty() and policy._in_flight.is_empty()) and Time.get_ticks_msec() < deadline:
			await process_frame
		_check(policy.choose_squad(context, source, squad._plans) >= 0, "OpenRouter returns one offered squad plan")
	policy.queue_free()


func _check_human_claim(squad: RefCounted, sim: GameSim, bot: Dictionary) -> void:
	var human: Dictionary = sim.players[1]
	var original_position: Vector2 = human.pos
	var chest = sim.exploration_chests[0]
	human.pos = chest.pos
	sim.set_count(human, "chest_key", 1)
	_check(squad._can_unlock(sim, bot, chest), "A nearby human does not reserve an idle chest")
	human.inter = true
	_check(not squad._can_unlock(sim, bot, chest), "Bot yields to a human actively interacting with a chest before the GameSim lock")
	human.inter = false
	human.pos = original_position
	sim.take(human, "chest_key", 1)


func _check_model_first(squad: RefCounted, sim: GameSim) -> void:
	squad.model_first = true
	var engineer: Dictionary = sim.players[-1]
	var healer: Dictionary = sim.players[-2]
	var scout: Dictionary = sim.players[1]
	sim.active = [0, 1]
	sim.enemies.clear()
	sim.doors[0] = 275.0
	sim.set_count(engineer, "repair_kit", 2)
	var gate: Vector2 = GameSim.DOOR_POS[0]
	engineer.pos = gate + Vector2(-GameSim.T, 0)
	healer.pos = gate + Vector2(-GameSim.T * 2, GameSim.T)
	scout.pos = healer.pos + Vector2(-12, 0)
	scout.state = 1
	scout.bleed = 30.0
	for i in 3:
		var attacker = sim.spawn(GameSim.GRUNT, 1, 4.0 + i, false)
		attacker.pos = GameSim.DOOR_POS[1] + GameSim.DOOR_DIR[1] * (i + 2) * GameSim.T
	var repair := {"kind": "repair", "target": 0, "source": "local"}
	squad.jobs[engineer.id] = repair
	var next_choice := {"index": -1}
	squad.advice = func(_context, _state, _plans): return next_choice.index
	squad.update(sim)
	var revision: int = squad._revision
	_check(squad.decision_pending() and is_same(squad.jobs[engineer.id], repair) and not squad.jobs.has(healer.id), "Model-first waits without assigning the locally ranked plan")
	var before: float = sim.doors[0]
	GameSim.Bots.tick(sim, 0.05)
	sim.tick_field_repair(engineer, 3.1)
	_check(sim.doors[0] > before, "Engineer continues a valid repair while the model decides")
	sim.doors[1] = 0.9 * GameSim.DOOR_HP
	sim.clock += 0.6
	squad.update(sim)
	_check(squad._revision == revision, "A minor door alert does not invalidate a pending decision")
	sim.doors[1] = 0.4 * GameSim.DOOR_HP
	sim.clock += 0.6
	squad.update(sim)
	_check(squad._revision > revision and squad.decision_pending(), "A critically damaged gate supersedes an outstanding order")
	var probe: Dictionary = sim.enemies[0]
	var original_enemy_pos: Vector2 = probe.pos
	var original_engineer_pos: Vector2 = engineer.pos
	probe.pos = engineer.pos + Vector2(-GameSim.T * 2, 0)
	engineer.inter = false
	squad.run_first(sim, engineer, gate, probe, 0.05)
	_check(not engineer.inter and (engineer.atk or engineer.pos != original_engineer_pos), "A nearby attacker interrupts repair and receives immediate defensive response")
	probe.pos = original_enemy_pos
	engineer.pos = original_engineer_pos
	next_choice.index = squad._plans.find_custom(func(option): return option.jobs[healer.id].kind == "rescue")
	_check(next_choice.index >= 0, "The team can choose a rescue with another lane under pressure")
	squad.update(sim)
	GameSim.Bots.tick(sim, 0.05)
	_check(not squad.decision_pending() and squad.jobs.get(healer.id, {}).get("kind") == "rescue" and healer.inter, "The chosen rescue begins through the normal interaction")
	if healer.inter:
		for step in 650:
			GameSim.Bots.tick(sim, 1.0 / 60)
			if healer.inter:
				sim.interact(healer, 1.0 / 60)
			if scout.state == 0:
				break
	_check(scout.state == 0 and squad.metrics.get("executed_openrouter", 0) > 0, "The model-selected rescue revives the Scout and records execution")
	squad.reset()
	next_choice.index = -1
	squad.update(sim)
	_check(squad.decision_pending(), "A new plan cycle waits for its own reply")
	squad._decision_deadline = Time.get_ticks_msec() - 1
	squad.update(sim)
	_check(not squad.decision_pending() and not squad.jobs.is_empty() and squad.metrics.get("fallback_deadline", 0) == 1, "A wall-clock deadline commits one legal fallback")
	_check_ordered_supplies(squad, sim, healer, next_choice)


func _check_ordered_supplies(squad: RefCounted, sim: GameSim, healer: Dictionary, next_choice: Dictionary) -> void:
	squad.reset()
	sim.dawn()
	sim.enemies.clear()
	healer.pos = Squad.BENCH
	healer.hp = 45
	sim.set_count(healer, "herb", GameSim.RECIPES[GameSim.recipe_idx("bandage")][1].herb)
	sim.set_count(healer, "bandage", 0)
	next_choice.index = -1
	squad.update(sim)
	next_choice.index = squad._plans.find_custom(func(option):
		var job: Dictionary = option.jobs[healer.id]
		return job.kind == "craft" and job.target == GameSim.recipe_idx("bandage"))
	_check(next_choice.index >= 0, "The model can select a specific recipe for the Healer")
	for step in 60 * 4:
		sim.tick(1.0 / 60.0)
		if sim.count(healer, "bandage") > 0:
			break
	_check(sim.count(healer, "bandage") == 1 and squad.metrics.get("executed_craft", 0) > 0, "The selected recipe crafts a real bandage under the normal channel")
	squad.reset()
	next_choice.index = -1
	squad.update(sim)
	next_choice.index = squad._plans.find_custom(func(option):
		var job: Dictionary = option.jobs[healer.id]
		return job.kind == "item" and job.item == "bandage")
	_check(next_choice.index >= 0, "The model can choose the actual item to use")
	sim.tick_bots(0.05)
	_check(healer.channel > 0 and squad.metrics.get("executed_item", 0) == 1, "The selected bandage starts the normal heal channel")


func _check_local_survival(squad, sim: GameSim) -> void:
	sim.enemies.clear()
	squad.reset()
	var engineer: Dictionary = sim.players[-1]
	sim.teleport(engineer, GameSim.DOOR_POS[0] + GameSim.DOOR_DIR[0] * 3 * GameSim.T)
	var attacker = sim.spawn(GameSim.GRUNT, 0, 3, false)
	attacker.pos = engineer.pos + Vector2(GameSim.T * 0.5, 0)
	var job := {"kind": "stockpile", "material": "wood", "goal": 99, "source": "openrouter", "target": -1}
	squad.jobs[engineer.id] = job
	engineer.atk = false
	GameSim.Bots.think(sim, engineer, 0, 0.05)
	_check(not engineer.atk, "The original model-first stockpile policy stays available as control")
	squad.local_survival = true
	GameSim.Bots.think(sim, engineer, 0, 0.05)
	_check(engineer.atk and is_same(job, squad.jobs[engineer.id]), "A threatened gatherer fights without losing the assigned mission")
	GameSim.Bots.think(sim, engineer, 0, 0.05)
	_check(squad.metrics.get("survival_engage", 0) == 1, "Holding off one attacker counts one episode")
	squad.jobs[engineer.id] = {"kind": "hold", "target": -1, "source": "openrouter"}
	engineer.channel = 1.0
	engineer.atk = false
	GameSim.Bots.think(sim, engineer, 0, 0.05)
	_check(not engineer.atk and engineer.channel > 0, "A committed bandage keeps its channel")
	engineer.channel = 0.0
	attacker.pos = engineer.pos + Vector2(GameSim.T * 3, 0)
	GameSim.Bots.think(sim, engineer, 0, 0.05)
	_check(not engineer.atk and squad.jobs[engineer.id].get("executing", false), "At three tiles the bot executes its assigned hold")
	sim.enemies.clear()
	engineer.atk = false
	engineer.hp = 20
	sim.set_count(engineer, "bandage", 1)
	GameSim.Bots.think(sim, engineer, 0, 0.05)
	_check(engineer.channel > 0 and not engineer.atk, "A wounded gatherer uses a bandage once safe")
	var healer: Dictionary = sim.players[-2]
	healer.pos = engineer.pos
	healer.channel = 0.0
	sim.players[1].hp = sim.players[1].maxhp
	engineer.hp = engineer.maxhp
	healer.hp = 20
	sim.set_count(healer, "healing_flask", 1)
	healer.bot_cd = 0.0
	GameSim.Bots.think(sim, healer, 0, 0.05)
	sim.clock += 0.6
	sim.tick_tactical_items()
	_check(sim.count(healer, "healing_flask") == 0 and healer.hp > 20 and squad.metrics.get("survival_area_heal") == 1,
		"A wounded Healer heals itself from the normal area item")
	sim.tactical_areas.clear()
	sim.clock += SimTacticalItems.BOT_HEAL_GAP
	healer.channel = 0.0
	healer.item_cd = 0.0
	var scout: Dictionary = sim.players[1]
	scout.pos = engineer.pos
	scout.hp = 20
	sim.set_count(healer, "healing_flask", 1)
	var order := {"kind": "item", "item": "healing_flask", "target": scout.id, "recipient": "ally", "source": "openrouter"}
	squad.jobs[healer.id] = order
	squad.run_first(sim, healer, healer.pos, null, 0.05)
	var heal_centred: bool = sim.tactical_areas.any(func(area):
		return area.kind == "heal" and Vector2(area.pos).distance_to(Vector2(scout.pos)) <= 1.8 * GameSim.T
	)
	sim.clock += 0.6
	sim.tick_tactical_items()
	_check(heal_centred and scout.hp > 20 and sim.count(healer, "healing_flask") == 0,
		"An ordered heal creates an area at the named ally and raises their HP")
	squad.local_survival = false


func _check_rescue_log(squad, sim: GameSim) -> void:
	var recorder = preload("res://tools/playtest_session.gd").new()
	recorder.sim = sim
	sim.rescue_progress.connect(recorder._rescue_progress)
	var target: Dictionary = sim.players[-1]
	var healer: Dictionary = sim.players[-2]
	sim.teleport(healer, target.pos)
	target.state = 1
	target.bleed = 30
	recorder._observe_rescues()
	_check(recorder.rescue_counts.feasible_at_down == 1, "One feasible casualty is counted when the Engineer falls")
	healer.channel = 0.0
	healer.atk = false
	healer.inter = true
	sim.interact(healer, 0.5)
	_check(recorder.rescue_attempts.get(healer.id, {}).get("target") == target.id, "The ledger records the actual revive target")
	healer.inter = false
	sim.tick_players(0.05)
	recorder._observe_rescues()
	_check(recorder.rescue_attempts.is_empty(), "An interrupted rescue clears the attempt")
	healer.inter = true
	for i in 11:
		if target.state == 1:
			sim.interact(healer, 1.0)
	recorder._observe_rescues()
	recorder._observe_rescues()
	_check(recorder.rescue_counts.downed == 1 and recorder.rescue_counts.rescued_from_feasible == 1 and recorder.rescue_attempts.is_empty(), "A completed rescue is attributed to its original down event exactly once")
	target.state = 1
	target.bleed = 1
	_check(squad.rescue_estimate(sim, healer, target).reason == "bleed_deadline", "The estimate explains a rescue that cannot beat bleedout")
	target.bleed = 30.0
	recorder._observe_rescues()
	var scout: Dictionary = sim.players[1]
	scout.pos = target.pos
	scout.atk = false
	scout.inter = true
	sim.interact(scout, 20.0)
	recorder._observe_rescues()
	_check(recorder.rescue_counts.rescued_before_bleedout == 2 and recorder.rescue_counts.rescued_from_feasible == 1, "A Scout revive counts for the team but not for the bot success rate")
	recorder.free()


func _check(ok: bool, what: String) -> void:
	if not ok:
		failures += 1
		push_error(what)
