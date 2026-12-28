class_name ConnectionManager
extends Node
## ConnectionManager.cs on top of WebSocketPeer. Kept from the original: a refused connection leaves the search
## waiting forever, `is_connected_to_server` never goes back to false, and "opponent_disconnected" is ignored.

signal message_received(message: ServerMessage)

static var instance: ConnectionManager

@export var player_prefab: PackedScene
@export var room_id_text: Node
@export var room_id := "testing"

var url := ServerConfig.ws_url()
var player_id := ""
var is_connected_to_server := false
var remote_players: Array[NetworkPlayer] = []
var pending_turns: Array[InputPayload] = []

var _ws: WebSocketPeer
var _ws_opened := false
var _ws_closed := false
var _closing := false
var _has_player_id := false
## never set in the original either
var _has_joined := false


func _enter_tree() -> void:
	instance = self


func _exit_tree() -> void:
	if instance == self:
		instance = null
	# OnApplicationQuit: close politely
	if _ws != null and _ws.get_ready_state() == WebSocketPeer.STATE_OPEN:
		_ws.close(1000)
		_ws.poll()


func disconnect_socket() -> void:
	if _ws == null:
		push_warning("NullReferenceException: Disconnect without a socket")
		return
	if _ws.get_ready_state() == WebSocketPeer.STATE_OPEN:
		_closing = true
		_ws.close(1000)


func connect_to_server() -> void:
	if _ws != null:
		return
	is_connected_to_server = false
	if not Auth.instance.is_authenticated:
		return
	_ws = WebSocketPeer.new()
	_ws.inbound_buffer_size = 1 << 20
	_ws.handshake_headers = PackedStringArray(["Authorization: Bearer " + Auth.instance.token])
	_ws_opened = false
	_ws_closed = false
	_closing = false
	_ws.connect_to_url(url)
	await UnityRuntime.instance.wait_until(self, func() -> bool: return is_connected_to_server)


func _is_open() -> bool:
	return _ws != null and _ws.get_ready_state() == WebSocketPeer.STATE_OPEN


func send_message(msg: ClientMessage) -> void:
	if _ws == null:
		push_warning("SendMessage called but ws is null - not connected yet")
		return
	if not _is_open():
		push_warning("SendMessage called but socket state is %d" % _ws.get_ready_state())
		return
	_ws.send_text(msg.to_json())


func _process(_delta: float) -> void:
	_poll()
	if room_id_text != null:
		room_id_text.set("text", room_id)


func _poll() -> void:
	if _ws == null:
		return
	_ws.poll()
	var state := _ws.get_ready_state()
	if state == WebSocketPeer.STATE_OPEN and not _ws_opened:
		_ws_opened = true
		is_connected_to_server = true
		print("WebSocket connected")
	while _ws != null and _ws.get_available_packet_count() > 0:
		var message := ServerMessage.parse(_ws.get_packet().get_string_from_utf8())
		if message != null:
			_on_message(message)
	if state == WebSocketPeer.STATE_CLOSED and not _ws_closed:
		_ws_closed = true
		if not _ws_opened:
			push_warning("WS Error: Unable to connect to the remote server")
		print("WS Closed")
		if _closing:  # only Disconnect() forgets the socket
			_has_joined = false
			_ws = null


func send_move_input(side: int) -> void:
	if _has_player_id and _is_open():
		send_message(ClientMessage.new(MessageTypes.INPUT, room_id, player_id,
			InputPayload.new(side, PathSpawner.instance.get_current_tile(), Player.instance.unity_position)))


func send_map_over() -> void:
	if _has_player_id and _is_open():
		send_message(ClientMessage.new(MessageTypes.MAP_OVER, room_id, player_id))


func send_position(payload: PositionPayload) -> void:
	if _has_player_id and _is_open():
		send_message(ClientMessage.new(MessageTypes.POSITION, room_id, player_id, payload))


func _make_player(pos: Vector3) -> NetworkPlayer:
	var p: NetworkPlayer = player_prefab.instantiate()
	p.position = Unity.flip(pos)
	get_parent().add_child(p)
	remote_players.append(p)
	return p


func handle_welcome(payload: WelcomePayload) -> void:
	player_id = payload.player_id
	_has_player_id = true
	Player.instance.set_speed(payload.start_speed)
	var remote: NetworkPlayer = null
	if not _has_joined and player_prefab != null:
		remote = _make_player(Player.instance.unity_position + Vector3(0, -1, 0) + Vector3(0, 0, 1))
		remote.set_speed(payload.start_speed)
	PathSpawner.instance.initialize(payload.path, remote)
	MatchMaking.instance.opponent_found()


func _handle_update(payload: UpdatePayload) -> void:
	Player.instance.set_speed(payload.speed)
	for i in payload.players.size() - 1:
		if i < remote_players.size():
			remote_players[i].set_speed(payload.speed)
		elif player_prefab != null:
			_make_player(payload.players[i].position)
	while remote_players.size() > payload.players.size():
		var extra: NetworkPlayer = remote_players.pop_back()
		# Destroy(extra) removes only the script in the original, leaving a frozen cube
		extra.set_process(false)
		extra.set_physics_process(false)


func process_turn(network_player: NetworkPlayer) -> void:
	if pending_turns.is_empty():
		return
	network_player.handle_turn(pending_turns.pop_front())


func _on_message(msg: ServerMessage) -> void:
	match msg.type:
		MessageTypes.WELCOME:
			handle_welcome(WelcomePayload.from_dict(msg.payload))
		MessageTypes.UPDATE:
			_handle_update(UpdatePayload.from_dict(msg.payload))
		MessageTypes.PLAYER_MOVE:
			pending_turns.append(InputPayload.from_dict(msg.payload))
		MessageTypes.NEW_MAP:
			PathSpawner.instance.update_path(NewMapPayload.from_dict(msg.payload).extension)
		MessageTypes.GAME_OVER:
			GameManager.instance.on_player_died()
	message_received.emit(msg)
