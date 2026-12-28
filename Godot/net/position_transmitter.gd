class_name PositionTransmitter
extends Node
## PositionTransmitter.cs

@export var send_interval := 0.5

var _timer := 0.0


func _process(_delta: float) -> void:
	if SceneManager.game_state != 1:
		return
	if GameManager.instance.is_game_over:
		return
	_timer += UnityRuntime.delta_time
	if ConnectionManager.instance != null and Player.instance != null and _timer >= send_interval:
		_timer = 0.0
		ConnectionManager.instance.send_position(PositionPayload.new(Player.instance.unity_position))
