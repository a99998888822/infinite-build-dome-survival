extends RefCounted
class_name WeaponUpgradeRules

const RARITIES := ["common", "uncommon", "rare", "epic", "mythic", "legendary"]


static func gold_cost(upgrade: Dictionary) -> int:
	return 2 * (10 + maxi(0, RARITIES.find(str(upgrade.get("rarity", "common")))) * 5)
