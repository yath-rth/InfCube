extends SceneTree
## Rebuilds every UI scene from ui_spec.json, the flattened export of the Unity scene and prefabs.
##   godot --headless --path Godot -s res://ui/tools/build_scenes.gd

const UI := "res://ui/"
var spec: Dictionary
var tex := {}
var builtin_mat: ShaderMaterial
var packed := {}
var items: Array[ShopItem] = []


func _init() -> void:
	spec = JSON.parse_string(FileAccess.get_file_as_string(UI + "tools/ui_spec.json"))
	builtin_mat = ShaderMaterial.new()
	builtin_mat.shader = load(UI + "core/builtin_sprite.gdshader")
	builtin_mat = _save(builtin_mat, UI + "textures/builtin_sprite.tres")
	for n: String in spec.sprites:
		var img := Image.create_from_data(32, 32, true, Image.FORMAT_RGBA8, Marshalls.base64_to_raw(spec.sprites[n]))
		tex[n] = _save(ImageTexture.create_from_image(img), UI + "textures/%s.tres" % n)
	for n: String in ["crown", "settings", "shop_icon", "leaderboard", "rounded_cube", "cube"]:
		tex[n] = load(UI + "textures/%s.png" % n)
	var effect: ColorItemFunction = _save(ColorItemFunction.new(), UI + "shop/items/change_player_color.tres")
	var i := 0
	for d: Dictionary in spec.items:
		i += 1
		var it := ShopItem.new()
		it.item_image = tex.rounded_cube
		it.item_image_tint = Color(d.tint[0], d.tint[1], d.tint[2], d.tint[3])
		it.item_name = d.name
		it.item_description = d.desc
		it.item_price = int(d.price)
		it.item_quantity = int(d.qty)
		it.is_purchased = bool(d.bought)
		it.effects = [effect] as Array[ItemEffectBase]
		items.append(_save(it, UI + "shop/items/color_%d.tres" % i))
	for n: String in ["counter", "shop_item_button", "leaderboard_item", "upgrade_ui_button", "upgrades"]:
		packed[n] = _pack(_rect(spec[n]), UI + "prefabs/%s.tscn" % n)
	var lb := _pack(_canvas(spec["Leaderboard UI"], UguiCanvas.new(), 1), UI + "leaderboard_ui.tscn")
	var shop := _pack(_canvas(spec["Shop UI"], UguiCanvas.new(), 3), UI + "shop_ui.tscn")
	var root := _canvas(spec["Canvas"], GameUI.new(), 2)
	var es := UguiEventSystem.new()
	es.name = "EventSystem"
	root.add_child(es)
	root.add_child(lb.instantiate())
	root.add_child(shop.instantiate())
	_pack(root, UI + "canvas.tscn")
	quit()


func _save(r: Resource, path: String) -> Resource:
	var e := ResourceSaver.save(r, path)
	assert(e == OK)
	r.take_over_path(path)
	return r


func _pack(root: Node, path: String) -> PackedScene:
	_own(root, root)
	var p := PackedScene.new()
	assert(p.pack(root) == OK)
	assert(ResourceSaver.save(p, path) == OK)
	print("saved ", path)
	root.free()
	return ResourceLoader.load(path, "", ResourceLoader.CACHE_MODE_REPLACE)


func _own(n: Node, root: Node) -> void:
	for c in n.get_children():
		c.owner = root
		if c.scene_file_path.is_empty():
			_own(c, root)


func _canvas(d: Dictionary, c: UguiCanvas, layer: int) -> UguiCanvas:
	c.name = d.name
	c.layer = layer
	c.visible = d.active
	_fill(c, d)
	return c


func _rect(d: Dictionary) -> UguiRect:
	var r: UguiRect
	match d.type:
		"UguiImage": r = UguiImage.new()
		"TmpText": r = TmpText.new()
		_: r = UguiRect.new()
	r.name = d.name
	r.visible = d.active
	r.mouse_filter = Control.MOUSE_FILTER_IGNORE
	for k: String in d.props:
		_put(r, k, d.props[k])
	if r is UguiImage:
		if r.sprite_ppu == 2.0:
			r.material = builtin_mat
			r.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
		else:
			r.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR
	for k: String in d.meta:
		if d.meta[k] == "true":
			r.set_meta(k, true)
	_fill(r, d)
	return r


func _fill(n: Node, d: Dictionary) -> void:
	for c: Array in d.comps:
		var node: Node = _new(c[0])
		node.name = "_" + String(c[0])
		for k: String in c[1]:
			_put(node, k, c[1][k])
		n.add_child(node)
	for k: Dictionary in d.kids:
		n.add_child(_rect(k))


func _put(o: Object, k: String, v: String) -> void:
	assert(k in o, "%s has no %s" % [o, k])
	if v == "#items":
		o.set(k, items)
	elif v[0] == "@":
		o.set(k, tex[v.substr(1)])
	elif v[0] == "!":
		o.set(k, packed[v.substr(1)])
	elif v.begins_with("Array["):
		var body := v.substr(v.find("(") + 1).trim_suffix(")")
		var a: Array = str_to_var(body)
		if v.begins_with("Array[NodePath]"):
			o.set(k, Array(a, TYPE_NODE_PATH, "", null))
		else:
			o.set(k, Array(a, TYPE_PACKED_STRING_ARRAY, "", null))
	else:
		var x: Variant = str_to_var(v)
		o.set(k, x)


func _new(cls: String) -> Node:
	for g in ProjectSettings.get_global_class_list():
		if g["class"] == cls:
			return (load(g.path) as Script).new()
	assert(false, "no class " + cls)
	return null
