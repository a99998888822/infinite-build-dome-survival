extends RefCounted

const CARD_ELEMENTS := {
	"program_chain_lightning": "electric", "program_ice_spike": "ice",
}
const EFFECT_ELEMENTS := {
	"lightning": "electric", "electric_spark": "electric",
	"ice": "ice", "ice_spike": "ice", "fire": "fire",
	"water": "water", "light": "light", "dark": "dark",
}
# Edge, body, accent, highlight. All colors keep the atlas alpha.
const COLORS := {
	"ice": [Color("#2a5378"), Color("#4c9dc9"), Color("#81d9f4"), Color("#ddfaff")],
	"electric": [Color("#463082"), Color("#8667db"), Color("#d2b3ff"), Color("#fff5ce")],
	"fire": [Color("#6d2924"), Color("#cc592d"), Color("#ffa354"), Color("#ffe8b2")],
	"water": [Color("#224a76"), Color("#327fac"), Color("#65c8e5"), Color("#caf4ff")],
	"light": [Color("#675027"), Color("#bb8b37"), Color("#f6d078"), Color("#fffae1")],
	"dark": [Color("#332443"), Color("#67437c"), Color("#a36caf"), Color("#e4bbed")],
}
const ARROW := preload("res://assets/effects/approved_weapons/arrow.png")
const DAGGER := preload("res://assets/sprites/weapons/effects/camp_dagger_slash.png")
const ARROW_COLORS := {
	0x747f59: 0, 0x856340: 1, 0x9fa573: 2, 0xbfc6b0: 3,
}
const DAGGER_COLORS := {0x879b9a: 1, 0xbdc9b9: 2, 0xecebd3: 3}

static var _textures: Dictionary = {}


static func first_element(cards: Array[Dictionary]) -> String:
	for card in cards:
		var id := str(card.get("base_item_id", ""))
		if CARD_ELEMENTS.has(id):
			return CARD_ELEMENTS[id]
		for effect in card.get("effect_ids", []):
			if EFFECT_ELEMENTS.has(effect):
				return EFFECT_ELEMENTS[effect]
	return ""


static func arrow_texture(element: String) -> Texture2D:
	return _remap(ARROW, ARROW_COLORS, element)


static func dagger_texture(element: String) -> Texture2D:
	return _remap(DAGGER, DAGGER_COLORS, element)


static func _remap(texture: Texture2D, indices: Dictionary, element: String) -> Texture2D:
	if not COLORS.has(element):
		return texture
	var key := [texture, element]
	if _textures.has(key):
		return _textures[key]
	var image := texture.get_image()
	if image == null or image.is_empty():
		return texture
	if image.is_compressed() and image.decompress() != OK:
		return texture
	var colors: Array = COLORS[element]
	for y in image.get_height():
		for x in image.get_width():
			var pixel := image.get_pixel(x, y)
			var rgb := pixel.to_rgba32() >> 8
			if pixel.a > 0.0 and indices.has(rgb):
				image.set_pixel(x, y, Color(colors[indices[rgb]], pixel.a))
	var result := ImageTexture.create_from_image(image)
	_textures[key] = result
	return result
