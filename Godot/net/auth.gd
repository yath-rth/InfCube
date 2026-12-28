class_name Auth
extends Node
## Auth.cs. The session is static, so it survives the scene reload after a match (the original lost it there while the
## server kept it, and the next login answered 409). It is refreshed while the game runs and closed when it quits.

signal authenticated(token: String, refresh_token: String, username: String)
signal auth_failed(message: String)

static var instance: Auth

@export var auth_ui: Node
@export var username_input: Node
@export var password_input: Node

## The backend's tokens last an hour, and only a token that is still valid can be refreshed
const REFRESH_INTERVAL := 600.0
const REFRESH_RETRY := 30.0
const QUIT_TIMEOUT := 2.0

var base_url := ServerConfig.http_url()
static var token := ""
static var refresh_token := ""
static var username := ""
static var _refresh_at := 0.0
static var _quitting := false
var _refreshing := false
var is_authenticated: bool:
	get: return token != ""


func _enter_tree() -> void:
	instance = self


func _ready() -> void:
	get_tree().auto_accept_quit = false
	if _quitting:  # the scene was reloaded while quit_game() waited
		get_tree().quit()


func _notification(what: int) -> void:
	if what == NOTIFICATION_WM_CLOSE_REQUEST:
		quit_game.call_deferred()  # no node can be added while the notification is passed on


func _process(_delta: float) -> void:
	if is_authenticated and not _refreshing and not _quitting and Time.get_unix_time_from_system() >= _refresh_at:
		refresh()


## Closes the session on the server first: it refuses a login while it still holds one.
func quit_game() -> void:
	if _quitting:
		return
	_quitting = true
	if is_authenticated:
		await _post("/auth/logout", "{}", ["Authorization: Bearer " + token], QUIT_TIMEOUT)
	get_tree().quit()


func _exit_tree() -> void:
	if instance == self:
		instance = null


func register(username_str: String, password_str: String) -> void:
	await _sign_in("/auth/register", "Register", username_str, password_str)


func login(username_str: String, password_str: String) -> void:
	await _sign_in("/auth/login", "Login", username_str, password_str)


func _sign_in(path: String, what: String, username_str: String, password_str: String) -> void:
	var body := "{\"username\":%s,\"password\":%s}" % [NetJson.string(username_str), NetJson.string(password_str)]
	var r := await _post(path, body)
	if r.error != "":
		push_warning("%s failed: %s" % [what, r.error])
		if what == "Login":
			push_warning("Response body: " + r.text)
		auth_failed.emit(r.error)
		return
	_read_tokens(r.text)
	username = username_str
	# the original also logs the token here
	print("%s successful" % what)
	authenticated.emit(token, refresh_token, username)
	UnityRuntime.set_active(auth_ui, false)


func logout() -> void:
	if token == "":
		push_warning("No active token to logout.")
		_clear_auth_state()
		return
	var r := await _post("/auth/logout", "{}", ["Authorization: Bearer " + token])
	if r.error != "":
		push_warning("Logout server call failed: %s - clearing local state anyway." % r.error)
	_clear_auth_state()
	UnityRuntime.set_active(auth_ui, true)


func refresh() -> void:
	if refresh_token == "":
		push_warning("No refresh token available.")
		_clear_auth_state()
		return
	_refreshing = true
	var old := token
	var r := await _post("/auth/refresh", "{\"token\":%s,\"refreshToken\":%s}" % [NetJson.string(token), NetJson.string(refresh_token)])
	_refreshing = false
	if token != old:  # logged out or signed in again meanwhile
		return
	if r.error == "":
		_read_tokens(r.text)
		return
	push_warning("Token refresh failed: " + r.error)
	if not r.answered:
		_refresh_at = Time.get_unix_time_from_system() + REFRESH_RETRY
		return
	_clear_auth_state()
	if SceneManager.game_state != 1:  # a running match ends with a reload, which shows the panel
		UnityRuntime.set_active(auth_ui, true)


func get_authenticated_game_url(original_ws_url: String) -> String:
	if token == "":
		return original_ws_url
	var url := original_ws_url if original_ws_url != "" else ConnectionManager.instance.url
	var sep := "&" if url.contains("?") else "?"
	return "%s%suserId=%s&token=%s" % [url, sep, username, token.uri_encode()]


# ── Button entry points ──

func on_login_button() -> void:
	if _fields_filled():
		login(username_input.get("text"), password_input.get("text"))


func on_register_button() -> void:
	if _fields_filled():
		register(username_input.get("text"), password_input.get("text"))


func on_logout_button() -> void:
	logout()


func _fields_filled() -> bool:
	if username_input.get("text") == "" or password_input.get("text") == "":
		push_warning("Username and password fields must be filled.")
		return false
	return true


# ── Helpers ──

## {error, text, answered}; `error` is worded like UnityWebRequest.error and empty on success
func _post(path: String, body: String, extra_headers: Array = [], timeout := 0.0) -> Dictionary:
	var request := HTTPRequest.new()
	request.timeout = timeout
	add_child(request)
	var headers := PackedStringArray(["Content-Type: application/json"])
	headers.append_array(PackedStringArray(extra_headers))
	if request.request(base_url + path, headers, HTTPClient.METHOD_POST, body) != OK:
		request.queue_free()
		return {"error": "Cannot connect to destination host", "text": "", "answered": false}
	var r: Array = await request.request_completed
	request.queue_free()
	var text: String = (r[3] as PackedByteArray).get_string_from_utf8()
	if r[0] != HTTPRequest.RESULT_SUCCESS:
		return {"error": "Cannot connect to destination host", "text": text, "answered": false}
	if r[1] >= 400:
		return {"error": "HTTP/1.1 %d %s" % [r[1], REASONS.get(r[1], "")], "text": text, "answered": true}
	return {"error": "", "text": text, "answered": true}


const REASONS := {400: "Bad Request", 401: "Unauthorized", 403: "Forbidden", 404: "Not Found", 409: "Conflict", 500: "Internal Server Error"}


func _read_tokens(text: String) -> void:
	var d: Variant = JSON.parse_string(text)
	token = str(d.get("token", "")) if d is Dictionary else ""
	refresh_token = str(d.get("refreshToken", "")) if d is Dictionary else ""
	_refresh_at = Time.get_unix_time_from_system() + REFRESH_INTERVAL


func _clear_auth_state() -> void:
	token = ""
	refresh_token = ""
	username = ""
	print("Auth state cleared.")
