extends RefCounted
## One room and generation. All admission and gameplay transitions run on the main thread.

const Protocol = preload("res://worker-control.gd")
const PROTOCOL := 1
const CONTENT := "island-8"
const CLIENT_BUILD := CONTENT + "-client-1"
const CAPACITY := 5
const TRANSPORT_PEERS := 13
const HANDSHAKE_MS := 5000
const CHALLENGE_MS := 3000
const UNADMITTED_SLACK := 2
const MAX_INPUTS_PER_TICK := 4
const ACTIVE_IDLE_MS := 900
const MAX_INPUT_SILENCE_MS := 12000
const MAX_PAUSE_MS_PER_PEER := 20000
const ENET_PING_MS := 200
const ENET_TIMEOUT_MIN_MS := 1500
const ENET_TIMEOUT_MAX_MS := 3000
const HEARTBEAT_MS := 1000
const TICKET_MS := 30000
const EMPTY_MS := 60000
const VOTE_MS := 30000
const COUNTDOWN_MS := 3000
const WAITING_ACTIONS := ["ready", "role", "mode", "start", "add_bot", "remove_bot"]
const PLAYING_ACTIONS := ["craft", "cancel_craft", "tower", "build", "bandage", "use_item",
	"select", "move_item", "open_chest", "vote", "chat", "quick_chat", "radio_open", "radio_insert",
	"radio_repair", "pickup", "drop_slot", "toggle_bow_ammo", "interact_tap", "use_healing_flask", "skip"]
const TIMEOUT_ACTIONS := ["timeout_vote"]
const RESULT_ACTIONS := [] # Managed results return the crew to the lobby on a timer.
const ACTIONS_BY_STATE := {"waiting": WAITING_ACTIONS, "playing": PLAYING_ACTIONS,
	"timeout": TIMEOUT_ACTIONS, "result": RESULT_ACTIONS}

var sim: GameSim
var control: Protocol
var match_id := 0
var creator_admitted := false
var admitted := {} # peer -> identity
var last_input := {}
var input_acks := {}
var inputs_this_tick := {}
var latest_inputs := {}
var pause_spent := {}
var pause_checked_at := 0
var reservations := {} # ticket -> reservation
var requests := {} # request ID -> outcome retained until its original expiry
var started_tickets := {} # tickets invalidated by Start, retained for their original lifetime
var attempts := {} # peer -> handshake/deadline
var ready := {}
var development := false
var vacancies := {}
var votes := {}
var timeout := ""
var connection_paused := false
var deadline := 0
var use_bots := false
var empty_since: int
var empty_paused_at := -1
var initial_deadline: int
var started := false
var exit_code := -1
var report_sequence := 0
var next_heartbeat := 0
var last_control_frame := -1
var max_frame_ms := 0
var last_report := {}
var last_name: String


static func config_from_environment() -> Dictionary:
	var room := OS.get_environment("MATCH_ROOM_ID")
	var gen := OS.get_environment("MATCH_GENERATION")
	var room_name := OS.get_environment("MATCH_ROOM_NAME").strip_edges()
	var udp := OS.get_environment("MATCH_UDP_PORT")
	var endpoint := OS.get_environment("CONTROL_ENDPOINT").split(":")
	if not Protocol.token(room) or not Protocol.token(gen) or not _valid_name(room_name) or udp not in ["7778", "7779", "7780"]:
		return {}
	if endpoint.size() != 2 or endpoint[0] != "127.0.0.1" or not endpoint[1].is_valid_int() or not Protocol.integer(endpoint[1].to_int(), 1, 65535):
		return {}
	var source := OS.get_environment("ADMISSION_SECRET_FILE")
	var file := FileAccess.open(source, FileAccess.READ)
	if file == null or file.get_length() > 128:
		return {}
	var recovery := file.get_as_text().strip_edges()
	if not Protocol.is_hex(recovery, 32):
		return {}
	return {"roomId": room, "generation": gen, "name": room_name.substr(0, 16), "udp": udp.to_int(),
		"tcp": endpoint[1].to_int(), "key": recovery.hex_decode(), "development": OS.is_debug_build()}


static func _valid_name(value: Variant) -> bool:
	if not value is String or value.length() > 64 or value.strip_edges().is_empty():
		return false
	for i in value.length():
		var codepoint: int = value.unicode_at(i)
		if codepoint < 0x20 or codepoint in [0x7f, 0x061c, 0x200b, 0x200e, 0x200f, 0x2060, 0xfeff] \
				or (codepoint >= 0x202a and codepoint <= 0x202e) or (codepoint >= 0x2066 and codepoint <= 0x2069) \
				or (codepoint >= 0xd800 and codepoint <= 0xdfff):
			return false
	return true


func _init(game: GameSim, config: Dictionary, now: int) -> void:
	sim = game
	sim.managed = true
	sim.result = ""
	development = OS.is_debug_build() and config.get("development", false)
	control = Protocol.new(config.roomId, config.generation, config.udp, config.tcp, config.key)
	empty_since = now
	initial_deadline = now + HANDSHAKE_MS
	last_name = config.name


func state() -> String:
	if not timeout.is_empty() or connection_paused:
		return "timeout"
	match sim.phase:
		"lobby":
			return "waiting"
		"result":
			return "result"
		_:
			return "playing"


func _report() -> Dictionary:
	var leader := sim.leader()
	if admitted.has(leader):
		last_name = sim.players[leader].name
	var bots := sim.players.values().filter(func(p): return p.bot).size()
	var report := {"name": last_name, "state": state(), "mode": sim.mode, "humans": admitted.size(), "pending": reservations.size(),
		"bots": bots, "capacity": CAPACITY, "available": CAPACITY - admitted.size() - reservations.size() - bots - vacancies.size(),
		"creatorAdmitted": creator_admitted, "leader": leader, "pid": control.pid, "protocol": PROTOCOL, "content": CONTENT}
	if report.state == "result":
		report.seed = str(sim.seed_at_start)
	return report


func _send(kind: String, data: Dictionary, now: int) -> bool:
	if control.status != "online":
		return false
	if control.send(kind, data):
		return true
	control.disconnect_control(now)
	return false


func update_control(now: int, wall_ms: int) -> void:
	if last_control_frame >= 0:
		max_frame_ms = maxi(max_frame_ms, now - last_control_frame)
	last_control_frame = now
	var before := control.status
	for message in control.poll(now, report_sequence):
		match message.type:
			"protocol_error":
				if not started:
					exit_code = 1
			"reserve":
				var response := reserve(message.data, now, wall_ms)
				response.requestId = message.data.get("requestId") if Protocol.token(message.data.get("requestId")) else ""
				_send("reservation", response, now)
			"cancel":
				var request = message.data.get("requestId")
				var ticket = message.data.get("ticketId")
				var by_request := Protocol.token(request)
				if by_request:
					ticket = requests.get(request, {}).get("ticket")
				var valid := Protocol.is_hex(ticket, 16)
				var creator: bool = valid and reservations.get(ticket, {}).get("creator", false)
				var code := "unknown_ticket"
				if valid and _release(ticket, "cancelled", now):
					code = "cancelled"
				var reply := {"ticketId": ticket if valid else "", "code": code}
				if by_request:
					reply.requestId = request
				_send("cancellation", reply, now)
				if code == "cancelled" and creator and not creator_admitted:
					exit_code = 0
					return
			"close":
				_send("closing", {"code": "closed"}, now)
				exit_code = 0
				return
			"ping":
				pass
			_:
				_send("error", {"code": "unknown_command"}, now)
	if control.status != "online":
		if not started and now >= initial_deadline:
			exit_code = 1
		return
	var report := _report()
	if before != "online":
		if not _send("ready", report, now):
			return
		started = true
		last_report = {}
	if now >= next_heartbeat or report != last_report:
		var data := report.duplicate()
		report_sequence += 1
		data.sequence = report_sequence
		data.maxFrameMs = max_frame_ms
		_send("heartbeat", data, now)
		max_frame_ms = 0
		next_heartbeat = now + HEARTBEAT_MS
		last_report = report


func reserve(data: Dictionary, now: int, wall_ms: int) -> Dictionary:
	_expire_tickets(now)
	var request = data.get("requestId")
	var identity = data.get("identity")
	var pname = data.get("name")
	var creator = data.get("creator")
	var role = data.get("role")
	var expiry = data.get("expiresAt")
	if not Protocol.token(request) or not Protocol.token(identity) or not _valid_name(pname) \
			or not creator is bool or not Protocol.integer(role, 0, 2) \
			or not Protocol.integer(expiry, 1, 9007199254740991):
		return {"code": "invalid_request"}
	if expiry <= wall_ms:
		return {"code": "expired"}
	if expiry > wall_ms + TICKET_MS:
		return {"code": "invalid_request"}
	if control.status != "online" or not started:
		return {"code": "recovering"}
	if _empty_window_elapsed(now):
		return {"code": "unavailable"}
	if requests.has(request):
		var prior: Dictionary = requests[request]
		if prior.data != data:
			return {"code": "request_conflict"}
		var existing: Dictionary = reservations.get(prior.ticket, {})
		return {"code": prior.code} if existing.is_empty() else _credential(existing, now)
	if state() != "waiting":
		return {"code": "room_started"}
	if not creator_admitted and (not creator or not reservations.is_empty()):
		return {"code": "creator_pending"}
	if creator_admitted and creator:
		return {"code": "creator_exists"}
	if _report().available <= 0:
		return {"code": "full"}
	if admitted.values().has(identity) or reservations.values().any(func(r): return r.identity == identity):
		return {"code": "identity_in_use"}
	if requests.size() >= 256:
		return {"code": "busy"}
	var ticket := Protocol.random_hex(16)
	var secret := Protocol.random_hex(32)
	if ticket.length() != 32 or secret.length() != 64 or reservations.has(ticket):
		return {"code": "unavailable"}
	var until := now + int(expiry) - wall_ms
	var reservation := {"ticket": ticket, "secret": secret, "identity": identity, "name": pname.strip_edges().substr(0, 16),
		"creator": creator, "role": int(role), "until": until, "request": request, "expiresAt": int(expiry)}
	if empty_since >= 0 and reservations.is_empty():
		empty_paused_at = now
	reservations[ticket] = reservation
	requests[request] = {"ticket": ticket, "data": data.duplicate(), "until": until, "code": "reserved"}
	return _credential(reservation, now)


func _credential(r: Dictionary, now: int) -> Dictionary:
	return {"code": "reserved", "ticketId": r.ticket, "secret": r.secret, "expiresAt": r.expiresAt, "ttlMs": r.until - now}


func _release(ticket: String, code: String, now: int) -> bool:
	if not reservations.has(ticket):
		return false
	requests[reservations[ticket].request].code = code
	reservations.erase(ticket)
	if empty_paused_at >= 0 and reservations.is_empty():
		if empty_since >= 0:
			empty_since += now - empty_paused_at
		empty_paused_at = -1
	return true


func _expire_tickets(now: int) -> void:
	var expired_at := empty_paused_at
	for ticket in reservations.keys():
		if now >= reservations[ticket].until:
			expired_at = maxi(expired_at, reservations[ticket].until)
			_release(ticket, "expired", expired_at)
	for ticket in started_tickets.keys():
		if now >= started_tickets[ticket].until:
			started_tickets.erase(ticket)
	for request in requests.keys():
		if now >= requests[request].until:
			requests.erase(request)


static func _attempt_expired(attempt: Dictionary, now: int) -> bool:
	return now >= attempt.until or now >= attempt.get("ticket_until", attempt.until)


static func _address_key(address: String) -> String:
	if not address.contains(":"):
		return address
	var ip := address.get_slice("%", 0)
	if ip.contains("."):
		var ipv4_start := ip.rfind(":") + 1
		var octets := ip.substr(ipv4_start).split(".")
		if octets.size() != 4:
			return ip
		ip = ip.left(ipv4_start) + "%x:%x" % [
			(octets[0].to_int() << 8) | octets[1].to_int(), (octets[2].to_int() << 8) | octets[3].to_int()]
	var halves := ip.split("::", true, 1)
	var groups := halves[0].split(":", false)
	if halves.size() == 2:
		var tail := halves[1].split(":", false)
		for i in range(8 - groups.size() - tail.size()):
			groups.append("0")
		groups.append_array(tail)
	if groups.size() != 8:
		return ip
	var words := Array(groups).map(func(group: String) -> int: return group.hex_to_int())
	if words.slice(0, 6) == [0, 0, 0, 0, 0, 0xffff]:
		return "%d.%d.%d.%d" % [words[6] >> 8, words[6] & 255, words[7] >> 8, words[7] & 255]
	return "%x:%x:%x:%x" % words.slice(0, 4)


func connected(peer: int, now: int, address: String = "", retired: Array[int] = []) -> bool:
	retired.clear()
	if state() != "waiting" or admitted.has(peer) or attempts.has(peer):
		return false
	var unclaimed := 0
	for reservation in reservations.values():
		if now < reservation.until:
			unclaimed += 1
	var budget := unclaimed + UNADMITTED_SLACK
	var address_key := _address_key(address)
	var unbound: Array[int] = []
	var unbound_counts := {}
	var from_address: Array[int] = []
	var live := 0
	for id in attempts:
		var attempt: Dictionary = attempts[id]
		if _attempt_expired(attempt, now):
			retired.append(id)
			continue
		live += 1
		if reservations.has(attempt.get("ticket", "")):
			unclaimed -= 1
			continue
		unbound.append(id)
		var key: String = attempt.address_key
		unbound_counts[key] = unbound_counts.get(key, 0) + 1
		if key == address_key:
			from_address.append(id)
	# Four seats can arrive through one NAT before any of their challenges is processed.
	var address_replacements := maxi(0, from_address.size() + 1 - maxi(UNADMITTED_SLACK, unclaimed))
	var needed := maxi(address_replacements, live + 1 - budget)
	# Returning addresses replace their own attempts. New addresses take from the largest group, oldest first.
	var candidates := unbound if from_address.is_empty() else from_address
	var fits := needed <= candidates.size()
	if fits:
		for i in needed:
			var oldest := candidates[0]
			for id in candidates:
				if unbound_counts[attempts[id].address_key] > unbound_counts[attempts[oldest].address_key]:
					oldest = id
			unbound_counts[attempts[oldest].address_key] -= 1
			candidates.erase(oldest)
			retired.append(oldest)
	for id in retired:
		attempts.erase(id)
	if not fits:
		return false
	attempts[peer] = {"until": now + HANDSHAKE_MS, "address_key": address_key}
	return true


func challenge(peer: int, protocol: int, content: String, ticket: String, nonce: String, now: int) -> Dictionary:
	_expire_tickets(now)
	var attempt: Dictionary = attempts.get(peer, {})
	attempts.erase(peer)
	if attempt.is_empty() or now >= attempt.until or attempt.has("ticket"):
		return {"code": "invalid_attempt"}
	if protocol != PROTOCOL or content != CLIENT_BUILD:
		return {"code": "incompatible_content"}
	if Protocol.is_hex(nonce, 32) and started_tickets.has(ticket):
		return {"code": "room_started"}
	if not started or control.status != "online" or state() != "waiting":
		return {"code": "room_unavailable"}
	if not Protocol.is_hex(ticket, 16) or not Protocol.is_hex(nonce, 32) or not reservations.has(ticket):
		return {"code": "invalid_ticket"}
	for pending in attempts.values():
		if pending.get("ticket") == ticket and not _attempt_expired(pending, now):
			return {"code": "invalid_attempt"}
	var random := Protocol.random_hex(32)
	if random.length() != 64:
		return {"code": "unavailable"}
	attempt.merge({"ticket": ticket, "ticket_until": reservations[ticket].until, "nonce": nonce, "challenge": random}, true)
	attempt.until = now + CHALLENGE_MS
	attempts[peer] = attempt
	return {"code": "challenge", "challenge": random, "roomId": control.room_id, "generation": control.generation}


static func ticket_proof(secret: String, room: String, generation: String, ticket: String, peer: int, nonce: String, random: String) -> PackedByteArray:
	return Protocol.mac(secret.hex_decode(), [str(PROTOCOL), room, generation, ticket, str(peer), nonce, random])


func admit(peer: int, proof: String, now: int) -> String:
	_expire_tickets(now)
	var attempt: Dictionary = attempts.get(peer, {})
	attempts.erase(peer)
	if not attempt.has("ticket") or now >= attempt.until or not Protocol.is_hex(proof, 32):
		return "invalid_proof"
	var ticket: String = attempt.ticket
	var reservation: Dictionary = reservations.get(ticket, started_tickets.get(ticket, {}))
	if reservation.is_empty():
		return "room_unavailable" if state() != "waiting" else "invalid_ticket"
	var expected := ticket_proof(reservation.secret, control.room_id, control.generation, ticket, peer, attempt.nonce, attempt.challenge)
	if not Protocol.equal_mac(expected, proof.hex_decode()):
		return "invalid_proof"
	if started_tickets.has(ticket):
		return "room_started"
	if not started or control.status != "online" or state() != "waiting":
		return "room_unavailable"
	_release(ticket, "admitted", now)
	if not sim.add_player(peer, reservation.name, reservation.role):
		requests[reservation.request].code = "insertion_failed"
		return "insertion_failed"
	admitted[peer] = reservation.identity
	empty_since = -1
	empty_paused_at = -1
	if reservation.creator:
		creator_admitted = true
		_send("creator_admitted", _report(), now)
	return "admitted"


func disconnected(peer: int, now: int) -> void:
	attempts.erase(peer)
	if not admitted.has(peer):
		return
	_charge_pause(now)
	admitted.erase(peer)
	last_input.erase(peer)
	input_acks.erase(peer)
	inputs_this_tick.erase(peer)
	latest_inputs.erase(peer)
	pause_spent.erase(peer)
	ready.erase(peer)
	votes.erase(peer)
	_report()
	if admitted.is_empty():
		empty_since = now
		if not reservations.is_empty():
			empty_paused_at = now
	if state() not in ["playing", "timeout"]:
		sim.remove_player(peer)
		if admitted.is_empty():
			for id in sim.order.duplicate():
				if sim.players[id].bot:
					sim.remove_player(id)
		_report()
		return
	var pname: String = sim.players[peer].name
	vacancies[peer] = pname
	sim.mark_vacant(peer)
	sim.frozen = true
	if admitted.is_empty():
		_end_timeout("All players left")
	elif timeout.is_empty():
		connection_paused = false
		timeout = "continue"
		deadline = now + VOTE_MS
	_report()


static func _no_action_arg(arg: Variant) -> bool:
	return arg == null or (arg is int and arg == 0)


static func _valid_index(arg: Variant, count: int, first := 0) -> bool:
	return arg is int and arg >= first and arg < count


func _box_slots(box: String, inv_size: int) -> int:
	match box:
		"inv":
			return inv_size
		"sto":
			return GameSim.STORAGE_SLOTS
	if box.begins_with("chest:"):
		var id := box.substr(6)
		if id.is_valid_int() and _valid_index(id.to_int(), sim.exploration_chests.size()):
			return GameSim.EXPLORATION_CHEST_SLOTS
	return 0


func _valid_playing_arg(peer: int, kind: String, arg: Variant) -> bool:
	var inv_size: int = sim.players[peer].inv.size()
	match kind:
		"craft":
			return _valid_index(arg, GameSim.RECIPES.size())
		"select":
			return _valid_index(arg, GameSim.HOTBAR)
		"open_chest":
			return _valid_index(arg, sim.exploration_chests.size())
		"radio_insert":
			return arg == null or _valid_index(arg, GameSim.COMPONENT_IDS.size(), -1)
		"toggle_bow_ammo":
			return arg == null or _valid_index(arg, inv_size, -1)
		"drop_slot":
			if arg is Array:
				return arg.size() == 2 and _valid_index(arg[0], inv_size) and _valid_index(arg[1], SimInventory.STACK + 1, 1)
			return _valid_index(arg, inv_size)
		"move_item":
			if not arg is Array or arg.size() != 4 or not arg[0] is String or not arg[2] is String:
				return false
			if arg[2] == "radio":
				return arg[0] == "inv" and _valid_index(arg[1], inv_size) and _valid_index(arg[3], 1)
			return _valid_index(arg[1], _box_slots(arg[0], inv_size)) and _valid_index(arg[3], _box_slots(arg[2], inv_size))
		"build":
			return arg is Array and arg.size() == 3 and arg[0] is String and arg[0] == "tower" \
				and arg[1] is Vector2 and arg[1].is_finite() and arg[2] is bool
		"use_item", "use_healing_flask":
			return arg is Vector2 and arg.is_finite()
		"chat":
			return arg is String and not arg.is_empty() and arg.length() <= SimChat.MAX_LENGTH
		"quick_chat":
			return arg is String and SimChat.QUICK.any(func(entry): return entry[0] == arg)
		"skip":
			return OS.is_debug_build() and _no_action_arg(arg)
		"cancel_craft", "tower", "bandage", "vote", "radio_open", "radio_repair", "pickup", "interact_tap":
			return _no_action_arg(arg)
	return false


func action(peer: int, kind: String, arg: Variant, now := 0) -> void:
	if not admitted.has(peer):
		return
	var room_state := state()
	if kind not in ACTIONS_BY_STATE[room_state]:
		return
	match room_state:
		"waiting":
			match kind:
				"ready":
					if arg is bool:
						if arg:
							ready[peer] = true
						else:
							ready.erase(peer)
				"role":
					if arg is int and arg in [0, 1, 2] and sim.players[peer].role != arg:
						sim.action(peer, kind, arg)
						ready.clear()
				"mode":
					if peer == sim.leader() and arg is int and arg in [0, 1, 2] and sim.mode != arg:
						sim.action(peer, kind, arg)
						ready.clear()
				"add_bot", "remove_bot":
					if _no_action_arg(arg) and development and peer == sim.leader() and (kind == "remove_bot" or _report().available > 0):
						sim.action(peer, kind, arg)
				"start":
					if not _no_action_arg(arg):
						return
					var normal_start := ready.size() == admitted.size() and admitted.size() >= 1
					var development_start := development and ready.size() >= 1 and sim.players.values().any(func(p): return p.bot)
					if peer == sim.leader() and (normal_start or development_start):
						var error := sim.start_match()
						if error.is_empty():
							match_id += 1
							pause_spent.clear()
							pause_checked_at = now
							for human in admitted:
								last_input[human] = now
							for ticket in reservations.keys():
								started_tickets[ticket] = reservations[ticket]
								_release(ticket, "room_started", now)
								_send("reservation_cancelled", {"requestId": started_tickets[ticket].request, "reason": "room_started"}, now)
						else:
							sim.say(error)
		"playing":
			if _valid_playing_arg(peer, kind, arg):
				sim.action(peer, kind, arg)
		"timeout":
			if arg is Array and arg.size() == 2 and timeout in ["continue", "bot"] \
					and arg[0] is String and arg[0] == timeout and arg[1] is bool and now < deadline:
				votes[peer] = arg[1]


func receive_input(peer: int, sequence: int, now: int) -> bool:
	if not admitted.has(peer) or sequence <= input_acks.get(peer, 0):
		return false
	_charge_pause(now)
	last_input[peer] = now
	input_acks[peer] = sequence
	return true


func submit_input(peer: int, pos: Vector2, aim: float, atk: bool, inter: bool, ent: bool, tp: int, sequence: int, now: int) -> void:
	if not receive_input(peer, sequence, now):
		return
	var count: int = inputs_this_tick.get(peer, 0)
	if count < MAX_INPUTS_PER_TICK - 1:
		inputs_this_tick[peer] = count + 1
		sim.input(peer, pos, aim, atk, inter, ent, tp, sequence)
	else:
		latest_inputs[peer] = [peer, pos, aim, atk, inter, ent, tp, sequence]


func _charge_pause(now: int) -> void:
	if now <= pause_checked_at:
		return
	var since := pause_checked_at
	pause_checked_at = now
	if not timeout.is_empty() or sim.phase not in ["day", "dusk", "night"]:
		return
	# The clock stops charging at the point when the last live peer also went silent.
	var all_silent_at := since
	for peer in admitted:
		all_silent_at = maxi(all_silent_at, last_input.get(peer, now) + ACTIVE_IDLE_MS)
	var until := mini(now, all_silent_at)
	for peer in admitted:
		var silent_at: int = last_input.get(peer, now) + ACTIVE_IDLE_MS
		var charged := until - maxi(since, silent_at)
		if charged > 0:
			pause_spent[peer] = mini(MAX_PAUSE_MS_PER_PEER, pause_spent.get(peer, 0) + charged)


func update_game(dt: float, now: int) -> Array:
	for sample in latest_inputs.values():
		sim.input.callv(sample)
	latest_inputs.clear()
	inputs_this_tick.clear()
	_expire_tickets(now)
	var timed_out := []
	for peer in attempts.keys():
		if _attempt_expired(attempts[peer], now):
			attempts.erase(peer)
			timed_out.append(peer)
	_charge_pause(now)
	if timeout.is_empty():
		if sim.phase in ["day", "dusk", "night"]:
			var stalled := admitted.keys().filter(func(peer):
				var silence_ms: int = now - last_input.get(peer, now)
				return silence_ms >= MAX_INPUT_SILENCE_MS \
					or (silence_ms >= ACTIVE_IDLE_MS and pause_spent.get(peer, 0) >= MAX_PAUSE_MS_PER_PEER))
			if not stalled.is_empty():
				for peer in stalled:
					disconnected(peer, now)
					timed_out.append(peer)
				return timed_out
			if admitted.keys().any(func(peer): return now - last_input.get(peer, now) >= ACTIVE_IDLE_MS):
				connection_paused = true
				sim.frozen = true
				return timed_out
		if connection_paused:
			_resume()
		var was_result: bool = sim.phase == "result"
		sim.tick(dt)
		if was_result and sim.phase == "lobby":
			ready.clear()
	elif timeout == "countdown":
		if now >= deadline:
			for peer in vacancies:
				sim.resolve_vacancy(peer, use_bots)
			_resume()
	elif now >= deadline or votes.size() == admitted.size():
		var yes := votes.values().count(true)
		var no := votes.size() - yes
		if timeout == "continue":
			if no > yes:
				_end_timeout("Crew ended the match")
			else:
				timeout = "bot"
				deadline = now + VOTE_MS
		else:
			use_bots = yes > no
			timeout = "countdown"
			deadline = now + COUNTDOWN_MS
		votes.clear()
	if _empty_window_elapsed(now):
		exit_code = 0
	return timed_out


func _empty_window_elapsed(now: int) -> bool:
	return admitted.is_empty() and empty_since >= 0 and empty_paused_at < 0 and now - empty_since >= EMPTY_MS


func _resume() -> void:
	timeout = ""
	connection_paused = false
	votes.clear()
	vacancies.clear()
	sim.frozen = false
	for peer in admitted:
		var p: Dictionary = sim.players[peer]
		p.tp += 1 # Fence queued inputs sampled before the pause.
		p.atk = false
		p.inter = false
		p.ent = false
		p.awaiting_resume_input = true


func _end_timeout(why: String) -> void:
	for peer in vacancies:
		sim.resolve_vacancy(peer, false, false)
	_resume()
	sim.end_without_winner(why)


func snapshot(now: int) -> Dictionary:
	var data: Dictionary = sim.snapshot()
	data.room = {"name": last_name, "state": state(), "development": development,
		"ready": ready.keys(), "bots": sim.players.values().filter(func(p): return p.bot).map(func(p): return p.id),
		"timeout": "connection" if connection_paused else timeout, "remainingMs": maxi(0, deadline - now) if not timeout.is_empty() else 0, "vacancies": vacancies.values(),
		"votes": votes.values().count(true), "votesCast": votes.size(), "inputAcks": input_acks,
		"noEngineer": not sim.players.values().any(func(p): return p.role == 2 and not vacancies.has(p.id))}
	data.match_id = match_id
	data.result = sim.result
	return data
