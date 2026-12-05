class_name HudUi
extends RefCounted

# Part of Main (main.gd); in the C# version this was in Main.cs.
# Owner: Mai Thien Ngon. The in-game HUD is the scene ui/gameplay/hud.tscn: one HudLayer node per layer, drawn in
# the scene's order (bottom to top), plus the pause and result screens, which are ordinary Control scenes
# (ui/menu/pause_screen.tscn, ui/menu/result_screen.tscn). This file says what each layer draws.

# constants shared with Main
const GOLD = Main.GOLD
const INK = Main.INK
const NEON_RED = Main.NEON_RED
const T = Main.T

const TEAM_LEFT: float = 8.0
const TEAM_TOP: float = 142.0
const TEAM_WIDTH: float = 124.0
const TEAM_ROW_HEIGHT: float = 24.0
const TEAM_ROW_STEP: float = 28.0

static func team_list_rect(count: int) -> Rect2:
	return Rect2(TEAM_LEFT, TEAM_TOP, TEAM_WIDTH, maxf(0.0, count * TEAM_ROW_STEP - (TEAM_ROW_STEP - TEAM_ROW_HEIGHT)))

var main: Main

func _init(host: Main) -> void:
	main = host

# Hands Main to the layers and screens of the HUD scene (Main.hud).
func setup(hud: Control) -> void:
	for child in hud.get_children():
		if child is HudLayer:
			child.main = main
	hud.get_node("PauseScreen").setup(main)
	hud.get_node("ResultScreen").setup(main)

func draw_layer(c: Control, layer: String) -> void:
	var ph = main.snap.get("ph", "")
	if not ph in ["day", "dusk", "night"]:
		return
	var vs = c.size
	var me = main.snap.ps.get(main.my_id)
	# Crafting keeps the phase clock above the panel and hides the other HUD widgets.
	var crafting: bool = main.craft_open and me != null and ph != "result"
	match layer:
		"overlay":
			# any open panel takes over from the large map (the layers above read map_big)
			if crafting or main.inventory.bag_open or main.craft_open or main.build_menu.build_open:
				main.minimap.map_big = false
			self.draw_overlay(c, ph)
		"craft":
			# (ui/gameplay/craft_panel.gd)
			if crafting:
				main.craft_panel.draw_craft_panel(c, vs)
		"hurt":
			if crafting or me != null:
				self.draw_hurt_flash(c, vs)
		_:
			if crafting:
				if layer == "status":
					main.panel(c, Rect2(vs.x - 244, 6, 238, 42))
					draw_phase_clock(c, vs, ph)
				return
			if layer == "status":
				self.draw_status(c, vs, me, ph)
			elif me == null:
				return
			elif layer == "minimap":
				# top left: minimap (M shows it large)
				main.minimap.draw_minimap(c, vs, me)
			elif layer == "markers":
				# teammates and supplies, pinned to the screen edge when out of view, over the side panels
				# (ui/gameplay/team_markers.gd)
				if not main.minimap.map_big and ph != "result":
					main.team_markers.draw_team_markers(c, main.get_viewport().get_canvas_transform(), Vector2(vs))
			elif layer == "hotbar":
				# the large map covers the hotbar and the hints
				if not main.minimap.map_big:
					main.inventory.draw_hotbar(c, vs, me)
					main.gameplay_hud.draw_interaction_hint(c, vs, me, ph)
					if ph != "result":
						main.gameplay_hud.draw_controls(c, Vector2(vs), me)
			elif layer == "build":
				main.build_menu.draw_build_menu(c, vs, me)
			elif layer == "bag":
				main.inventory.draw_bag(c, vs, me)
				main.inventory.draw_drop_prompt(c, Vector2(vs), me)

# The arrow home and the damage numbers, under every panel.
func draw_overlay(c, ph) -> void:
	var ct = main.get_viewport().get_canvas_transform()
	# (src/world/view/base_arrow.gd)
	if ph != "result":
		main.base_arrow.draw_base_arrow(c, ct)
	for p in main.popups:
		# nothing pops up from inside the base while you are outside (src/world/view/base_fog.gd)
		if main.base_fog_view.hidden_in_base(Vector2(p.pos)):
			continue
		var k: float = float(p.life / 0.8)
		var sp: Vector2 = ct * p.pos + Vector2(0, -36 * (1.0 - k))
		var size = int(p.size * (1.0 + 0.5 * clampf((k - 0.8) * 5.0, 0, 1)))
		var col: Color = p.col
		col.a = clampf(k * 2.0, 0, 1)
		var width: float = popup_text_width(main.font_ui, p.text, size)
		main.text(c, sp - Vector2(width * 0.5, 0), p.text, size, col, 1, width)

static func popup_text_width(font: Font, text: String, size: int) -> float:
	return maxf(60.0, font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, size).x)

static func rescue_countdown_active(snapshot: Dictionary) -> bool:
	return snapshot.get("ph", "") == "night" and int(snapshot.get("k", 0)) == 5 and float(snapshot.get("ext", -1.0)) >= 0

# Read every pad from the authoritative snapshot, including enemies outside shared sight.
static func rescue_pad_states(snapshot: Dictionary) -> Array:
	var states: Array = []
	var active := rescue_countdown_active(snapshot)
	var pads = snapshot.get("pads", [0.0, 0.0, 0.0])
	for i in range(3):
		var clear: bool = not snapshot.get("en", []).any(func(e): return Vector2(e[2]).distance_to(SimWorld.pad_pos(i)) < GameSim.PAD_R)
		var held: float = clampf(float(pads[i]), 0, SimPhases.LANDING_HOLD) if active and clear else 0.0
		states.append({"seconds": ceili(SimPhases.LANDING_HOLD - held), "progress": held / SimPhases.LANDING_HOLD, "status": "BLOCKED" if not clear else "CLEAR" if active else "WAIT"})
	return states

func draw_rescue_countdown(c, right: float, y: float) -> void:
	var box_ := Rect2(right - 158, y + 12, 158, 76)
	main.panel(c, box_)
	main.text(c, box_.position + Vector2(6, 12), "HELIPADS", 9, GOLD, 0, box_.size.x - 12, true)
	var states := rescue_pad_states(main.snap)
	for i in range(3):
		var state: Dictionary = states[i]
		var colour: Color = NEON_RED if state.status == "BLOCKED" else Color("A8F0AC") if state.status == "CLEAR" else GOLD
		var cell := Rect2(box_.position + Vector2(6 + i * 50, 18), Vector2(46, 52))
		c.draw_rect(cell, INK)
		c.draw_rect(cell, Color(colour, 0.55), false, 1)
		main.text(c, cell.position + Vector2(0, 11), GameSim.DOOR_NAMES[i], 10, colour, 1, cell.size.x, true)
		main.text(c, cell.position + Vector2(0, 31), "%ds" % state.seconds, 18, colour, 1, cell.size.x, true)
		main.text(c, cell.position + Vector2(0, 43), state.status, 8, colour, 1, cell.size.x)
		c.draw_rect(Rect2(cell.position + Vector2(4, 47), Vector2(38 * state.progress, 2)), colour)

func draw_phase_clock(c, vs, ph) -> void:
	var tl = "%d:%02d" % [int(maxf(main.snap.t, 0)) / 60, int(maxf(main.snap.t, 0)) % 60]
	var phase_line = {"day": "DAY %d/5" % [main.snap.k], "dusk": "DUSK", "night": "NIGHT %d/5" % [main.snap.k], "result": "RESULT"}[ph]
	main.text(c, Vector2(0, 24), "%s   %s" % [phase_line, tl], 16, Color.WHITE, 2, vs.x - 12, true)
	if ph == "day":
		var vote_hint = "skip %d/%d (%s)" % [main.snap.votes, main.snap.need, KeyBindings.get_current().label(&"vote")]
		main.text(c, Vector2(0, 40), vote_hint, 11, Color(1, 1, 1, 0.6), 2, vs.x - 12)
	if main.snap.ext >= 0:
		main.text(c, Vector2(0, 40), "EXTENSION %ds" % [main.snap.ext], 12, NEON_RED, 2, vs.x - 12)

# Timer, radio checklist, generator and doors, enemy bars, the team list and your own health.
func draw_status(c, vs, me, ph) -> void:
	var pulse = 0.5 + 0.5 * sin(Time.get_ticks_msec() / 150.0)
	draw_phase_clock(c, vs, ph)
	# Night 5 replaces the radio checklist with all three independent landing timers.
	if ph != "result" and not main.minimap.map_big:
		var objective_y: float = 50.0 if main.snap.ext >= 0 else 34.0
		if ph == "night" and int(main.snap.k) == 5:
			draw_rescue_countdown(c, float(vs.x) - 12, objective_y)
		else:
			main.supplies.draw_supply_row(c, float(vs.x) - 12, objective_y)
	# top centre: generator + doors (under the large map, which takes the middle of the screen)
	var cx = vs.x / 2
	if not main.minimap.map_big:
		main.panel(c, Rect2(cx - 160, 6, 320, 46))
		# the generator and the doors in red, so their health reads at a glance
		var gcol = Color("E0362C").lerp(Color(2.5, 0.6, 0.5), main.gen_flash / 0.4)
		main.text(c, Vector2(cx - 150, 21), "GENERATOR", 11, GOLD, 0, -1.0, true)
		main.text(c, Vector2(cx + 60, 21), "%d / 1000" % [main.snap.base], 11, Color.WHITE, 2, 90, true)
		c.draw_rect(Rect2(cx - 150, 25, 300, 7), INK)
		c.draw_rect(Rect2(cx - 150, 25, 300 * main.snap.base / 1000.0, 7), gcol)
		for i in 3:
			var r = Rect2(cx - 150 + i * 102, 36, 96, 12)
			var dur: float = float(main.snap.doors[i])
			var col = Color("E0362C")
			c.draw_rect(r, INK)
			c.draw_rect(Rect2(r.position + Vector2(14, 3), Vector2(68 * dur / 500.0, 6)), col)
			# tower icon: lit = a standing tower covers this door (within 12 tiles of it; HUD 3)
			var door_at: Vector2 = Vector2(GameSim.DOOR_POS[i])
			var tws = main.snap.get("tw", []).filter(func(tw): return tw[2] > 0 and Vector2(tw[1]).distance_to(door_at) < 12.0 * T)
			var tcol = Color("F2B544") if not tws.is_empty() else Color(0.4, 0.42, 0.48)
			c.draw_rect(Rect2(r.position + Vector2(87, 4), Vector2(2, 7)), tcol)
			c.draw_rect(Rect2(r.position + Vector2(85, 2), Vector2(6, 3)), tcol)
			main.text(c, r.position + Vector2(2, 11), GameSim.DOOR_NAMES[i], 11, Color.WHITE)
			if i in main.snap.active:
				c.draw_rect(r.grow(1), NEON_RED * (0.6 + 0.6 * pulse if main.door_flash[i] > 0 else 0.7), false, 1.5)
	# night enemies bar and boss bar (AI view); the large map takes the middle of the screen
	if not main.minimap.map_big:
		main.enemy_view.draw_night_bar(c, float(cx))
		main.enemy_view.draw_boss_bar(c, cx)
	# left: team list, under the minimap (top left, ui/gameplay/minimap.gd)
	var top: float = TEAM_TOP
	for id in main.snap.ps:
		var p = main.snap.ps[id]
		var col: Color = Main.ROLE_COL[p[1]]
		main.panel(c, Rect2(TEAM_LEFT, top, TEAM_WIDTH, TEAM_ROW_HEIGHT))
		c.draw_circle(Vector2(TEAM_LEFT + 12, top + 12), 9, INK)
		c.draw_circle(Vector2(TEAM_LEFT + 12, top + 12), 7, col if p[5] == 0 else col.darkened(0.6))
		var text_x: float = TEAM_LEFT + 25
		var bar_width: float = TEAM_WIDTH - 31
		main.text(c, Vector2(text_x, top + 10), Cs.s(p[0]) + (" (you)" if id == main.my_id else ""), 9, Color.WHITE, 0, bar_width)
		if p[5] == 0:
			c.draw_rect(Rect2(text_x, top + 16, bar_width, 4), INK)
			c.draw_rect(Rect2(text_x, top + 16, bar_width * clampf(float(p[3]) / maxf(1, float(p[4])), 0, 1), 4), Color("3DBE5A"))
		else:
			main.text(c, Vector2(text_x, top + 21), "DOWN %ds" % [p[6]] if p[5] == 1 else "DEAD", 9, NEON_RED, 0, bar_width)
		top += TEAM_ROW_STEP
	if me == null:
		return
	# bottom left: HP hexagon + small hexes
	var hp_c = Vector2(48, vs.y - 50)
	main.hex(c, hp_c, 38, GOLD)
	main.hex(c, hp_c, 34, INK)
	main.hex(c, hp_c, 31, Color("B3262A").lerp(Color(2.5, 0.4, 0.3), main.hurt / 0.35))
	main.text(c, hp_c + Vector2(-40, 8), Cs.s(int(me[3])), 22, Color.WHITE, 1, 80, true)
	main.text(c, hp_c + Vector2(-40, 24), "/%d" % [me[4]], 10, Color(1, 1, 1, 0.7), 1, 80)
	# beside it: the armour worn (no bag slot), then the bandages and healing flasks carried
	main.inventory.draw_stat_slots(c, Vector2(vs), me)
	main.text(c, Vector2(92, vs.y - 46), GameSim.ROLES[me[1]].to_upper(), 12, Main.ROLE_COL[me[1]], 0, -1.0, true)
	if me[5] != 0 and ph != "result":
		main.text(c, Vector2(0, vs.y / 2 + 40), "DOWN  %ds" % [me[6]] if me[5] == 1 else "DEAD", 18, NEON_RED, 1, vs.x, true)

# red screen edges after a hit
func draw_hurt_flash(c, vs) -> void:
	main.survival_feedback.draw_low_health(c, Vector2(vs))
	if main.hurt > 0:
		var a_ = main.hurt / 0.35 * 0.5
		for r in [Rect2(0, 0, vs.x, 14), Rect2(0, vs.y - 14, vs.x, 14), Rect2(0, 0, 14, vs.y), Rect2(vs.x - 14, 0, 14, vs.y)]:
			c.draw_rect(r, Color(0.9, 0.05, 0.05, a_))
