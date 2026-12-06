extends RefCounted

const T := GameSim.T
const BENCH := GameSim.WORKBENCH_POS + Vector2(0, 24)
const STORAGE := GameSim.STORAGE_POS + Vector2(0, 24)
const SEARCH_RADIUS := 10.0 * T
static var CHEST_KEY := GameSim.recipe_idx("chest_key")
const REPAIR_AT := 0.95
const MODEL_WAIT_MS := 2500

var advice: Callable
var model_first := false
var local_survival := false
var trace_rescue := false
var _engagements := {}
var decision_wait_budget_ms := MODEL_WAIT_MS
var jobs := {}
var metrics := {}
var _seen := {}
var _visited := {}
var _blocked := {}
var _plans: Array[Dictionary] = []
var _event := []
var _urgent_doors := []
var _revision := 0
var _next_check := 0.0
var _bad_job := ""
var _choice_consumed := false
var _decision_deadline := 0
var _committed_until := 0.0
var _logged_blocker := ""


func reset() -> void:
	jobs.clear()
	_engagements.clear()
	metrics.clear()
	_seen.clear()
	_visited.clear()
	_blocked.clear()
	_plans.clear()
	_event.clear()
	_urgent_doors.clear()
	_revision += 1
	_next_check = 0.0
	_bad_job = ""
	_choice_consumed = false
	_decision_deadline = 0
	_committed_until = 0.0


func decision_pending() -> bool:
	return model_first and not _choice_consumed and _decision_deadline > 0


func update(sim) -> void:
	if sim.clock >= _next_check or _event.is_empty() or sim.k != _event[0] or sim.phase != _event[1]:
		_next_check = sim.clock + 0.5
		var crew: Array = sim.players.values().filter(func(p): return p.bot and not p.get("replacement", false) and p.state == 0)
		if crew.is_empty():
			jobs.clear()
			_plans.clear()
			_decision_deadline = 0
			return
		var doors := _lanes(sim)
		var alerts := doors.duplicate()
		alerts.sort_custom(func(a, b): return a.id < b.id)
		var prepared := []
		if sim.phase == "day":
			for p in crew:
				prepared.append([p.role == 2 and sim.count(p, "wood") >= _wood_goal(sim), p.armour > 0, p.hp >= 0.55 * p.maxhp])
		var event := [sim.k, sim.phase, sim.supplies_got(), sim.radio_built, sim.boss_spawned, _day_left(sim) <= 35.0,
			crew.map(func(p): return p.id), sim.players.values().filter(func(p): return p.state != 0).map(func(p): return [p.id, p.state]),
			alerts.map(func(d): return [d.id, d.hp <= 0, d.hp < 0.45 * GameSim.DOOR_HP, d.hp <= REPAIR_AT * GameSim.DOOR_HP, d.pressure >= 3, d.pad_clear]),
			prepared, _human_at_radio(sim)]
		if model_first:
			event.append(_tactical_event(sim, crew))
		var door_safety := _door_safety(sim) if model_first else []
		var urgent := _event.is_empty() or event.slice(0, 8) != _event.slice(0, 8) or door_safety != _urgent_doors
		var can_replan: bool = not model_first or urgent or not decision_pending() and (not _bad_job.is_empty() or sim.clock >= _committed_until)
		if can_replan and (event != _event or not _bad_job.is_empty()):
			if decision_pending():
				_count("decision_superseded")
			_event = event
			_urgent_doors = door_safety
			_bad_job = ""
			_revision += 1
			_choice_consumed = false
			_decision_deadline = 0
			for key in _blocked.keys():
				if _blocked[key] < sim.k:
					_blocked.erase(key)
			_plans = _options(sim, crew, doors)
			if trace_rescue and (event[7].any(func(row): return row[1] == 1) or
					not event[7].is_empty() and crew.any(func(p): return sim.count(p, "revive") > 0)):
				print("BOT_RESCUE_OPTIONS ", JSON.stringify({"revision": _revision, "clock": sim.clock,
					"choices": _plans.map(func(option): return option.jobs)}))
			_logged_blocker = ""
			if _plans.size() > 1 and advice.is_valid():
				_count("decision_opportunities")
				if model_first:
					_decision_deadline = Time.get_ticks_msec() + decision_wait_budget_ms
			if not decision_pending():
				_apply(sim, _plans[0], "local")
	if _choice_consumed or _plans.size() < 2 or not advice.is_valid():
		return
	if decision_pending() and Time.get_ticks_msec() >= _decision_deadline:
		_choice_consumed = true
		var reason := _logged_blocker if not _logged_blocker.is_empty() else "deadline"
		_count("fallback_" + reason)
		print("BOT_SQUAD_FALLBACK ", JSON.stringify({"revision": _revision, "reason": reason, "clock": sim.clock}))
		for option in _plans:
			if _can_switch(sim, option.jobs):
				_apply(sim, option, "fallback")
				break
		_committed_until = sim.clock + 3.0
		return
	var context := [sim.get_instance_id(), _revision]
	var choice: int = advice.call(context, match_context.bind(sim), _plans)
	if choice < 0 or choice >= _plans.size():
		return
	var offered: Dictionary = _plans[choice]
	# Recheck at the point of use. A channel already in progress stays with its current owner.
	var blocker := "door_state_changed" if model_first and _door_safety(sim) != _urgent_doors else _switch_blocker(sim, offered.jobs)
	if (model_first or _bad_job.is_empty()) and _event[0] == sim.k and _event[1] == sim.phase and _event[2] == sim.supplies_got() and blocker.is_empty():
		_choice_consumed = true
		_committed_until = sim.clock + 3.0
		_apply(sim, offered, "openrouter")
	elif not blocker.is_empty() and _logged_blocker.is_empty():
		_logged_blocker = blocker
		_count("reply_blocked_" + blocker)
		print("BOT_SQUAD_BLOCKED ", JSON.stringify({"revision": _revision, "reason": blocker, "clock": sim.clock}))


func _door_safety(sim) -> Array:
	return sim.active.map(func(id): return [id, sim.doors[id] <= 0, sim.doors[id] < 0.45 * GameSim.DOOR_HP])


func match_context(sim: GameSim) -> Dictionary:
	var parts := []
	for i in sim.rescue_components.size():
		if sim.rescue_components[i] > 0:
			parts.append(GameSim.SUPPLY_NAMES[i])
	var doors := _lanes(sim, true).map(func(lane):
		var id: int = lane.id
		return {"door": GameSim.DOOR_NAMES[id], "hp": lane.hp, "max_hp": GameSim.DOOR_HP,
			"attacked_lane": id in sim.active, "breach_open": sim.doors[id] <= 0,
			"repair_block_seconds": ceili(maxf(0.0, sim.door_pause[id])),
			"enemies_within_six_tiles": lane.pressure, "human_defenders": lane.human_defenders})
	var slots: Array = [] if _plans.is_empty() else _plans[0].jobs.keys()
	var crew := []
	for p: Dictionary in sim.players.values():
		var row := {"role": GameSim.ROLES[p.role], "human": not p.bot,
			"status": ["standing", "downed", "dead"][p.state], "hp": roundi(p.hp), "max_hp": roundi(p.maxhp),
			"seconds_to_outpost_estimate": ceili(_return_time(sim, p)), "activity": p.get("activity", "")}
		if p.state == 1:
			row.bleed_seconds_left = ceili(p.bleed)
		if p.state == 0:
			row.weapon = sim.weapon_of(p)
			row.armour_tier = p.armour
			row.supplies = {}
			for item in ["wood", "stone", "herb", "bandage", "chest_key", "revive", "hammer", "repair_kit"]:
				var amount: int = sim.count(p, item)
				if amount > 0:
					row.supplies[item] = amount
			if p.role == 1:
				row.healing_flasks = sim.count(p, "healing_flask")
		var slot := slots.find(p.id)
		if slot >= 0:
			row.crew_slot = slot + 1
			row.assignment = jobs.get(p.id, {}).get("kind", "")
		crew.append(row)
	var state := {"phase": sim.phase, "day": sim.k, "difficulty": GameSim.MODES[sim.mode],
		"match_seconds_elapsed": floori(sim.clock), "phase_seconds_left": ceili(maxf(0.0, sim.t)),
		"radio": {"parts_found": parts, "assembled": sim.radio_built,
			"assembly_in_progress": sim.radio_builder != null},
		"generator": {"hp": roundi(sim.base_hp), "max_hp": GameSim.BASE_HP, "enemies_inside": sim.enemy_inside()},
		"doors": doors, "crew": crew}
	if sim.phase == "day":
		state.day_seconds_until_dusk = ceili(_day_left(sim))
		state.shared_wood = GameSim.count_in(sim.storage, "wood")
	if model_first:
		state.decision_mode = "openrouter-first"
	if sim.phase == "night":
		state.night = {"seconds_elapsed": floori(sim.elapsed), "quota": sim.night_quota, "enemies_defeated": sim.night_killed()}
	if sim.boss_night:
		var boss = sim.boss()
		state.boss = {"announced": GameSim.boss_title(sim.boss_kind_for(sim.k)),
			"status": "defeated" if sim.phase == "night" and sim.boss_down_tonight else ("active" if boss != null else "pending")}
		if boss != null:
			state.boss.hp = roundi(boss.hp)
			state.boss.max_hp = roundi(boss.maxhp)
			state.boss.lane = GameSim.DOOR_NAMES[boss.door]
	if sim.k == 5:
		state.extraction = {"extension_seconds_left": ceili(sim.ext) if sim.ext >= 0 else null, "pads": []}
		for id in GameSim.DOOR_NAMES.size():
			state.extraction.pads.append({"pad": GameSim.DOOR_NAMES[id], "clear": sim.pad_is_clear(id),
				"uninterrupted_clear_seconds": floori(sim.pad_clear[id])})
	return state


func _can_switch(sim, proposed: Dictionary) -> bool:
	return _switch_blocker(sim, proposed).is_empty()


func _switch_blocker(sim, proposed: Dictionary) -> String:
	if sim.players.values().any(func(p): return p.state == 0 and p.bot and not p.get("replacement", false) and not proposed.has(p.id)):
		return "crew_changed"
	for id in proposed:
		var p: Variant = sim.players.get(id)
		var job: Dictionary = proposed[id]
		if p == null or p.state != 0 or not p.bot or p.get("replacement", false):
			return "crew_changed"
		if job.kind == "continue":
			continue
		if not _valid(sim, p, job):
			return "mission_invalid"
		if _job_key(jobs.get(id, {})) != _job_key(job) and _channeling(sim, p):
			return "channel_busy"
	return ""


func _channeling(sim, p) -> bool:
	return p.craft_idx >= 0 or p.revive_p > 0 or p.unlock_chest >= 0 or sim.radio_builder == p.id or (
		model_first and (p.channel > 0 or p.get("repair_kit_t", 0.0) > 0))


func _tactical_event(sim, crew: Array) -> Array:
	return crew.map(func(p):
		var nearby = _near_foe(sim, p)
		return [nearby != null, p.hp < 0.65 * p.maxhp, _channeling(sim, p),
			sim.count(p, "bandage") > 0, sim.count(p, "herb") >= GameSim.RECIPES[GameSim.recipe_idx("healing_flask")][1].herb, sim.count(p, "wood") >= _wood_goal(sim), sim.count(p, "healing_flask") > 0])


func _near_foe(sim, p):
	return Bots.foe(sim, p, p.pos)

func _enemy(sim, id: int):
	for enemy in sim.enemies:
		if enemy.id == id and enemy.hp > 0:
			return enemy
	return null


func _tactical_options(sim, p: Dictionary, base: Dictionary, doors: Array, options: Array[Dictionary]) -> void:
	var foe = _near_foe(sim, p)
	var near: float = INF if foe == null else p.pos.distance_to(foe.pos)
	if foe != null:
		_offer(options, base, p, {"kind": "fight", "target": foe.id, "enemy_hp": roundi(foe.hp),
			"boss": foe.type == GameSim.BOSS, "distance_tiles": roundi(near / T)}, 31.0)
		var safe_lane: int = -1 if sim.phase == "day" else doors.back().id
		_offer(options, base, p, {"kind": "retreat", "target": safe_lane}, 20.0 + 18.0 * float(p.hp < 0.65 * p.maxhp))
		if near <= 5.0 * T:
			_offer_item(sim, options, base, p, "poison_flask", "enemy", foe.id, 35.0)
		if near <= 7.0 * T and sim.count(p, "bow") + sim.count(p, "starter_bow") > 0:
			_offer_item(sim, options, base, p, "explosive_arrow", "enemy", foe.id, 35.0)
		if near <= 2.5 * T and foe.type != GameSim.BOSS:
			_offer_item(sim, options, base, p, "vine_trap", "self", p.id, 30.0)
		if p.hp < 0.65 * p.maxhp:
			_offer_item(sim, options, base, p, "haste_tonic", "self", p.id, 33.0)
	if near > 3.0 * T and p.hp < 0.7 * p.maxhp:
		_offer_item(sim, options, base, p, "bandage", "self", p.id, 40.0)
	for ally: Dictionary in sim.players.values():
		if ally.state == 0 and ally.hp < 0.7 * ally.maxhp and p.pos.distance_to(ally.pos) <= 3.0 * T:
			_offer_item(sim, options, base, p, "healing_flask", "ally", ally.id, 40.0)
	for door: Dictionary in doors:
		if p.role != 2 or door.hp > 0.85 * GameSim.DOOR_HP:
			continue
		if sim.phase == "day" and _repairable(sim, p, door.id):
			_offer(options, base, p, {"kind": "repair", "target": door.id, "kits_available": sim.count(p, "repair_kit")}, 39.0)
		if p.pos.distance_to(GameSim.DOOR_POS[door.id]) <= 3.0 * T:
			_offer_item(sim, options, base, p, "repair_kit", "door", door.id, 41.0)
	if sim.phase == "day":
		_craft_options(sim, p, base, options)


func _craft_options(sim, p: Dictionary, base: Dictionary, options: Array[Dictionary]) -> void:
	var priorities := {}
	if p.role == 2 and sim.base_hp <= GameSim.BASE_HP - 100:
		priorities[GameSim.recipe_idx("repair_kit")] = 62.0
	if sim.count(p, "bandage") < 2:
		priorities[GameSim.recipe_idx("bandage")] = 38.0
	if p.armour == 0:
		priorities[GameSim.recipe_idx("light_armour")] = 37.0
	if sim.unlock >= 1 and sim.count(p, "long_spear") == 0:
		priorities[GameSim.recipe_idx("long_spear")] = 39.0
	if sim.unlock >= 1 and p.role == 2 and sim.count(p, "repair_kit") == 0 and sim.count(p, "titanium") >= 1:
		priorities[GameSim.recipe_idx("repair_kit")] = 42.0
	if sim.players.values().any(func(q): return q.state == 2) and sim.count(p, "revive") == 0 and sim.count(p, "titanium") >= 4:
		priorities[GameSim.recipe_idx("revive")] = 50.0
	for id in priorities:
		var recipe: Array = GameSim.RECIPES[id]
		var role: int = SimPlayers.craft_role(recipe)
		if (int(recipe[2]) != 3 and int(recipe[2]) > sim.unlock) or (role >= 0 and p.role != role):
			continue
		var seconds: float = _travel(sim, p, BENCH) + sim.player_craft_duration(p, id)
		for item in recipe[1]:
			seconds += 5.0 * maxi(0, int(recipe[1][item]) - sim.craft_have(p, item))
		if seconds + 5.0 < _day_left(sim):
			_offer(options, base, p, {"kind": "craft", "target": id, "recipe": recipe[0],
				"cost": recipe[1], "estimated_seconds": ceili(seconds)}, priorities[id] - 0.2 * seconds)


func _offer_item(sim, options: Array[Dictionary], base: Dictionary, p: Dictionary, item: String, recipient: String, id: int, score: float) -> void:
	var job := {"kind": "item", "target": id, "item": item, "recipient": recipient}
	if not _item_aim(sim, p, job).is_finite():
		return
	if recipient == "ally":
		job.recipient_role = GameSim.ROLES[sim.players[id].role]
	elif recipient == "door":
		job.door_name = GameSim.DOOR_NAMES[id]
	_offer(options, base, p, job, score)


func _item_aim(sim, p, job: Dictionary) -> Vector2:
	var item: String = job.item
	if sim.count(p, item) <= 0:
		return Vector2.INF
	if item == "healing_flask" and not SimTacticalItems.bot_can_throw_heal(sim, p, p.pos + (Vector2(sim.players.get(job.target, p).pos) - Vector2(p.pos)).limit_length(5.5 * T)):
		return Vector2.INF
	if item == "bandage":
		var foe = _near_foe(sim, p)
		return p.pos if p.hp < p.maxhp and (foe == null or p.pos.distance_to(foe.pos) > 3.0 * T) else Vector2.INF
	if (p.inside and item != "repair_kit") or p.get("item_cd", 0.0) > sim.clock:
		return Vector2.INF
	match job.recipient:
		"ally":
			var ally = sim.players.get(job.target)
			return ally.pos if ally != null and ally.state == 0 and ally.hp < ally.maxhp and p.pos.distance_to(ally.pos) <= 5.5 * T and sim.line_clear(p.pos, ally.pos) else Vector2.INF
		"enemy":
			var foe = _enemy(sim, job.target)
			var limit := 5.0 * T if item == "poison_flask" else 7.0 * T
			return foe.pos if foe != null and p.pos.distance_to(foe.pos) <= limit and sim.line_clear(p.pos, foe.pos) else Vector2.INF
		"door":
			var pos: Vector2 = GameSim.DOOR_POS[job.target]
			return pos if p.role == 2 and p.pos.distance_to(pos) <= 3.0 * T and sim.field_door_cap(job.target) > sim.doors[job.target] else Vector2.INF
	return p.pos


func _valid(sim, p, job: Dictionary) -> bool:
	match job.kind:
		"radio":
			return sim.phase == "day" and sim.supplies_got() == 3 and not sim.radio_built and (
				sim.radio_builder == p.id or sim.radio_builder == null and not _human_at_radio(sim)) and (
			sim.radio_parts_placed.count(1) == 3 or p.inv.any(func(slot): return slot != null and slot[0] in GameSim.COMPONENT_IDS))
		"expedition":
			if sim.phase != "day" or sim.radio_built or sim.supplies_got() == 3:
				return false
			var chest = sim.chest_by_id(job.get("chest", -1))
			return _day_left(sim) > _return_time(sim, p) + 8.0 and not _visited.has(job.target) and (
				chest == null or _can_unlock(sim, p, chest))
		"repair":
			return _repairable(sim, p, job.target)
		"rescue":
			return _rescue_time(sim, p, sim.players.get(job.target)) < INF
		"guard", "cover":
			return sim.phase != "day" and job.target in sim.active
		"hold", "retreat":
			return true
		"fight":
			var enemy = _enemy(sim, job.target)
			return enemy != null and p.pos.distance_to(enemy.pos) <= Bots.LEASH and Bots.team_sees_enemy(sim, enemy)
		"craft":
			var recipe: Array = GameSim.RECIPES[job.target]
			var role: int = SimPlayers.craft_role(recipe)
			return sim.phase == "day" and _day_left(sim) > _return_time(sim, p) and (recipe[2] == 3 or recipe[2] <= sim.unlock) and (role < 0 or p.role == role)
		"item":
			return _item_aim(sim, p, job).is_finite()
	return sim.phase == "day"


func _options(sim, crew: Array, doors: Array) -> Array[Dictionary]:
	var base := {}
	for i in crew.size():
		var p: Dictionary = crew[i]
		var job: Dictionary
		if sim.phase == "day":
			job = {"kind": "prepare", "target": -1, "repair_wood_goal": _wood_goal(sim) if p.role == 2 else 0}
			if model_first:
				var material := "wood" if p.role == 2 else "herb"
				var goal := _wood_goal(sim) if p.role == 2 else int(GameSim.RECIPES[GameSim.recipe_idx("healing_flask")][1].herb)
				job = {"kind": "stockpile", "target": -1, "material": material, "goal": goal} if sim.count(p, material) < goal else {"kind": "hold", "target": -1}
		else:
			job = {"kind": "guard", "target": doors[i % doors.size()].id}
		if model_first and _channeling(sim, p):
			job = {"kind": "continue", "target": -1, "active_task": jobs.get(p.id, {}).get("kind", p.get("activity", ""))}
		job.role = GameSim.ROLES[p.role]
		base[p.id] = job
	var options: Array[Dictionary] = []
	if sim.phase == "day":
		for p: Dictionary in crew:
			if _valid(sim, p, {"kind": "radio"}):
				var seconds := _travel(sim, p, BENCH) + SimSupplies.RADIO_BUILD_TIME
				if seconds < _day_left(sim):
					_offer(options, base, p, {"kind": "radio", "target": -1, "seconds": ceili(seconds)}, 120.0 - seconds)
			elif not sim.radio_built and sim.supplies_got() < 3 and p.hp >= 0.55 * p.maxhp:
				var trip := _expedition(sim, p)
				if not trip.is_empty():
					var pressure: float = 18.0 if p.role == 2 and (sim.count(p, "wood") < _wood_goal(sim) or sim.base_hp < 0.8 * GameSim.BASE_HP) else 0.0
					_offer(options, base, p, trip, 62.0 + 10.0 * sim.supplies_got() + (18.0 if sim.k >= 4 else 0.0) - 0.35 * trip.seconds - pressure)
			if model_first:
				_rescue_options(sim, p, base, doors[0].id, options)
		_add_option(options, base, 25.0 if sim.base_hp >= 0.7 * GameSim.BASE_HP else 43.0)
	else:
		_add_option(options, base, 20.0)
		for p: Dictionary in crew:
			_rescue_options(sim, p, base, doors[0].id, options)
			for door: Dictionary in doors:
				if _repairable(sim, p, door.id) and door.hp <= REPAIR_AT * GameSim.DOOR_HP:
					var repair := {"kind": "repair", "target": door.id, "estimated_travel_seconds": ceili(_travel(sim, p, GameSim.DOOR_POS[door.id])),
						"kits_available": sim.count(p, "repair_kit")}
					_offer(options, _cover(base, p.id, door.id), p, repair, 25.0 + (1.0 - door.hp / GameSim.DOOR_HP) * 38.0 - 2.0 * door.pressure)
		if crew.size() >= 2 and doors.size() >= 2 and base[crew[1].id].kind == "guard":
			var reinforce := base.duplicate(true)
			# Double up only when pressure justifies leaving another lane with less coverage.
			reinforce[crew[1].id] = {"kind": "cover", "target": doors[0].id, "role": GameSim.ROLES[crew[1].role]}
			_add_option(options, reinforce, 16.0 + 2.0 * doors[0].pressure)
			if model_first and base[crew[0].id].kind == "guard":
				var swap := base.duplicate(true)
				swap[crew[0].id].target = base[crew[1].id].target
				swap[crew[1].id].target = base[crew[0].id].target
				_add_option(options, swap, 19.0, "swap_lanes")
	if model_first:
		for p: Dictionary in crew:
			_tactical_options(sim, p, base, doors, options)
	options.sort_custom(func(a, b): return a.score > b.score)
	if model_first:
		# Keep one choice per tactical purpose before adding near-duplicate role or lane variants.
		var shortlisted: Array[Dictionary] = [options[0]]
		var purposes := [options[0].get("purpose", "team")]
		for option in options:
			var purpose: String = option.get("purpose", "team")
			if purpose not in purposes and shortlisted.size() < 8:
				shortlisted.append(option)
				purposes.append(purpose)
		for option in options:
			if shortlisted.size() >= 8:
				break
			if option not in shortlisted:
				shortlisted.append(option)
		return shortlisted
	return options.slice(0, 4)


func _rescue_options(sim, p: Dictionary, base: Dictionary, lane: int, options: Array[Dictionary]) -> void:
	for q: Dictionary in sim.players.values():
		var time := _rescue_time(sim, p, q)
		if time < INF:
			var covered := base if sim.phase == "day" else _cover(base, p.id, lane)
			_offer(options, covered, p, {"kind": "rescue", "target": q.id, "door": lane,
				"seconds": ceili(time), "role_to_save": GameSim.ROLES[q.role], "requires_revival_kit": q.state == 2,
				"bleed_seconds_left": ceili(q.bleed) if q.state == 1 else null}, 60.0 - time - 4.0 * _threats(sim, q.pos))


func _cover(base: Dictionary, actor: int, lane: int) -> Dictionary:
	var plan := base.duplicate(true)
	for id in plan:
		if id != actor and base[id].kind != "continue":
			plan[id] = {"kind": "cover", "target": lane, "role": base[id].role}
			break
	return plan


func _offer(options: Array[Dictionary], base: Dictionary, p: Dictionary, job: Dictionary, score: float) -> void:
	if base[p.id].kind == "continue" or _blocked.has([p.id, _job_key(job)]):
		return
	var proposed := base.duplicate(true)
	proposed[p.id] = job
	job.role = GameSim.ROLES[p.role]
	_add_option(options, proposed, score, job.kind)


func _add_option(options: Array[Dictionary], proposed: Dictionary, score: float, purpose := "team") -> void:
	if options.any(func(option): return option.jobs == proposed):
		return
	var summary := []
	for id in proposed:
		var job: Dictionary = proposed[id]
		var row := job.duplicate()
		row.erase("pos")
		row.erase("chest")
		row.crew_slot = summary.size() + 1
		if job.kind in ["guard", "cover", "repair"]:
			row.target = GameSim.DOOR_NAMES[job.target]
		if job.kind == "rescue":
			row.door = GameSim.DOOR_NAMES[job.door]
			row.erase("target")
		if job.kind == "expedition":
			row.erase("target")
		if job.kind in ["fight", "item", "craft"]:
			row.erase("target")
		if job.kind == "retreat" and job.target >= 0:
			row.target = GameSim.DOOR_NAMES[job.target]
		summary.append(row)
	options.append({"jobs": proposed, "summary": summary, "score": score, "purpose": purpose})


func _apply(sim, offer: Dictionary, source: String) -> void:
	if _plans.size() > 1:
		print("BOT_SQUAD_PLAN ", JSON.stringify({"source": source, "clock": int(sim.clock),
			"revision": _revision, "choice": _plans.find(offer), "local_choice": 0}))
	var next := {}
	for id in offer.jobs:
		var job: Dictionary = offer.jobs[id]
		if job.kind == "continue":
			if jobs.has(id):
				next[id] = jobs[id]
			continue
		if _job_key(jobs.get(id, {})) == _job_key(job):
			next[id] = jobs[id]
			continue
		next[id] = job.duplicate()
		next[id].source = source
		_count("started_" + job.kind)
		print("BOT_SQUAD_TASK ", JSON.stringify({"source": source, "day": sim.k, "phase": sim.phase, "clock": int(sim.clock),
			"role": GameSim.ROLES[sim.players[id].role], "task": job.kind, "target": job.target}))
		if source == "openrouter":
			_count("changed_by_openrouter")
	jobs = next
	if source == "openrouter":
		_count("plans_from_openrouter")


func _job_key(job: Dictionary) -> String:
	return "%s:%s:%s" % [job.get("kind", ""), job.get("target", -1), job.get("item", job.get("material", ""))]


func _day_left(sim) -> float:
	if sim.phase != "day":
		return 0.0
	if sim.early_dusk_vote_met():
		return maxf(0.0, sim.t - (GameSim.DAY_MAX - GameSim.DAY_MIN))
	return sim.t


func _travel(sim, p, to: Vector2) -> float:
	# shortcut: use a detour margin around scenery and bridges, refine against route length if playtests miss dusk.
	return Vector2(p.pos).distance_to(to) * 1.5 / sim.player_speed(p)


func _return_time(sim, p) -> float:
	return _travel(sim, p, Vector2.ZERO)


func _threats(sim, pos: Vector2) -> int:
	var count := 0
	for e in sim.enemies:
		if Vector2(e.pos).distance_squared_to(pos) <= (6.0 * T) ** 2:
			count += 1
	return count


func _lanes(sim, all_doors: bool = false) -> Array[Dictionary]:
	var rows: Array[Dictionary] = []
	for id in range(GameSim.DOOR_NAMES.size()) if all_doors else sim.active:
		var pos: Vector2 = GameSim.DOOR_POS[id]
		var covered: int = sim.players.values().filter(func(p): return not p.bot and p.state == 0 and p.pos.distance_to(pos) < 6.0 * T).size()
		var pressure := _threats(sim, pos)
		var boss = sim.boss()
		var boss_attack: bool = boss != null and boss.door == id
		var pad_clear: bool = sim.k != 5 or sim.pad_is_clear(id)
		rows.append({"id": id, "hp": roundi(sim.doors[id]), "pressure": pressure, "human_defenders": covered, "pad_clear": pad_clear, "boss_lane": boss_attack,
			"priority": pressure * 2.0 + 5.0 * (1.0 - sim.doors[id] / GameSim.DOOR_HP) - 3.0 * covered + (0.0 if pad_clear else 4.0) + (5.0 if boss_attack else 0.0)})
	if rows.is_empty():
		rows.append({"id": 0, "hp": roundi(sim.doors[0]), "pressure": 0, "human_defenders": 0, "pad_clear": true, "priority": 0.0})
	rows.sort_custom(func(a, b): return a.priority > b.priority)
	return rows


func _repairable(sim, p, door: int) -> bool:
	return p.role == 2 and sim.count(p, "repair_kit") > 0 and sim.door_pause[door] <= 0 and sim.field_door_cap(door) > sim.doors[door] + 1.0


func rescue_estimate(sim, p, q) -> Dictionary:
	if q == null or q.id == p.id or q.state == 0:
		return {"reason": "no_target"}
	var reach: float = (200.0 if int(q.state) == 2 or sim.phase == "day" else 25.0) * T
	if Vector2(p.pos).distance_to(Vector2(q.pos)) > reach:
		return {"reason": "outside_rescue_reach"}
	if q.state == 2 and sim.count(p, "revive") == 0:
		return {"reason": "no_kit"}
	if sim.phase == "night" and GameSim.inside_base(q.pos) != GameSim.inside_base(p.pos) and not sim.any_breach():
		return {"reason": "closed_wall"}
	var duration := SimPlayers.REVIVE_KIT_TIME if q.state == 2 else (10.0 if p.role == 1 else 20.0)
	if model_first and p.revive_p > 0 and p.activity == "revive" and p.activity_target == q.pos:
		duration *= 1.0 - p.revive_p
	var seconds: float = _travel(sim, p, q.pos) + duration
	return {"seconds": seconds, "reason": "" if q.state == 2 or seconds + 1.0 < q.bleed else "bleed_deadline"}


func _rescue_time(sim, p, q) -> float:
	var estimate := rescue_estimate(sim, p, q)
	return estimate.seconds if estimate.reason.is_empty() else INF


func _observe(sim, p) -> void:
	for c in sim.exploration_chests:
		if p.pos.distance_squared_to(c.pos) <= SEARCH_RADIUS * SEARCH_RADIUS and sim.line_clear(p.pos, c.pos):
			_seen[c.id] = true


func _human_at_radio(sim) -> bool:
	return sim.phase == "day" and sim.supplies_got() == 3 and not sim.radio_built and sim.players.values().any(
		func(p): return not p.bot and p.state == 0 and p.inter and p.craft_idx < 0 and SimSupplies.at_radio(sim, p))


func _can_unlock(sim, bot, chest) -> bool:
	if chest.opened:
		return chest.slots.any(func(slot): return slot != null and slot[0] in GameSim.COMPONENT_IDS and Bots._find_inv_slot_for(bot, slot[0], true) >= 0)
	if chest.unlocker != null:
		return chest.unlocker == bot.id
	return not sim.players.values().any(func(p): return not p.bot and p.inter and sim.in_chest_reach(p, chest) and sim.count(p, "chest_key") > 0)


func _expedition(sim, p) -> Dictionary:
	var best := {}
	var best_cost := INF
	_observe(sim, p)
	for landmark in IslandMap.landmarks:
		if landmark.id <= 4 or _visited.has(landmark.id):
			continue
		var pos: Vector2 = sim.world.lm_at.get(landmark.id, landmark.pos)
		var chest_id := -1
		var already_opened := false
		for id in _seen:
			var chest = sim.chest_by_id(id)
			if chest.landmark != landmark.id:
				continue
			already_opened = not _can_unlock(sim, p, chest)
			if not already_opened:
				chest_id = chest.id
				pos = chest.pos
			break
		if already_opened or _blocked.has([p.id, _job_key({"kind": "expedition", "target": landmark.id})]):
			continue
		var prep := 0.0
		if (chest_id < 0 or not sim.chest_by_id(chest_id).opened) and sim.count(p, "chest_key") == 0:
			prep = _travel(sim, p, BENCH) + GameSim.CRAFT_TIME + 7.0 * (
				maxi(0, int(GameSim.RECIPES[CHEST_KEY][1].wood) - sim.count(p, "wood")) + maxi(0, int(GameSim.RECIPES[CHEST_KEY][1].stone) - sim.count(p, "stone")))
		var return_seconds: float = pos.length() * 1.5 / sim.player_speed(p)
		var seconds: float = _travel(sim, p, pos) + prep + return_seconds + GameSim.CHEST_UNLOCK_TIME + (8.0 if chest_id < 0 else 0.0)
		var risk := _threats(sim, pos)
		var cost := seconds + 12.0 * risk
		if seconds + 8.0 < _day_left(sim) and cost < best_cost:
			best_cost = cost
			best = {"kind": "expedition", "target": landmark.id, "landmark": landmark.name, "chest": chest_id, "pos": pos,
				"seconds": ceili(seconds), "preparation_seconds": ceili(prep), "return_seconds": ceili(return_seconds),
				"known_unopened_chest": chest_id >= 0, "nearby_enemies": risk}
	return best


func _wood_goal(sim) -> int:
	var missing := 0.0
	for id in sim.active:
		missing = maxf(missing, GameSim.DOOR_HP - sim.doors[id])
	return clampi(maxi(6 + sim.k * 2, ceili(missing / 10.0)), 8, 30)


func assigned_door(p) -> int:
	var job: Dictionary = jobs.get(p.id, {})
	return int(job.get("door", job.target)) if job.get("kind") in ["guard", "cover", "repair", "rescue"] else -1


func protects_rescue(p, q) -> bool:
	for id in jobs:
		if id != p.id and jobs[id].kind == "rescue" and jobs[id].target == q.id:
			return true
	return false


func run_priority(sim, p, dt: float, near_enemy: float) -> bool:
	var job: Dictionary = jobs.get(p.id, {})
	if job.get("kind") not in ["repair", "rescue"] or near_enemy <= 2.5 * T or not _valid(sim, p, job):
		return false
	if job.kind == "repair":
		return GameSim.Bots.repair_door(sim, p, dt, job.target)
	var q: Dictionary = sim.players[job.target]
	p.revive_target = q.id
	return _interact_at(sim, p, job, q.pos, p.pos.distance_to(q.pos) <= T and sim.line_clear(p.pos, q.pos), dt)


func run(sim, p, dt: float) -> bool:
	var job: Dictionary = jobs.get(p.id, {})
	if job.is_empty():
		return false
	if p.craft_idx >= 0:
		return true
	if job.kind == "expedition":
		if _day_left(sim) <= _return_time(sim, p) + 8.0:
			job.returning = true
		if job.get("returning", false):
			if GameSim.wall_dist(p.pos) > 3.0 * T:
				return _go(sim, p, job, BENCH, dt)
			return _finish_job(p, job, "expedition_returned")
		if job.get("unlock_committed", false):
			return _trip(sim, p, job, dt)
	if not _valid(sim, p, job):
		return _finish_job(p, job, "")
	match job.kind:
		"radio":
			return Bots.deliver_radio_if_ready(sim, p, dt)
		"expedition":
			return _trip(sim, p, job, dt)
		"prepare":
			return _prepare(sim, p, job, dt)
	return false


func run_first(sim, p, post_: Vector2, foe, dt: float) -> void:
	var previous_foe = _engagements.get(p.id)
	_engagements.erase(p.id)
	if p.craft_idx >= 0 or p.channel > 0 or p.get("repair_kit_t", 0.0) > 0:
		return
	var job: Dictionary = jobs.get(p.id, {})
	var near: float = INF if foe == null else p.pos.distance_to(foe.pos)
	if local_survival and job.get("kind", "") in ["", "expedition", "stockpile", "hold", "craft"] and not _channeling(sim, p):
		var healing_count: int = sim.count(p, "healing_flask")
		var bandaging := Bots.heal_nearby(sim, p, near, true)
		if sim.count(p, "healing_flask") < healing_count:
			_survival_event(sim, p, job, "area_heal")
		if bandaging:
			_survival_event(sim, p, job, "bandage")
			job.erase("checked_at")
			return
		if near <= 2.5 * T:
			_engagements[p.id] = foe.id
			if previous_foe != foe.id:
				_survival_event(sim, p, job, "engage")
			job.erase("checked_at")
			GameSim.Bots.engage(sim, p, foe, dt)
			return
	if job.is_empty():
		if near <= T:
			GameSim.Bots.engage(sim, p, foe, dt)
		return
	if job.kind == "expedition":
		if sim.phase != "day":
			_finish_job(p, job, "")
			GameSim.Bots.move(sim, p, post_, dt)
			return
		if run(sim, p, dt):
			_execution_started(sim, p, job)
		return
	if not _valid(sim, p, job):
		_finish_job(p, job, "")
		return
	match job.kind:
		"fight":
			_execution_started(sim, p, job)
			GameSim.Bots.engage(sim, p, _enemy(sim, job.target), dt)
		"guard", "cover":
			_execution_started(sim, p, job)
			if foe == null:
				_go(sim, p, job, post_, dt)
			else:
				GameSim.Bots.engage(sim, p, foe, dt)
		"retreat", "hold":
			_execution_started(sim, p, job)
			var goal: Vector2 = BENCH
			if sim.phase != "day":
				var door: int = job.target if job.target >= 0 else sim.nearest_door(p.pos)
				goal = GameSim.DOOR_POS[door] + GameSim.DOOR_DIR[door] * T
			_go(sim, p, job, goal, dt)
		"item":
			_use_ordered_item(sim, p, job, near)
		"craft":
			if job.get("crafting", false):
				_finish_job(p, job, "")
			elif _gather_for_craft(sim, p, job, dt):
				_execution_started(sim, p, job)
		"stockpile":
			if sim.count(p, job.material) >= job.goal:
				_finish_job(p, job, "")
			elif _day_left(sim) <= _return_time(sim, p) + 8.0:
				_go(sim, p, job, BENCH, dt)
			elif _material(sim, p, job, job.material, dt):
				_execution_started(sim, p, job)
		"repair", "rescue":
			if run_priority(sim, p, dt, near):
				_execution_started(sim, p, job)
			elif near <= 2.5 * T:
				GameSim.Bots.engage(sim, p, foe, dt)
		_:
			if run(sim, p, dt):
				_execution_started(sim, p, job)


func _survival_event(sim, p, job: Dictionary, action: String) -> void:
	_count("survival_" + action)
	print("BOT_SURVIVAL ", JSON.stringify({"actor": p.id, "job": job.get("kind", "waiting"),
		"action": action, "clock": sim.clock, "hp": p.hp}))


func _gather_for_craft(sim, p, job: Dictionary, dt: float, recipe_id: int = -1) -> bool:
	var target: int = job.target if recipe_id < 0 else recipe_id
	var recipe: Array = GameSim.RECIPES[target]
	for item in recipe[1]:
		if sim.craft_have(p, item) < recipe[1][item]:
			return _material(sim, p, job, item, dt)
	var active := _craft(sim, p, job, target, dt)
	job.crafting = p.craft_idx == target
	return active


func _use_ordered_item(sim, p, job: Dictionary, near: float) -> void:
	var aim := _item_aim(sim, p, job)
	var used := false
	if job.item == "bandage":
		if near <= 3.0 * T:
			return
		sim.action(p.id, "bandage", 0)
		used = p.channel > 0
	else:
		used = sim.use_tactical_item(p, job.item, aim)
	if used:
		_execution_started(sim, p, job)
		_finish_job(p, job, "")
	else:
		_fail(sim, p, job)


func _execution_started(sim, p, job: Dictionary) -> void:
	if job.get("executing", false):
		return
	job.executing = true
	_count("executed_" + job.kind)
	if job.source == "openrouter":
		_count("executed_openrouter")
	print("BOT_SQUAD_EXECUTE ", JSON.stringify({"source": job.source, "revision": _revision, "clock": int(sim.clock),
		"role": GameSim.ROLES[p.role], "task": job.kind, "target": job.target}))


func _trip(sim, p, job: Dictionary, dt: float) -> bool:
	if sim.phase != "day" or _day_left(sim) <= _return_time(sim, p) + 4.0:
		job.returning = true
		return true
	if p.unlock_chest >= 0:
		job.unlock_started = true
		job.unlock_committed = true
		p.inter = true
		return true
	if job.get("unlock_committed", false):
		var open = sim.chest_by_id(p.open_chest)
		if sim.can_access_chest(p, open) and open.id == job.chest:
			for i in open.slots.size():
				var slot = open.slots[i]
				if slot != null and slot[0] in GameSim.COMPONENT_IDS:
					var destination := Bots._find_inv_slot_for(p, slot[0], true)
					if destination >= 0:
						var before: int = sim.count(p, slot[0])
						sim.move_slot(p, ["chest:" + str(open.id), i, "inv", destination])
						if sim.count(p, slot[0]) > before:
							_count("radio_parts_looted")
			if not open.slots.any(func(slot): return slot != null and slot[0] in GameSim.COMPONENT_IDS):
				_visited[job.target] = true
			if job.get("unlock_started", false):
				_count("chests_opened")
			job.returning = true
			return true
		job.erase("unlock_committed")
		job.erase("unlock_started")
	var target_chest = sim.chest_by_id(job.get("chest", -1))
	if (target_chest == null or not target_chest.opened) and sim.count(p, "chest_key") == 0:
		for resource in ["wood", "stone"]:
			if sim.craft_have(p, resource) < GameSim.RECIPES[CHEST_KEY][1][resource]:
				return _material(sim, p, job, resource, dt)
		if not sim.at_bench(p):
			return _go(sim, p, job, BENCH, dt)
		if sim.can_craft(p, CHEST_KEY, false):
			sim.craft(p, CHEST_KEY)
			return true
		return _fail(sim, p, job)
	_observe(sim, p)
	for id in _seen:
		var c = sim.chest_by_id(id)
		if c.landmark == job.target:
			if not _can_unlock(sim, p, c):
				return _finish_job(p, job, "expedition_reassigned")
			job.chest = c.id
			if sim.in_chest_reach(p, c):
				if c.opened:
					job.unlock_committed = true
				p.inter = true
				return true
			return _go(sim, p, job, c.pos, dt)
	var centre: Vector2 = job.pos
	var step: int = job.get("search_step", 0)
	var direction := (centre - Vector2.ZERO).normalized()
	var goal := centre - direction.rotated(float(step) * PI / 2.0) * 5.0 * T
	if p.pos.distance_to(goal) <= T:
		job.search_step = step + 1
		if step >= 3:
			return _fail(sim, p, job)
	return _go(sim, p, job, goal, dt)


func _prepare(sim, p, job: Dictionary, dt: float) -> bool:
	if _day_left(sim) <= _return_time(sim, p) + 10.0:
		return _go(sim, p, job, BENCH, dt) if GameSim.wall_dist(p.pos) > 3.0 * T else true
	if Bots.deliver_radio_if_ready(sim, p, dt):
		return true
	if p.role == 2:
		if sim.count(p, "repair_kit") > 0 and Bots.repair(sim, p, dt):
			return true
		if sim.base_hp <= GameSim.BASE_HP - 100 and sim.count(p, "repair_kit") == 0:
			return _gather_for_craft(sim, p, job, dt, GameSim.recipe_idx("repair_kit"))
		if sim.count(p, "wood") < _wood_goal(sim):
			for i in sim.storage.size():
				var slot = sim.storage[i]
				if slot != null and slot[0] == "wood" and _room_slot(sim, p.inv, "wood") >= 0:
					if not sim.at_storage(p):
						return _go(sim, p, job, STORAGE, dt)
					var dest := _room_slot(sim, p.inv, "wood")
					sim.move_slot(p, ["sto", i, "inv", dest])
					return true
			return _material(sim, p, job, "wood", dt)
	if sim.count(p, "bandage") < 2:
		if sim.craft_have(p, "herb") < GameSim.RECIPES[GameSim.recipe_idx("bandage")][1].herb:
			return _material(sim, p, job, "herb", dt)
		return _craft(sim, p, job, GameSim.recipe_idx("bandage"), dt)
	if p.armour == 0:
		var reserve := _wood_goal(sim) if p.role == 2 else 0
		if sim.craft_have(p, "wood") < reserve + GameSim.RECIPES[GameSim.recipe_idx("light_armour")][1].wood:
			return _material(sim, p, job, "wood", dt)
		return _craft(sim, p, job, GameSim.recipe_idx("light_armour"), dt)
	if sim.unlock >= 1 and sim.count(p, "long_spear") + sim.count(p, "stone_spear") == 0:
		var reserve := _wood_goal(sim) if p.role == 2 else 0
		for material in GameSim.RECIPES[GameSim.recipe_idx("long_spear")][1]:
			if sim.craft_have(p, material) < GameSim.RECIPES[GameSim.recipe_idx("long_spear")][1][material] + (reserve if material == "wood" else 0):
				return _material(sim, p, job, material, dt)
		return _craft(sim, p, job, GameSim.recipe_idx("long_spear"), dt)
	if p.role == 1:
		var herb_goal: int = GameSim.RECIPES[GameSim.recipe_idx("healing_flask")][1].herb
		if sim.count(p, "herb") < herb_goal + 2 and sim.count(p, "wood") < 6:
			return _material(sim, p, job, "herb" if sim.count(p, "herb") < herb_goal else "wood", dt)
		var before: int = sim.count(p, "herb") + sim.count(p, "wood")
		if Bots.deposit_surplus(sim, p, absi(p.id), 3, dt):
			if sim.count(p, "herb") + sim.count(p, "wood") < before:
				_count("supplies_deposited")
			return true
	return _go(sim, p, job, BENCH, dt)


func _room_slot(sim, slots: Array, item: String) -> int:
	for i in slots.size():
		var slot = slots[i]
		if slot == null or slot[0] == item and slot[1] < sim.stack_of(item):
			return i
	return -1


func _craft(sim, p, job: Dictionary, recipe: int, dt: float) -> bool:
	if not sim.at_bench(p):
		return _go(sim, p, job, BENCH, dt)
	if sim.can_craft(p, recipe, false):
		sim.craft(p, recipe)
		return true
	return _fail(sim, p, job)


func _material(sim, p, job: Dictionary, resource: String, dt: float) -> bool:
	var type: int = GameSim.RES.find(resource)
	var chosen: int = job.get("node", -1)
	if chosen < 0 or sim.nodes[chosen].type != type or sim.nodes[chosen].amount <= 0:
		var best := INF
		chosen = -1
		for i in sim.nodes.size():
			var node: Dictionary = sim.nodes[i]
			if node.type != type or node.amount <= 0 or _blocked.has([p.id, i]):
				continue
			if jobs.values().any(func(other): return not is_same(other, job) and other.get("node", -1) == i):
				continue
			var distance: float = p.pos.distance_squared_to(node.pos)
			if distance < best:
				best = distance
				chosen = i
		job.node = chosen
	if chosen < 0 or sim.room(p, resource) <= 0:
		return _fail(sim, p, job)
	var pos: Vector2 = sim.nodes[chosen].pos
	return _interact_at(sim, p, job, pos, p.pos.distance_to(pos) <= T and sim.line_clear(p.pos, pos, pos), dt)


func _interact_at(sim, p, job: Dictionary, pos: Vector2, in_range: bool, dt: float) -> bool:
	if not in_range:
		return _go(sim, p, job, pos, dt)
	job.erase("checked_at")
	p.aim = (pos - p.pos).angle()
	p.inter = true
	return true


func _go(sim, p, job: Dictionary, goal: Vector2, dt: float) -> bool:
	if p.pos.distance_to(goal) <= 0.35 * T:
		return true
	if job.get("checked_goal") != goal or not job.has("checked_at"):
		job.checked_at = sim.clock + 8.0
		job.checked_position = p.pos
		job.checked_goal = goal
	elif sim.clock >= job.checked_at:
		if p.pos.distance_to(job.checked_position) < 0.75 * T:
			return _fail(sim, p, job)
		job.erase("checked_at")
	GameSim.Bots.move(sim, p, goal, dt)
	return true


func _fail(sim, p, job: Dictionary) -> bool:
	if job.has("node"):
		_blocked[[p.id, job.node]] = sim.k
		job.erase("node")
	if job.kind != "prepare":
		_blocked[[p.id, _job_key(job)]] = sim.k
	return _finish_job(p, job, "stalled")


func _finish_job(p, job: Dictionary, outcome: String) -> bool:
	if not outcome.is_empty():
		_count(outcome)
	_bad_job = _job_key(job)
	jobs.erase(p.id)
	return false


func _count(event: String) -> void:
	metrics[event] = int(metrics.get(event, 0)) + 1
