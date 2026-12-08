extends Node

signal energy_refused

# Browser defaults and settlement rules from server/player-stats.js.
const SAVE_PATH := "user://player-stats.cfg"
const MAX_ENERGY := 100.0
const START_COMFORT := 40.0
const COMFORT_FLOOR := 50.0
const COMFORT_LOSS := 0.5
const COMFORT_SECONDS := 420.0
const BONUS_STEP := 5.0
const BONUS_PERCENT := 4.0
const REGEN_SECONDS := 20.0
const AFK_SECONDS := 600.0
const TRAVEL_COST := 10.0
const JUMP_COST := 1.0
const SPRINT_COST := 2.0
const SPRINT_SECONDS := 3.0

var energy := MAX_ENERGY
var comfort := START_COMFORT
var comfort_penalty := 0.0
var recovery_factor := 1.0
var recovering := false
var sprint_credit := 0.0
var water_seconds := 0.0
var sprint_refused := false
var _at := 0.0
var _comfort_tick := 0.0
var _last_activity := 0.0
var _saved_at := 0.0
var _dirty := false

func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	var now := Time.get_unix_time_from_system()
	var config := ConfigFile.new()
	config.load(SAVE_PATH)
	energy = clampf(float(config.get_value("stats", "energy", MAX_ENERGY)), 0.0, MAX_ENERGY)
	comfort = clampf(float(config.get_value("stats", "comfort", START_COMFORT)), 0.0, 100.0)
	_at = clampf(float(config.get_value("stats", "at", now)), 0.0, now)
	_comfort_tick = clampf(float(config.get_value("stats", "comfort_tick", _at)), 0.0, _at)
	settle(now, _at)
	_last_activity = now
	_saved_at = now

func _process(_delta: float) -> void:
	var now := Time.get_unix_time_from_system()
	var recovery_start := _last_activity + AFK_SECONDS
	recovering = now >= recovery_start
	settle(now, recovery_start)
	if _dirty and now - _saved_at >= 15.0:
		save()

func _input(event: InputEvent) -> void:
	if event is InputEventKey or event is InputEventMouseButton or event is InputEventMouseMotion:
		note_activity()

func note_activity() -> void:
	var now := Time.get_unix_time_from_system()
	settle(now, _last_activity + AFK_SECONDS)
	_last_activity = now
	recovering = false

func _exit_tree() -> void:
	var now := Time.get_unix_time_from_system()
	settle(now, _last_activity + AFK_SECONDS)
	save()

func save() -> void:
	var config := ConfigFile.new()
	config.set_value("stats", "energy", energy)
	config.set_value("stats", "comfort", comfort)
	config.set_value("stats", "at", _at)
	config.set_value("stats", "comfort_tick", _comfort_tick)
	if config.save(SAVE_PATH) == OK:
		_dirty = false
		_saved_at = _at

func _bonus_steps(value: float) -> int:
	return floori(maxf(0.0, value - COMFORT_FLOOR) / BONUS_STEP + 1e-9)

func bonus() -> float:
	return _bonus_steps(comfort - comfort_penalty) * BONUS_PERCENT

func _comfort_at(time: float) -> float:
	var ticks := maxf(0.0, floor((time - _comfort_tick) / COMFORT_SECONDS))
	return minf(comfort, maxf(COMFORT_FLOOR, comfort - ticks * COMFORT_LOSS))

func settle(now: float, recovery_start: float) -> void:
	if now <= _at:
		return
	var start := maxf(_at, recovery_start)
	var recovery := maxf(0.0, now - start)
	if recovery > 0.0 and energy < MAX_ENERGY:
		for step in range(1, _bonus_steps(_comfort_at(start) - comfort_penalty) + 1):
			var threshold := COMFORT_FLOOR + step * BONUS_STEP + comfort_penalty
			var ticks_until_below := floorf((comfort - threshold) / COMFORT_LOSS + 1e-9) + 1.0
			var threshold_end := _comfort_tick + ticks_until_below * COMFORT_SECONDS
			recovery += maxf(0.0, minf(now, threshold_end) - start) * BONUS_PERCENT / 100.0
		set_energy(minf(MAX_ENERGY, energy + recovery * recovery_factor / REGEN_SECONDS))
	var next_comfort := _comfort_at(now)
	_dirty = _dirty or comfort != next_comfort
	comfort = next_comfort
	_comfort_tick += maxf(0.0, floor((now - _comfort_tick) / COMFORT_SECONDS)) * COMFORT_SECONDS
	_at = now

func set_energy(value: float) -> void:
	_dirty = _dirty or value != energy
	energy = value

func spend(cost: float) -> bool:
	if energy < cost:
		return false
	set_energy(energy - cost)
	return true

func can_jump() -> bool:
	if spend(JUMP_COST):
		return true
	energy_refused.emit()
	return false

func can_run(delta: float) -> bool:
	if sprint_credit <= 1e-9:
		if not spend(SPRINT_COST):
			if not sprint_refused:
				energy_refused.emit()
			sprint_refused = true
			return false
		sprint_credit = SPRINT_SECONDS
	sprint_refused = false
	sprint_credit = maxf(0.0, sprint_credit - delta)
	return true

func tick_zone(delta: float, comfort_rate: float, rest_rate: float) -> void:
	if not is_zero_approx(comfort_rate):
		var next := clampf(comfort + comfort_rate * delta, 0.0, 100.0)
		_dirty = _dirty or comfort != next
		comfort = next
	if rest_rate > 0.0:
		set_energy(minf(MAX_ENERGY, energy + rest_rate * delta * recovery_factor))

func tick_water(delta: float, depth: int, rules: Dictionary) -> void:
	if depth < int(rules.drainDepth):
		water_seconds = 0.0
		return
	water_seconds += delta
	var ticks := floori(water_seconds / float(rules.drainSeconds) + 1e-9)
	if ticks > 0:
		water_seconds = maxf(0.0, water_seconds - ticks * float(rules.drainSeconds))
		set_energy(maxf(0.0, energy - ticks * float(rules.drainEnergy)))
