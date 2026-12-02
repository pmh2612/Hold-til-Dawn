extends Node

const SEED := 37
const DAY_SECONDS := 60.0
const NIGHT_SECONDS := 95.0

class DrivenGame extends Main:
	var decision_lockstep := false
	var decision_wait_ms := 0
	var _wait_started_at := -1

	func _move(_dt: float) -> void:
		pass # The playtest driver submits the same authoritative input as the local player.

	func _physics_process(dt: float) -> void:
		if decision_lockstep and sim != null and sim.bot_squad.decision_pending():
			if _wait_started_at < 0:
				_wait_started_at = Time.get_ticks_msec()
			sim.bot_squad.update(sim)
			if sim.bot_squad.decision_pending():
				return
		if _wait_started_at >= 0:
			decision_wait_ms += Time.get_ticks_msec() - _wait_started_at
			_wait_started_at = -1
		super._physics_process(dt)

var game
var sim: GameSim
var mode := "legacy"
var match_seed := SEED
var full_match := false
var gather_goal := Vector2.INF
var gather_node := -1
var expedition_chest := -1
var latest_playing := {}
var previous_phase := ""
var previous_night := 0
var night_started_at := -1.0
var next_sample_at := 0.0
var before_night := {}
var batches := 0
var answers := 0
var accepted := 0
var timeouts := 0
var used := {}
var changed := {}
var latencies: Array[int] = []
var http_statuses := {}
var radio_at := -1
var dusk_preparations := []
var started_at_ms := 0
var player_states := {}
var rescue_attempts := {}
var feasible_when_downed := {}
var downs_by_actor := {}
var deaths_by_actor := {}
var rescue_counts := {"downed": 0, "feasible_at_down": 0, "rescued_before_bleedout": 0, "rescued_from_feasible": 0, "bot_revives_before_bleedout": 0}


func _ready() -> void:
	var args := OS.get_cmdline_user_args()
	for arg in args:
		var value: String = arg.trim_prefix("--seed=")
		if arg.begins_with("--seed=") and value.is_valid_int():
			match_seed = value.to_int()
	full_match = "--full-bot-playtest" in args
	var driven := full_match or "--bot-playtest" in args
	game = DrivenGame.new() if driven else Main.new()
	add_child(game)
	if driven:
		game.role_opt.selected = 0
	game.start_local()
	sim = game.sim
	sim.action(1, "add_bot", 0)
	sim.action(1, "add_bot", 0)
	if not driven:
		sim.action(1, "start", 0)
		set_physics_process(false)
		print("PLAYTEST SESSION STARTED: players=%d phase=%s" % [sim.players.size(), sim.phase])
		return
	var requested := OS.get_environment("HTD_BOT_SQUAD")
	if not requested.is_empty():
		var actual := "legacy"
		if sim.bot_squad != null:
			actual = "local" if game.get("bot_door_policy") == null else game.get("bot_door_policy").mode
			if sim.bot_squad.model_first:
				actual = "openrouter-survival" if sim.bot_squad.local_survival else "openrouter-first"
		if requested != actual:
			push_error("Playtest requested %s but configured %s. Check the mode, debug build and OpenRouter credential." % [requested, actual])
			set_physics_process(false)
			get_tree().quit(1)
			return
	if "--decision-lockstep" in args:
		if DisplayServer.get_name() != "headless" or sim.bot_squad == null or not sim.bot_squad.model_first:
			push_error("--decision-lockstep requires a headless model-first variant with a configured key")
			set_physics_process(false)
			get_tree().quit(1)
			return
		game.decision_lockstep = true
		sim.bot_squad.decision_wait_budget_ms = preload("res://src/ai/bot-door-policy.gd").SQUAD_INTERVAL_MS + preload("res://src/ai/bot-door-policy.gd").MAX_AGE_MS
	if DisplayServer.get_name() == "headless":
		game.hide()
		game.set_process(false)
		if "--fixed-fps" in OS.get_cmdline_args():
			Engine.max_fps = 0
	if full_match and "--double-speed" in args:
		Engine.time_scale = 2.0
		Engine.physics_ticks_per_second *= 2
	if "solo" in game:
		game.set("solo", true)
	sim.start_match(match_seed)
	if not full_match:
		# A day-three checkpoint exercises all three doors with the ordinary night director.
		sim.k = 3
		sim.unlock = 2
		sim.dawn()
	gather_goal = _gather_goal(sim.players[1].pos)
	if game.get("bot_door_policy"):
		mode = game.get("bot_door_policy").mode
		game.get("bot_door_policy").advice_used.connect(_advice_used)
		game.get("bot_door_policy").batch_completed.connect(_batch_completed)
	if sim.bot_squad != null:
		mode = "squad_" + ("local" if game.get("bot_door_policy") == null else game.get("bot_door_policy").mode)
		sim.bot_squad.trace_rescue = true
		sim.rescue_progress.connect(_rescue_progress)
		if sim.bot_squad.model_first:
			mode = "squad_openrouter-survival" if sim.bot_squad.local_survival else "squad_openrouter-first"
	started_at_ms = Time.get_ticks_msec()
	print("BOT_PLAYTEST_START ", JSON.stringify({"seed": match_seed, "mode": mode, "full_match": full_match,
		"lanes": sim.active, "display": DisplayServer.get_name(), "time_scale": Engine.time_scale, "decision_lockstep": game.decision_lockstep}))


func _physics_process(dt: float) -> void:
	if sim.bot_squad != null:
		_observe_rescues()
	if game.decision_lockstep and sim.bot_squad.decision_pending():
		return
	if not full_match and sim.phase == "day" and sim.clock >= DAY_SECONDS:
		before_night = _outcome()
		game.act("skip")
	if sim.phase == "night" and night_started_at < 0.0:
		night_started_at = sim.clock
	if sim.radio_built and radio_at < 0:
		radio_at = roundi(sim.clock)
	if sim.phase == "result" or (not full_match and night_started_at >= 0.0 and sim.clock - night_started_at >= NIGHT_SECONDS):
		_finish()
		return
	_drive_player(dt)
	if sim.clock >= next_sample_at or sim.phase != previous_phase or sim.k != previous_night:
		previous_phase = sim.phase
		previous_night = sim.k
		latest_playing = _outcome()
		if sim.phase == "dusk" and (dusk_preparations.is_empty() or dusk_preparations.back().night != sim.k):
			dusk_preparations.append(latest_playing)
		print("BOT_PLAYTEST_TICK ", JSON.stringify(latest_playing))
		next_sample_at = sim.clock + (30.0 if full_match else 15.0)


func _drive_player(dt: float) -> void:
	var player: Dictionary = sim.players[1]
	var pos: Vector2 = player.pos
	var door: int = sim.active[0]
	var goal: Vector2 = GameSim.DOOR_POS[door] + GameSim.DOOR_DIR[door] * 4 * GameSim.T
	if sim.phase == "day" and gather_goal.is_finite():
		goal = gather_goal
	if full_match:
		goal = _full_match_goal(player, goal)
	var aim := (goal - pos).angle()
	var attack := false
	var range_: float = 8.0 * GameSim.T
	for enemy: Dictionary in sim.enemies:
		var distance := pos.distance_to(enemy.pos)
		if distance < range_ and sim.line_clear(pos, enemy.pos):
			range_ = distance
			aim = (Vector2(enemy.pos) - pos).angle()
			attack = true
	var interact: bool = sim.phase == "day" and pos.distance_to(goal) <= GameSim.T
	if full_match:
		var chest = sim.chest_by_id(expedition_chest)
		if sim.phase == "day" and chest != null and goal == chest.pos:
			interact = sim.in_chest_reach(player, chest)
		if player.channel > 0 or player.craft_idx >= 0:
			goal = pos
			interact = false
			attack = false
	var next_pos := pos
	if not interact and pos.distance_to(goal) > 0.3 * GameSim.T:
		var waypoint: Vector2 = GameSim.Bots.waypoint(sim, pos, goal)
		waypoint = sim.navigate(pos, waypoint, 0.3 * GameSim.T, false)
		next_pos = pos.move_toward(waypoint, sim.player_speed(player) * dt)
	sim.input(1, next_pos, aim, attack, interact and not attack, false, player.tp, player.input_sequence + 1)
	game.local_pos = player.pos


func _full_match_goal(player: Dictionary, guard_post: Vector2) -> Vector2:
	var pos: Vector2 = player.pos
	if player.hp < 0.5 * player.maxhp and player.channel <= 0 and sim.count(player, "bandage") > 0:
		game.act("bandage")
	if sim.phase != "day":
		var distance := INF
		for enemy: Dictionary in sim.enemies:
			var d := pos.distance_to(enemy.pos)
			if d < distance and GameSim.wall_dist(enemy.pos) < 12 * GameSim.T:
				distance = d
				if d < 7 * GameSim.T and sim.line_clear(pos, enemy.pos):
					guard_post = pos
				else:
					guard_post = Vector2(enemy.pos)
		return guard_post
	var bench: Vector2 = GameSim.WORKBENCH_POS + Vector2(0, 24)
	var chest = sim.chest_by_id(int(player.open_chest))
	if sim.can_access_chest(player, chest):
		for i in chest.slots.size():
			var slot = chest.slots[i]
			if slot == null:
				continue
			if slot[0] in GameSim.COMPONENT_IDS:
				game.act("move_item", ["chest:" + str(chest.id), i, "inv", 0])
			elif slot[0] in ["wood", "stone", "bandage"]:
				for j in range(1, player.inv.size()):
					var carried = player.inv[j]
					if carried == null or (carried[0] == slot[0] and carried[1] < GameSim.stack_of(slot[0])):
						game.act("move_item", ["chest:" + str(chest.id), i, "inv", j])
						break
	if not sim.radio_built:
		var carries_part: bool = player.inv.any(func(slot): return slot != null and slot[0] in GameSim.COMPONENT_IDS)
		if carries_part or sim.radio_parts_placed.count(1) == 3:
			if SimSupplies.at_radio(sim, player):
				game.act("radio_insert", -1)
				if sim.radio_parts_placed.count(1) == 3:
					game.act("radio_repair", 0)
			return GameSim.RADIO_POS + Vector2(0, 24)
		if sim.count(player, "chest_key") == 0:
			for material in ["wood", "stone"]:
				if sim.count(player, material) < 2:
					return _resource_goal(pos, GameSim.RES.find(material))
			if sim.at_bench(player) and player.craft_idx < 0:
				game.act("craft", GameSim.recipe_idx("chest_key"))
			return bench
		var chosen = sim.chest_by_id(expedition_chest)
		if chosen == null or chosen.opened:
			var distance := INF
			for candidate in sim.exploration_chests:
				if not candidate.opened and pos.distance_to(candidate.pos) < distance:
					chosen = candidate
					distance = pos.distance_to(candidate.pos)
		if chosen != null and not chosen.opened:
			expedition_chest = chosen.id
			return chosen.pos
	return _resource_goal(pos, 0) if sim.room(player, "wood") > 0 else pos


func _resource_goal(from: Vector2, material: int) -> Vector2:
	if gather_node >= 0:
		var current: Dictionary = sim.nodes[gather_node]
		if current.type == material and current.amount > 0:
			return current.pos
	gather_node = -1
	var distance := INF
	for i in sim.nodes.size():
		var node: Dictionary = sim.nodes[i]
		if node.type == material and node.amount > 0 and not GameSim.inside_base(node.pos) and from.distance_to(node.pos) < distance:
			gather_node = i
			distance = from.distance_to(node.pos)
	return sim.nodes[gather_node].pos if gather_node >= 0 else from


func _gather_goal(from: Vector2, material := 0) -> Vector2:
	var goal := Vector2.INF
	var distance := INF
	for node: Dictionary in sim.nodes:
		if node.type == material and node.amount > 0 and not GameSim.inside_base(node.pos) and from.distance_to(node.pos) < distance:
			goal = node.pos
			distance = from.distance_to(goal)
	return goal


func _rescue_event(kind: String, fields: Dictionary) -> void:
	fields.event = kind
	fields.clock = sim.clock
	print("BOT_RESCUE ", JSON.stringify(fields))


func _rescue_progress(actor: int, target: int, progress: float) -> void:
	var previous: Dictionary = rescue_attempts.get(actor, {})
	var player: Dictionary = sim.players[actor]
	if not previous.is_empty() and (previous.target != target or progress <= previous.progress):
		previous.reason = "target_changed" if previous.target != target else "progress_reset"
		_rescue_event("abort", previous.duplicate())
		previous = {}
	if previous.is_empty():
		var job: Dictionary = sim.bot_squad.jobs.get(actor, {})
		previous = {"actor": actor, "target": target, "actor_bot": player.bot,
			"job": job.get("kind", ""), "source": job.get("source", ""), "revision": sim.bot_squad._revision}
		_rescue_event("start", previous.duplicate())
	previous.progress = progress
	rescue_attempts[actor] = previous
	if progress >= 1.0:
		if player.bot and sim.players[target].state == 1:
			rescue_counts.bot_revives_before_bleedout += 1
			if feasible_when_downed.get(target, false):
				rescue_counts.rescued_from_feasible += 1
		_rescue_event("complete", previous)
		rescue_attempts.erase(actor)


func _observe_rescues() -> void:
	for actor in rescue_attempts.keys():
		var rescuer: Dictionary = sim.players[actor]
		if rescuer.revive_p <= 0 or rescuer.state != 0 or sim.phase == "result":
			var attempt: Dictionary = rescue_attempts[actor]
			attempt.reason = "progress_reset"
			if sim.phase == "result":
				attempt.reason = "match_end"
			elif rescuer.state != 0:
				attempt.reason = "rescuer_down"
			elif sim.players[attempt.target].state == 0:
				attempt.reason = "target_revived"
			_rescue_event("abort", attempt)
			rescue_attempts.erase(actor)
	for target: Dictionary in sim.players.values():
		var previous: int = player_states.get(target.id, 0)
		if target.state == previous:
			continue
		player_states[target.id] = target.state
		if previous == 1 and target.state == 0:
			rescue_counts.rescued_before_bleedout += 1
		feasible_when_downed.erase(target.id)
		if target.state == 0:
			continue
		var candidates := []
		for p: Dictionary in sim.players.values():
			if not p.bot or p.state != 0 or p.get("replacement", false):
				continue
			var row: Dictionary = sim.bot_squad.rescue_estimate(sim, p, target)
			row.actor = p.id
			row.distance_tiles = p.pos.distance_to(target.pos) / GameSim.T
			row.job = sim.bot_squad.jobs.get(p.id, {}).get("kind", "")
			candidates.append(row)
		if target.state == 1:
			downs_by_actor[target.id] = int(downs_by_actor.get(target.id, 0)) + 1
			rescue_counts.downed += 1
			var feasible := candidates.any(func(row): return row.reason.is_empty())
			feasible_when_downed[target.id] = feasible
			rescue_counts.feasible_at_down += int(feasible)
		else:
			deaths_by_actor[target.id] = int(deaths_by_actor.get(target.id, 0)) + 1
		_rescue_event("down" if target.state == 1 else "dead", {"target": target.id,
			"revision": sim.bot_squad._revision, "bleed": target.bleed, "position": [target.pos.x, target.pos.y],
			"threats_within_six_tiles": sim.bot_squad._threats(sim, target.pos), "candidates": candidates})


func _outcome() -> Dictionary:
	var bots := []
	for p: Dictionary in sim.players.values():
		if p.bot:
			bots.append({"role": GameSim.ROLES[p.role], "hp": roundi(p.hp), "state": p.state, "kills": p.kills,
				"damage": roundi(p.dmg), "taken": roundi(p.taken), "downs": downs_by_actor.get(p.id, 0),
				"deaths": deaths_by_actor.get(p.id, 0), "revives": p.revives, "wood": sim.count(p, "wood"),
				"stone": sim.count(p, "stone"), "herb": sim.count(p, "herb"), "armour": p.armour,
				"wood_used_for_door_repair": p.get("door_wood_used", 0),
				"job": sim.bot_squad.jobs.get(p.id, {}).get("kind", "") if sim.bot_squad != null else ""})
	return {"seconds": roundi(sim.clock), "phase": sim.phase, "night": sim.k, "base": roundi(sim.base_hp),
		"radio_parts": sim.supplies_got(), "radio_built": sim.radio_built, "chests_opened": sim.exploration_chests.filter(func(c): return c.opened).size(),
		"doors": sim.doors.map(func(hp): return roundi(hp)), "breaches": sim.broken.count(true),
		"enemies": sim.enemies.size(), "bots": bots, "player_kills": sim.players[1].kills, "result": sim.result_info}


func _advice_used(task: String, differs: bool) -> void:
	used[task] = int(used.get(task, 0)) + 1
	changed[task] = int(changed.get(task, 0)) + int(differs)


func _batch_completed(batch: Dictionary) -> void:
	batches += 1
	answers += int(batch.questions)
	accepted += int(batch.accepted)
	timeouts += int(batch.result == HTTPRequest.RESULT_TIMEOUT)
	http_statuses[batch.status] = int(http_statuses.get(batch.status, 0)) + 1
	latencies.append(int(batch.latency_ms))


func _finish() -> void:
	set_physics_process(false)
	latencies.sort()
	print("BOT_PLAYTEST_RESULT ", JSON.stringify({"seed": match_seed, "mode": mode, "day": before_night,
		"last_playing": latest_playing, "end": _outcome(),
		"batches": batches, "questions": answers, "accepted": accepted, "timeouts": timeouts, "latency_ms": latencies,
		"http_statuses": http_statuses, "advice_used": used, "advice_changed_local": changed,
		"radio_at": radio_at, "dusk_preparations": dusk_preparations,
		"decision_lockstep": game.decision_lockstep, "decision_wait_wall_ms": game.decision_wait_ms,
		"wall_ms": Time.get_ticks_msec() - started_at_ms,
		"rescues": rescue_counts, "squad": sim.bot_squad.metrics if sim.bot_squad != null else {}}))
	get_tree().quit()
