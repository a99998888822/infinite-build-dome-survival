extends RefCounted
## Opt-in aggregate counters; disabled gameplay never reads the clock.
static var enabled := false
static var damage_aggregate_timing_enabled := true
static var wet_refresh_audit_enabled := false
static var spawn_profile_enabled := false
static var physics_profile_enabled := false
static var impact_breakdown_enabled := false
static var plasma_contact_profile_enabled := false
static var plasma_contact_tick_offset := 0
static var plasma_contact_steps: Dictionary = {}
static var _impact_depth := 0
static var _impact_detail_active := false
static var _impact_breakdown_effect := ""
static var _impact_detail: Dictionary = {}
static var _phase_children: Array[int] = []
static var counters: Dictionary = {}
static var elapsed_usec: Dictionary = {}

static func reset() -> void:
	counters.clear()
	elapsed_usec.clear()
	_impact_depth = 0
	_impact_detail_active = false
	_impact_breakdown_effect = ""
	_impact_detail = {}
	_phase_children.clear()
	plasma_contact_steps.clear()

static func _plasma_contact_step() -> Dictionary:
	var tick := Engine.get_physics_frames() - plasma_contact_tick_offset
	return plasma_contact_steps.get_or_add(tick, {
		"queries": 0, "query_usec": 0, "batches": 0, "batch_usec": 0,
		"hits": 0, "copy_usec": 0, "direct_usec": 0,
	})

static func record_plasma_query(usec: int) -> void:
	var row := _plasma_contact_step()
	row.queries += 1
	row.query_usec += usec

static func record_plasma_batch(usec: int, copy_usec: int, direct_usec: int, hits: int) -> void:
	var row := _plasma_contact_step()
	row.batches += 1
	row.batch_usec += usec
	row.hits += hits
	row.copy_usec += copy_usec
	row.direct_usec += direct_usec

static func count(key: StringName, amount: int = 1) -> void:
	if enabled:
		counters[key] = int(counters.get(key, 0)) + amount

static func begin() -> int:
	return Time.get_ticks_usec() if enabled else 0

static func finish(key: StringName, started: int) -> void:
	if enabled and started > 0:
		elapsed_usec[key] = int(elapsed_usec.get(key, 0)) + Time.get_ticks_usec() - started

static func begin_spawn() -> int:
	return Time.get_ticks_usec() if spawn_profile_enabled else 0

static func finish_spawn(key: StringName, started: int) -> void:
	if started > 0:
		finish(key, started)
		count(key)

static func begin_impact() -> int:
	if not physics_profile_enabled:
		return 0
	_impact_depth += 1
	return begin() if _impact_depth == 1 else 0

static func finish_impact(started: int, weapon_id: String) -> void:
	if physics_profile_enabled:
		_impact_depth -= 1
		if started > 0:
			var usec := Time.get_ticks_usec() - started
			elapsed_usec[&"root_weapon_impacts"] = int(elapsed_usec.get(&"root_weapon_impacts", 0)) + usec
			if _impact_detail_active:
				_record_impact_detail("weapon", weapon_id, usec)

static func start_impact_detail() -> void:
	_impact_detail = {"weapon": {}, "effect": {}, "phase": {}}
	_impact_detail_active = true

static func take_impact_detail() -> Dictionary:
	_impact_detail_active = false
	return _impact_detail

static func begin_impact_effect(effect_id: String) -> int:
	if not _impact_detail_active or _impact_depth != 1:
		return 0
	if impact_breakdown_enabled and (effect_id == "ice" or effect_id == "water"):
		_impact_breakdown_effect = effect_id
	return Time.get_ticks_usec()

static func finish_impact_effect(effect_id: String, started: int) -> void:
	if started > 0:
		_record_impact_detail("effect", effect_id, Time.get_ticks_usec() - started)
		_impact_breakdown_effect = ""

static func impact_breakdown_active() -> bool:
	return not _impact_breakdown_effect.is_empty()

static func finish_impact_breakdown(phase: String, started: int) -> void:
	finish_impact_phase(_impact_breakdown_effect + "." + phase, started)

static func begin_impact_phase() -> int:
	if not _impact_detail_active or _impact_depth <= 0:
		return 0
	_phase_children.append(0)
	return Time.get_ticks_usec()

static func finish_impact_phase(phase: String, started: int) -> void:
	if started <= 0:
		return
	var usec := Time.get_ticks_usec() - started
	var children: int = _phase_children.pop_back()
	if not _phase_children.is_empty():
		_phase_children[-1] += usec
	_record_impact_detail("phase", phase, usec - children)

static func _record_impact_detail(group: String, key: String, usec: int) -> void:
	var bucket: Dictionary = _impact_detail[group]
	var sample: Array = bucket.get(key, [0, 0, 0])
	sample[0] += usec
	sample[1] += 1
	sample[2] = maxi(sample[2], usec)
	bucket[key] = sample

static func snapshot() -> Dictionary:
	return {"counters": counters.duplicate(), "elapsed_usec": elapsed_usec.duplicate()}
