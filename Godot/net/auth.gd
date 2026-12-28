class_name Auth
extends Node
## Auth.cs. The tokens live in this node, which a scene reload destroys: after every match the player is logged out
## in the client while the server still holds the session, so the next login answers 409. Kept from the original.

signal authenticated(token: String, refresh_token: String, username: String)
signal auth_failed(message: String)

static var instance: Auth

@export var auth_ui: Node
@export var username_input: Node
@export var password_input: Node

var base_url := ServerConfig.http_url()
var token := ""
var refresh_token := ""
var username := ""
var is_authenticated: bool:
	get: return token != ""


func _enter_tree() -> void:
	instance = self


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


## Sends the refresh token as `token`, which the backend expects to be the JWT. Never called in the original.
func refresh() -> void:
	if refresh_token == "":
		push_warning("No refresh token available.")
		_clear_auth_state()
		return
	var r := await _post("/auth/refresh", "{\"token\":%s}" % NetJson.string(refresh_token))
	if r.error != "":
		push_warning("Token refresh failed: " + r.error)
		_clear_auth_state()
		return
	_read_tokens(r.text)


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

## {error, text}; `error` is worded like UnityWebRequest.error and empty on success
func _post(path: String, body: String, extra_headers: Array = []) -> Dictionary:
	var request := HTTPRequest.new()
	add_child(request)
	var headers := PackedStringArray(["Content-Type: application/json"])
	headers.append_array(PackedStringArray(extra_headers))
	if request.request(base_url + path, headers, HTTPClient.METHOD_POST, body) != OK:
		request.queue_free()
		return {"error": "Cannot connect to destination host", "text": ""}
	var r: Array = await request.request_completed
	request.queue_free()
	var text: String = (r[3] as PackedByteArray).get_string_from_utf8()
	if r[0] != HTTPRequest.RESULT_SUCCESS:
		return {"error": "Cannot connect to destination host", "text": text}
	if r[1] >= 400:
		return {"error": "HTTP/1.1 %d %s" % [r[1], REASONS.get(r[1], "")], "text": text}
	return {"error": "", "text": text}


const REASONS := {400: "Bad Request", 401: "Unauthorized", 403: "Forbidden", 404: "Not Found", 409: "Conflict", 500: "Internal Server Error"}


func _read_tokens(text: String) -> void:
	var d: Variant = JSON.parse_string(text)
	token = str(d.get("token", "")) if d is Dictionary else ""
	refresh_token = str(d.get("refreshToken", "")) if d is Dictionary else ""


func _clear_auth_state() -> void:
	token = ""
	refresh_token = ""
	username = ""
	print("Auth state cleared.")
