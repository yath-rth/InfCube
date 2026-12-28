class_name PointsManager
extends Node
## PointsManager.cs. Disabled in the scene, but it only uses Awake and direct calls, so it works all the same.

const SAVE_ID := "PointsManager"

signal coin_added(coins: int)
signal score_added(score: int)

static var instance: PointsManager

@export var high_score := 0

var score := 0
var last_score := 0
var all_coins := 0
var _coins := 0


func _enter_tree() -> void:
	instance = self
	score = 0


func _exit_tree() -> void:
	if instance == self:
		instance = null


func add_coin() -> void:
	_coins += 1
	all_coins += 1
	coin_added.emit(_coins)


func remove_coins(coins: int) -> void:
	all_coins -= coins


func add_score(value: int) -> void:
	score += value
	score_added.emit(score)
	if score > high_score:
		high_score = score


func load_data(data: Dictionary) -> void:
	high_score = int(data.get("highScore", 0))
	last_score = int(data.get("score", 0))
	all_coins = int(data.get("AllCoins", 0))


func save_data() -> Dictionary:
	return {"AllCoins": all_coins, "score": score, "highScore": high_score}
