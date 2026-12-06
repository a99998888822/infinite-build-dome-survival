extends RefCounted
class_name FrameProfiler
## Per-phase timing for the recording studio and `--profile-phases` probes.
##
## Disabled by default: `begin()` returns 0 without touching the clock, and
## `finish()` exits on the first branch. Capture adds timing overhead, which
## should be accounted for when comparing an instrumented and a normal run.
##
## Buckets are additive: nested phases sum into their own bucket, so read them as
## "time spent inside this phase" and compare against the frame time, not each other.

static var enabled := OS.get_cmdline_user_args().has("--profile-phases")
static var totals: Dictionary = {}
static var counts: Dictionary = {}
static var peak: Dictionary = {}
static var _capturing_frames := false
static var _frame_usec: Dictionary = {}
static var _frame_calls: Dictionary = {}
static var _frame_events: Dictionary = {}


static func begin() -> int:
	return Time.get_ticks_usec() if enabled or _capturing_frames else 0


static func finish(key: StringName, started: int) -> void:
	if started == 0:
		return
	var elapsed := Time.get_ticks_usec() - started
	if enabled:
		totals[key] = int(totals.get(key, 0)) + elapsed
		counts[key] = int(counts.get(key, 0)) + 1
		peak[key] = maxi(int(peak.get(key, 0)), elapsed)
	if _capturing_frames:
		_frame_usec[key] = int(_frame_usec.get(key, 0)) + elapsed
		_frame_calls[key] = int(_frame_calls.get(key, 0)) + 1


static func start_frame_capture() -> void:
	_capturing_frames = true


static func stop_frame_capture() -> void:
	_capturing_frames = false
	take_frame()


static func count_frame_event(key: StringName) -> void:
	if _capturing_frames:
		_frame_events[key] = int(_frame_events.get(key, 0)) + 1


static func take_frame() -> Dictionary:
	var frame := {"phase_us": _frame_usec, "phase_calls": _frame_calls, "events": _frame_events}
	_frame_usec = {}
	_frame_calls = {}
	_frame_events = {}
	return frame


static func reset() -> void:
	totals.clear()
	counts.clear()
	peak.clear()


## Buckets in milliseconds over the measured window, largest first.
static func report() -> Dictionary:
	var rows: Array = []
	var total_ms := 0.0
	for key in totals:
		var usec := int(totals[key])
		var calls := int(counts.get(key, 0))
		total_ms += float(usec) / 1000.0
		rows.append({"phase": str(key), "total_ms": float(usec) / 1000.0, "calls": calls,
			"mean_us": float(usec) / maxf(1.0, float(calls)), "peak_us": int(peak.get(key, 0))})
	rows.sort_custom(func(a, b): return float(a["total_ms"]) > float(b["total_ms"]))
	return {"total_ms": total_ms, "phases": rows}


static func summary() -> String:
	var rows: Array = report().phases
	var parts: PackedStringArray = []
	for row: Dictionary in rows:
		parts.append("%s=%.0fms/%d" % [row.phase, row.total_ms, row.calls])
	return " ".join(parts)
