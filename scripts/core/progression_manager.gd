class_name ProgressionManager
extends RefCounted
## Persistent win-count and 4-tier weapon unlock progression stored via ConfigFile
## (works cleanly on Desktop and Web IndexedDB user:// storage).

const DEFAULT_SAVE_PATH := "user://player_progress.cfg"
const SECTION := "progression"

var total_wins: int = 0
var unlocked_weapons: Array[String] = ["starter_carbine"]
var equipped_weapon_id: String = "starter_carbine"
var last_newly_unlocked: Array[String] = []
var save_enabled: bool = true
var unlocks_enforced: bool = GameConstants.WEAPON_UNLOCKS_ENFORCED
var save_path: String = DEFAULT_SAVE_PATH


func load_progress() -> void:
	if not save_enabled:
		return
	var cfg := ConfigFile.new()
	var err := cfg.load(save_path)
	if err != OK:
		_sync_unlocks_for_wins()
		return

	total_wins = maxi(0, int(cfg.get_value(SECTION, "total_wins", 0)))
	var saved_unlocked: Variant = cfg.get_value(SECTION, "unlocked_weapons", ["starter_carbine"])
	unlocked_weapons.clear()
	if saved_unlocked is Array:
		for raw_id in saved_unlocked:
			var wid := str(raw_id)
			if GameConstants.WEAPONS.has(wid) and not unlocked_weapons.has(wid):
				unlocked_weapons.append(wid)
	_sync_unlocks_for_wins()

	var saved_eq := str(cfg.get_value(SECTION, "equipped_weapon_id", "starter_carbine"))
	if is_weapon_unlocked(saved_eq):
		equipped_weapon_id = saved_eq
	else:
		equipped_weapon_id = "starter_carbine"


func save_progress() -> void:
	if not save_enabled:
		return
	var cfg := ConfigFile.new()
	cfg.set_value(SECTION, "total_wins", total_wins)
	cfg.set_value(SECTION, "unlocked_weapons", unlocked_weapons)
	cfg.set_value(SECTION, "equipped_weapon_id", equipped_weapon_id)
	cfg.save(save_path)


func reset_progress() -> void:
	total_wins = 0
	unlocked_weapons = ["starter_carbine"]
	equipped_weapon_id = "starter_carbine"
	last_newly_unlocked.clear()
	if save_enabled:
		save_progress()


func record_victory() -> Array[String]:
	total_wins += 1
	var newly := _sync_unlocks_for_wins()
	last_newly_unlocked = newly.duplicate()
	save_progress()
	return newly


func is_weapon_unlocked(id: String) -> bool:
	if not GameConstants.WEAPONS.has(id):
		return false
	if not unlocks_enforced:
		return true
	return unlocked_weapons.has(id)


func equip_weapon(id: String) -> bool:
	if not is_weapon_unlocked(id):
		return false
	equipped_weapon_id = id
	save_progress()
	return true


func get_snapshot() -> Dictionary:
	var effective_unlocked: Array[String] = []
	if not unlocks_enforced:
		for wid in GameConstants.WEAPON_ORDER:
			effective_unlocked.append(wid)
	else:
		effective_unlocked = unlocked_weapons.duplicate()
	return {
		"total_wins": total_wins,
		"unlocked": effective_unlocked,
		"equipped": equipped_weapon_id,
		"newly_unlocked": last_newly_unlocked.duplicate(),
		"unlocks_enforced": unlocks_enforced,
	}


func _sync_unlocks_for_wins() -> Array[String]:
	var newly: Array[String] = []
	if not unlocked_weapons.has("starter_carbine"):
		unlocked_weapons.append("starter_carbine")
	for wid in GameConstants.WEAPON_ORDER:
		var wcfg := GameConstants.get_weapon_config(wid)
		var req := int(wcfg.get("unlock_wins", 0))
		if total_wins >= req and not unlocked_weapons.has(wid):
			unlocked_weapons.append(wid)
			newly.append(wid)
	return newly
