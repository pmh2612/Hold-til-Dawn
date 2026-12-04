extends SceneTree

func _initialize() -> void:
	var sim := GameSim.new()
	for id in range(1, 6):
		sim.add_player(id, "Player %d" % id, (id - 1) % 3)
	sim.start_match(42)
	var snapshot := GameSim.snapshot_for(sim.snapshot(), 0)
	var bytes := var_to_bytes(snapshot)
	var compressed := bytes.compress(FileAccess.COMPRESSION_FASTLZ).size()
	print("Day start snapshot: %d raw bytes, %d FastLZ bytes" % [bytes.size(), compressed])
	if compressed >= 4000:
		printerr("Day start snapshot must be under 4000 FastLZ bytes with five players")
		quit(1)
		return
	if snapshot.has("nodes") or snapshot.has("chat"):
		printerr("Per-tick snapshots must omit nodes and chat history")
		quit(1)
		return
	for node in sim.nodes.slice(0, 5):
		sim.set_node_amount(node, node.amount - 1)
	var simultaneous := var_to_bytes(sim.take_node_changes()).size()
	for node in sim.nodes:
		sim.set_node_amount(node, 0)
	var mass := var_to_bytes(sim.take_node_changes()).size()
	print("Reliable node deltas: %d bytes for five changes, %d bytes for all %d nodes" % [simultaneous, mass, sim.nodes.size()])
	if simultaneous > 48 or mass != 8 + 8 * sim.nodes.size():
		printerr("Node deltas must use one packed index and amount pair per changed node")
		quit(1)
		return
	quit()
