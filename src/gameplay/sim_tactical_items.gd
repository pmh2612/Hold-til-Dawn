class_name SimTacticalItems
extends RefCounted

# Part of GameSim (game_sim.gd); in the C# version this was src/gameplay/GameSim.TacticalItems.cs.
# Rules only: the match state lives on GameSim, passed in as `sim`.
const MAX_VINE_TRAPS: int = 12
const EXPLOSIVE_ARROW_DAMAGE: float = 50.0
const EXPLOSIVE_ARROW_RADIUS: float = 2.0
const EXPLOSIVE_ARROW_SLOW: float = 1.5
const HASTE_DURATION: float = 30.0
const VINE_TRAP_TRIGGER_PAD: float = 22.0
const VINE_TRAP_RADIUS: float = 1.8
const VINE_TRAP_DAMAGE: float = 35.0
const VINE_TRAP_BOSS_DAMAGE: float = 50.0
const VINE_TRAP_ROOT: float = 4.0
const VINE_TRAP_BOSS_SLOW: float = 3.5
const POISON_DURATION: float = 7.0
const POISON_RADIUS: float = 2.4
const POISON_PULSE_DAMAGE: float = 18.0
const POISON_SLOW: float = 1.25
const POISON_SPEED_MUL: float = 0.5
const LONG_SPEAR_TARGETS: int = 4
const STUN_MAUL_STUN: float = 1.5
const STUN_MAUL_BOSS_SLOW: float = 2.0
const TITANIUM_BLADE_CRIT_MUL: float = 1.6
const HEAL_DURATION: float = 5.0
const HEAL_RADIUS: float = 1.8 * T
const BOT_HEAL_GAP: float = HEAL_DURATION

# constants shared with GameSim
const ARROW_SPEED = GameSim.ARROW_SPEED
const BOSS = GameSim.BOSS
const DOOR_HP = GameSim.DOOR_HP
const MAX_TACTICAL_AREAS = GameSim.MAX_TACTICAL_AREAS
const SPEED = GameSim.SPEED
const T = GameSim.T
const TOWER_HP = GameSim.TOWER_HP
const TOWER_LIGHT = GameSim.TOWER_LIGHT

static func is_tactical_use(id) -> bool:
	return id == "vine_trap" or id == "poison_flask" or id == "healing_flask" or id == "haste_tonic" or id == "repair_kit"

static func tactical_description(id) -> Variant:
	if id == "explosive_arrow":
		return ["Blast %d DMG | Radius %.1f | Slow %.1fs" % [int(EXPLOSIVE_ARROW_DAMAGE), EXPLOSIVE_ARROW_RADIUS, EXPLOSIVE_ARROW_SLOW], "Drag onto any Bow to load | RMB: switch"]
	if id == "long_spear":
		return ["DMG %d | Reach %.1f | Pierces %d foes" % [int(GameSim.WEAPON_STATS["long_spear"][0]), float(GameSim.WEAPON_STATS["long_spear"][2]), LONG_SPEAR_TARGETS], "Line thrust — excels holding choke points"]
	if id == "stun_maul":
		return ["DMG %d | Wide 120° slam + Knockback" % int(GameSim.WEAPON_STATS["stun_maul"][0]), "Stuns %.1fs | Slows Boss %.1fs" % [STUN_MAUL_STUN, STUN_MAUL_BOSS_SLOW]]
	if id == "titanium_blade":
		return ["DMG %d | Fast 110° arc | Highest DPS" % int(GameSim.WEAPON_STATS["titanium_blade"][0]), "Every 3rd swing crits for x%.1f DMG" % TITANIUM_BLADE_CRIT_MUL]
	if id == "stone_spear":
		return ["DMG %d | Fast 1.8-tile sweep" % int(GameSim.WEAPON_STATS["stone_spear"][0]), "Reliable Day-1 melee upgrade"]
	if id == "hammer":
		return ["DMG %d | Knockback foes 0.75 tiles" % int(GameSim.WEAPON_STATS["hammer"][0]), "Engineer tool: builds defence towers"]
	if id == "vine_trap":
		return ["%d AoE DMG | Roots group %.1fs" % [int(VINE_TRAP_DAMAGE), VINE_TRAP_ROOT], "%d DMG + %.1fs slow vs Boss" % [int(VINE_TRAP_BOSS_DAMAGE), VINE_TRAP_BOSS_SLOW]]
	if id == "poison_flask":
		return ["%d DMG/s | Speed -50%%" % int(POISON_PULSE_DAMAGE * 2.0), "Toxic cloud | %ds" % int(POISON_DURATION)]
	return ["+8 HP/s | 5s", "{interact}: aim | LMB: throw"] if id == "healing_flask" else ["Speed +20%% | Immune %ds" % int(HASTE_DURATION)] if id == "haste_tonic" else ["Hold {interact} 2s: unlock", "Reusable"] if id == "chest_key" else ["+100 HP: base / door / tower", "Engineer only | 3s channel"] if id == "repair_kit" else []

static func player_speed(sim: GameSim, p) -> float:
	var speed: float = float(SPEED) * (1.2 if int(p.role) == 0 else 1.0) * (1.2 if p.get("haste_until", 0.0) > float(sim.clock) else 1.0)
	if SimPlayers.is_slowed(sim, p):
		speed *= 0.7
	return speed

static func reset_tactical_items(sim: GameSim) -> void:
	sim.tactical_areas.clear()
	sim.vine_traps.clear()
	sim.next_trap_check = 0
	for p in sim.players.values():
		p.repair_kit_t = 0.0
		p.haste_until = 0.0
		SimPlayers.clear_poison(p)

static func selected_item(sim: GameSim, p) -> Variant:
	var s = p.inv[int(p.sel)]
	return "" if s == null else Cs.s(s[0])

static func use_selected_item(sim: GameSim, p, aim_point: Vector2) -> void:
	use_tactical_item(sim, p, selected_item(sim, p), aim_point)

static func bot_ally_needs_heal(sim: GameSim, ally) -> bool:
	if int(ally.state) != 0 or ally.hp >= ally.maxhp * 0.7 or SimPlayers.is_poisoned(sim, ally): return false
	for area in sim.tactical_areas:
		if area.kind == "heal" and float(area.until) > float(sim.clock) and Vector2(area.pos).distance_squared_to(ally.pos) <= HEAL_RADIUS * HEAL_RADIUS and SimWorld.line_clear(sim, area.pos, ally.pos):
			return false
	return true

static func bot_can_throw_heal(sim: GameSim, p, at: Vector2) -> bool:
	if float(p.get("bot_heal_ready_at", 0.0)) > float(sim.clock): return false
	for ally in sim.players.values():
		if Vector2(ally.pos).distance_squared_to(at) <= HEAL_RADIUS * HEAL_RADIUS and bot_ally_needs_heal(sim, ally) and SimWorld.line_clear(sim, at, ally.pos):
			return true
	return false

static func use_tactical_item(sim: GameSim, p, id, aim_point: Vector2) -> bool:
	if id == "explosive_arrow":
		SimPlayers.note(sim, p, "Drag onto Bow to load")
		return false
	var allow_inside: bool = id == "repair_kit"
	if not is_tactical_use(id) or not aim_point.is_finite() or not sim.phase in ["day", "dusk", "night"] or int(p.state) != 0 or (p.inside and not allow_inside) or int(p.craft_idx) >= 0 or float(p.channel) > 0 or SimInventory.count(sim, p, id) <= 0 or p.get("item_cd", 0.0) > float(sim.clock) or p.get("repair_kit_t", 0.0) > 0:
		return false
	var pos: Vector2 = Vector2(p.pos)
	var at: Vector2 = pos + (aim_point - pos).limit_length((2.5 if id == "vine_trap" else 5.5) * T)
	var now: float = float(sim.clock)
	if id == "haste_tonic":
		if p.get("haste_until", 0.0) > now:
			SimPlayers.note(sim, p, "Already active")
			return false
		p.haste_until = now + HASTE_DURATION
	elif id == "repair_kit":
		return begin_field_repair(sim, p, aim_point)
	else:
		if not SimWorld.line_clear(sim, pos, at) or not IslandMap.on_land(at, 8.0) or id == "vine_trap" and Vector2(sim.world.resolve_fast(at, 8.0)).distance_to(at) > 1.0:
			SimPlayers.note(sim, p, "Blocked")
			return false
		if id == "vine_trap":
			var own: int = 0
			for trap in sim.vine_traps:
				if trap.owner == p.id:
					own += 1
			if own >= 3 or sim.vine_traps.size() >= MAX_VINE_TRAPS:
				SimPlayers.note(sim, p, "Trap limit")
				return false
			sim.vine_traps.append({"pos": at, "owner": p.id, "until": now + 120.0})
		else:
			if sim.tactical_areas.size() >= MAX_TACTICAL_AREAS:
				SimPlayers.note(sim, p, "Wait")
				return false
			var is_poison: bool = id == "poison_flask"
			if not is_poison and p.get("bot", false) and not bot_can_throw_heal(sim, p, at): return false
			sim.tactical_areas.append({"pos": at, "owner": p.id, "kind": "poison" if is_poison else "heal", "until": now + (POISON_DURATION if is_poison else HEAL_DURATION), "next": now + 0.5})
			if not is_poison and p.get("bot", false): p.bot_heal_ready_at = now + BOT_HEAL_GAP
	SimInventory.take(sim, p, id, 1)
	if id in ["poison_flask", "healing_flask"]:
		SimAudio.emit(sim, "flask", pos, p.id)
	p.item_cd = now + 0.6
	# the throw / drink plays as a short swing of the character
	SimPlayers.begin_attack_pose(p, Cs.s(id), 0.25)
	SimPlayers.note(sim, p, "Used " + SimInventory.item_name(id))
	return true

static func tick_tactical_items(sim: GameSim) -> void:
	var now: float = float(sim.clock)
	var trap_triggered: bool = false
	if now >= sim.next_trap_check:
		sim.next_trap_check = now + 0.25
		for i in range(sim.vine_traps.size() - 1, -1, -1):
			var trap = sim.vine_traps[i]
			if float(trap.until) <= now:
				sim.vine_traps.remove_at(i)
				continue
			var tripped: bool = false
			for e in sim.enemies:
				if e.hp <= 0 or not SimBosses.hittable(sim, e) or float(e.get("root_until", 0.0)) > now or float(e.get("trap_hit_at", -1.0)) >= now or Vector2(e.pos).distance_to(Vector2(trap.pos)) > float(e.r) + VINE_TRAP_TRIGGER_PAD:
					continue
				tripped = true
				break
			if not tripped:
				continue
			trap_triggered = true
			var owner = sim.players.get(trap.owner)
			var snare_r: float = VINE_TRAP_RADIUS * T
			for e in sim.enemies:
				if e.hp <= 0 or not SimBosses.hittable(sim, e) or Vector2(e.pos).distance_to(Vector2(trap.pos)) > snare_r + float(e.r):
					continue
				e.trap_hit_at = now
				if int(e.type) == BOSS:
					e.slow_until = maxf(e.get("slow_until", 0.0), now + VINE_TRAP_BOSS_SLOW)
					if owner != null:
						SimPlayers.hit(sim, e, VINE_TRAP_BOSS_DAMAGE, owner)
				else:
					e.stun_until = maxf(e.get("stun_until", 0.0), now + VINE_TRAP_ROOT)
					e.root_until = maxf(e.get("root_until", 0.0), now + VINE_TRAP_ROOT)
					if owner != null:
						SimPlayers.hit(sim, e, VINE_TRAP_DAMAGE, owner)
			sim.vine_traps.remove_at(i)
	# Each actor receives a given area effect once per half-second, even where areas overlap.
	if sim.tactical_areas.size() == 0:
		if trap_triggered:
			sim.enemies = sim.enemies.filter(func(e): return e.hp > 0)
		return
	sim.poisoned.clear()
	sim.healed.clear()
	for i in range(sim.tactical_areas.size() - 1, -1, -1):
		var area = sim.tactical_areas[i]
		var until: float = float(area.until)
		var next: float = float(area.next)
		if now >= next and next <= until and now <= until + 0.01:
			area.next = now + 0.5
			var owner = sim.players.get(area.owner)
			if Cs.s(area.kind) == "poison" and owner != null:
				for e in sim.enemies:
					if e.hp > 0 and SimBosses.hittable(sim, e) and e.get("area_poison_at", 0.0) <= now and Vector2(e.pos).distance_to(Vector2(area.pos)) <= POISON_RADIUS * T + float(e.r) and SimWorld.line_clear(sim, area.pos, e.pos) and Cs.set_add(sim.poisoned, int(e.id)):
						e.area_poison_at = now + 0.5
						e.slow_until = maxf(float(e.get("slow_until", 0.0)), now + POISON_SLOW)
						e.poison_slow_until = maxf(float(e.get("poison_slow_until", 0.0)), now + POISON_SLOW)
						SimPlayers.hit(sim, e, POISON_PULSE_DAMAGE, owner)
			elif Cs.s(area.kind) == "heal":
				for q in sim.players.values():
					if int(q.state) == 0 and not SimPlayers.is_poisoned(sim, q) and q.get("area_heal_at", 0.0) <= now and Vector2(q.pos).distance_to(Vector2(area.pos)) <= HEAL_RADIUS and SimWorld.line_clear(sim, area.pos, q.pos) and Cs.set_add(sim.healed, int(q.id)):
						q.area_heal_at = now + 0.5
						q.hp = minf(float(q.maxhp), float(q.hp) + 4.0)
		if now >= until:
			sim.tactical_areas.remove_at(i)
	# Hit() owns drops, boss progression, threat and player statistics.
	sim.enemies = sim.enemies.filter(func(e): return e.hp > 0)

static func explode_arrow(sim: GameSim, arrow) -> void:
	var at: Vector2 = Vector2(arrow.pos)
	var owner = sim.players.get(arrow.owner)
	var now: float = float(sim.clock)
	if owner != null:
		for e in sim.enemies:
			if e.hp > 0 and SimBosses.hittable(sim, e) and Vector2(e.pos).distance_to(at) <= EXPLOSIVE_ARROW_RADIUS * T + float(e.r) and SimWorld.line_clear(sim, at, e.pos):
				e.slow_until = maxf(float(e.get("slow_until", 0.0)), now + EXPLOSIVE_ARROW_SLOW)
				SimPlayers.hit(sim, e, EXPLOSIVE_ARROW_DAMAGE, owner)
	if sim.tactical_areas.size() < MAX_TACTICAL_AREAS:
		sim.tactical_areas.append({"pos": at, "owner": arrow.owner, "kind": "blast", "until": now + 0.3, "next": INF})

static func tactical_snapshot(sim: GameSim) -> Variant:
	var out = []
	# [kind, pos, seconds left, owner]
	for a in sim.tactical_areas:
		out.append([a.kind, a.pos, maxf(0.0, float(a.until) - float(sim.clock)), a.owner])
	for a in sim.vine_traps:
		out.append(["trap", a.pos, maxf(0.0, float(a.until) - float(sim.clock)), a.owner])
	return out

static func attack_long_spear(sim: GameSim, p) -> void:
	var pos: Vector2 = Vector2(p.pos)
	var dir: Vector2 = Vector2.from_angle(float(p.aim))
	var spear_reach: float = float(GameSim.WEAPON_STATS["long_spear"][2]) * T
	var hits = []
	for e in sim.enemies:
		var delta: Vector2 = Vector2(e.pos) - pos
		var along: float = delta.dot(dir)
		var side: float = absf(delta.cross(dir))
		if SimBosses.hittable(sim, e) and along >= 0 and along <= spear_reach + float(e.r) and side <= 12.0 + float(e.r) and SimWorld.line_clear(sim, pos, e.pos):
			hits.append([along, e])
	Cs.sort_cmp(hits, func(a, b): return Cs.compare(a[0], b[0]))
	var spear_dmg: float = float(GameSim.WEAPON_STATS["long_spear"][0])
	for i in range(mini(LONG_SPEAR_TARGETS, hits.size())):
		SimPlayers.hit(sim, hits[i][1], spear_dmg, p)
	p.atk_cd = SimPlayers.attack_interval("long_spear", int(p.role))
	SimPlayers.begin_attack_pose(p, "long_spear", GameSim.WEAPON_SWING_TIME)
	SimAudio.emit(sim, "attack_long_spear", pos, p.id)
	sim.enemies = sim.enemies.filter(func(e): return e.hp > 0)

static func begin_field_repair(sim: GameSim, p, aim: Vector2) -> bool:
	if int(p.role) != 2:
		SimPlayers.note(sim, p, "Engineer only")
		return false
	var in_base_pos: bool = bool(p.inside) or SimWorld.inside_base(p.pos)
	if in_base_pos:
		if float(sim.base_hp) >= float(GameSim.BASE_HP):
			SimPlayers.note(sim, p, "Generator full")
			return false
		p.repair_kit_kind = "base"
		p.repair_kit_door = -1
		p.repair_kit_target = null
		p.repair_kit_t = 3.0
		p.repair_kit_pos = p.pos
		p.repair_kit_spot = Vector2.ZERO
		p.atk = false
		SimPlayers.note(sim, p, "Repairing base...")
		return true
	var target = null
	var kind = ""
	var door: int = -1
	var best: float = T
	for i in range(3):
		var at: Vector2 = Vector2(GameSim.DOOR_POS[i])
		var d: float = at.distance_to(aim)
		if d < best and field_door_cap(sim, i) > float(sim.doors[i]):
			best = d
			door = i
			kind = "door"
	for w in sim.built_walls:
		if Vector2(w.pos).distance_to(aim) < best and float(w.hp) < float(w.maxhp):
			target = w
			best = Vector2(w.pos).distance_to(aim)
			kind = "wall"
	for w in sim.towers:
		if w != null and Vector2(w.pos).distance_to(aim) < best and field_tower_cap(sim, w) > float(w.hp):
			target = w
			best = Vector2(w.pos).distance_to(aim)
			kind = "tower"
	var spot: Vector2 = Vector2(GameSim.DOOR_POS[door]) if kind == "door" else Vector2.INF if target == null else Vector2(target.pos)
	var approach: Vector2 = spot.move_toward(Vector2(p.pos), T) if spot.is_finite() else spot
	if kind == "" or spot.distance_to(Vector2(p.pos)) > 3.0 * T or not SimWorld.line_clear(sim, p.pos, approach):
		SimPlayers.note(sim, p, "Nothing to repair")
		return false
	p.repair_kit_kind = kind
	p.repair_kit_door = door
	p.repair_kit_target = target
	p.repair_kit_t = 3.0
	p.repair_kit_pos = p.pos
	p.repair_kit_spot = spot
	p.atk = false
	SimPlayers.note(sim, p, "Repairing...")
	return true

static func field_door_cap(sim: GameSim, i: int) -> float:
	return 0.0 if float(sim.door_pause[i]) > 0 or sim.broken[i] and SimPhases.enemy_inside(sim) else float(DOOR_HP) * (0.3 if sim.broken[i] else 1.0)

static func field_tower_cap(sim: GameSim, w) -> float:
	return 0.0 if float(w.pause) > 0 or w.wrecked and SimEnemies.enemy_near(sim, w.pos, TOWER_LIGHT) else float(TOWER_HP) * (0.3 if w.wrecked else 1.0)

static func tick_field_repair(sim: GameSim, p, dt: float) -> bool:
	var left: float = p.get("repair_kit_t", 0.0)
	if left <= 0:
		return false
	var kind = Cs.s(p.repair_kit_kind)
	var inside_invalid: bool = bool(p.inside) and kind != "base"
	if int(p.state) != 0 or p.atk or inside_invalid or Vector2(p.pos).distance_to(Vector2(p.repair_kit_pos)) > 4.0 or SimInventory.count(sim, p, "repair_kit") == 0:
		p.repair_kit_t = 0.0
		SimPlayers.note(sim, p, "Repair cancelled")
		return false
	p.activity = "repair"
	p.activity_target = p.repair_kit_spot
	p.repair_kit_t = maxf(0.0, left - dt)
	if float(p.repair_kit_t) > 0:
		return true
	var target = p.repair_kit_target
	var before: float = 0.0
	var after: float = 0.0
	if kind == "base":
		before = float(sim.base_hp)
		after = minf(float(GameSim.BASE_HP), before + 100.0)
		if after > before:
			sim.base_hp = after
	elif kind == "door":
		var i: int = int(p.repair_kit_door)
		before = float(sim.doors[i])
		var cap: float = field_door_cap(sim, i)
		after = minf(cap, before + 100.0)
		if after > before:
			sim.doors[i] = after
			if sim.broken[i] and after >= cap:
				sim.broken[i] = false
	elif target != null and (kind == "wall" and target in sim.built_walls or kind == "tower" and target in sim.towers):
		before = float(target.hp)
		after = minf(float(target.maxhp) if kind == "wall" else field_tower_cap(sim, target), before + 100.0)
		if after > before:
			target.hp = after
	if after > before:
		SimInventory.take(sim, p, "repair_kit", 1)
		SimPlayers.note(sim, p, "+" + Cs.s(Cs.round_even(after - before)) + " HP")
	else:
		SimPlayers.note(sim, p, "Nothing to repair")
	return true
