class_name RandomVal
## Weighted pick. Not referenced by the scene.


class WeightedVal:
	var type: int
	var weight: int

	func _init(type1: int, weight1: int) -> void:
		type = type1
		weight = weight1


static func get_random_val(val_list: Array[WeightedVal]) -> int:
	var total_weight := 0
	for item in val_list:
		total_weight += item.weight
	var rnd := randi_range(1, maxi(total_weight, 1))
	var processed := 0
	for item in val_list:
		processed += item.weight
		if rnd <= processed:
			return item.type
	return 0
