class_name Bots
extends RefCounted

# ---- src/ai/Bots.cs
# Bot teammates for demos and solo playtests (not in the GDD). They run on the server inside GameSim and
# follow the same rules as people: a bot only sets what a player's input sets (where it stands, aim,
# attack, hold E) or calls the same actions (bandage, flask, craft). No planning, just priorities:
#   dodge a boss slam > revive a downed teammate > heal (Healer) > fight > repair a door (Engineer)
#   > by day gather, then craft at the workbench near dusk; at dusk and night hold the attacked door.
# Bots share obstacle collision and navigation with the authoritative simulation.
const T = GameSim.T
static var GATHER = [0, 2, 1]
const HOME_AT = 40.0
const SIGHT_DAY = 6.0 * T
const LEASH = 8.0 * T
const FLASK_AT = 0.55
const BANDAGE_AT = 0.4
const BODY = 0.4 * T
# where bots stand to craft: right in front of the workbench (GameSim.WORKBENCH_POS, -3.2, -2.0), within tight BENCH_REACH
static var BENCH_SPOTS = [Vector2(-3.2, -1.1), Vector2(-2.6, -1.1), Vector2(-3.8, -1.1), Vector2(-3.2, -0.9)]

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

static func remove(sim) -> void:
	if sim.phase != "lobby":
		return
	for i in range(sim.order.size() - 1, -1, -1):
		var id: int = int(sim.order[i])
		if sim.players[id].bot:
			sim.remove_player(id)
			return

static func tick(sim, dt) -> void:
	var playing: bool = sim.phase in ["day", "dusk", "night"]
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
			think(sim, p, slot, dt)
		slot += 1

static func think(sim, p, slot, dt) -> void:
	var post_ = post(sim, p, slot)
	var foe_ = foe(sim, p, post_)
	equip(sim, p, foe_)
	# 1) Highest priority: dodge boss telegraphs, skills, acid pools and incoming enemy projectiles.
	var evade = dodge_goal(sim, p)
	if evade != null:
		move(sim, p, evade, dt)
		if foe_ != null and bool(GameSim.WEAPON_STATS[sim.weapon_of(p)][3]):
			p.aim = (foe_.pos - p.pos).angle()
			p.atk = p.pos.distance_to(foe_.pos) <= float(GameSim.WEAPON_STATS[sim.weapon_of(p)][2]) * T + float(foe_.r)
		return
	var foe_d: float = INF if foe_ == null else p.pos.distance_to(foe_.pos)
	if use_tactical_items(sim, p, foe_, foe_d):
		return
	# Finish an active tower build channel unless danger forces an abort.
	if p.get("tower_build_t", 0.0) > 0:
		if foe_d < 2.2 * T:
			move(sim, p, p.pos + (p.pos - foe_.pos).normalized() * 2.0 * T, dt)
		return
	# 2) Revive downed teammates, and dead ones once the bot carries a Revival kit.
	var kit: bool = sim.count(p, "revive") > 0
	var down = nearest(sim, p, func(q): return q.state == 1 or kit and q.state == 2, (200.0 if kit else 25.0) * T)
	if down != null and foe_d > 2.5 * T:
		if p.pos.distance_to(down.pos) > 1.0 * T:
			move(sim, p, down.pos, dt)
		else:
			p.inter = true
		return
	if p.hp < BANDAGE_AT * p.maxhp and not SimPlayers.is_poisoned(sim, p) and sim.count(p, "bandage") > 0 and p.channel <= 0 and foe_d > 3.0 * T:
		sim.action(p.id, "bandage", 0)
	if p.channel > 0 and foe_d > 1.5 * T:
		return
	# 3) Engineer proactively repairs critically damaged doors or towers even mid-night if not swarmed.
	if p.role == 2 and foe_d > 2.4 * T and repair(sim, p, dt, true):
		return
	# 4) Combat with smart kiting (ranged) and hit-and-weave strafing against bosses/wreckers.
	if foe_ != null:
		fight_foe(sim, p, foe_, foe_d, dt)
		return
	# 5) Healer moves toward injured teammates at night to heal them.
	if p.role == 1 and sim.phase != "day":
		var far = nearest(sim, p, func(q): return q.state == 0 and q.hp < FLASK_AT * q.maxhp, 10.0 * T)
		if far != null and sim.count(p, "healing_flask") > 0:
			move(sim, p, far.pos, dt)
			return
	# 6) Engineer builds towers whenever materials allow, and repairs any damaged door or tower.
	if p.role == 2 and try_build_tower(sim, p, dt):
		return
	if p.role == 2 and sim.count(p, "wood") > 0 and repair(sim, p, dt, false):
		return
	if sim.phase == "day" and fetch_rescue_by_day(sim, p, dt):
		return
	if sim.phase == "day" and sim.t > HOME_AT:
		gather(sim, p, dt)
	elif sim.phase == "day":
		var spot: Vector2 = Vector2(BENCH_SPOTS[slot % BENCH_SPOTS.size()] * T)
		move(sim, p, spot, dt)
		if SimWorld.inside_base(p.pos) and SimWorld.near_bench(Vector2(p.pos)):
			craft(sim, p)
	else:
		if p.pos.distance_to(post_) > 0.3 * T:
			move(sim, p, post_, dt)
		else:
			p.aim = (post_ - Vector2.ZERO).angle()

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
		elif fk == "volt_bolt" and Cs.s(fx.get("phase", "")) == "warn":
			var bp: Vector2 = Vector2(fx.get("pos", Vector2.ZERO))
			var br: float = float(fx.get("r", SimBossSkills.VOLT_BOLT_RADIUS))
			if pos.distance_to(bp) < br + 0.75 * T:
				var bd: Vector2 = (pos - bp).normalized() if pos.distance_squared_to(bp) > 1.0 else Vector2.RIGHT
				return bp + bd * (br + 1.4 * T)
		elif fk == "volt_beam":
			var bo: Vector2 = Vector2(fx.get("origin", Vector2.ZERO))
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
	# Sidestep incoming Spitter / Bio-Cannon projectiles aimed at this bot.
	for b in sim.proj:
		var bp: Vector2 = Vector2(b.pos)
		var bv: Vector2 = Vector2(b.vel)
		var spd2: float = bv.length_squared()
		if spd2 < 1.0:
			continue
		var rel: Vector2 = pos - bp
		if rel.length_squared() > pow(5.5 * T, 2) or rel.dot(bv) <= 0.0:
			continue
		var t_hit: float = clampf(rel.dot(bv) / spd2, 0.0, 0.65)
		var closest: Vector2 = bp + bv * t_hit
		if pos.distance_to(closest) < 0.95 * T:
			var perp: Vector2 = bv.normalized().orthogonal()
			var sgn: float = 1.0 if (pos - closest).dot(perp) >= 0.0 else -1.0
			return _best_escape(sim, pos, pos + perp * sgn * 1.8 * T, pos - perp * sgn * 1.8 * T)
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
	# Melee: weave back/sideways against Bosses & Wreckers while attack is on cooldown or enemy is winding up.
	var dangerous: bool = foe_.type == GameSim.BOSS or foe_.type == GameSim.WRECKER or p.hp < p.maxhp * 0.45
	var should_weave: bool = dangerous and (float(p.atk_cd) > 0.16 or float(foe_.get("swing", 0.0)) > 0.0 or float(foe_.get("cd", 1.0)) < 0.22)
	var strike_reach: float = (weapon_reach - 0.2) * T + float(foe_.r)
	if should_weave and foe_d < hit_range + 0.9 * T:
		var away: Vector2 = (pos - fpos).normalized() if foe_d > 1.0 else Vector2.RIGHT
		var side: Vector2 = away.orthogonal() * (1.0 if int(p.id) % 2 == 0 else -1.0)
		var weave_a: Vector2 = pos + (away * 0.65 + side * 0.75).normalized() * 1.8 * T
		var weave_b: Vector2 = pos + (away * 0.65 - side * 0.75).normalized() * 1.8 * T
		move(sim, p, _best_escape(sim, pos, weave_a, weave_b), dt)
	elif foe_d > strike_reach:
		move(sim, p, fpos, dt)
	p.aim = (fpos - Vector2(p.pos)).angle()
	p.atk = Vector2(p.pos).distance_to(fpos) <= hit_range

static func engineer_can_build_tower(sim, p) -> bool:
	if p.role != 2 or p.state != 0 or p.inside or p.craft_idx >= 0 or p.channel > 0:
		return false
	if sim.count(p, "hammer") <= 0:
		return false
	if SimTowers.free_tower_slot(sim) < 0:
		return false
	var existing: int = sim.towers.filter(func(tw): return tw != null).size() + sim.construction.size()
	if existing > 0 and int(sim.unlock) < 2:
		return false
	for res in GameSim.TOWER_COST:
		if sim.count(p, res) < GameSim.TOWER_COST[res]:
			return false
	return true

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
	var spot: Vector2 = SimTowers.free_tower_spot(sim, target_door)
	var dist: float = Vector2(p.pos).distance_to(spot)
	if dist > 3.6 * T or dist < 1.3 * T:
		var dir: Vector2 = (Vector2(p.pos) - spot).normalized()
		if dir.length_squared() < 0.01:
			dir = Vector2(GameSim.DOOR_DIR[target_door])
		var stand: Vector2 = spot + dir * 2.0 * T
		if not _safe_point(sim, stand):
			stand = spot - Vector2(GameSim.DOOR_DIR[target_door]) * 2.0 * T
		move(sim, p, stand, dt)
		return true
	SimTowers.build_tower(sim, p, spot)
	return true

# walks to the nearest supply still out there; false when none is left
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
	var dir: Vector2 = Vector2(GameSim.DOOR_DIR[d])
	var out = (2.0 if p.role == 2 else 3.0) * T
	if sim.k == 5:
		# night 5: between the door and its landing pad
		out = 4.0 * T
	var side = float(slot / act.size() % 3 - 1) * 1.5 * T
	return GameSim.DOOR_POS[d] + dir * out + dir.orthogonal() * side

static func foe(sim, p, post_) -> Variant:
	var best = null
	var best_d = INF
	var day: bool = sim.phase == "day"
	for e in sim.enemies:
		var d: float = float(p.pos.distance_to(e.pos))
		var ok: bool = false
		if day:
			ok = d <= SIGHT_DAY or e.get("target", 0) == p.id
		else:
			ok = d <= 2.5 * T or e.pos.distance_to(post_) <= LEASH or SimWorld.inside_base(e.pos)
		if ok and d < best_d and sim.line_clear(p.pos, e.pos):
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

static func repair(sim, p, dt, urgent_only: bool = false) -> Variant:
	if sim.count(p, "hammer") <= 0 or sim.count(p, "wood") <= 0:
		return false
	# Check BOTH damaged doors and damaged/wrecked defence towers; prioritize the most urgent structure.
	var best_spot = null
	var best_score: float = INF
	var threshold: float = 0.72 if urgent_only else 0.995
	for i in 3:
		var cap: float = float(GameSim.DOOR_HP * (0.3 if sim.broken[i] else 1.0))
		if sim.doors[i] >= cap - 1.0 or sim.door_pause[i] > 0 or (sim.broken[i] and sim.enemy_inside()):
			continue
		var frac: float = float(sim.doors[i]) / maxf(1.0, cap)
		if frac > threshold:
			continue
		var spot: Vector2 = Vector2(GameSim.DOOR_POS[i] + GameSim.DOOR_DIR[i] * 1.0 * T)
		var score: float = p.pos.distance_to(spot) + frac * 6.0 * T
		if score < best_score:
			best_score = score
			best_spot = spot
	for tw in sim.towers:
		if tw == null:
			continue
		var tcap: float = float(GameSim.TOWER_HP * (0.3 if tw.wrecked else 1.0))
		if tw.hp >= tcap - 1.0 or float(tw.pause) > 0.0 or (tw.wrecked and SimEnemies.enemy_near(sim, tw.pos, GameSim.TOWER_LIGHT)):
			continue
		var tfrac: float = float(tw.hp) / maxf(1.0, tcap)
		if tfrac > threshold:
			continue
		var dir: Vector2 = (Vector2(p.pos) - Vector2(tw.pos)).normalized()
		if dir.length_squared() < 0.01:
			dir = Vector2.DOWN
		var tspot: Vector2 = Vector2(tw.pos) + dir * 1.05 * T
		var tscore: float = p.pos.distance_to(tspot) + tfrac * 6.0 * T
		if tscore < best_score:
			best_score = tscore
			best_spot = tspot
	if best_spot == null:
		return false
	if p.pos.distance_to(best_spot) > 0.35 * T:
		move(sim, p, best_spot, dt)
	else:
		p.inter = true
	return true

static func gather(sim, p, dt) -> void:
	var i: int = int(p.bot_node)
	if i < 0 or i >= sim.nodes.size() or sim.nodes[i].amount <= 0:
		i = pick_node(sim, p)
		p.bot_node = i
	if i < 0:
		return
	var nd = sim.nodes[i]
	if p.pos.distance_to(nd.pos) > 1.0 * T:
		move(sim, p, nd.pos, dt)
	else:
		p.aim = (nd.pos - p.pos).angle()
		# hold E standing still (MEC-08)
		p.inter = true

static func pick_node(sim, p) -> Variant:
	# Nearest safe-zone node (no titanium), its favourite resource counted as 12 tiles closer; one bot per node.
	var taken = []
	for q in sim.players.values():
		if q.bot and q.id != p.id:
			taken.append(q.bot_node)
	var best = -1
	var best_s = INF
	var eng_needs_titanium: bool = p.role == 2 and SimTowers.free_tower_slot(sim) >= 0 and (sim.towers.filter(func(tw): return tw != null).size() == 0 or int(sim.unlock) >= 2) and sim.count(p, "wood") >= GameSim.TOWER_COST["wood"] and sim.count(p, "titanium") < GameSim.TOWER_COST["titanium"]
	for i in sim.nodes.size():
		var nd = sim.nodes[i]
		if nd.amount <= 0 or i in taken:
			continue
		if nd.type == 3 and not eng_needs_titanium:
			continue
		if p.role == 0 and not sim.radio_built and sim.count(p, "chest_key") == 0:
			var missing: int = 0 if sim.count(p, "wood") < 2 else 1 if sim.count(p, "stone") < 2 else -1
			if missing >= 0 and nd.type != missing:
				continue
		var fav_bonus: float = 18.0 * T if (eng_needs_titanium and nd.type == 3) else (12.0 * T if nd.type == GATHER[p.role] else 0.0)
		var s: float = float(p.pos.distance_to(nd.pos) - fav_bonus)
		if s < best_s:
			best_s = s
			best = i
	return best

static func craft(sim, p) -> void:
	# One useful recipe it can afford: best weapon and armour first, then support items. Crafting takes 3 s.
	if p.bot_cd > 0 or p.craft_idx >= 0:
		return
	p.bot_cd = 0.5
	var dead: bool = sim.players.values().any(func(q): return q.state == 2)
	var has_weapon: int = 2 if sim.count(p, "titanium_blade") > 0 else 1 if sim.count(p, "stone_spear") > 0 else 0
	for idx in [9, 12, 4, 5, 11, 3, 1, 7, 8, 13, 14, 15, 2, 0]:
		var r = GameSim.RECIPES[idx]
		var makes = r[3]
		var useful: bool = has_weapon < 2 and sim.count(p, "long_spear") == 0 and sim.count(p, "stun_maul") == 0 if makes == "long_spear" else p.role == 2 and sim.count(p, "stun_maul") == 0 if makes == "stun_maul" else p.role == 0 and not sim.radio_built and sim.count(p, "chest_key") < 2 if makes == "chest_key" else p.role == 1 and sim.count(p, "healing_flask") < 2 if makes == "healing_flask" else p.role == 0 and sim.count(p, "poison_flask") < 2 if makes == "poison_flask" else p.role == 2 and sim.count(p, "vine_trap") < 2 if makes == "vine_trap" else sim.count(p, "haste_tonic") < 1 if makes == "haste_tonic" else p.role == 2 and sim.count(p, "repair_kit") < 1 if makes == "repair_kit" else has_weapon < 1 and sim.count(p, "long_spear") == 0 if makes == "stone_spear" else has_weapon < 2 if makes == "titanium_blade" else p.role == 0 and sim.count(p, "bow") == 0 and sim.count(p, "starter_bow") == 0 if makes == "bow" else sim.count(p, "bow") > 0 and sim.count(p, "arrow") < 10 if makes == "arrow" else sim.armour_tier(p) < 1 if makes == "light_armour" else sim.armour_tier(p) < 2 if makes == "stone_armour" else sim.armour_tier(p) < 3 if makes == "titanium_armour" else sim.count(p, "bandage") < 2 if makes == "bandage" else dead and sim.count(p, "revive") == 0 if makes == "revive" else sim.base_hp <= GameSim.BASE_HP - 100 if makes == "base" else false
		if useful and sim.can_craft(p, int(idx), false):
			sim.craft(p, idx)
			return
	equip(sim, p)

# Holds the strongest weapon for the current situation: Scout / ranged users keep their bow when kiting bosses or foes at range.
static func equip(sim, p, foe_ = null) -> void:
	var want_ranged: bool = foe_ != null and (foe_.type == GameSim.BOSS or p.role == 0) and p.pos.distance_to(foe_.pos) > 2.4 * T
	var order_w: Array
	if want_ranged:
		order_w = ["bow", "starter_bow", "titanium_blade", "long_spear", "stun_maul", "stone_spear"]
	elif p.role == 2:
		order_w = ["stun_maul", "titanium_blade", "long_spear", "stone_spear"]
	else:
		order_w = ["titanium_blade", "long_spear", "stun_maul", "stone_spear", "bow", "starter_bow"]
	for w in order_w:
		if w == "bow" and sim.count(p, "arrow") <= 0:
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
	for i in GameSim.HOTBAR:
		var s = p.inv[i]
		if s == null or SimInventory.kind_of(s[0]) != "weapon":
			p.sel = i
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

static func fetch_rescue_by_day(sim, p, dt) -> bool:
	if p.craft_idx >= 0:
		return true
	var carrying_part: bool = false
	for part_id in GameSim.COMPONENT_IDS:
		if sim.count(p, part_id) > 0:
			carrying_part = true
			break
	if not sim.radio_built and (carrying_part or sim.radio_parts_placed.count(1) == 3):
		var match_ = sim
		if not carrying_part and match_.radio_builder != null and match_.radio_builder != int(p.id):
			return false
		if not SimSupplies.at_radio(sim, p):
			move(sim, p, GameSim.RADIO_POS + Vector2(0, 24), dt)
		else:
			if carrying_part:
				sim.action(p.id, "radio_insert", -1)
			if sim.radio_parts_placed.count(1) == 3:
				sim.action(p.id, "radio_repair", null)
		return true
	if sim.radio_built or p.role != 0:
		return false
	var s = sim
	var open = s.chest_by_id(int(p.open_chest))
	if s.can_access_chest(p, open):
		for i in range(open.slots.size()):
			var item = open.slots[i]
			if item == null or GameSim.COMPONENT_IDS.find(Cs.s(item[0])) < 0:
				continue
			var dst: int = -1
			for j in range(GameSim.HOTBAR, p.inv.size()):
				if p.inv[j] == null:
					dst = j
					break
			if dst < 0:
				for j in range(p.inv.size()):
					if p.inv[j] == null:
						dst = j
						break
			if dst < 0:
				for j in range(p.inv.size() - 1, -1, -1):
					if p.inv[j] != null and SimInventory.kind_of(p.inv[j][0]) == "res":
						dst = j
						break
			if dst >= 0:
				s.move_slot(p, ["chest:" + str(open.id), i, "inv", dst])
			return true
	if s.count(p, "chest_key") == 0:
		if s.count(p, "wood") >= 2 and s.count(p, "stone") >= 2:
			if not s.at_bench(p):
				move(s, p, GameSim.WORKBENCH_POS + Vector2(0, 24), dt)
			else:
				s.craft(p, 15)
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
	var hurt = nearest(sim, p, func(q): return q.state == 0 and q.hp < q.maxhp * 0.65, 4.0 * T)
	if hurt == null and p.hp < p.maxhp * 0.65:
		hurt = p
	if hurt != null and sim.use_tactical_item(p, "healing_flask", Vector2(hurt.pos)):
		return false
	if foe_ != null:
		if foe_distance < 5.0 * T and sim.use_tactical_item(p, "poison_flask", Vector2(foe_.pos)):
			return false
		if foe_distance < 2.5 * T and foe_.type != GameSim.BOSS and p.get("next_trap_at", 0.0) <= float(sim.clock) and sim.use_tactical_item(p, "vine_trap", Vector2(p.pos)):
			p.next_trap_at = float(sim.clock) + 8.0
		if p.hp < p.maxhp * 0.4:
			sim.use_tactical_item(p, "haste_tonic", Vector2(p.pos))
	elif p.role == 2 and sim.count(p, "repair_kit") > 0:
		for i in range(3):
			if sim.doors[i] < GameSim.DOOR_HP - 80 and Vector2(p.pos).distance_to(Vector2(GameSim.DOOR_POS[i])) <= 3.0 * T and sim.use_tactical_item(p, "repair_kit", Vector2(GameSim.DOOR_POS[i])):
				return true
		for tw in sim.towers:
			if tw != null and float(tw.hp) < GameSim.TOWER_HP - 80 and Vector2(p.pos).distance_to(Vector2(tw.pos)) <= 3.0 * T and sim.use_tactical_item(p, "repair_kit", Vector2(tw.pos)):
				return true
	return false
