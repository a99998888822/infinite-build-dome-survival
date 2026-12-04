extends RefCounted
class_name RunSettlement
## Frozen receipt: both presentation and persistent award use this single calculation.
##
## Four lines pay Talent Points, then one outcome multiplier is applied once:
## waves cleared pay points_per_wave x difficulty x waves, gold, the largest
## single hit and total damage each pay a gradient scaled by 0.5 + difficulty x 0.5.
## Gradients start at a low first tier and step slowly (gold and total damage
## grow by 1.5 per extra digit, the ladder by 2.5 per step), so an early run
## still pays and a late run does not run away with the tree.
## A run never pays twice for the same counter: one number per line, one receipt.

const CONFIG_PATH := "res://data_config/run_settlement.json"
const DEFAULT_OUTCOME_MULTIPLIERS := {"defeat": 0.6, "victory": 1.0, "retreat": 0.6}
const DEFAULT_DIFFICULTY_BASE := 0.5
const DEFAULT_DIFFICULTY_PER_TIER := 0.5
## Display and receipt order: waves, gold, largest single hit, total damage.
const COMPONENT_KEYS: Array[String] = ["waves", "gold", "max_hit", "damage"]


static func configuration() -> Dictionary:
	var data: Variant = JSON.parse_string(FileAccess.get_file_as_string(CONFIG_PATH))
	return data if data is Dictionary else {}


static func gradients_of(config: Dictionary) -> Dictionary:
	var gradients: Variant = config.get("gradients", {})
	return gradients if gradients is Dictionary else {}


static func gradient_of(config: Dictionary, key: String) -> Dictionary:
	var gradients := gradients_of(config)
	var gradient: Variant = gradients.get(key, {})
	return gradient if gradient is Dictionary else {}


static func difficulty_section(config: Dictionary) -> Dictionary:
	var difficulty: Variant = config.get("difficulty", {})
	return difficulty if difficulty is Dictionary else {}


static func points_per_wave(config: Dictionary) -> int:
	## Every cleared wave pays this many points on top of the difficulty tier, so
	## the line still pays something to a run that never builds a big number.
	var waves: Variant = config.get("waves", {})
	if waves is Dictionary:
		return maxi(1, int((waves as Dictionary).get("points_per_wave", 1)))
	return 1


static func difficulty_tier(config: Dictionary, difficulty_id: String) -> int:
	var id := BattleDifficulty.normalize(difficulty_id)
	var tiers: Variant = difficulty_section(config).get("tiers", {})
	if tiers is Dictionary and (tiers as Dictionary).has(id):
		return maxi(1, int((tiers as Dictionary)[id]))
	return maxi(1, BattleDifficulty.IDS.find(id) + 1)


static func difficulty_factor(config: Dictionary, tier: int) -> float:
	var difficulty := difficulty_section(config)
	var base := float(difficulty.get("base_factor", DEFAULT_DIFFICULTY_BASE))
	var per_tier := float(difficulty.get("per_tier", DEFAULT_DIFFICULTY_PER_TIER))
	return maxf(0.0, base + per_tier * float(maxi(1, tier)))


static func digit_count(value: int) -> int:
	## Decimals of the absolute value; zero still reads as a single digit.
	var remaining := absi(value)
	var digits := 1
	while remaining >= 10:
		remaining /= 10
		digits += 1
	return digits


static func gradient_points(value: int, gradient: Dictionary) -> int:
	## Two gradient shapes pay the four lines:
	##  - "digits" (gold, total damage): nothing below the first paying digit
	##    count, then a fixed multiplier per extra digit.
	##  - "ladder" (largest single hit): value_step multiples of first_value, each
	##    reached tier adding points_increment points.
	if str(gradient.get("mode", "digits")) == "ladder":
		return ladder_points(value, gradient)
	var first_digits := int(gradient.get("first_digit_count", 0))
	var base_points := float(gradient.get("base_points", 0.0))
	var step_multiplier := float(gradient.get("step_multiplier", 1.0))
	var digits := digit_count(value)
	if first_digits <= 0 or digits < first_digits or base_points <= 0.0:
		return 0
	var points := base_points
	for _step in maxi(0, digits - first_digits):
		points *= step_multiplier
	return roundi(points)


static func ladder_points(value: int, gradient: Dictionary) -> int:
	## Threshold ladder for the largest single hit. The ladder climbs in
	## value_step multiples of first_value; every climbed tier adds
	## points_increment points. There is deliberately no cap: the line keeps
	## paying for a bigger hit, but each extra tier is worth a smaller share of
	## the line than the one before it, so it stays comparable with the digit
	## gradients instead of running away with the receipt.
	## "round": "up" (default) pays the tier a value is heading towards, so
	## 100..200 shares one tier; "down" only pays a tier once it is reached.
	## gate_value holds the first paying number; below it the line pays nothing.
	var amount := float(maxi(0, value))
	var first_value := maxf(0.0, float(gradient.get("first_value", 0.0)))
	var gate := maxf(0.0, float(gradient.get("gate_value", first_value)))
	var base_points := maxf(0.0, float(gradient.get("base_points", 0.0)))
	var value_step := maxf(1.0, float(gradient.get("value_step", 1.0)))
	var increment := maxf(0.0, float(gradient.get("points_increment", 0.0)))
	if first_value <= 0.0 or base_points <= 0.0 or amount < gate:
		return 0
	var round_up := str(gradient.get("round", "up")) != "down"
	var tier := 0
	while tier < 64:
		var edge := first_value * pow(value_step, float(tier))
		var climbed := amount > edge if round_up else amount >= edge * value_step
		if not climbed:
			break
		tier += 1
	return roundi(base_points + increment * float(tier))


static func component_points(config: Dictionary, key: String, value: int, tier: int) -> int:
	## The waves line is the only one that is already linear in difficulty; it is
	## paid per cleared wave before the tier is applied.
	if key == "waves":
		return maxi(0, value) * maxi(1, tier) * points_per_wave(config)
	var factor := difficulty_factor(config, tier)
	return roundi(factor * float(gradient_points(value, gradient_of(config, key))))


static func build(statistics: Dictionary, victory: bool, difficulty_id: String = BattleDifficulty.DEFAULT_ID, retreated: bool = false) -> Dictionary:
	var config := configuration()
	var report := statistics.duplicate(true)
	var waves := maxi(0, int(statistics.get("waves", 0)))
	var combat_gold := maxi(0, int(statistics.get("gold", 0)))
	var interest := maxi(0, int(statistics.get("interest", 0)))
	# "Gold earned" counts picked-up combat gold and bank interest; shop gifts,
	# loans and sales never reach these two counters.
	var gold := combat_gold + interest
	var max_hit := maxi(0, int(statistics.get("max_hit", 0)))
	var damage := maxi(0, int(statistics.get("damage", 0)))
	var tier := difficulty_tier(config, difficulty_id)
	var values: Array[int] = [waves, gold, max_hit, damage]
	var tiers: Array[int] = [0,
		gradient_points(gold, gradient_of(config, "gold")),
		gradient_points(max_hit, gradient_of(config, "max_hit")),
		gradient_points(damage, gradient_of(config, "damage"))]
	var contributions: Array[int] = []
	for index in COMPONENT_KEYS.size():
		var key := COMPONENT_KEYS[index]
		contributions.append(component_points(config, key, values[index], tier))
	report["values"] = values
	report["gold"] = gold
	report["combat_gold"] = combat_gold
	report["interest"] = interest
	report["gradients"] = tiers
	report["contributions"] = contributions
	report["base_talent_points"] = contributions[0] + contributions[1] + contributions[2] + contributions[3]
	report["difficulty_id"] = BattleDifficulty.normalize(difficulty_id)
	report["difficulty_tier"] = tier
	report["difficulty_factor"] = difficulty_factor(config, tier)
	var outcomes: Dictionary = config.get("outcome_multipliers", DEFAULT_OUTCOME_MULTIPLIERS)
	var outcome := "retreat" if retreated else ("victory" if victory else "defeat")
	var outcome_multiplier := float(outcomes.get(outcome, 1.0))
	report["outcome"] = outcome
	report["outcome_multiplier"] = outcome_multiplier
	report["reward_multiplier"] = outcome_multiplier
	report["talent_points"] = roundi(float(report.base_talent_points) * outcome_multiplier)
	report["victory"] = victory and not retreated
	report["reaction"] = ""
	if not retreated:
		if bool(statistics.get("has_advice", false)):
			report["reaction"] = ("victory_" if victory else "death_") + ("followed" if bool(statistics.get("followed", false)) else "refused")
		else:
			report["reaction"] = "victory_followed" if victory else "death_no_advice"
	report["paid"] = false
	return report
