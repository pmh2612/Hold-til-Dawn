extends SceneTree

const Policy = preload("res://src/ai/bot-door-policy.gd")
var failures := 0


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var live := "--live-openrouter" in OS.get_cmdline_user_args()
	if live and OS.get_environment("OPENROUTER_API_KEY").strip_edges().is_empty():
		push_error("The live check requires OPENROUTER_API_KEY in the environment")
		quit(1)
		return
	var sim := GameSim.new()
	sim.add_player(1, "Scout", 0)
	sim.action(1, "add_bot", 0)
	_check(sim.start_match(37).is_empty(), "An Engineer bot can start the match")
	sim.night()
	sim.active = [0, 1]
	sim.doors = [450.0, 100.0, GameSim.DOOR_HP]
	var bot: Dictionary = sim.players[-1]
	bot.pos = GameSim.DOOR_POS[1] + GameSim.DOOR_DIR[1] * GameSim.T
	sim.set_count(bot, "repair_kit", 2)
	_check(GameSim.Bots.choose_target(sim, bot, "guard", sim.active, 0) == 0, "Default policy keeps the supplied guard assignment")
	var policy := Policy.new("openrouter" if live else "local")
	root.add_child(policy)
	sim.bot_decision_policy = policy.choose
	_check(GameSim.Bots.choose_target(sim, bot, "guard", sim.active, 0) == 1, "Local scoring starts immediately and favors the threatened door")
	_check(Bots.repair(sim, bot, 0.05) and bot.repair_kit_t > 0, "Repair advice is used by the Engineer's normal interaction")
	sim.tick_field_repair(bot, 3.1)
	_check(sim.doors[1] > 100.0 and sim.doors[0] == 450.0, "GameSim applies the kit to the selected door")
	var options := {"0": "Left door", "1": "Top door"}
	var valid := {"answers": {"q0": {"type": "choice", "choice": "1", "probabilities": {"0": 0.1, "1": 0.9}}}}
	_check(Policy.parse_choice(valid, "q0", options) == 1, "Reads the documented OpenRouter answer")
	_check(Policy.parse_choice(valid, "q0", {"0": "Left door"}) == -1, "Rejects an unoffered door")
	_check(Policy.parse_choice({"answers": {"q0": {"type": "refusal"}}}, "q0", options) == -1, "Refusals use the local fallback")
	_check(Policy.parse_choice({"answers": []}, "q0", options) == -1, "Malformed answers use the local fallback")
	if live:
		var deadline := Time.get_ticks_msec() + Policy.MAX_AGE_MS + 1000
		while not (policy._queued.is_empty() and policy._in_flight.is_empty()) and Time.get_ticks_msec() < deadline:
			await process_frame
		_check(policy._cache.size() == 2, "OpenRouter returned usable advice for guard and repair in one request")
	else:
		_check_advice_lifetime(policy, sim, bot, options)
	sim.door_pause[1] = 1.0
	bot.pos = GameSim.DOOR_POS[0] + GameSim.DOOR_DIR[0] * GameSim.T
	bot.inter = false
	bot.item_cd = 0.0
	_check(Bots.repair(sim, bot, 0.05) and bot.repair_kit_door == 0, "A repair lock immediately excludes a door from advice")
	policy.queue_free()
	print("bot-door-policy-check: %d failures" % failures)
	quit(int(failures != 0))


func _check_advice_lifetime(policy: Policy, sim: GameSim, bot: Dictionary, options: Dictionary) -> void:
	policy._http = HTTPRequest.new()
	policy.add_child(policy._http)
	var slot := Vector2i(bot.id, 0)
	GameSim.Bots.choose_target(sim, bot, "guard", sim.active, 1)
	var request := {"slot": slot, "criteria": options, "context": policy._queued[slot].context, "targets": policy._queued[slot].targets}
	policy._queued.clear()
	policy._next_request_at = Time.get_ticks_msec() + 5000
	var body := JSON.stringify({"answers": {"q0": {"type": "choice", "choice": "0"}}}).to_utf8_buffer()
	policy._in_flight = {"q0": request}
	policy._sent_at = Time.get_ticks_msec()
	policy._completed(HTTPRequest.RESULT_SUCCESS, 200, PackedStringArray(), body)
	_check(GameSim.Bots.choose_target(sim, bot, "guard", sim.active, 1) == 0, "Fresh advice wins over local scoring")
	sim.active = [1, 2]
	_check(GameSim.Bots.choose_target(sim, bot, "guard", sim.active, 1) == 1, "A changed lane set invalidates cached advice")
	sim.active = [0, 1]
	policy._in_flight = {"q0": request}
	policy._sent_at = Time.get_ticks_msec()
	policy._completed(HTTPRequest.RESULT_SUCCESS, 200, PackedStringArray(), body)
	sim.doors[1] -= 100.0
	_check(GameSim.Bots.choose_target(sim, bot, "guard", sim.active, 1) == 1, "A change in door health invalidates advice even for the same lanes")
	sim.doors[1] += 100.0
	policy._in_flight = {"q0": request}
	policy._sent_at = Time.get_ticks_msec() - Policy.MAX_AGE_MS
	policy._completed(HTTPRequest.RESULT_SUCCESS, 200, PackedStringArray(), body)
	_check(GameSim.Bots.choose_target(sim, bot, "guard", sim.active, 1) == 1, "A delayed response leaves the bot on local scoring")
	policy._in_flight = {"q0": request}
	policy._sent_at = Time.get_ticks_msec()
	policy._process(3.0)
	_check(not policy._in_flight.is_empty(), "A long frame does not time out a fresh request")
	policy._sent_at -= Policy.MAX_AGE_MS
	policy._process(0.0)
	_check(policy._in_flight.is_empty(), "The request times out at the wall-clock deadline")


func _check(ok: bool, message: String) -> void:
	if not ok:
		failures += 1
		push_error(message)
