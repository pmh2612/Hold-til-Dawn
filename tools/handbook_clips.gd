## Record the full 960 × 540 game at 30 fps and zoom 4. The Scout, chest and
## unlock bar remain visible when the handbook scales the clip to 560 × 315.
extends Node

const SEED := 37
const CAPTURE_SIZE := Vector2i(960, 540)

class RecordedGame extends Main:
	var cursor := InputEventMouseMotion.new()

	func move(_dt) -> void:
		pass

	func _process(dt: float) -> void:
		super._process(dt)
		cam.force_update_scroll()
		var aim: float = sim.players[my_id].aim
		var target := Vector2(local_pos) - Vector2(0, LIFT) + Vector2.from_angle(aim) * 1500.0
		# The private viewport sees only this pointer, outside the HUD but along the aim ray.
		cursor.position = get_canvas_transform() * target
		get_viewport().push_input(cursor, true)

var preferences: DirAccess
var scenario: HandbookScenario
var topic := ""
var duration := 0.0
var ticks := 0
var tick_limit := 0

func _init() -> void:
	# Movie Maker opens its output after scene instantiation, before _ready().
	ProjectSettings.set_setting("display/window/size/window_width_override", CAPTURE_SIZE.x)
	ProjectSettings.set_setting("display/window/size/window_height_override", CAPTURE_SIZE.y)

func _ready() -> void:
	# Godot can query individual variables, but cannot enumerate their names.
	if OS.has_environment("OPENROUTER_API_KEY") or OS.execute("/usr/bin/awk", ["BEGIN { for (name in ENVIRON) if (name ~ /^HTD_BOT_/) exit 1 }"]) != 0:
		_fail("Unset HTD_BOT_* and OPENROUTER_API_KEY before recording")
		return
	var args := OS.get_cmdline_user_args()
	if args.size() != 1 or not args[0].begins_with("--topic="):
		_fail("Expected --topic=<id>")
		return
	topic = args[0].trim_prefix("--topic=")
	var path := "res://tools/handbook_scenarios/%s.gd" % topic
	if not RegEx.create_from_string("^[a-z_]+\\z").search(topic) or not ResourceLoader.exists(path, "GDScript"):
		_fail("Unknown or invalid topic id")
		return
	var script := load(path) as GDScript
	var base := script
	while base != null and base != HandbookScenario:
		base = base.get_base_script()
	if base == null or script == HandbookScenario or not script.can_instantiate():
		_fail("Topic script must extend HandbookScenario")
		return
	scenario = script.new()
	duration = scenario.seconds()
	if not is_finite(duration) or duration < 6.0 or duration > 10.0:
		_fail("Clip length must be between 6 and 10 seconds")
		return
	var crew := scenario.crew()
	if crew.size() > 5 or crew.any(func(member): return not _valid_member(member)) \
			or not crew.any(func(member): return member.role == 2):
		_fail("The crew must contain an Engineer and at most five named players with valid roles")
		return

	preferences = DirAccess.create_temp("htd-handbook")
	if preferences == null:
		_fail("Could not isolate recorder preferences")
		return
	seed(SEED)
	# Install the singleton before its first access can load windowed user preferences.
	KeyBindings._current = KeyBindings.new()
	var bindings := KeyBindings.get_current()
	bindings.config_path = preferences.get_current_dir().path_join("keybinds.cfg")
	bindings.reset_defaults()

	var viewport := SubViewport.new()
	viewport.size = CAPTURE_SIZE
	viewport.world_2d = World2D.new()
	viewport.use_hdr_2d = get_window().use_hdr_2d
	viewport.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	add_child(viewport)
	var picture := Sprite2D.new()
	picture.centered = false
	picture.texture = viewport.get_texture()
	add_child(picture)
	get_window().unfocusable = true
	get_window().unresizable = true
	get_window().always_on_top = true

	var game := RecordedGame.new()
	game.sound.config_path = preferences.get_current_dir().path_join("audio.cfg")
	game.zoom_i = Main.ZOOMS.size() - 1
	viewport.add_child(game)
	AudioServer.set_bus_mute(AudioServer.get_bus_index("Master"), true)
	game.role_opt.selected = crew[0].role
	game.front_end.name_edit.text = crew[0].name
	game.solo = true
	game.start_local()
	var sim: GameSim = game.sim
	for i in range(1, crew.size()):
		if not sim.add_player(i + 1, crew[i].name, crew[i].role):
			_fail("Could not add the full crew to the lobby")
			return
	var error := sim.start_match(SEED)
	if not error.is_empty():
		_fail(error)
		return
	scenario.game = game
	scenario.sim = sim
	scenario.stage(game, sim)
	game._on_snap(GameSim.snapshot_for(sim.snapshot(), game.my_id))
	tick_limit = roundi(duration * Engine.physics_ticks_per_second)

func _physics_process(dt: float) -> void:
	if tick_limit == 0:
		return
	scenario.drive(float(ticks) / Engine.physics_ticks_per_second, dt)
	ticks += 1
	if ticks == tick_limit:
		set_physics_process(false)
		print("HANDBOOK CLIP OK: %s %ss" % [topic, str(duration)])
		get_tree().quit()

func _valid_member(member: Variant) -> bool:
	return member is Dictionary and member.get("role") is int and member.role in [0, 1, 2] \
		and member.get("name") is String and not member.name.strip_edges().is_empty()

func _fail(message: String) -> void:
	push_error("HANDBOOK CLIP ERROR: " + message)
	get_tree().quit(1)
