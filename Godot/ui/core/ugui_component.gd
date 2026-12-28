class_name UguiComponent
extends Node
## A MonoBehaviour attached to a UguiRect (its parent node). Runs awake/on_enable/on_disable with Unity's rules:
## nothing happens while the object is inactive, a disabled component only gets awake.

@export var component_enabled := true

var rect: UguiRect
var _awake_done := false
var _on := false


func _enter_tree() -> void:
	rect = get_parent() as UguiRect
	rect.register_component(self)


func _exit_tree() -> void:
	if _on:
		_on = false
		_on_disable()
	if rect:
		if rect.visibility_changed.is_connected(_refresh):
			rect.visibility_changed.disconnect(_refresh)
		rect.unregister_component(self)


func _ready() -> void:
	if not rect.visibility_changed.is_connected(_refresh):
		rect.visibility_changed.connect(_refresh)
	_refresh()


func is_on() -> bool:
	return _on


func _refresh() -> void:
	var active := rect.is_visible_in_tree()
	if active and not _awake_done:
		_awake_done = true
		_awake()
	var now := active and component_enabled
	if now != _on:
		_on = now
		if now:
			_on_enable()
		else:
			_on_disable()


func _awake() -> void:
	pass


func _on_enable() -> void:
	pass


func _on_disable() -> void:
	pass
