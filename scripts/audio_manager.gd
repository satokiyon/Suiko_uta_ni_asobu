extends Node
## Manages 20 relaxing Japanese ambient BGM tracks with natural fade-in/fade-out loops and subtle SFX.

signal bgm_changed(index: int, track_name: String)

const BGM_TRACKS := [
	{"id": 0,  "name": "月下の琴",       "desc": "静かな月夜に響く琴の調べ",       "path": "res://assets/audio/bgm_01.ogg"},
	{"id": 1,  "name": "霧の尺八",       "desc": "深い山霧と尺八の余韻",           "path": "res://assets/audio/bgm_02.ogg"},
	{"id": 2,  "name": "雨夜の琵琶",     "desc": "しとしと降る雨と琵琶の音色",     "path": "res://assets/audio/bgm_03.ogg"},
	{"id": 3,  "name": "禅庭の調べ",     "desc": "せせらぎと風鈴の安らぎ",         "path": "res://assets/audio/bgm_04.ogg"},
	{"id": 4,  "name": "春雨の琴",       "desc": "平調子の琴と穏やかな春雨",       "path": "res://assets/audio/bgm_05.ogg"},
	{"id": 5,  "name": "渓流と笛",       "desc": "清らかな渓流に添う横笛",         "path": "res://assets/audio/bgm_06.ogg"},
	{"id": 6,  "name": "古寺の鐘",       "desc": "夕暮れの風と遠く響く梵鐘",       "path": "res://assets/audio/bgm_07.ogg"},
	{"id": 7,  "name": "雲井の風",       "desc": "雲井調子の琴と涼やかな風",       "path": "res://assets/audio/bgm_08.ogg"},
	{"id": 8,  "name": "桜川の調べ",     "desc": "花いかだ流れる川辺の旋律",       "path": "res://assets/audio/bgm_09.ogg"},
	{"id": 9,  "name": "夜雨の尺八",     "desc": "陰音階の尺八と静かな夜雨",       "path": "res://assets/audio/bgm_10.ogg"},
	{"id": 10, "name": "夏木立の縁側",   "desc": "遠い蝉の声と涼やかな琴",         "path": "res://assets/audio/bgm_11.ogg"},
	{"id": 11, "name": "月波の響き",     "desc": "月明かりの波音と澄んだ鐘",       "path": "res://assets/audio/bgm_12.ogg"},
	{"id": 12, "name": "幽谷の霧",       "desc": "岩戸音階の笛と幽玄の風",         "path": "res://assets/audio/bgm_13.ogg"},
	{"id": 13, "name": "紅葉の軒端",     "desc": "秋雨の軒先に響く琴の音",         "path": "res://assets/audio/bgm_14.ogg"},
	{"id": 14, "name": "朝露の庭",       "desc": "朝のせせらぎと清らかな鐘",       "path": "res://assets/audio/bgm_15.ogg"},
	{"id": 15, "name": "冬の海鳴り",     "desc": "遠い冬波と物憂げな琴",           "path": "res://assets/audio/bgm_16.ogg"},
	{"id": 16, "name": "雪夜の灯火",     "desc": "雪降る夜の風と温かな笛",         "path": "res://assets/audio/bgm_17.ogg"},
	{"id": 17, "name": "梅雨の禅堂",     "desc": "雨音に包まれる古寺の響き",       "path": "res://assets/audio/bgm_18.ogg"},
	{"id": 18, "name": "酔虎の微睡み",   "desc": "竹林の風とほろ酔いの琴",         "path": "res://assets/audio/bgm_19.ogg"},
	{"id": 19, "name": "暁の水平線",     "desc": "夜明けの波音と希望の笛",         "path": "res://assets/audio/bgm_20.ogg"},
]

var _bgm_player_a: AudioStreamPlayer
var _bgm_player_b: AudioStreamPlayer
var _active_is_a: bool = true
var _sfx_player: AudioStreamPlayer
var _sfx_cache: Dictionary = {}

var current_bgm_index: int = 0
var bgm_volume: float = 0.5
var sfx_volume: float = 0.2
var bgm_muted: bool = false
var _audio_unlocked: bool = false
var _fade_tween: Tween


func _ready() -> void:
	_bgm_player_a = AudioStreamPlayer.new()
	_bgm_player_a.name = "BGMPlayerA"
	_bgm_player_a.autoplay = false
	_bgm_player_a.finished.connect(_on_bgm_finished.bind(true))
	add_child(_bgm_player_a)

	_bgm_player_b = AudioStreamPlayer.new()
	_bgm_player_b.name = "BGMPlayerB"
	_bgm_player_b.autoplay = false
	_bgm_player_b.finished.connect(_on_bgm_finished.bind(false))
	add_child(_bgm_player_b)

	_sfx_player = AudioStreamPlayer.new()
	_sfx_player.name = "SFXPlayer"
	_sfx_player.autoplay = false
	add_child(_sfx_player)

	for key in ["page_turn", "chime", "fav", "click"]:
		var path := "res://assets/audio/sfx_%s.wav" % key
		if ResourceLoader.exists(path):
			_sfx_cache[key] = load(path)

	# Defer BGM startup by two frames to avoid scene-entry audio hitch
	await get_tree().process_frame
	if not is_inside_tree():
		return
	await get_tree().process_frame
	if not is_inside_tree():
		return
	current_bgm_index = int(AppState.settings.get("bgm_index", 0))
	bgm_volume = float(AppState.settings.get("bgm_volume", 0.5))
	sfx_volume = float(AppState.settings.get("sfx_volume", 0.2))
	AppState.settings_changed.connect(_on_settings_changed)
	play_bgm(current_bgm_index, 1.5)


func _input(event: InputEvent) -> void:
	# Unlock WebAudio reliably on first player interaction (desktop & iOS Safari)
	if event is InputEventMouseButton or event is InputEventScreenTouch or event is InputEventKey:
		if not _audio_unlocked:
			_audio_unlocked = true
			var active := _get_active_player()
			if not bgm_muted and active != null and active.stream != null and not active.playing:
				active.play()


func _on_settings_changed() -> void:
	var new_vol := float(AppState.settings.get("bgm_volume", 0.5))
	var new_sfx := float(AppState.settings.get("sfx_volume", 0.2))
	var new_idx := int(AppState.settings.get("bgm_index", 0))
	bgm_volume = new_vol
	sfx_volume = new_sfx
	_apply_volume()
	if new_idx != current_bgm_index:
		play_bgm(new_idx, 1.4)


func _get_active_player() -> AudioStreamPlayer:
	return _bgm_player_a if _active_is_a else _bgm_player_b


func _get_inactive_player() -> AudioStreamPlayer:
	return _bgm_player_b if _active_is_a else _bgm_player_a


func get_track_info(index: int) -> Dictionary:
	var safe := clampi(index, 0, BGM_TRACKS.size() - 1)
	return BGM_TRACKS[safe]


func get_current_track_name() -> String:
	return str(get_track_info(current_bgm_index).get("name", "月下の琴"))


func play_bgm(index: int, fade_sec: float = 1.6) -> void:
	current_bgm_index = clampi(index, 0, BGM_TRACKS.size() - 1)
	var info := get_track_info(current_bgm_index)
	var path: String = str(info["path"])
	if not ResourceLoader.exists(path):
		return
	var stream: AudioStream = load(path)
	if stream == null:
		return
	# Disable native hard loop so we can trigger smooth fade-in/fade-out replays cleanly
	if stream is AudioStreamOggVorbis:
		(stream as AudioStreamOggVorbis).loop = false

	var old_player := _get_active_player()
	_active_is_a = not _active_is_a
	var new_player := _get_active_player()

	new_player.stream = stream
	new_player.volume_db = -42.0
	if not bgm_muted:
		new_player.play()

	if _fade_tween != null and _fade_tween.is_valid():
		_fade_tween.kill()
	_fade_tween = create_tween()
	_fade_tween.set_parallel(true)
	var target_db := _linear_to_db_clamped(bgm_volume)
	if not bgm_muted:
		_fade_tween.tween_property(new_player, "volume_db", target_db, fade_sec).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_OUT)
	if old_player.playing:
		_fade_tween.tween_property(old_player, "volume_db", -48.0, fade_sec).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN)
		_fade_tween.chain().tween_callback(old_player.stop)

	bgm_changed.emit(current_bgm_index, str(info["name"]))


func _on_bgm_finished(was_a: bool) -> void:
	# Track already has baked 2.5s fade-out and 2.5s fade-in; seamlessly restart with gentle swell
	if was_a != _active_is_a:
		return
	if bgm_muted:
		return
	var p := _get_active_player()
	if p != null and p.stream != null:
		p.volume_db = -24.0
		p.play()
		var tw := create_tween()
		tw.tween_property(p, "volume_db", _linear_to_db_clamped(bgm_volume), 1.8).set_trans(Tween.TRANS_SINE)


func toggle_mute() -> bool:
	bgm_muted = not bgm_muted
	var active := _get_active_player()
	if bgm_muted:
		_bgm_player_a.stop()
		_bgm_player_b.stop()
	else:
		if active != null and active.stream != null:
			active.volume_db = _linear_to_db_clamped(bgm_volume)
			active.play()
	return bgm_muted


func _apply_volume() -> void:
	var active := _get_active_player()
	if active != null and active.playing and not bgm_muted:
		active.volume_db = _linear_to_db_clamped(bgm_volume)


func _linear_to_db_clamped(v: float) -> float:
	if v <= 0.005:
		return -60.0
	return linear_to_db(v * 0.72)


func play_sfx(key: String, volume_scale: float = 1.0, pitch_jitter: float = 0.0) -> void:
	var effective_vol := sfx_volume * clampf(volume_scale, 0.0, 2.0)
	if effective_vol <= 0.01 or not _sfx_cache.has(key):
		return
	var stream: AudioStream = _sfx_cache[key]
	if stream == null:
		return
	_sfx_player.stream = stream
	_sfx_player.volume_db = linear_to_db(effective_vol * 0.65)
	if pitch_jitter > 0.0:
		_sfx_player.pitch_scale = randf_range(1.0 - pitch_jitter, 1.0 + pitch_jitter)
	else:
		_sfx_player.pitch_scale = 1.0
	_sfx_player.play()
