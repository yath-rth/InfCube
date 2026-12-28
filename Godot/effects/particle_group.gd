extends Node3D
## A plain Unity parent object holding several particle systems.


func play() -> void:
	for p: UnityParticles in get_children():
		p.play()


func stop() -> void:
	for p: UnityParticles in get_children():
		p.stop()


func clear() -> void:
	for p: UnityParticles in get_children():
		p.clear()
