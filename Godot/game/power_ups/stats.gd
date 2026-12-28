class_name Stats
extends Resource
## Stats.cs. No asset or scene uses it.

enum StatTypes { HITPOINTS, SPEED, DAMAGE, MAXHITPOINTS, ATTACK_COOLDOWN }

@export var default_stats: Array[StatValue] = []
@export var applied_upgrades: Array[StatValue] = []


func get_stat(stat: StatTypes) -> int:
	for item in default_stats:
		if item.stat == stat:
			var value := item.value
			for upgrade in applied_upgrades:
				if upgrade.stat == stat:
					value += upgrade.value
			return value
	push_error("Not found stat: %s in %s" % [StatTypes.find_key(stat), resource_name])
	return -1


func set_stat(stat: StatTypes, value: int) -> void:
	for item in default_stats:
		if item.stat == stat:
			item.value = value
			return
	push_error("Stat not found: %s" % StatTypes.find_key(stat))


func unlock_upgrade(upgrade: StatValue) -> void:
	if not applied_upgrades.has(upgrade):
		applied_upgrades.append(upgrade)


func reset_upgrades() -> void:
	applied_upgrades.clear()
