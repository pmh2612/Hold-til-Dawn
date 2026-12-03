extends SceneTree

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
	var original_orphans := Node.get_orphan_node_ids()
	for cycle in range(3):
		var game := Main.new()
		root.add_child(game)
		while game.initializing:
			await process_frame
		var counter: Label = game.front_end.lobby_count
		var counter_id := counter.get_instance_id()
		check(counter.is_inside_tree(), "cycle %d: crew counter belongs to the menu" % cycle)
		game.start_solo()
		game.set_solo_bot(1, 0)
		game.set_solo_bot(2, 1)
		game.sim.start_match()
		await process_frame
		check(game.sim.phase == "day", "cycle %d: solo match starts" % cycle)
		game.back_to_menu("Lifecycle check")
		await process_frame
		check(game.front_end.lobby_count.get_instance_id() == counter_id, "cycle %d: returning to menu reuses the same crew counter" % cycle)
		game.start_solo()
		check(game.sim.phase == "lobby" and counter.is_inside_tree(), "cycle %d: crew setup reopens" % cycle)
		game.queue_free()
		await process_frame
		await process_frame
		check(not is_instance_valid(game) and not is_instance_id_valid(counter_id), "cycle %d: game and crew counter are freed" % cycle)
		var extra_orphans := []
		for id in Node.get_orphan_node_ids():
			if id not in original_orphans:
				extra_orphans.append(id)
		check(extra_orphans.is_empty(), "cycle %d: no orphan nodes accumulate" % cycle)
	print("UI LIFECYCLE: ", checks, " checks; ", "FAILED" if failed else "ALL OK")
	quit(1 if failed else 0)
