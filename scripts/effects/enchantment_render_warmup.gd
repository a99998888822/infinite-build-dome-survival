extends RefCounted
## First-use render warmup for shared element reaction cues.

const REACTION_VISUAL = preload("res://scripts/effects/element_reaction_visual.gd")
const REACTION_TEXT = preload("res://scripts/effects/element_reaction_text.gd")

const REACTION_KINDS: Array[String] = ["steam", "conduct", "freeze", "wet_spread"]


static func prepare(parent: Node2D) -> void:
	if parent == null or not parent.is_inside_tree():
		return
	for kind in REACTION_KINDS:
		REACTION_VISUAL.spawn(parent, kind, parent.global_position)
		REACTION_TEXT.spawn(parent, kind, parent.global_position)
