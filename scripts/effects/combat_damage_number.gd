extends Label
class_name CombatDamageNumber
## Pooled display state. The label, rather than its victim, owns its budget slot.
##
## DamageNumberLayer may draw this number instead of the label; the drawing
## parameters are copied here on acquire so that layer never queries the theme
## per number per frame.
var active := false
var origin := Vector2.ZERO
var critical := false
## Set only while DamageNumberLayer draws this number; the label text stays empty
## so the label submits nothing of its own.
var display_text := ""
var font: Font
var font_size := 18
var color := Color.WHITE
var outline_color := Color(0.01, 0.01, 0.015, 0.98)
var outline_size := 3

func release() -> void:
	if not active: return
	active = false
	EnemyController.release_damage_number()

func _exit_tree() -> void:
	release()
