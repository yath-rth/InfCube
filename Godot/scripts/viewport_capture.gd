class_name ViewportCapture
## Saves what the window shows. With hdr_2d on, a viewport's image holds linear half floats, so it is encoded to sRGB here.


static func grab(viewport: Viewport) -> Image:
	var image := viewport.get_texture().get_image()
	if not viewport.use_hdr_2d:
		return image
	image.convert(Image.FORMAT_RGBAF)
	var data := image.get_data().to_float32_array()
	var out := PackedByteArray()
	out.resize(data.size() / 4 * 3)
	var lut := _lut()
	var o := 0
	for i in range(0, data.size(), 4):
		out[o] = lut[int(clampf(data[i], 0.0, 1.0) * 65535.0 + 0.5)]
		out[o + 1] = lut[int(clampf(data[i + 1], 0.0, 1.0) * 65535.0 + 0.5)]
		out[o + 2] = lut[int(clampf(data[i + 2], 0.0, 1.0) * 65535.0 + 0.5)]
		o += 3
	return Image.create_from_data(image.get_width(), image.get_height(), false, Image.FORMAT_RGB8, out)


static func _lut() -> PackedByteArray:
	var lut := PackedByteArray()
	lut.resize(65536)
	for i in 65536:
		var c := i / 65535.0
		lut[i] = int((12.92 * c if c <= 0.0031308 else 1.055 * pow(c, 1.0 / 2.4) - 0.055) * 255.0 + 0.5)
	return lut
