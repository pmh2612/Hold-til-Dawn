class_name SimChat
extends RefCounted

## Match-scoped team messages. Sender identity and quick-chat positions come from the simulation.
## This uses the action/snapshot API so a future network transport can share the same channel.
const MAX_LENGTH: int = 160
const HISTORY_LIMIT: int = 80
const SEND_INTERVAL: float = 1.0
const QUICK: Array = [
	["help", "Help!"],
	["regroup", "Regroup here!"],
	["defend", "Defend the base!"],
	["boss", "Boss here!"],
	["chest", "Chest here!"],
	["heal", "Need healing!"],
	["materials", "Need materials!"],
	["thanks", "Thanks!"]
]

var messages: Array = []
var sequence: int = 0
var elapsed: float = 0.0
var last_sent: Dictionary = {}

func clear() -> void:
	messages.clear()
	last_sent.clear()
	# Keep IDs increasing when starting a second match in the same session.

static func clean_text(value: String, limit: int = MAX_LENGTH) -> String:
	var out := ""
	var space := false
	for i in value.length():
		var code: int = value.unicode_at(i)
		if code <= 32 or (code >= 127 and code <= 0xA0) or code == 0x2028 or code == 0x2029:
			space = not out.is_empty()
			continue
		# Remove invisible direction overrides, not Vietnamese marks or other normal Unicode text.
		if code in [0x200B, 0x200E, 0x200F, 0xFEFF] or (code >= 0x202A and code <= 0x202E) or (code >= 0x2066 and code <= 0x2069):
			continue
		if space:
			out += " "
			space = false
		out += value[i]
		if out.length() >= limit:
			break
	return out.left(limit).strip_edges()

func remaining(id: int) -> float:
	return maxf(0.0, SEND_INTERVAL - (elapsed - float(last_sent.get(id, -SEND_INTERVAL))))

func send(sim, id: int, payload: Variant, quick: bool = false) -> bool:
	if not sim.players.has(id) or not sim.phase in ["day", "dusk", "night"]:
		return false
	if not payload is String or remaining(id) > 0.00001:
		return false
	var text_: String = ""
	var quick_id := ""
	if quick:
		for entry in QUICK:
			if payload == entry[0]:
				quick_id = entry[0]
				text_ = entry[1]
				break
	else:
		text_ = clean_text(payload)
	if text_.is_empty():
		return false
	var p: Dictionary = sim.players[id]
	var location := ""
	if quick and quick_id != "thanks":
		if quick_id == "defend" or Vector2(p.pos).length() < 10.0 * GameSim.T:
			location = "Base"
		else:
			var landmark = sim.world.near_landmark(Vector2(p.pos), 12.0 * GameSim.T)
			if landmark != null:
				location = landmark.name
			else:
				location = "%s%s" % ["N" if p.pos.y < 0 else "S", "W" if p.pos.x < 0 else "E"]
	sequence += 1
	last_sent[id] = elapsed
	messages.append({"id": sequence, "player": id, "name": clean_text(str(p.name), 16), "role": int(p.role), "text": text_, "quick": quick_id, "pos": Vector2(p.pos), "location": location})
	if messages.size() > HISTORY_LIMIT:
		messages.pop_front()
	return true

func snapshot() -> Array:
	# Records are immutable after insertion; do not deep-copy eighty messages twenty times a second.
	return messages.duplicate()
