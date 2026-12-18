extends Control
## Atmospheric sumi-e background stage with smooth crossfades, subtle drift, and seasonal particles.

const BG_MAP := {
	"bg_spring_sakura": "res://assets/backgrounds/bg_spring_sakura.png",
	"bg_summer_bamboo": "res://assets/backgrounds/bg_summer_bamboo.png",
	"bg_autumn_maple": "res://assets/backgrounds/bg_autumn_maple.png",
	"bg_winter_snow": "res://assets/backgrounds/bg_winter_snow.png",
	"bg_moon_river": "res://assets/backgrounds/bg_moon_river.png",
	"bg_tiger_bamboo": "res://assets/backgrounds/bg_tiger_bamboo.png",
	"bg_mountain_mist": "res://assets/backgrounds/bg_mountain_mist.png",
	"bg_crane_pine": "res://assets/backgrounds/bg_crane_pine.png",
	"bg_plum_night": "res://assets/backgrounds/bg_plum_night.png",
	"bg_village_dusk": "res://assets/backgrounds/bg_village_dusk.png",
	"bg_ocean_waves": "res://assets/backgrounds/bg_ocean_waves.png",
	"bg_temple_rain": "res://assets/backgrounds/bg_temple_rain.png",
}

var _tex_a: TextureRect
var _tex_b: TextureRect
var _active_is_a: bool = true
var _current_bg_key: String = ""
var _tex_cache: Dictionary = {}
var _fade_tween: Tween

var _season_mode: String = "無季"
var _time: float = 0.0
var _particles: Array = []


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	clip_contents = true

	_tex_a = _make_bg_rect("BgLayerA")
	_tex_b = _make_bg_rect("BgLayerB")
	_tex_b.modulate.a = 0.0
	add_child(_tex_a)
	add_child(_tex_b)

	# Soft atmospheric dark scrim so poem calligraphy always pops with effortless contrast
	var scrim := ColorRect.new()
	scrim.name = "AtmosphericScrim"
	scrim.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	scrim.color = Color(0.03, 0.04, 0.06, 0.34)
	scrim.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(scrim)

	_init_particles()
	set_background("bg_tiger_bamboo", "無季", 0.0)


func _make_bg_rect(node_name: String) -> TextureRect:
	var tr := TextureRect.new()
	tr.name = node_name
	tr.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	tr.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	tr.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
	tr.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return tr


func set_background(bg_key: String, season: String = "無季", fade_sec: float = 1.4) -> void:
	_season_mode = season
	var resolved_key := bg_key if BG_MAP.has(bg_key) else "bg_moon_river"
	if resolved_key == _current_bg_key:
		return
	_current_bg_key = resolved_key

	var tex: Texture2D = _get_texture(resolved_key)
	if tex == null:
		return

	var old_rect := _tex_a if _active_is_a else _tex_b
	_active_is_a = not _active_is_a
	var new_rect := _tex_a if _active_is_a else _tex_b

	new_rect.texture = tex
	if fade_sec <= 0.01:
		new_rect.modulate.a = 1.0
		old_rect.modulate.a = 0.0
		return

	new_rect.modulate.a = 0.0
	if _fade_tween != null and _fade_tween.is_valid():
		_fade_tween.kill()
	_fade_tween = create_tween()
	_fade_tween.set_parallel(true)
	_fade_tween.tween_property(new_rect, "modulate:a", 1.0, fade_sec).set_trans(Tween.TRANS_SINE)
	_fade_tween.tween_property(old_rect, "modulate:a", 0.0, fade_sec).set_trans(Tween.TRANS_SINE)


func _get_texture(bg_key: String) -> Texture2D:
	if _tex_cache.has(bg_key):
		return _tex_cache[bg_key]
	var path: String = str(BG_MAP.get(bg_key, ""))
	if not ResourceLoader.exists(path):
		return null
	var tex: Texture2D = load(path)
	if tex != null:
		_tex_cache[bg_key] = tex
	return tex


func _init_particles() -> void:
	_particles.clear()
	for i in range(34):
		_particles.append({
			"x": randf(),
			"y": randf(),
			"vx": randf_range(-0.014, 0.018),
			"vy": randf_range(0.012, 0.032),
			"size": randf_range(2.2, 5.5),
			"phase": randf() * TAU,
			"alpha": randf_range(0.22, 0.62),
		})


func _process(delta: float) -> void:
	_time += delta

	for p in _particles:
		var d: Dictionary = p
		var sway := sin(_time * 0.8 + float(d["phase"])) * 0.012
		if _season_mode == "夏":
			# Floating fireflies drift gently upward and sideways
			d["x"] = fposmod(float(d["x"]) + (float(d["vx"]) + sway) * delta, 1.0)
			d["y"] = fposmod(float(d["y"]) - float(d["vy"]) * 0.45 * delta, 1.0)
		else:
			d["x"] = fposmod(float(d["x"]) + (float(d["vx"]) + sway) * delta, 1.0)
			d["y"] = fposmod(float(d["y"]) + float(d["vy"]) * delta, 1.0)
	queue_redraw()


func _draw() -> void:
	var w := size.x
	var h := size.y
	if w <= 1.0 or h <= 1.0:
		return

	# Subtle drifting mist bands along the bottom
	for m in range(3):
		var mx := fposmod(_time * (14.0 + m * 6.0) + m * 420.0, w + 480.0) - 240.0
		var my := h * (0.76 + m * 0.08)
		draw_circle(Vector2(mx, my), 180.0 + m * 40.0, Color(0.86, 0.84, 0.78, 0.03))

	for p in _particles:
		var d: Dictionary = p
		var px := float(d["x"]) * w
		var py := float(d["y"]) * h
		var sz := float(d["size"])
		var a := float(d["alpha"]) * (0.65 + 0.35 * sin(_time * 1.5 + float(d["phase"])))

		if _season_mode == "春":
			# Soft sakura petals
			draw_circle(Vector2(px, py), sz, Color(0.98, 0.78, 0.84, a))
		elif _season_mode == "夏":
			# Warm glowing fireflies
			draw_circle(Vector2(px, py), sz * 2.1, Color(0.96, 0.90, 0.45, a * 0.25))
			draw_circle(Vector2(px, py), sz * 0.75, Color(1.0, 0.96, 0.65, a))
		elif _season_mode == "秋":
			# Drifting crimson & amber maple leaves
			var col := Color(0.88, 0.34, 0.20, a) if int(float(d["phase"]) * 10.0) % 2 == 0 else Color(0.92, 0.60, 0.22, a)
			draw_rect(Rect2(px - sz, py - sz * 0.6, sz * 2.0, sz * 1.2), col)
		elif _season_mode == "冬":
			# Soft falling snow
			draw_circle(Vector2(px, py), sz * 0.85, Color(0.95, 0.97, 1.0, a * 0.9))
		else:
			# Subtle gold dust motes
			draw_circle(Vector2(px, py), sz * 0.7, Color(0.95, 0.84, 0.56, a * 0.7))
