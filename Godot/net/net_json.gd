class_name NetJson
## Newtonsoft.Json's text output for the values the game sends: ints as ints, floats as the shortest text that
## round-trips a 32-bit float ("1.0", "-10.842", "1E-05"), strings escaped, no spaces.


## Nearest 32-bit float, like a C# float field
static func f32(v: float) -> float:
	var b := PackedFloat32Array([v])
	return b[0]


static func string(s: String) -> String:
	return JSON.stringify(s)


static func number(v: float) -> String:
	v = f32(v)
	if v == 0.0:
		return "0.0"  # also for -0, as Unity's Mono writes it
	var text := _general(v, 7)
	if f32(text.to_float()) != v:
		text = _general(v, 9)
	if not text.contains(".") and not text.contains("E"):
		text += ".0"
	return text


## .NET "G<digits>"
static func _general(v: float, digits: int) -> String:
	var exponent := int(floorf(log(absf(v)) / log(10.0)))
	if absf(v) >= 10.0 ** (exponent + 1):
		exponent += 1
	elif absf(v) < 10.0 ** exponent:
		exponent -= 1
	var scaled := roundi(absf(v) * 10.0 ** (digits - 1 - exponent))
	if scaled >= int(10.0 ** digits):
		scaled /= 10
		exponent += 1
	var d := str(scaled).rstrip("0")
	var neg := "-" if v < 0.0 else ""
	if exponent >= digits or exponent < -4:
		var frac := "." + d.substr(1) if d.length() > 1 else ""
		return "%s%s%sE%s%02d" % [neg, d[0], frac, "+" if exponent >= 0 else "-", absi(exponent)]
	if exponent < 0:
		return neg + "0." + "0".repeat(-exponent - 1) + d
	if d.length() <= exponent + 1:
		return neg + d.rpad(exponent + 1, "0")
	return neg + d.left(exponent + 1) + "." + d.substr(exponent + 1)
