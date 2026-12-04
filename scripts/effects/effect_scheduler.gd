extends Node
const DIAGNOSTICS = preload("res://scripts/battle/combat_diagnostics.gd")
const COMBAT_DEADLINE_USEC := 100_000
const COMBAT_URGENT_USEC := 66_667
const COMBAT_BUDGET_USEC := 2_000
const COMBAT_BATCH_LIMIT := 32

## Lightweight scheduler for short-lived combat-effect callbacks.
##
## Combat callbacks follow battle pause. UI callers may opt into process-always.
## Keeping the callbacks here avoids creating one SceneTreeTimer object per
## lightning-chain hop or display echo.

var _remaining: PackedFloat32Array = PackedFloat32Array()
var _owner_ids: PackedInt64Array = PackedInt64Array()
var _task_ids: PackedInt64Array = PackedInt64Array()
var _active: PackedByteArray = PackedByteArray()
var _run_when_paused: PackedByteArray = PackedByteArray()
var _callbacks: Array[Callable] = []
var _free_slots: Array[int] = []
var _order: Array[int] = []
var _next_task_id: int = 1
var _task_slots: Dictionary = {}
var _owner_tasks: Dictionary = {}
var _processing := false
var stagger_split := false
var stagger_water := false
var split_proc_limit := 3
var projectile_split_water_limit := true
var _combat_queue: Array[Dictionary] = []
var _combat_head := 0
var _combat_continuation: Dictionary = {}
var _combat_running := false
var _combat_paused_at := -1
var _combat_paused_total := 0
var _combat_peak := 0
var _combat_completed := 0
var _combat_cancelled := 0
var _combat_late := 0
var _combat_max_age_usec := 0
var _combat_max_slice_usec := 0


func _enter_tree() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	var args := OS.get_cmdline_user_args()
	stagger_split = "--stagger-combat" in args or "--stagger-split" in args
	stagger_water = "--stagger-combat" in args or "--stagger-water" in args
	if "--split-proc-once" in args: split_proc_limit = 1
	projectile_split_water_limit = not args.has("--legacy-split-water-procs")


func enqueue_combat(callback: Callable, owner: Node, continuation: bool = false) -> void:
	var entry := {"callback": callback, "owner_id": owner.get_instance_id(), "queued": _combat_now(_battle_paused())}
	if continuation and _combat_running and _combat_continuation.is_empty():
		entry.queued = _combat_queue[_combat_head].queued
		_combat_continuation = entry
	else:
		_combat_queue.append(entry)
		_combat_peak = maxi(_combat_peak, _combat_queue.size() - _combat_head)


func combat_queue_stats() -> Dictionary:
	return {
		"split": stagger_split, "water": stagger_water, "split_proc_limit": split_proc_limit,
		"projectile_split_water_limit": projectile_split_water_limit,
		"pending": _combat_queue.size() - _combat_head, "peak": _combat_peak,
		"completed": _combat_completed, "cancelled": _combat_cancelled, "over_100ms": _combat_late,
		"max_age_ms": _combat_max_age_usec / 1000.0, "max_slice_ms": _combat_max_slice_usec / 1000.0,
	}


func _battle_paused() -> bool:
	return get_tree().paused or bool(GameGlobal.get_runtime_flag("battle_runtime_paused", false))


func _combat_now(paused: bool) -> int:
	var now := Time.get_ticks_usec()
	if paused:
		if _combat_paused_at < 0: _combat_paused_at = now
		return _combat_paused_at - _combat_paused_total
	if _combat_paused_at >= 0:
		_combat_paused_total += now - _combat_paused_at
		_combat_paused_at = -1
	return now - _combat_paused_total


func _process_combat_queue() -> void:
	if _combat_head >= _combat_queue.size(): return
	var paused := _battle_paused()
	var now := _combat_now(paused)
	if paused: return
	var started := Time.get_ticks_usec()
	var urgent := now - int(_combat_queue[_combat_head].queued) >= COMBAT_URGENT_USEC
	var budget := COMBAT_BUDGET_USEC * (2 if urgent else 1)
	var batch_limit := COMBAT_BATCH_LIMIT * (2 if urgent else 1)
	var end := _combat_queue.size()
	_combat_running = true
	for batch_index in batch_limit:
		if _combat_head >= end or (batch_index > 0 and Time.get_ticks_usec() - started >= budget): break
		var entry := _combat_queue[_combat_head]
		var owner := instance_from_id(entry.owner_id) as Node
		var callback: Callable = entry.callback
		var valid := is_instance_valid(owner) and owner.is_inside_tree() and not owner.is_queued_for_deletion() and callback.is_valid()
		var done := not valid or bool(callback.call(owner))
		_combat_max_age_usec = maxi(_combat_max_age_usec, Time.get_ticks_usec() - _combat_paused_total - int(entry.queued))
		if not done: continue
		if not _combat_continuation.is_empty():
			_combat_queue[_combat_head] = _combat_continuation
			_combat_continuation = {}
			continue
		if valid:
			_combat_completed += 1
			if Time.get_ticks_usec() - _combat_paused_total - int(entry.queued) > COMBAT_DEADLINE_USEC:
				_combat_late += 1
		else:
			_combat_cancelled += 1
		_combat_queue[_combat_head] = {}
		_combat_head += 1
	_combat_running = false
	if _combat_head == _combat_queue.size():
		_combat_queue.clear()
		_combat_head = 0
	elif _combat_head >= 128 and _combat_head * 2 >= _combat_queue.size():
		_combat_queue = _combat_queue.slice(_combat_head)
		_combat_head = 0
	_combat_max_slice_usec = maxi(_combat_max_slice_usec, Time.get_ticks_usec() - started)


func schedule(delay: float, callback: Callable, owner: Object = null, run_when_paused: bool = false) -> int:
	if not callback.is_valid():
		return 0
	DIAGNOSTICS.count(&"scheduled_tasks")
	var slot := -1
	if not _free_slots.is_empty():
		slot = _free_slots.pop_back()
	else:
		slot = _remaining.size()
		_remaining.append(0.0)
		_owner_ids.append(0)
		_task_ids.append(0)
		_active.append(0)
		_run_when_paused.append(0)
		_callbacks.append(Callable())
	var task_id := _next_task_id
	_next_task_id += 1
	if _next_task_id <= 0:
		_next_task_id = 1
	_remaining[slot] = maxf(delay, 0.0)
	_owner_ids[slot] = owner.get_instance_id() if owner != null and is_instance_valid(owner) else 0
	_task_ids[slot] = task_id
	_active[slot] = 1
	_run_when_paused[slot] = 1 if run_when_paused else 0
	_callbacks[slot] = callback
	_task_slots[task_id] = slot
	if _owner_ids[slot] != 0:
		var owner_id := int(_owner_ids[slot])
		if not _owner_tasks.has(owner_id): _owner_tasks[owner_id] = {}
		_owner_tasks[owner_id][task_id] = true
	_order.append(task_id)
	return task_id


func cancel(task_id: int) -> void:
	if task_id <= 0:
		return
	if _task_slots.has(task_id): _release_slot(int(_task_slots[task_id]))


func cancel_owner(owner: Object) -> void:
	if owner == null:
		return
	var owner_id := owner.get_instance_id()
	if not _owner_tasks.has(owner_id): return
	for task_id in _owner_tasks[owner_id].keys():
		cancel(int(task_id))


func _process(delta: float) -> void:
	var profiled := FrameProfiler.begin()
	_process_body(delta)
	FrameProfiler.finish(&"scheduler", profiled)


func _process_body(delta: float) -> void:
	# Tasks scheduled from an expiring callback are deferred to the next
	# scheduler tick, matching a newly-created SceneTreeTimer's frame boundary.
	if _processing: return
	_processing = true
	var diagnostic_start := DIAGNOSTICS.begin()
	# IDs survive slot reuse and cancellation from callbacks. Iterate only the
	# original prefix; compact once instead of shifting the array for each expiry.
	var count := _order.size()
	for order_index in count:
		var task_id := _order[order_index]
		if not _task_slots.has(task_id): continue
		var slot := int(_task_slots[task_id])
		var owner_id := int(_owner_ids[slot])
		var owner := instance_from_id(owner_id) if owner_id != 0 else null
		if owner_id != 0 and (not is_instance_valid(owner) or (owner is Node and (owner as Node).is_queued_for_deletion())):
			_release_slot(slot)
			continue
		if _run_when_paused[slot] == 0 and (get_tree().paused or bool(GameGlobal.get_runtime_flag("battle_runtime_paused", false))):
			continue
		_remaining[slot] -= delta
		if _remaining[slot] > 0.0:
			continue
		var callback := _callbacks[slot]
		_release_slot(slot)
		if callback.is_valid():
			DIAGNOSTICS.count(&"scheduled_callbacks")
			callback.call()
	var write := 0
	for task_id in _order:
		if _task_slots.has(task_id):
			_order[write] = task_id
			write += 1
	_order.resize(write)
	_process_combat_queue()
	_processing = false
	DIAGNOSTICS.finish(&"scheduler", diagnostic_start)


func _release_slot(slot: int) -> void:
	if slot < 0 or slot >= _active.size() or _active[slot] == 0:
		return
	_active[slot] = 0
	var task_id := int(_task_ids[slot])
	var owner_id := int(_owner_ids[slot])
	_task_slots.erase(task_id)
	if _owner_tasks.has(owner_id):
		_owner_tasks[owner_id].erase(task_id)
		if _owner_tasks[owner_id].is_empty(): _owner_tasks.erase(owner_id)
	_remaining[slot] = 0.0
	_owner_ids[slot] = 0
	_task_ids[slot] = 0
	_callbacks[slot] = Callable()
	_free_slots.append(slot)
