class_name GameModel
extends MeshInstance3D
## MeshFilter + MeshRenderer with resources of the rendering area; a plain box while they are missing.

@export_file("*.tres", "*.res") var mesh_path := ""
@export var material_paths: Array[String] = []


func _ready() -> void:
	if ResourceLoader.exists(mesh_path):
		mesh = load(mesh_path)
	elif mesh == null:
		var box := BoxMesh.new()
		box.size = Vector3.ONE * 1.1656808
		mesh = box
	for i in mini(material_paths.size(), mesh.get_surface_count()):
		if ResourceLoader.exists(material_paths[i]):
			set_surface_override_material(i, load(material_paths[i]))
