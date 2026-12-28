class_name SaveManager
extends Node
## SaveManager.cs: one JSON file with an entry per saved object, in the original's format (JsonUtility output, Unity
## space values), so files can be exchanged with the Unity build. Encryption exists but is off in the scene.

static var instance: SaveManager
static var path := "user://savefile.json"

const ENCRYPTION_KEY := "MySecretKey"
const TYPES := {
	"Player": "Player+PlayerData",
	"PointsManager": "PointsData",
	"PathSpawner": "pathSpawner+PathData",
}
const ASSEMBLY := ", Assembly-CSharp, Version=0.0.0.0, Culture=neutral, PublicKeyToken=null"

@export var objects_to_save: Array[Node] = []
@export var auto_load_on_start := true
@export var use_encryption := false


func _enter_tree() -> void:
	instance = self


func _ready() -> void:
	if auto_load_on_start:
		load_data()


func _exit_tree() -> void:
	if instance == self:
		instance = null


## ISaveFuncs.id, or "" for an object that does not implement it. A shop has its own name as id.
static func save_id(obj: Object) -> String:
	if obj == null or not obj.has_method("save_data") or not obj.has_method("load_data") or obj is SaveManager:
		return ""
	if obj is ShopManager:
		return (obj as ShopManager).id
	return str(obj.get_script().get_script_constant_map().get("SAVE_ID", ""))


func register_object(obj: Node) -> void:
	if save_id(obj) == "":
		push_error("Object does not implement ISaveFuncs: " + obj.name)
	elif objects_to_save.has(obj):
		push_warning("Object already registered: " + obj.name)
	else:
		objects_to_save.append(obj)


func save_data() -> void:
	var entries: Array[String] = []
	for obj in objects_to_save:
		var id := save_id(obj)
		if id == "":
			print("Object does not implement ISaveFuncs: " + obj.name)
			continue
		var data: Dictionary = obj.call("save_data")
		entries.append("        {\n            \"id\": %s,\n            \"jsonData\": %s,\n            \"type\": %s\n        }" % [
			NetJson.string(id), NetJson.string(unity_json(data)), NetJson.string(TYPES.get(id, "ShopData") + ASSEMBLY)])
	var json := "{\n    \"entries\": []\n}"
	if not entries.is_empty():
		json = "{\n    \"entries\": [\n%s\n    ]\n}" % ",\n".join(entries)
	if use_encryption:
		json = encrypt(json)
	var file := FileAccess.open(path, FileAccess.WRITE)
	if file == null:
		push_error("Cannot write " + path)
		return
	file.store_string(json)
	print("Data Saved to: " + path)


func load_data() -> void:
	for entry in _read_entries():
		for obj in objects_to_save:
			if save_id(obj) == entry.id and entry.id != "":
				obj.call("load_data", entry.data)


func load_data_for_object(check_obj: Node) -> void:
	for entry in _read_entries():
		if objects_to_save.has(check_obj) and save_id(check_obj) == entry.id:
			check_obj.call("load_data", entry.data)


func _read_entries() -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	if not FileAccess.file_exists(path):
		print("No save file found at " + path)
		return out
	var text := FileAccess.get_file_as_string(path)
	if use_encryption:
		text = decrypt(text)
	var parsed: Variant = JSON.parse_string(text)
	if not parsed is Dictionary:
		push_error("Save file is not valid JSON: " + path)
		return out
	for e: Dictionary in parsed.get("entries", []):
		var data: Variant = JSON.parse_string(str(e.get("jsonData", "")))
		if data is Dictionary:
			out.append({"id": str(e.get("id", "")), "data": data})
	return out


## JsonUtility.ToJson: compact, floats as the double value of the 32-bit float with up to 17 digits
static func unity_json(v: Variant) -> String:
	match typeof(v):
		TYPE_DICTIONARY:
			var parts: Array[String] = []
			for k: String in v:
				parts.append(NetJson.string(k) + ":" + unity_json(v[k]))
			return "{" + ",".join(parts) + "}"
		TYPE_ARRAY:
			return "[" + ",".join((v as Array).map(unity_json)) + "]"
		TYPE_FLOAT:
			var f := NetJson.f32(v)
			return "%.1f" % f if f == roundf(f) and absf(f) < 1e15 else JSON.stringify(f, "", true, true)
		TYPE_STRING:
			return NetJson.string(v)
		TYPE_BOOL:
			return "true" if v else "false"
	return str(v)


# ── AES-256-CBC with PKCS7 padding, IV first, Base64, as in the original ──

static func _key() -> PackedByteArray:
	return ENCRYPTION_KEY.rpad(32).to_utf8_buffer()


static func encrypt(plain: String) -> String:
	var iv := Crypto.new().generate_random_bytes(16)
	var bytes := plain.to_utf8_buffer()
	var pad := 16 - bytes.size() % 16
	for i in pad:
		bytes.append(pad)
	var aes := AESContext.new()
	aes.start(AESContext.MODE_CBC_ENCRYPT, _key(), iv)
	var out := iv + aes.update(bytes)
	aes.finish()
	return Marshalls.raw_to_base64(out)


static func decrypt(text: String) -> String:
	var all := Marshalls.base64_to_raw(text)
	var aes := AESContext.new()
	aes.start(AESContext.MODE_CBC_DECRYPT, _key(), all.slice(0, 16))
	var bytes := aes.update(all.slice(16))
	aes.finish()
	return bytes.slice(0, bytes.size() - bytes[-1]).get_string_from_utf8()
