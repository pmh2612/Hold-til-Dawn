extends Node

signal batch_completed(metrics: Dictionary)
signal advice_used(task: String, changed_local_choice: bool)

const ENDPOINT := "https://openrouter.ai/api/alpha/decisions"
const MODEL := "perplexity/pplx-decider-v1.3:free"
const INTERVAL_MS := 1500
const MAX_AGE_MS := 2500
const SQUAD_INTERVAL_MS := 3000
const SQUAD_SLOT := Vector2i(0, -1)
const TASKS := ["guard", "repair", "gather", "rescue"]
const GAMEPLAY_GUIDE := "res://docs/gameplay-guide.md"
const RULES_START := "<!-- system-one-rules:start -->"
const RULES_END := "<!-- system-one-rules:end -->"
const OBJECTIVES := {
	"guard": "Guard the door where this bot will best prevent a breach or protect the base. Account for nearby enemies, defenders, health, and travel distance.",
	"repair": "Choose the highest-priority door to repair. Account for health, attack pressure, and travel distance. Every offered door can be repaired now.",
	"gather": "Choose a resource point with good yield for its travel time, considering remaining inventory capacity, nearby enemies, and the bot's preferred material.",
	"rescue": "Choose which ally to revive first. Prefer reachable allies with time to finish the revive, then consider urgency and role. A dead ally can be revived with a kit.",
	"squad": "Choose one complete crew plan. Match each assignment to its crew_slot. Use the current phase, radio deadline, boss and defense status. Prevent imminent defeat first. When stable, advance the radio and pick a runner who can return before dusk while the rest of the crew prepares. Weigh current supplies, nearby humans and time spent traveling or channeling. Choose only from the offered plans.",
}

var _http: HTTPRequest
var mode := "local"
var _headers := PackedStringArray()
var _queued := {}
var _in_flight := {}
var _cache := {}
var _sent_at := 0
var _next_request_at := 0
var _last_squad_context := []
var _gameplay_rules := read_gameplay_rules()


func _init(requested_mode: String) -> void:
	if requested_mode != "openrouter":
		print("Bot decisions: local scoring")
		return
	var key := OS.get_environment("OPENROUTER_API_KEY").strip_edges()
	if key.is_empty():
		push_warning("Bot decisions: OPENROUTER_API_KEY is missing, using local scoring")
		return
	if _gameplay_rules.is_empty():
		push_warning("Bot decisions: gameplay guide rules are missing, using local scoring")
		return
	_headers = PackedStringArray(["Authorization: Bearer " + key, "Content-Type: application/json"])
	_http = HTTPRequest.new()
	_http.body_size_limit = 32768
	_http.max_redirects = 0
	_http.request_completed.connect(_completed)
	add_child(_http)
	mode = "openrouter"
	print("Bot decisions: OpenRouter Decisions (%s)" % MODEL)


func _ready() -> void:
	set_process(false)


func _process(_delta: float) -> void:
	# The HTTPRequest timer can count a long frame that started before the request.
	if Time.get_ticks_msec() - _sent_at >= MAX_AGE_MS:
		_http.cancel_request()
		_completed(HTTPRequest.RESULT_TIMEOUT, 0, PackedStringArray(), PackedByteArray())


func choose(sim: GameSim, bot: Dictionary, task: String, targets: Array, fallback: int) -> int:
	var state := {}
	var local := fallback
	var best := -INF
	for i in targets.size():
		var target: int = targets[i]
		var ranked := _rank(sim, bot, task, target)
		if ranked.score > best or (ranked.score == best and target == fallback):
			local = target
			best = ranked.score
		state[str(i)] = ranked.state
	if _http == null:
		return local

	var now := Time.get_ticks_msec()
	var slot := Vector2i(int(bot.id), TASKS.find(task))
	var context := [sim.seed_at_start, sim.k, sim.phase, bot.role, targets.duplicate(), state]
	if _in_flight.is_empty() and now >= _next_request_at:
		if _queued.is_empty():
			_send_queued.call_deferred()
		_queued[slot] = {"context": context, "targets": targets.duplicate(), "state": state, "task": task,
			"match": {"day": sim.k, "phase": sim.phase, "phase_seconds_left": ceili(maxf(0.0, sim.t)),
				"generator_hp": roundi(sim.base_hp), "radio_parts_found": sim.supplies_got(),
				"radio_assembled": sim.radio_built, "bot_role": GameSim.ROLES[bot.role]}}
	var advice: Dictionary = _cache.get(slot, {})
	if advice.get("context") == context and now < advice.expires and advice.target in targets:
		if not advice.used:
			advice.used = true
			advice_used.emit(task, advice.target != local)
		return advice.target
	_cache.erase(slot)
	return local


func choose_squad(context: Array, match_state: Callable, plans: Array[Dictionary]) -> int:
	if _http == null or plans.size() < 2:
		return -1
	var now := Time.get_ticks_msec()
	var reply: Dictionary = _cache.get(SQUAD_SLOT, {})
	if reply.get("context") == context and now < reply.expires:
		return reply.target
	if _last_squad_context == context or not _in_flight.is_empty() or now < _next_request_at:
		return -1
	if not match_state.is_valid():
		return -1
	var match_info: Variant = match_state.call()
	if not match_info is Dictionary or match_info.is_empty():
		return -1
	var state := {}
	var targets := []
	for i in plans.size():
		state[str(i)] = plans[i].summary
		targets.append(i)
	_last_squad_context = context.duplicate()
	_queued[SQUAD_SLOT] = {"context": context, "targets": targets, "state": state, "task": "squad", "match": match_info}
	_send_queued.call_deferred()
	return -1


func _rank(sim: GameSim, bot: Dictionary, task: String, target: int) -> Dictionary:
	if task == "gather":
		var node: Dictionary = sim.nodes[target]
		var distance := Vector2(bot.pos).distance_to(node.pos) / GameSim.T
		var material: String = GameSim.RES[node.type]
		var available: int = mini(node.amount, sim.room(bot, material))
		var preferred: bool = node.type == GameSim.Bots.GATHER[bot.role]
		var threats := _nearby_enemies(sim, node.pos)
		return {"score": 2.0 * available + 3.0 * int(preferred) - distance - 4.0 * threats,
			"state": {"material": material, "available_units": available, "preferred": preferred,
				"enemies_nearby": threats, "bot_distance_tiles": 4 * roundi(distance / 4.0)}}
	if task == "rescue":
		var ally: Dictionary = sim.players[target]
		var travel: float = maxf(0.0, Vector2(bot.pos).distance_to(ally.pos) - GameSim.T) / sim.player_speed(bot)
		var revive_time := float(GameSim.REVIVE_KIT_TIME) if ally.state == 2 else (10.0 if bot.role == 1 else 20.0)
		var margin: float = ally.bleed - travel - revive_time
		var reachable: bool = ally.state == 2 or margin > 0.0
		return {"score": 50.0 * int(reachable) - travel - revive_time + 3.0 * int(ally.role == 2) + (clampf(20.0 - margin, 0.0, 20.0) * 0.4 if ally.state == 1 else 0.0),
			"state": {"role": GameSim.ROLES[ally.role], "needs_kit": ally.state == 2, "can_finish_in_time": reachable,
				"time_to_reach_seconds": 2 * roundi(travel / 2.0), "revive_seconds": revive_time,
				"bleed_seconds_left": 5 * roundi(ally.bleed / 5.0)}}
	var position: Vector2 = GameSim.DOOR_POS[target]
	var distance := Vector2(bot.pos).distance_to(position) / GameSim.T
	var defenders := 0
	for player: Dictionary in sim.players.values():
		if player.id != bot.id and player.state == 0 and Vector2(player.pos).distance_to(position) <= 6 * GameSim.T:
			defenders += 1
	var enemies := _nearby_enemies(sim, position)
	var hp: float = sim.doors[target] / GameSim.DOOR_HP
	var score := 2.0 * enemies - 3.0 * defenders + 4.0 * (1.0 - hp) - 0.5 * distance
	if task == "repair":
		score = 8.0 * (1.0 - hp) + enemies + 2.0 * int(target in sim.active) - 0.5 * distance
	# Round moving values so ordinary travel and repair don't invalidate every reply in flight.
	return {"score": score, "state": {"hp_percent": 5 * roundi(20 * hp), "breached": sim.broken[target],
		"attacked_lane": target in sim.active, "enemies_nearby": enemies, "other_defenders_nearby": defenders,
		"bot_distance_tiles": 2 * roundi(distance / 2.0)}}


func _nearby_enemies(sim: GameSim, position: Vector2) -> int:
	var count := 0
	for enemy: Dictionary in sim.enemies:
		if Vector2(enemy.pos).distance_to(position) <= 8 * GameSim.T:
			count += 1
	return count


func _send_queued() -> void:
	if _queued.is_empty() or is_queued_for_deletion():
		return
	var body := JSON.stringify(_build_request())
	_queued.clear()
	_sent_at = Time.get_ticks_msec()
	_next_request_at = _sent_at + (SQUAD_INTERVAL_MS if _in_flight.has("squad_plan") else INTERVAL_MS)
	for slot: Vector2i in _cache.keys():
		if _cache[slot].expires <= _sent_at:
			_cache.erase(slot)
	if _http.request(ENDPOINT, _headers, HTTPClient.METHOD_POST, body) == OK:
		set_process(true)
	else:
		_http.cancel_request()
		_completed(HTTPRequest.RESULT_REQUEST_FAILED, 0, PackedStringArray(), PackedByteArray())


func _build_request() -> Dictionary:
	var state := {"gameplay_rules": _gameplay_rules}
	var questions := {}
	for slot: Vector2i in _queued:
		var request: Dictionary = _queued[slot]
		var label := "squad_plan" if slot == SQUAD_SLOT else "q%d" % questions.size()
		var criteria := {}
		for option: String in request.state:
			criteria[option] = "Candidate " + option
		state[label] = {"candidates": request.state, "match": request.match}
		questions[label] = {"type": "choice", "criteria": criteria, "instructions":
			"Use state.gameplay_rules and state.%s. %s" % [label, OBJECTIVES[request.task]]}
		_in_flight[label] = {"slot": slot, "context": request.context, "criteria": criteria, "targets": request.targets}
	return {"model": MODEL, "state": state, "questions": questions}


static func read_gameplay_rules() -> String:
	if not FileAccess.file_exists(GAMEPLAY_GUIDE):
		return ""
	var guide := FileAccess.get_file_as_string(GAMEPLAY_GUIDE)
	var start := guide.find(RULES_START)
	if start < 0:
		return ""
	start += RULES_START.length()
	var end := guide.find(RULES_END, start)
	return guide.substr(start, end - start).strip_edges() if end >= start else ""


func _completed(result: int, status: int, _response_headers: PackedStringArray, body: PackedByteArray) -> void:
	if _in_flight.is_empty():
		return
	set_process(false)
	var now := Time.get_ticks_msec()
	var response: Variant = null
	if result == HTTPRequest.RESULT_SUCCESS and status == 200 and now - _sent_at < MAX_AGE_MS:
		response = JSON.parse_string(body.get_string_from_utf8())
	else:
		_next_request_at = now + 5000
	var accepted := 0
	for label: String in _in_flight:
		var request: Dictionary = _in_flight[label]
		_cache.erase(request.slot)
		var index := parse_choice(response, label, request.criteria)
		if request.slot == SQUAD_SLOT:
			print("BOT_SQUAD_REPLY ", JSON.stringify({"revision": request.context[1], "choice": index}))
		if index >= 0 and index < request.targets.size():
			_cache[request.slot] = {"context": request.context, "target": request.targets[index], "expires": _sent_at + MAX_AGE_MS, "used": false}
			accepted += 1
	var usage: Variant = response.get("usage") if response is Dictionary else null
	var metrics := {"questions": _in_flight.size(), "accepted": accepted, "latency_ms": now - _sent_at,
		"status": status, "result": result, "input_tokens": usage.get("input_tokens") if usage is Dictionary else null,
		"cost": usage.get("cost") if usage is Dictionary else null}
	_in_flight.clear()
	print("Bot decisions: OpenRouter response %d/%d in %d ms (HTTP %d, result %d)" % [accepted,
		metrics.questions, metrics.latency_ms, status, result])
	batch_completed.emit(metrics)


static func parse_choice(response: Variant, label: String, criteria: Dictionary) -> int:
	if not response is Dictionary or response.has("error") or not response.get("answers") is Dictionary:
		return -1
	var answer: Variant = response.answers.get(label)
	if not answer is Dictionary or answer.has("error") or answer.get("type") != "choice":
		return -1
	var choice: Variant = answer.get("choice")
	return choice.to_int() if choice is String and criteria.has(choice) else -1
