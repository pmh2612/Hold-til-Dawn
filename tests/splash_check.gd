extends SceneTree

class InputListener extends Node:
	var seen := 0
	func _unhandled_input(_event: InputEvent) -> void:
		seen += 1

var failed := false
var checks := 0

func check(ok: bool, label: String) -> void:
	checks += 1
	if ok:
		print("ok ", label)
	else:
		failed = true
		push_error("FAIL: " + label)

func _initialize() -> void:
	call_deferred("run")

func run() -> void:
	root.size = Vector2i(960, 540)
	var listener := InputListener.new()
	root.add_child(listener)
	var splash := Splash.new()
	root.add_child(splash)
	var done := [false]
	splash.finished.connect(func(): done[0] = true)
	splash.play()
	await process_frame
	var key := InputEventKey.new()
	key.keycode = KEY_SPACE
	key.pressed = true
	var click := InputEventMouseButton.new()
	click.button_index = MOUSE_BUTTON_LEFT
	click.position = Vector2(10, 10)
	click.pressed = true
	root.push_input(key)
	root.push_input(click)
	check(listener.seen == 0, "splash blocks keys and clicks from unhandled input")
	check(splash._skipping, "a key press starts the skip")
	for i in 600:
		if done[0]: break
		await process_frame
	check(done[0], "skip finishes within 600 frames")
	await process_frame

	var timed := Splash.new()
	root.add_child(timed)
	var timed_done := [false]
	timed.finished.connect(func(): timed_done[0] = true)
	timed.play()
	timed.elapsed = Splash.DURATION - 0.01
	for i in 2:
		await process_frame
	check(timed_done[0], "no input still finishes at the end of the splash")
	await process_frame

	# startup holds the splash while the assets load behind it
	var held := Splash.new()
	root.add_child(held)
	held.hold()
	var held_done := [false]
	held.finished.connect(func(): held_done[0] = true)
	held.play()
	await process_frame
	root.push_input(key.duplicate())
	held.elapsed = Splash.DURATION + 1.0
	for i in 3:
		await process_frame
	check(not held_done[0] and not held._skipping, "a held splash ignores keys and does not end")
	held.release()
	var fading := true
	for i in 120:
		await process_frame
		if i == 3: fading = not held_done[0]
		if held_done[0]: break
	check(fading, "a released splash fades instead of ending at once")
	check(held_done[0], "the faded splash then finishes")
	if failed:
		print("SPLASH FAILED")
	else:
		print("SPLASH ALL OK")
	quit(1 if failed else 0)
