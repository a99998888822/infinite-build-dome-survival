extends "res://scripts/tests/enemy_chase_stuck_repro.gd"
## Harder-blocking sweep: solid fences, an offset gate and a walled pocket.
##
## Same production battle, geometry and enemy as the base harness, but every case
## here blocks the straight line with a real fence instead of a single prop that
## the enemy merely grazes. `big_rock4` is the single-obstacle control.
##
## Exit code 1 means at least one enemy never reached the player.

const ROW_Y := 0.0


func _tag() -> String:
	return "ENEMY_BLOCKING_SWEEP"


func _trial_sets() -> void:
	await _run_wall_cases()
	await _run_overlapping_padding_cases()
	await _run_gate_case()
	await _run_pocket_case()
	await _run_big_rock_case()


func _row(count: int, spacing: float) -> Array:
	var offsets := []
	for index in count:
		offsets.append(Vector2((index - (count - 1) * 0.5) * spacing, ROW_Y))
	return offsets


## Rocks are 96x40 world, so a 60 px spacing welds them into one fence.
func _run_wall_cases() -> void:
	for count in [3, 5, 9, 15]:
		await _build_props(_row(count, 60.0))
		await _trial("wall%d_solid" % count, Vector2(0, -320), Vector2(0, 160), 2000, true)
		await _clear_props()


func _run_overlapping_padding_cases() -> void:
	await _build_props([Vector2(-75, 0), Vector2(75, 0)])
	await _trial("between_padded_rocks", Vector2(0, -10), Vector2(0, -180), 1500, true)
	await _clear_props()


## A 96 px gate at x=0. The enemy starts in front of the left segment and the
## player stands behind the right segment, so the gate is wide enough to walk
## through but is not on the line to the player.
func _run_gate_case() -> void:
	var offsets := []
	for index in 11:
		var x := (index - 5) * 96.0
		if is_zero_approx(x): continue
		offsets.append(Vector2(x, ROW_Y))
	await _build_props(offsets)
	await _trial("fence_gate_offline", Vector2(-260, -220), Vector2(420, 180), 1800, true)
	await _clear_props()


## Three walls closed on the player's approach side; the only way in is the
## far opening. Nothing to route around: the fence must be circumnavigated.
func _run_pocket_case() -> void:
	var offsets := []
	for index in 7: offsets.append(Vector2(-100, -90 + index * 30.0))
	for index in 4:
		offsets.append(Vector2(-100 + index * 60.0, -125))
		offsets.append(Vector2(-100 + index * 60.0, 100))
	await _build_props(offsets)
	await _trial("pocket_u", Vector2(-420, 0), Vector2(0, 0), 1800, true)
	await _clear_props()


## Control: one obviously blocking rock, four times the shipped size.
func _run_big_rock_case() -> void:
	await _build_props([Vector2.ZERO], 4.0)
	await _trial("big_rock_scale4", Vector2(0, -320), Vector2(0, 160), 1500, true)
	await _trial("player_hugging_rock", Vector2(0, -220), Vector2(0, 20), 1500, true, true)
	await _clear_props()
