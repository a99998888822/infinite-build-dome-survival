extends RefCounted
class_name UiIconSheet
## One runtime image for the small meta-UI glyphs and the main-menu button skins.
##
## Every glyph is Picxel-reduced to 36 px and packed 1:1 on the 1920x1080 canvas:
## the settlement rows and the menu entries draw it at 36, while the talent-point
## hero draws the same region at 2x (72) because it anchors a tall block. Packing,
## pixel checks and the JSON manifest live in scripts/tools/build_ui_icon_sheet.py;
## keep REGIONS in sync with the manifest, the reviewable source of truth.

const SHEET: Texture2D = preload("res://assets/ui/shared/ui_icon_sheet.png")
const MANIFEST_PATH := "res://assets/ui/shared/ui_icon_sheet.json"
const STAT_SIZE := 36
const TOTAL_SIZE := 36
const TOTAL_DISPLAY := 72
const MENU_SIZE := 36
const REGIONS := {
	"icon.waves": Rect2(2, 2, 36, 36),
	"icon.gold": Rect2(40, 2, 36, 36),
	"icon.max_hit": Rect2(78, 2, 36, 36),
	"icon.damage": Rect2(116, 2, 36, 36),
	"icon.talent_points": Rect2(154, 2, 36, 36),
	"icon.menu_battle": Rect2(2, 42, 36, 36),
	"icon.menu_talent": Rect2(40, 42, 36, 36),
	"icon.menu_settings": Rect2(78, 42, 36, 36),
	"icon.menu_quit": Rect2(116, 42, 36, 36),
	"button.normal": Rect2(2, 90, 320, 78),
	"button.hover": Rect2(2, 172, 320, 78),
	"button.focus": Rect2(2, 254, 320, 78),
}


static func stat_size() -> int:
	return STAT_SIZE


static func total_size() -> int:
	return TOTAL_SIZE


static func total_display_size() -> int:
	return TOTAL_DISPLAY


static func menu_size() -> int:
	return MENU_SIZE


static func has_region(id: String) -> bool:
	return REGIONS.has(id)


static func region(id: String) -> Rect2:
	var rect: Variant = REGIONS.get(id)
	return rect if rect is Rect2 else Rect2()


static func atlas(id: String) -> AtlasTexture:
	## A fresh view of one region; callers own the instance and may reassign it.
	var texture := AtlasTexture.new()
	texture.atlas = SHEET
	texture.region = region(id)
	return texture
