class_name LeaderboardItem
extends UguiComponent

@export var name_txt := NodePath()
@export var rank_txt := NodePath()
@export var score_txt := NodePath()


func initialize(entry: Dictionary) -> void:
	(get_node(name_txt) as TmpText).text = str(entry.player_name)
	(get_node(rank_txt) as TmpText).text = str(entry.rank)
	# LeaderboardEntry.Score is a double: whole numbers print without decimals.
	var v := float(entry.score)
	(get_node(score_txt) as TmpText).text = str(int(v)) if v == floorf(v) else str(v)
