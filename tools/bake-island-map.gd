class_name BakeIslandMap
extends Node
# Bakes the packaged terrain image both map sizes draw (src/world/island-map-texture.gd).
#
# The client no longer paints terrain while playing: joining a match used to freeze the first HUD frame for about
# 2.8 s while the old build_map_texture() ran 129,600 terrain queries on the render thread. This generator is the
# only place that runs the painter, it writes the result once, and art/maps/island_map.png ships with the game.
#
# Run after any terrain, landmark ground, floor, dock or island outline change:
#   godot --headless --path . tools/BakeIslandMap.tscn
# Then import the new PNG (godot --headless --path . --import) so the packaged resource matches.
# tests/LandmarkGroundCheck.tscn re-bakes in memory and fails, naming this command, when the PNG is stale.

const OUTPUT: String = IslandMapTexture.PATH

func _ready() -> void:
	var out: String = OUTPUT
	for argument in OS.get_cmdline_user_args():
		if argument.begins_with("--out="):
			out = argument.substr(6)
	var started: int = Time.get_ticks_msec()
	# the same fixed layout the game builds, so the image matches the shipped terrain
	var world = WorldGeometry.new()
	var image: Image = IslandMapTexture.paint(world)
	var elapsed: int = Time.get_ticks_msec() - started
	var directory: String = out.get_base_dir()
	if not DirAccess.dir_exists_absolute(directory):
		DirAccess.make_dir_recursive_absolute(directory)
	var error: int = image.save_png(out)
	if error != OK:
		Cs.fail("BakeIslandMap could not write %s (error %d)" % [out, error])
		get_tree().quit(1)
		return
	print("BAKE ISLAND MAP OK: %s x %s, %d ms" % [image.get_width(), image.get_height(), elapsed])
	get_tree().quit()
