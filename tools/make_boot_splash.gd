# Renders the team card to art/ui/boot_splash.png for application/boot_splash.
# Run windowed (headless cannot render): godot --path . --script res://tools/make_boot_splash.gd
extends SceneTree

class Card extends Control:
	func _draw() -> void:
		draw_rect(Rect2(Vector2.ZERO, size), Splash.BG)
		Splash.draw_team(self, size, 1.0)

func _initialize() -> void:
	call_deferred("run")

func run() -> void:
	var viewport := SubViewport.new()
	viewport.size = Vector2i(1920, 1080)
	viewport.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	root.add_child(viewport)
	var card := Card.new()
	card.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	viewport.add_child(card)
	# an occluded window is not rendered, so bring it forward and wait for two drawn frames
	DisplayServer.window_move_to_foreground()
	for i in 2:
		await RenderingServer.frame_post_draw
	var error := viewport.get_texture().get_image().save_png("res://art/ui/boot_splash.png")
	print("boot splash saved: ", error)
	quit(error)
