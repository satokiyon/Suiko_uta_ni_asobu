class_name SecureSecretStore
extends RefCounted
## プラットフォーム別の安全な領域へ API キー等のシークレットを保存・復元・削除するクラス。
##
## - Windows: stdin パイプ経由で Windows DPAPI (CurrentUser + アプリ固有エントロピー) 暗号化＋現ユーザー限定 NTFS ACL
## - macOS: stdin パイプ経由で macOS Keychain (`security -i`)
## - Linux: stdin パイプ経由で Secret Service (`secret-tool` / GNOME Keyring / KWallet)
## - Android / iOS: OS アプリサンドボックス (`user://secrets/`, allowBackup=false) + 端末固有鍵による AES 暗号化
## - Web: Web Crypto API (AES-GCM 256bit, extractable: false) + IndexedDB（オプトイン時のみ使用）
##
## 保護機構が利用できない場合は Fail-Closed とし、平文フォールバックは一切行わない。

const SERVICE_ID := "jp.satokiyon.suikonoutaasobi"
const SECRETS_DIR_REL := "secrets"
const PIPE_TIMEOUT_MS := 12000

const _WEB_HELPER_GLOBAL := "__suikoSecureSecretStore"
const _WEB_HELPER_JS := """
(function() {
	if (window.__suikoSecureSecretStore) return true;
	var DB_NAME = 'suiko_uta_secure_v1';
	var DB_VER = 1;
	function openDb() {
		return new Promise(function(resolve, reject) {
			var req = window.indexedDB.open(DB_NAME, DB_VER);
			req.onupgradeneeded = function(ev) {
				var db = ev.target.result;
				if (!db.objectStoreNames.contains('keys')) db.createObjectStore('keys');
				if (!db.objectStoreNames.contains('secrets')) db.createObjectStore('secrets');
			};
			req.onsuccess = function() { resolve(req.result); };
			req.onerror = function() { reject(req.error || new Error('IndexedDB open failed')); };
		});
	}
	function txGet(db, storeName, key) {
		return new Promise(function(resolve, reject) {
			var tx = db.transaction(storeName, 'readonly');
			var req = tx.objectStore(storeName).get(key);
			req.onsuccess = function() { resolve(req.result); };
			req.onerror = function() { reject(req.error || new Error('IndexedDB get failed')); };
		});
	}
	function txPut(db, storeName, key, val) {
		return new Promise(function(resolve, reject) {
			var tx = db.transaction(storeName, 'readwrite');
			tx.objectStore(storeName).put(val, key);
			tx.oncomplete = function() { resolve(); };
			tx.onerror = function() { reject(tx.error || new Error('IndexedDB put failed')); };
		});
	}
	function txDelete(db, key) {
		return new Promise(function(resolve, reject) {
			var tx = db.transaction(['keys', 'secrets'], 'readwrite');
			tx.objectStore('keys').delete(key);
			tx.objectStore('secrets').delete(key);
			tx.oncomplete = function() { resolve(); };
			tx.onerror = function() { reject(tx.error || new Error('IndexedDB delete failed')); };
		});
	}
	function isAvailable() {
		return !!(window.crypto && window.crypto.subtle && window.indexedDB);
	}
	window.__suikoSecureSecretStore = {
		isAvailable: isAvailable,
		save: function(keyName, plainText, cb) {
			if (!isAvailable()) {
				cb(JSON.stringify({ok: false, backend: 'web_crypto_indexeddb', error: 'ブラウザの暗号化ストレージ（Web Crypto / IndexedDB）が利用できません'}));
				return;
			}
			var dbRef = null;
			openDb().then(function(db) {
				dbRef = db;
				return txGet(db, 'keys', keyName);
			}).then(function(existingKey) {
				if (existingKey) return existingKey;
				return window.crypto.subtle.generateKey({name: 'AES-GCM', length: 256}, false, ['encrypt', 'decrypt']).then(function(newKey) {
					return txPut(dbRef, 'keys', keyName, newKey).then(function() { return newKey; });
				});
			}).then(function(cryptoKey) {
				var iv = window.crypto.getRandomValues(new Uint8Array(12));
				var encoded = new TextEncoder().encode(plainText);
				return window.crypto.subtle.encrypt({name: 'AES-GCM', iv: iv}, cryptoKey, encoded).then(function(cipherBuf) {
					return txPut(dbRef, 'secrets', keyName, {
						iv: Array.from(iv),
						data: Array.from(new Uint8Array(cipherBuf))
					});
				});
			}).then(function() {
				if (dbRef) dbRef.close();
				cb(JSON.stringify({ok: true, backend: 'web_crypto_indexeddb', error: ''}));
			}).catch(function(err) {
				if (dbRef) dbRef.close();
				cb(JSON.stringify({ok: false, backend: 'web_crypto_indexeddb', error: String(err && err.message ? err.message : err)}));
			});
		},
		load: function(keyName, cb) {
			if (!isAvailable()) {
				cb(JSON.stringify({ok: false, found: false, value: '', backend: 'web_crypto_indexeddb', error: 'ブラウザの暗号化ストレージが利用できません'}));
				return;
			}
			var dbRef = null;
			var keyObj = null;
			openDb().then(function(db) {
				dbRef = db;
				return Promise.all([txGet(db, 'keys', keyName), txGet(db, 'secrets', keyName)]);
			}).then(function(pair) {
				keyObj = pair[0];
				var rec = pair[1];
				if (!keyObj || !rec || !rec.iv || !rec.data) {
					if (dbRef) dbRef.close();
					cb(JSON.stringify({ok: true, found: false, value: '', backend: 'web_crypto_indexeddb', error: ''}));
					return null;
				}
				var iv = new Uint8Array(rec.iv);
				var cipher = new Uint8Array(rec.data);
				return window.crypto.subtle.decrypt({name: 'AES-GCM', iv: iv}, keyObj, cipher).then(function(plainBuf) {
					if (dbRef) dbRef.close();
					var plain = new TextDecoder().decode(plainBuf);
					cb(JSON.stringify({ok: true, found: true, value: plain, backend: 'web_crypto_indexeddb', error: ''}));
				});
			}).catch(function(err) {
				if (dbRef) dbRef.close();
				cb(JSON.stringify({ok: false, found: false, value: '', backend: 'web_crypto_indexeddb', error: String(err && err.message ? err.message : err)}));
			});
		},
		remove: function(keyName, cb) {
			if (!isAvailable()) {
				cb(JSON.stringify({ok: true, backend: 'web_crypto_indexeddb', error: ''}));
				return;
			}
			var dbRef = null;
			openDb().then(function(db) {
				dbRef = db;
				return txDelete(db, keyName);
			}).then(function() {
				if (dbRef) dbRef.close();
				cb(JSON.stringify({ok: true, backend: 'web_crypto_indexeddb', error: ''}));
			}).catch(function(err) {
				if (dbRef) dbRef.close();
				cb(JSON.stringify({ok: false, backend: 'web_crypto_indexeddb', error: String(err && err.message ? err.message : err)}));
			});
		}
	};
	return true;
})();
"""

static var _web_pending_callbacks: Dictionary = {}
static var _web_next_req_id: int = 1


class _PendingAsync extends RefCounted:
	signal completed(result: Dictionary)
	var done: bool = false
	var result: Dictionary = {}

	func resolve(res: Dictionary) -> void:
		if done:
			return
		done = true
		result = res
		completed.emit(res)


## 現在のプラットフォームが Web オプトイン対象かどうかを返す
static func is_web_opt_in_platform() -> bool:
	return OS.has_feature("web")


## 現在のプラットフォームの保護ストレージ表示名を返す
static func get_backend_label() -> String:
	if OS.has_feature("web"):
		return "ブラウザ暗号化ストレージ（Web Crypto＋IndexedDB）"
	if OS.has_feature("windows"):
		return "Windows DPAPI（ユーザー限定暗号化）"
	if OS.has_feature("macos"):
		return "macOS Keychain"
	if OS.has_feature("linux"):
		return "Linux Secret Service（Keyring）"
	if OS.has_feature("android"):
		return "Android アプリ専用保護領域（暗号化）"
	if OS.has_feature("ios"):
		return "iOS アプリ専用保護領域（暗号化）"
	return "保護ストレージ"


## Web 環境で Web Crypto + IndexedDB が利用可能かどうかを返す
static func is_web_crypto_available() -> bool:
	if not OS.has_feature("web"):
		return false
	var helper := _get_web_helper()
	if helper == null:
		return false
	return bool(helper.isAvailable())


## シークレットを安全に読み込む（非同期）
static func load_secret_async(key_name: String) -> Dictionary:
	var safe_key := _sanitize_key_name(key_name)
	if safe_key.is_empty():
		return {"ok": false, "found": false, "value": "", "backend": "", "error": "無効なキー名です"}

	if OS.has_feature("web"):
		return await _web_call("load", safe_key, "")
	if OS.has_feature("android") or OS.has_feature("ios"):
		return _mobile_load(safe_key)
	if OS.has_feature("windows") or OS.has_feature("macos") or OS.has_feature("linux"):
		return await _run_in_worker(func() -> Dictionary:
			if OS.has_feature("windows"):
				return _windows_load(safe_key)
			if OS.has_feature("macos"):
				return _macos_load(safe_key)
			return _linux_load(safe_key)
		)
	return {"ok": false, "found": false, "value": "", "backend": "unsupported", "error": "このプラットフォームでは安全な保存に対応していません"}


## シークレットを安全に保存する（非同期・Fail-Closed）
static func save_secret_async(key_name: String, secret_value: String) -> Dictionary:
	var safe_key := _sanitize_key_name(key_name)
	if safe_key.is_empty():
		return {"ok": false, "backend": "", "error": "無効なキー名です"}
	if secret_value.is_empty():
		return await delete_secret_async(safe_key)

	if OS.has_feature("web"):
		return await _web_call("save", safe_key, secret_value)
	if OS.has_feature("android") or OS.has_feature("ios"):
		return _mobile_save(safe_key, secret_value)
	if OS.has_feature("windows") or OS.has_feature("macos") or OS.has_feature("linux"):
		return await _run_in_worker(func() -> Dictionary:
			if OS.has_feature("windows"):
				return _windows_save(safe_key, secret_value)
			if OS.has_feature("macos"):
				return _macos_save(safe_key, secret_value)
			return _linux_save(safe_key, secret_value)
		)
	return {"ok": false, "backend": "unsupported", "error": "このプラットフォームでは安全な保存に対応していません"}


## シークレットを安全に削除する（非同期）
static func delete_secret_async(key_name: String) -> Dictionary:
	var safe_key := _sanitize_key_name(key_name)
	if safe_key.is_empty():
		return {"ok": false, "backend": "", "error": "無効なキー名です"}

	if OS.has_feature("web"):
		return await _web_call("remove", safe_key, "")
	if OS.has_feature("android") or OS.has_feature("ios"):
		return _mobile_delete(safe_key)
	if OS.has_feature("windows") or OS.has_feature("macos") or OS.has_feature("linux"):
		return await _run_in_worker(func() -> Dictionary:
			if OS.has_feature("windows"):
				return _windows_delete(safe_key)
			if OS.has_feature("macos"):
				return _macos_delete(safe_key)
			return _linux_delete(safe_key)
		)
	return {"ok": false, "backend": "unsupported", "error": "このプラットフォームでは安全な削除に対応していません"}


## キー名を安全な英数字・アンダースコア・ハイフンのみに検証する
static func _sanitize_key_name(key_name: String) -> String:
	var s := key_name.strip_edges()
	if s.is_empty() or s.length() > 64:
		return ""
	for i in range(s.length()):
		var c := s.unicode_at(i)
		var is_alpha := (c >= 65 and c <= 90) or (c >= 97 and c <= 122)
		var is_digit := (c >= 48 and c <= 57)
		var is_sep := (c == 95 or c == 45) # '_' or '-'
		if not (is_alpha or is_digit or is_sep):
			return ""
	return s


## WorkerThreadPool を使ってブロッキング OS 呼び出しを非同期実行する
static func _run_in_worker(task_fn: Callable) -> Dictionary:
	var holder := {"res": {}}
	var task_id := WorkerThreadPool.add_task(func() -> void:
		holder["res"] = task_fn.call()
	)
	var tree := Engine.get_main_loop() as SceneTree
	if tree != null:
		while not WorkerThreadPool.is_task_completed(task_id):
			await tree.process_frame
	WorkerThreadPool.wait_for_task_completion(task_id)
	var out: Variant = holder.get("res")
	return out if out is Dictionary else {"ok": false, "error": "ワーカータスクの実行に失敗しました"}


## パイプ経由で外部コマンドを実行し、stdin へ 1 行送信して stdout/stderr/exit_code を回収する
static func _exec_pipe_process(executable: String, args: PackedStringArray, stdin_lines: PackedStringArray = PackedStringArray()) -> Dictionary:
	var proc: Dictionary = OS.execute_with_pipe(executable, args, false)
	if proc.is_empty() or not proc.has("stdio") or not proc.has("pid"):
		return {"ok": false, "exit_code": -1, "stdout": "", "stderr": "プロセスを起動できませんでした"}

	var stdio: FileAccess = proc["stdio"]
	var stderr_pipe: FileAccess = proc.get("stderr")
	var pid: int = int(proc["pid"])

	if stdio != null and not stdin_lines.is_empty():
		for line in stdin_lines:
			stdio.store_line(line)
		stdio.flush()

	var stdout_buf := PackedByteArray()
	var stderr_buf := PackedByteArray()
	var start_ms := Time.get_ticks_msec()
	var timed_out := false

	while OS.is_process_running(pid):
		_drain_pipe(stdio, stdout_buf)
		_drain_pipe(stderr_pipe, stderr_buf)
		if Time.get_ticks_msec() - start_ms > PIPE_TIMEOUT_MS:
			timed_out = true
			OS.kill(pid)
			break
		OS.delay_msec(15)

	_drain_pipe(stdio, stdout_buf)
	_drain_pipe(stderr_pipe, stderr_buf)

	if stdio != null:
		stdio.close()
	if stderr_pipe != null:
		stderr_pipe.close()

	var exit_code := -1 if timed_out else OS.get_process_exit_code(pid)
	return {
		"ok": (not timed_out and exit_code == 0),
		"exit_code": exit_code,
		"stdout": stdout_buf.get_string_from_utf8(),
		"stderr": stderr_buf.get_string_from_utf8() if not timed_out else "保護ストレージの応答がタイムアウトしました",
	}


static func _drain_pipe(pipe: FileAccess, target: PackedByteArray) -> void:
	if pipe == null:
		return
	var chunk := pipe.get_buffer(4096)
	while chunk.size() > 0:
		target.append_array(chunk)
		if chunk.size() < 4096:
			break
		chunk = pipe.get_buffer(4096)


# =========================================================================
# Windows: DPAPI (CurrentUser + アプリ固有エントロピー) + NTFS 現ユーザー限定 ACL
# =========================================================================
static func _encode_powershell_command(script: String) -> String:
	return Marshalls.raw_to_base64(script.to_utf16_buffer())


static func _windows_secret_dir() -> String:
	return OS.get_user_data_dir().path_join(SECRETS_DIR_REL)


static func _windows_secret_file(safe_key: String) -> String:
	return _windows_secret_dir().path_join(safe_key + ".dpapi")


static func _ps_single_quote(s: String) -> String:
	return "'" + s.replace("'", "''") + "'"


static func _windows_save(safe_key: String, secret_value: String) -> Dictionary:
	var dir_path := _windows_secret_dir()
	var file_path := _windows_secret_file(safe_key)
	var tmp_path := file_path + ".tmp"
	var entropy_seed := "%s::dpapi_v1::%s" % [SERVICE_ID, safe_key]
	var payload_b64 := Marshalls.raw_to_base64(secret_value.to_utf8_buffer())

	var ps := "\n".join([
		"$ErrorActionPreference = 'Stop'",
		"[Console]::OutputEncoding = [Text.Encoding]::UTF8",
		"Add-Type -AssemblyName System.Security",
		"$line = [Console]::In.ReadLine()",
		"if ([string]::IsNullOrEmpty($line)) { throw 'EMPTY_INPUT' }",
		"$plain = [Convert]::FromBase64String($line)",
		"$entropy = [Text.Encoding]::UTF8.GetBytes(" + _ps_single_quote(entropy_seed) + ")",
		"$protected = [System.Security.Cryptography.ProtectedData]::Protect($plain, $entropy, [System.Security.Cryptography.DataProtectionScope]::CurrentUser)",
		"[Array]::Clear($plain, 0, $plain.Length)",
		"$dirPath = " + _ps_single_quote(dir_path),
		"$filePath = " + _ps_single_quote(file_path),
		"$tmpPath = " + _ps_single_quote(tmp_path),
		"if (-not (Test-Path -LiteralPath $dirPath)) { [void][System.IO.Directory]::CreateDirectory($dirPath) }",
		"$sid = [System.Security.Principal.WindowsIdentity]::GetCurrent().User",
		"$dirSec = New-Object System.Security.AccessControl.DirectorySecurity",
		"$dirSec.SetAccessRuleProtection($true, $false)",
		"$dirRule = New-Object System.Security.AccessControl.FileSystemAccessRule($sid, 'FullControl', 'ContainerInherit,ObjectInherit', 'None', 'Allow')",
		"$dirSec.AddAccessRule($dirRule)",
		"[System.IO.Directory]::SetAccessControl($dirPath, $dirSec)",
		"[System.IO.File]::WriteAllBytes($tmpPath, $protected)",
		"$fileSec = New-Object System.Security.AccessControl.FileSecurity",
		"$fileSec.SetAccessRuleProtection($true, $false)",
		"$fileRule = New-Object System.Security.AccessControl.FileSystemAccessRule($sid, 'FullControl', 'None', 'None', 'Allow')",
		"$fileSec.AddAccessRule($fileRule)",
		"[System.IO.File]::SetAccessControl($tmpPath, $fileSec)",
		"if (Test-Path -LiteralPath $filePath) { [System.IO.File]::Delete($filePath) }",
		"[System.IO.File]::Move($tmpPath, $filePath)",
		"[System.IO.File]::SetAccessControl($filePath, $fileSec)",
		"[Console]::Out.WriteLine('OK')",
	])

	var args := PackedStringArray([
		"-NoProfile", "-NonInteractive", "-ExecutionPolicy", "Bypass",
		"-WindowStyle", "Hidden", "-EncodedCommand", _encode_powershell_command(ps)
	])
	var res := _exec_pipe_process("powershell.exe", args, PackedStringArray([payload_b64]))
	if res["ok"] and str(res["stdout"]).strip_edges() == "OK":
		return {"ok": true, "backend": "windows_dpapi", "error": ""}
	var err_msg := str(res.get("stderr", "")).strip_edges()
	if err_msg.is_empty():
		err_msg = "Windows DPAPI への保存に失敗しました (code=%d)" % int(res.get("exit_code", -1))
	return {"ok": false, "backend": "windows_dpapi", "error": err_msg}


static func _windows_load(safe_key: String) -> Dictionary:
	var file_path := _windows_secret_file(safe_key)
	if not FileAccess.file_exists(file_path):
		return {"ok": true, "found": false, "value": "", "backend": "windows_dpapi", "error": ""}

	var entropy_seed := "%s::dpapi_v1::%s" % [SERVICE_ID, safe_key]
	var ps := "\n".join([
		"$ErrorActionPreference = 'Stop'",
		"[Console]::OutputEncoding = [Text.Encoding]::UTF8",
		"Add-Type -AssemblyName System.Security",
		"$filePath = " + _ps_single_quote(file_path),
		"if (-not (Test-Path -LiteralPath $filePath)) { [Console]::Out.WriteLine('NOT_FOUND'); exit 0 }",
		"$blob = [System.IO.File]::ReadAllBytes($filePath)",
		"$entropy = [Text.Encoding]::UTF8.GetBytes(" + _ps_single_quote(entropy_seed) + ")",
		"$plain = [System.Security.Cryptography.ProtectedData]::Unprotect($blob, $entropy, [System.Security.Cryptography.DataProtectionScope]::CurrentUser)",
		"$b64 = [Convert]::ToBase64String($plain)",
		"[Array]::Clear($plain, 0, $plain.Length)",
		"[Console]::Out.WriteLine('OK:' + $b64)",
	])

	var args := PackedStringArray([
		"-NoProfile", "-NonInteractive", "-ExecutionPolicy", "Bypass",
		"-WindowStyle", "Hidden", "-EncodedCommand", _encode_powershell_command(ps)
	])
	var res := _exec_pipe_process("powershell.exe", args)
	var out := str(res.get("stdout", "")).strip_edges()
	if res["ok"]:
		if out == "NOT_FOUND":
			return {"ok": true, "found": false, "value": "", "backend": "windows_dpapi", "error": ""}
		if out.begins_with("OK:"):
			var raw_bytes := Marshalls.base64_to_raw(out.substr(3))
			return {"ok": true, "found": true, "value": raw_bytes.get_string_from_utf8(), "backend": "windows_dpapi", "error": ""}
	var err_msg := str(res.get("stderr", "")).strip_edges()
	if err_msg.is_empty():
		err_msg = "Windows DPAPI からの復元に失敗しました (code=%d)" % int(res.get("exit_code", -1))
	return {"ok": false, "found": false, "value": "", "backend": "windows_dpapi", "error": err_msg}


static func _windows_delete(safe_key: String) -> Dictionary:
	var file_path := _windows_secret_file(safe_key)
	if not FileAccess.file_exists(file_path):
		return {"ok": true, "backend": "windows_dpapi", "error": ""}
	var wiped := _secure_wipe_and_remove(file_path)
	if wiped:
		return {"ok": true, "backend": "windows_dpapi", "error": ""}
	return {"ok": false, "backend": "windows_dpapi", "error": "保護ファイルの削除に失敗しました"}


# =========================================================================
# macOS: Keychain (`security -i` による stdin 経由保存)
# =========================================================================
static func _macos_save(safe_key: String, secret_value: String) -> Dictionary:
	var hex_val := secret_value.to_utf8_buffer().hex_encode()
	var cmd_line := "add-generic-password -U -s \"%s\" -a \"%s\" -X \"%s\"" % [SERVICE_ID, safe_key, hex_val]
	var res := _exec_pipe_process("/usr/bin/security", PackedStringArray(["-i"]), PackedStringArray([cmd_line, "quit"]))
	if res["ok"]:
		return {"ok": true, "backend": "macos_keychain", "error": ""}
	var err_msg := str(res.get("stderr", "")).strip_edges()
	if err_msg.is_empty():
		err_msg = "macOS Keychain への保存に失敗しました (code=%d)" % int(res.get("exit_code", -1))
	return {"ok": false, "backend": "macos_keychain", "error": err_msg}


static func _macos_load(safe_key: String) -> Dictionary:
	var args := PackedStringArray(["find-generic-password", "-s", SERVICE_ID, "-a", safe_key, "-w"])
	var res := _exec_pipe_process("/usr/bin/security", args)
	if res["ok"]:
		var val := str(res.get("stdout", "")).trim_suffix("\n").trim_suffix("\r")
		return {"ok": true, "found": not val.is_empty(), "value": val, "backend": "macos_keychain", "error": ""}
	if int(res.get("exit_code", -1)) == 44:
		return {"ok": true, "found": false, "value": "", "backend": "macos_keychain", "error": ""}
	var err_msg := str(res.get("stderr", "")).strip_edges()
	if err_msg.is_empty():
		err_msg = "macOS Keychain からの復元に失敗しました (code=%d)" % int(res.get("exit_code", -1))
	return {"ok": false, "found": false, "value": "", "backend": "macos_keychain", "error": err_msg}


static func _macos_delete(safe_key: String) -> Dictionary:
	var args := PackedStringArray(["delete-generic-password", "-s", SERVICE_ID, "-a", safe_key])
	var res := _exec_pipe_process("/usr/bin/security", args)
	if res["ok"] or int(res.get("exit_code", -1)) == 44:
		return {"ok": true, "backend": "macos_keychain", "error": ""}
	var err_msg := str(res.get("stderr", "")).strip_edges()
	if err_msg.is_empty():
		err_msg = "macOS Keychain からの削除に失敗しました (code=%d)" % int(res.get("exit_code", -1))
	return {"ok": false, "backend": "macos_keychain", "error": err_msg}


# =========================================================================
# Linux: Secret Service (`secret-tool` / GNOME Keyring / KWallet)
# =========================================================================
static func _linux_save(safe_key: String, secret_value: String) -> Dictionary:
	var encoded := "b64:" + Marshalls.raw_to_base64(secret_value.to_utf8_buffer())
	var sh_script := "command -v secret-tool >/dev/null 2>&1 || exit 127; IFS= read -r v || exit 1; printf '%s' \"$v\" | secret-tool store --label=\"酔虎詩に遊ぶ APIキー\" application \"$1\" key \"$2\""
	var args := PackedStringArray(["-c", sh_script, "_", SERVICE_ID, safe_key])
	var res := _exec_pipe_process("/bin/sh", args, PackedStringArray([encoded]))
	if res["ok"]:
		return {"ok": true, "backend": "linux_secret_service", "error": ""}
	if int(res.get("exit_code", -1)) == 127:
		return {"ok": false, "backend": "linux_secret_service", "error": "secret-tool（libsecret）が未導入のため安全に保存できません"}
	var err_msg := str(res.get("stderr", "")).strip_edges()
	if err_msg.is_empty():
		err_msg = "Linux Secret Service への保存に失敗しました (code=%d)" % int(res.get("exit_code", -1))
	return {"ok": false, "backend": "linux_secret_service", "error": err_msg}


static func _linux_load(safe_key: String) -> Dictionary:
	var sh_script := "command -v secret-tool >/dev/null 2>&1 || exit 127; secret-tool lookup application \"$1\" key \"$2\""
	var args := PackedStringArray(["-c", sh_script, "_", SERVICE_ID, safe_key])
	var res := _exec_pipe_process("/bin/sh", args)
	if int(res.get("exit_code", -1)) == 127:
		return {"ok": false, "found": false, "value": "", "backend": "linux_secret_service", "error": "secret-tool（libsecret）が未導入です"}
	if res["ok"]:
		var raw := str(res.get("stdout", "")).strip_edges()
		if raw.is_empty():
			return {"ok": true, "found": false, "value": "", "backend": "linux_secret_service", "error": ""}
		if raw.begins_with("b64:"):
			var decoded := Marshalls.base64_to_raw(raw.substr(4)).get_string_from_utf8()
			return {"ok": true, "found": true, "value": decoded, "backend": "linux_secret_service", "error": ""}
		return {"ok": true, "found": true, "value": raw, "backend": "linux_secret_service", "error": ""}
	# secret-tool lookup は未登録時に exit code 1 かつ stderr 空を返す
	if int(res.get("exit_code", -1)) == 1 and str(res.get("stderr", "")).strip_edges().is_empty():
		return {"ok": true, "found": false, "value": "", "backend": "linux_secret_service", "error": ""}
	var err_msg := str(res.get("stderr", "")).strip_edges()
	if err_msg.is_empty():
		err_msg = "Linux Secret Service からの復元に失敗しました (code=%d)" % int(res.get("exit_code", -1))
	return {"ok": false, "found": false, "value": "", "backend": "linux_secret_service", "error": err_msg}


static func _linux_delete(safe_key: String) -> Dictionary:
	var sh_script := "command -v secret-tool >/dev/null 2>&1 || exit 127; secret-tool clear application \"$1\" key \"$2\""
	var args := PackedStringArray(["-c", sh_script, "_", SERVICE_ID, safe_key])
	var res := _exec_pipe_process("/bin/sh", args)
	if res["ok"] or int(res.get("exit_code", -1)) == 127:
		return {"ok": true, "backend": "linux_secret_service", "error": ""}
	var err_msg := str(res.get("stderr", "")).strip_edges()
	if err_msg.is_empty():
		err_msg = "Linux Secret Service からの削除に失敗しました (code=%d)" % int(res.get("exit_code", -1))
	return {"ok": false, "backend": "linux_secret_service", "error": err_msg}


# =========================================================================
# Android / iOS: OS アプリサンドボックス + 端末固有鍵 AES 暗号化ファイル
# =========================================================================
static func _mobile_backend_id() -> String:
	return "android_sandbox_aes" if OS.has_feature("android") else "ios_sandbox_aes"


static func _mobile_secret_dir() -> String:
	return OS.get_user_data_dir().path_join(SECRETS_DIR_REL)


static func _mobile_secret_file(safe_key: String) -> String:
	return _mobile_secret_dir().path_join(safe_key + ".enc")


static func _mobile_derive_passphrase(safe_key: String) -> String:
	var device_id := OS.get_unique_id().strip_edges()
	if device_id.is_empty():
		return ""
	return ("%s::mobile_aes_v1::%s::%s" % [SERVICE_ID, safe_key, device_id]).sha256_text()


static func _mobile_save(safe_key: String, secret_value: String) -> Dictionary:
	var backend := _mobile_backend_id()
	var passphrase := _mobile_derive_passphrase(safe_key)
	if passphrase.is_empty():
		return {"ok": false, "backend": backend, "error": "端末固有の暗号化鍵を取得できないため保存を中止しました"}
	var dir_path := _mobile_secret_dir()
	var mk_err := DirAccess.make_dir_recursive_absolute(dir_path)
	if mk_err != OK:
		return {"ok": false, "backend": backend, "error": "保護ディレクトリの作成に失敗しました"}
	var file_path := _mobile_secret_file(safe_key)
	var tmp_path := file_path + ".tmp"
	var f := FileAccess.open_encrypted_with_pass(tmp_path, FileAccess.WRITE, passphrase)
	if f == null:
		return {"ok": false, "backend": backend, "error": "暗号化ファイルの作成に失敗しました"}
	f.store_string(secret_value)
	f.flush()
	f.close()
	if FileAccess.file_exists(file_path):
		DirAccess.remove_absolute(file_path)
	var ren_err := DirAccess.rename_absolute(tmp_path, file_path)
	if ren_err != OK:
		_secure_wipe_and_remove(tmp_path)
		return {"ok": false, "backend": backend, "error": "暗号化ファイルの置換に失敗しました"}
	return {"ok": true, "backend": backend, "error": ""}


static func _mobile_load(safe_key: String) -> Dictionary:
	var backend := _mobile_backend_id()
	var file_path := _mobile_secret_file(safe_key)
	if not FileAccess.file_exists(file_path):
		return {"ok": true, "found": false, "value": "", "backend": backend, "error": ""}
	var passphrase := _mobile_derive_passphrase(safe_key)
	if passphrase.is_empty():
		return {"ok": false, "found": false, "value": "", "backend": backend, "error": "端末固有の復号鍵を取得できません"}
	var f := FileAccess.open_encrypted_with_pass(file_path, FileAccess.READ, passphrase)
	if f == null:
		return {"ok": false, "found": false, "value": "", "backend": backend, "error": "暗号化ファイルの復号に失敗しました"}
	var val := f.get_as_text()
	f.close()
	return {"ok": true, "found": true, "value": val, "backend": backend, "error": ""}


static func _mobile_delete(safe_key: String) -> Dictionary:
	var backend := _mobile_backend_id()
	var file_path := _mobile_secret_file(safe_key)
	if not FileAccess.file_exists(file_path):
		return {"ok": true, "backend": backend, "error": ""}
	if _secure_wipe_and_remove(file_path):
		return {"ok": true, "backend": backend, "error": ""}
	return {"ok": false, "backend": backend, "error": "暗号化ファイルの削除に失敗しました"}


static func _secure_wipe_and_remove(file_path: String) -> bool:
	if not FileAccess.file_exists(file_path):
		return true
	var f := FileAccess.open(file_path, FileAccess.READ_WRITE)
	if f != null:
		var sz := f.get_length()
		if sz > 0:
			var zeros := PackedByteArray()
			zeros.resize(int(mini(sz, 65536)))
			f.seek(0)
			f.store_buffer(zeros)
			f.flush()
		f.close()
	return DirAccess.remove_absolute(file_path) == OK


# =========================================================================
# Web: Web Crypto API (AES-GCM 非抽出鍵) + IndexedDB
# =========================================================================
static func _get_web_helper() -> JavaScriptObject:
	if not OS.has_feature("web"):
		return null
	var helper := JavaScriptBridge.get_interface(_WEB_HELPER_GLOBAL)
	if helper == null:
		JavaScriptBridge.eval(_WEB_HELPER_JS, true)
		helper = JavaScriptBridge.get_interface(_WEB_HELPER_GLOBAL)
	return helper


static func _web_call(method: String, safe_key: String, value: String) -> Dictionary:
	var helper := _get_web_helper()
	if helper == null:
		return {"ok": false, "found": false, "value": "", "backend": "web_crypto_indexeddb", "error": "ブラウザの JavaScript ブリッジが利用できません"}
	var req := _PendingAsync.new()
	var req_id := _web_next_req_id
	_web_next_req_id += 1
	var cb := JavaScriptBridge.create_callback(func(js_args: Array) -> void:
		_web_pending_callbacks.erase(req_id)
		var raw := str(js_args[0]) if js_args.size() > 0 and js_args[0] != null else ""
		var parsed: Variant = JSON.parse_string(raw) if not raw.is_empty() else null
		if parsed is Dictionary:
			req.resolve(parsed)
		else:
			req.resolve({"ok": false, "found": false, "value": "", "backend": "web_crypto_indexeddb", "error": "ブラウザ保護ストレージの応答が不正です"})
	)
	_web_pending_callbacks[req_id] = cb
	if method == "save":
		helper.save(safe_key, value, cb)
	elif method == "load":
		helper.load(safe_key, cb)
	elif method == "remove":
		helper.remove(safe_key, cb)
	else:
		_web_pending_callbacks.erase(req_id)
		return {"ok": false, "found": false, "value": "", "backend": "web_crypto_indexeddb", "error": "未知の操作です"}
	if not req.done:
		await req.completed
	return req.result
