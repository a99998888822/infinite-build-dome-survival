extends RefCounted
class_name TalentTestSupport
## Test-only shortcuts for the talent tree. Never call this from gameplay code.

const WEAPON_UNLOCK_OPTIONS: Array[String] = [
	"camp_upgrade_unlock_meteor_flail",
	"camp_upgrade_unlock_furnace",
	"camp_upgrade_unlock_copper_lamp",
	"camp_upgrade_unlock_mutant_tentacle",
	"camp_upgrade_unlock_kunyu_tome",
	"camp_upgrade_unlock_plasma_cannon",
]


static func grant_weapon_talent_unlocks() -> void:
	# Call only inside CampProgression.begin_transient_session().
	var levels: Dictionary = CampProgression.state.get("upgrade_levels", {})
	for option_id in WEAPON_UNLOCK_OPTIONS:
		levels[option_id] = 1
	CampProgression.state["upgrade_levels"] = levels


static func revoke_weapon_talent_unlocks() -> void:
	var levels: Dictionary = CampProgression.state.get("upgrade_levels", {})
	for option_id in WEAPON_UNLOCK_OPTIONS:
		levels.erase(option_id)
	CampProgression.state["upgrade_levels"] = levels
