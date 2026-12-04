class_name Bots
extends RefCounted

# ---- src/ai/Bots.cs
# Bot teammates for demos and solo playtests (not in the GDD). They run on the server inside GameSim and
# follow the same rules as people: a bot only sets what a player's input sets (where it stands, aim,
# attack, hold E) or calls the same actions (bandage, flask, craft, move_slot).
# Priorities:
#   dodge boss telegraphs/skills/acid/projectiles > finish active channel/build/craft > self-heal (bandage)
#   > single designated rescuer revives downed/dead teammate > urgent Engineer repair > fight (kite/weave)
#   > Healer heal allies > Engineer build/repair defence towers & doors > active daytime goal loop
#     (craft upgrades/bandages/backpack anytime, Scout chest exploration, deposit surplus to shared storage,
#      goal-driven gathering of wood/stone/herb/titanium with zero idle standing).
const T = GameSim.T
static var GATHER = [0, 2, 1]
const HOME_AT = 40.0
const DUSK_POST_AT = 12.0
const SIGHT_DAY = 6.0 * T
const LEASH = 8.0 * T
const FLASK_AT = 0.65
const BANDAGE_AT = 0.65
const BANDAGE_DAY_AT = 0.80
const BODY = 0.4 * T
# Standing positions right in front of the workbench (-3.2, -2.0) and shared storage (3.3, -2.0), within tight reach.
static var BENCH_SPOTS = [Vector2(-3.2, -1.1), Vector2(-2.6, -1.1), Vector2(-3.8, -1.1), Vector2(-3.2, -0.9)]
static var STORAGE_SPOTS = [Vector2(3.3, -1.1), Vector2(2.8, -1.1), Vector2(3.8, -1.1), Vector2(3.3, -0.95)]

static func add(sim) -> void:
	# A bot takes the role the team lacks most: an Engineer first if there is none, then Healer, Scout.
	if sim.phase != "lobby" or sim.players.size() >= 5:
		return
	var count = [0, 0, 0]
	for p in sim.players.values():
		count[p.role] += 1
	var role = 2
	if count[2] > 0:
		role = 1 if count[1] <= count[0] else 0
	var id = -1
	while sim.players.has(id):
		id -= 1
	var pname = "Bot " + Cs.s(GameSim.ROLES[role])
	for p in sim.players.values():
		if p.name == pname:
			pname += " %d" % [-id]
			break
	sim.add_player(id, pname, role)
	if sim.players.has(id):
		sim.players[id].bot = true

static func replace(p: Dictionary) -> void:
	p.bot = true
	p.replacement = true
	p.nav_t = 0.0
	p.bot_node = -1

static func remove(sim) -> void:
	if sim.phase != "lobby":
		return
	for i in range(sim.order.size() - 1, -1, -1):
		var id: int = int(sim.order[i])
		if sim.players[id].bot:
			sim.remove_player(id)
			return

static func can_gather(sim, p, nd) -> bool:
	return nd.type != 3 and nd.amount > 0 and sim.room(p, GameSim.RES[int(nd.type)]) > 0 \
		and (not p.get("replacement", false) or GameSim.wall_dist(nd.pos) <= GameSim.SAFE_D)

# Assigns at most ONE bot per downed/dead teammate so the entire team never abandons posts to pile on one revive.
static func assign_rescuers(sim) -> Dictionary:
	var victims: Array = []
	for q in sim.players.values():
		if int(q.state) == 1 or int(q.state) == 2:
			victims.append(q)
	if victims.is_empty():
		return {}
	# Prioritize downed players (lowest bleed remaining first) over dead players.
	Cs.sort_cmp(victims, func(a, b):
		if int(a.state) != int(b.state):
			return Cs.compare(int(a.state), int(b.state))
		return Cs.compare(float(a.bleed), float(b.bleed))
	)
	var assigned: Dictionary = {}
	var used_bots: Dictionary = {}
	for v in victims:
		# Skip if a human player is already actively reviving this teammate.
		var human_reviving: bool = false
		for h in sim.players.values():
			if not h.bot and int(h.state) == 0 and h.get("revive_target") == v.id:
				human_reviving = true
				break
		if human_reviving or assigned.values().has(v):
			continue
		var best_bot = null
		var best_score: float = INF
		var max_range: float = (200.0 if (int(v.state) == 2 or sim.phase == "day") else 25.0) * T
		for b in sim.players.values():
			if not b.bot or int(b.state) != 0 or SimPlayers.is_reacting(b) or b.id == v.id or used_bots.has(b.id):
				continue
			if b.get("replacement", false) and (int(b.role) != 1 or SimWorld.wall_dist(v.pos) > GameSim.SAFE_D or (sim.phase == "night" and SimWorld.inside_base(v.pos, BODY))):
				continue
			if int(v.state) == 2 and sim.count(b, "revive") <= 0:
				continue
			var dist: float = float(Vector2(b.pos).distance_to(Vector2(v.pos)))
			if dist > max_range:
				continue
			var score: float = dist
			if b.get("revive_target") == v.id:
				score -= 10000.0  # Stick with whoever is already mid-revive so progress never resets.
			if int(b.role) == 1:
				score -= 14.0 * T  # Prefer Healer (revives in 10s vs 20s).
			if float(b.get("tower_build_t", 0.0)) > 0.0 or float(b.get("repair_kit_t", 0.0)) > 0.0:
				score += 20.0 * T
			if dodge_goal(sim, b) != null:
				score += 30.0 * T
			if score < best_score:
				best_score = score
				best_bot = b
		if best_bot != null:
			var target = v
			if sim.bot_squad == null and sim.bot_decision_policy.is_valid():
				var options: Array = [v.id]
				for other in victims:
					if other.id == v.id or assigned.values().has(other):
						continue
					if sim.players.values().any(func(h): return not h.bot and int(h.state) == 0 and h.get("revive_target") == other.id):
						continue
					var reach: float = (200.0 if (int(other.state) == 2 or sim.phase == "day") else 25.0) * T
					if Vector2(best_bot.pos).distance_to(Vector2(other.pos)) > reach:
						continue
					if int(other.state) == 2 and sim.count(best_bot, "revive") <= 0:
						continue
					if best_bot.get("replacement", false) and (SimWorld.wall_dist(other.pos) > GameSim.SAFE_D or (sim.phase == "night" and SimWorld.inside_base(other.pos, BODY))):
						continue
					options.append(other.id)
				target = sim.players[choose_target(sim, best_bot, "rescue", options, v.id)]
			assigned[best_bot.id] = target
			used_bots[best_bot.id] = true
	return assigned

static func choose_target(sim, p, task: String, candidates: Array, fallback: int) -> int:
	if candidates.size() < 2 or not sim.bot_decision_policy.is_valid():
		return fallback
	var chosen: int = sim.bot_decision_policy.call(sim, p, task, candidates, fallback)
	return chosen if chosen in candidates else fallback

static func replacement_post(sim, p) -> Vector2:
	var active: Array = sim.active if not sim.active.is_empty() else [0]
	var best: int = active[0]
	var fewest := 6
	for door in active:
		var nearby := 0
		for other in sim.players.values():
			if other.id != p.id and other.state == 0 and other.pos.distance_to(GameSim.DOOR_POS[door]) <= 6.0 * T:
				nearby += 1
		if nearby < fewest:
			fewest = nearby
			best = door
	best = choose_target(sim, p, "guard", active, best)
	return GameSim.DOOR_POS[best] + GameSim.DOOR_DIR[best] * 2.0 * T

static func think_replacement(sim, p, dt: float, target = null, slot: int = 0) -> void:
	if sim.phase == "night" and SimWorld.inside_base(p.pos, BODY):
		var door: int = sim.nearest_door(p.pos)
		sim.teleport(p, GameSim.DOOR_POS[door] + GameSim.DOOR_DIR[door] * T)
		p.inside = false
		return
	if SimWorld.wall_dist(p.pos) > GameSim.SAFE_D:
		var nearest_wall: Vector2 = p.pos.clamp(-GameSim.HALF, GameSim.HALF)
		move(sim, p, nearest_wall + (p.pos - nearest_wall).limit_length(GameSim.SAFE_D - T), dt)
		return
	var dodge = dodge_goal(sim, p)
	if dodge != null:
		move(sim, p, dodge, dt)
		return
	if target == null and int(p.role) == 1:
		var assignments := assign_rescuers(sim)
		target = assignments.get(p.id)
	if target != null and int(p.role) == 1:
		p.revive_target = target.id
		p.inter = p.pos.distance_to(target.pos) <= T and sim.line_clear(p.pos, target.pos)
		if not p.inter:
			move(sim, p, target.pos, dt)
		return
	var hold := replacement_post(sim, p)
	var enemy = foe(sim, p, hold)
	if enemy != null and SimWorld.wall_dist(enemy.pos) > GameSim.SAFE_D:
		enemy = null
	equip(sim, p, enemy)
	if p.hp < 0.4 * p.maxhp and sim.count(p, "bandage") > 0 and p.channel <= 0.0 and (enemy == null or p.pos.distance_to(enemy.pos) > 2.6 * T):
		sim.action(p.id, "bandage", 0)
	if p.channel > 0.0 or p.get("repair_kit_t", 0.0) > 0:
		return
	if int(p.role) == 2 and sim.count(p, "repair_kit") > 0 and repair(sim, p, dt, enemy != null):
		return
	if enemy != null:
		fight_foe(sim, p, enemy, p.pos.distance_to(enemy.pos), dt)
		return
	if sim.phase == "day":
		var bag_full: bool = not ["wood", "stone", "herb"].any(func(item): return sim.room(p, item) > 0)
		if bag_full:
			if deposit_surplus(sim, p, slot, -1, dt):
				return
		else:
			gather(sim, p, dt, -1, true)
			if int(p.bot_node) >= 0:
				return
	if p.pos.distance_to(hold) > 0.3 * T:
		move(sim, p, hold, dt)
	else:
		p.aim = hold.angle()

static func tick(sim, dt) -> void:
	var playing: bool = sim.phase in ["day", "dusk", "night"]
	if playing and sim.bot_squad != null:
		sim.bot_squad.update(sim)
	var rescuers: Dictionary = assign_rescuers(sim) if playing else {}
	var slot = 0
	for p in sim.players.values():
		if not p.bot:
			continue
		p.atk = false
		p.inter = false
		p.ent = false
		p.nav_t = p.get("nav_t", 0.0) - dt
		p.bot_cd -= dt
		if playing and p.state == 0 and not SimPlayers.is_reacting(p):
			if p.get("replacement", false):
				think_replacement(sim, p, dt, rescuers.get(p.id), slot)
			else:
				think(sim, p, slot, dt, rescuers.get(p.id))
		slot += 1

static func think(sim, p, slot, dt, rescue_target = null) -> void:
	var post_ = post(sim, p, slot)
	var foe_ = foe(sim, p, post_)
	equip(sim, p, foe_)
	# 1) Highest priority: dodge boss telegraphs, skills, acid pools and incoming enemy projectiles.
	var evade = dodge_goal(sim, p)
	if evade != null:
		move(sim, p, evade, dt)
		if foe_ != null:
			var ev_st = GameSim.WEAPON_STATS[sim.weapon_of(p)]
			var ev_range: float = float(ev_st[2]) * T + float(foe_.r)
			if Vector2(p.pos).distance_to(Vector2(foe_.pos)) <= ev_range and sim.line_clear(p.pos, foe_.pos):
				p.aim = (Vector2(foe_.pos) - Vector2(p.pos)).angle()
				p.atk = true
		return
	var foe_d: float = INF if foe_ == null else p.pos.distance_to(foe_.pos)
	if sim.bot_squad != null and sim.bot_squad.model_first:
		sim.bot_squad.run_first(sim, p, post_, foe_, dt)
		return
	if use_tactical_items(sim, p, foe_, foe_d):
		return
	# Finish an active tower build channel unless danger forces an abort.
	if p.get("tower_build_t", 0.0) > 0:
		if foe_d < 2.2 * T:
			move(sim, p, p.pos + (p.pos - foe_.pos).normalized() * 2.0 * T, dt)
		return
	# Finish an active workbench craft channel unless danger forces an abort.
	if int(p.craft_idx) >= 0:
		if foe_d < 2.2 * T:
			sim.action(p.id, "cancel_craft", 0)
		else:
			return
	# Finish an active bandage channel if safe enough.
	if float(p.channel) > 0.0 and foe_d > 1.8 * T:
		return
	# 2) Self-healing: every bot uses its bandages when injured (only disengages to heal when critically low).
	var heal_at: float = BANDAGE_DAY_AT if sim.phase == "day" else BANDAGE_AT
	if float(p.hp) < heal_at * float(p.maxhp) and not SimPlayers.is_poisoned(sim, p) and sim.count(p, "bandage") > 0 and float(p.channel) <= 0.0:
		if foe_d > 2.6 * T:
			sim.action(p.id, "bandage", 0)
			return
		elif float(p.hp) < 0.35 * float(p.maxhp) and foe_ != null:
			var pos_h: Vector2 = Vector2(p.pos)
			var away_h: Vector2 = (pos_h - Vector2(foe_.pos)).normalized() if foe_d > 1.0 else Vector2.RIGHT
			var side_h: Vector2 = away_h.orthogonal() * (1.0 if int(p.id) % 2 == 0 else -1.0)
			move(sim, p, _best_escape(sim, pos_h, pos_h + (away_h * 0.85 + side_h * 0.5).normalized() * 2.6 * T, pos_h + (away_h * 0.85 - side_h * 0.5).normalized() * 2.6 * T), dt)
			var hr: float = float(GameSim.WEAPON_STATS[sim.weapon_of(p)][2]) * T + float(foe_.r)
			if Vector2(p.pos).distance_to(Vector2(foe_.pos)) <= hr and sim.line_clear(p.pos, foe_.pos):
				p.aim = (Vector2(foe_.pos) - Vector2(p.pos)).angle()
				p.atk = true
			return
	if sim.bot_squad != null and sim.bot_squad.run_priority(sim, p, dt, foe_d):
		return
	# 3) Single designated rescuer revives the assigned downed/dead teammate.
	if rescue_target != null:
		var rev_safe: float = 1.5 * T if p.get("revive_target") == rescue_target.id else 2.2 * T
		if foe_d > rev_safe:
			if Vector2(p.pos).distance_to(Vector2(rescue_target.pos)) > 1.0 * T:
				move(sim, p, rescue_target.pos, dt)
			else:
				p.inter = true
			return
	# 4) Engineer proactively repairs critically damaged doors or towers even mid-night if not swarmed.
	if p.role == 2 and foe_d > 2.4 * T and repair(sim, p, dt, true):
		return
	# 5) Combat with smart kiting (ranged) and hit-and-weave strafing against bosses/wreckers.
	if foe_ != null:
		fight_foe(sim, p, foe_, foe_d, dt)
		return
	# 6) Healer moves toward injured teammates at night/dusk to heal them with flasks.
	if p.role == 1 and sim.phase != "day":
		var far = nearest(sim, p, func(q): return q.hp < FLASK_AT * q.maxhp and SimTacticalItems.bot_ally_needs_heal(sim, q), 10.0 * T)
		if far != null and sim.count(p, "healing_flask") > 0:
			move(sim, p, far.pos, dt)
			return
	# 7) Engineer builds defence towers whenever materials allow, and repairs damaged doors, towers or base with repair kits.
	if p.role == 2 and try_build_tower(sim, p, dt):
		return
	if p.role == 2 and sim.count(p, "repair_kit") > 0 and repair(sim, p, dt, false):
		return
	# 8) Active daytime loop: deliver radio parts, craft upgrades/bandages/backpack anytime, explore chests,
	#    deposit surplus when bag is full, and gather goal resources — never standing idle.
	if sim.phase == "day":
		if sim.bot_squad == null or not sim.bot_squad.run(sim, p, dt):
			think_day(sim, p, slot, post_, dt)
		return
	# 9) Dusk & night: hold the assigned defensive post outside the active door.
	if p.pos.distance_to(post_) > 0.3 * T:
		move(sim, p, post_, dt)
	else:
		p.aim = (post_ - Vector2.ZERO).angle()

static func think_day(sim, p, slot: int, post_: Vector2, dt: float) -> void:
	# Deliver any carried radio part or complete the radio repair immediately.
	if deliver_radio_if_ready(sim, p, dt):
		return
	# If already next to a partially harvested node with bag room, finish clearing it before walking back to craft.
	var finish_current_node: bool = false
	var cur_i: int = int(p.bot_node)
	if cur_i >= 0 and cur_i < sim.nodes.size() and not SimWorld.inside_base(p.pos):
		var cur_nd = sim.nodes[cur_i]
		if cur_nd.amount > 0 and p.pos.distance_to(cur_nd.pos) <= 2.2 * T and sim.room(p, GameSim.RES[int(cur_nd.type)]) > 0:
			finish_current_node = true
	# If the bot can already afford a planned upgrade/bandage/backpack/supply, head to the workbench and craft it now.
	var ready_idx: int = -1 if finish_current_node else ready_craft_idx(sim, p)
	if ready_idx >= 0:
		var bench_spot: Vector2 = Vector2(BENCH_SPOTS[slot % BENCH_SPOTS.size()] * T)
		if SimWorld.inside_base(p.pos) and SimWorld.near_bench(Vector2(p.pos)):
			sim.craft(p, ready_idx)
			equip(sim, p)
		else:
			move(sim, p, bench_spot, dt)
		return
	# Scout explores chests for radio parts (and extra loot) once equipped with basics or already carrying a key.
	if p.role == 0 and not sim.radio_built and sim.t > HOME_AT:
		var ready_for_hunt: bool = (sim.count(p, "chest_key") > 0 or int(p.open_chest) >= 0) or (sim.count(p, "bandage") >= 1 and sim.armour_tier(p) >= 1)
		if ready_for_hunt and fetch_rescue_by_day(sim, p, dt):
			return
	# In the final 12s before dusk (when nothing is left to craft or build), stage at the door post.
	if sim.t <= DUSK_POST_AT:
		if p.pos.distance_to(post_) > 0.35 * T:
			move(sim, p, post_, dt)
		else:
			p.aim = (post_ - Vector2.ZERO).angle()
		return
	var want_type: int = desired_resource_type(sim, p)
	# If bag has no room for the resource we need, deposit surplus raw resources into base shared storage.
	if sim.room(p, GameSim.RES[want_type]) <= 0:
		if deposit_surplus(sim, p, slot, want_type, dt):
			return
	# Gather the target resource (staying closer to base in the last 40s of the day).
	gather(sim, p, dt, want_type, sim.t <= HOME_AT)

static func _safe_point(sim, pos: Vector2) -> bool:
	if not IslandMap.on_land(pos, 0.5 * T):
		return false
	if sim.phase == "night" and SimWorld.inside_base(pos, BODY) and not SimPhases.any_breach(sim):
		return false
	return Vector2(sim.world.resolve_fast(pos, BODY)).distance_squared_to(pos) < 9.0

static func _best_escape(sim, origin: Vector2, a: Vector2, b: Vector2) -> Vector2:
	var ok_a: bool = _safe_point(sim, a)
	var ok_b: bool = _safe_point(sim, b)
	if ok_a and not ok_b:
		return a
	if ok_b and not ok_a:
		return b
	return a if origin.distance_squared_to(a) <= origin.distance_squared_to(b) else b

static func _line_dodge(sim, pos: Vector2, a: Vector2, b: Vector2, half_w: float) -> Variant:
	var ab: Vector2 = b - a
	var len2: float = ab.length_squared()
	if len2 < 1.0:
		return null
	var t: float = clampf((pos - a).dot(ab) / len2, 0.0, 1.0)
	var closest: Vector2 = a + ab * t
	var dist: float = pos.distance_to(closest)
	if dist >= half_w + 0.85 * T:
		return null
	var perp: Vector2 = ab.normalized().orthogonal()
	var away_sign: float = 1.0 if (pos - closest).dot(perp) >= 0.0 else -1.0
	var reach: float = half_w + 1.8 * T
	var opt1: Vector2 = closest + perp * away_sign * reach
	var opt2: Vector2 = closest - perp * away_sign * reach
	return _best_escape(sim, pos, opt1, opt2)

# Evaluates all active boss telegraphs, active boss hazards, acid pools, and incoming projectiles.
static func dodge_goal(sim, p) -> Variant:
	var pos: Vector2 = Vector2(p.pos)
	for tl in sim.tele:
		var kind: String = Cs.s(tl.get("kind", "circle"))
		var origin: Vector2 = Vector2(tl.pos)
		var r: float = float(tl.r)
		if kind == "line":
			var hit_line = _line_dodge(sim, pos, origin, Vector2(tl.get("end", origin)), r)
			if hit_line != null:
				return hit_line
		elif kind == "arc":
			var d_arc: Vector2 = pos - origin
			if d_arc.length() < r + 0.7 * T and absf(angle_difference(float(tl.get("ang", 0.0)), d_arc.angle())) <= float(tl.get("spread", TAU)) * 0.5 + 0.28:
				var back: Vector2 = origin - Vector2.from_angle(float(tl.get("ang", 0.0))) * (r * 0.65)
				var out: Vector2 = origin + d_arc.normalized() * (r + 1.4 * T) if d_arc.length_squared() > 1.0 else back
				return _best_escape(sim, pos, out, back)
		else:
			var ring_inner: float = float(tl.get("ring_inner", 0.0))
			var dist: float = pos.distance_to(origin)
			if ring_inner > 0.0:
				if dist >= ring_inner - 0.35 * T and dist <= r + 0.75 * T:
					var dir_r: Vector2 = (pos - origin).normalized() if dist > 1.0 else Vector2.RIGHT
					if dist < (ring_inner + r) * 0.42:
						return origin + dir_r * maxf(0.4 * T, ring_inner - 0.85 * T)
					return origin + dir_r * (r + 1.3 * T)
			elif dist < r + 0.75 * T:
				var dir_c: Vector2 = (pos - origin).normalized() if dist > 1.0 else Vector2.RIGHT
				return _best_escape(sim, pos, origin + dir_c * (r + 1.4 * T), origin + dir_c.orthogonal() * (r + 1.4 * T))
	for fx in sim.boss_fx:
		var fk: String = Cs.s(fx.get("kind", ""))
		if fk == "mirage_cross":
			for seg in fx.get("lines", []):
				var hit_m = _line_dodge(sim, pos, Vector2(seg[0]), Vector2(seg[1]), 1.15 * T)
				if hit_m != null:
					return hit_m
		elif fk == "lightning_bolt" and not bool(fx.get("struck", false)):
			var bp: Vector2 = Vector2(fx.get("pos", Vector2.ZERO))
			var br: float = float(fx.get("r", SimBossSkills.VOLT_BOLT_RADIUS))
			if pos.distance_to(bp) < br + 0.75 * T:
				var bd: Vector2 = (pos - bp).normalized() if pos.distance_squared_to(bp) > 1.0 else Vector2.RIGHT
				return bp + bd * (br + 1.4 * T)
		elif fk == "arc_beam" and Cs.s(fx.get("phase", "")) in ["wind", "sweep"]:
			var bo: Vector2 = Vector2(fx.get("pos", Vector2.ZERO))
			var brange: float = float(fx.get("range", SimBossSkills.BEAM_RANGE))
			var ba: float = float(fx.get("ang", 0.0))
			var hit_b = _line_dodge(sim, pos, bo, bo + Vector2.from_angle(ba) * brange, 1.05 * T)
			if hit_b != null:
				return hit_b
	for pool in sim.acid_pools:
		var pp: Vector2 = Vector2(pool.pos)
		var pr: float = float(pool.r)
		if pos.distance_to(pp) < pr + 0.55 * T:
			var pd: Vector2 = (pos - pp).normalized() if pos.distance_squared_to(pp) > 1.0 else Vector2.RIGHT
			return pp + pd * (pr + 1.15 * T)
	# Sidestep incoming Spitter / Bio-Cannon projectiles truly on a collision course with this bot.
	for b in sim.proj:
		var bp: Vector2 = Vector2(b.pos)
		var bv: Vector2 = Vector2(b.vel)
		var spd2: float = bv.length_squared()
		if spd2 < 1.0:
			continue
		var rel: Vector2 = pos - bp
		if rel.length_squared() > pow(4.0 * T, 2) or rel.dot(bv) <= 0.0:
			continue
		var t_hit: float = clampf(rel.dot(bv) / spd2, 0.0, 0.5)
		var closest: Vector2 = bp + bv * t_hit
		if pos.distance_to(closest) < 0.70 * T:
			var perp: Vector2 = bv.normalized().orthogonal()
			var sgn: float = 1.0 if (pos - closest).dot(perp) >= 0.0 else -1.0
			return _best_escape(sim, pos, pos + perp * sgn * 1.5 * T, pos - perp * sgn * 1.5 * T)
	return null

static func fight_foe(sim, p, foe_, foe_d: float, dt: float) -> void:
	var w_id = sim.weapon_of(p)
	var stats = GameSim.WEAPON_STATS[w_id]
	var weapon_reach: float = float(stats[2])
	var ranged: bool = bool(stats[3])
	var pos: Vector2 = Vector2(p.pos)
	var fpos: Vector2 = Vector2(foe_.pos)
	var hit_range: float = weapon_reach * T + float(foe_.r)
	if ranged:
		# Kite: keep safe distance while firing, sidestepping if enemies close in.
		var desired_min: float = minf(hit_range - 1.5 * T, 4.2 * T if foe_.type == GameSim.BOSS else 3.2 * T)
		if foe_d > hit_range - 0.6 * T:
			move(sim, p, fpos, dt)
		elif foe_d < desired_min:
			var away: Vector2 = (pos - fpos).normalized() if foe_d > 1.0 else Vector2.RIGHT
			var strafe: Vector2 = away.orthogonal() * (1.0 if (int(p.id) + int(sim.clock * 0.7)) % 2 == 0 else -1.0)
			var opt_a: Vector2 = pos + (away * 0.8 + strafe * 0.6).normalized() * 2.4 * T
			var opt_b: Vector2 = pos + (away * 0.8 - strafe * 0.6).normalized() * 2.4 * T
			move(sim, p, _best_escape(sim, pos, opt_a, opt_b), dt)
		# Aim AFTER move() because move() sets p.aim along the walk direction.
		p.aim = (fpos - Vector2(p.pos)).angle()
		p.atk = Vector2(p.pos).distance_to(fpos) <= hit_range and sim.line_clear(p.pos, fpos)
		return
	# Melee: actively close into strike range and fight; only strafe briefly right after swinging against heavy foes.
	var strike_reach: float = maxf(0.85 * T, (weapon_reach - 0.15) * T) + float(foe_.r)
	var heavy_foe: bool = foe_.type == GameSim.BOSS or foe_.type == GameSim.WRECKER
	var brief_strafe: bool = heavy_foe and float(p.atk_cd) > 0.25 and foe_d < strike_reach * 0.75
	if brief_strafe:
		var away: Vector2 = (pos - fpos).normalized() if foe_d > 1.0 else Vector2.RIGHT
		var side: Vector2 = away.orthogonal() * (1.0 if int(p.id) % 2 == 0 else -1.0)
		var weave_a: Vector2 = fpos + (away * 0.7 + side * 0.7).normalized() * strike_reach
		var weave_b: Vector2 = fpos + (away * 0.7 - side * 0.7).normalized() * strike_reach
		move(sim, p, _best_escape(sim, pos, weave_a, weave_b), dt)
	elif foe_d > strike_reach:
		move(sim, p, fpos, dt)
	p.aim = (fpos - Vector2(p.pos)).angle()
	p.atk = Vector2(p.pos).distance_to(fpos) <= hit_range and sim.line_clear(p.pos, fpos)

static func engineer_wants_tower(sim, p) -> bool:
	if p.role != 2 or sim.count(p, "hammer") <= 0:
		return false
	if SimTowers.free_tower_slot(sim) < 0:
		return false
	var existing: int = sim.towers.filter(func(tw): return tw != null).size() + sim.construction.size()
	return existing < SimTowers.tower_limit(sim)

static func engineer_can_build_tower(sim, p) -> bool:
	if not engineer_wants_tower(sim, p) or p.state != 0 or p.inside or p.craft_idx >= 0 or p.channel > 0:
		return false
	for res in GameSim.TOWER_COST:
		if sim.count(p, res) < GameSim.TOWER_COST[res]:
			return false
	return true

static func _tower_spot_free_of_people(sim, spot: Vector2) -> bool:
	if SimTowers.tower_spot_problem(spot, sim.world) != "":
		return false
	if sim.towers.any(func(tw): return tw != null and Vector2(tw.pos).distance_to(spot) < 2.0 * GameSim.TOWER_R * T):
		return false
	for q in sim.players.values():
		if Vector2(q.pos).distance_to(spot) < 1.15 * T:
			return false
	return true

static func _pick_tower_spot(sim, target_door: int) -> Vector2:
	var base_spot: Vector2 = SimTowers.free_tower_spot(sim, target_door)
	if _tower_spot_free_of_people(sim, base_spot):
		return base_spot
	for rad in [2.0 * T, 3.2 * T]:
		for k_ang in range(8):
			var cand: Vector2 = base_spot + Vector2.from_angle(k_ang * TAU / 8.0) * rad
			if _tower_spot_free_of_people(sim, cand):
				return cand
	return base_spot

static func try_build_tower(sim, p, dt: float) -> bool:
	if not engineer_can_build_tower(sim, p):
		return false
	# Choose an active door (or any door) that does not yet have a standing tower covering it.
	var target_door: int = -1
	var candidates: Array = sim.active if not sim.active.is_empty() else [0, 1, 2]
	for d in candidates:
		var dp: Vector2 = Vector2(GameSim.DOOR_POS[int(d)])
		var covered: bool = sim.towers.any(func(tw): return tw != null and Vector2(tw.pos).distance_to(dp) < 12.0 * T)
		if not covered:
			target_door = int(d)
			break
	if target_door < 0:
		for d in range(3):
			var dp: Vector2 = Vector2(GameSim.DOOR_POS[d])
			var covered: bool = sim.towers.any(func(tw): return tw != null and Vector2(tw.pos).distance_to(dp) < 12.0 * T)
			if not covered:
				target_door = d
				break
	if target_door < 0:
		target_door = int(candidates[0])
	var spot: Vector2 = _pick_tower_spot(sim, target_door)
	var dist: float = Vector2(p.pos).distance_to(spot)
	if dist > 3.6 * T or dist < 1.3 * T or SimWorld.inside_base(p.pos):
		var dir: Vector2 = (Vector2(p.pos) - spot).normalized()
		if dir.length_squared() < 0.01:
			dir = Vector2(GameSim.DOOR_DIR[target_door])
		var stand: Vector2 = spot + dir * 2.0 * T
		if not _safe_point(sim, stand) or SimWorld.inside_base(stand, BODY):
			stand = spot + Vector2(GameSim.DOOR_DIR[target_door]) * 2.0 * T
		if not _safe_point(sim, stand) or SimWorld.inside_base(stand, BODY):
			stand = spot + Vector2(GameSim.DOOR_DIR[target_door]).orthogonal() * 2.0 * T
		move(sim, p, stand, dt)
		return true
	SimTowers.build_tower(sim, p, spot)
	return true

# Walks to the nearest unopened chest still out there; false when none is left.
static func fetch_supply(sim, p, dt) -> bool:
	var best: Vector2 = Vector2.INF
	for c in sim.exploration_chests:
		if c.opened:
			continue
		var at: Vector2 = c.pos
		if not best.is_finite() or Vector2(p.pos).distance_squared_to(at) < Vector2(p.pos).distance_squared_to(best):
			best = at
	if not best.is_finite():
		return false
	if Vector2(p.pos).distance_to(best) <= 38:
		p.inter = true
	else:
		move(sim, p, best, dt)
	return true

static func post(sim, p, slot) -> Variant:
	# Bots share out the attacked doors and stand side by side in front of them; the Engineer stays closer.
	var act = sim.active if not sim.active.is_empty() else [0]
	var d: int = int(act[slot % act.size()])
	if sim.bot_squad != null:
		var assigned: int = sim.bot_squad.assigned_door(p)
		if assigned >= 0 and assigned < GameSim.DOOR_POS.size():
			d = assigned
	elif sim.bot_decision_policy.is_valid():
		d = choose_target(sim, p, "guard", act, d)
	var dir: Vector2 = Vector2(GameSim.DOOR_DIR[d])
	var out = (2.0 if p.role == 2 else 3.0) * T
	if sim.k == 5:
		# night 5: between the door and its landing pad
		out = 4.0 * T
	var side = float(slot / act.size() % 3 - 1) * 1.5 * T
	return GameSim.DOOR_POS[d] + dir * out + dir.orthogonal() * side

static func foe(sim, p, _post_) -> Variant:
	var best = null
	var best_d = INF
	for e in sim.enemies:
		var d: float = float(p.pos.distance_to(e.pos))
		# Share sightings, but keep a local engagement range so distant scouts cannot
		# drag every defender across the island. Actual attacks still require clear sight.
		if d <= LEASH and team_sees_enemy(sim, e) and d < best_d:
			best_d = d
			best = e
	return best

static func nearest(sim, p, pred, radius) -> Variant:
	var best = null
	var best_d = radius
	for q in sim.players.values():
		if q.id != p.id and pred.call(q):
			var d: float = float(p.pos.distance_to(q.pos))
			if d <= best_d:
				best_d = d
				best = q
	return best

static func repair_door(sim, p, dt: float, door: int) -> bool:
	if p.role != 2 or sim.count(p, "repair_kit") <= 0 or sim.field_door_cap(door) <= sim.doors[door] + 1.0:
		return false
	var target: Vector2 = GameSim.DOOR_POS[door]
	var stand: Vector2 = target + GameSim.DOOR_DIR[door] * 1.2 * T
	if p.pos.distance_to(stand) > 1.2 * T:
		move(sim, p, stand, dt)
		return true
	return sim.use_tactical_item(p, "repair_kit", target)

static func engage(sim, p, enemy, dt: float) -> void:
	if enemy == null:
		return
	fight_foe(sim, p, enemy, p.pos.distance_to(enemy.pos), dt)

static func heal_nearby(sim, p, foe_distance: float, allow_area := true) -> bool:
	var target = nearest(sim, p, func(q): return q.hp < q.maxhp * FLASK_AT and SimTacticalItems.bot_ally_needs_heal(sim, q), 4.0 * T)
	if target == null and p.hp < p.maxhp * FLASK_AT:
		target = p
	if allow_area and target != null:
		sim.use_tactical_item(p, "healing_flask", Vector2(target.pos))
	if foe_distance > 3.0 * T and p.hp < p.maxhp * BANDAGE_AT and sim.count(p, "bandage") > 0 and p.channel <= 0.0:
		sim.action(p.id, "bandage", 0)
	return p.channel > 0.0

static func repair(sim, p, dt, urgent_only: bool = false) -> Variant:
	if sim.count(p, "repair_kit") <= 0:
		return false
	# Check damaged doors, towers, and base generator (using crafted Repair kits, +100 HP each).
	var best_spot = null
	var best_aim = null
	var best_score: float = INF
	var door_candidates: Array = []
	var closest_door := -1
	var threshold: float = 0.75 if urgent_only else 0.995
	for i in 3:
		var cap: float = SimTacticalItems.field_door_cap(sim, i)
		if cap <= float(sim.doors[i]) + 1.0:
			continue
		var frac: float = float(sim.doors[i]) / maxf(1.0, cap)
		if frac > threshold:
			continue
		door_candidates.append(i)
		var spot: Vector2 = Vector2(GameSim.DOOR_POS[i] + GameSim.DOOR_DIR[i] * 1.2 * T)
		var score: float = p.pos.distance_to(spot) + frac * 6.0 * T
		if score < best_score:
			best_score = score
			best_spot = spot
			best_aim = Vector2(GameSim.DOOR_POS[i])
			closest_door = i
	for tw in sim.towers:
		if tw == null:
			continue
		var tcap: float = SimTacticalItems.field_tower_cap(sim, tw)
		if tcap <= float(tw.hp) + 1.0:
			continue
		var tfrac: float = float(tw.hp) / maxf(1.0, tcap)
		if tfrac > threshold:
			continue
		var dir: Vector2 = (Vector2(p.pos) - Vector2(tw.pos)).normalized()
		if dir.length_squared() < 0.01:
			dir = Vector2.DOWN
		var tspot: Vector2 = Vector2(tw.pos) + dir * 1.4 * T
		var tscore: float = p.pos.distance_to(tspot) + tfrac * 6.0 * T
		if tscore < best_score:
			best_score = tscore
			best_spot = tspot
			best_aim = Vector2(tw.pos)
	if not urgent_only and sim.phase == "day" and float(sim.base_hp) <= float(GameSim.BASE_HP) - 100.0:
		var bspot: Vector2 = Vector2(0.0, 1.5 * T)
		var bscore: float = p.pos.distance_to(bspot) + (float(sim.base_hp) / float(GameSim.BASE_HP)) * 4.0 * T
		if bscore < best_score:
			best_score = bscore
			best_spot = bspot
			best_aim = Vector2.ZERO
	if sim.bot_squad == null and closest_door >= 0 and best_aim == GameSim.DOOR_POS[closest_door] and sim.bot_decision_policy.is_valid():
		return repair_door(sim, p, dt, choose_target(sim, p, "repair", door_candidates, closest_door))
	if best_spot == null:
		return false
	if p.pos.distance_to(best_spot) > 1.2 * T or (best_aim == Vector2.ZERO and not SimWorld.inside_base(p.pos)):
		move(sim, p, best_spot, dt)
	else:
		sim.use_tactical_item(p, "repair_kit", best_aim)
	return true

# --- Goal-driven crafting, upgrading, storage & gathering ----------------

static func bot_craft_plan(sim, p) -> Array:
	var plan: Array = []
	var dead: bool = sim.players.values().any(func(q): return int(q.state) == 2)
	if dead and sim.count(p, "revive") == 0:
		plan.append(GameSim.recipe_idx("revive"))
	# Engineer crafts Repair kits when base, doors, or towers need repair.
	var needs_repair: bool = float(sim.base_hp) <= float(GameSim.BASE_HP) - 100.0 or sim.doors.any(func(d): return float(d) < float(GameSim.DOOR_HP) - 80.0) or sim.towers.any(func(tw): return tw != null and float(tw.hp) < float(GameSim.TOWER_HP) - 80.0)
	if p.role == 2 and needs_repair and sim.count(p, "repair_kit") < 2:
		plan.append(GameSim.recipe_idx("repair_kit"))
	# 1) Every bot crafts starter bandages early so it can self-heal.
	if sim.count(p, "bandage") < 2:
		plan.append(GameSim.recipe_idx("bandage"))
	# 2) Basic armour tier 1 for every bot (0 bag slots).
	if sim.armour_tier(p) < 1:
		plan.append(GameSim.recipe_idx("light_armour"))
	# 3) Backpack upgrade (Cargo frame: +4 bag slots, 0 bag slots used) early so bots never overflow 8 slots.
	if int(p.get("bag_tier", 0)) < 1:
		plan.append(GameSim.recipe_idx("cargo_frame"))
	# 4) Role weapons (Tier 0 -> Tier 1 -> Tier 2 progression).
	var has_top_melee: bool = sim.count(p, "titanium_blade") > 0 or (p.role == 2 and sim.count(p, "stun_maul") > 0)
	var has_mid_melee: bool = has_top_melee or sim.count(p, "long_spear") > 0
	var has_t0_melee: bool = has_mid_melee or sim.count(p, "stone_spear") > 0
	if p.role == 0:
		if sim.count(p, "bow") == 0:
			plan.append(GameSim.recipe_idx("bow"))
		if sim.count(p, "bow") > 0 and sim.count(p, "arrow") < 15:
			plan.append(GameSim.recipe_idx("arrow"))
		if not has_t0_melee:
			plan.append(GameSim.recipe_idx("stone_spear"))
	else:
		if not has_t0_melee:
			plan.append(GameSim.recipe_idx("stone_spear"))
	if int(sim.unlock) >= 1 and not has_mid_melee:
		plan.append(GameSim.recipe_idx("long_spear"))
	# 5) Armour tier 2 (Stone armour) for every bot.
	if sim.armour_tier(p) < 2:
		plan.append(GameSim.recipe_idx("stone_armour"))
	# 6) Boss-unlocked tier 2 weapons & armour (unlock >= 2).
	if int(sim.unlock) >= 2:
		if p.role == 2 and sim.count(p, "stun_maul") == 0:
			plan.append(GameSim.recipe_idx("stun_maul"))
		if sim.count(p, "titanium_blade") == 0:
			plan.append(GameSim.recipe_idx("titanium_blade"))
		if sim.armour_tier(p) < 3:
			plan.append(GameSim.recipe_idx("titanium_armour"))
		if p.role == 0 and sim.count(p, "bow") > 0 and sim.count(p, "explosive_arrow") < 6:
			plan.append(GameSim.recipe_idx("explosive_arrow"))
	# 7) Extra bandages & role sustainment items.
	if sim.count(p, "bandage") < 4:
		plan.append(GameSim.recipe_idx("bandage"))
	if p.role == 0:
		if sim.count(p, "bow") > 0 and sim.count(p, "arrow") < 25:
			plan.append(GameSim.recipe_idx("arrow"))
		if not sim.radio_built and sim.count(p, "chest_key") < 2:
			plan.append(GameSim.recipe_idx("chest_key"))
	elif p.role == 1:
		if sim.count(p, "healing_flask") < 4:
			plan.append(GameSim.recipe_idx("healing_flask"))
	elif p.role == 2:
		if sim.count(p, "repair_kit") < 2:
			plan.append(GameSim.recipe_idx("repair_kit"))
	return plan.filter(func(i): return int(i) >= 0)

static func _has_craft_room(sim, p, idx: int) -> bool:
	var r = GameSim.RECIPES[idx]
	var makes: String = Cs.s(r[3])
	if makes == "base" or SimInventory.kind_of(makes) in ["armour", "bag"]:
		return true
	if sim.room(p, makes) > 0:
		return true
	# Check whether consuming the recipe's ingredients will free at least one inventory slot.
	for res in r[1]:
		var res_id: String = Cs.s(res)
		var cost: int = int(r[1][res])
		var cur_slots: int = 0
		for s in p.inv:
			if s != null and Cs.s(s[0]) == res_id:
				cur_slots += 1
		var remain: int = maxi(0, sim.count(p, res_id) - cost)
		var stack: int = maxi(1, SimInventory.stack_of(res_id))
		var after_slots: int = int(ceili(float(remain) / float(stack)))
		if after_slots < cur_slots:
			return true
	return false

static func _can_afford_recipe_now(sim, p, idx: int) -> bool:
	var r = GameSim.RECIPES[idx]
	var role_req: int = SimPlayers.craft_role(r)
	if int(r[2]) > int(sim.unlock):
		return false
	if role_req >= 0 and int(p.role) != role_req:
		return false
	if r[3] == "base" and (sim.phase == "night" or sim.base_hp >= GameSim.BASE_HP):
		return false
	if SimInventory.kind_of(r[3]) == "armour" and GameSim.ARMOUR_ITEMS.find(r[3]) <= int(p.armour):
		return false
	if SimInventory.kind_of(r[3]) == "bag" and GameSim.BAG_ITEMS.find(r[3]) <= int(p.get("bag_tier", 0)):
		return false
	if not _has_craft_room(sim, p, idx):
		return false
	var makes_id: String = Cs.s(r[3])
	var reserve_tower: bool = engineer_wants_tower(sim, p) and not (makes_id in ["bandage", "revive", "repair_kit"])
	for res in r[1]:
		var need: int = int(r[1][res])
		if reserve_tower and GameSim.TOWER_COST.has(res):
			need += int(GameSim.TOWER_COST[res])
		if SimSupplies.craft_have(sim, p, Cs.s(res)) < need:
			return false
	return true

static func ready_craft_idx(sim, p) -> int:
	if float(p.craft_idx) >= 0.0:
		return -1
	for idx in bot_craft_plan(sim, p):
		if _can_afford_recipe_now(sim, p, int(idx)):
			return int(idx)
	return -1

static func desired_resource_type(sim, p) -> int:
	# 1) Every bot ensures it has herb for at least 2 starter bandages first.
	if sim.count(p, "bandage") < 2 and sim.count(p, "herb") < GameSim.RECIPES[GameSim.recipe_idx("bandage")][1].herb:
		return 2
	# 2) Engineer actively gathers 10 wood + 5 titanium to build its defence towers!
	if engineer_wants_tower(sim, p):
		if sim.count(p, "wood") < int(GameSim.TOWER_COST["wood"]):
			return 0
		if sim.count(p, "titanium") < int(GameSim.TOWER_COST["titanium"]):
			return 3
	# 3) Gather the missing resource for the highest-priority recipe in this bot's upgrade plan.
	var plan: Array = bot_craft_plan(sim, p)
	for idx in plan:
		var r = GameSim.RECIPES[int(idx)]
		if int(r[2]) > int(sim.unlock):
			continue
		var best_res: int = -1
		var best_deficit: int = 0
		for res in r[1]:
			var res_idx: int = GameSim.RES.find(Cs.s(res))
			if res_idx < 0:
				continue
			var deficit: int = int(r[1][res]) - sim.count(p, res)
			if deficit > best_deficit:
				best_deficit = deficit
				best_res = res_idx
		if best_res >= 0:
			return best_res
	# 4) All current upgrades done: keep Engineer stocked with wood for repairs, otherwise gather lowest stock.
	if p.role == 2 and sim.count(p, "wood") < 16:
		return 0
	var lowest_type: int = GATHER[p.role]
	var lowest_cnt: int = sim.count(p, GameSim.RES[lowest_type])
	for rt in range(4):
		var c: int = sim.count(p, GameSim.RES[rt])
		if c < lowest_cnt:
			lowest_cnt = c
			lowest_type = rt
	return lowest_type

static func _needed_for_current_goal(sim, p, res_name: String) -> int:
	var need: int = 0
	if engineer_wants_tower(sim, p) and GameSim.TOWER_COST.has(res_name):
		need = maxi(need, int(GameSim.TOWER_COST[res_name]))
	var plan: Array = bot_craft_plan(sim, p)
	if not plan.is_empty():
		var r = GameSim.RECIPES[int(plan[0])]
		if r[1].has(res_name):
			need = maxi(need, int(r[1][res_name]))
	if p.role == 2 and res_name == "wood":
		need = maxi(need, 10)
	return need

static func deposit_surplus(sim, p, slot: int, want_type: int, dt: float) -> bool:
	# Find a raw resource slot in inventory that can be moved to shared storage to free bag space.
	var want_name: String = GameSim.RES[want_type] if want_type >= 0 else ""
	var src_slot: int = -1
	for i in range(p.inv.size() - 1, -1, -1):
		var s = p.inv[i]
		if s == null or SimInventory.kind_of(s[0]) != "res":
			continue
		if Cs.s(s[0]) == want_name:
			continue
		if sim.count(p, s[0]) > _needed_for_current_goal(sim, p, Cs.s(s[0])) or int(s[1]) >= SimInventory.STACK:
			src_slot = i
			break
	if src_slot < 0:
		for i in range(p.inv.size() - 1, -1, -1):
			var s = p.inv[i]
			if s != null and SimInventory.kind_of(s[0]) == "res" and Cs.s(s[0]) != want_name:
				src_slot = i
				break
	if src_slot < 0:
		return false
	var dst_sto: int = -1
	var item_id: String = Cs.s(p.inv[src_slot][0])
	for j in range(sim.storage.size()):
		var st = sim.storage[j]
		if st == null or (Cs.s(st[0]) == item_id and int(st[1]) < SimInventory.stack_of(item_id)):
			dst_sto = j
			break
	if dst_sto < 0:
		return false
	var sto_spot: Vector2 = Vector2(STORAGE_SPOTS[slot % STORAGE_SPOTS.size()] * T)
	if not SimInventory.at_storage(sim, p):
		move(sim, p, sto_spot, dt)
		return true
	sim.move_slot(p, ["inv", src_slot, "sto", dst_sto])
	return true

static func gather(sim, p, dt, want_type: int = -1, near_base_only: bool = false) -> void:
	var skip: Dictionary = p.get("bot_skip_nodes", {})
	var i: int = int(p.bot_node)
	var need_new: bool = i < 0 or i >= sim.nodes.size() or sim.nodes[i].amount <= 0
	if not need_new:
		var cur_nd = sim.nodes[i]
		var cur_res: String = GameSim.RES[int(cur_nd.type)]
		if sim.room(p, cur_res) <= 0 or (p.get("replacement", false) and not can_gather(sim, p, cur_nd)):
			need_new = true
		elif want_type >= 0 and int(cur_nd.type) != want_type and p.pos.distance_to(cur_nd.pos) > 3.0 * T:
			need_new = true
		elif near_base_only and float(SimWorld.wall_dist(cur_nd.pos)) > 20.0 * T:
			need_new = true
		elif float(skip.get(i, 0.0)) > float(sim.clock):
			need_new = true
	if need_new:
		i = pick_node(sim, p, want_type, near_base_only)
		p.bot_node = i
		p.bot_stuck_t = 0.0
		p.bot_last_pos = Vector2(p.pos)
	if i < 0:
		return
	var nd = sim.nodes[i]
	var reach: float = 1.42 * T
	if p.pos.distance_to(nd.pos) <= reach and SimWorld.line_clear(sim, p.pos, nd.pos, nd.pos):
		p.aim = (nd.pos - p.pos).angle()
		p.inter = true
		p.bot_stuck_t = 0.0
		p.bot_last_pos = Vector2(p.pos)
		return
	move(sim, p, nd.pos, dt)
	var last_pos: Vector2 = Vector2(p.get("bot_last_pos", p.pos))
	if Vector2(p.pos).distance_to(last_pos) < 6.0:
		p.bot_stuck_t = float(p.get("bot_stuck_t", 0.0)) + float(dt)
		if float(p.bot_stuck_t) >= 2.2:
			skip[i] = float(sim.clock) + 20.0
			p.bot_skip_nodes = skip
			p.bot_node = -1
			p.bot_stuck_t = 0.0
	else:
		p.bot_stuck_t = 0.0
		p.bot_last_pos = Vector2(p.pos)

static func pick_node(sim, p, want_type: int = -1, near_base_only: bool = false) -> Variant:
	var taken = []
	for q in sim.players.values():
		if q.bot and q.id != p.id:
			taken.append(q.bot_node)
	var skip: Dictionary = p.get("bot_skip_nodes", {})
	var now: float = float(sim.clock)
	# First pass: strictly match desired resource type (including titanium when needed for towers/upgrades/backpack!).
	var best: int = _scan_nodes(sim, p, taken, skip, now, want_type, near_base_only)
	if best >= 0:
		return best
	# Second pass: when staying near base (late in the day), gather any safe-zone resource instead of trekking far out.
	if near_base_only:
		best = _scan_nodes(sim, p, taken, skip, now, -1, true)
		if best >= 0:
			return best
	# Third pass: any gatherable resource type the bot has bag room for (never stand idle).
	best = _scan_nodes(sim, p, taken, skip, now, -1, near_base_only)
	if best >= 0:
		return best
	return _scan_nodes(sim, p, [], {}, now, -1, false)

static func _scan_nodes(sim, p, taken: Array, skip: Dictionary, now: float, only_type: int, near_base_only: bool) -> int:
	var best: int = -1
	var best_s: float = INF
	var candidates: Array = []
	var advise: bool = sim.bot_squad == null and sim.bot_decision_policy.is_valid()
	for i in sim.nodes.size():
		var nd = sim.nodes[i]
		if nd.amount <= 0 or i in taken or float(skip.get(i, 0.0)) > now:
			continue
		if p.get("replacement", false) and not can_gather(sim, p, nd):
			continue
		var ntype: int = int(nd.type)
		if only_type >= 0 and ntype != only_type:
			continue
		if sim.room(p, GameSim.RES[ntype]) <= 0:
			continue
		var wd: float = float(SimWorld.wall_dist(nd.pos))
		if near_base_only and wd > 20.0 * T:
			continue
		var fav_bonus: float = 12.0 * T if (only_type < 0 and ntype == GATHER[p.role]) else 0.0
		var base_bias: float = 0.55 * wd if (ntype == 3 and p.role != 0) else 0.0
		var s: float = float(p.pos.distance_to(nd.pos)) + base_bias - fav_bonus
		if advise:
			candidates.append([i, s])
		if s < best_s:
			best_s = s
			best = i
	if advise and candidates.size() > 1:
		candidates.sort_custom(func(a, b): return a[1] < b[1])
		best = choose_target(sim, p, "gather", candidates.slice(0, 6).map(func(a): return a[0]), best)
	return best

static func craft(sim, p) -> void:
	# Starts the highest-priority affordable recipe when called at the workbench.
	if p.bot_cd > 0 or p.craft_idx >= 0:
		return
	p.bot_cd = 0.5
	var idx: int = ready_craft_idx(sim, p)
	if idx >= 0 and sim.can_craft(p, idx, false):
		sim.craft(p, idx)
		return
	equip(sim, p)

# Holds the strongest weapon for the current situation: Scout / ranged users keep their bow when kiting bosses or foes at range.
static func _bot_load_explosive_into_bow(sim, p) -> void:
	var bow_i: int = -1
	var exp_i: int = -1
	for i in range(p.inv.size()):
		var s = p.inv[i]
		if s == null:
			continue
		if SimInventory.is_any_bow(s):
			if bow_i < 0 or SimInventory.is_bow(s):
				bow_i = i
		elif s[0] == "explosive_arrow":
			exp_i = i
	if bow_i >= 0 and exp_i >= 0:
		sim.move_slot(p, ["inv", exp_i, "inv", bow_i])

static func equip(sim, p, foe_ = null) -> void:
	_bot_load_explosive_into_bow(sim, p)
	var want_ranged: bool = foe_ != null and (foe_.type == GameSim.BOSS or p.role == 0) and p.pos.distance_to(foe_.pos) > 2.4 * T
	var order_w: Array
	if want_ranged:
		order_w = ["bow", "starter_bow", "titanium_blade", "long_spear", "stun_maul", "stone_spear", "hammer"]
	elif p.role == 2:
		order_w = ["stun_maul", "titanium_blade", "long_spear", "stone_spear", "hammer"]
	else:
		order_w = ["titanium_blade", "long_spear", "stun_maul", "stone_spear", "bow", "starter_bow", "hammer"]
	for w in order_w:
		if w == "bow":
			var has_ammo: bool = sim.count(p, "arrow") > 0
			if not has_ammo:
				for s in p.inv:
					if SimInventory.is_bow(s) and SimInventory.loaded_explosive(s) > 0:
						has_ammo = true
						break
			if not has_ammo:
				continue
		for i in range(p.inv.size()):
			var s = p.inv[i]
			if s != null and s[0] == w:
				var hand: int = i
				if i >= GameSim.HOTBAR:
					hand = GameSim.HOTBAR - 1
					sim.move_slot(p, ["inv", i, "inv", hand])
				p.sel = hand
				return
	# Fallback to bare hands: never pick a tactical consumable (e.g. Healer's healing_flask) or explosive_arrow,
	# because SimPlayers.attack() skips swings while a tactical item is selected.
	for i in GameSim.HOTBAR:
		if p.inv[i] == null:
			p.sel = i
			return
	for i in GameSim.HOTBAR:
		var s = p.inv[i]
		if s != null and SimInventory.kind_of(s[0]) != "weapon" and not SimTacticalItems.is_tactical_use(Cs.s(s[0])) and Cs.s(s[0]) != "explosive_arrow":
			p.sel = i
			return
	# If all 4 hotbar slots hold tactical items, move one into the inner bag to free a bare-hands slot.
	for j in range(GameSim.HOTBAR, p.inv.size()):
		if p.inv[j] == null:
			sim.move_slot(p, ["inv", GameSim.HOTBAR - 1, "inv", j])
			p.sel = GameSim.HOTBAR - 1
			return

static func move(sim, p, goal, dt) -> void:
	# Walks like a player: same speed, same walls, and out of the base at night unless a door is broken.
	var base_way = waypoint(sim, p.pos, goal)
	if p.get("nav_t", 0.0) <= 0 or not p.has("nav_way") or p.pos.distance_to(p.nav_way) < 4 or p.get("nav_goal", Vector2.INF).distance_to(base_way) > T or p.get("nav_revision", -1) != sim.world.revision:
		p.nav_way = sim.navigate(p.pos, base_way, 0.3 * T, false)
		p.nav_goal = base_way
		p.nav_revision = sim.world.revision
		p.nav_t = 0.4
	var way: Vector2 = Vector2(p.nav_way)
	var step: Vector2 = way - p.pos
	if step.length() < 1.0:
		return
	var spd: float = sim.player_speed(p)
	p.pos = sim.move_actor(p.pos, p.pos + step.normalized() * minf(spd * dt, step.length()), 0.3 * T)
	p.aim = step.angle()
	var night: bool = sim.phase == "night"
	p.pos = SimWorld.collide(p.pos, BODY, sim.doors.map(func(d): return not night or d <= 0))
	if night and not p.inside and not sim.doors.any(func(d): return d <= 0):
		p.pos = SimWorld.push_out(p.pos, BODY)

static func waypoint(sim, from, to) -> Variant:
	# Around the base outside, through a door to get in or out.
	var ain = SimWorld.inside_base(from)
	var bin = SimWorld.inside_base(to)
	if ain and bin:
		return to
	var night: bool = sim.phase == "night"
	var best = -1
	var best_d = INF
	for i in 3:
		if night and sim.doors[i] > 0:
			continue
		var d: float = float(from.distance_to(GameSim.DOOR_POS[i]) + GameSim.DOOR_POS[i].distance_to(to))
		if d < best_d:
			best_d = d
			best = i
	var gap = best >= 0 and from.distance_to(GameSim.DOOR_POS[best]) < 1.0 * T
	if not ain:
		if bin and best >= 0:
			var outer: Vector2 = Vector2(GameSim.DOOR_POS[best] + GameSim.DOOR_DIR[best] * T)
			if gap or from.distance_to(outer) < 0.3 * T:
				return GameSim.DOOR_POS[best] - GameSim.DOOR_DIR[best] * T
			if not SimWorld.inside_base(from, BODY + 2):
				return SimWorld.route(from, outer, BODY)
		if SimWorld.inside_base(from, BODY + 2):
			return SimWorld.push_out(from, BODY + 4)
		return SimWorld.route(from, to, BODY)
	if best < 0:
		return from
	var inner: Vector2 = Vector2(GameSim.DOOR_POS[best] - GameSim.DOOR_DIR[best] * T)
	if gap or from.distance_to(inner) < 0.3 * T:
		return GameSim.DOOR_POS[best] + GameSim.DOOR_DIR[best] * T
	return inner

# ---- src/ai/Bots.Rescue.cs

static func deliver_radio_if_ready(sim, p, dt) -> bool:
	var carrying_part: bool = false
	for part_id in GameSim.COMPONENT_IDS:
		if sim.count(p, part_id) > 0:
			carrying_part = true
			break
	if not sim.radio_built and (carrying_part or sim.radio_parts_placed.count(1) == 3):
		if not carrying_part and sim.radio_builder != null and sim.radio_builder != int(p.id):
			return false
		if not SimSupplies.at_radio(sim, p):
			move(sim, p, GameSim.RADIO_POS + Vector2(0, 24), dt)
		else:
			if carrying_part:
				sim.action(p.id, "radio_insert", -1)
			if sim.radio_parts_placed.count(1) == 3:
				sim.action(p.id, "radio_repair", null)
		return true
	return false

static func _find_inv_slot_for(p, item_id: String, allow_replace_res: bool) -> int:
	var stack: int = SimInventory.stack_of(item_id)
	if stack > 1:
		for j in range(p.inv.size()):
			var s = p.inv[j]
			if s != null and Cs.s(s[0]) == item_id and int(s[1]) < stack:
				return j
	for j in range(GameSim.HOTBAR, p.inv.size()):
		if p.inv[j] == null:
			return j
	for j in range(p.inv.size()):
		if p.inv[j] == null:
			return j
	if allow_replace_res:
		for j in range(p.inv.size() - 1, -1, -1):
			if p.inv[j] != null and SimInventory.kind_of(p.inv[j][0]) == "res":
				return j
	return -1

static func fetch_rescue_by_day(sim, p, dt) -> bool:
	if p.craft_idx >= 0:
		return true
	if deliver_radio_if_ready(sim, p, dt):
		return true
	if sim.radio_built or p.role != 0:
		return false
	var s = sim
	var open = s.chest_by_id(int(p.open_chest))
	if s.can_access_chest(p, open):
		# First grab any radio component, then useful resources/tactical items if room permits.
		for i in range(open.slots.size()):
			var item = open.slots[i]
			if item == null or GameSim.COMPONENT_IDS.find(Cs.s(item[0])) < 0:
				continue
			var dst: int = _find_inv_slot_for(p, Cs.s(item[0]), true)
			if dst >= 0:
				s.move_slot(p, ["chest:" + str(open.id), i, "inv", dst])
				return true
			p.open_chest = -1
			return false
		for i in range(open.slots.size()):
			var item = open.slots[i]
			if item == null:
				continue
			var dst_extra: int = _find_inv_slot_for(p, Cs.s(item[0]), false)
			if dst_extra >= 0:
				s.move_slot(p, ["chest:" + str(open.id), i, "inv", dst_extra])
				return true
		p.open_chest = -1
	if s.count(p, "chest_key") == 0:
		var cost: Dictionary = GameSim.RECIPES[GameSim.recipe_idx("chest_key")][1]
		if cost.keys().all(func(item): return s.count(p, item) >= cost[item]):
			if not s.at_bench(p):
				move(s, p, GameSim.WORKBENCH_POS + Vector2(0, 24), dt)
			else:
				s.craft(p, GameSim.recipe_idx("chest_key"))
			return true
		return false
	return fetch_supply(sim, p, dt)

# ---- src/ai/Bots.TacticalItems.cs

# Called on the bot's existing decision tick; item cooldowns and limits are enforced by GameSim.
static func use_tactical_items(sim, p, foe_, foe_distance: float) -> bool:
	if p.get("repair_kit_t", 0.0) > 0:
		return true
	if p.get("tactical_think_at", 0.0) > float(sim.clock):
		return false
	p.tactical_think_at = float(sim.clock) + 0.5
	var hurt = nearest(sim, p, func(q): return q.hp < q.maxhp * FLASK_AT and SimTacticalItems.bot_ally_needs_heal(sim, q), 4.0 * T)
	if hurt == null and p.hp < p.maxhp * FLASK_AT and SimTacticalItems.bot_ally_needs_heal(sim, p):
		hurt = p
	if hurt != null and sim.use_tactical_item(p, "healing_flask", Vector2(hurt.pos)):
		return false
	if foe_ != null:
		if foe_distance < 5.0 * T and sim.use_tactical_item(p, "poison_flask", Vector2(foe_.pos)):
			return false
		if foe_distance < 2.5 * T and p.get("next_trap_at", 0.0) <= float(sim.clock) and sim.use_tactical_item(p, "vine_trap", Vector2(p.pos)):
			p.next_trap_at = float(sim.clock) + 8.0
		if p.hp < p.maxhp * 0.45:
			sim.use_tactical_item(p, "haste_tonic", Vector2(p.pos))
	elif p.role == 2 and sim.count(p, "repair_kit") > 0:
		for i in range(3):
			if sim.doors[i] < GameSim.DOOR_HP - 80 and Vector2(p.pos).distance_to(Vector2(GameSim.DOOR_POS[i])) <= 3.0 * T and sim.use_tactical_item(p, "repair_kit", Vector2(GameSim.DOOR_POS[i])):
				return true
		for tw in sim.towers:
			if tw != null and float(tw.hp) < GameSim.TOWER_HP - 80 and Vector2(p.pos).distance_to(Vector2(tw.pos)) <= 3.0 * T and sim.use_tactical_item(p, "repair_kit", Vector2(tw.pos)):
				return true
	return false

static func team_sees_enemy(sim, e) -> bool:
	if float(e.hp) <= 0 or not SimBosses.hittable(sim, e): return false
	if sim.phase != "night" or int(e.type) == GameSim.BOSS: return true
	for ally in sim.players.values():
		if int(ally.state) == 2: continue
		var radius: float = GameSim.SCOUT_NIGHT_SIGHT if int(ally.role) == 0 else 5.0 * T
		if Vector2(ally.pos).distance_squared_to(e.pos) <= radius * radius: return true
	return SimTowers.tower_in_light(sim, e.pos) != null
