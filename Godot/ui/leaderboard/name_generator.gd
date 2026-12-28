class_name NameGenerator
extends Node
## NameGenerator.cs with its serialized constants (noun_char_length is larger than the file, as in Unity).
## Not placed in the enabled scene; only the unused AuthManager.SignUp calls it.

static var instance: NameGenerator

const NOUNS := "res://assets/data/nouns.txt"
const ADJECTIVES := "res://assets/data/adjectives.txt"

@export var noun_char_length := 92907
@export var adjective_char_length := 3075
@export var last_adj_length := 4
@export var last_noun_length := 8

var _nouns := ""
var _adjectives := ""


func _enter_tree() -> void:
	instance = self


func _exit_tree() -> void:
	if instance == self:
		instance = null


func generate_name() -> String:
	if _nouns.is_empty():
		_nouns = FileAccess.get_file_as_string(NOUNS)
		_adjectives = FileAccess.get_file_as_string(ADJECTIVES)
	return name_at(randi_range(0, adjective_char_length - last_adj_length - 1), randi_range(0, noun_char_length - last_noun_length - 1))


## The deterministic part. Start positions near the end of a file make Unity throw (IndexOf finds no further
## comma, so Substring gets a negative length); that case returns "" here.
func name_at(adj_char_start: int, noun_char_start: int) -> String:
	var adj := _word_after(_adjectives, adj_char_start)
	var noun := _word_after(_nouns, noun_char_start)
	if adj.is_empty() or noun.is_empty():
		push_error("NameGenerator: ArgumentOutOfRangeException")
		return ""
	return title_case(adj) + title_case(noun)


static func _word_after(s: String, from: int) -> String:
	if from > s.length():
		return ""
	var a := s.find(",", from)
	var b := s.find(",", a + 1)
	return s.substr(a + 1, b - a - 1) if b > a else ""


static func title_case(s: String) -> String:
	var words := s.split(" ")
	for i in words.size():
		if words[i].length() > 0:
			words[i] = words[i][0].to_upper() + words[i].substr(1).to_lower()
	return " ".join(words)
