extends Node
## Global application state, poem database, filtering, favorites, and persistent settings.

const SecureStore := preload("res://scripts/secure_secret_store.gd")

signal playlist_changed
signal current_poem_changed(poem: Dictionary)
signal favorites_changed
signal settings_changed
signal status_message(msg: String)
signal api_key_storage_state_changed

const SAVE_KEY := "suiko_uta_save_v1"
const LOCAL_SETTINGS_PATH := "user://suiko_uta_settings_v1.json"
const GEMINI_API_KEY_SECRET_NAME := "gemini_api_key"

const ALL_MODES := ["classic", "creative", "favorites"]
const AI_CREATIVE_MODES := ["creative_only", "both", "realtime", "off"]
const ALL_TYPES := ["kanshi", "waka", "senryu", "haiku"]
const FILTER_DROPDOWN_KEYS := ["season", "theme", "animal", "person", "era", "region", "author"]
const ALL_FILTER_LABEL := "すべて"

const TYPE_LABELS := {
	"all": "すべて",
	"kanshi": "漢詩",
	"waka": "和歌",
	"senryu": "川柳",
	"haiku": "俳句",
}

const MODE_LABELS := {
	"classic": "実在の名作",
	"creative": "創作モード",
	"favorites": "お気に入り",
}

const FILTER_LOGIC_LABELS := {
	"and": "AND（すべて一致）",
	"or": "OR（いずれか一致）",
}

const WINDOW_MODE_LABELS := {
	"maximized": "ウィンドウ最大化",
	"fullscreen": "全画面表示",
	"windowed": "ウィンドウ表示",
}

const POEM_FONT_OPTIONS := [
	{"id": "shippori_mincho", "label": "しっぽり明朝（古典明朝）"},
	{"id": "kaisei_tokumin", "label": "解星特ミン（力強い明朝）"},
	{"id": "yuji_syuku", "label": "佑字【肅】（端正な毛筆）"},
	{"id": "yuji_mai", "label": "佑字【舞】（流麗な毛筆）"},
	{"id": "lxgw_wenkai_tc", "label": "霞鶩文楷 TC（中国楷書）"},
	{"id": "zhuque_fangsong", "label": "朱雀仿宋（古典仿宋）"},
]

const GEMINI_VOICE_OPTIONS := [
	{"id": "Kore", "label": "女性：Kore（落ち着いた凛とした声・標準）"},
	{"id": "Vindemiatrix", "label": "女性：Vindemiatrix（優しく穏やかな声）"},
	{"id": "Achernar", "label": "女性：Achernar（柔らかく繊細な声・ささやき向き）"},
	{"id": "Sulafat", "label": "女性：Sulafat（温かみのある包み込む声）"},
	{"id": "Despina", "label": "女性：Despina（滑らかで透明感のある声）"},
	{"id": "Charon", "label": "男性：Charon（落ち着いた知的な声）"},
	{"id": "Enceladus", "label": "男性：Enceladus（息遣いの柔らかい声・ささやき向き）"},
	{"id": "Orus", "label": "男性：Orus（重厚で格調高い声・漢詩向き）"},
	{"id": "Algenib", "label": "男性：Algenib（渋みのある低音・老成した響き）"},
	{"id": "Algieba", "label": "男性：Algieba（滑らかで穏やかな声）"},
]

const GEMINI_STYLE_OPTIONS := [
	{"id": "calm", "label": "落ち着いた朗読（標準）"},
	{"id": "whisper", "label": "ささやき声（夜更け・入眠向け）"},
	{"id": "gentle", "label": "温かく優しい語りかけ"},
	{"id": "dignified", "label": "格調高く重厚な吟詠（漢詩・古典向き）"},
	{"id": "storyteller", "label": "余韻を味わう語り部風"},
]

const GEMINI_LLM_MODEL_OPTIONS := [
	{"id": "gemini-4-hydrogen", "label": "Gemini 4 Hydrogen（高速・無料枠あり・標準）"},
	{"id": "gemini-4-neon", "label": "Gemini 4 Neon（高性能バランス・有料枠）"},
	{"id": "gemini-4-argon", "label": "Gemini 4 Argon（思考強化・有料枠）"},
	{"id": "gemini-4-carbon", "label": "Gemini 4 Carbon（最高推論・有料枠）"},
]

const CHIBI_VOICE_OPTIONS := [
	{"id": "shizuka", "label": "女性：shizuka（落ち着いた大人の声・標準）"},
	{"id": "kasumi", "label": "女性：kasumi（ささやく柔らかな声・夜更け向き）"},
	{"id": "mio", "label": "女性：mio（若く澄んだ声）"},
	{"id": "genbu", "label": "男性：genbu（渋く深みのある声・漢詩向き）"},
	{"id": "oboro", "label": "男性：oboro（ささやく静かな声・夜更け向き）"},
	{"id": "yamato", "label": "男性：yamato（若く明瞭な声）"},
]

const CHIBI_TONE_OPTIONS := [
	{"id": "standard", "label": "標準（自然な朗読）", "pitch_shift": 0.0, "pitch_range": 0.95},
	{"id": "dignified", "label": "落ち着いた吟詠（やや低め・漢詩向き）", "pitch_shift": -0.05, "pitch_range": 0.85},
	{"id": "gentle", "label": "穏やか・静か（抑揚控えめ・夜更け向き）", "pitch_shift": -0.02, "pitch_range": 0.80},
	{"id": "clear", "label": "くっきり朗読（やや明るめ・俳句／川柳向き）", "pitch_shift": 0.03, "pitch_range": 1.05},
]

const FONT_DEFAULTS_VERSION := 2

const DEFAULT_SETTINGS := {
	"filter_logic": "and", # "and" or "or"
	"mode": "classic",
	"modes": ["classic"],
	"ai_realtime_every": false,
	"type": "all",
	"types": [], # empty = all
	"season": "すべて",
	"theme": "すべて",
	"animal": "すべて",
	"person": "すべて",
	"era": "すべて",
	"region": "すべて",
	"author": "すべて",
	"search_query": "",
	"vertical_mode": false,
	"kanshi_vertical_mode": true,
	"kanshi_display_mode": "original_only", # "original_only", "side_by_side", "replace"
	"poem_font": "shippori_mincho",
	"kanshi_font": "yuji_syuku",
	"font_defaults_version": FONT_DEFAULTS_VERSION,
	"show_original_kanji": true,
	"show_meaning": true,
	"read_meaning_tts": false,
	"kanshi_lang": "ja", # "ja" (日本語書き下し文), "zh" (中国語), or "zh_ja" (中国語 → 日本語書き下し文)
	"auto_advance": true,
	"poem_interval": 7.0,
	"shuffle_mode": false,
	"speech_rate": 0.85,
	"tts_engine": "default", # "default", "chibi" (Web only), "aivis", "gemini"
	"chibi_voice": "shizuka",
	"chibi_tone": "standard",
	"aivis_url": "http://127.0.0.1:10101",
	"aivis_speaker": 888753760,
	"gemini_api_key": "",
	"gemini_voice": "Kore",
	"gemini_style": "calm",
	"gemini_llm_model": "gemini-4-hydrogen",
	"bgm_index": 0,
	"bgm_volume": 0.5,
	"sfx_volume": 0.5,
	"bgm_muted": false,
	"web_remember_api_key": false,
	"window_mode": "maximized", # "maximized", "fullscreen", or "windowed" (PC desktop only)
}

var authors: Dictionary = {}
var poems_classic: Array = []
var poems_creative: Array = []
var ai_realtime_poems: Array = []
var ai_realtime_history: Array = []
var ai_realtime_index: int = -1
var poems_by_id: Dictionary = {}

var settings: Dictionary = DEFAULT_SETTINGS.duplicate(true)
var search_query: String = ""
var favorites: Dictionary = {} # id -> true

const MAX_SHUFFLE_HISTORY := 500

var filtered_poems: Array = []
var current_index: int = 0

var _shuffle_order: Array[int] = []
var _shuffle_pos: int = -1
var _shuffle_cycle_count: int = 0
var _shuffle_history: Array[int] = []
var _shuffle_history_cycle_pos: Array[int] = []
var _shuffle_history_pos: int = -1
var _shuffle_rng: RandomNumberGenerator

var _unsub_auto_save: Callable
var _last_non_fullscreen_mode: String = "maximized"
var has_saved_session: bool = false
var _storage_hydrated: bool = false
var _user_mutated_before_hydrate: bool = false
var _pending_save_timer: Timer

# API キー保護ストレージの状態（UI 表示・非同期完了管理用）
var api_key_saved_in_secure_store: bool = false
var api_key_storage_busy: bool = false
var api_key_storage_status: String = ""
var api_key_storage_error: String = ""
var _saved_wants_ai_realtime_every: bool = false
var _secure_api_key_op_seq: int = 0


func _ready() -> void:
	_ensure_shuffle_rng()
	_pending_save_timer = Timer.new()
	_pending_save_timer.one_shot = true
	_pending_save_timer.wait_time = 0.4
	_pending_save_timer.timeout.connect(save_now)
	add_child(_pending_save_timer)

	_load_databases()
	_rebuild_playlist(false)
	# デスクトップ・モバイル・単体 Web では起動直後に同期で前回設定を復元する
	if not _has_pillowfort_bridge():
		var local_payload := _load_local_settings_payload()
		if not local_payload.is_empty():
			_apply_loaded_payload(local_payload)
		elif OS.has_feature("android") and Engine.has_singleton("SuikoChibiTTS"):
			# Android 新規ユーザーは内蔵 chibi-tts（shizuka）を初期デフォルトにする
			var android_chibi: Object = Engine.get_singleton("SuikoChibiTTS")
			if android_chibi != null and bool(android_chibi.call("isSupported")):
				settings["tts_engine"] = "chibi"
		_storage_hydrated = true
	call_deferred("apply_window_mode", str(settings.get("window_mode", "maximized")), true)
	_hydrate_from_storage()
	_start_auto_save()


func _notification(what: int) -> void:
	if what == NOTIFICATION_WM_CLOSE_REQUEST or what == NOTIFICATION_APPLICATION_PAUSED:
		if _storage_hydrated or _user_mutated_before_hydrate:
			save_now()


func _exit_tree() -> void:
	if _storage_hydrated or _user_mutated_before_hydrate:
		save_now()
	if _unsub_auto_save.is_valid():
		_unsub_auto_save.call()


func _load_databases() -> void:
	var a_data: Variant = _load_json("res://assets/data/authors.json")
	if a_data is Dictionary:
		authors = a_data

	var c_data: Variant = _load_json("res://assets/data/poems_classic.json")
	if c_data is Array:
		poems_classic = c_data
		for item in poems_classic:
			if item is Dictionary and item.has("id"):
				poems_by_id[str(item["id"])] = item

	var cr_data: Variant = _load_json("res://assets/data/poems_creative.json")
	if cr_data is Array:
		poems_creative = cr_data
		for item in poems_creative:
			if item is Dictionary and item.has("id"):
				poems_by_id[str(item["id"])] = item


func _load_json(path: String) -> Variant:
	if not FileAccess.file_exists(path):
		push_warning("Missing data file: " + path)
		return null
	var f := FileAccess.open(path, FileAccess.READ)
	if f == null:
		return null
	var text := f.get_as_text()
	f.close()
	return JSON.parse_string(text)


func _hydrate_from_storage() -> void:
	if _has_pillowfort_bridge():
		var res: Dictionary = await PillowfortStorage.get_value(SAVE_KEY, null)
		if not is_inside_tree():
			return
		_storage_hydrated = true
		if not _user_mutated_before_hydrate and res.get("ok", false) and (res.get("data") is Dictionary):
			_apply_loaded_payload(res["data"])
	await _hydrate_secure_api_key()


func _apply_loaded_payload(raw: Dictionary) -> void:
	var saved_settings: Variant = raw.get("settings")
	if saved_settings is Dictionary:
		has_saved_session = true
		for key in DEFAULT_SETTINGS.keys():
			if key == "gemini_api_key":
				# 一般設定ファイル・クラウド同期からは API キーを一切読み込まない
				continue
			if saved_settings.has(key):
				settings[key] = saved_settings[key]
	# 数値・真偽値フィールドを安全にクランプ・正規化
	settings["bgm_index"] = clampi(int(_finite_float(settings.get("bgm_index"), 0.0)), 0, AudioManager.BGM_TRACKS.size() - 1)
	settings["bgm_volume"] = clampf(_finite_float(settings.get("bgm_volume"), 0.5), 0.0, 1.0)
	settings["sfx_volume"] = clampf(_finite_float(settings.get("sfx_volume"), 0.5), 0.0, 1.0)
	settings["bgm_muted"] = bool(settings.get("bgm_muted", false))
	settings["web_remember_api_key"] = bool(settings.get("web_remember_api_key", false))
	settings["speech_rate"] = clampf(_finite_float(settings.get("speech_rate"), 0.85), 0.5, 1.5)
	settings["poem_interval"] = clampf(_finite_float(settings.get("poem_interval"), 7.0), 2.0, 20.0)
	settings["aivis_speaker"] = int(_finite_float(settings.get("aivis_speaker"), 888753760.0))
	settings["kanshi_vertical_mode"] = bool(settings.get("kanshi_vertical_mode", true))
	settings["shuffle_mode"] = bool(settings.get("shuffle_mode", false))
	var k_mode := str(settings.get("kanshi_display_mode", "original_only"))
	if k_mode != "original_only" and k_mode != "side_by_side" and k_mode != "replace":
		settings["kanshi_display_mode"] = "original_only"
	var k_lang := str(settings.get("kanshi_lang", "ja"))
	if k_lang != "ja" and k_lang != "zh" and k_lang != "zh_ja":
		settings["kanshi_lang"] = "ja"
	var w_mode := normalize_window_mode(str(settings.get("window_mode", "maximized")))
	settings["window_mode"] = w_mode
	if w_mode != "fullscreen":
		_last_non_fullscreen_mode = w_mode
	apply_window_mode(w_mode, true)
	var p_font := UITheme.normalize_poem_font_id(str(settings.get("poem_font", UITheme.DEFAULT_POEM_FONT_ID)), UITheme.DEFAULT_POEM_FONT_ID)
	settings["poem_font"] = p_font
	var k_font := UITheme.normalize_poem_font_id(str(settings.get("kanshi_font", UITheme.DEFAULT_KANSHI_FONT_ID)), UITheme.DEFAULT_KANSHI_FONT_ID)
	settings["kanshi_font"] = k_font
	# 旧デフォルト設定が保存されていた場合、一度だけ新しい漢詩デフォルト（佑字【肅】）へ移行する
	var saved_font_ver := int(_finite_float(saved_settings.get("font_defaults_version", 0.0), 0.0)) if saved_settings is Dictionary else 0
	if saved_font_ver < FONT_DEFAULTS_VERSION:
		settings["kanshi_font"] = UITheme.DEFAULT_KANSHI_FONT_ID
		settings["font_defaults_version"] = FONT_DEFAULTS_VERSION
	settings["gemini_voice"] = get_gemini_voice()
	settings["gemini_style"] = get_gemini_style()
	settings["gemini_llm_model"] = get_gemini_llm_model()
	settings["chibi_voice"] = get_chibi_voice()
	settings["chibi_tone"] = get_chibi_tone()
	var t_eng := str(settings.get("tts_engine", "default"))
	if t_eng != "default" and t_eng != "chibi" and t_eng != "aivis" and t_eng != "gemini":
		settings["tts_engine"] = "default"
	# API キーの非同期復元が終わるまでは毎回生成フラグを一時退避しておく
	_saved_wants_ai_realtime_every = bool(settings.get("ai_realtime_every", false))
	if _saved_wants_ai_realtime_every and not has_gemini_api_key():
		settings["ai_realtime_every"] = false
	else:
		settings["ai_realtime_every"] = _saved_wants_ai_realtime_every and has_gemini_api_key()
	search_query = str(settings.get("search_query", "")).strip_edges()
	settings["search_query"] = search_query
	_normalize_filter_settings()

	var saved_favs: Variant = raw.get("favorites")
	if saved_favs is Array:
		favorites.clear()
		for fid in saved_favs:
			var s_fid := str(fid)
			if poems_by_id.has(s_fid):
				favorites[s_fid] = true

	_rebuild_playlist(true)
	settings_changed.emit()
	favorites_changed.emit()


func _has_pillowfort_bridge() -> bool:
	if not OS.has_feature("web"):
		return false
	return JavaScriptBridge.get_interface("pillowfortGodotBridge") != null


func _load_local_settings_payload() -> Dictionary:
	if OS.has_feature("web"):
		return _load_web_local_storage_payload()
	if not FileAccess.file_exists(LOCAL_SETTINGS_PATH):
		return {}
	var f := FileAccess.open(LOCAL_SETTINGS_PATH, FileAccess.READ)
	if f == null:
		return {}
	var text := f.get_as_text()
	f.close()
	var parsed: Variant = JSON.parse_string(text)
	return parsed if parsed is Dictionary else {}


func _save_local_settings_payload(payload: Dictionary) -> void:
	var json_str := JSON.stringify(payload)
	if OS.has_feature("web"):
		_save_web_local_storage_payload(json_str)
		return
	var abs_path := ProjectSettings.globalize_path(LOCAL_SETTINGS_PATH)
	DirAccess.make_dir_recursive_absolute(abs_path.get_base_dir())
	var tmp_path := abs_path + ".tmp"
	var f := FileAccess.open(tmp_path, FileAccess.WRITE)
	if f == null:
		push_warning("[AppState] ローカル設定ファイルの一時書き込みに失敗しました: %s" % tmp_path)
		return
	f.store_string(json_str)
	f.flush()
	f.close()
	if FileAccess.file_exists(abs_path):
		DirAccess.remove_absolute(abs_path)
	var err := DirAccess.rename_absolute(tmp_path, abs_path)
	if err != OK:
		push_warning("[AppState] ローカル設定ファイルの置換に失敗したため直接書き込みへフォールバックします: err=%d" % err)
		var fallback := FileAccess.open(abs_path, FileAccess.WRITE)
		if fallback != null:
			fallback.store_string(json_str)
			fallback.flush()
			fallback.close()
		if FileAccess.file_exists(tmp_path):
			DirAccess.remove_absolute(tmp_path)


func _load_web_local_storage_payload() -> Dictionary:
	var raw_val: Variant = JavaScriptBridge.eval(
		"(function(){try{return window.localStorage.getItem('%s')||'';}catch(e){return '';}})()" % SAVE_KEY,
		true
	)
	var raw_str := str(raw_val) if raw_val != null else ""
	if raw_str.is_empty():
		return {}
	var parsed: Variant = JSON.parse_string(raw_str)
	return parsed if parsed is Dictionary else {}


func _save_web_local_storage_payload(json_str: String) -> void:
	var b64 := Marshalls.raw_to_base64(json_str.to_utf8_buffer())
	JavaScriptBridge.eval(
		"(function(){try{var bin=atob('%s');var bytes=new Uint8Array(bin.length);for(var i=0;i<bin.length;i++)bytes[i]=bin.charCodeAt(i);var txt=new TextDecoder().decode(bytes);window.localStorage.setItem('%s',txt);}catch(e){}})()" % [b64, SAVE_KEY],
		true
	)


func _hydrate_secure_api_key() -> void:
	if SecureStore.is_web_opt_in_platform() and not bool(settings.get("web_remember_api_key", false)):
		api_key_saved_in_secure_store = false
		api_key_storage_busy = false
		api_key_storage_error = ""
		api_key_storage_status = "セッション中のみ保持（ブラウザ保存 OFF）"
		_finalize_ai_realtime_after_key_load()
		api_key_storage_state_changed.emit()
		return

	_secure_api_key_op_seq += 1
	var op_seq := _secure_api_key_op_seq
	api_key_storage_busy = true
	api_key_storage_error = ""
	api_key_storage_status = "保護ストレージから API キーを確認中..."
	api_key_storage_state_changed.emit()

	var res: Dictionary = await SecureStore.load_secret_async(GEMINI_API_KEY_SECRET_NAME)
	if not is_inside_tree() or op_seq != _secure_api_key_op_seq:
		return

	api_key_storage_busy = false
	if bool(res.get("ok", false)):
		if bool(res.get("found", false)):
			var restored := str(res.get("value", "")).strip_edges()
			if not restored.is_empty():
				settings["gemini_api_key"] = restored
				api_key_saved_in_secure_store = true
				api_key_storage_error = ""
				api_key_storage_status = "%s に安全に保存済み" % SecureStore.get_backend_label()
			else:
				api_key_saved_in_secure_store = false
				api_key_storage_status = "未保存"
		else:
			api_key_saved_in_secure_store = false
			api_key_storage_status = "未保存"
	else:
		api_key_saved_in_secure_store = false
		api_key_storage_error = str(res.get("error", "保護ストレージから読み込めませんでした"))
		api_key_storage_status = "保護ストレージ利用不可（セッション中のみ保持）"
		push_warning("[AppState] APIキー保護ストレージの読み込み失敗: %s" % api_key_storage_error)

	_finalize_ai_realtime_after_key_load()
	settings_changed.emit()
	api_key_storage_state_changed.emit()


func _finalize_ai_realtime_after_key_load() -> void:
	if not _saved_wants_ai_realtime_every:
		return
	_saved_wants_ai_realtime_every = false
	if has_gemini_api_key():
		settings["ai_realtime_every"] = true
		settings["modes"] = ["creative"]
		settings["mode"] = "creative"
		_normalize_filter_settings()
		_rebuild_playlist(false)
		playlist_changed.emit()
	else:
		settings["ai_realtime_every"] = false
		settings["modes"] = ["creative"]
		settings["mode"] = "creative"
		_normalize_filter_settings()
		_rebuild_playlist(true)


func is_web_api_key_opt_in_available() -> bool:
	return SecureStore.is_web_opt_in_platform() and SecureStore.is_web_crypto_available()


func get_api_key_storage_summary() -> String:
	if not api_key_storage_error.is_empty():
		return "警告: %s（セッション中のみ保持）" % api_key_storage_error
	if not api_key_storage_status.is_empty():
		return api_key_storage_status
	if SecureStore.is_web_opt_in_platform() and not bool(settings.get("web_remember_api_key", false)):
		return "セッション中のみ保持（ブラウザ保存 OFF）"
	if api_key_saved_in_secure_store:
		return "%s に安全に保存済み" % SecureStore.get_backend_label()
	if has_gemini_api_key():
		return "未保存（編集中・セッション中のみ保持）"
	return "未保存"


func save_gemini_api_key_securely(raw_key: String, notify_toast: bool = true) -> Dictionary:
	var trimmed := raw_key.strip_edges()
	settings["gemini_api_key"] = trimmed

	if trimmed.is_empty():
		return await delete_gemini_api_key_securely(notify_toast)

	# Web 版でオプトイン OFF の場合は永続化せずメモリ保持のみ
	if SecureStore.is_web_opt_in_platform() and not bool(settings.get("web_remember_api_key", false)):
		api_key_saved_in_secure_store = false
		api_key_storage_busy = false
		api_key_storage_error = ""
		api_key_storage_status = "セッション中のみ保持（ブラウザ保存 OFF）"
		settings_changed.emit()
		api_key_storage_state_changed.emit()
		if notify_toast:
			status_message.emit("APIキーを設定しました（このセッション中のみ有効）")
		return {"ok": true, "saved": false, "error": ""}

	_secure_api_key_op_seq += 1
	var op_seq := _secure_api_key_op_seq
	api_key_storage_busy = true
	api_key_storage_error = ""
	api_key_storage_status = "保護ストレージへ安全に保存中..."
	api_key_storage_state_changed.emit()

	var res: Dictionary = await SecureStore.save_secret_async(GEMINI_API_KEY_SECRET_NAME, trimmed)
	if not is_inside_tree() or op_seq != _secure_api_key_op_seq:
		return res

	api_key_storage_busy = false
	if bool(res.get("ok", false)):
		api_key_saved_in_secure_store = true
		api_key_storage_error = ""
		api_key_storage_status = "%s に安全に保存済み" % SecureStore.get_backend_label()
		if notify_toast:
			status_message.emit("APIキーを安全に保存しました")
	else:
		# Fail-Closed: 安全に保存できない場合はディスクへ書かずメモリ保持のみ
		api_key_saved_in_secure_store = false
		api_key_storage_error = str(res.get("error", "保護ストレージへ保存できませんでした"))
		api_key_storage_status = "保護ストレージ保存失敗（セッション中のみ保持）"
		push_warning("[AppState] APIキー保護ストレージへの保存失敗: %s" % api_key_storage_error)
		if notify_toast:
			status_message.emit("安全な保存に失敗したため、このセッション中のみ保持します")

	settings_changed.emit()
	api_key_storage_state_changed.emit()
	return res


func delete_gemini_api_key_securely(notify_toast: bool = true) -> Dictionary:
	settings["gemini_api_key"] = ""
	var switched_mode := false
	if bool(settings.get("ai_realtime_every", false)):
		settings["ai_realtime_every"] = false
		settings["modes"] = ["creative"]
		settings["mode"] = "creative"
		_normalize_filter_settings()
		_rebuild_playlist(true)
		switched_mode = true
		save_now()

	_secure_api_key_op_seq += 1
	var op_seq := _secure_api_key_op_seq
	api_key_storage_busy = true
	api_key_storage_error = ""
	api_key_storage_status = "保護ストレージから削除中..."
	api_key_storage_state_changed.emit()

	var res: Dictionary = await SecureStore.delete_secret_async(GEMINI_API_KEY_SECRET_NAME)
	if not is_inside_tree() or op_seq != _secure_api_key_op_seq:
		return res

	api_key_storage_busy = false
	api_key_saved_in_secure_store = false
	if bool(res.get("ok", false)):
		api_key_storage_error = ""
		if SecureStore.is_web_opt_in_platform() and not bool(settings.get("web_remember_api_key", false)):
			api_key_storage_status = "未保存（ブラウザ保存 OFF）"
		else:
			api_key_storage_status = "未保存"
		if notify_toast:
			if switched_mode:
				status_message.emit("APIキーを削除し、「AI創作のみ」に切り替えました")
			else:
				status_message.emit("保存済みのAPIキーを削除しました")
	else:
		api_key_storage_error = str(res.get("error", "削除に失敗しました"))
		api_key_storage_status = "保護ストレージの削除に失敗"
		if notify_toast:
			status_message.emit("APIキーの削除中にエラーが発生しました")

	settings_changed.emit()
	api_key_storage_state_changed.emit()
	return res


func set_web_remember_api_key(enabled: bool) -> void:
	if not SecureStore.is_web_opt_in_platform():
		return
	if enabled and not SecureStore.is_web_crypto_available():
		settings["web_remember_api_key"] = false
		api_key_storage_error = "この環境ではブラウザの暗号化ストレージを利用できません"
		api_key_storage_state_changed.emit()
		status_message.emit("このブラウザ環境では安全な暗号化保存を利用できません")
		return
	settings["web_remember_api_key"] = enabled
	save_now()
	if enabled:
		var cur_key := str(settings.get("gemini_api_key", "")).strip_edges()
		if not cur_key.is_empty():
			await save_gemini_api_key_securely(cur_key, true)
		else:
			api_key_storage_error = ""
			api_key_storage_status = "未保存（入力後に暗号化保存されます）"
			api_key_storage_state_changed.emit()
	else:
		# OFF にしたら即座に IndexedDB から暗号化キーと暗号文を破棄する（メモリ上のキーは維持）
		_secure_api_key_op_seq += 1
		var op_seq := _secure_api_key_op_seq
		api_key_storage_busy = true
		api_key_storage_state_changed.emit()
		await SecureStore.delete_secret_async(GEMINI_API_KEY_SECRET_NAME)
		if not is_inside_tree() or op_seq != _secure_api_key_op_seq:
			return
		api_key_storage_busy = false
		api_key_saved_in_secure_store = false
		api_key_storage_error = ""
		api_key_storage_status = "セッション中のみ保持（ブラウザ保存 OFF）"
		api_key_storage_state_changed.emit()
		status_message.emit("ブラウザに保存されていたAPIキーを削除しました")


func is_valid_poem_font(font_id: String) -> bool:
	for opt in POEM_FONT_OPTIONS:
		if str(opt.get("id", "")) == font_id:
			return true
	return false


func get_poem_font_id() -> String:
	var f_id := UITheme.normalize_poem_font_id(str(settings.get("poem_font", UITheme.DEFAULT_POEM_FONT_ID)), UITheme.DEFAULT_POEM_FONT_ID)
	return f_id if is_valid_poem_font(f_id) else UITheme.DEFAULT_POEM_FONT_ID


func get_kanshi_font_id() -> String:
	var f_id := UITheme.normalize_poem_font_id(str(settings.get("kanshi_font", UITheme.DEFAULT_KANSHI_FONT_ID)), UITheme.DEFAULT_KANSHI_FONT_ID)
	return f_id if is_valid_poem_font(f_id) else UITheme.DEFAULT_KANSHI_FONT_ID


func is_valid_gemini_voice(voice_id: String) -> bool:
	for opt in GEMINI_VOICE_OPTIONS:
		if str(opt.get("id", "")) == voice_id:
			return true
	return false


func get_gemini_voice() -> String:
	var v_id := str(settings.get("gemini_voice", "Kore")).strip_edges()
	return v_id if is_valid_gemini_voice(v_id) else "Kore"


func is_valid_gemini_style(style_id: String) -> bool:
	for opt in GEMINI_STYLE_OPTIONS:
		if str(opt.get("id", "")) == style_id:
			return true
	return false


func get_gemini_style() -> String:
	var s_id := str(settings.get("gemini_style", "calm")).strip_edges()
	return s_id if is_valid_gemini_style(s_id) else "calm"


func is_valid_gemini_llm_model(model_id: String) -> bool:
	for opt in GEMINI_LLM_MODEL_OPTIONS:
		if str(opt.get("id", "")) == model_id:
			return true
	return false


func get_gemini_llm_model() -> String:
	var m_id := str(settings.get("gemini_llm_model", "gemini-4-hydrogen")).strip_edges()
	return m_id if is_valid_gemini_llm_model(m_id) else "gemini-4-hydrogen"


func is_chibi_tts_platform_supported() -> bool:
	return OS.has_feature("web") or OS.has_feature("android")


func is_aivis_tts_platform_supported() -> bool:
	return not (OS.has_feature("android") or OS.has_feature("ios"))


func get_effective_tts_engine() -> String:
	var eng := str(settings.get("tts_engine", "default")).strip_edges()
	if eng == "chibi" and not is_chibi_tts_platform_supported():
		return "default"
	if eng == "aivis" and not is_aivis_tts_platform_supported():
		return "default"
	if eng != "default" and eng != "chibi" and eng != "aivis" and eng != "gemini":
		return "default"
	return eng


func is_valid_chibi_voice(voice_id: String) -> bool:
	for opt in CHIBI_VOICE_OPTIONS:
		if str(opt.get("id", "")) == voice_id:
			return true
	return false


func get_chibi_voice() -> String:
	var v_id := str(settings.get("chibi_voice", "shizuka")).strip_edges()
	return v_id if is_valid_chibi_voice(v_id) else "shizuka"


## 現在のビルドに搭載されている chibi-tts 話者一覧を CHIBI_VOICE_OPTIONS 形式で返す
func get_available_chibi_voice_options() -> Array:
	var available_ids: Dictionary = {}
	if OS.has_feature("web"):
		var bridge: Variant = JavaScriptBridge.get_interface("SuikoChibiTTS")
		if bridge != null:
			var csv := str(bridge.getAvailableVoicesCsv()).strip_edges()
			if not csv.is_empty():
				for part in csv.split(",", false):
					var vid := part.strip_edges()
					if not vid.is_empty():
						available_ids[vid] = true
	elif OS.has_feature("android") and Engine.has_singleton("SuikoChibiTTS"):
		var plugin: Object = Engine.get_singleton("SuikoChibiTTS")
		if plugin != null:
			var csv := str(plugin.call("getAvailableVoicesCsv")).strip_edges()
			if not csv.is_empty():
				for part in csv.split(",", false):
					var vid := part.strip_edges()
					if not vid.is_empty():
						available_ids[vid] = true
	if available_ids.is_empty():
		available_ids["mio"] = true
		available_ids["yamato"] = true

	var out: Array = []
	for opt in CHIBI_VOICE_OPTIONS:
		var oid := str(opt.get("id", ""))
		if available_ids.has(oid):
			out.append(opt)
	if out.is_empty():
		out.append(CHIBI_VOICE_OPTIONS[0])
	return out


func is_valid_chibi_tone(tone_id: String) -> bool:
	for opt in CHIBI_TONE_OPTIONS:
		if str(opt.get("id", "")) == tone_id:
			return true
	return false


func get_chibi_tone() -> String:
	var t_id := str(settings.get("chibi_tone", "standard")).strip_edges()
	return t_id if is_valid_chibi_tone(t_id) else "standard"


func get_chibi_tone_params() -> Dictionary:
	var t_id := get_chibi_tone()
	for opt in CHIBI_TONE_OPTIONS:
		if str(opt.get("id", "")) == t_id:
			return {
				"id": t_id,
				"pitch_shift": float(opt.get("pitch_shift", 0.0)),
				"pitch_range": float(opt.get("pitch_range", 0.95)),
			}
	return {"id": "standard", "pitch_shift": 0.0, "pitch_range": 0.95}


func is_all_filter_value(val: String) -> bool:
	var s := val.strip_edges()
	return s.is_empty() or s == ALL_FILTER_LABEL or s.to_lower() == "all"


func _prune_invalid_dropdown_filters() -> bool:
	var changed := false
	for k in FILTER_DROPDOWN_KEYS:
		var raw_val := str(settings.get(k, ALL_FILTER_LABEL))
		if is_all_filter_value(raw_val):
			if raw_val != ALL_FILTER_LABEL:
				settings[k] = ALL_FILTER_LABEL
				changed = true
	if poems_classic.is_empty() and poems_creative.is_empty() and ai_realtime_poems.is_empty():
		return changed
	var valid_opts := get_filter_options()
	for k in FILTER_DROPDOWN_KEYS:
		var cur_val := str(settings.get(k, ALL_FILTER_LABEL))
		if is_all_filter_value(cur_val):
			continue
		var allowed: Array = valid_opts.get(k, [ALL_FILTER_LABEL])
		if not allowed.has(cur_val):
			settings[k] = ALL_FILTER_LABEL
			changed = true
	return changed


func _normalize_filter_settings() -> void:
	var logic := str(settings.get("filter_logic", "and"))
	if logic != "or":
		logic = "and"
	settings["filter_logic"] = logic

	var raw_modes: Variant = settings.get("modes")
	var clean_modes: Array = []
	if raw_modes is Array:
		for m in raw_modes:
			var ms := str(m)
			if ALL_MODES.has(ms) and not clean_modes.has(ms):
				clean_modes.append(ms)
	if clean_modes.is_empty():
		var fallback_mode := str(settings.get("mode", "classic"))
		if not ALL_MODES.has(fallback_mode):
			fallback_mode = "classic"
		clean_modes = [fallback_mode]
	clean_modes = _order_by_list(clean_modes, ALL_MODES)
	# AND条件中でも「実在の名作＋創作モード」の両立は許可する
	if logic == "and" and clean_modes.size() > 1:
		if clean_modes.has("classic") and clean_modes.has("creative") and not clean_modes.has("favorites"):
			clean_modes = ["classic", "creative"]
		else:
			clean_modes = [clean_modes[0]]
	settings["modes"] = clean_modes
	settings["mode"] = str(clean_modes[0])

	var raw_types: Variant = settings.get("types")
	var clean_types: Array = []
	if raw_types is Array:
		for t in raw_types:
			var ts := str(t).strip_edges()
			if ALL_TYPES.has(ts) and not clean_types.has(ts):
				clean_types.append(ts)
	else:
		var fallback_type := str(settings.get("type", "all")).strip_edges()
		if ALL_TYPES.has(fallback_type):
			clean_types = [fallback_type]
	clean_types = _order_by_list(clean_types, ALL_TYPES)
	if clean_types.size() == ALL_TYPES.size():
		clean_types.clear()
	if logic == "and" and clean_types.size() > 1:
		clean_types = [clean_types[0]]
	settings["types"] = clean_types
	settings["type"] = "all" if clean_types.is_empty() else str(clean_types[0])

	_prune_invalid_dropdown_filters()


func _order_by_list(items: Array, order: Array) -> Array:
	var out: Array = []
	for key in order:
		if items.has(key):
			out.append(key)
	return out


func _finite_float(val: Variant, fallback: float) -> float:
	if val is int or val is float:
		var f := float(val)
		if not is_nan(f) and not is_inf(f):
			return f
	return fallback


func _build_save_payload() -> Dictionary:
	# 非機密の設定値とお気に入りのみを保存対象にする（APIキーは絶対に一般設定・クラウドへ含めない）
	var clean_settings: Dictionary = settings.duplicate(true)
	clean_settings["gemini_api_key"] = ""
	clean_settings["search_query"] = search_query
	return {
		"schemaVersion": 1,
		"settings": clean_settings,
		"favorites": favorites.keys(),
	}


func _start_auto_save() -> void:
	_unsub_auto_save = PillowfortStorage.on_auto_save(func(_reason: String) -> Variant:
		# クラウドからの初回読み込みが完了する前はデフォルト設定で上書きしない
		if not _storage_hydrated and not _user_mutated_before_hydrate:
			return null
		return {SAVE_KEY: _build_save_payload()}
	, {"intervalMs": 15000})


func _schedule_debounced_save() -> void:
	if not _storage_hydrated:
		_user_mutated_before_hydrate = true
	if _pending_save_timer != null:
		_pending_save_timer.start()
	else:
		save_now()


func flush_pending_save() -> void:
	if _pending_save_timer != null and not _pending_save_timer.is_stopped():
		_pending_save_timer.stop()
		save_now()


func save_now() -> void:
	if _pending_save_timer != null and not _pending_save_timer.is_stopped():
		_pending_save_timer.stop()
	if not _storage_hydrated:
		_user_mutated_before_hydrate = true
	has_saved_session = true
	var payload := _build_save_payload()
	if _has_pillowfort_bridge():
		PillowfortStorage.set_value(SAVE_KEY, payload)
	else:
		_save_local_settings_payload(payload)


func get_current_poem() -> Dictionary:
	if is_ai_realtime_every_enabled():
		if ai_realtime_history.is_empty():
			return {}
		ai_realtime_index = clampi(ai_realtime_index, 0, ai_realtime_history.size() - 1)
		var rt_item: Variant = ai_realtime_history[ai_realtime_index]
		return rt_item if rt_item is Dictionary else {}
	if filtered_poems.is_empty():
		return {}
	current_index = clampi(current_index, 0, filtered_poems.size() - 1)
	var item: Variant = filtered_poems[current_index]
	return item if item is Dictionary else {}


func get_filter_logic() -> String:
	return "or" if str(settings.get("filter_logic", "and")) == "or" else "and"


func is_or_logic() -> bool:
	return get_filter_logic() == "or"


func get_selected_modes() -> Array:
	var raw: Variant = settings.get("modes")
	if raw is Array and not raw.is_empty():
		var out: Array = []
		for m in raw:
			var ms := str(m)
			if ALL_MODES.has(ms) and not out.has(ms):
				out.append(ms)
		if not out.is_empty():
			return _order_by_list(out, ALL_MODES)
	var single := str(settings.get("mode", "classic"))
	return [single] if ALL_MODES.has(single) else ["classic"]


func get_selected_types() -> Array:
	var raw: Variant = settings.get("types")
	if raw is Array:
		var out: Array = []
		for t in raw:
			var ts := str(t)
			if ALL_TYPES.has(ts) and not out.has(ts):
				out.append(ts)
		return _order_by_list(out, ALL_TYPES)
	var single := str(settings.get("type", "all"))
	return [single] if ALL_TYPES.has(single) else []


func has_mode(m_key: String) -> bool:
	return get_selected_modes().has(m_key)


func has_type(t_key: String) -> bool:
	var types := get_selected_types()
	if is_all_filter_value(t_key):
		return types.is_empty()
	return types.has(t_key)


func set_filter_logic(logic: String) -> void:
	var norm := "or" if logic == "or" else "and"
	if get_filter_logic() == norm:
		return
	settings["filter_logic"] = norm
	_normalize_filter_settings()
	_rebuild_playlist(true)
	settings_changed.emit()
	save_now()


func toggle_mode(m_key: String) -> void:
	if not ALL_MODES.has(m_key):
		return
	var was_realtime := bool(settings.get("ai_realtime_every", false))
	settings["ai_realtime_every"] = false
	var modes := get_selected_modes()
	if is_or_logic():
		if modes.has(m_key):
			if modes.size() <= 1:
				if was_realtime:
					_normalize_filter_settings()
					_rebuild_playlist(true)
					settings_changed.emit()
					save_now()
					return
				status_message.emit("モードは1つ以上選択してください")
				return
			modes.erase(m_key)
		else:
			modes.append(m_key)
		modes = _order_by_list(modes, ALL_MODES)
		settings["modes"] = modes
		settings["mode"] = str(modes[0])
	else:
		if not was_realtime and modes.size() == 1 and str(modes[0]) == m_key:
			if not _prune_invalid_dropdown_filters():
				return
		else:
			settings["modes"] = [m_key]
			settings["mode"] = m_key
	_normalize_filter_settings()
	_rebuild_playlist(true)
	settings_changed.emit()
	save_now()


func toggle_type(t_key: String) -> void:
	if is_all_filter_value(t_key):
		var was_already_all := get_selected_types().is_empty() and str(settings.get("type", "all")) == "all"
		settings["types"] = []
		settings["type"] = "all"
		var pruned := _prune_invalid_dropdown_filters()
		if was_already_all and not pruned:
			return
	elif ALL_TYPES.has(t_key):
		var types := get_selected_types()
		if is_or_logic():
			if types.has(t_key):
				types.erase(t_key)
			else:
				types.append(t_key)
			if types.size() == ALL_TYPES.size():
				types.clear()
			types = _order_by_list(types, ALL_TYPES)
			settings["types"] = types
			settings["type"] = "all" if types.is_empty() else str(types[0])
		else:
			if types.size() == 1 and str(types[0]) == t_key:
				if not _prune_invalid_dropdown_filters():
					return
			else:
				settings["types"] = [t_key]
				settings["type"] = t_key
	else:
		return
	_prune_invalid_dropdown_filters()
	_rebuild_playlist(true)
	settings_changed.emit()
	save_now()


func set_filter(key: String, value: String) -> void:
	if key == "mode":
		if not ALL_MODES.has(value):
			return
		var was_realtime := bool(settings.get("ai_realtime_every", false))
		settings["ai_realtime_every"] = false
		var mode_changed := was_realtime or (get_selected_modes() != [value])
		settings["modes"] = [value]
		settings["mode"] = value
		var pruned := _prune_invalid_dropdown_filters()
		if not mode_changed and not pruned:
			return
	elif key == "type":
		var target: Array = [] if is_all_filter_value(value) else ([value] if ALL_TYPES.has(value) else [])
		var target_single := "all" if target.is_empty() else value
		var pruned := _prune_invalid_dropdown_filters()
		if get_selected_types() == target and str(settings.get("type", "all")) == target_single and not pruned:
			return
		settings["types"] = target
		settings["type"] = target_single
	elif FILTER_DROPDOWN_KEYS.has(key):
		var norm_val := ALL_FILTER_LABEL if is_all_filter_value(value) else value
		if str(settings.get(key, ALL_FILTER_LABEL)) == norm_val:
			return
		settings[key] = norm_val
	else:
		if str(settings.get(key, "")) == value:
			return
		settings[key] = value
	_rebuild_playlist(true)
	settings_changed.emit()
	save_now()


func set_search_query(query: String) -> void:
	var trimmed := query.strip_edges()
	if search_query == trimmed:
		return
	search_query = trimmed
	settings["search_query"] = trimmed
	_rebuild_playlist(true)
	_schedule_debounced_save()


func reset_filters() -> void:
	settings["types"] = []
	settings["type"] = "all"
	settings["season"] = "すべて"
	settings["theme"] = "すべて"
	settings["animal"] = "すべて"
	settings["person"] = "すべて"
	settings["era"] = "すべて"
	settings["region"] = "すべて"
	settings["author"] = "すべて"
	search_query = ""
	settings["search_query"] = ""
	_rebuild_playlist(true)
	settings_changed.emit()
	save_now()


func update_setting(key: String, value: Variant) -> void:
	if key == "window_mode":
		var normalized := normalize_window_mode(str(value))
		settings[key] = normalized
		apply_window_mode(normalized, false)
	elif key == "gemini_api_key":
		settings[key] = value
		# APIキーが消去された場合、毎回生成モード中であれば「AI創作のみ」へ自動切替する
		if bool(settings.get("ai_realtime_every", false)) and not has_gemini_api_key():
			settings["ai_realtime_every"] = false
			settings["modes"] = ["creative"]
			settings["mode"] = "creative"
			_normalize_filter_settings()
			_rebuild_playlist(true)
			status_message.emit("APIキーが未設定になったため「AI創作のみ」に切り替えました")
			save_now()
	else:
		settings[key] = value
	settings_changed.emit()
	if key != "gemini_api_key":
		save_now()


func has_gemini_api_key() -> bool:
	return not str(settings.get("gemini_api_key", "")).strip_edges().is_empty()


func is_ai_realtime_every_enabled() -> bool:
	return bool(settings.get("ai_realtime_every", false)) and has_gemini_api_key()


func get_ai_creative_mode() -> String:
	if is_ai_realtime_every_enabled():
		return "realtime"
	var modes := get_selected_modes()
	if modes.has("favorites"):
		return "off"
	var has_classic := modes.has("classic")
	var has_creative := modes.has("creative")
	if has_classic and has_creative:
		return "both"
	if has_creative:
		return "creative_only"
	return "off"


func cycle_ai_creative_mode() -> String:
	var order: Array = ["creative_only", "both", "realtime", "off"] if has_gemini_api_key() else ["creative_only", "both", "off"]
	var cur := get_ai_creative_mode()
	var idx := order.find(cur)
	var nxt: String = str(order[(idx + 1) % order.size()]) if idx >= 0 else "creative_only"

	if nxt == "creative_only":
		settings["ai_realtime_every"] = false
		settings["modes"] = ["creative"]
		settings["mode"] = "creative"
		_normalize_filter_settings()
		_rebuild_playlist(true)
		status_message.emit("AI創作のみ朗読に切り替えました")
	elif nxt == "both":
		settings["ai_realtime_every"] = false
		settings["modes"] = ["classic", "creative"]
		settings["mode"] = "classic"
		_normalize_filter_settings()
		_rebuild_playlist(true)
		status_message.emit("AI創作と実在の両方を朗読に切り替えました")
	elif nxt == "realtime":
		settings["ai_realtime_every"] = true
		settings["modes"] = ["creative"]
		settings["mode"] = "creative"
		_normalize_filter_settings()
		# 毎回生成モードは直後に新規生成を実行するため、ここではプレイリストの自動朗読を発火しない
		_rebuild_playlist(false)
		playlist_changed.emit()
		status_message.emit("AIで毎回生成モードに切り替えました")
	else:
		settings["ai_realtime_every"] = false
		settings["modes"] = ["classic"]
		settings["mode"] = "classic"
		_normalize_filter_settings()
		_rebuild_playlist(true)
		status_message.emit("AI創作OFF（実在の詩のみ朗読）に切り替えました")

	settings_changed.emit()
	save_now()
	return nxt


func normalize_window_mode(mode_id: String) -> String:
	if mode_id == "fullscreen" or mode_id == "windowed":
		return mode_id
	return "maximized"


func is_desktop_window_manageable() -> bool:
	if DisplayServer.get_name() == "headless":
		return false
	if OS.has_feature("web") or OS.has_feature("android") or OS.has_feature("ios") or OS.has_feature("mobile"):
		return false
	return true


func has_cli_window_override() -> bool:
	var all_args: PackedStringArray = OS.get_cmdline_args()
	all_args.append_array(OS.get_cmdline_user_args())
	for arg in all_args:
		if arg == "--windowed" or arg == "--fullscreen" or arg == "--maximized" or arg == "--resolution" or arg.begins_with("--resolution="):
			return true
	return false


func _fit_window_to_screen() -> void:
	var screen := DisplayServer.window_get_current_screen()
	var usable := DisplayServer.screen_get_usable_rect(screen)
	if usable.size.x <= 0 or usable.size.y <= 0:
		return
	var target_w := clampi(int(round(float(usable.size.x) * 0.85)), mini(640, usable.size.x), usable.size.x)
	var target_h := clampi(int(round(float(usable.size.y) * 0.85)), mini(480, usable.size.y), usable.size.y)
	var target_size := Vector2i(target_w, target_h)
	var target_pos := usable.position + (usable.size - target_size) / 2
	DisplayServer.window_set_size(target_size)
	DisplayServer.window_set_position(target_pos)


func apply_window_mode(mode_id: String, is_startup: bool = false) -> void:
	if not is_desktop_window_manageable():
		return
	if is_startup and has_cli_window_override():
		return
	var target := normalize_window_mode(mode_id)
	if target == "fullscreen":
		if DisplayServer.window_get_mode() != DisplayServer.WINDOW_MODE_FULLSCREEN:
			DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_FULLSCREEN)
	elif target == "windowed":
		_last_non_fullscreen_mode = "windowed"
		if DisplayServer.window_get_mode() != DisplayServer.WINDOW_MODE_WINDOWED:
			DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_WINDOWED)
		_fit_window_to_screen()
	else:
		_last_non_fullscreen_mode = "maximized"
		if DisplayServer.window_get_mode() == DisplayServer.WINDOW_MODE_WINDOWED:
			_fit_window_to_screen()
		if DisplayServer.window_get_mode() != DisplayServer.WINDOW_MODE_MAXIMIZED:
			DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_MAXIMIZED)


func toggle_fullscreen() -> String:
	if not is_desktop_window_manageable():
		return str(settings.get("window_mode", "maximized"))
	var cur := normalize_window_mode(str(settings.get("window_mode", "maximized")))
	var next_mode: String
	if cur == "fullscreen" or DisplayServer.window_get_mode() == DisplayServer.WINDOW_MODE_FULLSCREEN:
		next_mode = _last_non_fullscreen_mode if _last_non_fullscreen_mode != "fullscreen" else "maximized"
	else:
		_last_non_fullscreen_mode = cur
		next_mode = "fullscreen"
	update_setting("window_mode", next_mode)
	return next_mode


func is_vertical_for_poem(poem: Dictionary) -> bool:
	if str(poem.get("type", "")) == "kanshi":
		return bool(settings.get("kanshi_vertical_mode", true))
	return bool(settings.get("vertical_mode", false))


func toggle_vertical_for_poem(poem: Dictionary) -> void:
	if str(poem.get("type", "")) == "kanshi":
		update_setting("kanshi_vertical_mode", not bool(settings.get("kanshi_vertical_mode", true)))
	else:
		update_setting("vertical_mode", not bool(settings.get("vertical_mode", false)))


func cycle_kanshi_display_mode() -> void:
	var order := ["original_only", "side_by_side", "replace"]
	var cur := str(settings.get("kanshi_display_mode", "original_only"))
	var idx := order.find(cur)
	var nxt: String = order[(idx + 1) % order.size()]
	update_setting("kanshi_display_mode", nxt)


func _build_mode_pool(selected_modes: Array) -> Array:
	var pool: Array = []
	var seen_ids: Dictionary = {}
	var add_item := func(item: Variant) -> void:
		if not (item is Dictionary):
			return
		var pid := str(item.get("id", ""))
		if not pid.is_empty():
			if seen_ids.has(pid):
				return
			seen_ids[pid] = true
		elif pool.has(item):
			return
		pool.append(item)

	if selected_modes.has("classic"):
		for item in poems_classic:
			add_item.call(item)
	if selected_modes.has("creative"):
		for item in ai_realtime_poems:
			add_item.call(item)
		for item in poems_creative:
			add_item.call(item)
	if selected_modes.has("favorites"):
		for fid in favorites.keys():
			if poems_by_id.has(fid):
				add_item.call(poems_by_id[fid])
		for ap in ai_realtime_poems:
			if ap is Dictionary and favorites.has(str(ap.get("id", ""))):
				add_item.call(ap)
	return pool


func _poem_matches_query(item: Dictionary, q: String) -> bool:
	var hay := (
		str(item.get("title", "")) + " " +
		str(item.get("text", "")) + " " +
		str(item.get("original", "")) + " " +
		str(item.get("meaning", "")) + " " +
		str(item.get("author", "")) + " " +
		str(item.get("theme", ""))
	).to_lower()
	return hay.find(q) != -1


func _rebuild_playlist(emit_signals: bool = true) -> void:
	_prune_invalid_dropdown_filters()
	var selected_modes := get_selected_modes()
	var pool := _build_mode_pool(selected_modes)

	var selected_types := get_selected_types()
	var f_season: String = str(settings.get("season", ALL_FILTER_LABEL))
	var f_theme: String = str(settings.get("theme", ALL_FILTER_LABEL))
	var f_animal: String = str(settings.get("animal", ALL_FILTER_LABEL))
	var f_person: String = str(settings.get("person", ALL_FILTER_LABEL))
	var f_era: String = str(settings.get("era", ALL_FILTER_LABEL))
	var f_region: String = str(settings.get("region", ALL_FILTER_LABEL))
	var f_author: String = str(settings.get("author", ALL_FILTER_LABEL))
	var q: String = search_query.to_lower()

	var use_type := not selected_types.is_empty()
	var use_season := not is_all_filter_value(f_season)
	var use_theme := not is_all_filter_value(f_theme)
	var use_animal := not is_all_filter_value(f_animal)
	var use_person := not is_all_filter_value(f_person)
	var use_era := not is_all_filter_value(f_era)
	var use_region := not is_all_filter_value(f_region)
	var use_author := not is_all_filter_value(f_author)
	var use_query := not q.is_empty()

	var has_any_condition := (
		use_type or use_season or use_theme or use_animal or
		use_person or use_era or use_region or use_author or use_query
	)

	var result: Array = []
	if not has_any_condition:
		result = pool
	elif not is_or_logic():
		# AND: all active conditions must match
		for item in pool:
			if not (item is Dictionary):
				continue
			if use_type and not selected_types.has(str(item.get("type", ""))):
				continue
			if use_season and str(item.get("season", "")) != f_season:
				continue
			if use_theme and str(item.get("theme", "")) != f_theme:
				continue
			if use_animal and str(item.get("animal", "")) != f_animal:
				continue
			if use_person and str(item.get("person", "")) != f_person:
				continue
			if use_era and str(item.get("era", "")) != f_era:
				continue
			if use_region and str(item.get("region", "")) != f_region:
				continue
			if use_author and str(item.get("author", "")) != f_author:
				continue
			if use_query and not _poem_matches_query(item, q):
				continue
			result.append(item)
	else:
		# OR: any active condition matches
		for item in pool:
			if not (item is Dictionary):
				continue
			var matched := false
			if use_type and selected_types.has(str(item.get("type", ""))):
				matched = true
			if not matched and use_season and str(item.get("season", "")) == f_season:
				matched = true
			if not matched and use_theme and str(item.get("theme", "")) == f_theme:
				matched = true
			if not matched and use_animal and str(item.get("animal", "")) == f_animal:
				matched = true
			if not matched and use_person and str(item.get("person", "")) == f_person:
				matched = true
			if not matched and use_era and str(item.get("era", "")) == f_era:
				matched = true
			if not matched and use_region and str(item.get("region", "")) == f_region:
				matched = true
			if not matched and use_author and str(item.get("author", "")) == f_author:
				matched = true
			if not matched and use_query and _poem_matches_query(item, q):
				matched = true
			if matched:
				result.append(item)

	filtered_poems = result
	if filtered_poems.is_empty():
		current_index = 0
		_clear_shuffle_state()
	elif is_shuffle_enabled():
		_init_shuffle_session(-1, -1)
	else:
		current_index = 0
		_clear_shuffle_state()
	if emit_signals:
		playlist_changed.emit()
		current_poem_changed.emit(get_current_poem())


func is_shuffle_enabled() -> bool:
	return bool(settings.get("shuffle_mode", false))


func _clear_shuffle_state() -> void:
	_shuffle_order.clear()
	_shuffle_pos = -1
	_shuffle_cycle_count = 0
	_shuffle_history.clear()
	_shuffle_history_cycle_pos.clear()
	_shuffle_history_pos = -1


func _ensure_shuffle_rng() -> RandomNumberGenerator:
	if _shuffle_rng == null:
		_shuffle_rng = RandomNumberGenerator.new()
		_seed_shuffle_rng(_shuffle_rng)
	return _shuffle_rng


func _seed_shuffle_rng(rng: RandomNumberGenerator) -> void:
	rng.randomize()
	var seed_val: int = rng.seed
	var time_mix: int = int(Time.get_unix_time_from_system() * 1000000.0) ^ (Time.get_ticks_usec() * 2654435761)
	seed_val ^= time_mix

	var got_crypto := false
	if OS.has_feature("web"):
		var raw_val: Variant = JavaScriptBridge.eval(
			"(function(){try{var a=new Uint32Array(2);window.crypto.getRandomValues(a);return a[0]+','+a[1];}catch(e){return '';}})()",
			true
		)
		var parts := (str(raw_val) if raw_val != null else "").split(",", false)
		if parts.size() == 2:
			var hi := int(parts[0]) & 0xFFFFFFFF
			var lo := int(parts[1]) & 0xFFFFFFFF
			seed_val ^= (hi << 32) | lo
			got_crypto = true
	if not got_crypto:
		var crypto := Crypto.new()
		var bytes: PackedByteArray = crypto.generate_random_bytes(8)
		if bytes.size() == 8:
			seed_val ^= bytes.decode_u64(0)
			got_crypto = true

	rng.seed = seed_val
	# 初期状態の相関を避けるため数回空回しする
	for _i in range(4):
		rng.randi()


func _build_shuffled_deck(count: int, pin_first_idx: int = -1, avoid_first_idx: int = -1) -> Array[int]:
	var deck: Array[int] = []
	deck.resize(count)
	for i in range(count):
		deck[i] = i
	if count > 1:
		var rng := _ensure_shuffle_rng()
		# 専用の高エントロピーRNGによる厳密なFisher-Yates一様シャッフル
		for i in range(count - 1, 0, -1):
			var j := rng.randi_range(0, i)
			if j != i:
				var tmp_swap: int = deck[i]
				deck[i] = deck[j]
				deck[j] = tmp_swap
		if pin_first_idx >= 0 and pin_first_idx < count:
			var found := deck.find(pin_first_idx)
			if found > 0:
				var tmp: int = deck[0]
				deck[0] = deck[found]
				deck[found] = tmp
		elif avoid_first_idx >= 0 and avoid_first_idx < count and deck[0] == avoid_first_idx:
			var swap_idx := rng.randi_range(1, count - 1)
			var tmp: int = deck[0]
			deck[0] = deck[swap_idx]
			deck[swap_idx] = tmp
	return deck


func _push_shuffle_history(poem_idx: int, cycle_pos: int) -> void:
	_shuffle_history.append(poem_idx)
	_shuffle_history_cycle_pos.append(cycle_pos)
	while _shuffle_history.size() > MAX_SHUFFLE_HISTORY:
		_shuffle_history.pop_front()
		_shuffle_history_cycle_pos.pop_front()
	_shuffle_history_pos = _shuffle_history.size() - 1


func _init_shuffle_session(pin_first_idx: int = -1, avoid_first_idx: int = -1) -> void:
	_clear_shuffle_state()
	var count := filtered_poems.size()
	if count == 0:
		current_index = 0
		return
	_shuffle_order = _build_shuffled_deck(count, pin_first_idx, avoid_first_idx)
	_shuffle_pos = 0
	_shuffle_cycle_count = 0
	current_index = _shuffle_order[0]
	_push_shuffle_history(current_index, 0)


func _ensure_shuffle_deck() -> void:
	var count := filtered_poems.size()
	if count == 0:
		_clear_shuffle_state()
		current_index = 0
		return
	if _shuffle_order.size() != count or _shuffle_pos < 0 or _shuffle_pos >= count:
		var pinned := clampi(current_index, 0, count - 1)
		_init_shuffle_session(pinned, -1)


func get_display_position() -> int:
	if filtered_poems.is_empty():
		return 0
	if is_shuffle_enabled():
		_ensure_shuffle_deck()
		if _shuffle_history_pos >= 0 and _shuffle_history_pos < _shuffle_history_cycle_pos.size():
			return clampi(_shuffle_history_cycle_pos[_shuffle_history_pos] + 1, 1, filtered_poems.size())
		return clampi(_shuffle_pos + 1, 1, filtered_poems.size())
	return clampi(current_index + 1, 1, filtered_poems.size())


func get_shuffle_remaining_count() -> int:
	if filtered_poems.is_empty() or not is_shuffle_enabled():
		return 0
	_ensure_shuffle_deck()
	return maxi(0, _shuffle_order.size() - (_shuffle_pos + 1))


func get_shuffle_cycle_count() -> int:
	return _shuffle_cycle_count


func toggle_shuffle_mode() -> bool:
	var next_on := not is_shuffle_enabled()
	settings["shuffle_mode"] = next_on
	if next_on:
		if not filtered_poems.is_empty():
			current_index = clampi(current_index, 0, filtered_poems.size() - 1)
			_init_shuffle_session(current_index, -1)
		else:
			_clear_shuffle_state()
		status_message.emit("シャッフル朗読: ON（重複なしで一周ランダム朗読します）")
		playlist_changed.emit()
	else:
		_clear_shuffle_state()
		status_message.emit("シャッフル朗読: OFF（通常順に戻しました）")
		playlist_changed.emit()
	settings_changed.emit()
	save_now()
	return next_on


func shuffle_and_start() -> Dictionary:
	if filtered_poems.is_empty():
		return {}
	var prev_idx := clampi(current_index, 0, filtered_poems.size() - 1)
	settings["shuffle_mode"] = true
	_init_shuffle_session(-1, prev_idx if filtered_poems.size() > 1 else -1)
	var poem := get_current_poem()
	playlist_changed.emit()
	current_poem_changed.emit(poem)
	settings_changed.emit()
	status_message.emit("絞り込んだ %d 首を重複なしでシャッフル朗読します" % filtered_poems.size())
	save_now()
	return poem


func get_selected_modes_label() -> String:
	if is_ai_realtime_every_enabled():
		return "AI毎回生成"
	var labels: Array = []
	for m in get_selected_modes():
		labels.append(str(MODE_LABELS.get(str(m), str(m))))
	return "＋".join(labels)


func get_selected_types_label() -> String:
	var types := get_selected_types()
	if types.is_empty():
		return "すべて"
	var labels: Array = []
	for t in types:
		labels.append(str(TYPE_LABELS.get(str(t), str(t))))
	return "・".join(labels)


func get_active_condition_parts() -> Array:
	var parts: Array = []
	var types := get_selected_types()
	if not types.is_empty():
		parts.append("種類:" + get_selected_types_label())
	var pairs := [
		["season", "季節"], ["theme", "テーマ"], ["animal", "動物"], ["person", "人物"],
		["era", "時代"], ["region", "地域"], ["author", "作者"],
	]
	for p in pairs:
		var val := str(settings.get(str(p[0]), ALL_FILTER_LABEL))
		if not is_all_filter_value(val):
			parts.append("%s:%s" % [str(p[1]), val])
	if not search_query.is_empty():
		parts.append("検索:「%s」" % search_query)
	return parts


func get_filter_summary_text() -> String:
	var logic_tag := "【OR・いずれか一致】" if is_or_logic() else "【AND・すべて一致】"
	var modes_txt := get_selected_modes_label()
	var parts := get_active_condition_parts()
	if parts.is_empty():
		return "%s 対象: %s ｜ 絞り込みなし（全件表示）" % [logic_tag, modes_txt]
	var joiner := " または " if is_or_logic() else " かつ "
	return "%s 対象: %s ｜ %s" % [logic_tag, modes_txt, joiner.join(parts)]


func get_mode_badge_text() -> String:
	var m_lbl := get_selected_modes_label()
	var t_lbl := get_selected_types_label()
	var active_count := get_active_condition_parts().size()
	if is_or_logic():
		return "【%s・%s｜OR】" % [m_lbl, t_lbl]
	elif active_count >= 2:
		return "【%s・%s｜AND】" % [m_lbl, t_lbl]
	return "【%s・%s】" % [m_lbl, t_lbl]


func get_resume_summary_text() -> String:
	var segments: Array[String] = []
	segments.append(get_selected_modes_label())
	var parts := get_active_condition_parts()
	if parts.is_empty():
		segments.append("絞り込みなし")
	else:
		var shown_parts: Array[String] = []
		var limit := mini(parts.size(), 3)
		for i in range(limit):
			shown_parts.append(str(parts[i]))
		if parts.size() > limit:
			shown_parts.append("ほか%d件" % (parts.size() - limit))
		var joiner := " / " if not is_or_logic() else " または "
		segments.append(joiner.join(shown_parts))
	if is_or_logic():
		segments.append("OR")
	if is_shuffle_enabled():
		segments.append("シャッフル")
	return "前回: " + " ｜ ".join(segments)


func peek_next_poem() -> Dictionary:
	if is_ai_realtime_every_enabled():
		if has_next_realtime_history():
			var rt_next: Variant = ai_realtime_history[ai_realtime_index + 1]
			return rt_next if rt_next is Dictionary else {}
		return {}
	if filtered_poems.size() <= 1:
		return {}
	if is_shuffle_enabled():
		_ensure_shuffle_deck()
		if _shuffle_history_pos >= 0 and _shuffle_history_pos < _shuffle_history.size() - 1:
			var h_idx := clampi(_shuffle_history[_shuffle_history_pos + 1], 0, filtered_poems.size() - 1)
			var h_item: Variant = filtered_poems[h_idx]
			return h_item if h_item is Dictionary else {}
		if _shuffle_pos + 1 < _shuffle_order.size():
			var s_idx := clampi(_shuffle_order[_shuffle_pos + 1], 0, filtered_poems.size() - 1)
			var s_item: Variant = filtered_poems[s_idx]
			return s_item if s_item is Dictionary else {}
		return {}
	var next_idx := (current_index + 1) % filtered_poems.size()
	var item: Variant = filtered_poems[next_idx]
	return item if item is Dictionary else {}


func next_poem() -> Dictionary:
	if filtered_poems.is_empty():
		return {}
	if is_shuffle_enabled():
		_ensure_shuffle_deck()
		if _shuffle_history_pos >= 0 and _shuffle_history_pos < _shuffle_history.size() - 1:
			_shuffle_history_pos += 1
			current_index = clampi(_shuffle_history[_shuffle_history_pos], 0, filtered_poems.size() - 1)
		elif _shuffle_pos + 1 < _shuffle_order.size():
			_shuffle_pos += 1
			current_index = _shuffle_order[_shuffle_pos]
			_push_shuffle_history(current_index, _shuffle_pos)
		else:
			# One full cycle completed without repeats; reshuffle for the next cycle
			var last_idx := current_index
			_shuffle_order = _build_shuffled_deck(filtered_poems.size(), -1, last_idx)
			_shuffle_pos = 0
			_shuffle_cycle_count += 1
			current_index = _shuffle_order[0]
			_push_shuffle_history(current_index, 0)
			playlist_changed.emit()
	else:
		current_index = (current_index + 1) % filtered_poems.size()
	var poem := get_current_poem()
	current_poem_changed.emit(poem)
	return poem


func prev_poem() -> Dictionary:
	if filtered_poems.is_empty():
		return {}
	if is_shuffle_enabled():
		_ensure_shuffle_deck()
		if _shuffle_history_pos > 0:
			_shuffle_history_pos -= 1
			current_index = clampi(_shuffle_history[_shuffle_history_pos], 0, filtered_poems.size() - 1)
			var hist_poem := get_current_poem()
			current_poem_changed.emit(hist_poem)
			return hist_poem
		status_message.emit("シャッフル履歴の先頭です")
		return get_current_poem()
	current_index = (current_index - 1 + filtered_poems.size()) % filtered_poems.size()
	var poem := get_current_poem()
	current_poem_changed.emit(poem)
	return poem


func select_index(idx: int) -> Dictionary:
	if filtered_poems.is_empty():
		return {}
	if bool(settings.get("ai_realtime_every", false)):
		settings["ai_realtime_every"] = false
		settings_changed.emit()
		save_now()
	var target := clampi(idx, 0, filtered_poems.size() - 1)
	if is_shuffle_enabled():
		_ensure_shuffle_deck()
		if target != current_index:
			if _shuffle_history_pos >= 0 and _shuffle_history_pos < _shuffle_history.size() - 1:
				_shuffle_history.resize(_shuffle_history_pos + 1)
				_shuffle_history_cycle_pos.resize(_shuffle_history_pos + 1)
			# If target is still unplayed in the current cycle, advance it into the played prefix
			var found_pos := -1
			for k in range(_shuffle_pos + 1, _shuffle_order.size()):
				if _shuffle_order[k] == target:
					found_pos = k
					break
			if found_pos != -1:
				var next_slot := _shuffle_pos + 1
				var tmp: int = _shuffle_order[next_slot]
				_shuffle_order[next_slot] = _shuffle_order[found_pos]
				_shuffle_order[found_pos] = tmp
				_shuffle_pos = next_slot
			current_index = target
			_push_shuffle_history(current_index, _shuffle_pos)
	else:
		current_index = target
	var poem := get_current_poem()
	current_poem_changed.emit(poem)
	return poem


func select_random_poem() -> Dictionary:
	if filtered_poems.is_empty():
		return {}
	if is_shuffle_enabled():
		return next_poem()
	if filtered_poems.size() > 1:
		var rng := _ensure_shuffle_rng()
		var pick := rng.randi_range(0, filtered_poems.size() - 2)
		current_index = pick if pick < current_index else pick + 1
	var poem := get_current_poem()
	current_poem_changed.emit(poem)
	return poem


func is_favorite(poem_id: String) -> bool:
	return favorites.has(poem_id)


func toggle_favorite(poem_id: String) -> bool:
	if poem_id.is_empty():
		return false
	var added := false
	if favorites.has(poem_id):
		favorites.erase(poem_id)
		status_message.emit("お気に入りから解除しました")
	else:
		favorites[poem_id] = true
		added = true
		status_message.emit("★ お気に入りに登録しました")
	favorites_changed.emit()
	if has_mode("favorites"):
		_rebuild_playlist(true)
	save_now()
	return added


func add_realtime_poem(poem: Dictionary, switch_to_creative_playlist: bool = true) -> void:
	ai_realtime_poems.push_front(poem)
	if poem.has("id"):
		poems_by_id[str(poem["id"])] = poem
	if not switch_to_creative_playlist:
		return
	settings["ai_realtime_every"] = false
	settings["modes"] = ["creative"]
	settings["mode"] = "creative"
	_normalize_filter_settings()
	_rebuild_playlist(false)
	var new_idx := filtered_poems.find(poem)
	if new_idx < 0:
		# 既存の検索条件等で除外された場合も、生成直後の1首は必ず表示・朗読できるように先頭へ追加する
		filtered_poems.push_front(poem)
		new_idx = 0
	if is_shuffle_enabled():
		_init_shuffle_session(new_idx, -1)
	else:
		current_index = new_idx
	playlist_changed.emit()
	current_poem_changed.emit(get_current_poem())
	settings_changed.emit()


func push_realtime_history(poem: Dictionary) -> void:
	if poem.is_empty():
		return
	if poem.has("id") and not poems_by_id.has(str(poem["id"])):
		poems_by_id[str(poem["id"])] = poem
	ai_realtime_history.append(poem)
	ai_realtime_index = ai_realtime_history.size() - 1
	playlist_changed.emit()
	current_poem_changed.emit(get_current_poem())


func has_next_realtime_history() -> bool:
	return ai_realtime_index >= 0 and ai_realtime_index < ai_realtime_history.size() - 1


func next_realtime_history() -> Dictionary:
	if not has_next_realtime_history():
		return {}
	ai_realtime_index += 1
	var poem := get_current_poem()
	playlist_changed.emit()
	current_poem_changed.emit(poem)
	return poem


func prev_realtime_history() -> Dictionary:
	if ai_realtime_history.is_empty():
		return {}
	if ai_realtime_index > 0:
		ai_realtime_index -= 1
		var poem := get_current_poem()
		playlist_changed.emit()
		current_poem_changed.emit(poem)
		return poem
	status_message.emit("生成履歴の先頭です")
	return get_current_poem()


func get_author_info(author_name: String) -> Dictionary:
	if authors.has(author_name):
		var info: Variant = authors[author_name]
		if info is Dictionary:
			return info
	return {
		"era": "古典",
		"region": "各地",
		"bio": "古来より語り継がれてきた詩歌の作者。言葉の響きと四季の情趣を今に伝えている。",
	}


func get_filter_options() -> Dictionary:
	var selected_modes := get_selected_modes()
	var pool: Array = []
	if selected_modes.has("favorites"):
		pool = poems_classic + ai_realtime_poems + poems_creative
	else:
		if selected_modes.has("classic"):
			pool.append_array(poems_classic)
		if selected_modes.has("creative"):
			pool.append_array(ai_realtime_poems)
			pool.append_array(poems_creative)
	var seasons := {"すべて": true}
	var themes := {"すべて": true}
	var animals := {"すべて": true}
	var persons := {"すべて": true}
	var eras := {"すべて": true}
	var regions := {"すべて": true}
	var author_set := {"すべて": true}
	for item in pool:
		if not (item is Dictionary):
			continue
		seasons[str(item.get("season", "無季"))] = true
		themes[str(item.get("theme", "自然"))] = true
		animals[str(item.get("animal", "なし"))] = true
		persons[str(item.get("person", "なし"))] = true
		eras[str(item.get("era", "古典"))] = true
		regions[str(item.get("region", "各地"))] = true
		author_set[str(item.get("author", ""))] = true

	return {
		"season": _ordered_keys(seasons, ["すべて", "春", "夏", "秋", "冬", "無季"]),
		"theme": _ordered_keys(themes, ["すべて"]),
		"animal": _ordered_keys(animals, ["すべて", "なし"]),
		"person": _ordered_keys(persons, ["すべて", "なし"]),
		"era": _ordered_keys(eras, ["すべて"]),
		"region": _ordered_keys(regions, ["すべて"]),
		"author": _ordered_keys(author_set, ["すべて"]),
	}


func _ordered_keys(d: Dictionary, priority: Array) -> Array:
	var out: Array = []
	for p in priority:
		if d.has(p) and not out.has(p):
			out.append(p)
	var rest: Array = []
	for k in d.keys():
		if not out.has(k) and not str(k).is_empty():
			rest.append(str(k))
	rest.sort()
	out.append_array(rest)
	return out
