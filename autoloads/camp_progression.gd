extends Node

signal state_loaded(success: bool)
signal state_changed
signal building_changed(building_id: String)

const SCHEMA_VERSION: int = 2
const PROFILE_ID: String = "profile_01"
const SAVE_DIR: String = "user://saves"
const SAVE_PATH: String = "user://saves/profile_01.json"
const BACKUP_PATH: String = "user://saves/profile_01.backup.json"
const TEMP_PATH: String = "user://saves/profile_01.tmp.json"
const LEGACY_SAVE_PATH: String = "user://camp_progression.json"
# The camp coin field is retired. A stored balance converts once into Talent
# Points at one percent, capped so an old fortune cannot skip the talent tree.
const LEGACY_CAMP_CONVERSION: int = 100
const MAX_LEGACY_TALENT_POINTS: int = 1000
# Removed purchase routes. Keep only historical IDs and prices for save refunds.
const RETIRED_UPGRADE_OPTIONS: Dictionary = {
	"camp_upgrade_damage_percent_melee": {"cost": 200, "max_level": 5},
	"camp_upgrade_attack_speed_melee": {"cost": 200, "max_level": 5},
	"camp_upgrade_crit_chance_melee": {"cost": 300, "max_level": 5},
	"camp_upgrade_crit_damage_melee": {"cost": 300, "max_level": 5},
	"camp_upgrade_luck": {"cost": 800, "max_level": 10},
	"camp_upgrade_relic_drop_rate": {"cost": 500, "max_level": 5},
	"camp_upgrade_on_kill_heal": {"cost": 500, "max_level": 2},
	# Branches dropped by the 2026-12-01 talent redesign. Their levels refund at
	# the price the old tree charged, then the retired balance converts once.
	"camp_upgrade_load_capacity": {"cost": 500, "max_level": 5},
	"camp_upgrade_weapon_attack_speed": {"cost": 300, "max_level": 10},
	"camp_upgrade_control_power_ranged": {"cost": 600, "max_level": 5},
}
# Options whose maximum level was lowered after release. Levels above the new cap
# are refunded at their historical purchase price and clamped, so a repeated load
# refunds nothing (same idempotency contract as RETIRED_UPGRADE_OPTIONS).
const REDUCED_UPGRADE_MAX_LEVELS: Dictionary = {
	"camp_upgrade_shop_offer_count": {"cost": 1200, "max_level": 3},
}
const DEFAULT_VOLUME_SETTINGS: Dictionary = {
	"master_volume": 100,
	"bgm_volume": 100,
	"sfx_volume": 100,
}

var state: Dictionary = {}
var _loaded: bool = false
var _transient_session_active: bool = false
var _transient_session_snapshot: Dictionary = {}
var _account_key := ""
var account_save_root := "user://saves/accounts"


func _ready() -> void:
	# Opt-in test/capture sessions must be isolated before autoload save migration.
	var recording_launch := false
	for arg in OS.get_cmdline_args():
		if arg.replace("\\", "/").ends_with("scenes/debug/recording_studio.tscn"): recording_launch = true
	if OS.get_cmdline_user_args().has("--transient-session") or recording_launch:
		begin_transient_session()
		return
	_reset_state()
	if DataRegistry.has_table("camp_buildings"):
		reload_state()
	else:
		DataRegistry.data_ready.connect(_on_data_ready)


func _on_data_ready(_load_success: bool) -> void:
	reload_state()


func reload_state() -> bool:
	if _transient_session_active:
		return true
	_reset_state()
	var loaded_state: Dictionary = _build_default_state()
	var saved_state: Dictionary = _load_saved_state()
	if not saved_state.is_empty():
		loaded_state = _merge_state(loaded_state, saved_state)
	state = loaded_state
	_sync_unlocks_from_config()
	_loaded = true
	save_state()
	state_loaded.emit(true)
	state_changed.emit()
	return true


func begin_transient_session() -> void:
	if _transient_session_active:
		return
	_transient_session_snapshot = {
		"state": state.duplicate(true),
		"loaded": _loaded,
	}
	_transient_session_active = true
	state = _build_default_state()
	_sync_unlocks_from_config()


func end_transient_session() -> void:
	if not _transient_session_active:
		return
	var snapshot_state: Variant = _transient_session_snapshot.get("state", {})
	if snapshot_state is Dictionary:
		state = (snapshot_state as Dictionary).duplicate(true)
	else:
		_reset_state()
	_loaded = bool(_transient_session_snapshot.get("loaded", false))
	_transient_session_snapshot.clear()
	_transient_session_active = false
	state_changed.emit()


func save_state() -> bool:
	if _transient_session_active:
		return true
	if state.is_empty():
		_reset_state()
	if not _ensure_save_directory():
		return false
	var save_path := _account_path(".json") if not _account_key.is_empty() else SAVE_PATH
	var backup_path := _account_path(".backup.json") if not _account_key.is_empty() else BACKUP_PATH
	var temp_path := _account_path(".tmp.json") if not _account_key.is_empty() else TEMP_PATH
	var serialized_state := JSON.stringify(_sanitize_state(state), "  ")
	var temp_file := FileAccess.open(temp_path, FileAccess.WRITE)
	if temp_file == null:
		push_error("[CampProgression] failed to open temp save file: %s" % temp_path)
		return false
	temp_file.store_string(serialized_state)
	temp_file.flush()
	var write_error := temp_file.get_error()
	temp_file = null
	if write_error != OK:
		DirAccess.remove_absolute(temp_path)
		return false
	if FileAccess.file_exists(save_path):
		var backup_file := FileAccess.open(backup_path, FileAccess.WRITE)
		if backup_file == null:
			push_warning("[CampProgression] failed to open backup file: %s" % backup_path)
		else:
			backup_file.store_string(FileAccess.get_file_as_string(save_path))
			backup_file = null
		var remove_error := DirAccess.remove_absolute(save_path)
		if remove_error != OK:
			push_error("[CampProgression] failed to replace save file: %s" % save_path)
			DirAccess.remove_absolute(temp_path)
			return false
	var rename_error := DirAccess.rename_absolute(temp_path, save_path)
	if rename_error != OK:
		push_error("[CampProgression] failed to finalize save file: %s" % save_path)
		if FileAccess.file_exists(backup_path):
			var restore_file := FileAccess.open(save_path, FileAccess.WRITE)
			if restore_file != null:
				restore_file.store_string(FileAccess.get_file_as_string(backup_path))
		DirAccess.remove_absolute(temp_path)
		return false
	return true


func is_loaded() -> bool:
	return _loaded


func get_state() -> Dictionary:
	return _sanitize_state(state)


func is_transient_session() -> bool:
	return _transient_session_active


func _account_path(suffix: String) -> String:
	return account_save_root.path_join(_account_key + suffix)


func activate_cloud_account(key: String, import_legacy: bool) -> bool:
	# Desktop keeps its historical paths. Account IDs are hashed by the caller.
	if _transient_session_active or key.length() != 64 or not key.is_valid_hex_number(false):
		return false
	var old_key := _account_key
	var old_state := state.duplicate(true)
	_account_key = key
	var saved := _read_state_file(_account_path(".json"))
	if not saved.is_empty() and not valid_cloud_progress(saved): saved = {}
	if saved.is_empty(): saved = _read_state_file(_account_path(".backup.json"))
	if not saved.is_empty() and not valid_cloud_progress(saved): saved = {}
	# A corrupt account cache must not become an empty cloud upload.
	if saved.is_empty() and (FileAccess.file_exists(_account_path(".json")) or FileAccess.file_exists(_account_path(".backup.json"))):
		_account_key = old_key
		return false
	if saved.is_empty() and import_legacy:
		saved = _load_legacy_state()
	state = _merge_state(_build_default_state(), saved)
	state["settings"] = old_state.get("settings", DEFAULT_VOLUME_SETTINGS).duplicate(true)
	var device_settings := ConfigFile.new()
	if device_settings.load(account_save_root.path_join("device_volume.cfg")) == OK:
		for setting_key in DEFAULT_VOLUME_SETTINGS:
			state["settings"][setting_key] = clampi(int(device_settings.get_value("volume", setting_key, state["settings"][setting_key])), 0, 100)
	_sync_unlocks_from_config()
	if not save_state():
		_account_key = old_key
		state = old_state
		return false
	_loaded = true
	state_changed.emit()
	return true


func cloud_progress() -> Dictionary:
	var result := get_state()
	result.erase("settings")
	return result


func has_cloud_progress() -> bool:
	var progress := cloud_progress()
	var defaults := _sanitize_state(_build_default_state())
	defaults.erase("settings")
	return progress != defaults


func valid_cloud_progress(value: Variant) -> bool:
	if not value is Dictionary or value.get("profile_id") != PROFILE_ID:
		return false
	var raw_version: Variant = value.get("schema_version", 0)
	if not (raw_version is int or raw_version is float):
		return false
	var version := int(raw_version)
	if version < 1 or version > SCHEMA_VERSION:
		return false
	if not value.get("currencies") is Dictionary:
		return false
	var currencies: Dictionary = value.get("currencies")
	# Older archives still carry the retired camp coin balance, which converts on load.
	var balance: Variant = currencies.get("talent_points", currencies.get("camp_currency"))
	if not _valid_cloud_number(balance):
		return false
	for field in ["building_levels", "upgrade_levels", "run_settlements"]:
		if not value.get(field) is Dictionary or value[field].size() > 100000:
			return false
		for id in value[field]:
			if not id is String or id.length() > 256 or not _valid_cloud_number(value[field][id]): return false
	return true


func _valid_cloud_number(value: Variant) -> bool:
	return (value is int or value is float) and is_finite(float(value)) \
		and value >= 0 and value <= 2147483647 and float(value) == floor(float(value))


func restore_cloud_progress(progress: Dictionary) -> bool:
	if _transient_session_active or not valid_cloud_progress(progress): return false
	var before := state.duplicate(true)
	state = _merge_state(_build_default_state(), progress)
	state["settings"] = before.get("settings", DEFAULT_VOLUME_SETTINGS).duplicate(true)
	_sync_unlocks_from_config()
	if not save_state():
		state = before
		return false
	state_changed.emit()
	return true


func get_building_records() -> Array:
	if not DataRegistry.has_table("camp_buildings"):
		return []
	return DataRegistry.get_table("camp_buildings")


func get_building_record(building_id: String) -> Dictionary:
	return DataRegistry.get_record("camp_buildings", building_id)


func get_building_unlock_condition(building_id: String) -> Dictionary:
	var record := get_building_record(building_id)
	if record.is_empty():
		return {}
	var condition: Variant = record.get("unlock_condition", {})
	return condition if condition is Dictionary else {}


func is_building_initially_unlocked(building_id: String) -> bool:
	var record := get_building_record(building_id)
	if record.is_empty():
		return false
	return bool(record.get("initial_unlocked", false))


func is_building_release_locked(building_id: String) -> bool:
	return bool(get_building_record(building_id).get("release_locked", false))


func get_building_level(building_id: String) -> int:
	return int(state.get("building_levels", {}).get(building_id, 0))


func has_unlock(unlock_id: String) -> bool:
	for record in get_building_records():
		if not (record is Dictionary):
			continue
		var building_level := get_building_level(str(record.get("id", "")))
		var levels: Variant = record.get("levels", {})
		if not (levels is Dictionary):
			continue
		for level_key in levels.keys():
			if int(str(level_key)) > building_level:
				continue
			for effect in levels[level_key]:
				if effect is Dictionary and str(effect.get("unlock", "")) == unlock_id:
					return true
	return false


func is_building_unlocked(building_id: String) -> bool:
	return get_building_level(building_id) > 0


func get_building_display_state(building_id: String) -> String:
	if is_building_unlocked(building_id) or is_building_initially_unlocked(building_id):
		return "unlocked"
	return "ruins"


func can_purchase_building_unlock(building_id: String) -> bool:
	if is_building_release_locked(building_id):
		return false
	if is_building_unlocked(building_id) or is_building_initially_unlocked(building_id):
		return false
	var condition := get_building_unlock_condition(building_id)
	if condition.is_empty():
		return false
	if condition.has("currency") and str(condition.get("currency", "")) != "camp_currency":
		return false
	if not condition.has("cost"):
		return false
	return get_talent_points() >= int(condition.get("cost", 0))


func purchase_building_unlock(building_id: String) -> bool:
	if not can_purchase_building_unlock(building_id):
		return false
	var condition := get_building_unlock_condition(building_id)
	var cost := int(condition.get("cost", 0))
	_set_talent_points_value(get_talent_points() - cost)
	var building_levels: Dictionary = state.get("building_levels", {})
	building_levels[building_id] = maxi(int(building_levels.get(building_id, 0)), 1)
	state["building_levels"] = building_levels
	_sync_unlocks_from_config()
	_save_and_notify(building_id)
	return true


func get_building_max_level(building_id: String) -> int:
	var record := get_building_record(building_id)
	if record.is_empty():
		return 1
	var levels: Variant = record.get("levels", {})
	if levels is Dictionary and not levels.is_empty():
		var max_level := 1
		for level_key in levels.keys():
			max_level = maxi(max_level, int(str(level_key)))
		return max_level
	return 1


func get_building_upgrade_cost(building_id: String, target_level: int = -1) -> int:
	var record := get_building_record(building_id)
	if record.is_empty():
		return 0
	var current_level := get_building_level(building_id)
	var resolved_target_level := target_level if target_level > 0 else current_level + 1
	var costs: Variant = record.get("building_upgrade_costs", {})
	if costs is Dictionary:
		return maxi(0, int((costs as Dictionary).get(str(resolved_target_level), 0)))
	return 0


func can_purchase_building_upgrade(building_id: String) -> bool:
	if is_building_release_locked(building_id):
		return false
	var current_level := get_building_level(building_id)
	var max_level := get_building_max_level(building_id)
	if current_level <= 0 or current_level >= max_level:
		return false
	return get_talent_points() >= get_building_upgrade_cost(building_id, current_level + 1)


func set_building_level(building_id: String, level: int) -> bool:
	var record := get_building_record(building_id)
	if record.is_empty():
		return false
	var clamped_level := clampi(level, 0, get_building_max_level(building_id))
	if clamped_level <= 0:
		return false
	var building_levels: Dictionary = state.get("building_levels", {})
	if building_levels.get(building_id, -1) == clamped_level:
		return true
	building_levels[building_id] = clamped_level
	state["building_levels"] = building_levels
	_sync_unlocks_from_config()
	_save_and_notify(building_id)
	return true


func upgrade_building(building_id: String) -> bool:
	if is_building_release_locked(building_id):
		return false
	var current_level := get_building_level(building_id)
	if current_level <= 0:
		return false
	var max_level := get_building_max_level(building_id)
	if current_level >= max_level:
		return false
	var cost := get_building_upgrade_cost(building_id, current_level + 1)
	if get_talent_points() < cost:
		return false
	_set_talent_points_value(get_talent_points() - cost)
	return set_building_level(building_id, current_level + 1)


func get_upgrade_option_level(option_id: String) -> int:
	return int(state.get("upgrade_levels", {}).get(option_id, 0))


func get_upgrade_cost(option_id: String, target_level: int = -1) -> int:
	var option := get_upgrade_option_record(option_id)
	if option.is_empty():
		return 0
	var current_level := get_upgrade_option_level(option_id)
	var resolved_target_level := target_level if target_level > 0 else current_level + 1
	return maxi(0, int(option.get("cost", 0))) * maxi(1, resolved_target_level)


func get_upgrade_option_record(option_id: String) -> Dictionary:
	for record in get_building_records():
		if not (record is Dictionary):
			continue
		for option in record.get("upgrade_options", []):
			if option is Dictionary and str(option.get("id", "")) == option_id:
				return option
	return {}


func get_upgrade_option_parent_building_id(option_id: String) -> String:
	for record in get_building_records():
		if not (record is Dictionary):
			continue
		var building_id := str(record.get("id", ""))
		if building_id.is_empty():
			continue
		for option in record.get("upgrade_options", []):
			if option is Dictionary and str(option.get("id", "")) == option_id:
				return building_id
	return ""


func get_weapon_unlock_option_id(weapon_id: String) -> String:
	# Talent-gated weapons declare their unlock node in weapons.json; a weapon
	# without the field is available from the start of the run.
	if not DataRegistry.has_table("weapons"):
		return ""
	var weapon := DataRegistry.get_record("weapons", weapon_id)
	return str(weapon.get("talent_unlock", "")).strip_edges()


func is_weapon_unlocked(weapon_id: String) -> bool:
	var option_id := get_weapon_unlock_option_id(weapon_id)
	if option_id.is_empty():
		return true
	if get_upgrade_option_record(option_id).is_empty():
		return false
	return get_upgrade_option_level(option_id) > 0


func get_weapon_unlock_weapon_id(option_id: String) -> String:
	var option := get_upgrade_option_record(option_id)
	if option.is_empty() or str(option.get("feature", "")) != "unlock_weapon":
		return ""
	return str(option.get("weapon_id", ""))


func get_locked_weapon_ids() -> Array[String]:
	var locked: Array[String] = []
	if not DataRegistry.has_table("weapons"):
		return locked
	for record in DataRegistry.get_table("weapons"):
		if not (record is Dictionary):
			continue
		var weapon_id := str(record.get("id", ""))
		if not weapon_id.is_empty() and not is_weapon_unlocked(weapon_id):
			locked.append(weapon_id)
	return locked


func get_run_start_level_bonus() -> int:
	# 议事大厅 raises the opening level once per unlocked tier instead of a
	# single double-level unlock, so the two levels stay separately priced.
	var bonus := 0
	if has_unlock("run_start_level_one"):
		bonus += 1
	if has_unlock("run_start_level_two"):
		bonus += 1
	return bonus


func is_upgrade_visible(option_id: String) -> bool:
	# A branch node appears as soon as the node before it is owned: the facility
	# only has to stand (level 1) and every `requires_upgrade` ancestor needs one
	# bought level. Facility tiers no longer hide branches.
	# Follow the whole chain defensively: invalid/cyclic data must never unlock a purchase.
	var owner := get_upgrade_option_parent_building_id(option_id)
	if owner.is_empty() or is_building_release_locked(owner) or not is_building_unlocked(owner):
		return false
	var visited: Dictionary = {}
	var cursor := option_id
	while not cursor.is_empty():
		if visited.has(cursor) or get_upgrade_option_parent_building_id(cursor) != owner:
			return false
		visited[cursor] = true
		var record := get_upgrade_option_record(cursor)
		if record.is_empty():
			return false
		cursor = str(record.get("requires_upgrade", ""))
		if not cursor.is_empty() and get_upgrade_option_level(cursor) < 1:
			return false
	return true


func can_purchase_upgrade(option_id: String) -> bool:
	var option := get_upgrade_option_record(option_id)
	if option.is_empty() or not is_upgrade_visible(option_id):
		return false
	if get_upgrade_option_parent_building_id(option_id).is_empty():
		return false
	if option.has("currency") and str(option.get("currency", "")) != "camp_currency":
		return false
	var current_level := get_upgrade_option_level(option_id)
	if current_level >= int(option.get("max_level", 0)):
		return false
	return get_talent_points() >= get_upgrade_cost(option_id)


func purchase_upgrade(option_id: String) -> bool:
	if not can_purchase_upgrade(option_id):
		return false
	var option := get_upgrade_option_record(option_id)
	var cost := get_upgrade_cost(option_id)
	_set_talent_points_value(get_talent_points() - cost)
	var upgrade_levels: Dictionary = state.get("upgrade_levels", {})
	upgrade_levels[option_id] = get_upgrade_option_level(option_id) + 1
	state["upgrade_levels"] = upgrade_levels
	_save_and_notify(option_id)
	return true


func reset_upgrade_options_and_refund() -> int:
	var refund := 0
	var upgrade_levels: Dictionary = state.get("upgrade_levels", {})
	for record in get_building_records():
		if not (record is Dictionary):
			continue
		for option in record.get("upgrade_options", []):
			if not (option is Dictionary):
				continue
			var option_id := str(option.get("id", ""))
			var option_level := int(upgrade_levels.get(option_id, 0))
			for purchased_level in range(1, option_level + 1):
				refund += get_upgrade_cost(option_id, purchased_level)
	state["upgrade_levels"] = {}
	_set_talent_points_value(get_talent_points() + refund)
	_save_and_notify("reset_upgrade_options")
	return refund


func get_talent_points() -> int:
	var currencies: Variant = state.get("currencies", {})
	if currencies is Dictionary:
		return maxi(int((currencies as Dictionary).get("talent_points", 0)), 0)
	return 0


func set_talent_points(amount: int) -> void:
	_set_talent_points_value(amount)
	_save_and_notify("talent_points")


func add_talent_points(amount: int) -> void:
	set_talent_points(get_talent_points() + amount)


## Deprecated camp coin accessors. The field itself is retired, but the talent
## tree still spends through these names, so they read and write the single
## spendable Talent Point balance until that page is reworked.
func get_camp_currency() -> int:
	return get_talent_points()


func set_camp_currency(amount: int) -> void:
	set_talent_points(amount)


func add_camp_currency(amount: int) -> void:
	add_talent_points(amount)


func apply_run_settlement(talent_points_gain: int, run_id: String = "") -> bool:
	var amount := maxi(talent_points_gain, 0)
	var receipts: Dictionary = state.get("run_settlements", {}).duplicate(true)
	if not run_id.is_empty() and receipts.has(run_id): return int(receipts[run_id]) == amount
	var before := state.duplicate(true)
	_set_talent_points_value(get_talent_points() + amount)
	if not run_id.is_empty(): receipts[run_id] = amount
	state["run_settlements"] = receipts
	if not save_state():
		state = before
		return false
	state_changed.emit()
	return true


func get_volume_setting(setting_key: String, default_value: int = 100) -> int:
	var sanitized_key := setting_key.strip_edges()
	if sanitized_key.is_empty() or not DEFAULT_VOLUME_SETTINGS.has(sanitized_key):
		return default_value
	var settings: Dictionary = state.get("settings", {})
	return int(settings.get(sanitized_key, default_value))


func set_volume_setting(setting_key: String, volume_percent: int) -> void:
	var sanitized_key := setting_key.strip_edges()
	if sanitized_key.is_empty() or not DEFAULT_VOLUME_SETTINGS.has(sanitized_key):
		return
	var settings: Dictionary = state.get("settings", {})
	settings[sanitized_key] = clampi(volume_percent, 0, 100)
	state["settings"] = settings
	if not _transient_session_active:
		save_state()
		if not _account_key.is_empty():
			var device_settings := ConfigFile.new()
			for key in DEFAULT_VOLUME_SETTINGS: device_settings.set_value("volume", key, settings.get(key, 100))
			if device_settings.save(account_save_root.path_join("device_volume.cfg")) != OK:
				push_warning("[CampProgression] failed to save device audio settings")
	state_changed.emit()


func get_volume_settings() -> Dictionary:
	return _sanitize_settings_dictionary(state.get("settings", {}))


func get_outgame_modifiers() -> Array:
	var modifiers: Array = []
	for record in get_building_records():
		if not (record is Dictionary):
			continue
		var building_id := str(record.get("id", ""))
		var building_level := get_building_level(building_id)
		if building_level <= 0:
			continue
		modifiers.append_array(_collect_building_level_modifiers(record, building_level))
		modifiers.append_array(_collect_upgrade_option_modifiers(record))
	return modifiers


func get_building_texture_path(building_id: String) -> String:
	return "res://assets/sprites/camp/buildings/unlocked/%s.png" % building_id


func get_building_ruins_texture_path(building_id: String) -> String:
	return "res://assets/sprites/camp/buildings/ruins/%s_ruins.png" % building_id


func _build_default_state() -> Dictionary:
	var building_levels: Dictionary = {}
	for record in get_building_records():
		if not (record is Dictionary):
			continue
		var building_id := str(record.get("id", ""))
		if building_id.is_empty():
			continue
		building_levels[building_id] = 1 if bool(record.get("initial_unlocked", false)) else 0
	return {
		"schema_version": SCHEMA_VERSION,
		"profile_id": PROFILE_ID,
		"currencies": {
			"talent_points": 0,
		},
		"building_levels": building_levels,
		"upgrade_levels": {},
		"settings": DEFAULT_VOLUME_SETTINGS.duplicate(true),
	}


func _load_saved_state() -> Dictionary:
	if not _account_key.is_empty():
		var account_state := _read_state_file(_account_path(".json"))
		return _read_state_file(_account_path(".backup.json")) if account_state.is_empty() else account_state
	return _load_legacy_state()


func _load_legacy_state() -> Dictionary:
	var saved_state := _read_state_file(SAVE_PATH)
	if saved_state.is_empty():
		saved_state = _read_state_file(BACKUP_PATH)
	if saved_state.is_empty() and FileAccess.file_exists(LEGACY_SAVE_PATH):
		saved_state = _read_state_file(LEGACY_SAVE_PATH)
	return saved_state


func _read_state_file(file_path: String) -> Dictionary:
	if not FileAccess.file_exists(file_path):
		return {}
	var raw_text := FileAccess.get_file_as_string(file_path)
	var parsed: Variant = JSON.parse_string(raw_text)
	if parsed is Dictionary:
		return parsed
	push_warning("[CampProgression] invalid save file, fallback to defaults: %s" % file_path)
	return {}


func _merge_state(default_state: Dictionary, saved_state: Dictionary) -> Dictionary:
	var merged: Dictionary = default_state.duplicate(true)
	if saved_state.has("schema_version"):
		merged["schema_version"] = int(saved_state.get("schema_version", SCHEMA_VERSION))
	if saved_state.has("profile_id"):
		merged["profile_id"] = str(saved_state.get("profile_id", PROFILE_ID))
	if saved_state.has("building_levels"):
		var building_levels: Dictionary = merged.get("building_levels", {}).duplicate(true)
		var saved_building_levels := _sanitize_string_int_dictionary(saved_state.get("building_levels", {}))
		for key in saved_building_levels.keys():
			building_levels[key] = int(saved_building_levels[key])
		merged["building_levels"] = building_levels
	if saved_state.has("upgrade_levels"):
		merged["upgrade_levels"] = _sanitize_string_int_dictionary(saved_state.get("upgrade_levels", {}))
	var currencies: Dictionary = merged.get("currencies", {}).duplicate(true)
	if saved_state.has("currencies") and saved_state["currencies"] is Dictionary:
		var saved_currencies: Dictionary = saved_state["currencies"]
		if saved_currencies.has("talent_points"):
			currencies["talent_points"] = maxi(int(saved_currencies.get("talent_points", 0)), 0)
		if saved_currencies.has("camp_currency"):
			# Retired balance; _sanitize_state converts it exactly once.
			currencies["camp_currency"] = maxi(int(saved_currencies.get("camp_currency", 0)), 0)
	elif saved_state.has("camp_currency"):
		currencies["camp_currency"] = maxi(int(saved_state.get("camp_currency", 0)), 0)
	merged["currencies"] = currencies
	if saved_state.has("settings"):
		merged["settings"] = _sanitize_settings_dictionary(saved_state.get("settings", {}))
	merged["run_settlements"] = _sanitize_string_int_dictionary(saved_state.get("run_settlements", {}))
	return _sanitize_state(merged)


func _sync_unlocks_from_config() -> void:
	var building_levels: Dictionary = state.get("building_levels", {})
	var changed := true
	while changed:
		changed = false
		for record in get_building_records():
			if not (record is Dictionary):
				continue
			var building_id := str(record.get("id", ""))
			if building_id.is_empty():
				continue
			if int(building_levels.get(building_id, 0)) > 0:
				continue
			if _unlock_condition_met(record, building_levels):
				building_levels[building_id] = 1
				changed = true
	state["building_levels"] = building_levels


func _unlock_condition_met(record: Dictionary, building_levels: Dictionary) -> bool:
	var condition: Variant = record.get("unlock_condition", {})
	if not (condition is Dictionary):
		return false
	var building_id := str(condition.get("building", ""))
	if building_id.is_empty():
		return false
	var required_level := int(condition.get("level", 1))
	return int(building_levels.get(building_id, 0)) >= required_level


func _collect_building_level_modifiers(record: Dictionary, building_level: int) -> Array:
	var modifiers: Array = []
	var levels: Variant = record.get("levels", {})
	if not (levels is Dictionary):
		return modifiers
	var building_id := str(record.get("id", ""))
	for level_key in levels.keys():
		var target_level := int(str(level_key))
		if target_level <= 0 or target_level > building_level:
			continue
		var effects: Variant = levels[level_key]
		if not (effects is Array):
			continue
		for effect in effects:
			if not (effect is Dictionary):
				continue
			if not effect.has("stat"):
				continue
			modifiers.append(_effect_to_modifier(effect, "camp", "%s_level_%d" % [building_id, target_level]))
	return modifiers


func _collect_upgrade_option_modifiers(record: Dictionary) -> Array:
	var modifiers: Array = []
	var building_id := str(record.get("id", ""))
	for option in record.get("upgrade_options", []):
		if not (option is Dictionary):
			continue
		if str(option.get("stat", "")).is_empty():
			continue
		var option_id := str(option.get("id", ""))
		var option_level := get_upgrade_option_level(option_id)
		if option_level <= 0:
			continue
		var effect := {
			"stat": str(option.get("stat", "")),
			"value": float(option.get("value_per_level", 0.0)) * option_level,
		}
		modifiers.append(_effect_to_modifier(effect, "camp", "%s_%s" % [building_id, option_id]))
	return modifiers


func _effect_to_modifier(effect: Dictionary, source_type: String, source_id: String) -> Dictionary:
	return {
		"id": "mod_%s_%s_%s" % [source_type, source_id, str(effect.get("stat", "stat"))],
		"source_type": source_type,
		"source_id": source_id,
		"target_scope": "player",
		"stat": str(effect.get("stat", "")),
		"operation": "add_flat",
		"value": float(effect.get("value", 0.0)),
		"duration": -1,
		"stack_rule": "unique",
	}


func _sanitize_state(raw_state: Dictionary) -> Dictionary:
	var result: Dictionary = {
		"schema_version": SCHEMA_VERSION,
		"profile_id": PROFILE_ID,
		"currencies": {
			"talent_points": 0,
		},
		"building_levels": {},
		"upgrade_levels": {},
		"settings": DEFAULT_VOLUME_SETTINGS.duplicate(true),
	}
	if raw_state.has("profile_id"):
		result["profile_id"] = str(raw_state.get("profile_id", PROFILE_ID))
	if raw_state.has("building_levels"):
		result["building_levels"] = _sanitize_string_int_dictionary(raw_state.get("building_levels", {}))
	if raw_state.has("upgrade_levels"):
		result["upgrade_levels"] = _sanitize_string_int_dictionary(raw_state.get("upgrade_levels", {}))
	var legacy_camp := 0
	if raw_state.has("currencies") and raw_state["currencies"] is Dictionary:
		var raw_currencies: Dictionary = raw_state["currencies"]
		result["currencies"]["talent_points"] = maxi(int(raw_currencies.get("talent_points", 0)), 0)
		legacy_camp = maxi(int(raw_currencies.get("camp_currency", 0)), 0)
	elif raw_state.has("camp_currency"):
		legacy_camp = maxi(int(raw_state.get("camp_currency", 0)), 0)
	if raw_state.has("talent_points"):
		result["currencies"]["talent_points"] = maxi(int(raw_state.get("talent_points", 0)), 0)
	if raw_state.has("settings"):
		result["settings"] = _sanitize_settings_dictionary(raw_state.get("settings", {}))
	result["run_settlements"] = _sanitize_string_int_dictionary(raw_state.get("run_settlements", {}))
	# Refunds land in the retired balance first so a single conversion rule can
	# never turn an old purchase refund into a full-price Talent Point windfall.
	legacy_camp += _refund_retired_upgrade_options(result)
	legacy_camp += _refund_reduced_upgrade_levels(result)
	_convert_legacy_camp_currency(result, legacy_camp)
	_refund_bank_talents(result)
	return result


func _refund_bank_talents(migrated: Dictionary) -> void:
	var levels: Dictionary = migrated.upgrade_levels
	var costs := {"camp_upgrade_initial_principal": 10, "camp_upgrade_interest_rate": 12}
	for talent_id: String in costs:
		for level in range(1, clampi(int(levels.get(talent_id, 0)), 0, 5) + 1):
			migrated.currencies.talent_points += int(costs[talent_id]) * level
		levels.erase(talent_id)


func _refund_reduced_upgrade_levels(migrated: Dictionary) -> int:
	var levels: Dictionary = migrated.get("upgrade_levels", {})
	var refund := 0
	for option_id in REDUCED_UPGRADE_MAX_LEVELS:
		if not levels.has(option_id):
			continue
		var capped_option: Dictionary = REDUCED_UPGRADE_MAX_LEVELS[option_id]
		var new_max_level := maxi(0, int(capped_option.max_level))
		var purchased_levels := maxi(0, int(levels[option_id]))
		if purchased_levels <= new_max_level:
			continue
		# Purchase cost is linear: level N cost the option price multiplied by N.
		for purchased_level in range(new_max_level + 1, purchased_levels + 1):
			refund += int(capped_option.cost) * purchased_level
		levels[option_id] = new_max_level
	return refund


func _refund_retired_upgrade_options(migrated: Dictionary) -> int:
	var levels: Dictionary = migrated.get("upgrade_levels", {})
	var refund := 0
	for option_id in RETIRED_UPGRADE_OPTIONS:
		if not levels.has(option_id):
			continue
		var old_option: Dictionary = RETIRED_UPGRADE_OPTIONS[option_id]
		var purchased_levels := clampi(int(levels[option_id]), 0, int(old_option.max_level))
		for purchased_level in range(1, purchased_levels + 1):
			refund += int(old_option.cost) * purchased_level
		levels.erase(option_id)
	# Erasing the legacy IDs makes repeated loads/saves idempotent. Remaining
	# upgrades keep their levels; removed upgrades return their full purchase cost.
	return refund


func _convert_legacy_camp_currency(migrated: Dictionary, legacy_camp: int) -> void:
	## One-time conversion: the retired camp coin field pays one percent as
	## Talent Points and is capped, then the old key disappears from the save so
	## repeating the migration can never pay twice.
	var currencies: Dictionary = migrated.get("currencies", {})
	var converted := mini(MAX_LEGACY_TALENT_POINTS, int(float(maxi(0, legacy_camp)) / float(LEGACY_CAMP_CONVERSION)))
	currencies.erase("camp_currency")
	currencies["talent_points"] = maxi(0, int(currencies.get("talent_points", 0))) + converted
	migrated["currencies"] = currencies


func _sanitize_string_int_dictionary(value: Variant) -> Dictionary:
	var result: Dictionary = {}
	if not (value is Dictionary):
		return result
	for key in value.keys():
		result[str(key)] = maxi(int(value[key]), 0)
	return result


func _sanitize_settings_dictionary(value: Variant) -> Dictionary:
	var result: Dictionary = DEFAULT_VOLUME_SETTINGS.duplicate(true)
	if not (value is Dictionary):
		return result
	for key in DEFAULT_VOLUME_SETTINGS.keys():
		if value.has(key):
			result[key] = clampi(int(value.get(key, result[key])), 0, 100)
	return result


func _set_talent_points_value(amount: int) -> void:
	var currencies: Dictionary = state.get("currencies", {})
	currencies.erase("camp_currency")
	currencies["talent_points"] = maxi(amount, 0)
	state["currencies"] = currencies


func _ensure_save_directory() -> bool:
	var error := DirAccess.make_dir_recursive_absolute(account_save_root if not _account_key.is_empty() else SAVE_DIR)
	if error != OK and error != ERR_ALREADY_EXISTS:
		push_error("[CampProgression] failed to create save directory: %s" % SAVE_DIR)
		return false
	return true


func _reset_state() -> void:
	state = _build_default_state()


func _save_and_notify(source_id: String) -> void:
	if not _transient_session_active:
		save_state()
	state_changed.emit()
	if not source_id.is_empty() and source_id.begins_with("camp_"):
		building_changed.emit(source_id)
