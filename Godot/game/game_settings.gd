class_name GameSettings
extends Resource
## Settings.cs ("Difficulty Modes"). Easy, Medium and Hard are all zero in the original.

@export_range(0, 10) var min_speed := 0.0
@export_range(0, 10) var max_speed := 0.0
@export_range(0, 1) var speed_increment := 0.0
@export var time_btw_spawns := 0.0
