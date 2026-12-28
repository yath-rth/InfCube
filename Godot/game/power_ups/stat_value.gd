class_name StatValue
extends Resource

@export var stat: Stats.StatTypes
@export var value := 0


static func make(p_stat: Stats.StatTypes, p_value: int) -> StatValue:
	var s := StatValue.new()
	s.stat = p_stat
	s.value = p_value
	return s
