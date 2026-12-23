extends Node
## Multi-engine TTS (Browser Web Speech API, OS TTS, chibi-tts Web WASM, AivisSpeech local, Gemini TTS)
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
	WAITING_TTS_INIT,
	WAITING_CHIBI,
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
var _http_gemini_prefetch: HTTPRequest
var _http_aivis_init: HTTPRequest
var _http_llm: HTTPRequest
var _aivis_stage: int = 0 # 0=idle, 1=audio_query, 2=synthesis, 3=gemini_38_tts, 4=gemini_25_tts_fallback

# AivisSpeech のバックグラウンド音声先読みキャッシュ（最大 24 句の LRU）および事前初期化状態
const AIVIS_AUDIO_CACHE_MAX := 24
var _aivis_audio_cache: Dictionary = {} # cache_key(String) -> AudioStreamWAV
var _aivis_cache_order: Array[String] = []
var _prefetch_token: int = 0
var _prefetch_in_flight_key: String = ""
var _prefetch_stage: int = 0 # 0=idle, 1=audio_query, 2=synthesis
var _waiting_for_aivis_prefetch_key: String = ""
var _aivis_current_cache_key: String = ""
var _aivis_last_warmup_key: String = ""
var _aivis_warmup_in_flight_key: String = ""

# Gemini TTS のバックグラウンド音声先読みキャッシュ（最大 8 件の LRU）
const GEMINI_AUDIO_CACHE_MAX := 8
var _gemini_audio_cache: Dictionary = {} # cache_key(String) -> AudioStreamWAV
var _gemini_cache_order: Array[String] = []
var _gemini_prefetch_token: int = 0
var _gemini_prefetch_in_flight_key: String = ""
var _gemini_prefetch_stage: int = 0 # 0=idle, 3=gemini_38_tts, 4=gemini_25_tts_fallback
var _waiting_for_gemini_prefetch_key: String = ""
var _gemini_current_cache_key: String = ""

# AI毎回生成モードのバックグラウンド詩先読み状態
var _llm_is_prefetch: bool = false
var _prefetched_realtime_poem: Dictionary = {}
var _prefetch_condition_key: String = ""

# Keep JS callback references alive across async Web Speech events
var _web_onend_cb: Variant = null
var _web_onerror_cb: Variant = null

# chibi-tts（Web 版 WASM / Android 版 Chibi-TTS_cpp ネイティブ）の状態・LRU 先読みキャッシュ
const CHIBI_AUDIO_CACHE_MAX := 24
const CHIBI_LOAD_TIMEOUT := 45.0
const CHIBI_SYNTH_TIMEOUT := 15.0
var _chibi_audio_cache: Dictionary = {} # cache_key(String) -> AudioStreamWAV
var _chibi_cache_order: Array[String] = []
var _chibi_active_req_id: int = -1
var _chibi_active_req_token: int = -1
var _chibi_current_cache_key: String = ""
var _chibi_waiting_elapsed: float = 0.0
var _chibi_waiting_timeout: float = CHIBI_SYNTH_TIMEOUT
var _chibi_prefetch_req_id: int = -1
var _chibi_prefetch_token: int = 0
var _chibi_prefetch_in_flight_key: String = ""
var _waiting_for_chibi_prefetch_key: String = ""
var _chibi_last_notified_bucket: int = -1
var _chibi_ready_notified: bool = false
var _chibi_state_cb: Variant = null
var _chibi_done_cb: Variant = null
var _chibi_err_cb: Variant = null
var _chibi_prefetch_done_cb: Variant = null
var _chibi_prefetch_err_cb: Variant = null
var _chibi_android_plugin: Object = null
var _chibi_android_signals_connected: bool = false

# OS 標準 TTS（Android / Windows / macOS 等）の発話 ID・初期化待機状態
var _native_utterance_id: int = 0
var _active_native_utterance_id: int = -1
var _native_tts_started: bool = false
var _native_tts_init_elapsed: float = 0.0
var _native_tts_init_poll: float = 0.0
var _native_tts_pending_text: String = ""
var _native_tts_pending_lang: String = "ja-JP"
var _native_tts_pending_rate: float = 0.85
var _native_tts_missing_notified: Dictionary = {} # lang_code -> true

const NATIVE_TTS_INIT_TIMEOUT := 2.0
const NATIVE_TTS_INIT_POLL_INTERVAL := 0.2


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

	_http_gemini_prefetch = HTTPRequest.new()
	_http_gemini_prefetch.name = "GeminiTTSPrefetchHTTPRequest"
	_http_gemini_prefetch.timeout = 60.0
	_http_gemini_prefetch.request_completed.connect(_on_gemini_prefetch_http_completed)
	add_child(_http_gemini_prefetch)

	_http_aivis_init = HTTPRequest.new()
	_http_aivis_init.name = "AivisInitHTTPRequest"
	_http_aivis_init.timeout = 45.0
	_http_aivis_init.request_completed.connect(_on_aivis_init_completed)
	add_child(_http_aivis_init)

	_http_llm = HTTPRequest.new()
	_http_llm.name = "LLMHTTPRequest"
	# Gemini 4 のデフォルト思考推論（Carbon / Argon 含む）にも余裕を持たせるため 60 秒を確保する
	_http_llm.timeout = 60.0
	_http_llm.request_completed.connect(_on_llm_http_completed)
	add_child(_http_llm)

	if _is_native_os_tts_available():
		# Android 等で発話開始・完了・キャンセルを確実に検知するためコールバックを登録する
		DisplayServer.tts_set_utterance_callback(
			DisplayServer.TTS_UTTERANCE_STARTED,
			func(utterance_id: int) -> void: call_deferred("_on_native_utterance_started", utterance_id)
		)
		DisplayServer.tts_set_utterance_callback(
			DisplayServer.TTS_UTTERANCE_ENDED,
			func(utterance_id: int) -> void: call_deferred("_on_native_utterance_done", utterance_id)
		)
		DisplayServer.tts_set_utterance_callback(
			DisplayServer.TTS_UTTERANCE_CANCELED,
			func(utterance_id: int) -> void: call_deferred("_on_native_utterance_done", utterance_id)
		)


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

	if _seg_state == SegState.WAITING_CHIBI:
		_chibi_waiting_elapsed += delta
		if _chibi_waiting_elapsed >= _chibi_waiting_timeout:
			_handle_chibi_timeout()
		return

	if _seg_state == SegState.WAITING_TTS_INIT:
		_native_tts_init_elapsed += delta
		_native_tts_init_poll += delta
		if _native_tts_init_poll >= NATIVE_TTS_INIT_POLL_INTERVAL or _native_tts_init_elapsed >= NATIVE_TTS_INIT_TIMEOUT:
			_native_tts_init_poll = 0.0
			var voices_ready := not DisplayServer.tts_get_voices().is_empty()
			if voices_ready or _native_tts_init_elapsed >= NATIVE_TTS_INIT_TIMEOUT:
				var p_text := _native_tts_pending_text
				var p_lang := _native_tts_pending_lang
				var p_rate := _native_tts_pending_rate
				_native_tts_pending_text = ""
				_speak_native_os_segment(p_text, p_lang, p_rate, false)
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
			elif _is_native_os_tts_available():
				# 主経路は TTS_UTTERANCE_ENDED コールバック。Android で発話開始前に誤終了しないよう
				# ポーリングは開始検知後（または一定の初期待機後）のみ使用する。
				var poll_ready := _native_tts_started or _seg_elapsed >= (1.2 if OS.has_feature("android") else 0.35)
				if poll_ready and _seg_elapsed >= 0.25 and not DisplayServer.tts_is_speaking():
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
	var engine := AppState.get_effective_tts_engine()
	var kanshi_lang := str(AppState.settings.get("kanshi_lang", "ja"))
	var ja_text := str(poem.get("text", "")).strip_edges()
	var zh_text := str(poem.get("chinese", "")).strip_edges()
	if zh_text.is_empty():
		zh_text = str(poem.get("original", "")).strip_edges()

	if ptype == "kanshi" and kanshi_lang == "zh_ja" and (engine == "aivis" or engine == "chibi") and not ja_text.is_empty():
		# AivisSpeech / chibi-tts は日本語専用のため、「中国語 → 日本語書き下し文」の中国語フェーズをスキップする
		_start_phase("poem", ja_text, "ja-JP")
	elif ptype == "kanshi" and kanshi_lang == "zh_ja" and not zh_text.is_empty() and not ja_text.is_empty():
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
	_waiting_for_aivis_prefetch_key = ""
	_aivis_current_cache_key = ""
	_waiting_for_chibi_prefetch_key = ""
	_chibi_current_cache_key = ""
	_cancel_active_chibi_request()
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

	var engine := AppState.get_effective_tts_engine()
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

	var engine := AppState.get_effective_tts_engine()
	if engine == "aivis" and not _fallback_to_default and _current_lang_code == "ja-JP":
		_speak_aivis_segment(txt)
	elif engine == "chibi" and not _fallback_to_default and _current_lang_code == "ja-JP":
		_speak_chibi_segment(txt)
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
			# 詩の朗読後、現代語訳を始める前に余韻設定時間の半分の間を確保する
			var meaning_pause := clampf(float(AppState.settings.get("poem_interval", 7.0)), 2.0, 20.0) * 0.5
			_seg_state = SegState.IDLE
			_use_single_shot_audio = false
			_in_inter_phase_pause = true
			_inter_phase_timer = meaning_pause
			_pending_next_phase = {
				"phase": "meaning",
				"raw_text": meaning,
				"lang_code": "ja-JP",
			}
			current_phase = "afterglow"
			recital_started.emit("afterglow")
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
	elif _seg_state == SegState.SPEAKING or _seg_state == SegState.WAITING_HTTP or _seg_state == SegState.WAITING_TTS_INIT or _seg_state == SegState.WAITING_CHIBI:
		if _http_tts != null:
			_http_tts.cancel_request()
		_cancel_active_chibi_request()
		_waiting_for_aivis_prefetch_key = ""
		_waiting_for_chibi_prefetch_key = ""
		_aivis_stage = 0
		_native_tts_pending_text = ""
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
	_waiting_for_aivis_prefetch_key = ""
	_aivis_current_cache_key = ""
	_waiting_for_chibi_prefetch_key = ""
	_chibi_current_cache_key = ""
	_cancel_active_chibi_request()
	_waiting_for_gemini_prefetch_key = ""
	_gemini_current_cache_key = ""
	_active_native_utterance_id = -1
	_native_tts_started = false
	_native_tts_init_elapsed = 0.0
	_native_tts_init_poll = 0.0
	_native_tts_pending_text = ""
	if _voice_player != null:
		_voice_player.stop()
		_voice_player.stream_paused = false
	if _http_tts != null:
		_http_tts.cancel_request()
	_stop_native_tts()


func _is_native_os_tts_available() -> bool:
	return not OS.has_feature("web") and DisplayServer.has_feature(DisplayServer.FEATURE_TEXT_TO_SPEECH)


## 音声言語を日本語（ja-JP）と中国語（zh-CN）の 2 言語に厳密限定する。
## 中国語は漢詩かつ設定で中国語読み上げ（zh / zh_ja）を選んだ中国語フェーズのみ許可する。
func _resolve_recital_lang_code(requested_lang: String) -> String:
	var ptype := str(_current_poem.get("type", ""))
	var kanshi_lang := str(AppState.settings.get("kanshi_lang", "ja"))
	var allow_zh := (
		requested_lang == "zh-CN"
		and ptype == "kanshi"
		and current_phase != "meaning"
		and (kanshi_lang == "zh" or kanshi_lang == "zh_ja")
	)
	return "zh-CN" if allow_zh else "ja-JP"


## 対象言語（日本語または中国語のみ）の OS TTS ボイス ID をローカル音声優先で自動選択する
func _pick_native_tts_voice(lang_code: String) -> String:
	var target_lang := "zh-CN" if lang_code == "zh-CN" else "ja-JP"
	var candidates: Array[String] = []
	var seen: Dictionary = {}

	var add_candidate := func(vid: String) -> void:
		var trimmed := vid.strip_edges()
		if trimmed.is_empty() or seen.has(trimmed):
			return
		seen[trimmed] = true
		candidates.append(trimmed)

	# 1. 完全一致 / 2文字言語コード一致で取得
	for vid in DisplayServer.tts_get_voices_for_language(target_lang):
		add_candidate.call(str(vid))
	for vid in DisplayServer.tts_get_voices_for_language(target_lang.left(2)):
		add_candidate.call(str(vid))

	# 2. Android 等で 3 文字コード（jpn / zho / cmn）が使われる場合に備え全一覧から対象言語のみ抽出
	var all_voices := DisplayServer.tts_get_voices()
	for v_var in all_voices:
		if not (v_var is Dictionary):
			continue
		var v: Dictionary = v_var
		var v_id := str(v.get("id", ""))
		var v_lang := str(v.get("language", "")).to_lower().replace("_", "-")
		if target_lang == "ja-JP":
			if v_lang == "ja" or v_lang.begins_with("ja-") or v_lang == "jpn" or v_lang.begins_with("jpn-"):
				add_candidate.call(v_id)
		else:
			if (
				v_lang == "zh" or v_lang.begins_with("zh-")
				or v_lang == "zho" or v_lang.begins_with("zho-")
				or v_lang == "cmn" or v_lang.begins_with("cmn-")
			):
				add_candidate.call(v_id)

	if candidates.is_empty():
		return ""

	# オフラインで低遅延・安定再生できるローカル音声を優先する（Google TTS の -network 音声より優先）
	var best_id: String = candidates[0]
	var best_score: int = -1000
	for vid in candidates:
		var low := vid.to_lower().replace("_", "-")
		var score := 0
		var is_network := low.contains("-network") or low.ends_with("network")
		var is_local := low.contains("-local") or low.ends_with("local")
		if is_local and not is_network:
			score += 30
		elif not is_network:
			score += 20
		if target_lang == "ja-JP":
			if low.contains("ja-jp") or low.contains("jpn-jpn"):
				score += 5
		else:
			# 漢詩の中国語は普通話（簡体字圏 zh-CN / cmn-CN / hans）を優先
			if low.contains("zh-cn") or low.contains("cmn-cn") or low.contains("hans"):
				score += 5
		if score > best_score:
			best_score = score
			best_id = vid
	return best_id


func _speak_native_os_segment(text: String, lang_code: String, rate: float, allow_init_retry: bool) -> void:
	var target_lang := _resolve_recital_lang_code(lang_code)
	var voice_id := _pick_native_tts_voice(target_lang)

	# Android 起動直後は TextToSpeech の非同期初期化が完了していないことがあるため短時間リトライする
	if voice_id.is_empty() and allow_init_retry and DisplayServer.tts_get_voices().is_empty():
		_seg_state = SegState.WAITING_TTS_INIT
		_seg_using_native_tts = false
		_native_tts_init_elapsed = 0.0
		_native_tts_init_poll = 0.0
		_native_tts_pending_text = text
		_native_tts_pending_lang = target_lang
		_native_tts_pending_rate = rate
		return

	if voice_id.is_empty():
		# 対象言語の音声が端末にない場合は他言語へフォールバックせず案内してタイマー進行する
		_seg_state = SegState.SPEAKING
		_seg_using_native_tts = false
		if not _native_tts_missing_notified.has(target_lang):
			_native_tts_missing_notified[target_lang] = true
			if target_lang == "zh-CN":
				AppState.status_message.emit("端末に中国語TTS音声がないため無音で進行します（端末の読み上げ設定で追加可能）")
			else:
				AppState.status_message.emit("端末の日本語TTS音声が見つかりません（端末のテキスト読み上げ設定をご確認ください）")
		return

	_native_utterance_id += 1
	var uid := _native_utterance_id
	_active_native_utterance_id = uid
	_native_tts_started = false
	DisplayServer.tts_stop()
	var volume := 90 if OS.has_feature("android") else 70
	DisplayServer.tts_speak(text, voice_id, volume, 0.95, rate, uid, true)
	_seg_state = SegState.SPEAKING
	_seg_using_native_tts = true


func _on_native_utterance_started(utterance_id: int) -> void:
	if not is_playing or is_paused:
		return
	if _seg_state != SegState.SPEAKING or not _seg_using_native_tts:
		return
	if utterance_id == _active_native_utterance_id:
		_native_tts_started = true


func _on_native_utterance_done(utterance_id: int) -> void:
	if not is_playing or is_paused:
		return
	if _seg_state != SegState.SPEAKING or not _seg_using_native_tts:
		return
	if utterance_id != _active_native_utterance_id:
		return
	_active_native_utterance_id = -1
	_finish_current_segment()


func _speak_default_segment(text: String, lang_code: String, rate: float) -> void:
	var target_lang := _resolve_recital_lang_code(lang_code)
	_seg_state = SegState.SPEAKING
	_seg_using_voice_player = false
	_seg_using_native_tts = false

	if OS.has_feature("web"):
		var win := JavaScriptBridge.get_interface("window")
		if win != null and win.speechSynthesis != null:
			win.speechSynthesis.cancel()
			var utt: Variant = JavaScriptBridge.create_object("SpeechSynthesisUtterance", text)
			if utt != null:
				utt.lang = target_lang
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

	# Android / Windows / macOS / iOS / Linux の OS 標準 TTS
	if _is_native_os_tts_available():
		_speak_native_os_segment(text, target_lang, rate, OS.has_feature("android"))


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
	if _is_native_os_tts_available():
		# キャンセルコールバックが進行中セグメントへ誤反応しないよう発話 ID を進めてから停止する
		_native_utterance_id += 1
		_active_native_utterance_id = -1
		_native_tts_started = false
		DisplayServer.tts_stop()


# -------------------------------------------------------------------------
# chibi-tts (Web 版ブラウザ内蔵 WASM / Android 版 Chibi-TTS_cpp ネイティブ)
# -------------------------------------------------------------------------
func _get_chibi_bridge() -> Variant:
	if not OS.has_feature("web"):
		return null
	var bridge: Variant = JavaScriptBridge.get_interface("SuikoChibiTTS")
	if bridge == null:
		return null
	return bridge


func _get_chibi_android_plugin() -> Object:
	if not OS.has_feature("android"):
		return null
	if _chibi_android_plugin == null and Engine.has_singleton("SuikoChibiTTS"):
		_chibi_android_plugin = Engine.get_singleton("SuikoChibiTTS")
	if _chibi_android_plugin != null and not _chibi_android_signals_connected:
		_chibi_android_signals_connected = true
		if _chibi_android_plugin.has_signal("state_changed"):
			_chibi_android_plugin.connect("state_changed", Callable(self, "_on_chibi_android_state_changed"))
		if _chibi_android_plugin.has_signal("synth_done"):
			_chibi_android_plugin.connect("synth_done", Callable(self, "_on_chibi_android_synth_done"))
		if _chibi_android_plugin.has_signal("synth_error"):
			_chibi_android_plugin.connect("synth_error", Callable(self, "_on_chibi_android_synth_error"))
	return _chibi_android_plugin


func _on_chibi_android_state_changed(st: String, pct: int, err_msg: String) -> void:
	_on_chibi_state_changed([st, pct, err_msg])


func _on_chibi_android_synth_done(req_id: int, pcm_bytes: PackedByteArray, sample_rate: int) -> void:
	var wav := _decode_pcm16_bytes_to_wav(pcm_bytes, sample_rate)
	if req_id == _chibi_active_req_id and _chibi_active_req_token == _recital_token:
		_chibi_active_req_id = -1
		_chibi_active_req_token = -1
		_chibi_waiting_elapsed = 0.0
		if not is_playing or is_paused or _seg_state != SegState.WAITING_CHIBI:
			return
		if wav == null:
			push_warning("[TTSManager] chibi-tts Android PCMデコード失敗")
			_fallback_from_chibi("chibi-tts 音声データの変換に失敗しました（デフォルトTTSを使用）")
			return
		if not _chibi_current_cache_key.is_empty():
			_put_chibi_cache(_chibi_current_cache_key, wav)
		_play_chibi_wav(wav)
		return
	if req_id == _chibi_prefetch_req_id:
		var cache_key := _chibi_prefetch_in_flight_key
		_chibi_prefetch_req_id = -1
		_chibi_prefetch_in_flight_key = ""
		if wav != null:
			_put_chibi_cache(cache_key, wav)
			if _waiting_for_chibi_prefetch_key == cache_key and is_playing and not is_paused and _seg_state == SegState.WAITING_CHIBI:
				_waiting_for_chibi_prefetch_key = ""
				_chibi_waiting_elapsed = 0.0
				_play_chibi_wav(wav)
			else:
				_schedule_next_chibi_prefetch()
		elif _waiting_for_chibi_prefetch_key == cache_key and is_playing and not is_paused and _seg_state == SegState.WAITING_CHIBI:
			_waiting_for_chibi_prefetch_key = ""
			if _seg_index >= 0 and _seg_index < _segments.size():
				var seg: Dictionary = _segments[_seg_index]
				_request_chibi_segment_direct(str(seg.get("text", "")), AppState.get_chibi_voice(), AppState.get_chibi_tone_params(), cache_key)


func _on_chibi_android_synth_error(req_id: int, code: String, msg: String) -> void:
	if req_id == _chibi_active_req_id and _chibi_active_req_token == _recital_token:
		_on_chibi_synth_error([req_id, code, msg])
	elif req_id == _chibi_prefetch_req_id:
		_on_chibi_prefetch_error([req_id, code, msg])


func _ensure_chibi_callbacks() -> void:
	if not OS.has_feature("web"):
		return
	if _chibi_state_cb == null:
		_chibi_state_cb = JavaScriptBridge.create_callback(func(args: Array) -> void:
			_on_chibi_state_changed(args)
		)
	if _chibi_done_cb == null:
		_chibi_done_cb = JavaScriptBridge.create_callback(func(args: Array) -> void:
			_on_chibi_synth_done(args)
		)
	if _chibi_err_cb == null:
		_chibi_err_cb = JavaScriptBridge.create_callback(func(args: Array) -> void:
			_on_chibi_synth_error(args)
		)
	if _chibi_prefetch_done_cb == null:
		_chibi_prefetch_done_cb = JavaScriptBridge.create_callback(func(args: Array) -> void:
			_on_chibi_prefetch_done(args)
		)
	if _chibi_prefetch_err_cb == null:
		_chibi_prefetch_err_cb = JavaScriptBridge.create_callback(func(args: Array) -> void:
			_on_chibi_prefetch_error(args)
		)


func warmup_chibi_tts() -> void:
	if OS.has_feature("android"):
		var plugin := _get_chibi_android_plugin()
		if plugin == null or not bool(plugin.call("isSupported")):
			return
		if str(plugin.call("getState")) == "ready":
			_chibi_ready_notified = true
			return
		plugin.call("warmup")
		return
	var bridge: Variant = _get_chibi_bridge()
	if bridge == null:
		return
	if not bool(bridge.isSupported()):
		return
	_ensure_chibi_callbacks()
	var cur_state := str(bridge.getState())
	if cur_state == "ready":
		_chibi_ready_notified = true
		return
	bridge.warmup(_chibi_state_cb)


func _on_chibi_state_changed(args: Array) -> void:
	if args.is_empty():
		return
	var st := str(args[0])
	var pct := int(args[1]) if args.size() >= 2 else 0
	var err_msg := str(args[2]) if args.size() >= 3 else ""
	if st == "loading":
		if OS.has_feature("android"):
			# Android 内蔵モデルは一瞬で展開・初期化されるため進捗トーストは抑制する
			return
		var bucket := int(pct / 25) * 25
		if bucket != _chibi_last_notified_bucket:
			_chibi_last_notified_bucket = bucket
			if pct > 0:
				AppState.status_message.emit("chibi-tts モデル読み込み中... (%d%%)" % pct)
			else:
				AppState.status_message.emit("chibi-tts モデルを読み込み中（初回のみ約10MB取得）...")
	elif st == "ready":
		_chibi_last_notified_bucket = 100
		if not _chibi_ready_notified:
			_chibi_ready_notified = true
			if not OS.has_feature("android"):
				AppState.status_message.emit("chibi-tts の準備が完了しました")
	elif st == "error":
		_chibi_last_notified_bucket = -1
		if not err_msg.is_empty():
			push_warning("[TTSManager] chibi-tts ロード失敗: %s" % err_msg)


func _build_chibi_cache_key(voice: String, tone_id: String, rate: float, text: String) -> String:
	return "%s|%s|%.2f|%s" % [voice, tone_id, rate, text]


func _put_chibi_cache(cache_key: String, wav: AudioStreamWAV) -> void:
	if cache_key.is_empty() or wav == null:
		return
	_chibi_audio_cache[cache_key] = wav
	var existing_idx := _chibi_cache_order.find(cache_key)
	if existing_idx >= 0:
		_chibi_cache_order.remove_at(existing_idx)
	_chibi_cache_order.append(cache_key)
	while _chibi_cache_order.size() > CHIBI_AUDIO_CACHE_MAX:
		var oldest: String = _chibi_cache_order.pop_front()
		_chibi_audio_cache.erase(oldest)


func _cancel_active_chibi_request() -> void:
	if _chibi_active_req_id >= 0:
		if OS.has_feature("android"):
			var plugin := _get_chibi_android_plugin()
			if plugin != null:
				plugin.call("cancel", _chibi_active_req_id)
		else:
			var bridge: Variant = _get_chibi_bridge()
			if bridge != null:
				bridge.cancel(_chibi_active_req_id)
	_chibi_active_req_id = -1
	_chibi_active_req_token = -1
	_chibi_waiting_elapsed = 0.0


func cancel_chibi_prefetch() -> void:
	_chibi_prefetch_token += 1
	if _chibi_prefetch_req_id >= 0:
		if OS.has_feature("android"):
			var plugin := _get_chibi_android_plugin()
			if plugin != null:
				plugin.call("cancel", _chibi_prefetch_req_id)
		else:
			var bridge: Variant = _get_chibi_bridge()
			if bridge != null:
				bridge.cancel(_chibi_prefetch_req_id)
	_chibi_prefetch_req_id = -1
	_chibi_prefetch_in_flight_key = ""
	_waiting_for_chibi_prefetch_key = ""


func _decode_pcm16_bytes_to_wav(raw: PackedByteArray, sample_rate: int = 24000) -> AudioStreamWAV:
	if raw.is_empty():
		return null
	var wav := AudioStreamWAV.new()
	wav.format = AudioStreamWAV.FORMAT_16_BITS
	wav.mix_rate = maxi(8000, sample_rate)
	wav.stereo = false
	wav.data = raw
	return wav


func _decode_pcm16_base64_to_wav(b64_data: String, sample_rate: int = 24000) -> AudioStreamWAV:
	var trimmed := b64_data.strip_edges()
	if trimmed.is_empty():
		return null
	return _decode_pcm16_bytes_to_wav(Marshalls.base64_to_raw(trimmed), sample_rate)


func _fallback_from_chibi(reason_msg: String) -> void:
	_cancel_active_chibi_request()
	cancel_chibi_prefetch()
	_fallback_to_default = true
	if not reason_msg.is_empty():
		AppState.status_message.emit(reason_msg)
	if is_playing and not is_paused and _seg_index >= 0 and _seg_index < _segments.size():
		var seg: Dictionary = _segments[_seg_index]
		_speak_default_segment(str(seg.get("text", "")), _current_lang_code, _current_rate)


func _handle_chibi_timeout() -> void:
	push_warning("[TTSManager] chibi-tts 応答タイムアウト (%.1fs)" % _chibi_waiting_timeout)
	_fallback_from_chibi("chibi-tts の応答がタイムアウトしました（デフォルトTTSを使用）")


func _speak_chibi_segment(text: String) -> void:
	var is_android := OS.has_feature("android")
	var cur_state := "idle"
	if is_android:
		var plugin := _get_chibi_android_plugin()
		if plugin == null or not bool(plugin.call("isSupported")):
			_fallback_from_chibi("chibi-tts 内蔵モデルが利用できないためデフォルトTTSで朗読します")
			return
		cur_state = str(plugin.call("getState"))
	else:
		var bridge: Variant = _get_chibi_bridge()
		if bridge == null:
			_fallback_from_chibi("chibi-tts ランタイムが未配置のためデフォルトTTSで朗読します")
			return
		if not bool(bridge.isSupported()):
			_fallback_from_chibi("このブラウザは chibi-tts（WASM SIMD）非対応のためデフォルトTTSを使用します")
			return
		cur_state = str(bridge.getState())

	var voice := AppState.get_chibi_voice()
	var tone_params := AppState.get_chibi_tone_params()
	var tone_id := str(tone_params.get("id", "standard"))
	var cache_key := _build_chibi_cache_key(voice, tone_id, _current_rate, text)
	_chibi_current_cache_key = cache_key

	# 1. 先読み済み LRU キャッシュにヒットすれば待ち時間 0 秒で即再生
	if _chibi_audio_cache.has(cache_key):
		var cached_wav: AudioStreamWAV = _chibi_audio_cache[cache_key]
		if cached_wav != null:
			_play_chibi_wav(cached_wav)
			return

	# 2. 同じキーがバックグラウンド先読み中なら完了を待つ
	if _chibi_prefetch_req_id >= 0 and _chibi_prefetch_in_flight_key == cache_key:
		_seg_state = SegState.WAITING_CHIBI
		_chibi_waiting_elapsed = 0.0
		_chibi_waiting_timeout = CHIBI_LOAD_TIMEOUT if cur_state != "ready" else CHIBI_SYNTH_TIMEOUT
		_waiting_for_chibi_prefetch_key = cache_key
		return

	_request_chibi_segment_direct(text, voice, tone_params, cache_key)


func _request_chibi_segment_direct(text: String, voice: String, tone_params: Dictionary, cache_key: String) -> void:
	var pitch_shift := float(tone_params.get("pitch_shift", 0.0))
	var pitch_range := float(tone_params.get("pitch_range", 0.95))

	if OS.has_feature("android"):
		var plugin := _get_chibi_android_plugin()
		if plugin == null or not bool(plugin.call("isSupported")):
			_fallback_from_chibi("chibi-tts 内蔵モデルが利用できないためデフォルトTTSを使用します")
			return
		_cancel_active_chibi_request()
		var is_ready := (str(plugin.call("getState")) == "ready")
		_chibi_current_cache_key = cache_key
		_chibi_active_req_token = _recital_token
		_chibi_waiting_elapsed = 0.0
		_chibi_waiting_timeout = CHIBI_SYNTH_TIMEOUT if is_ready else CHIBI_LOAD_TIMEOUT
		_seg_state = SegState.WAITING_CHIBI
		_chibi_active_req_id = int(plugin.call("synthesize", text, voice, _current_rate, pitch_shift, pitch_range, 0))
		return

	var bridge: Variant = _get_chibi_bridge()
	if bridge == null:
		_fallback_from_chibi("chibi-tts に接続できないためデフォルトTTSを使用します")
		return
	_ensure_chibi_callbacks()
	_cancel_active_chibi_request()
	bridge.addStateListener(_chibi_state_cb)

	var is_ready := (str(bridge.getState()) == "ready")
	_chibi_current_cache_key = cache_key
	_chibi_active_req_token = _recital_token
	_chibi_waiting_elapsed = 0.0
	_chibi_waiting_timeout = CHIBI_SYNTH_TIMEOUT if is_ready else CHIBI_LOAD_TIMEOUT
	_seg_state = SegState.WAITING_CHIBI

	_chibi_active_req_id = int(bridge.synthesize(
		text,
		voice,
		_current_rate,
		pitch_shift,
		pitch_range,
		0,
		_chibi_done_cb,
		_chibi_err_cb
	))


func _on_chibi_synth_done(args: Array) -> void:
	if args.size() < 2:
		return
	var req_id := int(args[0])
	if req_id != _chibi_active_req_id or _chibi_active_req_token != _recital_token:
		return
	_chibi_active_req_id = -1
	_chibi_active_req_token = -1
	_chibi_waiting_elapsed = 0.0
	if not is_playing or is_paused or _seg_state != SegState.WAITING_CHIBI:
		return

	var pcm_b64 := str(args[1])
	var sample_rate := int(args[2]) if args.size() >= 3 else 24000
	var wav := _decode_pcm16_base64_to_wav(pcm_b64, sample_rate)
	if wav == null:
		push_warning("[TTSManager] chibi-tts PCMデコード失敗")
		_fallback_from_chibi("chibi-tts 音声データの変換に失敗しました（デフォルトTTSを使用）")
		return

	if not _chibi_current_cache_key.is_empty():
		_put_chibi_cache(_chibi_current_cache_key, wav)
	_play_chibi_wav(wav)


func _on_chibi_synth_error(args: Array) -> void:
	var req_id := int(args[0]) if args.size() >= 1 else -1
	var code := str(args[1]) if args.size() >= 2 else "SYNTH_ERROR"
	var msg := str(args[2]) if args.size() >= 3 else ""
	if req_id != _chibi_active_req_id or _chibi_active_req_token != _recital_token:
		return
	_chibi_active_req_id = -1
	_chibi_active_req_token = -1
	_chibi_waiting_elapsed = 0.0
	if not is_playing or is_paused or _seg_state != SegState.WAITING_CHIBI:
		return

	push_warning("[TTSManager] chibi-tts 合成失敗: code=%s msg=%s" % [code, msg])
	if code == "NOTHING_TO_SAY":
		# 記号のみ等で発話内容がない句はデフォルトへ切り替えず次句へ進める
		_finish_current_segment()
		return
	_fallback_from_chibi("chibi-tts の音声生成に失敗しました（デフォルトTTSを使用）")


func _play_chibi_wav(wav: AudioStreamWAV) -> void:
	_voice_player.stream = wav
	_voice_player.play()
	_seg_state = SegState.SPEAKING
	_seg_elapsed = 0.0
	_seg_est_duration = maxf(0.4, wav.get_length())
	_seg_using_voice_player = true
	_seg_using_native_tts = false
	_schedule_next_chibi_prefetch()


## 優先順位に従って、未キャッシュの次の chibi-tts 先読み対象テキストを 1 句だけ返す
func _pick_next_chibi_prefetch_text(voice: String, tone_id: String, rate: float) -> String:
	var candidates := PackedStringArray()

	# 1. 現在フェーズの残り句（日本語フェーズ時）
	if _current_lang_code == "ja-JP" and not _segments.is_empty():
		var start_idx := maxi(0, _seg_index + 1)
		for i in range(start_idx, _segments.size()):
			var seg_item: Variant = _segments[i]
			if seg_item is Dictionary:
				var t := str(seg_item.get("text", "")).strip_edges()
				if not t.is_empty():
					candidates.append(t)

	# 2. 同一詩内の次フェーズ（日本語のみ）
	for entry_var in _phase_queue:
		if not (entry_var is Dictionary):
			continue
		var entry: Dictionary = entry_var
		if str(entry.get("lang_code", "ja-JP")) != "ja-JP":
			continue
		var norm_phase := "meaning" if str(entry.get("phase", "poem")) == "meaning" else "poem"
		var p_segs := ReadingNormalizer.build_recital_segments(
			str(entry.get("raw_text", "")),
			str(_current_poem.get("type", "")),
			"ja-JP",
			norm_phase
		)
		for ps in p_segs:
			if ps is Dictionary:
				var pt := str(ps.get("text", "")).strip_edges()
				if not pt.is_empty():
					candidates.append(pt)

	# 3. 同一詩内の現代語訳（ON 時）
	if current_phase != "meaning" and bool(AppState.settings.get("read_meaning_tts", false)) and not _current_poem.is_empty():
		var meaning := str(_current_poem.get("meaning", "")).strip_edges()
		if not meaning.is_empty():
			var m_segs := ReadingNormalizer.build_recital_segments(meaning, str(_current_poem.get("type", "")), "ja-JP", "meaning")
			for ms in m_segs:
				if ms is Dictionary:
					var mt := str(ms.get("text", "")).strip_edges()
					if not mt.is_empty():
						candidates.append(mt)

	# 4. 次の詩（通常・シャッフル時の次詩、または AI 毎回生成の裏先読み済み詩）の全句
	var next_poem := AppState.peek_next_poem()
	if next_poem.is_empty() and AppState.is_ai_realtime_every_enabled() and not _prefetched_realtime_poem.is_empty():
		next_poem = _prefetched_realtime_poem
	if not next_poem.is_empty():
		var next_texts := _collect_aivis_texts_for_poem(next_poem)
		for nt in next_texts:
			candidates.append(nt)

	for txt in candidates:
		var k := _build_chibi_cache_key(voice, tone_id, rate, txt)
		if not _chibi_audio_cache.has(k) and k != _chibi_prefetch_in_flight_key:
			return txt
	return ""


## chibi-tts のバックグラウンド直列先読みを 1 句進める
func _schedule_next_chibi_prefetch() -> void:
	if _fallback_to_default:
		return
	if AppState.get_effective_tts_engine() != "chibi":
		return
	if _chibi_prefetch_req_id >= 0:
		return

	var is_android := OS.has_feature("android")
	var plugin: Object = null
	var bridge: Variant = null
	if is_android:
		plugin = _get_chibi_android_plugin()
		if plugin == null or not bool(plugin.call("isSupported")):
			return
		if str(plugin.call("getState")) != "ready":
			return
	else:
		bridge = _get_chibi_bridge()
		if bridge == null or not bool(bridge.isSupported()):
			return
		if str(bridge.getState()) != "ready":
			return

	var voice := AppState.get_chibi_voice()
	var tone_params := AppState.get_chibi_tone_params()
	var tone_id := str(tone_params.get("id", "standard"))
	var rate := clampf(float(AppState.settings.get("speech_rate", 0.85)), 0.5, 1.5)
	var next_txt := _pick_next_chibi_prefetch_text(voice, tone_id, rate)
	if next_txt.is_empty():
		return

	var cache_key := _build_chibi_cache_key(voice, tone_id, rate, next_txt)
	_chibi_prefetch_token += 1
	_chibi_prefetch_in_flight_key = cache_key
	var pitch_shift := float(tone_params.get("pitch_shift", 0.0))
	var pitch_range := float(tone_params.get("pitch_range", 0.95))
	if is_android:
		_chibi_prefetch_req_id = int(plugin.call("synthesize", next_txt, voice, rate, pitch_shift, pitch_range, 0))
	else:
		_ensure_chibi_callbacks()
		_chibi_prefetch_req_id = int(bridge.synthesize(
			next_txt,
			voice,
			rate,
			pitch_shift,
			pitch_range,
			0,
			_chibi_prefetch_done_cb,
			_chibi_prefetch_err_cb
		))


func _on_chibi_prefetch_done(args: Array) -> void:
	if args.size() < 2:
		return
	var req_id := int(args[0])
	if req_id != _chibi_prefetch_req_id:
		return
	var cache_key := _chibi_prefetch_in_flight_key
	_chibi_prefetch_req_id = -1
	_chibi_prefetch_in_flight_key = ""

	var pcm_b64 := str(args[1])
	var sample_rate := int(args[2]) if args.size() >= 3 else 24000
	var wav := _decode_pcm16_base64_to_wav(pcm_b64, sample_rate)
	if wav != null:
		_put_chibi_cache(cache_key, wav)
		if _waiting_for_chibi_prefetch_key == cache_key and is_playing and not is_paused and _seg_state == SegState.WAITING_CHIBI:
			_waiting_for_chibi_prefetch_key = ""
			_chibi_waiting_elapsed = 0.0
			_play_chibi_wav(wav)
		else:
			_schedule_next_chibi_prefetch()
	elif _waiting_for_chibi_prefetch_key == cache_key and is_playing and not is_paused and _seg_state == SegState.WAITING_CHIBI:
		_waiting_for_chibi_prefetch_key = ""
		if _seg_index >= 0 and _seg_index < _segments.size():
			var seg: Dictionary = _segments[_seg_index]
			_request_chibi_segment_direct(str(seg.get("text", "")), AppState.get_chibi_voice(), AppState.get_chibi_tone_params(), cache_key)


func _on_chibi_prefetch_error(args: Array) -> void:
	var req_id := int(args[0]) if args.size() >= 1 else -1
	if req_id != _chibi_prefetch_req_id:
		return
	var cache_key := _chibi_prefetch_in_flight_key
	_chibi_prefetch_req_id = -1
	_chibi_prefetch_in_flight_key = ""
	if _waiting_for_chibi_prefetch_key == cache_key and is_playing and not is_paused and _seg_state == SegState.WAITING_CHIBI:
		_waiting_for_chibi_prefetch_key = ""
		if _seg_index >= 0 and _seg_index < _segments.size():
			var seg: Dictionary = _segments[_seg_index]
			_request_chibi_segment_direct(str(seg.get("text", "")), AppState.get_chibi_voice(), AppState.get_chibi_tone_params(), cache_key)


func warmup_aivis_speaker(force: bool = false) -> void:
	if not AppState.is_aivis_tts_platform_supported():
		return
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


func _build_aivis_cache_key(base_url: String, speaker: int, rate: float, text: String) -> String:
	return "%s|%d|%.2f|%s" % [base_url, speaker, rate, text]


func _put_aivis_cache(cache_key: String, wav: AudioStreamWAV) -> void:
	if cache_key.is_empty() or wav == null:
		return
	_aivis_audio_cache[cache_key] = wav
	var existing_idx := _aivis_cache_order.find(cache_key)
	if existing_idx >= 0:
		_aivis_cache_order.remove_at(existing_idx)
	_aivis_cache_order.append(cache_key)
	while _aivis_cache_order.size() > AIVIS_AUDIO_CACHE_MAX:
		var oldest: String = _aivis_cache_order.pop_front()
		_aivis_audio_cache.erase(oldest)


func cancel_aivis_prefetch() -> void:
	_prefetch_token += 1
	_prefetch_in_flight_key = ""
	_prefetch_stage = 0
	_waiting_for_aivis_prefetch_key = ""
	if _http_prefetch != null:
		_http_prefetch.cancel_request()


func _speak_aivis_segment(text: String) -> void:
	var base_url := str(AppState.settings.get("aivis_url", "http://127.0.0.1:10101")).strip_edges().trim_suffix("/")
	var speaker := int(AppState.settings.get("aivis_speaker", 888753760))
	if base_url.is_empty():
		_fallback_to_default = true
		_speak_default_segment(text, _current_lang_code, _current_rate)
		return
	var cache_key := _build_aivis_cache_key(base_url, speaker, _current_rate, text)
	_aivis_current_cache_key = cache_key

	# 1. 先読み済み LRU キャッシュにヒットすれば待ち時間 0 秒で即再生する
	if _aivis_audio_cache.has(cache_key):
		var cached_wav: AudioStreamWAV = _aivis_audio_cache[cache_key]
		if cached_wav != null:
			_play_aivis_wav(cached_wav)
			return

	# 2. ちょうど同じキーがバックグラウンド先読み進行中なら二重送信せず完了を待つ
	if _prefetch_stage > 0 and _prefetch_in_flight_key == cache_key:
		_seg_state = SegState.WAITING_HTTP
		_waiting_for_aivis_prefetch_key = cache_key
		return

	_request_aivis_segment_direct(text)


func _request_aivis_segment_direct(text: String) -> void:
	var base_url := str(AppState.settings.get("aivis_url", "http://127.0.0.1:10101")).strip_edges().trim_suffix("/")
	var speaker := int(AppState.settings.get("aivis_speaker", 888753760))
	if base_url.is_empty():
		_fallback_to_default = true
		_speak_default_segment(text, _current_lang_code, _current_rate)
		return
	_aivis_current_cache_key = _build_aivis_cache_key(base_url, speaker, _current_rate, text)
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
	# 現在句の再生中に、残り句 → 現代語訳 → 次の詩の全句を裏で順に先読みする
	_schedule_next_aivis_prefetch()


## 指定した詩について AivisSpeech で朗読する全セグメント文字列を順番に収集する
func _collect_aivis_texts_for_poem(poem: Dictionary) -> PackedStringArray:
	var texts := PackedStringArray()
	if poem.is_empty():
		return texts
	var ptype := str(poem.get("type", ""))
	var kanshi_lang := str(AppState.settings.get("kanshi_lang", "ja"))
	# 漢詩で「中国語のみ（zh）」のときは AivisSpeech 対象外
	if ptype == "kanshi" and kanshi_lang == "zh":
		return texts
	var ja_text := str(poem.get("text", "")).strip_edges()
	if not ja_text.is_empty():
		var segs := ReadingNormalizer.build_recital_segments(ja_text, ptype, "ja-JP", "poem")
		for seg_item in segs:
			if seg_item is Dictionary:
				var t := str(seg_item.get("text", "")).strip_edges()
				if not t.is_empty():
					texts.append(t)
	if bool(AppState.settings.get("read_meaning_tts", false)):
		var meaning := str(poem.get("meaning", "")).strip_edges()
		if not meaning.is_empty():
			var m_segs := ReadingNormalizer.build_recital_segments(meaning, ptype, "ja-JP", "meaning")
			for m_item in m_segs:
				if m_item is Dictionary:
					var mt := str(m_item.get("text", "")).strip_edges()
					if not mt.is_empty():
						texts.append(mt)
	return texts


## 優先順位に従って、未キャッシュの次の AivisSpeech 先読み対象テキストを 1 句だけ返す
func _pick_next_aivis_prefetch_text(base_url: String, speaker: int, rate: float) -> String:
	var candidates := PackedStringArray()

	# 1. 現在フェーズの残り句（日本語フェーズ時）
	if _current_lang_code == "ja-JP" and not _segments.is_empty():
		var start_idx := maxi(0, _seg_index + 1)
		for i in range(start_idx, _segments.size()):
			var seg_item: Variant = _segments[i]
			if seg_item is Dictionary:
				var t := str(seg_item.get("text", "")).strip_edges()
				if not t.is_empty():
					candidates.append(t)

	# 2. 同一詩内の次フェーズ（日本語のみ）
	for entry_var in _phase_queue:
		if not (entry_var is Dictionary):
			continue
		var entry: Dictionary = entry_var
		if str(entry.get("lang_code", "ja-JP")) != "ja-JP":
			continue
		var norm_phase := "meaning" if str(entry.get("phase", "poem")) == "meaning" else "poem"
		var p_segs := ReadingNormalizer.build_recital_segments(
			str(entry.get("raw_text", "")),
			str(_current_poem.get("type", "")),
			"ja-JP",
			norm_phase
		)
		for ps in p_segs:
			if ps is Dictionary:
				var pt := str(ps.get("text", "")).strip_edges()
				if not pt.is_empty():
					candidates.append(pt)

	# 3. 同一詩内の現代語訳（ON 時）
	if current_phase != "meaning" and bool(AppState.settings.get("read_meaning_tts", false)) and not _current_poem.is_empty():
		var meaning := str(_current_poem.get("meaning", "")).strip_edges()
		if not meaning.is_empty():
			var m_segs := ReadingNormalizer.build_recital_segments(meaning, str(_current_poem.get("type", "")), "ja-JP", "meaning")
			for ms in m_segs:
				if ms is Dictionary:
					var mt := str(ms.get("text", "")).strip_edges()
					if not mt.is_empty():
						candidates.append(mt)

	# 4. 次の詩（通常・シャッフル時の次詩、または AI 毎回生成の裏先読み済み詩）の全句
	var next_poem := AppState.peek_next_poem()
	if next_poem.is_empty() and AppState.is_ai_realtime_every_enabled() and not _prefetched_realtime_poem.is_empty():
		next_poem = _prefetched_realtime_poem
	if not next_poem.is_empty():
		var next_texts := _collect_aivis_texts_for_poem(next_poem)
		for nt in next_texts:
			candidates.append(nt)

	for txt in candidates:
		var k := _build_aivis_cache_key(base_url, speaker, rate, txt)
		if not _aivis_audio_cache.has(k) and k != _prefetch_in_flight_key:
			return txt
	return ""


## AivisSpeech のバックグラウンド直列先読みを 1 句進める
func _schedule_next_aivis_prefetch() -> void:
	if _http_prefetch == null or _fallback_to_default:
		return
	if AppState.get_effective_tts_engine() != "aivis":
		return
	if _prefetch_stage != 0:
		return
	var base_url := str(AppState.settings.get("aivis_url", "http://127.0.0.1:10101")).strip_edges().trim_suffix("/")
	if base_url.is_empty():
		return
	var speaker := int(AppState.settings.get("aivis_speaker", 888753760))
	var rate := clampf(float(AppState.settings.get("speech_rate", 0.85)), 0.5, 1.5)
	var next_txt := _pick_next_aivis_prefetch_text(base_url, speaker, rate)
	if next_txt.is_empty():
		return

	var cache_key := _build_aivis_cache_key(base_url, speaker, rate, next_txt)
	_prefetch_token += 1
	var req_token := _prefetch_token
	_prefetch_in_flight_key = cache_key
	_prefetch_stage = 1
	_http_prefetch.timeout = 8.0
	_http_prefetch.set_meta("pre_token", req_token)
	_http_prefetch.set_meta("pre_key", cache_key)
	_http_prefetch.set_meta("pre_base_url", base_url)
	_http_prefetch.set_meta("pre_speaker", speaker)
	_http_prefetch.set_meta("pre_rate", rate)
	var url := "%s/audio_query?text=%s&speaker=%d" % [base_url, next_txt.uri_encode(), speaker]
	var err := _http_prefetch.request(url, PackedStringArray(), HTTPClient.METHOD_POST, "")
	if err != OK:
		_prefetch_in_flight_key = ""
		_prefetch_stage = 0


func _on_prefetch_http_completed(result: int, response_code: int, _headers: PackedStringArray, body: PackedByteArray) -> void:
	var req_token := int(_http_prefetch.get_meta("pre_token", -1))
	if req_token != _prefetch_token:
		return
	var cache_key := str(_http_prefetch.get_meta("pre_key", ""))
	var cur_stage := _prefetch_stage
	var base_url := str(_http_prefetch.get_meta("pre_base_url", ""))
	var speaker := int(_http_prefetch.get_meta("pre_speaker", 888753760))
	var rate := float(_http_prefetch.get_meta("pre_rate", 0.85))

	if result != HTTPRequest.RESULT_SUCCESS or response_code < 200 or response_code >= 300:
		_prefetch_in_flight_key = ""
		_prefetch_stage = 0
		push_warning("[TTSManager] AivisSpeech 先読み失敗: stage=%d result=%d code=%d" % [cur_stage, result, response_code])
		# 再生側がこの先読みを待っていた場合は通常経路で再試行する
		if _waiting_for_aivis_prefetch_key == cache_key and is_playing and not is_paused and _seg_state == SegState.WAITING_HTTP:
			_waiting_for_aivis_prefetch_key = ""
			if _seg_index >= 0 and _seg_index < _segments.size():
				var seg: Dictionary = _segments[_seg_index]
				_request_aivis_segment_direct(str(seg.get("text", "")))
		return

	if cur_stage == 1:
		_prefetch_stage = 2
		_http_prefetch.timeout = 60.0
		var url := "%s/synthesis?speaker=%d" % [base_url, speaker]
		var headers := PackedStringArray(["Content-Type: application/json"])
		var synth_body := _apply_aivis_speed_scale(body, rate)
		var err := _http_prefetch.request(url, headers, HTTPClient.METHOD_POST, synth_body)
		if err != OK:
			_prefetch_in_flight_key = ""
			_prefetch_stage = 0
			if _waiting_for_aivis_prefetch_key == cache_key and is_playing and not is_paused and _seg_state == SegState.WAITING_HTTP:
				_waiting_for_aivis_prefetch_key = ""
				if _seg_index >= 0 and _seg_index < _segments.size():
					var seg: Dictionary = _segments[_seg_index]
					_request_aivis_segment_direct(str(seg.get("text", "")))
	elif cur_stage == 2:
		_prefetch_in_flight_key = ""
		_prefetch_stage = 0
		var wav := _parse_wav_bytes(body)
		if wav != null:
			_put_aivis_cache(cache_key, wav)
			if _waiting_for_aivis_prefetch_key == cache_key and is_playing and not is_paused and _seg_state == SegState.WAITING_HTTP:
				_waiting_for_aivis_prefetch_key = ""
				_play_aivis_wav(wav)
			else:
				# 1 句の先読み完了後、次の未キャッシュ句へ直列連鎖する
				_schedule_next_aivis_prefetch()
		elif _waiting_for_aivis_prefetch_key == cache_key and is_playing and not is_paused and _seg_state == SegState.WAITING_HTTP:
			_waiting_for_aivis_prefetch_key = ""
			if _seg_index >= 0 and _seg_index < _segments.size():
				var seg: Dictionary = _segments[_seg_index]
				_request_aivis_segment_direct(str(seg.get("text", "")))


func _apply_aivis_speed_scale(query_body: PackedByteArray, rate_override: float = -1.0) -> String:
	var raw := query_body.get_string_from_utf8()
	var parsed: Variant = JSON.parse_string(raw)
	if parsed is Dictionary:
		parsed["speedScale"] = rate_override if rate_override > 0.0 else _current_rate
		return JSON.stringify(parsed)
	return raw


func _format_tts_http_error(stage: int, result: int, response_code: int, body: PackedByteArray) -> String:
	var is_gemini := (stage == 3 or stage == 4)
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


func _build_gemini_cache_key(voice_name: String, style_id: String, lang_code: String, phase: String, body_text: String) -> String:
	return "%s|%s|%s|%s|%s" % [voice_name, style_id, lang_code, phase, body_text]


func _put_gemini_cache(cache_key: String, wav: AudioStreamWAV) -> void:
	if cache_key.is_empty() or wav == null:
		return
	_gemini_audio_cache[cache_key] = wav
	var existing_idx := _gemini_cache_order.find(cache_key)
	if existing_idx >= 0:
		_gemini_cache_order.remove_at(existing_idx)
	_gemini_cache_order.append(cache_key)
	while _gemini_cache_order.size() > GEMINI_AUDIO_CACHE_MAX:
		var oldest: String = _gemini_cache_order.pop_front()
		_gemini_audio_cache.erase(oldest)


func cancel_gemini_prefetch() -> void:
	_gemini_prefetch_token += 1
	_gemini_prefetch_in_flight_key = ""
	_gemini_prefetch_stage = 0
	_waiting_for_gemini_prefetch_key = ""
	if _http_gemini_prefetch != null:
		_http_gemini_prefetch.cancel_request()


func _play_gemini_wav(wav: AudioStreamWAV) -> void:
	_voice_player.stream = wav
	_voice_player.play()
	_seg_state = SegState.SPEAKING
	_phase_elapsed = 0.0
	_phase_duration = maxf(3.0, wav.get_length() + 0.6)
	# 現在フェーズの再生が始まったタイミングで、次フェーズまたは次の詩の音声を裏で先取りする
	_schedule_next_gemini_prefetch()


func _start_gemini_single_shot(api_key: String) -> void:
	var ptype := str(_current_poem.get("type", ""))
	var norm_phase := "meaning" if current_phase == "meaning" else "poem"
	var voice_name := AppState.get_gemini_voice()
	var style_id := AppState.get_gemini_style()
	var body_text := ReadingNormalizer.build_gemini_tts_body(_segments, ptype, _current_lang_code, norm_phase)
	var style_text := ReadingNormalizer.build_gemini_tts_style(ptype, _current_lang_code, norm_phase, style_id)
	var cache_key := _build_gemini_cache_key(voice_name, style_id, _current_lang_code, norm_phase, body_text)
	_gemini_current_cache_key = cache_key

	# 1. 先読みキャッシュにヒットすれば待ち時間 0 秒で即再生
	if _gemini_audio_cache.has(cache_key):
		var cached_wav: AudioStreamWAV = _gemini_audio_cache[cache_key]
		if cached_wav != null:
			_play_gemini_wav(cached_wav)
			return

	# 2. ちょうど同じキーがバックグラウンド先読み中なら二重送信せず完了を待つ
	if _gemini_prefetch_stage > 0 and _gemini_prefetch_in_flight_key == cache_key:
		_seg_state = SegState.WAITING_HTTP
		_waiting_for_gemini_prefetch_key = cache_key
		return

	_aivis_stage = 3
	_seg_state = SegState.WAITING_HTTP
	_http_request_token = _recital_token
	# 長めの詩や現代語訳・混雑時にもタイムアウトしにくいよう 60 秒を確保する
	_http_tts.timeout = 60.0
	var url := "https://generativelanguage.googleapis.com/v1beta/interactions"
	var body := JSON.stringify({
		"model": "gemini-3.8-flash-tts",
		"input": [{
			"type": "user_input",
			"content": [{
				"type": "text",
				"text": body_text,
				"annotations": [{
					"type": "speech_metadata",
					"style": style_text,
				}],
			}],
		}],
		"response_format": {
			"type": "audio",
			"mime_type": "audio/wav",
			"sample_rate": 24000,
		},
		"generation_config": {
			"speech_config": [
				{"voice": voice_name},
			],
		},
	})
	var headers := PackedStringArray([
		"Content-Type: application/json",
		"x-goog-api-key: %s" % api_key,
		"Api-Revision: 2026-05-20",
	])
	var err := _http_tts.request(url, headers, HTTPClient.METHOD_POST, body)
	if err != OK:
		_start_gemini_legacy_fallback(api_key)


## 指定した詩について Gemini TTS で先読みすべき全フェーズ候補（本文・書き下し文・現代語訳）を順に収集する
func _collect_gemini_targets_for_poem(poem: Dictionary) -> Array:
	var targets: Array = []
	if poem.is_empty():
		return targets
	var ptype := str(poem.get("type", ""))
	var kanshi_lang := str(AppState.settings.get("kanshi_lang", "ja"))
	var ja_text := str(poem.get("text", "")).strip_edges()
	var zh_text := str(poem.get("chinese", "")).strip_edges()
	if zh_text.is_empty():
		zh_text = str(poem.get("original", "")).strip_edges()

	if ptype == "kanshi" and kanshi_lang == "zh_ja":
		if not zh_text.is_empty():
			targets.append({"raw_text": zh_text, "ptype": ptype, "lang_code": "zh-CN", "norm_phase": "poem"})
		if not ja_text.is_empty():
			targets.append({"raw_text": ja_text, "ptype": ptype, "lang_code": "ja-JP", "norm_phase": "poem"})
	elif ptype == "kanshi" and kanshi_lang == "zh" and not zh_text.is_empty():
		targets.append({"raw_text": zh_text, "ptype": ptype, "lang_code": "zh-CN", "norm_phase": "poem"})
	elif not ja_text.is_empty():
		targets.append({"raw_text": ja_text, "ptype": ptype, "lang_code": "ja-JP", "norm_phase": "poem"})

	if bool(AppState.settings.get("read_meaning_tts", false)):
		var meaning := str(poem.get("meaning", "")).strip_edges()
		if not meaning.is_empty():
			targets.append({"raw_text": meaning, "ptype": ptype, "lang_code": "ja-JP", "norm_phase": "meaning"})
	return targets


## 優先順位に従って、未キャッシュの次の Gemini TTS 先読み対象を 1 件返す
func _pick_next_gemini_prefetch_target() -> Dictionary:
	var voice_name := AppState.get_gemini_voice()
	var style_id := AppState.get_gemini_style()
	var candidates: Array = []

	# 1. 同一詩内の次フェーズ（例：漢詩 zh_ja の書き下し文）
	for entry_var in _phase_queue:
		if not (entry_var is Dictionary):
			continue
		var entry: Dictionary = entry_var
		var next_phase := str(entry.get("phase", "poem"))
		var norm_phase := "meaning" if next_phase == "meaning" else "poem"
		candidates.append({
			"raw_text": str(entry.get("raw_text", "")),
			"ptype": str(_current_poem.get("type", "")),
			"lang_code": str(entry.get("lang_code", "ja-JP")),
			"norm_phase": norm_phase,
		})

	# 2. 同一詩内の現代語訳（ON 時）
	if current_phase != "meaning" and bool(AppState.settings.get("read_meaning_tts", false)) and not _current_poem.is_empty():
		var meaning := str(_current_poem.get("meaning", "")).strip_edges()
		if not meaning.is_empty():
			candidates.append({
				"raw_text": meaning,
				"ptype": str(_current_poem.get("type", "")),
				"lang_code": "ja-JP",
				"norm_phase": "meaning",
			})

	# 3. 次の詩（通常・シャッフル時の次詩、または AI 毎回生成の先読み済み詩）の本文＋現代語訳
	var next_poem := AppState.peek_next_poem()
	if next_poem.is_empty() and AppState.is_ai_realtime_every_enabled() and not _prefetched_realtime_poem.is_empty():
		next_poem = _prefetched_realtime_poem
	if not next_poem.is_empty():
		candidates.append_array(_collect_gemini_targets_for_poem(next_poem))

	for cand_var in candidates:
		var cand: Dictionary = cand_var
		var raw_txt := str(cand.get("raw_text", "")).strip_edges()
		if raw_txt.is_empty():
			continue
		var ptype := str(cand.get("ptype", ""))
		var lang_code := str(cand.get("lang_code", "ja-JP"))
		var norm_phase := str(cand.get("norm_phase", "poem"))
		var segs := ReadingNormalizer.build_recital_segments(raw_txt, ptype, lang_code, norm_phase)
		if segs.is_empty():
			continue
		var body_text := ReadingNormalizer.build_gemini_tts_body(segs, ptype, lang_code, norm_phase)
		if body_text.is_empty():
			continue
		var cache_key := _build_gemini_cache_key(voice_name, style_id, lang_code, norm_phase, body_text)
		if not _gemini_audio_cache.has(cache_key) and cache_key != _gemini_prefetch_in_flight_key:
			return cand
	return {}


## 現在の朗読再生中に、次フェーズ（書き下し文 / 現代語訳）や次の詩の Gemini TTS 音声を順に裏先取りする
func _schedule_next_gemini_prefetch() -> void:
	if str(AppState.settings.get("tts_engine", "default")) != "gemini":
		return
	var api_key := str(AppState.settings.get("gemini_api_key", "")).strip_edges()
	if api_key.is_empty():
		return
	if _gemini_prefetch_stage != 0:
		return
	var target := _pick_next_gemini_prefetch_target()
	if target.is_empty():
		return
	_prefetch_gemini_for_raw(
		str(target["raw_text"]),
		str(target["ptype"]),
		str(target["lang_code"]),
		str(target["norm_phase"])
	)


## 指定した詩の最初の未キャッシュフェーズの Gemini TTS 音声をバックグラウンドで先取りする
func prefetch_gemini_for_poem(poem: Dictionary) -> void:
	if poem.is_empty():
		return
	if str(AppState.settings.get("tts_engine", "default")) != "gemini":
		return
	var targets := _collect_gemini_targets_for_poem(poem)
	var voice_name := AppState.get_gemini_voice()
	var style_id := AppState.get_gemini_style()
	for t_var in targets:
		var t: Dictionary = t_var
		var raw_txt := str(t.get("raw_text", "")).strip_edges()
		if raw_txt.is_empty():
			continue
		var ptype := str(t.get("ptype", ""))
		var lang_code := str(t.get("lang_code", "ja-JP"))
		var norm_phase := str(t.get("norm_phase", "poem"))
		var segs := ReadingNormalizer.build_recital_segments(raw_txt, ptype, lang_code, norm_phase)
		if segs.is_empty():
			continue
		var body_text := ReadingNormalizer.build_gemini_tts_body(segs, ptype, lang_code, norm_phase)
		if body_text.is_empty():
			continue
		var cache_key := _build_gemini_cache_key(voice_name, style_id, lang_code, norm_phase, body_text)
		if not _gemini_audio_cache.has(cache_key):
			_prefetch_gemini_for_raw(raw_txt, ptype, lang_code, norm_phase)
			return


func _prefetch_gemini_for_raw(raw_text: String, ptype: String, lang_code: String, norm_phase: String) -> void:
	if _http_gemini_prefetch == null:
		return
	var api_key := str(AppState.settings.get("gemini_api_key", "")).strip_edges()
	if api_key.is_empty():
		return
	var segs := ReadingNormalizer.build_recital_segments(raw_text, ptype, lang_code, norm_phase)
	if segs.is_empty():
		return
	var voice_name := AppState.get_gemini_voice()
	var style_id := AppState.get_gemini_style()
	var body_text := ReadingNormalizer.build_gemini_tts_body(segs, ptype, lang_code, norm_phase)
	if body_text.is_empty():
		return
	var cache_key := _build_gemini_cache_key(voice_name, style_id, lang_code, norm_phase, body_text)
	if _gemini_audio_cache.has(cache_key):
		return
	if _gemini_prefetch_stage > 0 and _gemini_prefetch_in_flight_key == cache_key:
		return
	# 再生側が別の先読み完了を待機している間は上書きしない
	if not _waiting_for_gemini_prefetch_key.is_empty() and _gemini_prefetch_stage > 0:
		return

	var style_text := ReadingNormalizer.build_gemini_tts_style(ptype, lang_code, norm_phase, style_id)
	_gemini_prefetch_token += 1
	var req_token := _gemini_prefetch_token
	_gemini_prefetch_in_flight_key = cache_key
	_gemini_prefetch_stage = 3
	_http_gemini_prefetch.cancel_request()
	_http_gemini_prefetch.timeout = 60.0
	_http_gemini_prefetch.set_meta("pre_token", req_token)
	_http_gemini_prefetch.set_meta("pre_key", cache_key)
	_http_gemini_prefetch.set_meta("pre_body", body_text)
	_http_gemini_prefetch.set_meta("pre_voice", voice_name)

	var url := "https://generativelanguage.googleapis.com/v1beta/interactions"
	var body := JSON.stringify({
		"model": "gemini-3.8-flash-tts",
		"input": [{
			"type": "user_input",
			"content": [{
				"type": "text",
				"text": body_text,
				"annotations": [{
					"type": "speech_metadata",
					"style": style_text,
				}],
			}],
		}],
		"response_format": {
			"type": "audio",
			"mime_type": "audio/wav",
			"sample_rate": 24000,
		},
		"generation_config": {
			"speech_config": [
				{"voice": voice_name},
			],
		},
	})
	var headers := PackedStringArray([
		"Content-Type: application/json",
		"x-goog-api-key: %s" % api_key,
		"Api-Revision: 2026-05-20",
	])
	var err := _http_gemini_prefetch.request(url, headers, HTTPClient.METHOD_POST, body)
	if err != OK:
		_gemini_prefetch_in_flight_key = ""
		_gemini_prefetch_stage = 0


func _start_gemini_prefetch_legacy_fallback(api_key: String, req_token: int, cache_key: String, body_text: String, voice_name: String) -> void:
	_gemini_prefetch_in_flight_key = cache_key
	_gemini_prefetch_stage = 4
	_http_gemini_prefetch.timeout = 60.0
	_http_gemini_prefetch.set_meta("pre_token", req_token)
	_http_gemini_prefetch.set_meta("pre_key", cache_key)
	_http_gemini_prefetch.set_meta("pre_body", body_text)
	_http_gemini_prefetch.set_meta("pre_voice", voice_name)
	var url := "https://generativelanguage.googleapis.com/v1beta/models/gemini-2.5-flash-preview-tts:generateContent"
	var body := JSON.stringify({
		"contents": [{"parts": [{"text": body_text}]}],
		"generationConfig": {
			"responseModalities": ["AUDIO"],
			"speechConfig": {"voiceConfig": {"prebuiltVoiceConfig": {"voiceName": voice_name}}}
		}
	})
	var headers := PackedStringArray([
		"Content-Type: application/json",
		"x-goog-api-key: %s" % api_key,
	])
	var err := _http_gemini_prefetch.request(url, headers, HTTPClient.METHOD_POST, body)
	if err != OK:
		_finish_gemini_prefetch_failure(cache_key)


func _finish_gemini_prefetch_failure(cache_key: String) -> void:
	_gemini_prefetch_in_flight_key = ""
	_gemini_prefetch_stage = 0
	if _waiting_for_gemini_prefetch_key == cache_key and is_playing and not is_paused and _seg_state == SegState.WAITING_HTTP:
		_waiting_for_gemini_prefetch_key = ""
		AppState.status_message.emit("Gemini TTS音声取得に失敗しました（デフォルトTTSを使用）")
		_use_single_shot_audio = false
		_fallback_to_default = true
		_begin_current_segment()


func _on_gemini_prefetch_http_completed(result: int, response_code: int, _headers: PackedStringArray, body: PackedByteArray) -> void:
	var req_token := int(_http_gemini_prefetch.get_meta("pre_token", -1))
	if req_token != _gemini_prefetch_token:
		return
	var finished_stage := _gemini_prefetch_stage
	var cache_key := str(_http_gemini_prefetch.get_meta("pre_key", ""))
	var body_text := str(_http_gemini_prefetch.get_meta("pre_body", ""))
	var voice_name := str(_http_gemini_prefetch.get_meta("pre_voice", "Kore"))

	if result == HTTPRequest.RESULT_SUCCESS and response_code >= 200 and response_code < 300:
		var parsed: Variant = JSON.parse_string(body.get_string_from_utf8())
		if parsed is Dictionary:
			var wav := _extract_gemini_audio(parsed)
			if wav != null:
				_gemini_prefetch_in_flight_key = ""
				_gemini_prefetch_stage = 0
				_put_gemini_cache(cache_key, wav)
				if _waiting_for_gemini_prefetch_key == cache_key and is_playing and not is_paused and _seg_state == SegState.WAITING_HTTP:
					_waiting_for_gemini_prefetch_key = ""
					_play_gemini_wav(wav)
				else:
					# 1 件の先読み完了後、次の未キャッシュ項目（現代語訳や次の詩）へ直列連鎖する
					_schedule_next_gemini_prefetch()
				return

	push_warning("[TTSManager] Gemini TTS先読み失敗: stage=%d result=%d code=%d" % [finished_stage, result, response_code])
	if finished_stage == 3:
		var api_key := str(AppState.settings.get("gemini_api_key", "")).strip_edges()
		if not api_key.is_empty():
			_start_gemini_prefetch_legacy_fallback(api_key, req_token, cache_key, body_text, voice_name)
			return
	_finish_gemini_prefetch_failure(cache_key)


## Gemini 3.8 TTS が失敗した場合のフォールバック（gemini-2.5-flash-preview-tts を本文のみでシンプル送信）
func _start_gemini_legacy_fallback(api_key: String) -> void:
	var ptype := str(_current_poem.get("type", ""))
	var norm_phase := "meaning" if current_phase == "meaning" else "poem"
	var voice_name := AppState.get_gemini_voice()
	# プレビュー版 2.5 TTS で指示文混在による OTHER 返却を避けるため、純粋な本文のみを渡す
	var body_text := ReadingNormalizer.build_gemini_tts_body(_segments, ptype, _current_lang_code, norm_phase)
	_aivis_stage = 4
	_seg_state = SegState.WAITING_HTTP
	_http_request_token = _recital_token
	_http_tts.timeout = 60.0
	var url := "https://generativelanguage.googleapis.com/v1beta/models/gemini-2.5-flash-preview-tts:generateContent"
	var body := JSON.stringify({
		"contents": [{"parts": [{"text": body_text}]}],
		"generationConfig": {
			"responseModalities": ["AUDIO"],
			"speechConfig": {"voiceConfig": {"prebuiltVoiceConfig": {"voiceName": voice_name}}}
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
		if was_stage == 3:
			var body_preview := body.get_string_from_utf8().strip_edges().left(240)
			push_warning("[TTSManager] Gemini 3.8 TTS HTTP失敗 (2.5へフォールバック): result=%d code=%d body=%s" % [result, response_code, body_preview])
			var key := str(AppState.settings.get("gemini_api_key", "")).strip_edges()
			if not key.is_empty():
				_start_gemini_legacy_fallback(key)
				return
		if was_stage > 0:
			var msg := _format_tts_http_error(was_stage, result, response_code, body)
			AppState.status_message.emit(msg)
			_use_single_shot_audio = false
			_fallback_to_default = true
			cancel_aivis_prefetch()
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
			if not _aivis_current_cache_key.is_empty():
				_put_aivis_cache(_aivis_current_cache_key, wav)
			_play_aivis_wav(wav)
		else:
			push_warning("[TTSManager] AivisSpeech WAV解析失敗: bytes=%d" % body.size())
			AppState.status_message.emit("AivisSpeech音声データの解析に失敗しました（デフォルトTTSを使用）")
			_fallback_to_default = true
			_begin_current_segment()
	elif _aivis_stage == 3 or _aivis_stage == 4:
		var finished_stage := _aivis_stage
		_aivis_stage = 0
		var parsed: Variant = JSON.parse_string(body.get_string_from_utf8())
		if parsed is Dictionary:
			var wav := _extract_gemini_audio(parsed)
			if wav != null:
				if not _gemini_current_cache_key.is_empty():
					_put_gemini_cache(_gemini_current_cache_key, wav)
				_play_gemini_wav(wav)
				return
		var preview := body.get_string_from_utf8().strip_edges().left(300)
		push_warning("[TTSManager] Gemini TTS応答解析失敗: stage=%d lang=%s body=%s" % [finished_stage, _current_lang_code, preview])
		if finished_stage == 3:
			var key := str(AppState.settings.get("gemini_api_key", "")).strip_edges()
			if not key.is_empty():
				_start_gemini_legacy_fallback(key)
				return
		AppState.status_message.emit("Gemini TTS応答解析失敗: デフォルトTTSを使用")
		_use_single_shot_audio = false
		_fallback_to_default = true
		_begin_current_segment()


## Interactions API（Gemini 3.8 TTS）および generateContent（Gemini 2.5 TTS）の双方から音声を抽出する
func _extract_gemini_audio(parsed: Dictionary) -> AudioStreamWAV:
	# 1. Interactions API: steps[].content[] の audio ブロック
	var steps: Variant = parsed.get("steps", [])
	if steps is Array:
		for i in range(steps.size() - 1, -1, -1):
			var step: Variant = steps[i]
			if not (step is Dictionary):
				continue
			if str(step.get("type", "")) != "model_output":
				continue
			var content: Variant = step.get("content", [])
			if content is Array:
				for block in content:
					if block is Dictionary and str(block.get("type", "")) == "audio" and block.has("data"):
						var wav := _decode_gemini_audio_bytes(str(block["data"]))
						if wav != null:
							return wav

	# 2. Interactions API 直接 output_audio フィールド
	var out_audio: Variant = parsed.get("output_audio")
	if out_audio is Dictionary and out_audio.has("data"):
		var wav := _decode_gemini_audio_bytes(str(out_audio["data"]))
		if wav != null:
			return wav

	# 3. generateContent API: 全 candidates / 全 parts を走査して inlineData / inline_data を探索
	var cands: Variant = parsed.get("candidates", [])
	if cands is Array:
		for cand in cands:
			if not (cand is Dictionary):
				continue
			var content_obj: Variant = cand.get("content", {})
			if not (content_obj is Dictionary):
				continue
			var parts: Variant = content_obj.get("parts", [])
			if not (parts is Array):
				continue
			for part in parts:
				if not (part is Dictionary):
					continue
				var inline_data: Variant = part.get("inlineData", part.get("inline_data", {}))
				if inline_data is Dictionary and inline_data.has("data"):
					var wav := _decode_gemini_audio_bytes(str(inline_data["data"]))
					if wav != null:
						return wav

	return null


func _decode_gemini_audio_bytes(b64_data: String) -> AudioStreamWAV:
	var trimmed := b64_data.strip_edges()
	if trimmed.is_empty():
		return null
	var raw := Marshalls.base64_to_raw(trimmed)
	if raw.is_empty():
		return null
	# RIFF/WAVE コンテナ付き（Gemini 3.8 TTS の unary デフォルト等）は WAV パーサーで読み込む
	if raw.size() >= 44 and raw.slice(0, 4).get_string_from_ascii() == "RIFF" and raw.slice(8, 12).get_string_from_ascii() == "WAVE":
		return _parse_wav_bytes(raw)
	# ヘッダなし raw PCM（24kHz / 16bit / mono）
	var wav := AudioStreamWAV.new()
	wav.format = AudioStreamWAV.FORMAT_16_BITS
	wav.mix_rate = 24000
	wav.stereo = false
	wav.data = raw
	return wav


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
	_llm_is_prefetch = false
	if _http_llm != null:
		_http_llm.cancel_request()


func has_prefetched_realtime_poem() -> bool:
	return not _prefetched_realtime_poem.is_empty()


func is_prefetching_realtime_poem() -> bool:
	return is_generating_realtime_poem and _llm_is_prefetch


func get_prefetch_condition_key() -> String:
	return _prefetch_condition_key


func clear_prefetched_realtime_poem(cancel_if_prefetching: bool = true) -> void:
	_prefetched_realtime_poem = {}
	_prefetch_condition_key = ""
	if cancel_if_prefetching and is_prefetching_realtime_poem():
		cancel_realtime_poem_request()


func consume_prefetched_realtime_poem() -> Dictionary:
	if _prefetched_realtime_poem.is_empty():
		return {}
	var poem: Dictionary = _prefetched_realtime_poem
	_prefetched_realtime_poem = {}
	AppState.add_realtime_poem(poem, false)
	return poem


func promote_prefetched_realtime_poem() -> bool:
	if not is_prefetching_realtime_poem():
		return false
	_llm_is_prefetch = false
	return true


func request_realtime_poem(ptype: String = "haiku", season: String = "秋", for_every_mode: bool = false, is_prefetch: bool = false, condition_key: String = "") -> void:
	cancel_realtime_poem_request()
	var api_key := str(AppState.settings.get("gemini_api_key", "")).strip_edges()
	if api_key.is_empty():
		if not is_prefetch:
			_emit_fallback_creative_poem(ptype, "APIキー未設定のため内蔵の創作詩集から選びました")
		return

	var req_token := _llm_request_token
	is_generating_realtime_poem = true
	_llm_is_prefetch = is_prefetch
	if is_prefetch:
		_prefetch_condition_key = condition_key

	var type_jp: String = str(AppState.TYPE_LABELS.get(ptype, "俳句"))
	var preset: Dictionary = REALTIME_STYLE_PRESETS[randi() % REALTIME_STYLE_PRESETS.size()]
	var style_desc: String = str(preset.get("style", "自由な発想"))
	var prompt := (
		"既存の定型イメージに縛られない、独創的なオリジナルの%sを1首創作してください。" +
		"季節は「%s」、作風・テーマは「%s」でお願いします。" +
		"以下のJSONのみを返してください（マークダウン不要）: " +
		"{\"title\":\"題名\",\"text\":\"本文（俳句・川柳は五七五を半角スペース区切り、和歌は五七五と七七を改行で分け各句は半角スペース区切り、漢詩は日本語書き下し文で各句を\\n改行）\",\"original\":\"漢詩の原文（五言絶句または七言絶句、漢詩以外は空文字）\",\"kaeriten\":\"漢詩の返り点付き原文（漢字の直後に[レ][一][二][三][上][下]を付与、例: 春眠不[レ]覚[レ]暁、漢詩以外は空文字）\",\"meaning\":\"わかりやすい現代語訳\",\"theme\":\"テーマ一語\",\"animal\":\"登場する動物や虫一語（なければ「なし」）\",\"person\":\"視点や登場人物一語\"}"
	) % [type_jp, season, style_desc]

	var model_id := AppState.get_gemini_llm_model()
	var url := "https://generativelanguage.googleapis.com/v1beta/interactions"
	var poem_schema := {
		"type": "object",
		"properties": {
			"title": {"type": "string", "description": "詩の題名"},
			"text": {"type": "string", "description": "本文（俳句・川柳は五七五を半角スペース区切り、和歌は五七五と七七を改行で分け各句は半角スペース区切り、漢詩は日本語書き下し文で各句を改行）"},
			"original": {"type": "string", "description": "漢詩の原文（五言絶句または七言絶句、漢詩以外は空文字）"},
			"kaeriten": {"type": "string", "description": "漢詩の返り点付き原文（漢字の直後に[レ][一][二][三][上][下]を付与、漢詩以外は空文字）"},
			"meaning": {"type": "string", "description": "わかりやすい現代語訳"},
			"theme": {"type": "string", "description": "テーマ一語"},
			"animal": {"type": "string", "description": "登場する動物や虫一語（なければ「なし」）"},
			"person": {"type": "string", "description": "視点や登場人物一語"},
		},
		"required": ["title", "text", "original", "kaeriten", "meaning", "theme", "animal", "person"],
	}
	var body := JSON.stringify({
		"model": model_id,
		"input": prompt,
		"generation_config": {
			"thinking_level": "medium",
		},
		"response_format": {
			"type": "text",
			"mime_type": "application/json",
			"schema": poem_schema,
		},
	})
	var headers := PackedStringArray([
		"Content-Type: application/json",
		"x-goog-api-key: %s" % api_key,
		"Api-Revision: 2026-05-20",
	])
	_http_llm.set_meta("req_type", ptype)
	_http_llm.set_meta("req_season", season)
	_http_llm.set_meta("req_preset", preset)
	_http_llm.set_meta("req_token", req_token)
	_http_llm.set_meta("for_every_mode", for_every_mode)
	var err := _http_llm.request(url, headers, HTTPClient.METHOD_POST, body)
	if err != OK:
		is_generating_realtime_poem = false
		_llm_is_prefetch = false
		if not is_prefetch:
			_emit_fallback_creative_poem(ptype, "API通信不可のため内蔵の創作詩集から選びました")


func _on_llm_http_completed(result: int, response_code: int, _headers: PackedStringArray, body: PackedByteArray) -> void:
	var req_token := int(_http_llm.get_meta("req_token", -1))
	if req_token != _llm_request_token:
		return
	var was_prefetch := _llm_is_prefetch
	is_generating_realtime_poem = false
	_llm_is_prefetch = false
	var req_type := str(_http_llm.get_meta("req_type", "haiku"))
	var req_season := str(_http_llm.get_meta("req_season", "秋"))
	var for_every_mode := bool(_http_llm.get_meta("for_every_mode", false))
	var preset_var: Variant = _http_llm.get_meta("req_preset", {})
	var preset: Dictionary = preset_var if preset_var is Dictionary else {}
	if result != HTTPRequest.RESULT_SUCCESS or response_code < 200 or response_code >= 300:
		var err_msg := _format_llm_http_error(result, response_code, body)
		if not was_prefetch:
			_emit_fallback_creative_poem(req_type, err_msg)
		return
	var parsed: Variant = JSON.parse_string(body.get_string_from_utf8())
	if parsed is Dictionary:
		var raw_txt := _extract_interaction_text(parsed)
		if not raw_txt.is_empty():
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
				if was_prefetch:
					# バックグラウンド先読み完了：通知を出さずに保持し、Gemini TTS / AivisSpeech の音声も続けて裏で先取りする
					_prefetched_realtime_poem = new_poem
					var cur_engine := AppState.get_effective_tts_engine()
					if cur_engine == "gemini":
						_schedule_next_gemini_prefetch()
					elif cur_engine == "aivis":
						_schedule_next_aivis_prefetch()
					elif cur_engine == "chibi":
						_schedule_next_chibi_prefetch()
					return
				AppState.add_realtime_poem(new_poem, not for_every_mode)
				AppState.status_message.emit("Gemini AIが新しい詩を創作しました")
				realtime_poem_ready.emit(new_poem, true)
				return
	push_warning("[TTSManager] Gemini AI創作 応答解析失敗: body=%s" % body.get_string_from_utf8().strip_edges().left(240))
	if not was_prefetch:
		_emit_fallback_creative_poem(req_type, "応答解析に失敗したため内蔵の創作詩集から選びました")


## Interactions API のレスポンスから最終 model_output のテキストを抽出する（thought ステップは除外）
func _extract_interaction_text(parsed: Dictionary) -> String:
	var steps: Variant = parsed.get("steps", [])
	if steps is Array and not steps.is_empty():
		for i in range(steps.size() - 1, -1, -1):
			var step: Variant = steps[i]
			if not (step is Dictionary):
				continue
			if str(step.get("type", "")) != "model_output":
				continue
			var content: Variant = step.get("content", [])
			if content is Array:
				var parts_txt := PackedStringArray()
				for block in content:
					if block is Dictionary and str(block.get("type", "")) == "text":
						var t := str(block.get("text", "")).strip_edges()
						if not t.is_empty():
							parts_txt.append(t)
				if not parts_txt.is_empty():
					return "\n".join(parts_txt)
	var direct_out := str(parsed.get("output_text", "")).strip_edges()
	if not direct_out.is_empty():
		return direct_out
	return ""


func _format_llm_http_error(result: int, response_code: int, body: PackedByteArray) -> String:
	var body_preview := body.get_string_from_utf8().strip_edges().left(240)
	push_warning("[TTSManager] Gemini AI創作 HTTP失敗: result=%d code=%d body=%s" % [result, response_code, body_preview])
	if result == HTTPRequest.RESULT_TIMEOUT:
		return "AI創作がタイムアウトしたため内蔵の創作詩集から選びました"
	if result == HTTPRequest.RESULT_CANT_CONNECT or result == HTTPRequest.RESULT_CANT_RESOLVE or result == HTTPRequest.RESULT_CONNECTION_ERROR:
		return "Gemini APIへ接続できないため内蔵の創作詩集から選びました"
	if result != HTTPRequest.RESULT_SUCCESS:
		return "AI創作通信エラー（code:%d）のため内蔵の創作詩集から選びました" % result
	if response_code == 401 or response_code == 403:
		return "APIキーが無効または権限不足（HTTP %d）のため内蔵の創作詩集から選びました" % response_code
	if response_code == 429:
		return "APIの利用上限（HTTP 429）のため内蔵の創作詩集から選びました"
	return "AI創作エラー（HTTP %d）のため内蔵の創作詩集から選びました" % response_code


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
