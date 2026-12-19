extends Node
## Multi-engine TTS (Browser Web Speech API, OS TTS, AivisSpeech local, Gemini TTS)
## with genre-aware poetic phrase segmentation (Kanshi lines, Waka 5-7-5-7-7,
## Haiku/Senryu 5-7-5), smooth visual-timed recital pacing, and optional real-time
## Gemini poem creation.

const ReadingNormalizer := preload("res://scripts/tts_reading_normalizer.gd")

signal recital_started(phase: String) # "poem", "poem_zh", "poem_ja", or "meaning"
signal recital_progress(ratio: float, phase: String)
signal recital_finished
signal realtime_poem_ready(poem: Dictionary, used_api: bool)

enum SegState {
	IDLE,
	SPEAKING,
	PAUSING,
	WAITING_HTTP,
}

var is_playing: bool = false
var is_paused: bool = false
var current_phase: String = "poem" # "poem", "poem_zh", "poem_ja", or "meaning"
var is_generating_realtime_poem: bool = false

var _current_poem: Dictionary = {}
var _recital_token: int = 0
var _http_request_token: int = 0
var _llm_request_token: int = 0

var _phase_queue: Array = []
var _in_inter_phase_pause: bool = false
var _inter_phase_timer: float = 0.0
var _pending_next_phase: Dictionary = {}

var _segments: Array = []
var _seg_index: int = 0
var _seg_state: int = SegState.IDLE
var _seg_elapsed: float = 0.0
var _seg_est_duration: float = 1.5
var _seg_pause_remaining: float = 0.0
var _seg_using_native_tts: bool = false
var _seg_using_voice_player: bool = false
var _resume_needs_retrigger: bool = false

var _phase_duration: float = 7.0
var _phase_elapsed: float = 0.0
var _post_pause_timer: float = 0.0
var _in_post_pause: bool = false

var _current_lang_code: String = "ja-JP"
var _current_rate: float = 0.85
var _fallback_to_default: bool = false
var _use_single_shot_audio: bool = false

var _voice_player: AudioStreamPlayer
var _http_tts: HTTPRequest
var _http_prefetch: HTTPRequest
var _http_aivis_init: HTTPRequest
var _http_llm: HTTPRequest
var _aivis_stage: int = 0 # 0=idle, 1=audio_query, 2=synthesis, 3=gemini_tts

# AivisSpeech の次句先読みキャッシュ・事前初期化状態
var _aivis_prefetch_cache: Dictionary = {} # seg_index(int) -> AudioStreamWAV
var _prefetch_token: int = 0
var _prefetch_in_flight_index: int = -1
var _prefetch_stage: int = 0 # 0=idle, 1=audio_query, 2=synthesis
var _waiting_for_prefetch_index: int = -1
var _aivis_last_warmup_key: String = ""
var _aivis_warmup_in_flight_key: String = ""

# Keep JS callback references alive across async Web Speech events
var _web_onend_cb: Variant = null
var _web_onerror_cb: Variant = null


func _ready() -> void:
	_voice_player = AudioStreamPlayer.new()
	_voice_player.name = "TTSVoicePlayer"
	add_child(_voice_player)

	_http_tts = HTTPRequest.new()
	_http_tts.name = "TTSHTTPRequest"
	# AivisSpeech は未ロード話者の初回推論や長文で 15〜20 秒以上かかるため余裕を持たせる
	_http_tts.timeout = 60.0
	_http_tts.request_completed.connect(_on_tts_http_completed)
	add_child(_http_tts)

	_http_prefetch = HTTPRequest.new()
	_http_prefetch.name = "TTSPrefetchHTTPRequest"
	_http_prefetch.timeout = 60.0
	_http_prefetch.request_completed.connect(_on_prefetch_http_completed)
	add_child(_http_prefetch)

	_http_aivis_init = HTTPRequest.new()
	_http_aivis_init.name = "AivisInitHTTPRequest"
	_http_aivis_init.timeout = 45.0
	_http_aivis_init.request_completed.connect(_on_aivis_init_completed)
	add_child(_http_aivis_init)

	_http_llm = HTTPRequest.new()
	_http_llm.name = "LLMHTTPRequest"
	_http_llm.timeout = 12.0
	_http_llm.request_completed.connect(_on_llm_http_completed)
	add_child(_http_llm)


func _process(delta: float) -> void:
	if not is_playing or is_paused:
		return

	if _in_post_pause:
		_post_pause_timer -= delta
		if _post_pause_timer <= 0.0:
			_in_post_pause = false
			is_playing = false
			_seg_state = SegState.IDLE
			recital_finished.emit()
		return

	if _in_inter_phase_pause:
		_inter_phase_timer -= delta
		if _inter_phase_timer <= 0.0:
			_in_inter_phase_pause = false
			var nxt: Dictionary = _pending_next_phase
			_pending_next_phase = {}
			if not nxt.is_empty():
				_start_phase(
					str(nxt.get("phase", "poem")),
					str(nxt.get("raw_text", "")),
					str(nxt.get("lang_code", "ja-JP"))
				)
			else:
				_complete_current_phase()
		return

	# Single-shot audio mode (Gemini TTS)
	if _use_single_shot_audio:
		if _seg_state == SegState.WAITING_HTTP:
			return
		_phase_elapsed += delta
		var s_ratio := clampf(_phase_elapsed / maxf(1.5, _phase_duration), 0.0, 1.0)
		recital_progress.emit(s_ratio, current_phase)
		if _phase_elapsed >= _phase_duration and not _voice_player.playing:
			_complete_current_phase()
		return

	# Segmented phrase-by-phrase mode (Browser Web Speech, OS TTS, AivisSpeech, Headless)
	if _segments.is_empty():
		_complete_current_phase()
		return

	if _seg_state == SegState.WAITING_HTTP:
		return

	if _seg_state == SegState.SPEAKING:
		_seg_elapsed += delta
		_emit_segment_progress()

		if _seg_using_voice_player:
			if not _voice_player.playing and _seg_elapsed >= 0.15:
				_finish_current_segment()
		elif _seg_using_native_tts:
			if OS.has_feature("web"):
				# Primary completion is via SpeechSynthesisUtterance.onend callback;
				# safety timeout prevents hanging if a mobile browser drops onend.
				var win := JavaScriptBridge.get_interface("window")
				var soft_limit := maxf(_seg_est_duration * 2.2 + 2.5, 6.0)
				var hard_limit := maxf(_seg_est_duration * 3.0 + 4.0, 10.0)
				if _seg_elapsed >= hard_limit:
					_finish_current_segment()
				elif _seg_elapsed >= soft_limit and (win == null or win.speechSynthesis == null or not bool(win.speechSynthesis.speaking)):
					_finish_current_segment()
			elif (OS.has_feature("windows") or OS.has_feature("macos")) and DisplayServer.has_feature(DisplayServer.FEATURE_TEXT_TO_SPEECH):
				if _seg_elapsed >= 0.25 and not DisplayServer.tts_is_speaking():
					_finish_current_segment()
				elif _seg_elapsed >= maxf(_seg_est_duration * 2.5 + 3.0, 8.0):
					_finish_current_segment()
			else:
				if _seg_elapsed >= _seg_est_duration:
					_finish_current_segment()
		else:
			if _seg_elapsed >= _seg_est_duration:
				_finish_current_segment()

	elif _seg_state == SegState.PAUSING:
		_seg_pause_remaining -= delta
		_emit_segment_progress()
		if _seg_pause_remaining <= 0.0:
			_seg_index += 1
			if _seg_index < _segments.size():
				_begin_current_segment()
			else:
				_complete_current_phase()


func start_recital(poem: Dictionary) -> void:
	stop_recital()
	if poem.is_empty():
		return
	_current_poem = poem
	_recital_token += 1
	is_playing = true
	is_paused = false
	_in_post_pause = false
	_fallback_to_default = false

	var ptype := str(poem.get("type", ""))
	var kanshi_lang := str(AppState.settings.get("kanshi_lang", "ja"))
	var ja_text := str(poem.get("text", "")).strip_edges()
	var zh_text := str(poem.get("chinese", "")).strip_edges()
	if zh_text.is_empty():
		zh_text = str(poem.get("original", "")).strip_edges()

	if ptype == "kanshi" and kanshi_lang == "zh_ja" and not zh_text.is_empty() and not ja_text.is_empty():
		var rate := clampf(float(AppState.settings.get("speech_rate", 0.85)), 0.5, 1.5)
		var pause_between := 1.05 * clampf(0.85 / rate, 0.75, 1.30)
		_phase_queue.append({
			"phase": "poem_ja",
			"raw_text": ja_text,
			"lang_code": "ja-JP",
			"pause_before": pause_between,
		})
		_start_phase("poem_zh", zh_text, "zh-CN")
	elif ptype == "kanshi" and (kanshi_lang == "zh" or kanshi_lang == "zh_ja") and not zh_text.is_empty():
		_start_phase("poem", zh_text, "zh-CN")
	else:
		_start_phase("poem", ja_text, "ja-JP")


func _start_phase(phase: String, raw_text: String, lang_code: String) -> void:
	_recital_token += 1
	_clear_aivis_prefetch()
	current_phase = phase
	_current_lang_code = lang_code
	_current_rate = clampf(float(AppState.settings.get("speech_rate", 0.85)), 0.5, 1.5)
	_phase_elapsed = 0.0
	_seg_index = 0
	_seg_state = SegState.IDLE
	_resume_needs_retrigger = false
	_use_single_shot_audio = false

	var ptype := str(_current_poem.get("type", ""))
	var norm_phase := "meaning" if phase == "meaning" else "poem"
	var built: Array = ReadingNormalizer.build_recital_segments(raw_text, ptype, lang_code, norm_phase)
	_segments = []

	# Precompute per-segment estimated duration and timeline offsets for smooth progress bar
	var cursor := 0.0
	var rate_pause_scale := clampf(0.85 / _current_rate, 0.72, 1.35)
	for seg_item in built:
		var seg: Dictionary = seg_item
		var txt: String = str(seg.get("text", ""))
		var base_pause: float = float(seg.get("pause_after", 0.0))
		var scaled_pause: float = (base_pause * rate_pause_scale) if base_pause > 0.0 else 0.0
		var char_cnt := maxi(3, txt.length())
		var est_sec := clampf((float(char_cnt) * 0.22 + 0.55) / _current_rate, 0.85, 16.0)
		_segments.append({
			"text": txt,
			"raw_text": str(seg.get("raw_text", txt)),
			"pause_after": scaled_pause,
			"est_duration": est_sec,
			"start_offset": cursor,
			"speak_end_offset": cursor + est_sec,
			"end_offset": cursor + est_sec + scaled_pause,
		})
		cursor += est_sec + scaled_pause

	_phase_duration = maxf(3.0, cursor)
	recital_started.emit(phase)
	recital_progress.emit(0.0, phase)

	if _segments.is_empty():
		_complete_current_phase()
		return

	var engine := str(AppState.settings.get("tts_engine", "default"))
	if engine == "gemini" and not _fallback_to_default:
		var key := str(AppState.settings.get("gemini_api_key", "")).strip_edges()
		if key.is_empty():
			AppState.status_message.emit("Gemini APIキー未設定のためデフォルトTTSで朗読します")
			_fallback_to_default = true
			_begin_current_segment()
		else:
			_use_single_shot_audio = true
			_start_gemini_single_shot(key)
	else:
		_begin_current_segment()


func _begin_current_segment() -> void:
	if not is_playing or is_paused or _seg_index < 0 or _seg_index >= _segments.size():
		return
	var seg: Dictionary = _segments[_seg_index]
	var txt: String = str(seg.get("text", ""))
	_seg_elapsed = 0.0
	_seg_est_duration = float(seg.get("est_duration", 1.5))
	_seg_pause_remaining = 0.0
	_seg_using_native_tts = false
	_seg_using_voice_player = false

	var engine := str(AppState.settings.get("tts_engine", "default"))
	if engine == "aivis" and not _fallback_to_default and _current_lang_code == "ja-JP":
		_speak_aivis_segment(txt)
	else:
		_speak_default_segment(txt, _current_lang_code, _current_rate)


func _finish_current_segment() -> void:
	if not is_playing or is_paused or _seg_index < 0 or _seg_index >= _segments.size():
		return
	var seg: Dictionary = _segments[_seg_index]
	var pause_after: float = float(seg.get("pause_after", 0.0))
	if pause_after > 0.01 and _seg_index < _segments.size() - 1:
		_seg_state = SegState.PAUSING
		_seg_pause_remaining = pause_after
		_emit_segment_progress()
	else:
		_seg_index += 1
		if _seg_index < _segments.size():
			_begin_current_segment()
		else:
			_complete_current_phase()


func _emit_segment_progress() -> void:
	if _segments.is_empty() or _seg_index < 0 or _seg_index >= _segments.size():
		return
	var seg: Dictionary = _segments[_seg_index]
	var start_off: float = float(seg.get("start_offset", 0.0))
	var speak_end: float = float(seg.get("speak_end_offset", start_off + 1.0))
	var end_off: float = float(seg.get("end_offset", speak_end))
	var pos := start_off
	if _seg_state == SegState.SPEAKING:
		var local_r := clampf(_seg_elapsed / maxf(0.35, _seg_est_duration), 0.0, 0.98)
		pos = lerpf(start_off, speak_end, local_r)
	elif _seg_state == SegState.PAUSING:
		var pause_total := maxf(0.05, float(seg.get("pause_after", 0.05)))
		var local_p := clampf(1.0 - (_seg_pause_remaining / pause_total), 0.0, 1.0)
		pos = lerpf(speak_end, end_off, local_p)
	var ratio := clampf(pos / maxf(1.0, _phase_duration), 0.0, 1.0)
	recital_progress.emit(ratio, current_phase)


func _complete_current_phase() -> void:
	recital_progress.emit(1.0, current_phase)
	if not _phase_queue.is_empty():
		var next_entry: Dictionary = _phase_queue.pop_front()
		var pause_before: float = float(next_entry.get("pause_before", 0.0))
		if pause_before > 0.01:
			_seg_state = SegState.IDLE
			_use_single_shot_audio = false
			_in_inter_phase_pause = true
			_inter_phase_timer = pause_before
			_pending_next_phase = next_entry
		else:
			_start_phase(
				str(next_entry.get("phase", "poem")),
				str(next_entry.get("raw_text", "")),
				str(next_entry.get("lang_code", "ja-JP"))
			)
		return
	if current_phase != "meaning" and bool(AppState.settings.get("read_meaning_tts", false)):
		var meaning := str(_current_poem.get("meaning", "")).strip_edges()
		if not meaning.is_empty():
			_start_phase("meaning", meaning, "ja-JP")
			return
	# Serene afterglow pause (余韻) before advancing to the next poem
	_seg_state = SegState.IDLE
	_in_post_pause = true
	if bool(AppState.settings.get("auto_advance", true)):
		_post_pause_timer = clampf(float(AppState.settings.get("poem_interval", 7.0)), 2.0, 20.0)
		current_phase = "afterglow"
		recital_started.emit("afterglow")
	else:
		_post_pause_timer = 1.2


func pause_recital() -> void:
	if not is_playing:
		return
	is_paused = true
	_recital_token += 1
	if _voice_player.playing:
		_voice_player.stream_paused = true
		_resume_needs_retrigger = false
	elif _seg_state == SegState.SPEAKING or _seg_state == SegState.WAITING_HTTP:
		if _http_tts != null:
			_http_tts.cancel_request()
		_clear_aivis_prefetch()
		_aivis_stage = 0
		_resume_needs_retrigger = true
	_stop_native_tts()


func resume_recital() -> void:
	if not is_playing:
		if not _current_poem.is_empty():
			start_recital(_current_poem)
		return
	is_paused = false
	if _voice_player.stream != null and _voice_player.stream_paused:
		_voice_player.stream_paused = false
		return
	if _resume_needs_retrigger:
		_resume_needs_retrigger = false
		if _use_single_shot_audio:
			var key := str(AppState.settings.get("gemini_api_key", "")).strip_edges()
			if not key.is_empty():
				_start_gemini_single_shot(key)
				return
			_use_single_shot_audio = false
			_fallback_to_default = true
		_begin_current_segment()


func stop_recital() -> void:
	_recital_token += 1
	is_playing = false
	is_paused = false
	_in_post_pause = false
	_in_inter_phase_pause = false
	_inter_phase_timer = 0.0
	_pending_next_phase = {}
	_phase_queue.clear()
	_phase_elapsed = 0.0
	_segments = []
	_seg_index = 0
	_seg_state = SegState.IDLE
	_seg_elapsed = 0.0
	_seg_pause_remaining = 0.0
	_seg_using_native_tts = false
	_seg_using_voice_player = false
	_resume_needs_retrigger = false
	_use_single_shot_audio = false
	_aivis_stage = 0
	if _voice_player != null:
		_voice_player.stop()
		_voice_player.stream_paused = false
	if _http_tts != null:
		_http_tts.cancel_request()
	_clear_aivis_prefetch()
	_stop_native_tts()


func _speak_default_segment(text: String, lang_code: String, rate: float) -> void:
	_seg_state = SegState.SPEAKING
	_seg_using_voice_player = false
	_seg_using_native_tts = false

	if OS.has_feature("web"):
		var win := JavaScriptBridge.get_interface("window")
		if win != null and win.speechSynthesis != null:
			win.speechSynthesis.cancel()
			var utt: Variant = JavaScriptBridge.create_object("SpeechSynthesisUtterance", text)
			if utt != null:
				utt.lang = lang_code
				utt.rate = rate
				utt.pitch = 0.95
				utt.volume = 0.95
				var token := _recital_token
				var idx := _seg_index
				_web_onend_cb = JavaScriptBridge.create_callback(func(_args: Array) -> void:
					_on_web_utterance_done(token, idx)
				)
				_web_onerror_cb = JavaScriptBridge.create_callback(func(_args: Array) -> void:
					_on_web_utterance_done(token, idx)
				)
				utt.onend = _web_onend_cb
				utt.onerror = _web_onerror_cb
				_seg_using_native_tts = true
				win.speechSynthesis.speak(utt)
				return
		return

	# Desktop OS TTS on Windows / macOS
	if (OS.has_feature("windows") or OS.has_feature("macos")) and DisplayServer.has_feature(DisplayServer.FEATURE_TEXT_TO_SPEECH):
		var voices := DisplayServer.tts_get_voices_for_language(lang_code.left(2))
		if voices.size() > 0:
			DisplayServer.tts_stop()
			DisplayServer.tts_speak(text, voices[0], 70, 0.95, rate)
			_seg_using_native_tts = true


func _on_web_utterance_done(token: int, seg_idx: int) -> void:
	if token != _recital_token or not is_playing or is_paused:
		return
	if _seg_state != SegState.SPEAKING or seg_idx != _seg_index:
		return
	_finish_current_segment()


func _stop_native_tts() -> void:
	if OS.has_feature("web"):
		var win := JavaScriptBridge.get_interface("window")
		if win != null and win.speechSynthesis != null:
			win.speechSynthesis.cancel()
		return
	if (OS.has_feature("windows") or OS.has_feature("macos")) and DisplayServer.has_feature(DisplayServer.FEATURE_TEXT_TO_SPEECH):
		DisplayServer.tts_stop()


func warmup_aivis_speaker(force: bool = false) -> void:
	if _http_aivis_init == null:
		return
	var base_url := str(AppState.settings.get("aivis_url", "http://127.0.0.1:10101")).strip_edges().trim_suffix("/")
	var speaker := int(AppState.settings.get("aivis_speaker", 888753760))
	if base_url.is_empty():
		return
	var key := "%s|%d" % [base_url, speaker]
	if not force and (key == _aivis_last_warmup_key or key == _aivis_warmup_in_flight_key):
		return
	_http_aivis_init.cancel_request()
	_aivis_warmup_in_flight_key = key
	# skip_reinit=true で既に読み込み済みの話者なら即座に完了させる
	var url := "%s/initialize_speaker?speaker=%d&skip_reinit=true" % [base_url, speaker]
	var err := _http_aivis_init.request(url, PackedStringArray(), HTTPClient.METHOD_POST, "")
	if err != OK:
		_aivis_warmup_in_flight_key = ""


func _on_aivis_init_completed(result: int, response_code: int, _headers: PackedStringArray, _body: PackedByteArray) -> void:
	var finished_key := _aivis_warmup_in_flight_key
	_aivis_warmup_in_flight_key = ""
	if result == HTTPRequest.RESULT_SUCCESS and response_code >= 200 and response_code < 300:
		_aivis_last_warmup_key = finished_key
	else:
		if _aivis_last_warmup_key == finished_key:
			_aivis_last_warmup_key = ""


func _clear_aivis_prefetch() -> void:
	_aivis_prefetch_cache.clear()
	_prefetch_in_flight_index = -1
	_prefetch_stage = 0
	_waiting_for_prefetch_index = -1
	if _http_prefetch != null:
		_http_prefetch.cancel_request()


func _speak_aivis_segment(text: String) -> void:
	# 先読み済みキャッシュがあれば待ち時間なしで即再生する
	if _aivis_prefetch_cache.has(_seg_index):
		var cached_wav: AudioStreamWAV = _aivis_prefetch_cache[_seg_index]
		_aivis_prefetch_cache.erase(_seg_index)
		if cached_wav != null:
			_play_aivis_wav(cached_wav)
			return

	# ちょうど現在セグメントが先読み進行中なら二重送信せず完了を待つ
	if _prefetch_stage > 0 and _prefetch_in_flight_index == _seg_index and _prefetch_token == _recital_token:
		_seg_state = SegState.WAITING_HTTP
		_waiting_for_prefetch_index = _seg_index
		return

	_request_aivis_segment_direct(text)


func _request_aivis_segment_direct(text: String) -> void:
	var base_url := str(AppState.settings.get("aivis_url", "http://127.0.0.1:10101")).strip_edges().trim_suffix("/")
	var speaker := int(AppState.settings.get("aivis_speaker", 888753760))
	if base_url.is_empty():
		_fallback_to_default = true
		_speak_default_segment(text, _current_lang_code, _current_rate)
		return
	_aivis_stage = 1
	_seg_state = SegState.WAITING_HTTP
	_http_request_token = _recital_token
	# audio_query は軽量なため短めのタイムアウトにし、サーバー未起動時も素早く検知する
	_http_tts.timeout = 8.0
	var url := "%s/audio_query?text=%s&speaker=%d" % [base_url, text.uri_encode(), speaker]
	var err := _http_tts.request(url, PackedStringArray(), HTTPClient.METHOD_POST, "")
	if err != OK:
		_aivis_stage = 0
		_fallback_to_default = true
		push_warning("[TTSManager] AivisSpeech audio_query 送信開始失敗: err=%d url=%s" % [err, url])
		AppState.status_message.emit("AivisSpeech接続失敗（デフォルトTTSに切替）")
		_speak_default_segment(text, _current_lang_code, _current_rate)


func _play_aivis_wav(wav: AudioStreamWAV) -> void:
	_voice_player.stream = wav
	_voice_player.play()
	_seg_state = SegState.SPEAKING
	_seg_elapsed = 0.0
	_seg_est_duration = maxf(0.4, wav.get_length())
	_seg_using_voice_player = true
	_seg_using_native_tts = false
	# 現在句の再生中に次の句を裏で先読みする
	_prefetch_aivis_segment(_seg_index + 1)


func _prefetch_aivis_segment(seg_idx: int) -> void:
	if _http_prefetch == null or not is_playing or is_paused or _fallback_to_default:
		return
	if _current_lang_code != "ja-JP":
		return
	if str(AppState.settings.get("tts_engine", "default")) != "aivis":
		return
	if seg_idx < 0 or seg_idx >= _segments.size():
		return
	if _aivis_prefetch_cache.has(seg_idx) or _prefetch_stage != 0:
		return
	var base_url := str(AppState.settings.get("aivis_url", "http://127.0.0.1:10101")).strip_edges().trim_suffix("/")
	var speaker := int(AppState.settings.get("aivis_speaker", 888753760))
	if base_url.is_empty():
		return
	var seg: Dictionary = _segments[seg_idx]
	var txt := str(seg.get("text", ""))
	if txt.is_empty():
		return
	_prefetch_token = _recital_token
	_prefetch_in_flight_index = seg_idx
	_prefetch_stage = 1
	_http_prefetch.timeout = 8.0
	var url := "%s/audio_query?text=%s&speaker=%d" % [base_url, txt.uri_encode(), speaker]
	var err := _http_prefetch.request(url, PackedStringArray(), HTTPClient.METHOD_POST, "")
	if err != OK:
		_prefetch_in_flight_index = -1
		_prefetch_stage = 0


func _on_prefetch_http_completed(result: int, response_code: int, _headers: PackedStringArray, body: PackedByteArray) -> void:
	var target_idx := _prefetch_in_flight_index
	var cur_stage := _prefetch_stage
	if _prefetch_token != _recital_token or not is_playing or is_paused or target_idx < 0:
		_prefetch_in_flight_index = -1
		_prefetch_stage = 0
		return

	if result != HTTPRequest.RESULT_SUCCESS or response_code < 200 or response_code >= 300:
		_prefetch_in_flight_index = -1
		_prefetch_stage = 0
		push_warning("[TTSManager] AivisSpeech 先読み失敗: seg=%d stage=%d result=%d code=%d" % [target_idx, cur_stage, result, response_code])
		# 再生側がこの先読みを待っていた場合は通常経路で再試行する
		if _waiting_for_prefetch_index == target_idx and _seg_index == target_idx and _seg_state == SegState.WAITING_HTTP:
			_waiting_for_prefetch_index = -1
			var seg: Dictionary = _segments[_seg_index]
			_request_aivis_segment_direct(str(seg.get("text", "")))
		return

	if cur_stage == 1:
		var base_url := str(AppState.settings.get("aivis_url", "http://127.0.0.1:10101")).strip_edges().trim_suffix("/")
		var speaker := int(AppState.settings.get("aivis_speaker", 888753760))
		_prefetch_stage = 2
		_http_prefetch.timeout = 60.0
		var url := "%s/synthesis?speaker=%d" % [base_url, speaker]
		var headers := PackedStringArray(["Content-Type: application/json"])
		var synth_body := _apply_aivis_speed_scale(body)
		var err := _http_prefetch.request(url, headers, HTTPClient.METHOD_POST, synth_body)
		if err != OK:
			_prefetch_in_flight_index = -1
			_prefetch_stage = 0
			if _waiting_for_prefetch_index == target_idx and _seg_index == target_idx and _seg_state == SegState.WAITING_HTTP:
				_waiting_for_prefetch_index = -1
				var seg: Dictionary = _segments[_seg_index]
				_request_aivis_segment_direct(str(seg.get("text", "")))
	elif cur_stage == 2:
		_prefetch_in_flight_index = -1
		_prefetch_stage = 0
		var wav := _parse_wav_bytes(body)
		if wav != null:
			if _waiting_for_prefetch_index == target_idx and _seg_index == target_idx and _seg_state == SegState.WAITING_HTTP:
				_waiting_for_prefetch_index = -1
				_play_aivis_wav(wav)
			else:
				_aivis_prefetch_cache[target_idx] = wav
		elif _waiting_for_prefetch_index == target_idx and _seg_index == target_idx and _seg_state == SegState.WAITING_HTTP:
			_waiting_for_prefetch_index = -1
			var seg: Dictionary = _segments[_seg_index]
			_request_aivis_segment_direct(str(seg.get("text", "")))


func _apply_aivis_speed_scale(query_body: PackedByteArray) -> String:
	var raw := query_body.get_string_from_utf8()
	var parsed: Variant = JSON.parse_string(raw)
	if parsed is Dictionary:
		parsed["speedScale"] = _current_rate
		return JSON.stringify(parsed)
	return raw


func _format_tts_http_error(stage: int, result: int, response_code: int, body: PackedByteArray) -> String:
	var is_gemini := (stage == 3)
	var eng_label := "Gemini TTS" if is_gemini else "AivisSpeech"
	var body_preview := body.get_string_from_utf8().strip_edges().left(240)
	push_warning("[TTSManager] %s HTTP失敗: stage=%d result=%d code=%d body=%s" % [eng_label, stage, result, response_code, body_preview])

	if result == HTTPRequest.RESULT_TIMEOUT:
		if not is_gemini and stage == 1:
			return "AivisSpeechに接続できません（起動とURLを確認してください）"
		return "%sの音声生成がタイムアウトしました（デフォルトTTSを使用）" % eng_label
	if result == HTTPRequest.RESULT_CANT_CONNECT or result == HTTPRequest.RESULT_CANT_RESOLVE or result == HTTPRequest.RESULT_CONNECTION_ERROR:
		if is_gemini:
			return "Gemini TTSに接続できませんでした（デフォルトTTSを使用）"
		return "AivisSpeechに接続できません（起動とURLを確認してください）"
	if result != HTTPRequest.RESULT_SUCCESS:
		return "%s通信エラー（code:%d・デフォルトTTSを使用）" % [eng_label, result]
	if not is_gemini and (response_code == 404 or response_code == 422):
		return "AivisSpeechの話者設定エラー（HTTP %d・設定画面で話者を再選択してください）" % response_code
	return "%s応答エラー（HTTP %d・デフォルトTTSを使用）" % [eng_label, response_code]


func _start_gemini_single_shot(api_key: String) -> void:
	var ptype := str(_current_poem.get("type", ""))
	var norm_phase := "meaning" if current_phase == "meaning" else "poem"
	var prompt_text := ReadingNormalizer.format_for_gemini_tts(_segments, ptype, _current_lang_code, norm_phase)
	_aivis_stage = 3
	_seg_state = SegState.WAITING_HTTP
	_http_request_token = _recital_token
	_http_tts.timeout = 30.0
	var url := "https://generativelanguage.googleapis.com/v1beta/models/gemini-2.5-flash-preview-tts:generateContent"
	var body := JSON.stringify({
		"contents": [{"parts": [{"text": prompt_text}]}],
		"generationConfig": {
			"responseModalities": ["AUDIO"],
			"speechConfig": {"voiceConfig": {"prebuiltVoiceConfig": {"voiceName": "Kore"}}}
		}
	})
	var headers := PackedStringArray([
		"Content-Type: application/json",
		"x-goog-api-key: %s" % api_key,
	])
	var err := _http_tts.request(url, headers, HTTPClient.METHOD_POST, body)
	if err != OK:
		_aivis_stage = 0
		_use_single_shot_audio = false
		_fallback_to_default = true
		AppState.status_message.emit("Gemini TTS通信エラー: デフォルトTTSで朗読します")
		_begin_current_segment()


func _on_tts_http_completed(result: int, response_code: int, _headers: PackedStringArray, body: PackedByteArray) -> void:
	if _http_request_token != _recital_token or not is_playing or is_paused:
		return

	if result != HTTPRequest.RESULT_SUCCESS or response_code < 200 or response_code >= 300:
		var was_stage := _aivis_stage
		_aivis_stage = 0
		if was_stage > 0:
			var msg := _format_tts_http_error(was_stage, result, response_code, body)
			AppState.status_message.emit(msg)
			_use_single_shot_audio = false
			_fallback_to_default = true
			_clear_aivis_prefetch()
			_begin_current_segment()
		return

	if _aivis_stage == 1:
		# Got audio_query JSON -> speedScale を反映して /synthesis を呼ぶ
		var base_url := str(AppState.settings.get("aivis_url", "http://127.0.0.1:10101")).strip_edges().trim_suffix("/")
		var speaker := int(AppState.settings.get("aivis_speaker", 888753760))
		_aivis_stage = 2
		# synthesis は初回モデル読み込みを含め時間がかかるため十分なタイムアウトを確保する
		_http_tts.timeout = 60.0
		var url := "%s/synthesis?speaker=%d" % [base_url, speaker]
		var headers := PackedStringArray(["Content-Type: application/json"])
		var synth_body := _apply_aivis_speed_scale(body)
		var err := _http_tts.request(url, headers, HTTPClient.METHOD_POST, synth_body)
		if err != OK:
			_aivis_stage = 0
			_fallback_to_default = true
			push_warning("[TTSManager] AivisSpeech synthesis 送信開始失敗: err=%d url=%s" % [err, url])
			AppState.status_message.emit("AivisSpeech音声合成の開始に失敗しました（デフォルトTTSを使用）")
			_begin_current_segment()
	elif _aivis_stage == 2:
		_aivis_stage = 0
		var wav := _parse_wav_bytes(body)
		if wav != null:
			_play_aivis_wav(wav)
		else:
			push_warning("[TTSManager] AivisSpeech WAV解析失敗: bytes=%d" % body.size())
			AppState.status_message.emit("AivisSpeech音声データの解析に失敗しました（デフォルトTTSを使用）")
			_fallback_to_default = true
			_begin_current_segment()
	elif _aivis_stage == 3:
		_aivis_stage = 0
		var parsed: Variant = JSON.parse_string(body.get_string_from_utf8())
		if parsed is Dictionary:
			var cands: Variant = parsed.get("candidates", [])
			if cands is Array and cands.size() > 0:
				var parts: Variant = cands[0].get("content", {}).get("parts", [])
				if parts is Array and parts.size() > 0:
					var inline_data: Variant = parts[0].get("inlineData", {})
					if inline_data is Dictionary and inline_data.has("data"):
						var pcm := Marshalls.base64_to_raw(str(inline_data["data"]))
						var wav := AudioStreamWAV.new()
						wav.format = AudioStreamWAV.FORMAT_16_BITS
						wav.mix_rate = 24000
						wav.stereo = false
						wav.data = pcm
						_voice_player.stream = wav
						_voice_player.play()
						_seg_state = SegState.SPEAKING
						_phase_elapsed = 0.0
						_phase_duration = maxf(3.0, wav.get_length() + 0.6)
						return
		AppState.status_message.emit("Gemini TTS応答解析失敗: デフォルトTTSを使用")
		_use_single_shot_audio = false
		_fallback_to_default = true
		_begin_current_segment()


func _parse_wav_bytes(bytes: PackedByteArray) -> AudioStreamWAV:
	if bytes.size() < 44:
		return null
	if bytes.slice(0, 4).get_string_from_ascii() != "RIFF" or bytes.slice(8, 12).get_string_from_ascii() != "WAVE":
		return null
	var channels := 1
	var sample_rate := 24000
	var bits := 16
	var has_fmt := false
	var pcm_data := PackedByteArray()
	var has_data := false

	var pos := 12
	while pos + 8 <= bytes.size():
		var chunk_id := bytes.slice(pos, pos + 4).get_string_from_ascii()
		var chunk_size := bytes.decode_u32(pos + 4)
		var data_start := pos + 8
		var data_end := mini(bytes.size(), data_start + chunk_size)
		if chunk_id == "fmt " and data_start + 16 <= bytes.size():
			channels = bytes.decode_u16(data_start + 2)
			sample_rate = bytes.decode_u32(data_start + 4)
			bits = bytes.decode_u16(data_start + 14)
			has_fmt = true
		elif chunk_id == "data":
			pcm_data = bytes.slice(data_start, data_end)
			has_data = true
		if has_fmt and has_data:
			break
		# RIFF 仕様に従い奇数サイズのチャンクは 1 バイトパディングをスキップする
		pos = data_start + chunk_size + (chunk_size & 1)

	if not has_fmt or not has_data or pcm_data.is_empty():
		return null
	var wav := AudioStreamWAV.new()
	wav.format = AudioStreamWAV.FORMAT_16_BITS if bits == 16 else AudioStreamWAV.FORMAT_8_BITS
	wav.mix_rate = sample_rate
	wav.stereo = (channels == 2)
	wav.data = pcm_data
	return wav


# -------------------------------------------------------------------------
# Real-time AI Poem Creation (Gemini API with graceful built-in fallback)
# -------------------------------------------------------------------------
const REALTIME_STYLE_PRESETS := [
	{
		"author": "紫苑院 雅",
		"era": "幻想王朝",
		"region": "白亜の回廊",
		"bg": "bg_spring_sakura",
		"person": "貴族",
		"animal": "なし",
		"style": "高貴で静謐な宮廷・雅楽・王朝の美学（格調高い文語調）",
	},
	{
		"author": "黒羽 頽郎",
		"era": "世紀末・創作",
		"region": "霧の廃園",
		"bg": "bg_temple_rain",
		"person": "耽美主義者",
		"animal": "なし",
		"style": "退廃的で耽美な廃墟・倦怠・滅びの美（陰翳のある表現）",
	},
	{
		"author": "蒼嶺 岳人",
		"era": "悠久・創作",
		"region": "氷河の果て",
		"bg": "bg_mountain_mist",
		"person": "旅人",
		"animal": "なし",
		"style": "人間の尺度を超えた大自然・極地・深海・火山の圧倒的スケール",
	},
	{
		"author": "路地裏 呑兵衛",
		"era": "現代・創作",
		"region": "下町の横丁",
		"bg": "bg_village_dusk",
		"person": "庶民",
		"animal": "なし",
		"style": "下町の屋台・銭湯・家族の笑いなど庶民的な人情とユーモア",
	},
	{
		"author": "野良の眼",
		"era": "獣の刻",
		"region": "路地屋根と原野",
		"bg": "bg_tiger_bamboo",
		"person": "野良猫",
		"animal": "猫",
		"style": "猫・烏・狼・鯨・狐など動物の視点から世界や人間を見つめる表現",
	},
	{
		"author": "羽虫 渺",
		"era": "微小界",
		"region": "草むらの森",
		"bg": "bg_summer_bamboo",
		"person": "虫",
		"animal": "蟻",
		"style": "蟻・蝉・蝶・蜘蛛・蛍など虫の極小の視座から見た世界",
	},
	{
		"author": "渋谷 零時",
		"era": "現代日本",
		"region": "終電の交差点",
		"bg": "bg_plum_night",
		"person": "会社員",
		"animal": "なし",
		"style": "満員電車・深夜のコンビニ・SNS・残業など現代日本の都市生活（口語・カタカナ語可）",
	},
	{
		"author": "星野 軌道",
		"era": "近未来・SF",
		"region": "軌道ステーション",
		"bg": "bg_moon_river",
		"person": "AI",
		"animal": "なし",
		"style": "SF・宇宙航行・AIの自我・電脳空間・サイバーパンク（漢詩なら電脳・星海などの漢語、和詩はカタカナ語可）",
	},
	{
		"author": "霧森 賢者",
		"era": "異世界・幻想",
		"region": "浮遊塔の書庫",
		"bg": "bg_crane_pine",
		"person": "魔導士",
		"animal": "竜",
		"style": "古竜・魔法・精霊・迷宮・異世界伝承などのファンタジー世界観",
	},
	{
		"author": "赤道 警鐘",
		"era": "現代・警鐘",
		"region": "熱波と焦土の境界",
		"bg": "bg_ocean_waves",
		"person": "市民",
		"animal": "なし",
		"style": "異常気象（記録的猛暑・豪雨・渇水）や戦争の記憶・停戦への祈り",
	},
	{
		"author": "網野 端末",
		"era": "情報時代・創作",
		"region": "光回線の彼方",
		"bg": "bg_plum_night",
		"person": "エンジニア",
		"animal": "なし",
		"style": "インターネット・スマホ・ウェブ・PC・Wi-Fi・プログラミングなどのITテクノロジーとデジタル生活",
	},
	{
		"author": "健脚 鉄人",
		"era": "現代・創作",
		"region": "稜線と鍛錬場",
		"bg": "bg_mountain_mist",
		"person": "登山者",
		"animal": "なし",
		"style": "筋トレ・ジョギング・登山・ヨガ・ストレッチなど身体を動かす運動系趣味の爽快さと哀歓",
	},
]


func cancel_realtime_poem_request() -> void:
	_llm_request_token += 1
	is_generating_realtime_poem = false
	if _http_llm != null:
		_http_llm.cancel_request()


func request_realtime_poem(ptype: String = "haiku", season: String = "秋", for_every_mode: bool = false) -> void:
	cancel_realtime_poem_request()
	var api_key := str(AppState.settings.get("gemini_api_key", "")).strip_edges()
	if api_key.is_empty():
		_emit_fallback_creative_poem(ptype, "APIキー未設定のため内蔵の創作詩集から選びました")
		return

	var req_token := _llm_request_token
	is_generating_realtime_poem = true

	var type_jp: String = str(AppState.TYPE_LABELS.get(ptype, "俳句"))
	var preset: Dictionary = REALTIME_STYLE_PRESETS[randi() % REALTIME_STYLE_PRESETS.size()]
	var style_desc: String = str(preset.get("style", "自由な発想"))
	var prompt := (
		"既存の定型イメージに縛られない、独創的なオリジナルの%sを1首創作してください。" +
		"季節は「%s」、作風・テーマは「%s」でお願いします。" +
		"以下のJSONのみを返してください（マークダウン不要）: " +
		"{\"title\":\"題名\",\"text\":\"本文（俳句・川柳は五七五を半角スペース区切り、和歌は五七五と七七を改行で分け各句は半角スペース区切り、漢詩は日本語書き下し文で各句を\\n改行）\",\"original\":\"漢詩の原文（五言絶句または七言絶句、漢詩以外は空文字）\",\"kaeriten\":\"漢詩の返り点付き原文（漢字の直後に[レ][一][二][三][上][下]を付与、例: 春眠不[レ]覚[レ]暁、漢詩以外は空文字）\",\"meaning\":\"わかりやすい現代語訳\",\"theme\":\"テーマ一語\",\"animal\":\"登場する動物や虫一語（なければ「なし」）\",\"person\":\"視点や登場人物一語\"}"
	) % [type_jp, season, style_desc]

	var url := "https://generativelanguage.googleapis.com/v1beta/models/gemini-2.0-flash:generateContent"
	var body := JSON.stringify({
		"contents": [{"parts": [{"text": prompt}]}],
		"generationConfig": {"temperature": 1.0}
	})
	var headers := PackedStringArray([
		"Content-Type: application/json",
		"x-goog-api-key: %s" % api_key,
	])
	_http_llm.set_meta("req_type", ptype)
	_http_llm.set_meta("req_season", season)
	_http_llm.set_meta("req_preset", preset)
	_http_llm.set_meta("req_token", req_token)
	_http_llm.set_meta("for_every_mode", for_every_mode)
	var err := _http_llm.request(url, headers, HTTPClient.METHOD_POST, body)
	if err != OK:
		is_generating_realtime_poem = false
		_emit_fallback_creative_poem(ptype, "API通信不可のため内蔵の創作詩集から選びました")


func _on_llm_http_completed(result: int, response_code: int, _headers: PackedStringArray, body: PackedByteArray) -> void:
	var req_token := int(_http_llm.get_meta("req_token", -1))
	if req_token != _llm_request_token:
		return
	is_generating_realtime_poem = false
	var req_type := str(_http_llm.get_meta("req_type", "haiku"))
	var req_season := str(_http_llm.get_meta("req_season", "秋"))
	var for_every_mode := bool(_http_llm.get_meta("for_every_mode", false))
	var preset_var: Variant = _http_llm.get_meta("req_preset", {})
	var preset: Dictionary = preset_var if preset_var is Dictionary else {}
	if result != HTTPRequest.RESULT_SUCCESS or response_code < 200 or response_code >= 300:
		_emit_fallback_creative_poem(req_type, "API接続できない環境のため内蔵の創作詩集から選びました")
		return
	var parsed: Variant = JSON.parse_string(body.get_string_from_utf8())
	if parsed is Dictionary:
		var cands: Variant = parsed.get("candidates", [])
		if cands is Array and cands.size() > 0:
			var parts: Variant = cands[0].get("content", {}).get("parts", [])
			if parts is Array and parts.size() > 0:
				var raw_txt := str(parts[0].get("text", "")).strip_edges()
				raw_txt = raw_txt.replace("```json", "").replace("```", "").strip_edges()
				var poem_obj: Variant = JSON.parse_string(raw_txt)
				if poem_obj is Dictionary and poem_obj.has("text"):
					var orig_str := str(poem_obj.get("original", ""))
					var kaeriten_str := str(poem_obj.get("kaeriten", ""))
					if kaeriten_str.is_empty():
						kaeriten_str = orig_str
					var new_poem := {
						"id": "rt_%d" % Time.get_ticks_msec(),
						"mode": "creative",
						"type": req_type,
						"title": str(poem_obj.get("title", "酔虎即興詠")),
						"text": str(poem_obj.get("text", "")),
						"original": orig_str,
						"kaeriten": kaeriten_str,
						"chinese": orig_str,
						"meaning": str(poem_obj.get("meaning", "")),
						"author": str(preset.get("author", "酔虎AI詩人")),
						"era": str(preset.get("era", "現代・創作")),
						"region": str(preset.get("region", "リアルタイム創作")),
						"season": req_season,
						"theme": str(poem_obj.get("theme", "夢")),
						"animal": str(poem_obj.get("animal", preset.get("animal", "なし"))),
						"person": str(poem_obj.get("person", preset.get("person", "詩人"))),
						"bg": str(preset.get("bg", "bg_tiger_bamboo")),
					}
					AppState.add_realtime_poem(new_poem, not for_every_mode)
					AppState.status_message.emit("Gemini AIが新しい詩を創作しました")
					realtime_poem_ready.emit(new_poem, true)
					return
	_emit_fallback_creative_poem(req_type, "応答解析に失敗したため内蔵の創作詩集から選びました")


func _emit_fallback_creative_poem(ptype: String, msg: String) -> void:
	is_generating_realtime_poem = false
	var candidates: Array = []
	for p in AppState.poems_creative:
		if p is Dictionary and (ptype == "all" or str(p.get("type", "")) == ptype):
			candidates.append(p)
	if candidates.is_empty():
		return
	var chosen: Dictionary = candidates[randi() % candidates.size()]
	AppState.status_message.emit(msg)
	realtime_poem_ready.emit(chosen, false)
