class_name MatchMaking
extends Node
## MatchMaking.cs. `matchmakingUI` is not assigned in the scene, so the original throws where it is hidden:
## after a 60 s timeout the search flag stays set and no new search can start until the scene is reloaded.

const TIMEOUT := 60.0
const POLL := 0.5

static var instance: MatchMaking

@export var matchmaking_ui: Node
@export var found_ui: Node
## 60 in the original; tests shorten it
var timeout := TIMEOUT

var is_searching := false
var _opponent_found := false
## StopCoroutine: a loop whose number is no longer current ends at its next step
var _run := 0


func _enter_tree() -> void:
	instance = self


func _exit_tree() -> void:
	if instance == self:
		instance = null


func start_search() -> void:
	if is_searching:
		push_warning("Already searching for a match - ignoring duplicate StartSearch call.")
		return
	if not Auth.instance.is_authenticated:
		push_warning("Sign in before searching for a match.")
		return
	is_searching = true
	_run += 1
	_matchmaking_loop(_run)


func _matchmaking_loop(run: int) -> void:
	var connection := ConnectionManager.instance
	_opponent_found = false

	if not connection.is_connected_to_server:
		await connection.connect_to_server()
		if run != _run:
			return

	print("Starting search for opponent")
	connection.send_message(ClientMessage.new(MessageTypes.JOIN, connection.room_id, connection.player_id))

	var elapsed := 0.0
	while not _opponent_found and elapsed < timeout:
		elapsed += POLL
		await UnityRuntime.instance.wait_for_seconds(self, POLL)
		if run != _run:
			return

	if not _opponent_found:
		print("Matchmaking timed out")
		if not _hide_ui():
			return
		is_searching = false
		return

	print("Opponent found")
	is_searching = false
	SceneManager.instance.game()


func opponent_found() -> void:
	_opponent_found = true


## False where the original's SetActive on the unassigned object throws and aborts the caller
func _hide_ui() -> bool:
	if matchmaking_ui == null:
		push_warning("UnassignedReferenceException: matchmakingUI of MatchMaking has not been assigned")
		return false
	UnityRuntime.set_active(matchmaking_ui, false)
	return true


## Not wired to any button or key in the scene
func cancel_search() -> void:
	_run += 1
	is_searching = false
	ConnectionManager.instance.disconnect_socket()
	_hide_ui()
