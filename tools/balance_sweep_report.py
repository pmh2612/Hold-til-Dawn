#!/usr/bin/env python3
"""Tables and gate verdicts for the result lines of tools/BalanceSweep.tscn (standard library only).

Usage: python3 tools/balance_sweep_report.py <jsonl>... [--baseline <jsonl>...]

Every gate prints PASS, FAIL or INSUFFICIENT. INSUFFICIENT means a cell the gate needs holds fewer runs
than planned (20 per reference cell, 10 per other-crew isolated cell, 30 for the full match without
bosses), and it counts as a failure. A night that never saw contact counts as a contact gap longer
than 10 s. The script exits 0 whatever the verdicts are.
"""
import json
import math
import sys
from collections import Counter, defaultdict

MODES = {0: "Easy", 1: "Medium", 2: "Hard"}
CONTACT_LIMIT_S = 10.0
CREW_BAND = (0.5, 1.5)
REFERENCE_RUNS = 20
OTHER_CREW_RUNS = 10
FULL_RUNS = 30
# Medium difficulty, three bots, bosses off: the isolated nights 1 to 5
REFERENCE_NIGHTS = [(1, 3, night, True, True) for night in range(1, 6)]
CREW_NIGHTS = [1, 3, 5]
OTHER_CREWS = [1, 2, 4]
FULL_CELL = (1, 3, True, False)


def median(values):
    """Median; a night without contact (None) sorts after every measured gap."""
    if not values:
        return None
    ordered = sorted(values, key=lambda value: (math.inf if value is None else value))
    middle = len(ordered) // 2
    if len(ordered) % 2:
        return float(ordered[middle])
    if ordered[middle - 1] is None or ordered[middle] is None:
        return None
    return (ordered[middle - 1] + ordered[middle]) / 2.0


def percentile(values, share):
    ordered = sorted(values, key=lambda value: (math.inf if value is None else value))
    return ordered[max(0, math.ceil(share * len(ordered)) - 1)] if ordered else None


def fmt(value, none="none"):
    if value is None:
        return none
    if isinstance(value, float) and value.is_integer() and abs(value) < 1e9:
        return "%d" % int(value)
    return "%.2f" % value


def read(paths):
    nights, matches = [], []
    for path in paths:
        with open(path, encoding="utf-8") as handle:
            for raw in handle:
                line = raw.strip()
                if line.startswith("BALANCE_NIGHT "):
                    nights.append(json.loads(line[len("BALANCE_NIGHT "):]))
                elif line.startswith("BALANCE_MATCH "):
                    matches.append(json.loads(line[len("BALANCE_MATCH "):]))
    return nights, matches


def night_key(run):
    return (run["mode"], run["crew"], run["night"], bool(run["isolated"]), bool(run["no_boss"]))


def full_match_key(run):
    return (run["mode"], run["crew"], bool(run["no_boss"]), bool(run.get("isolated", False)))



class Report:
    def __init__(self, nights, matches):
        self.night_cells = defaultdict(list)
        self.match_cells = defaultdict(list)
        for run in nights:
            self.night_cells[night_key(run)].append(run)
        for run in matches:
            self.match_cells[full_match_key(run)].append(run)
        self.verdicts = []

    def cell_runs(self, key, planned):
        """The runs of a cell, or None when the cell holds fewer runs than planned."""
        runs = self.night_cells.get(key, [])
        return runs if len(runs) >= planned else None

    def pressure(self, key):
        return median([run["pressure_per_min"] for run in self.night_cells[key]])

    # ---- tables ---------------------------------------------------------
    def night_table(self):
        rows = ["| Mode | Crew | Night | Isolated | Bosses | n | Survived | Pressure per min | Structure damage | Generator damage | Door breaches | Downs | Contact gap median (s) | Contact gap p90 (s) | Idle enemies | Queued enemies | Duration (s) |",
                "|---|---|---|---|---|---|---|---|---|---|---|---|---|---|---|---|"]
        if not self.night_cells:
            rows.append("| (no night lines) |")
        for key in sorted(self.night_cells):
            runs = self.night_cells[key]

            def mid(field):
                return median([run[field] for run in runs])

            damage = [run["generator_damage"] + run["door_damage"] for run in runs]
            gaps = [run["max_contact_gap_s"] for run in runs]
            rows.append("| %s | %s | %s | %s | %s | %s | %s | %s | %s | %s | %s | %s | %s | %s | %s | %s | %s |" % (
                MODES.get(key[0], key[0]), key[1], key[2], "yes" if key[3] else "no", "off" if key[4] else "on",
                len(runs), "%s/%s" % (sum(1 for run in runs if run["survived"]), len(runs)),
                fmt(mid("pressure_per_min")), fmt(median(damage)), fmt(mid("generator_damage")), fmt(mid("door_breaches")), fmt(mid("downs")),
                fmt(median(gaps), "never"), fmt(percentile(gaps, 0.9), "never"), fmt(mid("idle_enemies"), "0"), fmt(mid("queued_enemies"), "0"), fmt(mid("duration_s"))))
        return rows

    def match_table(self):
        rows = ["| Mode | Crew | Bosses | n | Median night reached | Wins | Matches ended per night and result |",
                "|---|---|---|---|---|---|---|"]
        if not self.match_cells:
            rows.append("| (no match lines) |")
        isolated = sum(len(runs) for key, runs in self.match_cells.items() if key[3])
        if isolated and not any(not key[3] for key in self.match_cells):
            rows.append("| (no full matches; %s isolated match lines left out) |" % isolated)
        for key in sorted(self.match_cells):
            if key[3]:
                continue  # an isolated night is not a full match
            runs = self.match_cells[key]
            ended = Counter((run["night_reached"], run["result_text"] or "(no result)") for run in runs)
            rows.append("| %s | %s | %s | %s | %s | %s | %s |" % (
                MODES.get(key[0], key[0]), key[1], "off" if key[2] else "on", len(runs),
                fmt(median([run["night_reached"] for run in runs])), sum(1 for run in runs if run["won"]),
                ", ".join("night %s: %s x%s" % (night, text, count) for (night, text), count in sorted(ended.items()))))
        return rows

    # ---- gates ----------------------------------------------------------
    def short_cells(self, keys, planned):
        """The runs of each cell, and the names of the cells that hold too few."""
        runs, short = [], []
        for key in keys:
            held = self.cell_runs(key, planned)
            if held is None:
                short.append("night %s crew %s n=%s" % (key[2], key[1], len(self.night_cells.get(key, []))))
            else:
                runs.append(held)
        return runs, short

    def contact_gate(self):
        cells, short = self.short_cells(REFERENCE_NIGHTS, REFERENCE_RUNS)
        parts = []
        for night, runs in zip(range(1, 6), cells):
            gap = median([run["max_contact_gap_s"] for run in runs])
            parts.append("night %s median gap %s" % (night, "never in contact" if gap is None else "%.2f s" % gap))
        passed = all(median([run["max_contact_gap_s"] for run in runs]) is not None
                     and median([run["max_contact_gap_s"] for run in runs]) <= CONTACT_LIMIT_S for runs in cells)
        self.verdicts.append(("Contact", "median gap at most 10 s on each reference night", passed, not short, parts + short))

    def rising_gate(self):
        cells, short = self.short_cells(REFERENCE_NIGHTS, REFERENCE_RUNS)
        pressures = [median([run["pressure_per_min"] for run in runs]) for runs in cells]
        passed = all(a < b for a, b in zip(pressures[1:], pressures[2:])) and len(pressures) >= 2 and pressures[1] >= pressures[0]
        parts = ["night %s median pressure %s" % (night, fmt(value)) for night, value in zip(range(1, 6), pressures)]
        self.verdicts.append(("Rising pressure", "median pressure rises from night 2 to night 5, night 2 not below night 1", passed, not short, parts + short))

    def idle_gate(self):
        cells, short = self.short_cells(REFERENCE_NIGHTS, REFERENCE_RUNS)
        runs = [run for cell in cells for run in cell]
        passed = all(run["idle_enemies"] == 0 for run in runs)
        parts = ["%s runs, highest idle count %s" % (len(runs), max([run["idle_enemies"] for run in runs], default=0))]
        self.verdicts.append(("No idle enemies", "idle_enemies is 0 in every run of the reference cells", passed, not short, parts + short))

    def reached_gate(self, baseline):
        """Compares the full matches without bosses of this run and of the baseline."""
        mine, theirs = self.match_cells.get(FULL_CELL, []), baseline.match_cells.get(FULL_CELL, []) if baseline else []
        short = []
        if baseline is None:
            short.append("no --baseline given")
        elif len(theirs) < FULL_RUNS:
            short.append("baseline full cell n=%s" % len(theirs))
        if len(mine) < FULL_RUNS:
            short.append("full cell n=%s" % len(mine))
        mine_value = median([run["night_reached"] for run in mine]) if mine else None
        theirs_value = median([run["night_reached"] for run in theirs]) if theirs else None
        parts = ["median night reached %s over %s runs, baseline %s over %s runs" % (
            fmt(mine_value), len(mine), fmt(theirs_value), len(theirs))]
        passed = mine_value is not None and theirs_value is not None and mine_value >= theirs_value
        self.verdicts.append(("Night reached", "median night reached not below the baseline's, full matches without bosses", passed, not short, parts + short))

    def crew_gate(self):
        keys = [(1, crew, night, True, True) for night in CREW_NIGHTS for crew in OTHER_CREWS]
        cells, short = self.short_cells(keys, OTHER_CREW_RUNS)
        reference, reference_short = self.short_cells([key for key in REFERENCE_NIGHTS if key[2] in CREW_NIGHTS], REFERENCE_RUNS)
        short += reference_short
        by_night = defaultdict(list)
        for key, runs in zip(keys, cells):
            by_night[key[2]].append((key[1], runs))
        parts, passed = [], True
        for night in CREW_NIGHTS:
            if night not in by_night or reference_short:
                continue
            crew_three = self.pressure((1, 3, night, True, True))
            if not crew_three:
                # a night with crew 3 at 0 has no defined ratio, so it is not judged
                parts.append("night %s: crew 3 pressure 0, not judged" % night)
                continue
            for crew, runs in by_night[night]:
                ratio = median([run["pressure_per_min"] for run in runs]) / crew_three
                parts.append("night %s crew %s: %s of crew 3" % (night, crew, fmt(ratio)))
                passed = passed and CREW_BAND[0] <= ratio <= CREW_BAND[1]
        self.verdicts.append(("Crew band", "median pressure of crews 1, 2 and 4 between 0.5 and 1.5 times crew 3 on nights 1, 3 and 5, a night with crew 3 at 0 not judged", passed, not short, parts + short))

    def gate_table(self):
        rows = ["| Gate | Verdict | Numbers |", "|---|---|---|"]
        rules = []
        for name, rule, passed, enough, parts in self.verdicts:
            rows.append("| %s | %s | %s |" % (name, verdict(passed, enough), "; ".join(parts) if parts else "-"))
            rules.append("- %s: %s" % (name, rule))
        rows.extend(rules)
        rows.insert(len(rows) - len(rules), "")
        return rows


def verdict(passed, enough):
    if not enough:
        return "INSUFFICIENT"
    return "PASS" if passed else "FAIL"


def main(argv):
    if "--baseline" in argv:
        split = argv.index("--baseline")
        paths, baseline_paths = argv[:split], argv[split + 1:]
    else:
        paths, baseline_paths = argv, []
    baseline_paths = [path for path in baseline_paths if not path.startswith("--")]
    nights, matches = read(paths)
    report = Report(nights, matches)
    baseline = None
    if baseline_paths:
        baseline = Report(*read(baseline_paths))
    report.contact_gate()
    report.rising_gate()
    report.idle_gate()
    report.reached_gate(baseline)
    report.crew_gate()
    for title, rows in (("Nights", report.night_table()), ("Full matches", report.match_table()), ("Gates", report.gate_table())):
        print("## %s" % title)
        print()
        for row in rows:
            print(row)
        print()
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
