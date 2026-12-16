extends Node2D


func _ready() -> void:
	var player := get_node("FinanceSafeRoom/PlayerRoot") as PlayerController
	player.action_animator.apply_display_scale(1.5)
	player.keyboard_movement = false
	if DisplayServer.get_name() != "headless":
		return
	var start := player.position
	player.request_move(start + Vector2(100, 0))
	for frame in 25:
		await get_tree().physics_frame
	var moved := player.position.x > start.x + 10
	print("FINANCE_PREVIEW player_scale=", player.sprite.scale, " moved=", moved)
	get_tree().quit(0 if moved and player.sprite.scale.is_equal_approx(Vector2(1.5, 1.5)) else 1)
