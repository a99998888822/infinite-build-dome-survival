extends RefCounted
class_name FrameProfiler
## Opt-in per-phase frame timing for attribution runs (`--profile-phases`).
##
## Disabled by default: `begin()` returns 0 without touching the clock, and
## `finish()` exits on the first branch, so a release run only pays one boolean
## test per phase. Enable it to answer "where does the frame go", never to rate FPS
## (the probes themselves add overhead).
##
## Buckets are additive: nested phases sum into their own bucket, so read them as
## "time spent inside this phase" and compare against the frame time, not each other.

static var enabled := OS.get_cmdline_user_args().has("--profile-phases")
static var totals: Dictionary = {}
static var counts: Dictionary = {}
static var peak: Dictionary = {}


static func begin() -> int:
	return Time.get_ticks_usec() if enabled else 0


static func finish(key: StringName, started: int) -> void:
	if not enabled or started == 0:
		return
	var elapsed := Time.get_ticks_usec() - started
	totals[key] = int(totals.get(key, 0)) + elapsed
	counts[key] = int(counts.get(key, 0)) + 1
	peak[key] = maxi(int(peak.get(key, 0)), elapsed)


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
