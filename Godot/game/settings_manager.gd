class_name SettingsManager
extends Node
## settingsManager.cs: holds the three (all-zero) difficulty modes; nothing reads them.

static var instance: SettingsManager

@export var modes: Array[GameSettings] = []


func _enter_tree() -> void:
	instance = self


func _exit_tree() -> void:
	if instance == self:
		instance = null
