class_name SimPlayers
extends RefCounted

# Part of GameSim (game_sim.gd); in the C# version this was src/gameplay/GameSim.Players.cs.
# Rules only: the match state lives on GameSim, passed in as `sim`.
static var ROLE_HP = [90.0, 100.0, 110.0]
# seconds of holding E over a dead teammate to use a Revival kit on them
const REVIVE_KIT_TIME: float = 3.0
const SLAM_REACTION_TIME: float = 0.7
const CHARGE_REACTION_TIME: float = 0.55
const POISON_DURATION: float = 5.0
const POISON_INTERVAL: float = 2.0
const POISON_DAMAGE: float = 5.0

static func is_poisoned(sim: GameSim, p) -> bool:
	return int(p.state) == 0 and float(p.get("poison_until", 0.0)) > float(sim.clock)

static func apply_poison(sim: GameSim, p) -> void:
	if int(p.state) != 0 or haste_immune(sim, p):
		return
	var now: float = float(sim.clock)
	var active: bool = is_poisoned(sim, p)
	p.poison_until = now + POISON_DURATION
	p.poison_dmg = maxf(1.0, roundf(SimBalance.boss_damage(sim, POISON_DAMAGE)))
	if not active:
		p.poison_next = now + POISON_INTERVAL
	if float(p.get("channel", 0.0)) > 0:
		p.channel = 0.0

static func is_slowed(sim: GameSim, p) -> bool:
	return int(p.state) == 0 and float(p.get("slow_until", 0.0)) > float(sim.clock)

static func apply_slow(sim: GameSim, p, duration: float) -> void:
	if int(p.state) != 0:
		return
	p.slow_until = maxf(float(p.get("slow_until", 0.0)), float(sim.clock) + duration)

static func clear_poison(p) -> void:
	p.poison_until = 0.0
	p.poison_next = 0.0
	p.slow_until = 0.0

static func tick_poison(sim: GameSim, p) -> void:
	if not is_poisoned(sim, p):
		return
	var now: float = float(sim.clock)
	while is_poisoned(sim, p) and now >= float(p.get("poison_next", INF)):
		p.poison_next = float(p.poison_next) + POISON_INTERVAL
		if haste_immune(sim, p): continue
		var tick_dmg: float = float(p.get("poison_dmg", POISON_DAMAGE))
		p.hp -= tick_dmg
		p.taken += tick_dmg
		if p.hp <= 0:
			down(sim, p)
			break

static func is_reacting(p) -> bool:
	return int(p.state) == 0 and p.get("hit_kind", "") != ""

static func start_hit_reaction(sim: GameSim, p, kind: String, direction: Vector2) -> void:
	if p.state != 0:
		return
	p.hit_sequence = int(p.get("hit_sequence", 0)) + 1
	p.hit_kind = kind
	p.hit_started = float(sim.clock)
	p.hit_duration = 1.5 if kind == "stun" else SimBossSkills.ROOT_TIME if kind == "root" else SimBossSkills.SHOCK_TIME if kind == "shock" else 0.45 if kind == "launch_short" else SimChainwarden.PULL_TIME if kind == "pull" else SLAM_REACTION_TIME if kind == "slam" else CHARGE_REACTION_TIME
	p.hit_direction = direction.normalized() if direction.length_squared() > 0.001 else Vector2.RIGHT
	p.hit_distance = 0.0 if kind in ["stun", "root", "shock", "pull"] else 0.45 * T if kind == "launch_short" else 0.6 * T if kind == "slam" else 2.0 * T
	p.hit_progress = 0.0
	p.move_credit = 0.0
	p.atk = false
	p.inter = false
	p.ent = false
	p.swing = 0.0
	p.activity = "hit"

static func reaction_curve(kind: String, t: float) -> float:
	# Smooth ease-in-out for chain pulls (avoids an abrupt snap on catch); ease-out for impact knockbacks.
	if kind == "pull":
		return t * t * (3.0 - 2.0 * t)
	return 1.0 - pow(1.0 - t, 2)

static func tick_hit_reaction(sim: GameSim, p) -> void:
	var progress: float = clampf((float(sim.clock) - float(p.hit_started)) / float(p.hit_duration), 0, 1)
	var before: float = reaction_curve(Cs.s(p.hit_kind), float(p.hit_progress))
	var after: float = reaction_curve(Cs.s(p.hit_kind), progress)
	var old: Vector2 = p.pos
	p.pos = SimWorld.move_actor(sim, old, old + Vector2(p.hit_direction) * float(p.hit_distance) * (after - before), 0.4 * T)
	if not p.inside and sim.phase == "night" and not SimPhases.any_breach(sim):
		p.pos = SimWorld.push_out(p.pos, 0.4 * T)
	p.hit_progress = progress
	p.activity = "hit"
	p.move_credit = 0.0
	p.atk = false
	p.inter = false
	p.ent = false
	if progress >= 1:
		p.hit_kind = ""

# constants shared with GameSim
const ARROW_SPEED = GameSim.ARROW_SPEED
const BASE_HP = GameSim.BASE_HP
const BOSS = GameSim.BOSS
const CRAFT_TIME = GameSim.CRAFT_TIME
const DOOR_HP = GameSim.DOOR_HP
const GRUNT = GameSim.GRUNT
const ROAM_CHECK = GameSim.ROAM_CHECK
const SPEED = GameSim.SPEED
const T = GameSim.T
const TOWER_HP = GameSim.TOWER_HP
const TOWER_LIGHT = GameSim.TOWER_LIGHT

# In the base (by day, or as the Engineer who went in at night) and standing at the furniture.
static func in_base_to_work(sim: GameSim, p) -> bool:
	return sim.phase in ["day", "dusk"] and SimWorld.inside_base(p.pos) or sim.phase == "night" and p.inside

static func at_bench(sim: GameSim, p) -> bool:
	return in_base_to_work(sim, p) and SimWorld.near_bench(Vector2(p.pos))

# Shared by the simulation and workbench UI; -1 means every role may craft it.
static func craft_role(recipe) -> int:
	return 1 if recipe[3] == "healing_flask" else 2 if recipe[5] else -1

static func can_craft_here(sim: GameSim, p, _idx: int) -> bool:
	return at_bench(sim, p)

# Checks every rule of MEC-10; Note() tells the player why not.
static func can_craft(sim: GameSim, p, idx: int, tell: bool = true) -> bool:
	if idx < 0 or idx >= GameSim.RECIPES.size():
		return false
	var r = GameSim.RECIPES[idx]
	var role: int = craft_role(r)
	var why = ""
	if p.state != 0 or not can_craft_here(sim, p, idx):
		why = "Move to workbench"
	elif sim.radio_builder == int(p.id):
		why = "Radio repair in progress"
	elif r[2] > sim.unlock:
		why = "%s is locked" % [r[0]]
	elif role >= 0 and int(p.role) != role:
		why = "%s only" % GameSim.ROLES[role]
	elif r[3] == "chest_key" and SimInventory.count(sim, p, "chest_key") > 0:
		why = "Already owned"
	elif r[3] == "base" and sim.phase == "night":
		why = "Day only"
	elif r[3] == "base" and sim.base_hp >= BASE_HP:
		why = "Generator full"
	elif SimInventory.kind_of(r[3]) == "armour" and GameSim.ARMOUR_ITEMS.find(r[3]) <= int(p.armour):
		why = "Already worn"
	elif SimInventory.kind_of(r[3]) == "bag" and GameSim.BAG_ITEMS.find(r[3]) <= int(p.get("bag_tier", 0)):
		why = "Already worn"
	else:
		for res in r[1]:
			if SimSupplies.craft_have(sim, p, Cs.s(res)) < r[1][res]:
				why = "Need %s" % [SimInventory.item_name(res)]
				break
	if why != "" and tell:
		note(sim, p, why)
	return why == ""

static func craft_duration(sim: GameSim, idx: int) -> Variant:
	var r = GameSim.RECIPES[idx]
	return r[4] / 20.0 if r[3] == "base" else CRAFT_TIME

static func player_craft_duration(sim: GameSim, _p, idx: int) -> float:
	return float(craft_duration(sim, idx))

# Starts the craft channel; the cost is paid when it completes (TickCraft).
static func craft(sim: GameSim, p, idx) -> void:
	if p.craft_idx >= 0 or not can_craft(sim, p, int(idx), false):
		return
	p.craft_idx = int(idx)
	p.craft_t = 0.0
	p.craft_pos = Vector2(p.pos)

static func tick_craft(sim: GameSim, p, dt) -> void:
	if p.craft_idx < 0:
		return
	if p.state != 0 or not can_craft_here(sim, p, int(p.craft_idx)) or Vector2(p.pos).distance_squared_to(p.get("craft_pos", p.pos)) > 16:
		p.craft_idx = -1
		return
	p.activity = "craft"
	p.craft_t += dt
	if p.craft_t < player_craft_duration(sim, p, int(p.craft_idx)):
		return
	var idx: int = int(p.craft_idx)
	p.craft_idx = -1
	p.craft_t = 0.0
	if can_craft(sim, p, idx, false):
		finish_craft(sim, p, idx)

static func finish_craft(sim: GameSim, p, idx: int) -> void:
	var r = GameSim.RECIPES[idx]
	for res in r[1]:
		SimInventory.take(sim, p, res, r[1][res])
	if r[3] == "base":
		sim.base_hp = minf(float(BASE_HP), float(sim.base_hp) + int(r[4]))
	else:
		SimInventory.add_item(sim, p, r[3], r[4])
	note(sim, p, "Crafted " + Cs.s(r[0]))
	SimAudio.emit(sim, "craft_done", p.pos, p.id)

# --- players ------------------------------------------------------------
static func reset_player(sim: GameSim, p) -> void:
	SimSupplies.cancel_chest_unlock(sim, p)
	p.open_chest = -1
	p.chest_use_seq = 0
	p.hp = ROLE_HP[p.role]
	p.maxhp = p.hp
	p.haste_until = 0.0
	p.bot_heal_ready_at = 0.0
	p.item_cd = 0.0
	p.repair_kit_t = 0.0
	p.area_heal_at = 0.0
	p.tactical_think_at = 0.0
	p.next_trap_at = 0.0
	# 0 standing, 1 downed, 2 dead
	p.state = 0
	p.bleed = 0.0
	SimInventory.give_starting_kit(sim, p)
	p.weapon = SimInventory.weapon_of(sim, p)
	p.armour = 0
	p.craft_idx = -1
	p.craft_t = 0.0
	p.invuln = 0.0
	p.atk_cd = 0.0
	p.swing = 0.0
	p.attack_sequence = 0
	p.attack_item = ""
	p.attack_aim = 0.0
	p.blade_combo = 0
	p.hit_kind = ""
	p.hit_sequence = 0
	clear_poison(p)
	p.channel = 0.0
	p.repair_kit_t = 0.0
	p.tower_build_t = 0.0
	p.revive_p = 0.0
	p.revive_target = null
	p.gather_acc = 0.0
	p.gathering = false
	p.gather_pos = Vector2.ZERO
	p.repair_acc = 0.0
	p.door_wood_used = 0
	p.aim = 0.0
	p.atk = false
	p.inter = false
	# result screen stats (section 2.5): kills, damage dealt, revives, damage taken
	p.kills = 0
	p.dmg = 0.0
	p.revives = 0
	p.taken = 0.0
	# Engineer inside the base at night (MEC-15)
	p.inside = false
	p.entry = 0.0
	p.entry_pos = Vector2.ZERO
	p.ent = false
	p.gather_pos = Vector2.ZERO
	p.roam_t = ROAM_CHECK
	p.note = ""
	p.note_t = 0.0
	p.bot_cd = 0.0
	p.activity = "idle"
	p.activity_target = Vector2.ZERO
	p.move_credit = SPEED * 0.1
	p.input_sequence = 0
	p.awaiting_resume_input = false
	# index of the resource node a bot is gathering
	p.bot_node = -1
	p.erase("gather_candidates")
	# spawn beside the lighthouse, left or right (behind it the sprite hides you), in front of the workbench
	# and the storage chest by the north wall
	var side: float = -1.0 if sim.rng.randf() < 0.5 else 1.0
	SimPhases.teleport(sim, p, sim.world.resolve(Vector2(side * sim.rng.randf_range(2.5, 4.0), sim.rng.randf_range(-0.6, 1.5)) * T, 0.3 * T))

# Resolve before any bleed timer ticks, independent of player iteration order.
static func revive_target_for(sim: GameSim, p) -> Variant:
	if p.state != 0 or is_reacting(p) or not p.inter or p.inside or p.atk or sim.radio_builder == int(p.id) or p.craft_idx >= 0 or p.channel > 0 or p.get("tower_build_t", 0.0) > 0 or p.get("repair_kit_t", 0.0) > 0 or p.get("unlock_chest", -1) >= 0:
		return null
	if p.get("replacement", false) and p.role != 1:
		return null
	for state in [1, 2]:
		if state == 2 and SimInventory.count(sim, p, "revive") == 0:
			continue
		for q in sim.players.values():
			if p.get("replacement", false) and p.get("revive_target") != null and q.id != p.revive_target:
				continue
			if q.id != p.id and q.state == state and q.pos.distance_to(p.pos) <= 1.5 * T and SimWorld.line_clear(sim, p.pos, q.pos):
				return q
	return null

static func tick_players(sim: GameSim, dt) -> void:
	SimSupplies.tick_chest_access(sim)
	var being_revived = {}
	for helper in sim.players.values():
		if helper.get("awaiting_resume_input", false):
			continue
		var target = revive_target_for(sim, helper)
		var target_id = null if target == null else target.id
		if helper.get("revive_target") != target_id:
			helper.revive_p = 0.0
		helper.revive_target = target_id
		if target != null and target.state == 1:
			being_revived[target.id] = true
	if sim.radio_builder != null:
		var builder = sim.players.get(sim.radio_builder, null)
		if builder == null or builder.state != 0 or builder.atk or builder.channel > 0 or builder.craft_idx >= 0 or builder.get("tower_build_t", 0.0) > 0 or builder.get("repair_kit_t", 0.0) > 0 or not SimSupplies.at_radio(sim, builder) or sim.phase != "day" or Vector2(builder.pos).distance_squared_to(sim.radio_build_pos) > 16 or float(builder.taken) != sim.radio_build_damage:
			SimSupplies.cancel_radio_build(sim)
			if builder != null:
				builder.inter = false
	for p in sim.players.values():
		p.activity = "idle"
		p.move_credit = minf(SimTacticalItems.player_speed(sim, p) * 0.2, p.move_credit + SimTacticalItems.player_speed(sim, p) * dt)
		p.invuln -= dt
		p.atk_cd -= dt
		p.swing -= dt
		p.note_t -= dt
		p.weapon = SimInventory.weapon_of(sim, p)
		SimInventory.wear_armour(sim, p)
		if p.state == 1:
			if not being_revived.has(p.id):
				p.bleed -= dt
			if p.bleed <= 0:
				p.state = 2
				say(sim, "%s died" % [p.name])
		if p.state != 0:
			SimConstruction.tick_tower_construction(sim, p, 0)
			continue
		tick_poison(sim, p)
		if p.state != 0:
			SimConstruction.tick_tower_construction(sim, p, 0)
			continue
		if is_reacting(p):
			tick_hit_reaction(sim, p)
			continue
		if sim.radio_builder == int(p.id):
			SimSupplies.try_build_radio(sim, p, float(dt))
			continue
		if p.channel > 0:
			p.activity = "heal"
			if p.atk or is_poisoned(sim, p):
				# attacking or being poisoned cancels the bandage and keeps it
				p.channel = 0.0
			else:
				p.channel -= dt
				if p.channel <= 0 and SimInventory.take(sim, p, "bandage", 1):
					p.hp = minf(p.maxhp, p.hp + 30.0 * (1.5 if p.role == 1 else 1.0))
		if p.get("awaiting_resume_input", false):
			continue
		if SimConstruction.tick_tower_construction(sim, p, float(dt)):
			continue
		if SimTacticalItems.tick_field_repair(sim, p, float(dt)):
			continue
		tick_entry(sim, p, dt)
		tick_craft(sim, p, dt)
		if p.inside and not SimWorld.inside_base(p.pos):
			p.inside = false
		if p.inside:
			p.revive_p = 0.0
			p.gathering = false
			p.gather_acc = 0.0
			if p.inter and p.role == 2 and Vector2(p.pos).length() <= 2.4 * T and float(sim.base_hp) < float(BASE_HP):
				if SimInventory.count(sim, p, "repair_kit") > 0:
					SimTacticalItems.use_tactical_item(sim, p, "repair_kit", Vector2.ZERO)
				else:
					note(sim, p, "Need repair kit")
				p.inter = false
			continue
		if p.atk or p.channel > 0 or p.craft_idx >= 0:
			p.gathering = false
			p.gather_acc = 0.0
		if p.atk and p.atk_cd <= 0:
			attack(sim, p)
		if p.inter:
			interact(sim, p, dt)
		else:
			p.revive_p = 0.0
			if p.get("gathering", false):
				tick_gather(sim, p, dt)
			else:
				p.gather_acc = 0.0

static func tick_entry(sim: GameSim, p, dt) -> void:
	var door = -1
	if p.ent and p.role == 2 and sim.phase == "night":
		for i in 3:
			if sim.doors[i] > 0 and p.pos.distance_to(GameSim.DOOR_POS[i]) <= 2.0 * T:
				door = i
	if door < 0 or p.entry > 0 and p.pos.distance_to(p.entry_pos) > 4.0:
		p.entry = 0.0
		return
	if p.entry == 0.0:
		p.entry_pos = p.pos
	p.entry += dt
	if p.entry < 2.0:
		return
	p.entry = 0.0
	p.inside = not p.inside
	SimAudio.emit(sim, "entry", GameSim.DOOR_POS[door], p.id)
	if p.inside:
		SimPhases.teleport(sim, p, GameSim.DOOR_POS[door] - GameSim.DOOR_DIR[door] * 1.2 * T)
		note(sim, p, "Inside the base")
	else:
		SimPhases.teleport(sim, p, GameSim.DOOR_POS[door] + GameSim.DOOR_DIR[door] * T)
		p.invuln = 0.5

# All weapon paths share the faster cadence; the Scout retains its 25% bonus.
static func attack_interval(weapon: String, role: int) -> float:
	return 1.0 / (float(GameSim.WEAPON_STATS[weapon][1]) * GameSim.WEAPON_ATTACK_SPEED * (1.25 if role == 0 else 1.0))

# Animation identity survives consuming the last arrow or changing the selected slot mid-swing.
static func begin_attack_pose(p, item: String, duration: float) -> void:
	p.swing = duration
	p.attack_sequence = int(p.get("attack_sequence", 0)) + 1
	p.attack_item = item
	p.attack_aim = float(p.aim)

static func _knockback_enemy(sim: GameSim, e, dir: Vector2, dist: float) -> void:
	if e.hp <= 0 or int(e.type) == BOSS:
		return
	var push: Vector2 = dir.normalized() if dir.length_squared() > 0.001 else Vector2.RIGHT
	var start: Vector2 = Vector2(e.pos)
	var next: Vector2 = SimWorld.move_actor(sim, start, start + push * dist, float(e.r))
	var open_doors = sim.doors.map(func(d): return sim.phase != "night" or d <= 0)
	next = SimWorld.collide(next, float(e.r), open_doors)
	if IslandMap.on_land(next, float(e.r)):
		e.pos = next

# MEC-02 / MEC-03: melee weapons have distinct arcs and perks; crafted bows fire loaded explosive arrows first, then normal arrows.
static func attack(sim: GameSim, p) -> void:
	var selected = SimTacticalItems.selected_item(sim, p)
	if SimTacticalItems.is_tactical_use(selected):
		return
	if selected == "explosive_arrow":
		note(sim, p, "Drag onto Bow to load")
		p.atk_cd = 0.5
		return
	var w = p.weapon
	if w == "long_spear":
		SimTacticalItems.attack_long_spear(sim, p)
		return
	var st = GameSim.WEAPON_STATS[w]
	var ammo_kind: String = "arrow"
	if st[4] or (w == "starter_bow" and SimInventory.bow_uses_explosive(p.inv[int(p.sel)])):
		ammo_kind = SimInventory.consume_bow_ammo(p)
		if ammo_kind == "":
			note(sim, p, "No arrows")
			SimAudio.emit(sim, "empty_bow", p.pos, p.id)
			p.atk_cd = 0.5
			return
	p.atk_cd = attack_interval(w, int(p.role))
	var pose_item: String = "explosive_arrow" if (st[3] and ammo_kind == "explosive_arrow") else Cs.s(w)
	begin_attack_pose(p, pose_item, GameSim.WEAPON_SWING_TIME)
	SimAudio.emit(sim, "bow" if st[3] else "attack_" + str(w), p.pos, p.id)
	var dir = Vector2.from_angle(p.aim)
	if st[3]:
		if ammo_kind == "explosive_arrow":
			sim.arrows.append({"pos": p.pos + dir * (0.4 * T), "vel": dir * ARROW_SPEED * T, "dmg": SimTacticalItems.EXPLOSIVE_ARROW_DAMAGE, "left": st[2] * T - 0.4 * T, "owner": p.id, "explosive": true})
		else:
			sim.arrows.append({"pos": p.pos + dir * (0.4 * T), "vel": dir * ARROW_SPEED * T, "dmg": st[0], "left": st[2] * T - 0.4 * T, "owner": p.id})
		return
	var reach: float = float(st[2] * T)
	var min_dot: float = cos(PI / 3.0) if w == "stun_maul" else cos(deg_to_rad(55.0)) if w == "titanium_blade" else cos(PI / 4.0)
	var dmg: float = float(st[0])
	if w == "titanium_blade":
		var combo: int = int(p.get("blade_combo", 0)) + 1
		if combo >= 3:
			combo = 0
			dmg = roundf(dmg * SimTacticalItems.TITANIUM_BLADE_CRIT_MUL)
		p.blade_combo = combo
	for e in sim.enemies:
		var d: Vector2 = Vector2(e.pos - p.pos)
		if d.length() <= reach + e.r and (d.length() < 0.5 * T or dir.dot(d.normalized()) >= min_dot) and SimWorld.line_clear(sim, p.pos, e.pos):
			hit(sim, e, dmg, p)
			if w == "stun_maul":
				if e.type == BOSS:
					e.slow_until = maxf(float(e.get("slow_until", 0.0)), float(sim.clock) + SimTacticalItems.STUN_MAUL_BOSS_SLOW)
				else:
					e.stun_until = maxf(float(e.get("stun_until", 0.0)), float(sim.clock) + SimTacticalItems.STUN_MAUL_STUN)
					_knockback_enemy(sim, e, d if d.length_squared() > 1.0 else dir, 0.55 * T)
			elif w == "hammer":
				_knockback_enemy(sim, e, d if d.length_squared() > 1.0 else dir, 0.75 * T)
	sim.enemies = sim.enemies.filter(func(e): return e.hp > 0)

# Arrows fly toward the cursor, hit the first enemy on their way and stop at walls or at their range.
static func tick_arrows(sim: GameSim, dt) -> void:
	for a in sim.arrows:
		var start: Vector2 = Vector2(a.pos)
		var step: float = minf(a.vel.length() * dt, a.left)
		var end_: Vector2 = start + a.vel.normalized() * step
		var first = SimWorld.obstacle_hit(sim, start, end_, 2.0)
		var victim = null
		for e in sim.enemies:
			if not SimBosses.hittable(sim, e):
				continue
			var h = WorldGeometry.circle_hit(start, end_, e.pos, e.r + 2.0)
			if h < first:
				first = h
				victim = e
		a.left -= step
		a.pos = start.lerp(end_, first) if first < INF else end_
		if first == INF and a.left <= 0 and a.get("explosive", false):
			SimTacticalItems.explode_arrow(sim, a)
		if first < INF:
			a.left = 0.0
			SimAudio.emit(sim, "arrow_hit", a.pos, a.owner)
			var owner = sim.players.get(a.owner)
			if a.get("explosive", false):
				SimTacticalItems.explode_arrow(sim, a)
			elif victim != null and owner != null:
				hit(sim, victim, a.dmg, owner)
	sim.arrows = sim.arrows.filter(func(a): return a.left > 0)
	sim.enemies = sim.enemies.filter(func(e): return e.hp > 0)

# FML-09: threat is the damage a player dealt to this enemy in the last 5 s.
static func threat(sim: GameSim, e, pid) -> float:
	var sum: float = 0.0
	for h in e.hits:
		if h[1] == pid and sim.clock - h[0] <= 5.0:
			sum += float(h[2])
	return sum

# Chase the top threat; switch only when a newcomer's threat beats the current target's by 20%.
static func retarget(sim: GameSim, e) -> void:
	if e.type == BOSS:
		return # Boss hunting uses proximity, independently of damage threat.
	e.hits = e.hits.filter(func(h): return sim.clock - h[0] <= 5.0)
	var cur: float = threat(sim, e, e.target)
	for h in e.hits:
		var pid = h[1]
		var q = sim.players.get(pid)
		if q != null and q.state == 0 and threat(sim, e, pid) > 1.2 * cur:
			e.target = pid
			cur = threat(sim, e, pid)

static func hit(sim: GameSim, e, dmg, p) -> void:
	if e.hp <= 0 or not SimBosses.hittable(sim, e):
		return
	dmg = SimBosses.boss_damage_taken(sim, e, dmg, p.pos)
	e.hp -= dmg
	e.nodmg = 0.0
	p.dmg += dmg
	SimBosses.boss_on_hit(sim, e)
	# Grunts retaliate by damage threat; bosses choose the nearest player in their own AI.
	if e.type == GRUNT and (e.state <= 1 or e.state == 4):
		var was_hunting: bool = sim.phase == "night" and not e.has("home") and e.get("hunting", false)
		e.hits.append([sim.clock, p.id, dmg])
		if e.state == 0 or e.state == 4 or was_hunting:
			if was_hunting:
				e.erase("hunting")
			e.state = 1
			e.anchor = e.pos
			e.target = p.id
		else:
			retarget(sim, e)
	if e.hp <= 0:
		SimDrops.drop(sim, e)
		p.kills += 1
		if e.type == BOSS:
			sim.boss_dead = true

static func nearest_gather_node(sim: GameSim, p):
	var best = null
	var best_d: float = 1.5 * T
	for nd in sim.nodes:
		if p.get("replacement", false) and (sim.phase != "day" or not Bots.can_gather(sim, p, nd)):
			continue
		if nd.amount > 0:
			var dist: float = nd.pos.distance_to(p.pos)
			if dist <= best_d and SimWorld.line_clear(sim, p.pos, nd.pos, nd.pos):
				best_d = dist
				best = nd
	return best

static func try_engineer_repair_interact(sim: GameSim, p) -> bool:
	if p.role != 2:
		return false
	if SimWorld.inside_base(p.pos):
		if Vector2(p.pos).length() <= 2.4 * T and float(sim.base_hp) < float(BASE_HP):
			if SimInventory.count(sim, p, "repair_kit") > 0:
				SimTacticalItems.use_tactical_item(sim, p, "repair_kit", Vector2.ZERO)
			else:
				note(sim, p, "Need repair kit")
			p.inter = false
			return true
		return false
	for i in 3:
		var dp: Vector2 = Vector2(GameSim.DOOR_POS[i])
		if p.pos.distance_to(dp) <= 1.5 * T:
			var cap: float = SimTacticalItems.field_door_cap(sim, i)
			if cap <= float(sim.doors[i]):
				return false
			if SimInventory.count(sim, p, "repair_kit") > 0:
				SimTacticalItems.use_tactical_item(sim, p, "repair_kit", dp)
			else:
				note(sim, p, "Need repair kit")
			p.inter = false
			return true
	for tw in sim.towers:
		if tw != null and p.pos.distance_to(tw.pos) <= 1.5 * T:
			var tcap: float = SimTacticalItems.field_tower_cap(sim, tw)
			if tcap <= float(tw.hp):
				return false
			if SimInventory.count(sim, p, "repair_kit") > 0:
				SimTacticalItems.use_tactical_item(sim, p, "repair_kit", Vector2(tw.pos))
			else:
				note(sim, p, "Need repair kit")
			p.inter = false
			return true
	return false

# Continues farming a nearby resource node after a single E tap, as long as the player stands still.
static func gather_multiplier(weapon: String) -> float:
	match weapon:
		"hammer": return 1.35
		"stone_spear": return 1.5
		"long_spear": return 1.8
		"titanium_blade", "stun_maul": return 2.25
	return 1.0

static func tick_gather(sim: GameSim, p, dt: float) -> void:
	if p.state != 0 or p.inside or p.atk or p.channel > 0 or p.craft_idx >= 0 or p.get("tower_build_t", 0.0) > 0 or p.get("repair_kit_t", 0.0) > 0:
		p.gathering = false
		p.gather_acc = 0.0
		return
	if Vector2(p.pos).distance_to(Vector2(p.get("gather_pos", p.pos))) > 2.0:
		p.gathering = false
		p.gather_acc = 0.0
		return
	var nd = nearest_gather_node(sim, p)
	if nd == null:
		p.gathering = false
		p.gather_acc = 0.0
		return
	if SimInventory.room(sim, p, GameSim.RES[nd.type]) <= 0:
		note(sim, p, "Bag full")
		p.gathering = false
		p.gather_acc = 0.0
		return
	p.activity = "gather"
	p.activity_target = nd.pos
	p.gather_acc += 0.35 * gather_multiplier(SimInventory.weapon_of(sim, p)) * dt
	if p.gather_acc >= 1.0:
		p.gather_acc = fmod(p.gather_acc, 1.0)
		sim.set_node_amount(nd, int(nd.amount) - 1)
		SimInventory.add_to_player(p.inv, GameSim.RES[nd.type], 1)
		if nd.amount <= 0 or SimInventory.room(sim, p, GameSim.RES[nd.type]) <= 0:
			if nd.amount > 0:
				note(sim, p, "Bag full")
			p.gathering = false

# Single-tap E handler: starts standing-still farming (no need to hold E).
# Priority when both chest and farmable node are in reach: locked chest WITH key > farm > other chest.
static func interact_tap(sim: GameSim, p) -> void:
	if p.state != 0:
		return
	if p.inside:
		try_engineer_repair_interact(sim, p)
		return
	if revive_target_for(sim, p) != null:
		return
	if not p.get("replacement", false) and SimSupplies.has_locked_chest_with_key(sim, p):
		p.gathering = false
		p.gather_acc = 0.0
		return
	if try_engineer_repair_interact(sim, p):
		p.gathering = false
		p.gather_acc = 0.0
		return
	var nd = nearest_gather_node(sim, p)
	if nd != null:
		SimSupplies.cancel_chest_unlock(sim, p)
		if SimInventory.room(sim, p, GameSim.RES[nd.type]) <= 0:
			note(sim, p, "Bag full")
			p.gathering = false
			p.gather_acc = 0.0
			return
		if not p.get("gathering", false) or Vector2(p.pos).distance_to(Vector2(p.get("gather_pos", p.pos))) > 2.0:
			p.gathering = true
			p.gather_pos = Vector2(p.pos)
			p.gather_acc = 0.0
		return
	if not p.get("replacement", false):
		SimSupplies.try_loot_chest(sim, p, 0.0)

static func interact(sim: GameSim, p, dt) -> void:
	var revive_target = revive_target_for(sim, p)
	for q in sim.players.values():
		if q == revive_target and q.state == 1:
			p.gathering = false
			p.gather_acc = 0.0
			p.activity = "revive"
			p.activity_target = q.pos
			p.revive_p += dt / (10.0 if p.role == 1 else 20.0)
			sim.rescue_progress.emit(p.id, q.id, p.revive_p)
			if p.revive_p >= 1.0:
				p.revive_p = 0.0
				q.state = 0
				q.hp = 0.3 * q.maxhp
				q.invuln = 1.0
				clear_poison(q)
				p.revives += 1
				say(sim, "%s revived %s" % [p.name, q.name])
			return
	# a Revival kit is carried to a dead teammate's body and used there: hold E for REVIVE_KIT_TIME
	if SimInventory.count(sim, p, "revive") > 0:
		for q in sim.players.values():
			if q == revive_target and q.state == 2:
				p.gathering = false
				p.gather_acc = 0.0
				p.activity = "revive"
				p.activity_target = q.pos
				p.revive_p += dt / REVIVE_KIT_TIME
				sim.rescue_progress.emit(p.id, q.id, p.revive_p)
				if p.revive_p >= 1.0 and SimInventory.take(sim, p, "revive", 1):
					# MEC-07: back where they fell, with 50% HP
					p.revive_p = 0.0
					q.state = 0
					q.hp = q.maxhp * 0.5
					q.invuln = 1.0
					clear_poison(q)
					p.revives += 1
					say(sim, "%s is back" % [q.name])
				return
	p.revive_p = 0.0
	# Priority: locked chest WITH key comes first; in all other cases near a resource node, farm takes priority.
	if not p.get("replacement", false) and SimSupplies.has_locked_chest_with_key(sim, p):
		p.gathering = false
		p.gather_acc = 0.0
		if SimSupplies.try_loot_chest(sim, p, float(dt)):
			return
	# Repairs require a crafted Repair kit (+100 HP per kit for doors, towers, or base generator; wood cannot repair).
	if try_engineer_repair_interact(sim, p):
		p.gathering = false
		p.gather_acc = 0.0
		return
	var nd = nearest_gather_node(sim, p)
	if nd != null:
		SimSupplies.cancel_chest_unlock(sim, p)
		if not p.get("gathering", false):
			p.gathering = true
			p.gather_pos = Vector2(p.pos)
		tick_gather(sim, p, float(dt))
		return
	# No farmable node in reach: open an already-unlocked chest or report missing chest key.
	if not p.get("replacement", false) and SimSupplies.try_loot_chest(sim, p, float(dt)):
		return
	# nothing in reach
	p.gathering = false
	p.gather_acc = 0.0

static func hurt(sim: GameSim, p, dmg) -> void:
	# An Engineer inside the base can be hit too, but only enemies that broke in can reach them.
	if p.state != 0 or p.invuln > 0 or haste_immune(sim, p):
		return
	p.entry = 0.0
	# FML-06: armour reduces the hit, never below 1 damage; BAL-13: 1 s invulnerability
	var taken: float = maxf(1.0, roundf(dmg * (1.0 - minf(0.6, GameSim.ARMOUR[p.armour]))))
	p.hp -= taken
	p.taken += taken
	p.invuln = 1.0
	if p.hp <= 0:
		down(sim, p)
	else:
		cancel_actions(sim, p)

static func cancel_actions(sim: GameSim, p) -> void:
	p.channel = 0.0
	p.repair_kit_t = 0.0
	p.tower_build_t = 0.0
	p.revive_p = 0.0
	p.revive_target = null
	p.gather_acc = 0.0
	p.gathering = false
	p.gather_pos = Vector2.ZERO
	p.craft_idx = -1
	if sim.radio_builder == int(p.id):
		SimSupplies.cancel_radio_build(sim)
	SimSupplies.cancel_chest_unlock(sim, p)

static func down(sim: GameSim, p) -> void:
	cancel_actions(sim, p)
	p.hit_kind = ""
	clear_poison(p)
	p.hp = 0.0
	p.state = 1
	p.bleed = 30.0
	say(sim, "%s is down" % [p.name])

static func say(sim: GameSim, s) -> void:
	sim.msg = s
	sim.msg_t = 6.0

static func note(sim: GameSim, p, s) -> void:
	p.note = s
	p.note_t = 3.0

static func haste_immune(sim: GameSim, p) -> bool:
	return float(p.get("haste_until", 0.0)) > float(sim.clock)
