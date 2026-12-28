class_name LeaderboardManager
extends Node
## LeaderboardManager.cs. Attached below the Leaderboard UI canvas; its Awake runs when that canvas is first shown.

static var instance: LeaderboardManager

@export var leaderboard_id := "InfCube_Leaderboard"
@export var players_per_page := 25
@export var item_scene: PackedScene
@export var item_container := NodePath()
@export var page_text := NodePath()

var service := LeaderboardService.new()
var _current_page := 1
var _total_pages := 0
var _items: Array[UguiRect] = []
var _awake_done := false
var _waiting := 0


func _ready() -> void:
	var c := get_parent() as UguiCanvas
	c.visibility_changed.connect(_refresh)
	_refresh()


func _exit_tree() -> void:
	if instance == self:
		instance = null


func _refresh() -> void:
	if not (get_parent() as UguiCanvas).visible:
		return
	if not _awake_done:
		_awake_done = true
		instance = self
	_waiting += 1  # OnEnable: one waiting task per opening


func _process(_dt: float) -> void:
	while _waiting > 0 and service.is_ready():
		_waiting -= 1
		load_players(1)
		print("opened leaderboard")


func add_player_score(score: int) -> void:
	var r: Dictionary = await service.add_player_score(leaderboard_id, score)
	if r.ok:
		load_players(1)
		_current_page = 1
	else:
		print(r.error)


func load_players(page: int) -> void:
	var r: Dictionary = await service.get_scores("InfCube_Leaderboard", (page - 1) * players_per_page, players_per_page)
	if r.ok:
		clear_players()
		var box := get_node(item_container) as UguiRect
		for e: Dictionary in r.results:
			var item := item_scene.instantiate() as UguiRect
			box.add_child(item)
			(item.component(LeaderboardItem) as LeaderboardItem).initialize(e)
			_items.append(item)
		_total_pages = ceili(float(r.total) / float(r.limit))
		_current_page = page
	else:
		print(r.error)
	(get_node(page_text) as TmpText).text = "%d/%d" % [_current_page, _total_pages]


func clear_players() -> void:
	for i in _items:
		i.queue_free()
	_items.clear()
