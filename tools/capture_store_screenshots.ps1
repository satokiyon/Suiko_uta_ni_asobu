# Google Play ストア掲載用 縦長スクリーンショット（1080x1920）自動撮影ランナー
$ErrorActionPreference = "Stop"

$projDir = (Resolve-Path (Join-Path $PSScriptRoot "..")).Path
$godot = "C:\Users\satok\Downloads\Godot_v4.8-stable_win64.exe\Godot_v4.8-stable_win64_console.exe"
if (-not (Test-Path $godot)) {
    throw "Godot 4.8 console executable not found: $godot"
}

$tmpScript = Join-Path $projDir "_tmp_capture_store.gd"
$tmpScene = Join-Path $projDir "_tmp_capture_store.tscn"

try {
    Copy-Item (Join-Path $PSScriptRoot "capture_store_screenshots.gd") -Destination $tmpScript -Force
    @"
[gd_scene load_steps=2 format=3]

[ext_resource type="Script" path="res://_tmp_capture_store.gd" id="1"]

[node name="CaptureRunner" type="Node"]
script = ExtResource("1")
"@ | Set-Content -Path $tmpScene -Encoding UTF8

    # 小さなウィンドウで一時実行し、内部の 1080x1920 SubViewport から直接 PNG を出力する
    & $godot --path $projDir --windowed --resolution 270x480 --position 40,40 "res://_tmp_capture_store.tscn"
    if ($LASTEXITCODE -ne 0) {
        throw "Godot exited with code $LASTEXITCODE"
    }
}
finally {
    Remove-Item $tmpScript, "$tmpScript.uid", $tmpScene -Force -ErrorAction SilentlyContinue
}
