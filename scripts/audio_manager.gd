extends Node
## Manages 12 sleep-friendly ambient BGM tracks (Japanese, Chinese, Dungeon Synth, Classical) with baked fade-in/fade-out loops and subtle SFX.

signal bgm_changed(index: int, track_name: String)

const BGM_TRACKS := [
	{"id": 0,  "genre": "和風",           "name": "月下の琴",       "desc": "静かな月夜に響く琴と柔らかな夜風の調べ",             "path": "res://assets/audio/bgm_01.ogg"},
	{"id": 1,  "genre": "和風",           "name": "夜雨の尺八",     "desc": "しとしと降る夜雨に溶ける深い息づかいの尺八",         "path": "res://assets/audio/bgm_02.ogg"},
	{"id": 2,  "genre": "和風",           "name": "禅庭のせせらぎ", "desc": "夜のせせらぎと水琴窟のように澄んだ和の余韻",         "path": "res://assets/audio/bgm_03.ogg"},
	{"id": 3,  "genre": "和風",           "name": "古寺の遠鐘",     "desc": "夕闇の山寺に響く遠い梵鐘と静謐な横笛",               "path": "res://assets/audio/bgm_04.ogg"},
	{"id": 4,  "genre": "中華",           "name": "竹林の古箏",     "desc": "月明かりの竹林にたゆたう古箏の繊細な調べ",           "path": "res://assets/audio/bgm_05.ogg"},
	{"id": 5,  "genre": "中華",           "name": "江南の二胡",     "desc": "水郷の夜霧に寄り添う温かく切ない二胡の余韻",         "path": "res://assets/audio/bgm_06.ogg"},
	{"id": 6,  "genre": "中華",           "name": "山水の洞簫",     "desc": "水墨の峰々に漂う深い洞簫と古琴の静寂",               "path": "res://assets/audio/bgm_07.ogg"},
	{"id": 7,  "genre": "ダンジョンシンセ", "name": "忘却の星図",     "desc": "霧の古塔と星空を望む幻想的なアナログシンセ",         "path": "res://assets/audio/bgm_08.ogg"},
	{"id": 8,  "genre": "ダンジョンシンセ", "name": "苔むす回廊",     "desc": "静かな石造りの回廊に灯る柔らかな懐古シンセ",         "path": "res://assets/audio/bgm_09.ogg"},
	{"id": 9,  "genre": "クラシック",      "name": "深夜の夜想曲",   "desc": "書斎の灯りに寄り添う静謐なソロピアノの夜想曲",       "path": "res://assets/audio/bgm_10.ogg"},
	{"id": 10, "genre": "クラシック",      "name": "月光の弦楽",     "desc": "穏やかなチェロと弱音弦楽が紡ぐ眠りのアダージョ",     "path": "res://assets/audio/bgm_11.ogg"},
	{"id": 11, "genre": "クラシック",      "name": "銀雪のハープ",   "desc": "澄んだハープと柔らかいフルートが奏でる夢幻の室内楽", "path": "res://assets/audio/bgm_12.ogg"},
]

var _bgm_player_a: AudioStreamPlayer
var _bgm_player_b: AudioStreamPlayer
var _active_is_a: bool = true
var _sfx_player: AudioStreamPlayer
var _sfx_cache: Dictionary = {}

var current_bgm_index: int = 0
var bgm_volume: float = 0.5
var sfx_volume: float = 0.5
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
	sfx_volume = float(AppState.settings.get("sfx_volume", 0.5))
	bgm_muted = bool(AppState.settings.get("bgm_muted", false))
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
	var new_sfx := float(AppState.settings.get("sfx_volume", 0.5))
	var new_idx := int(AppState.settings.get("bgm_index", 0))
	var new_muted := bool(AppState.settings.get("bgm_muted", false))
	bgm_volume = new_vol
	sfx_volume = new_sfx
	if new_muted != bgm_muted:
		bgm_muted = new_muted
		_apply_mute_state()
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
	# 各トラックに冒頭4秒フェードイン・末尾5秒フェードアウトが焼き込み済みのため、そのまま目標音量で自然にループ再開する
	if was_a != _active_is_a:
		return
	if bgm_muted:
		return
	var p := _get_active_player()
	if p != null and p.stream != null:
		p.volume_db = _linear_to_db_clamped(bgm_volume)
		p.play()


func toggle_mute() -> bool:
	bgm_muted = not bgm_muted
	_apply_mute_state()
	AppState.update_setting("bgm_muted", bgm_muted)
	return bgm_muted


func _apply_mute_state() -> void:
	var active := _get_active_player()
	if bgm_muted:
		_bgm_player_a.stop()
		_bgm_player_b.stop()
	else:
		if active != null and active.stream != null and not active.playing:
			active.volume_db = _linear_to_db_clamped(bgm_volume)
			active.play()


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
