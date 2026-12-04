class_name SimInventory
extends RefCounted

# Part of GameSim (game_sim.gd); in the C# version this was src/gameplay/GameSim.Inventory.cs.
# Rules only: the match state lives on GameSim, passed in as `sim`.
const STACK: int = 20
# Bows hold unlimited arrows: slot layout is [id, 1, normal_arrows, explosive_arrows, mode]
# where mode is 0 (normal arrows) or 1 (explosive arrows). Both crafted Bow and Scout's Starter bow
# accept unlimited explosive arrows; crafted Bow also auto-loads unlimited normal arrows.
const UNLIMITED_QUIVER: int = 999999

# constants shared with GameSim
const INV_SLOTS = GameSim.INV_SLOTS
const T = GameSim.T

static func empty_slots(n: int) -> Variant:
	var slots = []
	for i in range(n):
		slots.append(null)
	return slots

static func item_name(id) -> Variant:
	var component: int = GameSim.COMPONENT_IDS.find(Cs.s(id))
	if component >= 0:
		return GameSim.SUPPLY_NAMES[component]
	var rescue: int = SimSupplies.rescue_kind(Cs.s(id))
	if rescue >= 0:
		return "Locator radio"
	return GameSim.ITEMS[id][0] if GameSim.ITEMS.has(id) else Cs.s(id)

static func stack_of(id) -> int:
	return int(GameSim.ITEMS[id][1]) if GameSim.ITEMS.has(id) else 1

static func kind_of(id) -> Variant:
	return GameSim.ITEMS[id][2] if GameSim.ITEMS.has(id) else ""

# --- a bow's arrows ---------------------------------------------------------
static func is_bow(s) -> bool:
	return s != null and s[0] == "bow"

static func is_starter_bow(s) -> bool:
	return s != null and s[0] == "starter_bow"

static func is_any_bow(s) -> bool:
	return s != null and s[0] in ["bow", "starter_bow"]

# Normal arrows loaded in the crafted bow of slot S (0 for any other slot; starter_bow has infinite normal arrows).
static func loaded(s) -> int:
	return int(s[2]) if is_bow(s) and s.size() > 2 else 0

# Explosive arrows loaded in any bow (crafted bow or Scout's starter bow).
static func loaded_explosive(s) -> int:
	return int(s[3]) if is_any_bow(s) and s.size() > 3 else 0

static func loaded_total(s) -> int:
	return loaded(s) + loaded_explosive(s)

# Active arrow mode for a bow slot: 0 = normal, 1 = explosive.
static func bow_mode(s) -> int:
	if not is_any_bow(s):
		return 0
	var exp_n: int = loaded_explosive(s)
	if s.size() > 4:
		var m: int = 1 if int(s[4]) == 1 else 0
		return 1 if m == 1 and exp_n > 0 else 0
	return 1 if exp_n > 0 else 0

static func bow_uses_explosive(s) -> bool:
	return is_any_bow(s) and bow_mode(s) == 1 and loaded_explosive(s) > 0

static func bow_slot(arrows_: int, explosive_: int = 0, mode_: int = -1, id_: String = "bow") -> Variant:
	var exp_n: int = maxi(0, explosive_)
	var norm_n: int = 0 if id_ == "starter_bow" else maxi(0, arrows_)
	var m: int = (1 if exp_n > 0 else 0) if mode_ < 0 else (1 if mode_ == 1 and exp_n > 0 else 0)
	return [id_, 1, norm_n, exp_n, m]

# Right-click toggles between normal and explosive arrows on a bow slot.
static func toggle_bow_ammo(sim: GameSim, p, slot_idx: int = -1) -> bool:
	if p.state != 0:
		return false
	var idx: int = int(p.sel) if slot_idx < 0 else slot_idx
	if idx < 0 or idx >= p.inv.size():
		return false
	var s = p.inv[idx]
	if not is_any_bow(s):
		return false
	var id_: String = Cs.s(s[0])
	var cur: int = bow_mode(s)
	var exp_n: int = loaded_explosive(s)
	var norm_n: int = loaded(s)
	if cur == 0:
		if exp_n <= 0:
			SimPlayers.note(sim, p, "No explosive arrows")
			return false
		p.inv[idx] = bow_slot(norm_n, exp_n, 1, id_)
		SimPlayers.note(sim, p, "Explosive arrows (%d)" % [exp_n])
		return true
	if is_bow(s) and norm_n <= 0 and count_in(p.inv, "arrow") <= 0:
		SimPlayers.note(sim, p, "No normal arrows")
		return false
	p.inv[idx] = bow_slot(norm_n, exp_n, 0, id_)
	SimPlayers.note(sim, p, "Normal arrows (%s)" % ["INF" if is_starter_bow(s) else str(norm_n)])
	return true

# Consumes one arrow for the selected bow according to its active arrow mode.
static func consume_bow_ammo(p) -> String:
	var selected = p.inv[int(p.sel)]
	if is_any_bow(selected):
		var id_: String = Cs.s(selected[0])
		var exp_n: int = loaded_explosive(selected)
		var norm_n: int = loaded(selected)
		var mode_: int = bow_mode(selected)
		if mode_ == 1 and exp_n > 0:
			var next_exp: int = exp_n - 1
			var next_mode: int = 1 if next_exp > 0 else 0
			p.inv[int(p.sel)] = bow_slot(norm_n, next_exp, next_mode, id_)
			return "explosive_arrow"
		if is_starter_bow(selected):
			return "arrow"
		if norm_n > 0:
			var next_norm: int = norm_n - 1
			var next_mode: int = 0 if (next_norm > 0 or count_in(p.inv, "arrow") > 0 or exp_n <= 0) else 1
			p.inv[int(p.sel)] = bow_slot(next_norm, exp_n, next_mode, id_)
			return "arrow"
		if take_from(p.inv, "arrow", 1):
			return "arrow"
		if exp_n > 0:
			var next_exp: int = exp_n - 1
			p.inv[int(p.sel)] = bow_slot(0, next_exp, 1 if next_exp > 0 else 0, id_)
			return "explosive_arrow"
		return ""
	if take_from(p.inv, "arrow", 1):
		return "arrow"
	return ""

static func use_bow_arrow(p) -> bool:
	return consume_bow_ammo(p) != ""

# Loads unlimited normal arrows into the first crafted bow of a slot array; returns what did not fit.
static func load_arrows(slots, n: int) -> int:
	var i: int = 0
	while i < slots.size() and n > 0:
		var s = slots[i]
		if is_bow(s):
			slots[i] = bow_slot(loaded(s) + n, loaded_explosive(s), bow_mode(s), "bow")
			return 0
		i += 1
	return n

# Loads unlimited explosive arrows into the first bow (crafted or starter) of a slot array; returns what did not fit.
static func load_explosive_arrows(slots, n: int) -> int:
	var i: int = 0
	while i < slots.size() and n > 0:
		var s = slots[i]
		if is_any_bow(s):
			var had_exp: int = loaded_explosive(s)
			var next_mode: int = 1 if had_exp == 0 else bow_mode(s)
			slots[i] = bow_slot(loaded(s), had_exp + n, next_mode, Cs.s(s[0]))
			return 0
		i += 1
	return n

# Moves all loose normal arrows of a slot array into its crafted bow (unlimited quiver).
static func load_bows(slots) -> void:
	var has_bow: bool = false
	var loose: int = 0
	for s in slots:
		if is_bow(s):
			has_bow = true
		elif s != null and s[0] == "arrow":
			loose += int(s[1])
	if has_bow and loose > 0:
		take_loose(slots, "arrow", loose)
		load_arrows(slots, loose)

# --- slot arrays (a player's inventory or the storage) -------------------
static func count_in(slots, id) -> int:
	var n: int = 0
	var arrows_: bool = id == "arrow"
	var exp_arrows_: bool = id == "explosive_arrow"
	for s in slots:
		if s != null and s[0] == id:
			n += int(s[1])
		elif arrows_:
			n += loaded(s)
		elif exp_arrows_:
			n += loaded_explosive(s)
	return n

static func room_in(slots, id) -> int:
	var room_: int = 0
	var stack: int = stack_of(id)
	var arrows_: bool = id == "arrow"
	for s in slots:
		if s == null:
			room_ += stack
		elif s[0] == id:
			room_ += stack - int(s[1])
		elif arrows_ and is_bow(s):
			room_ += UNLIMITED_QUIVER
	return room_

static func prefers_inner_bag(id) -> bool:
	var k = kind_of(id)
	return k == "res" or k == "quest"

static func _top_up_range(slots, id, n: int, stack: int, start: int, end: int) -> int:
	var i: int = start
	while i < end and n > 0:
		var s = slots[i]
		if s != null and s[0] == id and int(s[1]) < stack:
			var put: int = mini(n, stack - int(s[1]))
			slots[i] = [id, int(s[1]) + put]
			n -= put
		i += 1
	return n

static func _fill_empty_range(slots, id, n: int, stack: int, start: int, end: int) -> int:
	var i: int = start
	while i < end and n > 0:
		if slots[i] == null:
			var put: int = mini(n, stack)
			slots[i] = [id, put]
			n -= put
		i += 1
	return n

# Adds up to N into a generic container (chest/storage); returns what did not fit.
static func add_to(slots, id, n: int) -> int:
	var stack: int = stack_of(id)
	if id == "arrow":
		n = load_arrows(slots, n)
	n = _top_up_range(slots, id, n, stack, 0, slots.size())
	n = _fill_empty_range(slots, id, n, stack, 0, slots.size())
	return n

# Adds up to N into a player's inventory with hotbar priority:
# - Weapons and equipment/usable gear go into hotbar slots 1-4 (0..HOTBAR-1) first, even shifting a raw
#   resource out of the hotbar into a free inner-bag slot when needed.
# - Raw resources (wood, stone, herb, titanium) and quest parts go into inner-bag slots (HOTBAR..end) first,
#   only spilling into the hotbar when the inner bag has no room left.
static func add_to_player(slots, id, n: int) -> int:
	var stack: int = stack_of(id)
	if id == "arrow":
		n = load_arrows(slots, n)
	var hot: int = mini(GameSim.HOTBAR, slots.size())
	if prefers_inner_bag(id):
		n = _top_up_range(slots, id, n, stack, hot, slots.size())
		n = _fill_empty_range(slots, id, n, stack, hot, slots.size())
		n = _top_up_range(slots, id, n, stack, 0, hot)
		n = _fill_empty_range(slots, id, n, stack, 0, hot)
		return n
	n = _top_up_range(slots, id, n, stack, 0, hot)
	n = _top_up_range(slots, id, n, stack, hot, slots.size())
	n = _fill_empty_range(slots, id, n, stack, 0, hot)
	# If hotbar is full of raw resources while inner bag has an empty slot, move a resource inward so gear lands on 1-4.
	var i: int = 0
	while i < hot and n > 0:
		var s = slots[i]
		if s != null and prefers_inner_bag(s[0]):
			var free_bag: int = -1
			for j in range(hot, slots.size()):
				if slots[j] == null:
					free_bag = j
					break
			if free_bag < 0:
				break
			slots[free_bag] = s
			var put: int = mini(n, stack)
			slots[i] = [id, put]
			n -= put
		i += 1
	n = _fill_empty_range(slots, id, n, stack, hot, slots.size())
	return n

# Removes N if there are that many (from the last slots first); otherwise removes nothing. Arrows come out of
# the loose stacks first, so a slot frees up as soon as it can, then out of the bows.
static func take_from(slots, id, n: int) -> bool:
	if count_in(slots, id) < n:
		return false
	n -= take_loose(slots, id, n)
	var i: int = slots.size() - 1
	while i >= 0 and n > 0:
		var s = slots[i]
		if id == "arrow" and loaded(s) > 0:
			var got: int = mini(n, loaded(s))
			n -= got
			slots[i] = bow_slot(loaded(s) - got, loaded_explosive(s), bow_mode(s), Cs.s(s[0]))
		elif id == "explosive_arrow" and loaded_explosive(s) > 0:
			var got: int = mini(n, loaded_explosive(s))
			n -= got
			slots[i] = bow_slot(loaded(s), loaded_explosive(s) - got, bow_mode(s), Cs.s(s[0]))
		i -= 1
	return true

# Removes up to N from the stacks of Id (from the last slots first); returns how many it took.
static func take_loose(slots, id, n: int) -> int:
	var want: int = n
	var i: int = slots.size() - 1
	while i >= 0 and n > 0:
		var s = slots[i]
		if s != null and s[0] == id:
			var got: int = mini(n, int(s[1]))
			n -= got
			slots[i] = [id, int(s[1]) - got] if int(s[1]) - got > 0 else null
		i -= 1
	return want - n

# --- a player's inventory --------------------------------------------------
static func count(sim: GameSim, p, id) -> int:
	return count_in(p.inv, id)

static func room(sim: GameSim, p, id) -> int:
	return room_in(p.inv, id)

static func take(sim: GameSim, p, id, n) -> bool:
	return take_from(p.inv, id, int(n))

# Puts items in the inventory; whatever does not fit is dropped at the player's feet.
static func add_item(sim: GameSim, p, id, n) -> void:
	if kind_of(id) == "bag":
		equip_bag(p, id)
		return
	# armour is worn at once and takes no bag slot
	if kind_of(id) == "armour":
		p.armour = maxi(int(p.armour), GameSim.ARMOUR_ITEMS.find(id))
		return
	var left: int = add_to_player(p.inv, id, int(n))
	load_bows(p.inv)
	if left > 0:
		player_drop(sim, p.pos, id, left)
		SimPlayers.note(sim, p, "Bag full - dropped")

# Sets how many of an item a player carries (tests and debug).
static func set_count(sim: GameSim, p, id, n) -> void:
	take_from(p.inv, id, count(sim, p, id))
	add_to_player(p.inv, id, int(n))

static func give_starting_kit(sim: GameSim, p) -> void:
	# Starting kits by role: Scout gets starter bow; Healer starts with 5 healing flasks; Engineer gets hammer.
	p.inv = empty_slots(INV_SLOTS)
	p.bag_tier = 0
	if p.role == 0:
		p.inv[0] = ["starter_bow", 1]
	elif p.role == 1:
		p.inv[0] = ["healing_flask", 5]
	elif p.role == 2:
		p.inv[0] = ["hammer", 1]
	p.sel = 0

# Upgrades replace the worn bag: bonuses are totals, never cumulative. Keep every slot.
static func equip_bag(p, id: String) -> void:
	var tier: int = GameSim.BAG_ITEMS.find(id)
	if tier <= int(p.get("bag_tier", 0)):
		return
	p.bag_tier = tier
	var capacity: int = INV_SLOTS + int(GameSim.BAG_BONUS[tier])
	while p.inv.size() < capacity:
		p.inv.append(null)

# The weapon in hand: the item in the selected hotbar slot if it is a weapon, otherwise bare hands.
static func weapon_of(sim: GameSim, p) -> Variant:
	var s = p.inv[int(p.sel)]
	if s != null and kind_of(s[0]) == "weapon":
		return s[0]
	return "fists"

static func weapon_name(id) -> Variant:
	return "Bare hands" if id == "fists" else item_name(id)

# Armour is worn from the inventory: the best piece carried counts (BAL-11).
# The armour worn (0 none, 1 light, 2 stone, 3 titanium). Armour is not kept in the bag: it is worn as soon as
# it is crafted or picked up, the best piece kept.
static func armour_tier(sim: GameSim, p) -> int:
	return int(p.armour)

# Any armour that reached the bag (taken from storage, picked up) is put on at once and leaves the bag.
static func wear_armour(sim: GameSim, p) -> void:
	for tier in range(1, GameSim.ARMOUR_ITEMS.size()):
		var id = GameSim.ARMOUR_ITEMS[tier]
		var have: int = count(sim, p, id)
		if have > 0:
			take_from(p.inv, id, have)
			p.armour = maxi(int(p.armour), tier)

# Storage is the chest by the north wall (GameSim.STORAGE_POS): reachable standing at it, inside the base by
# day, or as the Engineer inside at night.
static func at_storage(sim: GameSim, p) -> bool:
	return SimPlayers.in_base_to_work(sim, p) and SimWorld.near_storage(Vector2(p.pos))

static func inventory_box(sim: GameSim, p, box) -> Variant:
	if box == "inv":
		return p.inv
	if box == "sto":
		return sim.storage if at_storage(sim, p) else null
	var _c1 = not box.begins_with("chest:")
	var id
	if not _c1:
		id = box.substr(6).to_int()
		_c1 = not box.substr(6).is_valid_int()
	if _c1:
		return null
	var c = SimSupplies.chest_by_id(sim, id)
	return c.slots if SimSupplies.can_access_chest(sim, p, c) else null

# Drag and drop between the inventory ("inv"), storage ("sto"), chests ("chest:N"), or radio ("radio"): swaps or merges.
static func _sync_chest_component(sim: GameSim, box: String) -> void:
	if not box.begins_with("chest:"):
		return
	var chest = SimSupplies.chest_by_id(sim, box.substr(6).to_int())
	if chest == null:
		return
	chest.component = -1
	for s in chest.slots:
		if s != null:
			var comp: int = GameSim.COMPONENT_IDS.find(Cs.s(s[0]))
			if comp >= 0:
				chest.component = comp
				return

static func move_slot(sim: GameSim, p, arg) -> void:
	if p.state != 0 or not arg is Array or arg.size() < 4 or not arg[0] is String or not arg[1] is int or not arg[2] is String or not arg[3] is int:
		return
	var from_box = Cs.s(arg[0])
	var to_box = Cs.s(arg[2])
	var a: int = int(arg[1])
	var b: int = int(arg[3])
	if from_box == "inv" and to_box == "radio":
		if p.get("replacement", false):
			return
		if a < 0 or a >= p.inv.size() or p.inv[a] == null:
			return
		var comp: int = GameSim.COMPONENT_IDS.find(Cs.s(p.inv[a][0]))
		if comp >= 0:
			SimSupplies.insert_radio_part(sim, p, comp)
		return
	var from = inventory_box(sim, p, from_box)
	var to = inventory_box(sim, p, to_box)
	if from == null or to == null:
		SimPlayers.note(sim, p, "Out of reach")
		return
	if a < 0 or a >= from.size() or b < 0 or b >= to.size() or from_box == to_box and a == b:
		return
	var sa = from[a]
	var sb = to[b]
	if sa == null:
		return
	var component: int = GameSim.COMPONENT_IDS.find(Cs.s(sa[0]))
	if to_box == "inv" and kind_of(sa[0]) == "bag":
		if GameSim.BAG_ITEMS.find(sa[0]) > int(p.get("bag_tier", 0)):
			from[a] = null
			equip_bag(p, sa[0])
		return
	# Starter bow already has infinite normal arrows, so it ignores normal arrow stacks (but accepts explosive arrows).
	if sb != null and ((sa[0] == "arrow" and sb[0] == "starter_bow") or (sb[0] == "arrow" and sa[0] == "starter_bow")):
		SimPlayers.note(sim, p, "Starter bow has infinite normal arrows")
		return
	# Normal arrows load into crafted Bow (unlimited); explosive arrows load into BOTH crafted Bow and Starter bow (unlimited).
	var bow = sb if is_any_bow(sb) else sa if is_any_bow(sa) else null
	var ammo = sa if is_any_bow(sb) else sb
	if bow != null and ammo != null and ((ammo[0] == "explosive_arrow") or (ammo[0] == "arrow" and is_bow(bow))):
		var is_exp: bool = ammo[0] == "explosive_arrow"
		var cur: int = loaded_explosive(bow) if is_exp else loaded(bow)
		var put: int = int(ammo[1])
		var bow_id: String = Cs.s(bow[0])
		var next_mode: int = (1 if cur == 0 else bow_mode(bow)) if is_exp else bow_mode(bow)
		var full = bow_slot(loaded(bow), cur + put, next_mode, bow_id) if is_exp else bow_slot(cur + put, loaded_explosive(bow), next_mode, bow_id)
		# the bow stays in its slot, the arrow stack is fully loaded
		from[a] = full if is_any_bow(sa) else null
		to[b] = full if is_any_bow(sb) else null
		_sync_chest_component(sim, from_box)
		_sync_chest_component(sim, to_box)
		SimPlayers.note(sim, p, "+%d %s" % [put, "explosive arrows" if is_exp else "arrows"])
		return
	if sb != null and sa[0] == sb[0] and stack_of(sa[0]) > 1:
		var stack: int = stack_of(sa[0])
		var put: int = mini(int(sa[1]), stack - int(sb[1]))
		to[b] = [sb[0], int(sb[1]) + put]
		from[a] = [sa[0], int(sa[1]) - put] if int(sa[1]) - put > 0 else null
		return
	from[a] = sb
	to[b] = sa
	_sync_chest_component(sim, from_box)
	_sync_chest_component(sim, to_box)
	SimSupplies.sync_rescue_components(sim)
	if component >= 0 and from_box.begins_with("chest:") and to_box == "inv":
		SimPlayers.say(sim, "%d/3 - %s" % [SimSupplies.supplies_got(sim), GameSim.SUPPLY_NAMES[component]])
		sim.msg_t = 3.5
	load_bows(p.inv)

const PICKUP_REACH: float = 1.4 * T

static func _drop_spot(sim: GameSim, origin: Vector2, offset: Vector2) -> Vector2:
	var pos: Vector2 = origin + offset
	if SimWorld.inside_base(origin):
		var hx: float = float(GameSim.HALF.x) - float(GameSim.WALL_IN) - 18.0
		var hy: float = float(GameSim.HALF.y) - float(GameSim.WALL_IN) - 18.0
		return Vector2(clampf(pos.x, -hx, hx), clampf(pos.y, -hy, hy))
	pos = IslandMap.keep(origin, pos, 12.0)
	var open: bool = sim.phase != "night"
	pos = SimWorld.collide(pos, 12.0, [open, open, open])
	return pos

static func _separate_drop_spot(sim: GameSim, origin: Vector2, preferred_offset: Vector2) -> Vector2:
	var base_pos: Vector2 = _drop_spot(sim, origin, preferred_offset)
	var overlaps := func(at: Vector2) -> bool:
		for d in sim.drops:
			if Vector2(d.pos).distance_to(at) < 22.0:
				return true
		return false
	if not overlaps.call(base_pos):
		return base_pos
	for step in range(8):
		var ang: float = step * (TAU / 8.0)
		var cand: Vector2 = _drop_spot(sim, origin, preferred_offset + Vector2.from_angle(ang) * 24.0)
		if not overlaps.call(cand):
			return cand
	return base_pos

# Dragging a slot outside the hotbar/bag drops all or a chosen quantity (`amount`) onto the ground.
# If the dropped item is a Bow (crafted or starter) with loaded normal and/or explosive arrows,
# it always drops the whole bow and all its loaded arrows at clearly separated spots (loaded arrows cannot be split).
static func drop_slot(sim: GameSim, p, slot_idx: int, amount: int = -1) -> void:
	if p.state != 0 or slot_idx < 0 or slot_idx >= p.inv.size():
		return
	var s = p.inv[slot_idx]
	if s == null:
		return
	var origin: Vector2 = Vector2(p.pos)
	if is_any_bow(s):
		p.inv[slot_idx] = null
		var arrows_: int = loaded(s)
		var exp_arrows_: int = loaded_explosive(s)
		if arrows_ > 0 and exp_arrows_ > 0:
			# Three clearly separated spots (triangle, ~40-56px apart, all within PICKUP_REACH).
			player_drop(sim, _drop_spot(sim, origin, Vector2(0.0, -16.0)), s[0], s[1])
			player_drop(sim, _drop_spot(sim, origin, Vector2(-28.0, 14.0)), "arrow", arrows_)
			player_drop(sim, _drop_spot(sim, origin, Vector2(28.0, 14.0)), "explosive_arrow", exp_arrows_)
		elif arrows_ > 0:
			# Two clearly separated spots (36px apart).
			player_drop(sim, _drop_spot(sim, origin, Vector2(-18.0, 0.0)), s[0], s[1])
			player_drop(sim, _drop_spot(sim, origin, Vector2(18.0, 0.0)), "arrow", arrows_)
		elif exp_arrows_ > 0:
			player_drop(sim, _drop_spot(sim, origin, Vector2(-18.0, 0.0)), s[0], s[1])
			player_drop(sim, _drop_spot(sim, origin, Vector2(18.0, 0.0)), "explosive_arrow", exp_arrows_)
		else:
			player_drop(sim, _separate_drop_spot(sim, origin, Vector2.ZERO), s[0], s[1])
	else:
		var total: int = int(s[1])
		var drop_n: int = total if amount <= 0 else mini(amount, total)
		if drop_n <= 0:
			return
		if drop_n >= total:
			p.inv[slot_idx] = null
		else:
			p.inv[slot_idx] = [s[0], total - drop_n]
		player_drop(sim, _separate_drop_spot(sim, origin, Vector2.ZERO), s[0], drop_n)
	SimSupplies.sync_rescue_components(sim)

# Items dropped by players stay until someone picks them up with G.
static func player_drop(sim: GameSim, pos, id, n) -> void:
	sim.drops.append({"pos": pos, "item": id, "n": int(n), "ttl": -1.0, "player": true})
	SimAudio.emit(sim, "item_drop", pos)

static func can_pick_drop(p, d) -> bool:
	if p.state != 0 or int(d.get("n", 0)) <= 0:
		return false
	if not d.get("player", false) and SimWorld.inside_base(p.pos):
		return false
	return Vector2(d.pos).distance_to(Vector2(p.pos)) <= PICKUP_REACH

# G next to any dropped item (enemy/boss drop or player/bot drop): picks up as much as fits.
# Bag-full behavior is preserved ("Bag full" note, item stays on the ground).
static func pick_up(sim: GameSim, p) -> bool:
	if p.state != 0:
		return false
	var best = null
	var best_d: float = INF
	var any_near = null
	var any_d: float = INF
	for d in sim.drops:
		if not can_pick_drop(p, d):
			continue
		var dist: float = Vector2(d.pos).distance_to(Vector2(p.pos))
		if dist < any_d:
			any_d = dist
			any_near = d
		var k = kind_of(d.item)
		var fits: bool = k in ["armour", "bag"] or room(sim, p, d.item) > 0
		if fits and dist < best_d:
			best_d = dist
			best = d
	var target = best if best != null else any_near
	if target == null:
		return false
	var kind = kind_of(target.item)
	if kind == "bag":
		equip_bag(p, target.item)
		SimPlayers.note(sim, p, "+1 %s" % [item_name(target.item)])
		target.n = 0
		sim.drops = sim.drops.filter(func(x): return int(x.n) > 0)
		return true
	if kind == "armour":
		p.armour = maxi(int(p.armour), GameSim.ARMOUR_ITEMS.find(target.item))
		SimPlayers.note(sim, p, "+1 %s" % [item_name(target.item)])
		target.n = 0
		sim.drops = sim.drops.filter(func(x): return int(x.n) > 0)
		return true
	var left: int = add_to_player(p.inv, target.item, int(target.n))
	if left == int(target.n):
		SimPlayers.note(sim, p, "Bag full")
		return true
	var got: int = int(target.n) - left
	target.n = left
	sim.drops = sim.drops.filter(func(x): return int(x.n) > 0)
	wear_armour(sim, p)
	load_bows(p.inv)
	SimSupplies.sync_rescue_components(sim)
	SimPlayers.note(sim, p, "+%d %s" % [got, item_name(target.item)])
	return true
