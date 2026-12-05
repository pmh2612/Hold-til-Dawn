extends SceneTree

const Worker = preload("res://match-worker.gd")
const Protocol = preload("res://worker-control.gd")
const WALL := 1_700_000_000_000

class LocalWorker extends Worker:
	var events := []

	func _send(kind: String, data: Dictionary, _now: int) -> bool:
		events.append({"kind": kind, "data": data})
		return true

class ActionSim extends GameSim:
	var actions := []
	var inputs := []

	func action(peer, kind, arg) -> void:
		actions.append([peer, kind, arg])

	func input(id, _pos, _aim, _atk, _inter, _ent, _tp, sequence = null) -> void:
		inputs.append([id, sequence])

class ReplaySim extends GameSim:
	func start_match(_replay_seed: Variant = null) -> String:
		return super.start_match(12345)

class EscapeClient extends Main:
	func _ready() -> void:
		pass

class RoomClient extends Main:
	var history_in_full := []
	var node_batches := 0
	var chat_batches := 0
	var full_bytes := 0
	var compressed_bytes := 0

	@rpc("authority", "call_remote", "reliable")
	func s_room_state(wire: Dictionary) -> void:
		full_bytes = wire.size if wire.get("size") is int else 0
		compressed_bytes = wire.snapshot.size() if wire.get("snapshot") is PackedByteArray else 0
		super.s_room_state(wire)

	func _apply_room_state(revision: int, nodes: Array, history: Variant) -> void:
		history_in_full.append(history != null)
		super._apply_room_state(revision, nodes, history)

	@rpc("authority", "call_remote", "reliable")
	func s_node_changes(changes: PackedInt32Array) -> void:
		node_batches += 1
		super.s_node_changes(changes)

	@rpc("authority", "call_remote", "reliable")
	func s_chat_messages(messages: Array) -> void:
		chat_batches += 1
		super.s_chat_messages(messages)

var failures := 0


func _initialize() -> void:
	_run_checks.call_deferred()


func _run_checks() -> void:
	_check_admission()
	_check_pending_admission_budget()
	_check_reservations_under_pressure()
	_check_unbound_admission_fairness()
	_check_player_names()
	_check_address_admission_limit()
	_check_admission_networks()
	_check_demo_bots()
	check(_check_lobby_labels(), "lobby and result UI check reached its end")
	_check_online_escape()
	await _check_solo_lobby()
	_check_managed_gameplay_input()
	_check_input_budget()
	_check_sim_action_guards()
	_check_worker_actions()
	_check_match()
	_check_match_identity()
	_check_reliable_room_state()
	_check_missing_newer_room_state()
	var room_fixture := Node.new()
	root.add_child(room_fixture)
	await _check_unadmitted_rpcs(room_fixture)
	await _check_managed_room_delivery(room_fixture)
	for branch in room_fixture.get_children():
		var peer := get_multiplayer(branch.get_path()).multiplayer_peer
		if peer:
			peer.close()
		set_multiplayer(null, branch.get_path())
	room_fixture.free()
	_check_chest_snapshots()
	_check_timeout_paths()
	_check_stalled_input()
	_check_pause_budget()
	_check_pause_budget_after_departure_vote()
	_check_resume_interactions()
	_check_replacement()
	_check_five_night_transitions()
	_check_control()
	_check_empty()
	_check_admitted_room_survives_empty_timer()
	print("match-worker-check: %d failures" % failures)
	quit(int(failures > 0))


func check(ok: bool, label: String) -> void:
	if not ok:
		failures += 1
		push_error(label)


func _worker(game: GameSim = null, now := 0) -> Worker:
	var worker := LocalWorker.new(GameSim.new() if game == null else game, {"roomId": "crew", "generation": "new", "udp": 7778, "tcp": 2569,
		"key": Crypto.new().generate_random_bytes(32), "name": "Created room"}, now)
	worker.control.status = "online"
	worker.started = true
	return worker


func _check_sim_action_guards() -> void:
	var sim := GameSim.new()
	sim.add_player(1, "Lead", 2)
	sim.add_player(2, "Engineer", 2)
	for value in [0, 2]:
		sim.action(1, "role", value)
		sim.action(1, "mode", value)
		check(sim.players[1].role == value and sim.mode == value, "integer role and mode are accepted")
		for arg in ["2", true, null, 1.5, [], {}]:
			sim.action(1, "role", arg)
			sim.action(1, "mode", arg)
			var type := type_string(typeof(arg))
			check(sim.players[1].role == value, "role rejects " + type)
			check(sim.mode == value, "mode rejects " + type)
	sim.action(1, "start", 0)
	sim.mark_vacant(2)
	sim.resolve_vacancy(2, true)
	var bot: Dictionary = sim.players[2]
	sim.set_count(bot, "wood", 10)
	bot.pos = GameSim.WORKBENCH_POS
	sim.action(2, "craft", 0)
	check(bot.craft_idx == -1, "GameSim rejects replacement crafting")
	sim.nodes.clear()
	sim.world.rebuild(sim.nodes, sim.towers)
	var tower_spot: Vector2 = sim.free_tower_spot(0)
	bot.inside = false
	sim.set_count(bot, "titanium", GameSim.TOWER_COST.titanium)
	sim.set_count(bot, "hammer", 1)
	bot.pos = tower_spot
	sim.action(2, "tower", 0)
	check(sim.construction.is_empty(), "GameSim rejects replacement tower construction")
	bot.pos = tower_spot - GameSim.DOOR_DIR[0] * GameSim.T * 1.5
	var build := ["tower", tower_spot, false]
	sim.action(2, "build", build)
	check(sim.construction.is_empty(), "GameSim rejects replacement tower placement")
	bot.replacement = false
	sim.action(2, "build", build)
	check(sim.construction.size() == 1, "the placement request is valid for an ordinary Engineer")
	sim.construction.clear()
	bot.tower_build_t = 0.0
	bot.pos = tower_spot
	sim.action(2, "tower", 0)
	check(sim.construction.size() == 1, "the tower shortcut is valid for an ordinary Engineer")
	bot.pos = GameSim.WORKBENCH_POS
	sim.action(2, "craft", 0)
	check(bot.craft_idx == 0, "the craft request is valid for an ordinary Engineer")


func _check_worker_actions() -> void:
	var sim := ActionSim.new()
	var w := _worker(sim)
	_join(w, 2)
	_join(w, 3)
	w.action(3, "mode", 0)
	w.action(2, "mode", false)
	w.action(2, "role", 3)
	w.action(2, "pickup", 0)
	check(sim.actions.is_empty(), "lobby rejects invalid arguments, play actions and non-leader mode changes")
	w.action(2, "mode", 0)
	w.action(3, "role", 1)
	check(sim.actions == [[2, "mode", 0], [3, "role", 1]], "lobby forwards valid mode and role changes")
	_ready_all(w)
	w.action(2, "start", "0")
	check(w.state() == "waiting", "lobby rejects malformed start")
	w.action(2, "start", 0)
	check(w.state() == "playing", "lobby accepts a valid start")
	var cases := [
		["craft", 0, [-1, GameSim.RECIPES.size(), "0"]],
		["cancel_craft", 0, [false, 1]],
		["tower", 0, [{}]],
		["build", ["tower", Vector2.ZERO, false], [["wood", Vector2.ZERO, false], ["tower", Vector2.INF, false], ["tower", Vector2.ZERO, 0]]],
		["bandage", null, [false]],
		["use_item", Vector2.ZERO, [Vector2.INF, 0]],
		["select", GameSim.HOTBAR - 1, [GameSim.HOTBAR, -1, 1.0]],
		["move_item", ["inv", 0, "sto", GameSim.STORAGE_SLOTS - 1], [["inv", 0, "bad", 0], ["inv", -1, "sto", 0], ["inv", 0, "sto", GameSim.STORAGE_SLOTS], ["inv", 0, "chest:bad", 0]]],
		["move_item", ["inv", 0, "radio", 0], [["sto", 0, "radio", 0], ["inv", 0, "radio", 1]]],
		["move_item", ["chest:0", 0, "inv", 0], [["chest:-1", 0, "inv", 0], ["chest:0", GameSim.EXPLORATION_CHEST_SLOTS, "inv", 0]]],
		["open_chest", 0, [-1, str(0), sim.exploration_chests.size()]],
		["vote", 0, [true]],
		["chat", "Hello crew", [0, "", "x".repeat(SimChat.MAX_LENGTH + 1)]],
		["quick_chat", "help", [[], "unknown"]],
		["radio_open", 0, ["open"]],
		["radio_insert", -1, [-2, GameSim.COMPONENT_IDS.size(), "0"]],
		["radio_insert", 0, [Vector2.ZERO]],
		["radio_repair", 0, [true]],
		["pickup", 0, [[]]],
		["drop_slot", 0, [-1, sim.players[2].inv.size(), "0"]],
		["drop_slot", [0, 1], [[0, 0], [0, -1], [0, "1"], [0, 2147483648]]],
		["toggle_bow_ammo", 0, [-2, sim.players[2].inv.size(), "0"]],
		["interact_tap", 0, [{}]],
		["use_healing_flask", Vector2.ONE, [Vector2.INF, [0, 0]]],
	]
	if OS.is_debug_build():
		cases.append(["skip", 0, [false]])
	for entry in cases:
		var kind: String = entry[0]
		sim.actions.clear()
		w.action(2, kind, entry[1])
		check(sim.actions == [[2, kind, entry[1]]], kind + " forwards its valid argument")
		sim.actions.clear()
		for arg in entry[2]:
			w.action(2, kind, arg)
			check(sim.actions.is_empty(), kind + " rejects malformed argument " + str(arg))
	for kind in ["flask", "give", "unknown", "role", "mode", "start", "add_bot", "remove_bot", "lobby", "ready", "timeout_vote"]:
		sim.actions.clear()
		w.action(2, kind, 0)
		check(sim.actions.is_empty(), kind + " is absent from the playing action set")
	w.action(99, "chat", "Hello")
	check(sim.actions.is_empty(), "unadmitted peers cannot dispatch actions")
	sim.end_without_winner("Result")
	for peer in [2, 3]:
		w.action(peer, "lobby", 0)
	check(w.state() == "result", "managed results stay visible after manual lobby requests")
	w.update_game(10, 10000)
	check(w.state() == "waiting" and w.ready.is_empty(), "managed results return to the lobby on the timer")


func _check_chest_snapshots() -> void:
	var w := _worker()
	for peer in [2, 3, 4]:
		_join(w, peer)
	_ready_all(w)
	w.action(2, "start", 0)
	for peer in [2, 3]:
		var player: Dictionary = w.sim.players[peer]
		var chest = w.sim.exploration_chests[peer - 2]
		player.pos = chest.pos
		chest.opened = true
		w.sim.action(peer, "open_chest", chest.id)
	var data := w.snapshot(0)
	for peer in [2, 3]:
		var chest = w.sim.exploration_chests[peer - 2]
		var scoped := GameSim.snapshot_for(data, peer)
		check(scoped.chests == {peer: [chest.id, chest.slots]}, "chest viewer receives only their own open chest")
		check(scoped.room == data.room and scoped.sup == data.sup, "chest scoping preserves public room and supply state")
	check(GameSim.snapshot_for(data, 4).chests.is_empty(), "a distant peer receives no chest contents")
	check(GameSim.snapshot_for(data, 0).chests.is_empty(), "the shared packet contains no chest contents")
	check(data.chests.size() == 2, "scoping a snapshot preserves the original views for other recipients")


func _request(id: int, creator := false, role := 2, ttl := 10000) -> Dictionary:
	return {"requestId": "request-%d" % id, "identity": "human-%d" % id, "name": "Player %d with a long name" % id,
		"role": role, "creator": creator, "expiresAt": WALL + ttl}


func _challenge(worker: Worker, peer: int, ticket: String, nonce: String, now: int) -> Dictionary:
	worker.connected(peer, now)
	return worker.challenge(peer, Worker.PROTOCOL, Worker.CLIENT_BUILD, ticket, nonce, now)


func _proof(worker: Worker, peer: int, ticket: Dictionary, nonce: String, challenge: String, generation := "new") -> String:
	return Worker.ticket_proof(ticket.secret, worker.control.room_id, generation, ticket.ticketId, peer, nonce, challenge).hex_encode()


func _join(worker: Worker, peer: int, role := 2, now := 0) -> void:
	var ticket := worker.reserve(_request(peer, not worker.creator_admitted, role), now, WALL + now)
	_admit_ticket(worker, peer, ticket, now)


func _admit_ticket(worker: Worker, peer: int, ticket: Dictionary, now: int) -> void:
	if ticket.code != "reserved":
		check(false, "human reservation accepted")
		return
	var nonce := Protocol.random_hex(32)
	var challenge := _challenge(worker, peer, ticket.ticketId, nonce, now)
	check(challenge.code == "challenge" and worker.admit(peer, _proof(worker, peer, ticket, nonce, challenge.challenge), now) == "admitted", "human admitted")


func _check_admission() -> void:
	var w := _worker()
	check(w.reserve(_request(3), 0, WALL).code == "creator_pending", "creator first")
	var creator := _request(2, true)
	var ticket := w.reserve(creator, 0, WALL)
	check(ticket.code == "reserved" and w.reserve(creator, 0, WALL) == ticket, "reservation replay returns same ticket")
	check(w.reserve(_request(4, true), 0, WALL).code == "creator_pending", "one creator reservation")
	var nonce := Protocol.random_hex(32)
	w.connected(3, 0)
	check(w.challenge(3, Worker.PROTOCOL, Worker.CONTENT, ticket.ticketId, nonce, 0).code == "incompatible_content", "pre-acknowledgement client build rejected")
	w.disconnected(3, 0)
	w.connected(3, 0)
	check(w.challenge(3, Worker.PROTOCOL, "island-7-client-1", ticket.ticketId, nonce, 0).code == "incompatible_content", "client with the old snapshot layout is rejected during admission")
	for peer in [4, 5, 6, 7, 8]:
		var challenge := _challenge(w, peer, ticket.ticketId, nonce, 0)
		var proof := _proof(w, peer, ticket, nonce, challenge.challenge)
		match peer:
			4:
				proof = _proof(w, peer, ticket, nonce, challenge.challenge, "obsolete")
			5:
				proof = _proof(w, 4, ticket, nonce, challenge.challenge)
			6:
				proof = Worker.ticket_proof(Protocol.random_hex(32), "crew", "new", ticket.ticketId, peer, nonce, challenge.challenge).hex_encode()
		var now := Worker.CHALLENGE_MS if peer == 7 else 0
		var expected := "admitted" if peer == 8 else "invalid_proof"
		check(w.admit(peer, proof, now) == expected, "bound proof outcome for peer %d" % peer)
		check(w.admit(peer, proof, now) == "invalid_proof", "proof reuse rejected")
		check(w._report().available == 4, "proof attempts preserve one occupied seat")
		if peer in [4, 5, 6]:
			w.disconnected(peer, now)
	check(w.sim.leader() == 8 and w._report().name.length() == 16, "creator identity determines the first leader")
	check(w.reserve(creator, 0, WALL).code == "admitted", "consumed reserve replay reports its outcome")
	check(w.attempts.is_empty(), "failed proofs and incompatible builds release their attempts")
	check(w.connected(10, 0) and w.update_game(0, Worker.HANDSHAKE_MS) == [10], "abandoned ENet handshakes time out")
	_join(w, 9)
	for id in [11, 12, 13]:
		check(w.reserve(_request(id, false, 2, 5100), 5000, WALL + 5000).code == "reserved", "slot reserved")
	check(w._report().available == 0 and w.reserve(_request(14), 5000, WALL + 5000).code == "full", "sixth seat rejected")
	var cancelled: String = w.requests["request-11"].ticket
	var cancelled_challenge := _challenge(w, 11, cancelled, nonce, 5000)
	var cancelled_proof := Worker.ticket_proof(w.reservations[cancelled].secret, "crew", "new", cancelled, 11, nonce, cancelled_challenge.challenge).hex_encode()
	check(w._release(cancelled, "cancelled", 5000) and not w._release(cancelled, "cancelled", 5000), "cancel idempotent")
	check(w.admit(11, cancelled_proof, 5001) == "invalid_ticket", "cancelled proof rejected")
	var expiring: String = w.requests["request-12"].ticket
	var expiring_challenge := _challenge(w, 12, expiring, nonce, 5000)
	var expiring_proof := Worker.ticket_proof(w.reservations[expiring].secret, "crew", "new", expiring, 12, nonce, expiring_challenge.challenge).hex_encode()
	check(w.admit(12, expiring_proof, 5100) == "invalid_ticket" and w._report().available == 3, "expiry frees seats and rejects unused proof")
	check(w.reserve(_request(12, false, 2, 5100), 5100, WALL + 5100).code == "expired", "expired replay stays expired")
	w.disconnected(8, 6000)
	check(w.sim.leader() == 9 and w._report().name.begins_with("Player 9"), "waiting leader succession")
	w.control.status = "offline"
	check(w.reserve(_request(10), 6000, WALL + 6000).code == "recovering", "no reserves during recovery")


func _reserve_waiting_crew(w: Worker, first_ttl := 10000) -> Dictionary:
	_join(w, 30)
	var tickets := {}
	for peer in range(2, 6):
		tickets[peer] = w.reserve(_request(peer, false, 2, first_ttl if peer == 2 else 10000), 0, WALL)
	return tickets


func _check_address_admission_limit() -> void:
	var w := _worker()
	var tickets := _reserve_waiting_crew(w)
	var shared := "192.0.2.1"
	var distinct := "192.0.2.2"
	var nonce := Protocol.random_hex(32)
	var proofs := {}
	for peer in tickets:
		check(w.connected(peer, 0, shared), "each reserved crew member can connect from one address")
	check(w.attempts.size() == tickets.size(), "four simultaneous reserved joins fit behind the same address before any challenge")
	for peer in tickets:
		var ticket: Dictionary = tickets[peer]
		var challenge := w.challenge(peer, Worker.PROTOCOL, Worker.CLIENT_BUILD, ticket.ticketId, nonce, 0)
		if challenge.code != "challenge":
			check(false, "every simultaneous shared-address join can bind its own reservation")
			return
		proofs[peer] = _proof(w, peer, ticket, nonce, challenge.challenge)
	var retired: Array[int] = []
	check(w.connected(6, 0, shared) and w.connected(7, 0, shared), "remaining unbound peers can connect from the shared address")
	check(w.connected(8, 0, shared, retired) and retired == [6], "a full address replaces its oldest unbound peer")
	check(w.connected(9, 0, distinct, retired) and retired == [7], "a different address replaces the oldest unbound peer at the global limit")
	for peer in proofs:
		check(w.admit(peer, proofs[peer], 0) == "admitted", "the waiting crew can admit from one address")
	w.disconnected(8, 0)
	w.disconnected(9, 0)
	check(w.attempts.is_empty(), "admission and disconnect clear pending handshakes")

	var expiring := _worker()
	var ticket: Dictionary = _reserve_waiting_crew(expiring, 100)[2]
	check(expiring.connected(2, 0, shared), "an unbound peer can connect before presenting a ticket")
	var challenge := expiring.challenge(2, Worker.PROTOCOL, Worker.CLIENT_BUILD, ticket.ticketId, nonce, 0)
	check(challenge.code == "challenge", "a pending peer receives a challenge before expiry")
	check(expiring.connected(7, 100, shared, retired) and retired == [2], "ticket expiry retires its handshake before the next update")
	check(expiring.admit(2, _proof(expiring, 2, ticket, nonce, challenge.challenge), 100) != "admitted", "ticket expiry rejects the proof")
	for peer in range(8, 14):
		expiring.connected(peer, 100, "192.0.2.%d" % peer)
	check(expiring.attempts.size() == 3 + Worker.UNADMITTED_SLACK, "expired reservations cannot increase the shared connection budget")

	var unknown := _worker()
	var unknown_tickets := _reserve_waiting_crew(unknown)
	for peer in range(2, 7):
		unknown.connected(peer, 0)
	check(unknown.attempts.size() == 4 and unknown.connected(7, 0, distinct),
		"empty addresses share the per-address limit even with space in the global budget")
	unknown._release(unknown_tickets[2].ticketId, "cancelled", 0)
	unknown._release(unknown_tickets[3].ticketId, "cancelled", 0)
	check(unknown.connected(8, 0, "", retired) and retired == [3, 4, 5] and unknown.attempts.has(7),
		"a smaller address budget retires the surplus without displacing a different address")
	unknown._release(unknown_tickets[4].ticketId, "cancelled", 0)
	unknown._release(unknown_tickets[5].ticketId, "cancelled", 0)
	check(not unknown.connected(9, 0, distinct, retired) and retired.is_empty() and unknown.attempts.keys() == [6, 7, 8],
		"an address with too few attempts of its own to fit a smaller budget cannot displace other addresses")


func _check_pending_admission_budget() -> void:
	var w := _worker()
	_join(w, 2)
	for peer in range(3, 6):
		_join(w, peer)
	for peer in range(6, 16):
		w.connected(peer, 0, "192.0.2.1" if peer < 11 else "192.0.2.2")
	check(w.attempts.size() == 2, "two addresses share a two-attempt budget before a reservation")
	check(w._report().available == 1, "unadmitted connections cannot occupy a crew seat")
	# Four humans and the pending peers must leave room in the transport for the reserved fifth human.
	if w.admitted.size() + w.attempts.size() < Worker.TRANSPORT_PEERS:
		_join(w, 16)
	check(w.admitted.has(16), "a reserved joiner can admit while two addresses have outstanding attempts")
	w.disconnected(16, 0)
	var rejoin := _request(17)
	rejoin.identity = "human-16"
	_admit_ticket(w, 17, w.reserve(rejoin, 0, WALL), 0)
	check(w.admitted.get(17) == "human-16", "a departing crew member can obtain another reservation and rejoin")

	var unknown_address := _worker()
	check(unknown_address.connected(2, 0) and unknown_address.connected(3, 0)
		and unknown_address.connected(4, 0) and unknown_address.attempts.size() == 2,
		"an empty address still shares the pending connection budget")
	check(unknown_address.connected(5, Worker.HANDSHAKE_MS) and unknown_address.attempts.keys() == [5],
		"expired attempts do not consume the pending connection budget")
	unknown_address.sim.phase = "day"
	check(not unknown_address.connected(5, 2 * Worker.HANDSHAKE_MS), "playing room refuses new connections")
	unknown_address.connection_paused = true
	check(not unknown_address.connected(6, 2 * Worker.HANDSHAKE_MS), "paused room refuses new connections")
	unknown_address.connection_paused = false
	unknown_address.sim.phase = "result"
	check(not unknown_address.connected(7, 2 * Worker.HANDSHAKE_MS), "result room refuses new connections")


func _check_player_names() -> void:
	var w := _worker()
	for codepoint in [0x001f, 0x007f, 0x061c, 0x200b, 0x200e, 0x200f, 0xfeff, 0x2060] \
			+ range(0x202a, 0x202f) + range(0x2066, 0x206a):
		var request := _request(codepoint, true)
		request.name = "Crew" + String.chr(codepoint)
		var result := w.reserve(request, 0, WALL)
		check(result.code == "invalid_request", "name rejects U+%04X" % codepoint)
		if result.code == "reserved":
			w._release(result.ticketId, "cancelled", 0)
	check(not Worker._valid_name("🌅".repeat(65)), "65 Unicode characters are refused")
	check(Worker._valid_name("🌅".repeat(64)), "64 Unicode characters are allowed")
	var request := _request(2, true)
	request.name = "می‌روم 👩‍🔧"
	check(w.reserve(request, 0, WALL).code == "reserved", "name permits Persian ZWNJ and emoji ZWJ")


func _check_reservations_under_pressure() -> void:
	for creator in [true, false]:
		var w := _worker()
		if not creator:
			_join(w, 20)
		w.connected(45, 0, "192.0.2.1")
		w.connected(46, 0, "192.0.2.1")
		var ticket := w.reserve(_request(21, creator, 2, Worker.TICKET_MS), 1, WALL + 1)
		var nonce := Protocol.random_hex(32)
		var challenge := {}
		var next_peer := 50
		for now in [20, 1020, 2020, 5020, 6020, 7020]:
			w.update_game(0, now)
			# Refill available attempts before and after the ticketed peer sends its first message.
			for address in ["192.0.2.1", "192.0.2.2", "192.0.2.3"]:
				for i in 3:
					next_peer += 1
					if w.connected(next_peer, now, address) and i == 0:
						check(w.challenge(next_peer, Worker.PROTOCOL, Worker.CLIENT_BUILD, "", nonce, now).code == "invalid_ticket",
							"invalid begin is rejected under admission pressure")
						check(not w.attempts.has(next_peer), "invalid begin releases its slot immediately")
			if now == 5020 and w.connected(21, now, "192.0.2.4"):
				challenge = w.challenge(21, Worker.PROTOCOL, Worker.CLIENT_BUILD, ticket.ticketId, nonce, now)
				if challenge.code == "challenge" and w.connected(47, now, "192.0.2.4"):
					check(w.challenge(47, Worker.PROTOCOL, Worker.CLIENT_BUILD, ticket.ticketId, nonce, now).code != "challenge",
						"only one live attempt can bind the same reservation")
			check(w.attempts.size() + w.admitted.size() < Worker.TRANSPORT_PEERS, "admission pressure leaves transport headroom")
		var kind := "creator" if creator else "reserved joiner"
		check(challenge.get("code") == "challenge", "%s reaches the challenge while attempts keep refilling" % kind)
		check(w.attempts.has(21), "%s's challenged connection survives continued admission pressure" % kind)
		if challenge.get("code") == "challenge":
			check(w.admit(21, _proof(w, 21, ticket, nonce, challenge.challenge), 7020) == "admitted",
				"%s completes admission during sustained contention" % kind)


func _check_unbound_admission_fairness() -> void:
	var addresses := ["192.0.2.1", "192.0.2.2"]
	var ticket_address := "192.0.2.3"
	var nonce := Protocol.random_hex(32)
	for creator in [true, false]:
		for prefilled in [false, true]:
			for pattern in ["A", "B", "AB", "BA", "AAAAABBBBB", "BBBBBAAAAA"]:
				var w := _worker()
				if not creator:
					_join(w, 20)
				var ticket := w.reserve(_request(21, creator), 0, WALL)
				var label := "%s, prefilled=%s, pattern=%s" % ["creator" if creator else "joiner", prefilled, pattern]
				if prefilled:
					w.connected(10, 0, addresses[0])
					w.connected(11, 0, addresses[0])
					w.connected(12, 0, addresses[1])
				check(w.connected(21, 1, ticket_address), "%s connects with its reservation" % label)
				for i in 30:
					var address: String = addresses[int(pattern[i % pattern.length()] == "B")]
					w.connected(50 + i, 2, address)
				check(w.attempts.has(21), "%s keeps its unbound attempt" % label)
				var challenge := w.challenge(21, Worker.PROTOCOL, Worker.CLIENT_BUILD, ticket.ticketId, nonce, 2)
				check(challenge.code == "challenge", "%s reaches the challenge" % label)
				if challenge.code == "challenge":
					check(w.admit(21, _proof(w, 21, ticket, nonce, challenge.challenge), 2) == "admitted",
						"%s completes admission" % label)

	for reservations in range(1, Worker.CAPACITY):
		var w := _worker()
		_join(w, 20)
		for i in reservations:
			w.reserve(_request(21 + i), 0, WALL)
		var budget := reservations + Worker.UNADMITTED_SLACK
		var retired: Array[int] = []
		w.connected(21, 0, ticket_address)
		for i in range(1, budget):
			check(w.connected(50 + i, 0, "198.51.100.%d" % i, retired) and retired.is_empty() and w.attempts.has(21),
				"fewer distinct addresses than the unbound budget leave the oldest singleton in place")
		check(w.connected(50 + budget, 0, "198.51.100.%d" % budget, retired) and retired == [21],
			"at the distinct-address limit the oldest singleton can be replaced")


func _check_input_budget() -> void:
	var sim := ActionSim.new()
	var w := _worker(sim)
	_join(w, 2)
	_join(w, 3)
	for sequence in range(1, 7):
		w.submit_input(2, Vector2.ZERO, 0, false, false, false, 0, sequence, sequence)
	w.submit_input(2, Vector2.ZERO, 0, false, false, false, 0, 5, 7)
	w.submit_input(3, Vector2.ZERO, 0, false, false, false, 0, 1, 7)
	check(w.input_acks[2] == 6 and w.last_input[2] == 6,
		"the latest fresh input in a burst drives acknowledgement and liveness")
	w.update_game(0, 7)
	check(sim.inputs == [[2, 1], [2, 2], [2, 3], [3, 1], [2, 6]], "each peer has a separate budget and its newest input wins")
	w.submit_input(2, Vector2.ZERO, 0, false, false, false, 0, 7, 8)
	check(sim.inputs.back() == [2, 7], "the next tick can apply fresh input immediately")


func _check_unadmitted_rpcs(fixture: Node) -> void:
	var server := ENetMultiplayerPeer.new()
	server.set_bind_ip("127.0.0.1")
	check(server.create_server(0, 2) == OK, "RPC eligibility fixture opens a server")
	var endpoint := Main.new()
	var sim := ActionSim.new()
	endpoint.sim = sim
	_room_test_endpoint(fixture, endpoint, server)
	var peer := ENetMultiplayerPeer.new()
	check(peer.create_client("127.0.0.1", server.host.get_local_port()) == OK, "RPC eligibility fixture opens a client")
	var client := Main.new()
	# This endpoint has no directory or direct join request.
	client.connection = Main.Connection.RESERVING
	_room_test_endpoint(fixture, client, peer)
	if not await _wait_for_room_state(func(): return not endpoint.multiplayer.get_peers().is_empty(), "RPC eligibility fixture connects a real peer"):
		return
	var id := peer.get_unique_id()
	check(id > 1 and not endpoint._gameplay_rpc_allowed(id), "a connected direct peer needs a player before gameplay RPCs")
	client.c_input.rpc_id(1, Vector2.ZERO, 0.0, false, false, false, 0, 1)
	client.c_action.rpc_id(1, "chat", "Hello")
	await create_timer(0.1).timeout
	check(sim.inputs.is_empty(), "unadmitted input does not reach the direct-host simulation")
	check(sim.actions.is_empty(), "unadmitted action does not reach the direct-host simulation")
	check(sim.add_player(id, "Scout", 0) and endpoint._gameplay_rpc_allowed(id), "a joined direct peer can use gameplay RPCs")
	endpoint.worker = _worker(sim)
	check(not endpoint._gameplay_rpc_allowed(id), "a managed peer needs ticket admission even when its simulation player exists")
	client.c_input.rpc_id(1, Vector2.ZERO, 0.0, false, false, false, 0, 2)
	client.c_action.rpc_id(1, "chat", "Hello")
	await create_timer(0.1).timeout
	check(sim.inputs.is_empty() and sim.actions.is_empty(), "unadmitted gameplay RPCs do not reach the managed simulation")
	endpoint.worker.sim.phase = "day"
	var late_peer := ENetMultiplayerPeer.new()
	check(late_peer.create_client("127.0.0.1", server.host.get_local_port()) == OK, "late admission fixture opens a client")
	var late := Main.new()
	late.connection = Main.Connection.CONNECTING
	late.worker_linked = true
	peer.close()
	_room_test_endpoint(fixture, late, late_peer)
	await _wait_for_room_state(func(): return late.notice == "Match already running", "late connection displays the match-started result")


func _check_admission_networks() -> void:
	var w := _worker()
	_join(w, 30)
	var tickets := {2: w.reserve(_request(2), 0, WALL)}
	var retired: Array[int] = []
	check(w.connected(6, 0, "2001:db8::6") and w.connected(7, 0, "2001:db8::7"), "a shared IPv6 /64 can hold two unbound attempts")
	check(w.connected(8, 0, "2001:0DB8:0000:0:0:0:0:8", retired) and retired == [6], "expanded IPv6 uses the same /64 as compressed IPv6")
	check(w.connected(9, 0, "2001:db8::9%en0", retired) and retired == [7], "an IPv6 zone suffix does not change the /64")
	check(w.connected(10, 0, "2001:db8:0:1::1", retired) and retired.is_empty(), "another IPv6 /64 can connect")
	for peer in range(3, 6):
		tickets[peer] = w.reserve(_request(peer), 0, WALL)
	var nonce := Protocol.random_hex(32)
	for peer in tickets:
		var ticket: Dictionary = tickets[peer]
		check(w.connected(peer, 100, "2001:db8::%x" % peer), "the waiting crew can start admission from one IPv6 network")
		var challenge := w.challenge(peer, Worker.PROTOCOL, Worker.CLIENT_BUILD, ticket.ticketId, nonce, 100)
		check(w.admit(peer, _proof(w, peer, ticket, nonce, challenge.challenge), 100) == "admitted",
			"the waiting crew can admit from one IPv6 network")
	w.disconnected(10, 100)
	w.update_game(0, Worker.HANDSHAKE_MS + 100)
	check(w.attempts.is_empty(), "IPv6 admission, disconnect and expiry clear pending attempts")

	var mapped := _worker()
	_join(mapped, 30)
	mapped.reserve(_request(2), 0, WALL)
	check(mapped.connected(2, 0, "::FFFF:203.0.113.7"), "an IPv4-mapped peer can connect")
	check(mapped.connected(3, 0, "0:0:0:0:0:ffff:cb00:7107"), "a hex-encoded IPv4-mapped peer uses the same address")
	check(mapped.connected(7, 0, "203.0.113.7", retired) and retired == [2], "mapped and plain IPv4 share an admission bucket")
	check(mapped.connected(8, 0, "::ffff:203.0.113.7", retired) and retired == [3], "a mapped spelling cannot bypass a full IPv4 bucket")
	check(mapped.connected(9, 0, "203.0.113.8"), "a different IPv4 address can still connect")


func _ready_all(w: Worker) -> void:
	for peer in w.admitted:
		w.action(peer, "ready", true)


func _check_demo_bots() -> void:
	var w := _worker()
	w.development = true
	_join(w, 2, 0)
	var development_lobby := w.snapshot(0)
	w.action(2, "add_bot", 0)
	check(w.sim.players.size() == 2 and w.snapshot(0).room.bots == [-1] and w.sim.players[-1].role == 2, "leader adds Engineer bot to snapshot")
	check(w._report().bots == 1 and w._report().available == 3, "bot occupies directory seat")
	_join(w, 3, 0)
	w.action(3, "remove_bot", 0)
	w.action(3, "add_bot", 0)
	check(w.sim.players.size() == 3, "non-leader cannot change bots")
	w.action(2, "remove_bot", 0)
	check(w.snapshot(0).room.bots.is_empty() and w._report().available == 3, "leader removes bot and frees seat")
	var pending := w.reserve(_request(4), 0, WALL)
	for i in 4:
		w.action(2, "add_bot", 0)
	check(pending.code == "reserved" and w._report().available == 0 and w.sim.players.size() == 4, "bots respect reserved capacity")
	w.action(2, "start", 0)
	check(w.state() == "waiting", "development start requires ready human")
	w.action(2, "ready", true)
	w.action(2, "start", 0)
	check(w.state() == "playing", "ready human and Engineer bot can development start")
	var production := _worker()
	_join(production, 2, 2)
	check(_check_demo_bot_controls(development_lobby, production), "demo bot UI check reached its end")
	production.action(2, "add_bot", 0)
	production.action(2, "ready", true)
	production.action(2, "start", 0)
	check(production.sim.players.size() == 1, "production rejects bots")
	check(production.state() == "playing", "a single ready Engineer can start without a minimum crew size")
	var succession := _worker()
	succession.development = true
	_join(succession, 2)
	succession.action(2, "add_bot", 0)
	_join(succession, 3)
	succession.disconnected(2, 0)
	check(succession.sim.leader() == 3, "bot never becomes leader")
	succession.disconnected(3, 0)
	check(succession.sim.players.is_empty(), "bots leave with last human")


func _ui_client() -> Main:
	var client := Main.new()
	client.cinfo = JSON.parse_string(FileAccess.get_file_as_string(Main.CHARS + "chars.json"))
	for skin in Main.ROLE_SKIN:
		client.csheet[skin] = load(Main.CHARS + skin + ".png")
	client._build_ui()
	return client


func _check_demo_bot_controls(development_lobby: Dictionary, production: Worker) -> bool:
	var client := _ui_client()
	client.my_id = 2
	client.snap = development_lobby
	client.lobby_ui()
	check(client.front_end.bot_row.visible and not client.front_end.bot_buttons[0].disabled, "development worker offers Add Bot to the leader")
	client.snap = production.snapshot(0)
	client.lobby_ui()
	check(not client.front_end.bot_row.visible and not client.front_end.roster[1].meta.text.contains("bot"), "production lobby hides bot controls and hints on a debug client")
	client.free()
	return true


func _check_lobby_labels() -> bool:
	# Direct and managed rooms label crew members differently.
	var client := _ui_client()
	client.my_id = 2
	client.snap = {"ph": "lobby", "leader": 2, "mode": 0, "msg": "",
		"ps": {2: ["Alice", 2], 3: ["Bob", 1], -1: ["Bot Scout", 0]}}
	client.lobby_ui()
	check(client.front_end.roster[0].you.visible and client.front_end.roster[0].meta.text == "Engineer", "direct lobby labels the local row You")
	check(not client.front_end.roster[1].you.visible and client.front_end.roster[1].meta.text == "Healer" and client.front_end.roster[1].badge.text == "CREW", "direct lobby labels a remote human Crew")
	check(client.front_end.roster[2].meta.text == "Scout" and client.front_end.roster[2].badge.text == "BOT", "direct lobby labels a negative-id bot AI teammate")
	# A managed room marks both negative-id and managed bot identifiers as AI, and shows human readiness.
	client.connection = Main.Connection.CREW
	client.snap = {"ph": "lobby", "leader": 2, "mode": 0, "msg": "", "room": {"ready": [2], "bots": [4]},
		"ps": {2: ["Alice", 2], 3: ["Bob", 1], 4: ["Bot Healer", 1]}}
	client.lobby_ui()
	check(client.front_end.roster[0].meta.text == "Engineer" and client.front_end.roster[0].badge.text == "✓ READY", "managed lobby shows the local player's Ready state")
	check(client.front_end.roster[1].meta.text == "Healer" and client.front_end.roster[1].badge.text == "NOT READY", "managed lobby shows a waiting human's state")
	check(client.front_end.roster[2].meta.text == "Healer" and client.front_end.roster[2].badge.text == "BOT", "a managed bot identifier still reads AI teammate")
	check(client.front_end.roster[0].you.visible and client.front_end.roster.slice(1).all(func(r): return not r.you.visible),
		"a managed lobby never labels a remote row You")
	# The same rows from a real direct lobby snapshot: one You per client, and only that client's row.
	var direct := GameSim.new()
	for id in [1, 2, 3]:
		direct.add_player(id, "Player%d" % id, 2 - id + 1)
	direct.action(1, "add_bot", 0)
	var lobby_snap: Dictionary = direct.snapshot()
	client.connection = Main.Connection.DIRECTORY
	var seen_you := 0
	for id in [1, 2, 3]:
		client.my_id = id
		client.snap = lobby_snap
		client.lobby_ui()
		var you_rows: Array = client.front_end.roster.filter(func(r): return r.you.visible)
		seen_you += you_rows.size()
		check(you_rows.size() == 1 and client.front_end.roster[id - 1].you.visible, "client %d marks exactly its own row You" % id)
		check(client.front_end.roster.filter(func(r): return not r.you.visible and r.badge.text == "CREW").size() == 2, "client %d marks the two remote humans Crew" % id)
		check(client.front_end.roster.filter(func(r): return r.badge.text == "BOT").size() == 1, "client %d marks the lobby bot AI teammate" % id)
	check(seen_you == 3, "a direct lobby shows exactly one You per client and none twice")
	# Banner guard: visible in a live match, gone under the solo pause overlay, unchanged by the HUD layout.
	client.connection = Main.Connection.DIRECTORY
	client.snap = {"ph": "night"}
	client.pause_menu.paused = false
	check(client.phase_banner_visible("night"), "the phase banner shows during a live phase")
	client.pause_menu.paused = true
	check(not client.phase_banner_visible("night"), "the phase banner hides while the solo pause overlay is open")
	client.pause_menu.paused = false
	check(client.phase_banner_visible("result") == false and client.phase_banner_visible("lobby") == false,
		"the phase banner stays off outside a running match")
	client.snap = {"ph": "result", "result": [false, "Generator destroyed at door A", 2]}
	check(not client.result_without_winner() and not client.phase_banner_visible("result") and client.result_triple() == client.snap.result,
		"solo result arrays display as wins or losses without a vote banner")
	client.snap = {"ph": "result", "result": "no_winner", "result_info": [false, "Match ended by vote", 2]}
	check(client.result_without_winner() and client.phase_banner_visible("result") and client.result_triple() == client.snap.result_info,
		"managed vote results keep the neutral banner and result details")
	client.free()
	return true


func _check_online_escape() -> void:
	var client := EscapeClient.new()
	root.add_child(client)
	var escape := InputEventKey.new()
	escape.physical_keycode = KEY_ESCAPE
	escape.pressed = true
	for phase_and_state in [["lobby", Main.Connection.CREW], ["result", Main.Connection.MATCH], ["day", Main.Connection.MATCH]]:
		var peer := ENetMultiplayerPeer.new()
		check(peer.create_mesh(2) == OK, "online Esc fixture has a peer without opening a socket")
		client.multiplayer.multiplayer_peer = peer
		client.connection = phase_and_state[1]
		client.my_id = 2
		client.snap = {"ph": phase_and_state[0]}
		client.pause_menu.paused = false
		client._unhandled_input(escape)
		if phase_and_state[0] == "day":
			check(client.networked() and client.pause_menu.paused, "Esc opens the online match pause overlay")
		else:
			check(not client.networked() and client.notice == "Left the room" and not client.pause_menu.paused,
				"Esc leaves the online " + phase_and_state[0])
		peer.close()
		client.multiplayer.multiplayer_peer = null
	client.free()


func _check_solo_lobby() -> void:
	var client := Main.new()
	root.add_child(client)
	var ui := client.front_end
	ui.solo_btn.pressed.emit()
	var in_lobby: bool = client.solo and not client.networked() and client.sim != null and client.sim.phase == "lobby"
	check(in_lobby, "Play Solo opens the local lobby before starting a match")
	if in_lobby:
		for frame in 4:
			await physics_frame
		await process_frame
		await process_frame
		check(client.lobby_panel.visible and client.snap.leader == client.my_id and not ui.start_btn.disabled,
			"the solo player leads the visible crew lobby and can start")
		check(ui.mode_buttons[1].button_pressed and client.sim.players.size() == 1,
			"the solo lobby defaults to Medium with no automatic bots")
		check(ui.mode_buttons.all(func(button): return not button.disabled) and ui.roster[1].solo_role.visible and not ui.bot_row.visible,
			"the solo leader can choose a mode and add or remove bots")
		ui.mode_buttons[2].pressed.emit()
		client.set_solo_bot(1, 0)
		client.set_solo_bot(1, -1)
		check(client.sim.players.size() == 1, "Empty removes the selected AI teammate before the match")
		client.set_solo_bot(1, 0)
		client.set_solo_bot(2, 1)
		client.set_solo_bot(3, 0)
		ui.start_btn.pressed.emit()
		check(client.sim.phase == "day" and client.sim.mode == 2
			and client.sim.players.values().filter(func(p): return p.bot).size() == 3,
			"Start launches the solo match with the chosen mode and bot count")
	client.free()


func _check_managed_gameplay_input() -> void:
	var client := Main.new()
	client.my_id = 2
	client.snap = {"ps": {2: []}, "room": {}}
	var shortcut := InputEventKey.new()
	shortcut.physical_keycode = KEY_H
	shortcut.pressed = true
	for phase_and_state in [["lobby", "waiting"], ["result", "result"]]:
		client.snap.ph = phase_and_state[0]
		client.snap.room.state = phase_and_state[1]
		client._unhandled_input(shortcut)
		check(not client.gameplay_hud.help_open, "gameplay shortcuts are inactive in a managed " + phase_and_state[1] + " room")
		client.gameplay_hud.help_open = false
	client.snap.ph = "day"
	client.snap.room = {"state": "timeout", "timeout": "continue"}
	check(not client.chat_ui.available(), "managed departure votes suspend team chat input")
	client.snap.room = {"state": "playing"}
	client._unhandled_input(shortcut)
	check(client.gameplay_hud.help_open and client.chat_ui.available(), "managed gameplay input resumes with play")
	client.free()


func _check_match() -> void:
	var w := _worker()
	_join(w, 2, 0)
	_join(w, 3, 1)
	_ready_all(w)
	w.action(2, "start", 0)
	check(w.state() == "waiting", "two humans cannot start")
	_join(w, 4, 0)
	_ready_all(w)
	w.action(2, "start", 0)
	check(w.state() == "waiting", "Engineer required")
	w.action(4, "role", 2)
	check(w.ready.is_empty(), "role clears Ready")
	_ready_all(w)
	w.action(3, "mode", 0)
	check(w.sim.mode == 1 and w.ready.size() == 3, "non-leader cannot change mode")
	w.action(2, "mode", 0)
	check(w.ready.is_empty() and w.sim.mode == 0, "leader's mode change clears Ready")
	w.action(3, "ready", true)
	w.action(3, "ready", false)
	w.action(999, "ready", true)
	w.action(2, "add_bot", 0)
	check(w.ready.is_empty() and w.sim.players.size() == 3, "Ready toggles and unauthorized work is ignored")
	_ready_all(w)
	w.action(3, "start", 0)
	check(w.state() == "waiting", "non-leader cannot start")
	var pending := _request(5)
	var assigned := w.reserve(pending, 0, WALL)
	var nonce := Protocol.random_hex(32)
	var challenge := _challenge(w, 5, assigned.ticketId, nonce, 0)
	check(w.connected(6, 0), "another client connected before Start")
	w.action(2, "start", 0)
	check(w.state() == "playing", "three Ready humans start the match")
	check(w.reservations.is_empty() and w.reserve(pending, 1, WALL + 1).code == "room_started", "start cancels reserves")
	check(w.admit(5, _proof(w, 5, assigned, nonce, challenge.challenge), 1) == "room_started"
		and w.challenge(6, Worker.PROTOCOL, Worker.CLIENT_BUILD, assigned.ticketId, nonce, 1).code == "room_started",
		"assigned ticket reports Start before or after challenge for an already-connected peer")
	w._expire_tickets(10000)
	check(not w.started_tickets.has(assigned.ticketId), "Start outcome expires with the original ticket")
	var hero: Dictionary = w.sim.players[2]
	var start: Vector2 = hero.pos
	w.sim.input(2, start + Vector2.RIGHT * 900, 0, false, false, false, hero.tp, 1)
	check(hero.pos.distance_to(start) <= GameSim.SPEED * 0.1 + 0.01 and hero.input_sequence == 1, "movement is server-limited")
	w.sim.input(2, start, 0, true, true, true, hero.tp, 1)
	check(not hero.atk, "replayed input ignored")
	hero.hp = 17
	w.sim.set_count(hero, "wood", 11)
	hero.weapon = "stone_spear"
	hero.armour = 1
	var position: Vector2 = hero.pos
	w.sim.players[3].channel = 1.0
	w.sim.spawn(0, w.sim.active[0], 10.0)
	w.sim.proj.append({"pos": Vector2.ONE, "vel": Vector2.ZERO, "dmg": 1.0, "ttl": 1.0})
	var t: float = w.sim.t
	var enemies := w.sim.enemies.duplicate(true)
	w.disconnected(2, 100)
	w.action(2, "timeout_vote", ["continue", false])
	w.action(3, "timeout_vote", ["continue", true])
	w.action(3, "timeout_vote", ["continue", false])
	check(w.votes.get(3) == false, "player can change a vote while its stage is open")
	w.action(3, "timeout_vote", ["continue", true])
	w.action(3, "timeout_vote", ["continue", false], w.deadline)
	check(w.votes.get(3) == true, "vote changes at the deadline are ignored")
	var old_tp: int = w.sim.players[3].tp
	check(w.receive_input(3, 1, 1000) and not w.receive_input(3, 1, 1001) and w.snapshot(1001).room.inputAcks[3] == 1,
		"frozen input is acknowledged once for liveness")
	w.sim.input(3, Vector2.ZERO, 0, true, true, true, w.sim.players[3].tp, 1)
	w.action(3, "bandage", 0)
	w.update_game(1.0, 1100)
	check(w.state() == "timeout" and w.sim.t == t and w.sim.players[3].channel == 1.0 and not w.sim.players[3].atk
		and enemies == w.sim.enemies and w.sim.proj[0].pos == Vector2.ONE, "world, channels and input freeze")
	w.action(4, "timeout_vote", ["continue", false])
	w.update_game(0, 1100)
	check(w.timeout == "bot", "tie continues")
	w.action(3, "timeout_vote", ["bot", true])
	w.update_game(0, 1101)
	w.disconnected(4, 1102)
	w.update_game(0, 1102)
	check(w.timeout == "countdown", "all remaining humans voted for bots")
	w.update_game(0, 4101)
	check(w.sim.frozen, "countdown lasts three seconds")
	w.update_game(0, 4102)
	check(w.state() == "playing" and w.sim.players[2].bot and w.sim.players[4].bot, "one replacement per vacancy")
	w.sim.input(3, Vector2.ZERO, 0, true, true, true, old_tp, 2)
	check(w.sim.players[3].tp > old_tp and not w.sim.players[3].atk, "resume ignores pre-pause input")
	check(hero.pos == position and hero.hp == 17 and w.sim.count(hero, "wood") == 11 and hero.weapon == "stone_spear" and hero.armour == 1
		and hero.role == 0 and hero.maxhp == SimPlayers.ROLE_HP[0], "replacement preserves state and equipment")
	check(w.snapshot(4102).room.name.length() == 16 and w.snapshot(4102).room.name == w.sim.players[3].name,
		"room name follows the successor with a 16-character cap")
	check(w.sim.players.size() == 3 and w._report().bots == 2 and w.sim.leader() == 3, "replacement counts in population and cannot lead")
	w.sim.proj.clear()
	w.sim.boss_plan = [0, 1]
	w.sim.spawn_boss()
	var hp: float = w.sim.enemies.back().maxhp
	check(is_equal_approx(hp, SimBalance.boss_hp(SimBosses.BOSS_KINDS[0][2], w.sim.k, 3, w.sim.mode)), "boss scaling includes replacements")
	w.sim.enemies.clear()
	var with_bots := _drain_wave(w.sim)
	w.sim.enemies.clear()
	w.sim.carry = 0
	w.sim.remove_character(2)
	w.sim.remove_character(4)
	var without_bots := _drain_wave(w.sim)
	check(with_bots.x > without_bots.x and with_bots.y > without_bots.y and without_bots.y > 0, "night quota and births include replacements (%s > %s)" % [with_bots, without_bots])
	w.disconnected(3, 4200)
	check(w.state() == "result" and w.sim.result == "no_winner" and not w.sim.frozen, "last human leaves, match ends immediately")
	w.update_game(10, 14200)
	check(w.state() == "waiting" and w.ready.is_empty() and w.sim.players.is_empty(), "lobby reset clears Ready and bots")


func _check_match_identity() -> void:
	var w := _worker(ReplaySim.new())
	_join(w, 2)
	_join(w, 3)
	_ready_all(w)
	w.action(2, "start", 0)
	var started := w.snapshot(0)
	var match_id: Variant = started.get("match_id", 0)
	var world_seed: int = w.sim.seed_at_start
	check(w.state() == "playing" and not started.has("seed") and match_id is int and match_id != 0,
		"player snapshots carry a nonzero match ID and keep the world seed private")
	w.receive_input(3, 1, 900)
	w.update_game(0, 900)
	check(w.connection_paused, "the match pauses when one player stalls")
	w.receive_input(2, 1, 1000)
	w.update_game(0, 1000)
	check(w.state() == "playing" and w.snapshot(1000).get("match_id", 0) == match_id,
		"resuming preserves the match ID")
	w.sim.end_without_winner("Result")
	check(w._report().get("seed") == str(world_seed) and not w.snapshot(1000).has("seed"),
		"only the authenticated result report retains the world seed")
	w.update_game(10, 2000)
	_ready_all(w)
	w.action(2, "start", 0, 2000)
	var rematch := w.snapshot(2000)
	var rematch_id: Variant = rematch.get("match_id", 0)
	check(w.state() == "playing" and w.sim.seed_at_start == world_seed and not rematch.has("seed")
		and rematch_id is int and rematch_id != 0 and rematch_id != match_id,
		"a rematch gets a new ID even with the same world seed")
	check(rematch.room_revision > started.room_revision, "a rematch requires fresh reliable room state")


func _check_reliable_room_state() -> void:
	var sim := GameSim.new()
	sim.add_player(1, "Engineer", 2)
	sim.start_match(42)
	var client := Main.new()
	root.add_child(client)
	client.my_id = 1
	client.headless_session = true
	client.s_snap(sim.snapshot())
	check(client.snap.is_empty(), "a gameplay snapshot arriving before reliable room state is ignored")
	client._apply_room_state(sim.room_revision, sim.snapshot_nodes(), sim.chat.messages)
	client.s_snap(sim.snapshot())
	var old_snapshot: Dictionary = sim.snapshot()
	sim.set_node_amount(sim.nodes[0], 0)
	sim.action(1, "chat", "Scouted the island")
	# Drop the dynamic snapshot containing this tick's player and generator state.
	client.s_node_changes(sim.take_node_changes())
	client.s_chat_messages(sim.chat.take_messages())
	check(client.snap.nodes[0][2] == 0 and client.chat_ui.history.size() == 1,
		"node depletion and chat reach a client without a subsequent dynamic snapshot")
	sim.to_lobby()
	check(sim.add_player(2, "Scout", 0), "a direct lobby admits a player between matches")
	client.free()
	var late := Main.new()
	root.add_child(late)
	late.my_id = 2
	late.headless_session = true
	late._apply_room_state(sim.room_revision, sim.snapshot_nodes(), sim.chat.messages)
	late.s_snap(sim.snapshot())
	check(late.snap.ph == "lobby" and late.snap.nodes[0][2] == 0 and late.chat_ui.history.size() == 1
		and late.chat_ui.history[0].text == "Scouted the island",
		"admission state includes already-depleted nodes and prior chat")
	sim.start_match(42)
	late._apply_room_state(sim.room_revision, sim.snapshot_nodes(), sim.chat.messages)
	late.s_snap(old_snapshot)
	check(late.snap.ph == "lobby", "a snapshot from the prior match cannot use the rematch's room state")
	late.s_snap(sim.snapshot())
	check(late.snap.ph == "day" and late.snap.nodes[0][2] > 0 and late.chat_ui.history.is_empty(),
		"a rematch replaces the depleted resource layout and old chat")
	late.free()

	var joining := Main.new()
	root.add_child(joining)
	joining.headless_session = true
	joining.my_id = 1
	joining.connection = Main.Connection.ADMITTED
	joining.last_worker_packet = Time.get_ticks_msec() - Main.WORKER_LIVE_MS - 100
	joining.last_worker_ack = joining.last_worker_packet
	var initial_packet := joining.last_worker_packet
	joining._physics_process(0)
	check(joining.connection == Main.Connection.ADMITTED, "initial room delivery can take longer than the steady-state liveness deadline")
	joining.s_room_state(joining._pack_snapshot({"revision": sim.room_revision, "nodes": sim.snapshot_nodes(), "history": []}))
	joining._physics_process(0)
	check(joining.connection == Main.Connection.ADMITTED and joining.room_revision == sim.room_revision,
		"a late reliable room state is applied while the client waits for its first snapshot")
	check(joining.last_worker_packet > initial_packet, "application of the first full state refreshes the liveness clock")
	joining.free()

	var stalled := Main.new()
	root.add_child(stalled)
	stalled.my_id = 1
	stalled.connection = Main.Connection.ADMITTED
	stalled.last_worker_packet = Time.get_ticks_msec() - 2 * Main.WORKER_LIVE_MS
	var snapshot: Dictionary = sim.snapshot()
	snapshot.room = {"state": "playing", "inputAcks": {}}
	stalled.s_snap(snapshot)
	stalled.s_snap(snapshot)
	stalled._physics_process(0)
	check(stalled.connection == Main.Connection.DIRECTORY, "snapshots cannot extend the deadline for missing initial room state")
	stalled.free()


func _check_missing_newer_room_state() -> void:
	var client := Main.new()
	root.add_child(client)
	client.my_id = 2
	client.connection = Main.Connection.CREW
	client.room_revision = 0
	client.s_snap({"room_revision": 1, "room": {"state": "playing", "inputAcks": {}}, "ps": {2: []}})
	check(client.room_state_deadline > Time.get_ticks_msec(), "a newer snapshot starts the room-state deadline")
	client.room_state_deadline = Time.get_ticks_msec() - 1
	client._apply_room_state(0, [], null)
	client.input_sequence = 1
	client.s_snap({"room_revision": 2, "room": {"state": "playing", "inputAcks": {2: 1}}, "ps": {2: []}})
	client._physics_process(0)
	check(client.connection == Main.Connection.DIRECTORY and client.notice == "Timed out receiving match state",
		"newer snapshots cannot extend the deadline for a missing room revision")
	client.free()


func _room_test_endpoint(fixture: Node, endpoint: Main, peer: ENetMultiplayerPeer) -> void:
	var branch := Node.new()
	fixture.add_child(branch)
	var api := SceneMultiplayer.new()
	api.server_relay = false
	set_multiplayer(api, branch.get_path())
	endpoint.name = "Main"
	branch.add_child(endpoint)
	endpoint.hide()
	endpoint.headless_session = true
	endpoint.set_process(false)
	endpoint.set_physics_process(false)
	api.multiplayer_peer = peer


func _wait_for_room_state(condition: Callable, label: String) -> bool:
	var deadline := Time.get_ticks_msec() + 4000
	while not condition.call() and Time.get_ticks_msec() < deadline:
		await create_timer(0.05).timeout
	var ok: bool = condition.call()
	check(ok, label)
	return ok


func _admit_room_test_client(fixture: Node, w: Worker, port: int) -> RoomClient:
	var peer := ENetMultiplayerPeer.new()
	if peer.create_client("127.0.0.1", port) != OK:
		check(false, "room delivery client opens its loopback socket")
		return null
	var client := RoomClient.new()
	_room_test_endpoint(fixture, client, peer)
	if not await _wait_for_room_state(func(): return peer.get_connection_status() == MultiplayerPeer.CONNECTION_CONNECTED, "room client connects to worker"):
		return null
	client.my_id = peer.get_unique_id()
	client.connection = Main.Connection.CONNECTING
	client.proof_sent = true
	var now := Time.get_ticks_msec()
	var ticket := w.reserve(_request(client.my_id, not w.creator_admitted), now, WALL)
	if ticket.code != "reserved":
		check(false, "room delivery fixture reserves its seat")
		return null
	var nonce := Protocol.random_hex(32)
	var challenge := _challenge(w, client.my_id, ticket.ticketId, nonce, now)
	if challenge.code != "challenge":
		check(false, "room delivery fixture binds a ticket")
		return null
	client.c_admission_prove.rpc_id(1, _proof(w, client.my_id, ticket, nonce, challenge.challenge))
	if not await _wait_for_room_state(func(): return client.connection == Main.Connection.ADMITTED and client.room_revision == w.sim.room_revision, "admission sends complete room state before any publication"):
		return null
	return client


func _publish_managed_room(host: Main, w: Worker, clients: Array, label: String) -> bool:
	var peers := host._room_peers()
	host._publish_room_state(peers, false)
	var data := w.snapshot(Time.get_ticks_msec())
	return await _wait_for_room_state(func():
		if clients.all(func(client): return client.snap.get("ph") == data.ph and client.snap.get("match_id") == data.match_id):
			return true
		for peer in peers:
			host.s_snap.rpc_id(peer, host._snapshot_wire(data, peer))
		return false, label)


func _check_managed_room_delivery(fixture: Node) -> void:
	var server := ENetMultiplayerPeer.new()
	server.set_bind_ip("127.0.0.1")
	if server.create_server(0, 2) != OK:
		check(false, "room delivery worker binds an ephemeral loopback port")
		return
	var port := server.host.get_local_port()
	var w := _worker(ReplaySim.new(), Time.get_ticks_msec())
	var host := Main.new()
	host.sim = w.sim
	host.worker = w
	_room_test_endpoint(fixture, host, server)
	var client := await _admit_room_test_client(fixture, w, port)
	if client == null:
		return
	check(client.room_nodes.is_empty() and client.chat_ui.history.is_empty() and client.history_in_full == [true], "initial lobby admission sends empty nodes and chat history")
	if not await _publish_managed_room(host, w, [client], "admitted client accepts the lobby snapshot"):
		return
	var now := Time.get_ticks_msec()
	w.action(client.my_id, "ready", true, now)
	w.action(client.my_id, "start", 0, now)
	var before_room_state := Time.get_ticks_msec() - Main.WORKER_LIVE_MS
	client.last_worker_packet = before_room_state
	client.s_snap(host._snapshot_wire(w.snapshot(now), client.my_id))
	check(client.last_worker_packet > before_room_state and client.snap.ph == "lobby",
		"a newer snapshot keeps the client live while waiting for match-start room state")
	w.sim.set_node_amount(w.sim.nodes[0], 0)
	w.action(client.my_id, "chat", "First message", now)
	if not await _publish_managed_room(host, w, [client], "match snapshots follow full room state"):
		return
	check(client.room_state_deadline == 0, "the reliable match-start state clears its deadline")
	check(client.room_nodes[0][2] == 0 and client.chat_ui.history.size() == 1 and client.chat_ui.history[0].text == "First message", "match-start full state includes queued changes")
	check(client.compressed_bytes > 0 and client.compressed_bytes < client.full_bytes / 2, "match-start full state arrives compressed")
	print("Managed match-start room state: %d raw bytes, %d FastLZ bytes" % [client.full_bytes, client.compressed_bytes])
	w.sim.set_node_amount(w.sim.nodes[1], 0)
	w.sim.chat.elapsed += SimChat.SEND_INTERVAL
	w.action(client.my_id, "chat", "Second message", now)
	host._publish_room_state(host._room_peers(), false)
	if not await _wait_for_room_state(func(): return client.room_nodes[1][2] == 0 and client.chat_ui.history.size() == 2, "reliable updates arrive without a dynamic snapshot"):
		return
	check(client.node_batches == 1 and client.chat_batches == 1, "full state discards deltas for changes it already contains")
	w.sim.end_without_winner("Result")
	if not await _publish_managed_room(host, w, [client], "client receives the managed result"):
		return
	check(client.room_nodes[1][2] == 0 and client.chat_ui.history.size() == 2, "result preserves the last node and chat state")
	w.update_game(10, Time.get_ticks_msec())
	if not await _publish_managed_room(host, w, [client], "managed result returns to the lobby"):
		return
	check(client.room_nodes.is_empty() and client.chat_ui.history.size() == 2 and client.history_in_full[-1] == false, "lobby transition clears nodes without resending chat")
	var late := await _admit_room_test_client(fixture, w, port)
	if late == null:
		return
	check(late.room_nodes.is_empty() and late.chat_ui.history == client.chat_ui.history and late.history_in_full == [true], "late lobby admission receives the full prior chat history")
	_ready_all(w)
	w.action(client.my_id, "start", 0, Time.get_ticks_msec())
	if not await _publish_managed_room(host, w, [client, late], "both clients receive the managed rematch"):
		return
	check(client.snap.get("match_id") == 2 and late.snap.get("match_id") == 2, "managed rematch publishes a new match ID to both clients")
	for member in [client, late]:
		check(not member.room_nodes.is_empty() and member.room_nodes[0][2] > 0 and member.chat_ui.history.is_empty(), "rematch restores resources and clears prior chat for each client")


func _check_timeout_paths() -> void:
	var w := _worker()
	for i in range(2, 7):
		_join(w, i)
	_ready_all(w)
	w.action(2, "start", 0)
	check(w.state() == "playing", "five humans can start")
	w.sim.set_count(w.sim.players[2], "herb", 9)
	w.sim.set_count(w.sim.players[6], "wood", 4)
	var bow_slot: int = w.sim.players[6].inv.find(null)
	w.sim.players[6].inv[bow_slot] = GameSim.bow_slot(3)
	var drop_position: Vector2 = w.sim.players[2].pos
	var second_position: Vector2 = w.sim.players[6].pos
	w.disconnected(2, 100)
	w.disconnected(6, 150)
	w.update_game(0, 30099)
	check(w.timeout == "continue", "step one before deadline")
	w.update_game(0, 30100)
	w.update_game(0, 60099)
	check(w.timeout == "bot", "step two before deadline")
	w.update_game(0, 60100)
	w.update_game(0, 63100)
	check(w.sim.drops.any(func(d): return d.item == "herb" and d.n == 9 and d.pos == drop_position and d.get("player", false))
		and w.sim.drops.any(func(d): return d.item == "wood" and d.n == 4 and d.pos == second_position and d.get("player", false))
		and w.sim.drops.any(func(d): return d.item == "arrow" and d.n == 3 and d.pos == second_position and d.get("player", false))
		and not w.sim.players.has(2) and not w.sim.players.has(6),
		"no votes resumes, dropping both inventories and loaded arrows at their last positions")
	w.disconnected(3, 64000)
	for peer in w.admitted:
		w.action(peer, "timeout_vote", ["continue", false])
	w.update_game(0, 64000)
	check(w.sim.result == "no_winner" and w.state() == "result" and w.sim.players.size() == 2, "End majority yields neutral result")
	check(w.reserve(_request(20, false, 2, 70000), 64000, WALL + 64000).code == "room_started", "result has no admission")
	w.sim.built_walls.append({"pos": Vector2(320, 320), "vert": true})
	w.update_game(10, 74000)
	check(w.ready.is_empty() and w.state() == "waiting" and w.sim.players.size() == 2 and w.sim.built_walls.is_empty(), "humans return to same lobby with a cleared world")


func _check_stalled_input() -> void:
	var w := _worker()
	for id in [2, 3, 4]:
		_join(w, id)
	_ready_all(w)
	w.action(2, "start", 0, 100)
	w.last_input.erase(4)
	w.receive_input(3, 1, 1000)
	check(w.update_game(0, 1000).is_empty() and w.sim.frozen and w.snapshot(1000).room.timeout == "connection",
		"silent peer pauses the match without disconnecting")
	for tick in range(1050, 12051, 50):
		w.receive_input(3, 2 + (tick - 1050) / 50, tick)
		check(w.update_game(0, tick).is_empty(), "healthy peer stays connected throughout the pause")
	w.receive_input(3, 223, 12099)
	check(w.update_game(0, 12099).is_empty(), "silence below the cap preserves all peers")
	w.receive_input(3, 224, 12100)
	var removed := w.update_game(0, 12100)
	check(removed == [2], "only the peer silent for the cap is disconnected")
	check(w.timeout == "continue" and w.vacancies.has(2) and w.admitted.has(3) and w.admitted.has(4),
		"stalled peer departure opens the continue vote and preserves healthy and untracked peers")
	w.disconnected(2, 12101)
	check(w.vacancies.size() == 1 and w.deadline == 42100, "duplicate disconnect does not restart the vote")

	var recovered := _worker()
	for id in [2, 3]:
		_join(recovered, id)
	_ready_all(recovered)
	recovered.action(2, "start", 0, 100)
	recovered.receive_input(3, 1, 1000)
	recovered.update_game(0, 1000)
	recovered.receive_input(2, 1, 2000)
	recovered.receive_input(3, 2, 2000)
	check(recovered.update_game(0, 2000).is_empty() and not recovered.sim.frozen and recovered.timeout.is_empty(),
		"input returning before the cap resumes without disconnecting")

	var multiple := _worker()
	for id in [2, 3, 4]:
		_join(multiple, id)
	_ready_all(multiple)
	multiple.action(2, "start", 0, 100)
	multiple.receive_input(4, 1, 12100)
	check(multiple.update_game(0, 12100) == [2, 3] and multiple.vacancies.size() == 2 and multiple.timeout == "continue",
		"all simultaneously stalled peers enter the same departure vote")


func _check_pause_budget() -> void:
	for cycles in [4, 5]:
		var w := _worker()
		_join(w, 2)
		_join(w, 3)
		_ready_all(w)
		w.action(2, "start", 0)
		for cycle in range(cycles):
			var start := 4900 * cycle
			w.receive_input(2, cycle + 1, start)
			for now in range(start + 100, start + 4900, 100):
				w.receive_input(3, now, now)
				w.update_game(0, now)
			check(w.connection_paused and w.admitted.has(2), "each stall below the remaining budget pauses play")
			var finish := start + 4900
			w.receive_input(3, finish, finish)
			if cycle == 4:
				check(w.update_game(0, finish) == [2] and w.timeout == "continue" and w.vacancies.has(2),
					"twenty seconds of cumulative silence opens the departure vote")
			else:
				check(w.update_game(0, finish).is_empty(), "the peer stays connected while under budget")
				w.receive_input(2, cycle + 2, finish)
				w.update_game(0, finish)
				check(not w.connection_paused, "a fresh input between stalls resumes play")
		if cycles == 4:
			w.sim.end_without_winner("Result")
			w.update_game(10, 30000)
			_ready_all(w)
			w.action(2, "start", 0, 30000)
			for now in range(30500, 34901, 500):
				w.receive_input(3, now, now)
				w.update_game(0, now)
			w.receive_input(3, 34900, 34900)
			check(w.update_game(0, 34900).is_empty() and w.connection_paused,
				"a rematch restores the entire pause budget")

	var w := _worker()
	_join(w, 2)
	_join(w, 3)
	_ready_all(w)
	w.action(2, "start", 0)
	for cycle in range(6):
		var start := cycle * 5000
		var silent := w.update_game(0, start + 4900)
		check(silent.is_empty() and w.connection_paused, "an all-peer stall pauses without charging either peer")
		w.receive_input(2, cycle + 1, start + 5000)
		w.receive_input(3, cycle + 1, start + 5000)
		w.update_game(0, start + 5000)
	for now in range(30500, 33001, 500):
		w.receive_input(3, now, now)
		w.update_game(0, now)
	check(w.connection_paused and w.admitted.size() == 2, "an honest three-second stall still pauses after shared stalls")


func _check_pause_budget_after_departure_vote() -> void:
	var w := _worker()
	for peer in [2, 3, 4]:
		_join(w, peer)
	_ready_all(w)
	w.action(2, "start", 0)
	w.pause_spent[2] = Worker.MAX_PAUSE_MS_PER_PEER - 150
	w.receive_input(3, 800, 800)
	w.receive_input(4, 800, 800)
	w.update_game(0, 900)
	w.disconnected(4, 1060)
	check(w.pause_spent[2] == Worker.MAX_PAUSE_MS_PER_PEER and w.timeout == "continue" and w.admitted.has(2),
		"another departure opens the vote as the silent peer exhausts its budget")
	for peer in [2, 3]:
		w.receive_input(peer, 1076, 1076)
		w.action(peer, "timeout_vote", ["continue", true], 1076)
	w.update_game(0, 1076)
	for peer in [2, 3]:
		w.receive_input(peer, 1092, 1092)
		w.action(peer, "timeout_vote", ["bot", false], 1092)
	w.update_game(0, 1092)
	check(w.timeout == "countdown", "the crew votes to resume after the departure")
	var resume_at := w.deadline
	for now in range(1108, resume_at, 16):
		w.receive_input(2, now, now)
		w.receive_input(3, now, now)
		w.update_game(0, now)
	w.update_game(0, resume_at)
	var active_at := resume_at + 16
	w.receive_input(2, active_at, active_at)
	w.receive_input(3, active_at, active_at)
	var removed := w.update_game(0, active_at)
	var resumed_healthy := removed.is_empty() and w.admitted.has(2) and w.state() == "playing" and w.vacancies.is_empty()
	check(resumed_healthy, "the active over-budget peer stays after resume without a second departure vote")
	if not resumed_healthy:
		return
	var silent_at := active_at + Worker.ACTIVE_IDLE_MS
	w.receive_input(3, silent_at - 1, silent_at - 1)
	check(w.update_game(0, silent_at - 1).is_empty() and w.state() == "playing",
		"the over-budget peer keeps the full input grace period")
	check(w.update_game(0, silent_at) == [2] and w.timeout == "continue" and w.vacancies.has(2),
		"renewed silence at the threshold counts as the over-budget peer's departure")


func _check_replacement() -> void:
	var w := _worker()
	for id in [2, 3, 4]:
		_join(w, id)
	_ready_all(w)
	w.action(2, "start", 0, 100)
	w.last_input[3] = 500
	w.last_input[4] = 500
	w.update_game(0, 999)
	check(not w.sim.frozen, "active liveness allows the whole grace period")
	w.update_game(0, 1000)
	check(w.sim.frozen and w.snapshot(1000).room.timeout == "connection" and w.admitted.size() == 3
		and w.vacancies.is_empty(), "missing input freezes at 900 ms and retains every seat")
	w.receive_input(2, 1, 1100)
	w.update_game(0, 1100)
	check(not w.sim.frozen and w.timeout.is_empty() and w.vacancies.is_empty(), "traffic recovery resumes with no vote or vacancy")
	w.disconnected(2, 1200)
	check(w.timeout == "continue" and w.vacancies.has(2), "transport-confirmed disconnect opens the vote")
	var sim := w.sim
	sim.resolve_vacancy(2, true)
	w.vacancies.clear()
	w._resume()
	check(_check_replacement_behavior(w), "replacement behavior check reached its end")
	w.disconnected(4, 1200)
	w.action(2, "timeout_vote", ["continue", false], 1201)
	check(w.votes.is_empty(), "replacement cannot vote")


func _check_replacement_behavior(w: Worker) -> bool:
	var sim := w.sim
	var bot: Dictionary = sim.players[2]
	bot.inside = false
	var outside := Vector2(GameSim.HALF.x + GameSim.SAFE_D + GameSim.T, 0)
	var safe := Vector2(GameSim.HALF.x + 4 * GameSim.T, 0)
	bot.pos = safe
	sim.nodes = [{"type": 1, "pos": outside, "amount": 5}, {"type": 3, "pos": safe, "amount": 5},
		{"type": 0, "pos": safe, "amount": 5}]
	Bots.think_replacement(sim, bot, 0.1)
	check(bot.bot_node == 2 and bot.inter, "daytime replacement gathers safe resources only")
	sim.nodes.append({"type": 2, "pos": safe + Vector2.RIGHT * GameSim.T, "amount": 5})
	sim.set_count(bot, "wood", 120)
	sim.set_count(bot, "herb", 1)
	Bots.think_replacement(sim, bot, 0.1)
	check(bot.bot_node == 3, "replacement switches from a full wood stack to a resource it can carry")
	sim.phase = "night"
	sim.active = [0, 1]
	var guard_spot: Vector2 = GameSim.DOOR_POS[1] + GameSim.DOOR_DIR[1] * 2.0 * GameSim.T
	sim.players[3].pos = GameSim.DOOR_POS[0]
	sim.players[4].pos = GameSim.DOOR_POS[0]
	bot.pos = guard_spot
	sim.enemies = [{"id": 100, "hp": 100.0, "pos": guard_spot + Vector2.UP * GameSim.T, "r": 8.0, "type": GameSim.GRUNT}]
	Bots.think_replacement(sim, bot, 0.1)
	check(bot.atk and is_equal_approx(bot.aim, -PI / 2), "replacement guards the least defended attacked door")
	sim.enemies[0].pos = bot.pos + Vector2.UP * 9.0 * GameSim.T
	check(Bots.foe(sim, bot, GameSim.DOOR_POS[1]) == null, "replacement ignores targets outside shared sight and engagement range")
	sim.enemies.clear()
	sim.set_count(bot, "wood", 1)
	sim.set_count(bot, "repair_kit", 1)
	bot.atk = false
	bot.pos = GameSim.DOOR_POS[0] + GameSim.DOOR_DIR[0] * GameSim.T
	sim.doors = [100.0, 300.0, 500.0]
	Bots.think_replacement(sim, bot, 0.1)
	check(bot.repair_kit_t > 0.0 and bot.repair_kit_door == 0, "Engineer replacement prioritizes the most damaged door")
	bot.repair_kit_t = 0.0
	bot.role = 1
	bot.pos = guard_spot
	sim.players[3].state = 1
	sim.players[3].pos = guard_spot + Vector2.UP * GameSim.T * 0.5
	bot.inter = false
	Bots.think_replacement(sim, bot, 0.1)
	check(bot.inter, "Healer replacement prioritizes a nearby downed teammate")
	sim.players[3].state = 0
	bot.hp = 20
	sim.set_count(bot, "bandage", 1)
	Bots.think_replacement(sim, bot, 0.1)
	check(bot.channel == 2.0, "replacement bandages below 40 percent HP")
	bot.role = 2
	bot.channel = 0.0
	bot.pos = Vector2.ZERO
	bot.inside = true
	sim.set_count(bot, "wood", 10)
	var towers := sim.towers.duplicate()
	w.action(2, "craft", 0)
	w.action(2, "tower", 0)
	check(bot.armour == 0 and sim.count(bot, "wood") == 10 and sim.towers == towers, "replacement cannot use craft or build RPCs")
	Bots.think_replacement(sim, bot, 0.1)
	check(not bot.inside and not GameSim.inside_base(bot.pos), "Engineer replacement stays outside at night")
	bot.pos = Vector2(GameSim.HALF.x + GameSim.SAFE_D + 3 * GameSim.T, 0)
	var distance: float = GameSim.wall_dist(bot.pos)
	Bots.think_replacement(sim, bot, 0.1)
	check(GameSim.wall_dist(bot.pos) < distance, "replacement moves back toward the twenty-tile safe zone")
	return true


# Each night wave is paced one enemy per director tick; run it out and count what arrived.
func _drain_wave(sim: GameSim) -> Vector2i:
	sim.phase = "night"
	sim.elapsed = 0
	sim.reset_night_spawns()
	sim.plan_night_quota()
	var quota: int = sim.regular_quota
	var old_floor: PackedInt32Array = SimNightSpawns.EN_ROUTE_FLOOR_BY_CREW
	SimNightSpawns.EN_ROUTE_FLOOR_BY_CREW = PackedInt32Array([1, 1, 1, 1, 1])
	sim.plan_night_wave()
	for step in 1200:
		sim.elapsed += 0.05
		sim.tick_pending_night_spawn()
	SimNightSpawns.EN_ROUTE_FLOOR_BY_CREW = old_floor
	return Vector2i(quota, SimNightSpawns.regular_spawned(sim))


func _check_five_night_transitions() -> void:
	# Exercise the real transitions with controlled timers and boss outcomes. Full-duration play uses player combat.
	var w := _worker()
	for id in [2, 3, 4]:
		_join(w, id)
	_ready_all(w)
	w.action(2, "start", 0)
	for night in range(1, 6):
		check(w.sim.phase == "day" and w.sim.k == night, "dawn before night %d" % night)
		if night == 5:
			var builder: Dictionary = w.sim.players[2]
			builder.pos = GameSim.RADIO_POS
			for part in GameSim.COMPONENT_IDS:
				w.sim.set_count(builder, part, 1)
			w.action(2, "radio_insert", -1)
			check(w.sim.radio_parts_placed.count(1) == 3, "worker installs the carried radio parts")
			w.action(2, "radio_repair", 0)
			w.update_game(SimSupplies.RADIO_BUILD_TIME, night * 100 - 1)
			check(w.sim.radio_built, "worker starts the repair and brings the radio online")
		# the skip vote only counts once DAY_MIN of daylight has passed (FML-14)
		w.sim.t = GameSim.DAY_MAX - GameSim.DAY_MIN
		w.action(2, "vote", 0)
		w.action(3, "vote", 0)
		w.update_game(0.02, night * 100)
		check(w.sim.phase == "dusk", "crew vote advances to dusk")
		w.sim.t = 0
		w.update_game(0.02, night * 100 + 1)
		check(w.sim.phase == "night" and w.snapshot(0).k == night, "worker publishes night %d" % night)
		if night in [2, 4]:
			# the boss is planned at dawn, so pin the archetype before it spawns
			w.sim.boss_plan = [0, 1]
			w.sim.elapsed = GameSim.BOSS_AT
			w.update_game(0.02, night * 100 + 2)
			check(w.sim.boss() != null, "specimen spawns on night %d" % night)
			w.sim.boss_dead = true
		w.sim.t = 0
		w.sim.enemies.clear()
		w.update_game(0.02, night * 100 + 3)
	# Gameplay now always requires an uninterrupted landing countdown, including clear pads at arrival.
	check(w.state() == "playing" and w.sim.ext == 60.0, "clear final-night pad starts its landing countdown")
	for tick in range(101):
		w.update_game(0.1, 600 + tick)
	check(w.state() == "result" and w.snapshot(0).result == "won", "night five reaches extraction")


func _check_control() -> void:
	var w := _worker()
	w.control.key = Crypto.new().generate_random_bytes(32)
	var body := Marshalls.raw_to_base64("{}".to_utf8_buffer())
	var good := w.control._fields("manager", 1, "close", body)
	var signed := good.slice(1)
	signed.append(Protocol.mac(w.control.key, good).hex_encode())
	check(w.control._verify(signed).type == "close", "valid authenticated control frame")
	for field in [3, 5, 8]:
		var bad := signed.duplicate()
		bad[field] = "0".repeat(64) if field == 8 else "other"
		check(w.control._verify(bad).is_empty(), "wrong generation, counter or MAC rejected")
	w.control.received = 1
	check(w.control._verify(signed).is_empty(), "replayed counter rejected")


func _check_empty() -> void:
	var w := _worker()
	w.update_game(0, 59999)
	check(w.exit_code == -1, "not empty for sixty seconds yet")
	var request := _request(2, true, 2, 70000)
	var ticket := w.reserve(request, 59999, WALL + 59999)
	w.update_game(0, 65000)
	check(w.exit_code == -1 and w.reserve(request, 65000, WALL + 65000).ttlMs == 5000,
		"late reservation pauses empty closure and retry reports remaining monotonic TTL")
	var nonce := Protocol.random_hex(32)
	var ch := _challenge(w, 2, ticket.ticketId, nonce, 65000)
	check(w.admit(2, _proof(w, 2, ticket, nonce, ch.challenge), 65000) == "admitted", "admission resets empty timer")
	w.disconnected(2, 66000)
	w.update_game(0, 125999)
	check(w.exit_code == -1, "second empty period is continuous")
	w.update_game(0, 126000)
	check(w.exit_code == 0, "empty worker exits at sixty seconds")
	var expired := _worker()
	expired.reserve(request, 59999, WALL + 59999)
	expired.update_game(0, 70000)
	check(expired.exit_code == -1, "empty countdown still has one millisecond after reservation expiry")
	expired.update_game(0, 70001)
	check(expired.exit_code == 0, "empty countdown resumes after reservation expiry")


func _check_admitted_room_survives_empty_timer() -> void:
	for reserve_while_empty in [false, true]:
		var w := _worker()
		_join(w, 2)
		if reserve_while_empty:
			w.disconnected(2, 100)
		var b := w.reserve(_request(3, false, 2, 4000), 100, WALL + 100)
		var c := w.reserve(_request(4, false, 2, 5000), 100, WALL + 100)
		check(b.code == "reserved" and c.code == "reserved", "both seats are reserved")
		if not reserve_while_empty:
			w.disconnected(2, 200)
		var nonce := Protocol.random_hex(32)
		var challenge := _challenge(w, 3, b.ticketId, nonce, 300)
		check(w.admit(3, _proof(w, 3, b, nonce, challenge.challenge), 300) == "admitted", "second human fills the empty room")
		w.update_game(0, Worker.EMPTY_MS + 5001)
		check(w.exit_code == -1 and w.state() == "waiting", "ticket expiry leaves the live room running")
		var now := Worker.EMPTY_MS + 6000
		var pending := w.reserve(_request(5, false, 2, now + 1000), now, WALL + now)
		check(pending.code == "reserved", "the live room accepts a new reservation after the empty deadline")
		_ready_all(w)
		w.action(3, "start", 0, now)
		w.update_game(0, now + 1)
		check(w.reservations.is_empty() and w.state() == "playing" and w.exit_code == -1,
			"start releases reservations and keeps the occupied worker alive")


func _check_resume_interactions() -> void:
	var w := _worker()
	for id in [2, 3, 4]:
		_join(w, id)
	_ready_all(w)
	w.action(2, "start", 0, 100)
	var sim := w.sim
	var p: Dictionary = sim.players[2]
	var target: Dictionary = sim.players[3]
	for channel in ["gather_acc", "revive_p", "entry"]:
		for held in [true, false]:
			sim.phase = "night" if channel == "entry" else "day"
			p.pos = GameSim.DOOR_POS[0] + GameSim.DOOR_DIR[0] * 24.0 if channel == "entry" else Vector2(GameSim.HALF.x + 3 * GameSim.T, 0)
			sim.nodes = [{"type": 0, "pos": p.pos, "amount": 5}]
			p.inside = false
			target.pos = p.pos
			target.state = 1 if channel == "revive_p" else 0
			target.bleed = 20.0
			p.revive_target = target.id if channel == "revive_p" else null
			p.gather_acc = 0.0
			p.revive_p = 0.0
			p.entry = 0.0
			p[channel] = 0.5
			p.gather_pos = p.pos
			p.entry_pos = p.pos
			sim.frozen = true
			var old_tp: int = p.tp
			var sequence: int = p.input_sequence + 1
			sim.tick(0.1)
			check(p[channel] == 0.5, "%s progress survives freeze" % channel)
			w._resume()
			sim.input(2, p.pos, 0, false, true, true, old_tp, sequence)
			sim.tick_players(0.1)
			check(p[channel] == 0.5, "%s waits for the first fresh input" % channel)
			sim.input(2, p.pos, 0, false, held and channel != "entry", held and channel == "entry", p.tp, sequence)
			sim.tick_players(0.1)
			check(p[channel] > 0.5 if held else p[channel] == 0.0, "%s honors the post-resume %s" % [channel, "hold" if held else "release"])
