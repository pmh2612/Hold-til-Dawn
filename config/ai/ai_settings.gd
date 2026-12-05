class_name AiSettings
extends Resource
## Enemy, wave, roamer and drop tuning. Owner: Vu Duc Viet Anh. Edit config/ai/ai.tres in the Godot Inspector; restart the game after a change.
static var _current = null

## The shared settings file, loaded once (defaults when the file is missing).
static func get_current():
	var _v1 = load("res://config/ai/ai.tres") as AiSettings
	if _current == null: _current = _v1 if _v1 != null else AiSettings.new()
	return _current

@export var enemy_speed: float = 1

# multiplier on BAL-29..32 speeds (GDD: 1)
@export var first_wave: float = 15

# first arrival on nights 3-5; nights 1-2 ease in later
@export var wave_interval: float = 45

# night-3 interval; early nights slower, night 4 slightly faster
@export var final_wave_interval: float = 30

# night 5
@export var spawn_multiplier: float = 1

# multiplier on the FML-04 budget (GDD: 1)
@export var roamer_multiplier: float = 1

# multiplier on the FML-16 roamer chance (GDD: 1)
@export var drop_multiplier: float = 1

# multiplier on BAL-41 drop chances (GDD: 1)
@export var early_night_first_wave: float = 20

@export var early_night_wave_interval: float = 60

@export var spawn_spacing: float = 2

# night 1; decreases to 0.5 s on night 5
@export var max_night_enemies: int = 40

# regular enemies per night for a crew of three on Medium, nights 1 to 5
@export var night_regular_quota: PackedInt32Array = PackedInt32Array([40, 55, 75, 90, 120])

# night size factor for a crew of 1 to 5; the third entry is the reference
@export var crew_budget_factor: PackedFloat64Array = PackedFloat64Array([0.75, 1.15, 1.7, 2.4, 3.1])

# most doors attacked in one night for a crew of 1 to 5
@export var max_active_doors_by_crew: PackedInt32Array = PackedInt32Array([2, 2, 3, 3, 3])

# spawn weight of Grunts on nights 1 to 5
@export var grunt_weight: PackedFloat64Array = PackedFloat64Array([1, 1, 1, 1, 1])

# spawn weight of Spitters on nights 1 to 5
@export var spitter_weight: PackedFloat64Array = PackedFloat64Array([0, 1, 1, 1, 1])

# spawn weight of Wreckers on nights 1 to 5
@export var wrecker_weight: PackedFloat64Array = PackedFloat64Array([0, 0, 1, 1, 1])

# spawn rate at the end of a night divided by the rate at its start
@export var stream_ramp: float = 3.0

# fewest seconds between two regular births
@export var stream_min_spacing: float = 0.5

# fewest quota regulars not yet in contact, by crew size (1 to 5)
@export var en_route_floor_by_crew: PackedInt32Array = PackedInt32Array([1, 2, 2, 3, 3])

# distance from an attacked door or a standing player that counts as contact
@export var contact_radius_tiles: float = 8.0

# nearest distance from the door for a top-up birth
@export var topup_ring_min_tiles: float = 18.0

# farthest distance from the door for a top-up birth
@export var topup_ring_max_tiles: float = 24.0

# seconds between a regular enemy's melee tell and its damage on a player
@export var melee_windup: float = 0.35

# seconds between a Spitter's tell and its projectile
@export var spit_windup: float = 0.35

# share of a Spitter's damage dealt to a door, tower, wall or the generator
@export var spitter_structure_damage_mul: float = 0.5

# distance at which a night Grunt notices a player
@export var grunt_hunt_sight_tiles: float = 6.0

# farthest a Grunt that chose to hunt goes from its door
@export var grunt_door_leash_tiles: float = 12.0

# most Grunts that hunt one player by their own choice
@export var max_hunters_per_player: int = 2

# seconds before a Grunt that gave up a hunt may start another
@export var grunt_reacquire_delay: float = 3.0

# a Spitter backs away from a player closer than this
@export var spitter_retreat_tiles: float = 2.5

# share of full target lead a Spitter applies, 0 to 1
@export var spitter_lead: float = 0.6
