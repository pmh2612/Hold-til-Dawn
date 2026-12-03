extends Main

var peer_name := "Peer"
var peer_role := 0
var sent_role := false
var sent_ready := false
var sent_start := false
var walk_t := 0.0

func _ready() -> void:
	var args := OS.get_cmdline_user_args()
	for a in args:
		if a.begins_with("--peer-name="):
			peer_name = a.substr(12)
		elif a.begins_with("--peer-role="):
			peer_role = a.substr(12).to_int()
	super._ready()
	if front_end.name_edit != null:
		front_end.name_edit.text = peer_name
	if role_opt != null:
		role_opt.selected = peer_role
	_join()
	print("[MP_PEER:%s] Joining 127.0.0.1:7777 as role=%d" % [peer_name, peer_role])

func _name() -> String:
	return peer_name

func _on_connected() -> void:
	my_id = multiplayer.get_unique_id()
	c_join.rpc_id(1, peer_name, peer_role)
	print("[MP_PEER:%s] Connected as peer id=%d, sent c_join role=%d" % [peer_name, my_id, peer_role])

func _process(delta: float) -> void:
	super._process(delta)
	if snap.is_empty() or my_id == 0:
		return
	var ph: String = str(snap.get("ph", ""))
	if ph == "lobby":
		var ready_list: Array = snap.get("room", {}).get("ready", [])
		if not sent_ready and my_id not in ready_list:
			sent_ready = true
			act("ready", true)
			print("[MP_PEER:%s] Marked READY (id=%d)" % [peer_name, my_id])
		var ps: Dictionary = snap.get("ps", {})
		var has_eng := false
		for pid in ps:
			if int(ps[pid][1]) == 2:
				has_eng = true
		if not sent_start and my_id == snap.get("leader", -1) and ps.size() >= 3 and has_eng:
			sent_start = true
			act("start")
			print("[MP_PEER:%s] Leader starting 3-player match!" % peer_name)
	else:
		sent_ready = false
		sent_start = false
		walk_t += delta
		if walk_t > 1.0 and local_pos != Vector2.ZERO:
			var angle := walk_t * 1.1 + float(peer_role) * 2.1
			local_pos += Vector2(cos(angle), sin(angle)) * 32.0 * delta
