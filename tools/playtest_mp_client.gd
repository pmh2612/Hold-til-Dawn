extends Main

@export var client_name := "HealerLive"
@export var client_role := 1 # 0=Scout, 1=Healer, 2=Engineer
@export var auto_ready := false

var sent_ready := false

func _ready() -> void:
	super._ready()
	if front_end.name_edit != null:
		front_end.name_edit.text = client_name
	if role_opt != null:
		role_opt.selected = client_role
	_join()
	print("[MP_LIVE:%s] Joining 127.0.0.1:7777 as role=%d" % [client_name, client_role])

func _process(delta: float) -> void:
	super._process(delta)
	if snap.is_empty() or my_id == 0:
		return
	var ph: String = str(snap.get("ph", ""))
	if ph == "lobby" and auto_ready and not sent_ready:
		var ready_list: Array = snap.get("room", {}).get("ready", [])
		if my_id not in ready_list:
			sent_ready = true
			act("ready", true)
			print("[MP_LIVE:%s] Auto-ready sent (id=%d)" % [client_name, my_id])
