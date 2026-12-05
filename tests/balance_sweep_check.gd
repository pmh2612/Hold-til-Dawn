class_name BalanceSweepCheck
extends Node
var checks: int = 0
var failed: bool = false

func check(pass_: bool, what) -> void:
	if not pass_:
		failed = true
		Cs.fail(what)
		return
	checks += 1
	print("ok   " + what)

func _ready() -> void:
	# try (GDScript has no exceptions; the body runs unguarded)
	run()
	get_tree().quit(1 if failed else 0)
	# catch (Exception Error) dropped

func without_wall(record: Dictionary) -> Dictionary:
	var copy: Dictionary = record.duplicate()
	copy.erase("wall_seconds")
	return copy

func run() -> void:
	var parsed: Dictionary = BalanceSweep.parse_args(["--mode=2", "--crew=1", "--seeds=3-5", "--no-boss", "--night=4", "--out=x"])
	check(parsed.mode == 2 and parsed.crew == 1 and parsed.night == 4 and parsed.no_boss and parsed.seeds == [3, 4, 5], "options are read from the command line")
	var defaults: Dictionary = BalanceSweep.parse_args(["--seed=9"])
	check(defaults.mode == 1 and defaults.crew == 3 and defaults.night == 0 and not defaults.no_boss and defaults.seeds == [9], "the defaults are Medium, crew 3, a whole match, with bosses")

	# the same seed and options twice in one process
	var first: Dictionary = BalanceSweep.run_match({"seed": 7, "mode": 1, "crew": 3, "night": 2, "no_boss": true})
	var second: Dictionary = BalanceSweep.run_match({"seed": 7, "mode": 1, "crew": 3, "night": 2, "no_boss": true})
	check(first.nights.size() == 1 and second.nights.size() == 1, "an isolated night 2 reports one night")
	check(first.nights[0] == second.nights[0], "the same seed and options give the same night metrics twice in one process")
	check(without_wall(first.match) == without_wall(second.match), "the same seed and options give the same match line twice in one process")
	var night: Dictionary = first.nights[0]
	check(not first.boss_seen and not second.boss_seen, "--no-boss --night=2 never contains a boss enemy")
	check(first.boss_switch == true and second.boss_switch == true, "--no-boss on night 2 keeps the quota equal to the regular quota and the boss marked as spawned and as down, on every step of the night")
	check(not first.lines.any(func(line: String): return line.contains("boss_switch")), "the boss switch record stays out of the printed lines")
	var born: int = 0
	for count in night.births_per_30s:
		born += int(count)
	check(born == night.regular_spawned and night.regular_spawned <= night.regular_quota and night.births_per_30s.size() == ceili(night.duration_s / 30.0), "every regular enemy born in the night is counted once in the birth buckets")

	var early: Dictionary = BalanceSweep.run_match({"seed": 3, "mode": 1, "crew": 3, "night": 1, "no_boss": true})
	check(early.nights.size() == 1 and early.nights[0].night == 1 and early.nights[0].isolated, "an isolated night 1 reports night == 1")
	check(early.boss_switch == null, "a night without a boss records no boss switch")
	check(early.match.night_reached == 1 and early.match.isolated and not early.match.won, "the match line of an isolated night names that night and no result")
	# A lost night ends with the enemy list cleared by the phase change; that is not a cleared quota.
	var later: Dictionary = BalanceSweep.run_match({"seed": 3, "mode": 1, "crew": 3, "night": 3, "no_boss": true})
	var lost: Dictionary = later.nights[0]
	check(lost.survived or lost.quota_cleared_s == null, "a lost night reports no quota clear (night 3 seed 3 lost: %s)" % (not lost.survived))

	for record in [night, early.nights[0]]:
		for key in BalanceSweep.NIGHT_KEYS:
			check(record.has(key), "the night line has the key %s" % key)
	for record in [first.match, early.match]:
		for key in BalanceSweep.MATCH_KEYS:
			check(record.has(key), "the match line has the key %s" % key)

	# one run is too few for every gate
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path("res://.tmp/evidence"))
	var path: String = ProjectSettings.globalize_path("res://.tmp/evidence/balance-sweep-check.jsonl")
	var file = FileAccess.open(path, FileAccess.WRITE)
	for line in early.lines:
		file.store_string(line + "\n")
	file.close()
	var output: Array = []
	var code: int = OS.execute("python3", [ProjectSettings.globalize_path("res://tools/balance_sweep_report.py"), path], output, true)
	var report: String = output[0]
	check(code == 0, "the report script exits 0 on a single run")
	for gate in ["Contact", "Rising pressure", "No idle enemies", "Night reached", "Crew band"]:
		check(report.contains("| %s | INSUFFICIENT |" % gate), "the report prints INSUFFICIENT for the %s gate on a single run" % gate)
	check(not report.contains("| PASS |"), "no gate passes on a single run")

	# A full match without bosses counts for the night reached gate; the same match as an isolated run does not.
	var full: Dictionary = early.match.duplicate()
	full.isolated = false
	file = FileAccess.open(path, FileAccess.WRITE)
	for line in early.lines:
		file.store_string(line + "\n")
	file.store_string("BALANCE_MATCH " + JSON.stringify(full) + "\n")
	file.close()
	output = []
	code = OS.execute("python3", [ProjectSettings.globalize_path("res://tools/balance_sweep_report.py"), path], output, true)
	var reached_report: String = output[0]
	check(code == 0 and reached_report.contains("over 1 runs, baseline") and not reached_report.contains("full cell n=0"), "the night reached gate counts a full match without bosses")

	# A quiet first night is accepted: the night 1 pressure may be 0, and a night with crew 3 at 0
	# has no defined crew ratio and is not judged. Each synthetic sweep writes the reference cells
	# and the crew cells the gates read, and the file is removed after the report has read it.
	var sample: Dictionary = synthetic_night(1, 3, 1, 0.0)
	for key in BalanceSweep.NIGHT_KEYS:
		check(sample.has(key), "the synthetic night line has the key %s" % key)
	var quiet: Dictionary = gate_report([0.0, 5.0, 600.0, 700.0, 900.0], {})
	check(quiet.code == 0, "the report script exits 0 on a synthetic sweep")
	check(quiet.report.contains("| Rising pressure | PASS |"), "the rising gate passes when the medians rise from night 2 to night 5 with night 1 at 0")
	check(quiet.report.contains("night 1 median pressure 0; night 2 median pressure 5; night 3 median pressure 600; night 4 median pressure 700; night 5 median pressure 900"), "the rising gate numbers part still prints all five medians")
	check(quiet.report.contains("| Crew band | PASS |"), "the crew band gate passes with the other crews inside the band on the judged nights")
	check(quiet.report.contains("night 1: crew 3 pressure 0, not judged"), "a night with crew 3 pressure 0 is printed as not judged")
	check(not quiet.report.contains("night 1 crew "), "a night with crew 3 pressure 0 prints no per-crew parts")
	var mid_dip: Dictionary = gate_report([0.0, 600.0, 500.0, 700.0, 900.0], {})
	check(mid_dip.report.contains("| Rising pressure | FAIL |"), "the rising gate fails when the night 3 median is below the night 2 median")
	var early_dip: Dictionary = gate_report([10.0, 5.0, 600.0, 700.0, 900.0], {})
	check(early_dip.report.contains("| Rising pressure | FAIL |"), "the rising gate fails when the night 2 median is below the night 1 median")
	var below_band: Dictionary = gate_report([0.0, 5.0, 600.0, 700.0, 900.0], {2: 0.4})
	check(below_band.report.contains("| Crew band | FAIL |"), "the crew band gate fails when crew 2 on night 3 falls below half of crew 3")


# One synthetic night line: every key of BalanceSweep.NIGHT_KEYS is present, so the report accepts it.
func synthetic_night(seed: int, crew: int, night: int, pressure: float) -> Dictionary:
	return {
		"seed": seed, "mode": 1, "crew": crew, "night": night, "isolated": true, "no_boss": true,
		"survived": true, "duration_s": 120.0, "generator_damage": 0.0, "door_damage": pressure * 2.0,
		"pressure_per_min": pressure, "door_breaches": 0, "downs": 0, "deaths": 0, "first_contact_s": 30.0,
		"max_contact_gap_s": 5.0, "idle_enemies": 0, "queued_enemies": 0, "regular_quota": 10,
		"regular_spawned": 10, "births_per_30s": [10], "quota_cleared_s": 100.0,
	}


# Runs the report on one synthetic sweep and returns {"code": exit code, "report": output}. The
# reference cells are crew 3, isolated nights 1 to 5 with bosses off and seeds 1 to 20, one pressure
# per night; the crew cells are crews 1, 2 and 4 on isolated nights 1, 3 and 5 with bosses off, ten
# seeds each (the report script's other-crew run count), their pressure scaled per crew.
func gate_report(crew3_pressures: Array, crew_scale: Dictionary) -> Dictionary:
	var path: String = ProjectSettings.globalize_path("res://.tmp/evidence/balance-sweep-gates.jsonl")
	var file = FileAccess.open(path, FileAccess.WRITE)
	for night in range(1, 6):
		for seed in range(1, 21):
			file.store_string("BALANCE_NIGHT " + JSON.stringify(synthetic_night(seed, 3, night, crew3_pressures[night - 1])) + "\n")
	for night in [1, 3, 5]:
		for crew in [1, 2, 4]:
			var scale: float = crew_scale.get(crew, 1.0)
			for seed in range(1, 11):
				file.store_string("BALANCE_NIGHT " + JSON.stringify(synthetic_night(seed, crew, night, crew3_pressures[night - 1] * scale)) + "\n")
	file.close()
	var output: Array = []
	var code: int = OS.execute("python3", [ProjectSettings.globalize_path("res://tools/balance_sweep_report.py"), path], output, true)
	DirAccess.remove_absolute(path)
	return {"code": code, "report": output[0]}
