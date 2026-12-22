#!/usr/bin/env python3
"""「酔虎、詩に遊ぶ」用 BGM 全12曲（Lyria 4 + 統一マスタリング後処理）生成スクリプト。

仕様:
  - 生成モデル: Gemini API `lyria-4` (v1beta, 48 kHz ステレオ無圧縮 WAV)
  - ジャンル配分: 和風4 / 中華3 / ダンジョンシンセ2 / クラシック3（全12曲・完全インストゥルメンタル・アンビエント寄り）
  - 出力フォーマット: 48,000 Hz / ステレオ / OGG Vorbis (libvorbis -q:a 4)
  - 尺: 各 90.0 秒
  - 音量: 定常部（10s〜80s）RMS -22.0 dB / Peak -7.0 dB 以下（旧BGM -18.7 dB と現BGM -27.0 dB の中間）
  - ループ配慮: 冒頭 0.2s 無音 + 4.0s コサインフェードイン / 末尾 5.0s コサインフェードアウト + 0.5s 無音

使い方:
  # 代表4曲（和風・中華・ダンジョンシンセ・クラシック各1曲）を先行試作
  python tools/generate_lyria_bgm.py --tracks 1,5,8,10

  # 残り8曲を生成
  python tools/generate_lyria_bgm.py --tracks 2,3,4,6,7,9,11,12

  # APIを呼ばずローカルキャッシュ WAV から音量・フェードだけ再マスタリング（無料）
  python tools/generate_lyria_bgm.py --reprocess-only --target-rms -21.5 --fade-in 4.0 --fade-out 5.0

  # 既存の生成済み OGG ファイルを音響検証のみ実行
  python tools/generate_lyria_bgm.py --verify-only
"""

from __future__ import annotations

import argparse
import base64
import math
import os
import subprocess
import sys
import time
from dataclasses import dataclass
from pathlib import Path
from typing import Iterable, List, Tuple

import numpy as np

ROOT = Path(__file__).resolve().parent.parent
RAW_DIR = ROOT / "tools" / "bgm_raw"
OUT_DIR = ROOT / "assets" / "audio"

SAMPLE_RATE = 48000
DURATION_SEC = 90.0
NUM_SAMPLES = int(SAMPLE_RATE * DURATION_SEC)

LEAD_SILENCE_SEC = 0.2
TAIL_SILENCE_SEC = 0.5
DEFAULT_FADE_IN_SEC = 4.0
DEFAULT_FADE_OUT_SEC = 5.0

DEFAULT_TARGET_RMS_DB = -22.0
DEFAULT_MAX_PEAK_DB = -7.0
HPF_CUTOFF_HZ = 35.0

MODEL_NAME = "lyria-4"
API_TIMEOUT_MS = 300_000

COMMON_INSTRUCTION = (
    "Strictly instrumental ambient background music only. "
    "No vocals, no singing, no choir, no humming, no spoken words, no percussion beats or harsh drums. "
    "Length around 100 to 115 seconds with a steady, tranquil, sleep-friendly nocturnal atmosphere "
    "that blends smoothly beneath calm poetry recitation. "
    "Sparse, unhurried phrasing with warm spacious natural acoustics and gentle dynamics throughout."
)


@dataclass(frozen=True)
class TrackSpec:
    track_no: int
    filename: str
    genre: str
    name: str
    desc: str
    prompt_body: str

    @property
    def raw_wav_path(self) -> Path:
        return RAW_DIR / f"bgm_{self.track_no:02d}.wav"

    @property
    def out_ogg_path(self) -> Path:
        return OUT_DIR / self.filename

    @property
    def full_prompt(self) -> str:
        return f"{self.prompt_body} {COMMON_INSTRUCTION}"


TRACKS: List[TrackSpec] = [
    TrackSpec(
        1,
        "bgm_01.ogg",
        "和風",
        "月下の琴",
        "静かな月夜に響く琴と柔らかな夜風の調べ",
        (
            "Japanese ambient nocturnal piece featuring a delicate solo koto playing sparse, "
            "unhurried phrases in the Hirajoshi pentatonic scale around 62 BPM, "
            "supported by a very soft warm low ambient pad and faint moonlight night breeze. "
            "Soft plucked attacks, rich wooden resonance, meditative stillness."
        ),
    ),
    TrackSpec(
        2,
        "bgm_02.ogg",
        "和風",
        "夜雨の尺八",
        "しとしと降る夜雨に溶ける深い息づかいの尺八",
        (
            "Japanese zen ambient composition featuring a breathy, meditative solo shakuhachi bamboo flute "
            "playing slow lingering long tones in the In-sen scale around 56 BPM, "
            "accompanied by subtle gentle night rain ambiance and a quiet warm low drone. "
            "Deeply calming, contemplative, and intimate."
        ),
    ),
    TrackSpec(
        3,
        "bgm_03.ogg",
        "和風",
        "禅庭のせせらぎ",
        "夜のせせらぎと水琴窟のように澄んだ和の余韻",
        (
            "Tranquil Japanese zen garden ambient soundscape around 58 BPM, "
            "blending delicate suikinkutsu-like crystalline water bell resonances, "
            "very sparse gentle koto harmonics, and the quiet soothing presence of a soft nocturnal stream. "
            "Pure, airy, restorative, and deeply restful."
        ),
    ),
    TrackSpec(
        4,
        "bgm_04.ogg",
        "和風",
        "古寺の遠鐘",
        "夕闇の山寺に響く遠い梵鐘と静謐な横笛",
        (
            "Serene Japanese mountain temple dusk ambient piece around 54 BPM, "
            "featuring a distant soft shinobue bamboo flute drifting slowly over misty mountain air "
            "with occasional far-off, warm, low bronze temple bell resonances decaying gently into silence. "
            "Mysterious, spacious, and peaceful."
        ),
    ),
    TrackSpec(
        5,
        "bgm_05.ogg",
        "中華",
        "竹林の古箏",
        "月明かりの竹林にたゆたう古箏の繊細な調べ",
        (
            "Traditional Chinese nocturnal ambient music around 62 BPM, "
            "featuring an expressive solo guzheng playing slow, flowing pentatonic arpeggios and lingering bent notes "
            "beneath a moonlit bamboo forest atmosphere with subtle warm reverberation. "
            "Graceful, poetic, and tranquil like a classical Tang dynasty ink painting."
        ),
    ),
    TrackSpec(
        6,
        "bgm_06.ogg",
        "中華",
        "江南の二胡",
        "水郷の夜霧に寄り添う温かく切ない二胡の余韻",
        (
            "Poetic Chinese Jiangnan night river ambient piece around 58 BPM, "
            "featuring a warm, tender solo erhu playing slow lyrical sustained phrases with gentle vibrato, "
            "softly cushioned by sparse low guqin plucks and misty nocturnal stillness. "
            "Nostalgic, soothing, never loud or dramatic."
        ),
    ),
    TrackSpec(
        7,
        "bgm_07.ogg",
        "中華",
        "山水の洞簫",
        "水墨の峰々に漂う深い洞簫と古琴の静寂",
        (
            "Classical Chinese shanshui landscape ambient composition around 54 BPM, "
            "pairing a deep, woody xiao vertical bamboo flute with sparse, meditative guqin plucked notes "
            "and generous silence between phrases. "
            "Evokes misty ink-wash mountain peaks at night, scholarly and deeply calming."
        ),
    ),
    TrackSpec(
        8,
        "bgm_08.ogg",
        "ダンジョンシンセ",
        "忘却の星図",
        "霧の古塔と星空を望む幻想的なアナログシンセ",
        (
            "Dreamy, cozy ambient dungeon synth piece around 60 BPM, "
            "built on warm vintage lo-fi analog synth pads, subtle tape warmth, "
            "and sparse distant medieval harp and celesta arpeggios. "
            "Evokes an ancient starry observatory tower shrouded in gentle mist; nostalgic, peaceful, and soothing."
        ),
    ),
    TrackSpec(
        9,
        "bgm_09.ogg",
        "ダンジョンシンセ",
        "苔むす回廊",
        "静かな石造りの回廊に灯る柔らかな懐古シンセ",
        (
            "Comfy ambient dungeon synth composition around 56 BPM, "
            "featuring soft mellow vintage synthesizer strings, gentle muted lute-like synth arpeggios, "
            "and warm cavernous reverb. "
            "Evokes a quiet lantern-lit mossy stone library corridor in a peaceful fantasy realm; deeply restful."
        ),
    ),
    TrackSpec(
        10,
        "bgm_10.ogg",
        "クラシック",
        "深夜の夜想曲",
        "書斎の灯りに寄り添う静謐なソロピアノの夜想曲",
        (
            "Intimate nocturnal classical ambient solo felt piano piece around 58 BPM, "
            "inspired by Erik Satie and quiet Chopin nocturnes. "
            "Very soft hammer touch, warm close-miked wooden piano resonance, sparse impressionist chords "
            "with generous breathing space for late-night reading and sleep."
        ),
    ),
    TrackSpec(
        11,
        "bgm_11.ogg",
        "クラシック",
        "月光の弦楽",
        "穏やかなチェロと弱音弦楽が紡ぐ眠りのアダージョ",
        (
            "Serene classical ambient chamber adagio around 54 BPM, "
            "featuring muted string ensemble swells and a warm, gentle solo cello "
            "moving through slow consonant nocturnal harmonies in a spacious wooden hall. "
            "Velvety, enveloping, and deeply tranquil."
        ),
    ),
    TrackSpec(
        12,
        "bgm_12.ogg",
        "クラシック",
        "銀雪のハープ",
        "澄んだハープと柔らかいフルートが奏でる夢幻の室内楽",
        (
            "Dreamy Debussy-inspired nocturnal classical chamber ambient piece around 60 BPM, "
            "featuring a concert harp playing soft glistening slow arpeggios "
            "accompanied by a delicate, breathy alto flute playing gentle sustained melodies. "
            "Evokes silent silver snowfall at midnight; pure, warm, and restful."
        ),
    ),
]


def db_to_lin(db: float) -> float:
    return 10.0 ** (db / 20.0)


def lin_to_db(val: float) -> float:
    return 20.0 * math.log10(max(val, 1e-12))


def fft_highpass_stereo(st: np.ndarray, cutoff_hz: float, order: float = 2.0) -> np.ndarray:
    """超低域の濁りと DC 成分のみを穏やかに除去する FFT ハイパスフィルタ。"""
    n = st.shape[0]
    freqs = np.fft.rfftfreq(n, 1.0 / SAMPLE_RATE).astype(np.float32)
    safe_f = np.maximum(freqs, np.float32(1e-3))
    hp = 1.0 / np.sqrt(1.0 + (np.float32(cutoff_hz) / safe_f) ** (2.0 * order))
    hp[0] = 0.0
    out = np.empty_like(st, dtype=np.float32)
    for ch in range(2):
        spec = np.fft.rfft(st[:, ch])
        out[:, ch] = np.fft.irfft(spec * hp, n=n).astype(np.float32)
    return out


def decode_audio_to_f32(path: Path) -> np.ndarray:
    """ffmpeg で任意の音声ファイルを 48 kHz ステレオ float32 PCM にデコードする。"""
    cmd = [
        "ffmpeg",
        "-loglevel",
        "error",
        "-i",
        str(path),
        "-f",
        "f32le",
        "-ac",
        "2",
        "-ar",
        str(SAMPLE_RATE),
        "pipe:1",
    ]
    proc = subprocess.run(cmd, capture_output=True, check=True)
    arr = np.frombuffer(proc.stdout, dtype="<f4").reshape(-1, 2).copy()
    return arr


def encode_ogg(st: np.ndarray, out_path: Path) -> None:
    """float32 ステレオ波形を OGG Vorbis (-q:a 4) へエンコードする。"""
    out_path.parent.mkdir(parents=True, exist_ok=True)
    raw = np.ascontiguousarray(st, dtype="<f4").tobytes()
    cmd = [
        "ffmpeg",
        "-y",
        "-loglevel",
        "error",
        "-f",
        "f32le",
        "-ar",
        str(SAMPLE_RATE),
        "-ac",
        "2",
        "-i",
        "pipe:0",
        "-c:a",
        "libvorbis",
        "-q:a",
        "4",
        str(out_path),
    ]
    subprocess.run(cmd, input=raw, check=True)


def trim_leading_silence(st: np.ndarray, threshold_db: float = -48.0, pre_roll_sec: float = 0.05) -> np.ndarray:
    """生成元の冒頭に不要な無音があれば自動トリムする。"""
    thresh = db_to_lin(threshold_db)
    mono_abs = np.max(np.abs(st), axis=1)
    hits = np.flatnonzero(mono_abs > thresh)
    if len(hits) == 0:
        return st
    start_idx = max(0, int(hits[0]) - int(pre_roll_sec * SAMPLE_RATE))
    # トリム後に極端に短くなる場合はそのまま返す
    if st.shape[0] - start_idx < int(30.0 * SAMPLE_RATE):
        return st
    return st[start_idx:]


def fit_to_target_length(st: np.ndarray, target_samples: int) -> Tuple[np.ndarray, bool]:
    """波形を target_samples (90.0秒) に整形する。短い場合は末尾をクロスフェード延長する。"""
    n = st.shape[0]
    if n >= target_samples:
        return st[:target_samples].copy(), False

    # 万一生成結果が 90 秒未満だった場合、6秒クロスフェードで滑らかに延長する
    xfade = min(int(6.0 * SAMPLE_RATE), n // 4)
    out = st.copy()
    while out.shape[0] < target_samples:
        seg = st.copy()
        w_out = 0.5 * (1.0 + np.cos(np.linspace(0.0, math.pi, xfade, dtype=np.float32)))[:, None]
        w_in = 1.0 - w_out
        blended = out[-xfade:] * w_out + seg[:xfade] * w_in
        out = np.concatenate([out[:-xfade], blended, seg[xfade:]], axis=0)
    return out[:target_samples].copy(), True


def master_track(
    st: np.ndarray,
    target_rms_db: float = DEFAULT_TARGET_RMS_DB,
    max_peak_db: float = DEFAULT_MAX_PEAK_DB,
    fade_in_sec: float = DEFAULT_FADE_IN_SEC,
    fade_out_sec: float = DEFAULT_FADE_OUT_SEC,
) -> Tuple[np.ndarray, bool]:
    """統一マスタリング（冒頭無音トリム、90秒整形、HPF、RMS正規化、ソフトリミット、ループ用フェード焼き込み）。"""
    st = trim_leading_silence(st)
    st, was_extended = fit_to_target_length(st, NUM_SAMPLES)

    # DC 除去 + 35 Hz ハイパス（楽器の繊細な高域は一切削らず自然な音色を維持）
    st = st - np.mean(st, axis=0, keepdims=True)
    st = fft_highpass_stereo(st, cutoff_hz=HPF_CUTOFF_HZ, order=2.0)

    # 定常区間（10s〜80s）の RMS を target_rms_db へ正確に統一
    i0 = int(10.0 * SAMPLE_RATE)
    i1 = int(80.0 * SAMPLE_RATE)
    body_rms = float(np.sqrt(np.mean(st[i0:i1] ** 2)))
    if body_rms > 1e-8:
        st = st * np.float32(db_to_lin(target_rms_db) / body_rms)

    # 突発ピークを自然な丸みで抑えるソフトリミッター（max_peak_db 以下を保証）
    max_lin = db_to_lin(max_peak_db)
    knee_lin = max_lin * 0.72  # しきい値から緩やかに圧縮開始
    abs_st = np.abs(st)
    over = abs_st > knee_lin
    if np.any(over):
        headroom = max_lin - knee_lin
        excess = abs_st[over] - knee_lin
        compressed = knee_lin + headroom * np.tanh(excess / headroom)
        st[over] = np.sign(st[over]) * compressed

    # リミット後に定常 RMS が大きく下がっていれば 1 回だけ微補正（Peak 上限は厳守）
    body_rms_after = float(np.sqrt(np.mean(st[i0:i1] ** 2)))
    if body_rms_after > 1e-8:
        corr = db_to_lin(target_rms_db) / body_rms_after
        peak_after = float(np.max(np.abs(st)))
        if peak_after * corr <= max_lin:
            st = st * np.float32(corr)

    # 最終ピークハードガード
    peak_final = float(np.max(np.abs(st)))
    if peak_final > max_lin:
        st = st * np.float32(max_lin / peak_final)

    # 冒頭 0.2s 無音 + コサインフェードイン / 末尾コサインフェードアウト + 0.5s 無音
    lead = int(LEAD_SILENCE_SEC * SAMPLE_RATE)
    fi = int(fade_in_sec * SAMPLE_RATE)
    fo = int(fade_out_sec * SAMPLE_RATE)
    tail = int(TAIL_SILENCE_SEC * SAMPLE_RATE)

    env = np.ones(NUM_SAMPLES, dtype=np.float32)
    env[:lead] = 0.0
    if fi > 0:
        env[lead : lead + fi] = 0.5 * (1.0 - np.cos(np.linspace(0.0, math.pi, fi, dtype=np.float32)))
    if fo > 0:
        env[NUM_SAMPLES - tail - fo : NUM_SAMPLES - tail] = 0.5 * (
            1.0 + np.cos(np.linspace(0.0, math.pi, fo, dtype=np.float32))
        )
    env[NUM_SAMPLES - tail :] = 0.0

    st *= env[:, None]
    return st.astype(np.float32), was_extended


def measure_metrics(
    st: np.ndarray,
    fade_in_sec: float = DEFAULT_FADE_IN_SEC,
    fade_out_sec: float = DEFAULT_FADE_OUT_SEC,
) -> dict:
    """音響メトリクスおよびフェードイン／フェードアウトの正常性を計測する。"""
    n = st.shape[0]
    dur_sec = n / SAMPLE_RATE
    i0 = min(int(10.0 * SAMPLE_RATE), n // 4)
    i1 = min(int(80.0 * SAMPLE_RATE), n - n // 8)
    body_rms_db = lin_to_db(float(np.sqrt(np.mean(st[i0:i1] ** 2))))
    all_rms_db = lin_to_db(float(np.sqrt(np.mean(st ** 2))))
    peak_db = lin_to_db(float(np.max(np.abs(st))))

    lead = int(LEAD_SILENCE_SEC * SAMPLE_RATE)
    tail = int(TAIL_SILENCE_SEC * SAMPLE_RATE)
    fi = int(fade_in_sec * SAMPLE_RATE)
    fo = int(fade_out_sec * SAMPLE_RATE)

    head_max = float(np.max(np.abs(st[:lead]))) if lead > 0 else 0.0
    tail_max = float(np.max(np.abs(st[-tail:]))) if tail > 0 else 0.0

    # フェードイン前半 vs 後半、フェードアウト前半 vs 後半の RMS 比較
    fi_half = max(1, fi // 2)
    fo_half = max(1, fo // 2)
    fi_first_db = lin_to_db(float(np.sqrt(np.mean(st[lead : lead + fi_half] ** 2))))
    fi_second_db = lin_to_db(float(np.sqrt(np.mean(st[lead + fi_half : lead + fi] ** 2))))
    fo_start = n - tail - fo
    fo_first_db = lin_to_db(float(np.sqrt(np.mean(st[fo_start : fo_start + fo_half] ** 2))))
    fo_second_db = lin_to_db(float(np.sqrt(np.mean(st[fo_start + fo_half : n - tail] ** 2))))

    return {
        "dur_sec": dur_sec,
        "body_rms_db": body_rms_db,
        "all_rms_db": all_rms_db,
        "peak_db": peak_db,
        "head_max": head_max,
        "tail_max": tail_max,
        "fade_in_ok": fi_second_db > fi_first_db + 3.0,
        "fade_out_ok": fo_first_db > fo_second_db + 3.0,
        "fi_pair": (fi_first_db, fi_second_db),
        "fo_pair": (fo_first_db, fo_second_db),
    }


def extract_audio_bytes(interaction: object) -> Tuple[bytes, str]:
    """Interactions API レスポンスから音声バイト列と MIME タイプを安全に抽出する。"""
    audio = getattr(interaction, "output_audio", None)
    if audio is not None and getattr(audio, "data", None):
        raw = audio.data
        mime = getattr(audio, "mime_type", "audio/wav") or "audio/wav"
        if isinstance(raw, (bytes, bytearray)):
            return bytes(raw), mime
        if isinstance(raw, str):
            return base64.b64decode(raw), mime

    # フォールバック: outputs / steps を走査して音声データを探す
    for attr in ("outputs", "steps"):
        items = getattr(interaction, attr, None) or []
        for item in items:
            contents = getattr(item, "content", None) or [item]
            if not isinstance(contents, list):
                contents = [contents]
            for part in contents:
                if getattr(part, "type", None) == "audio" or (
                    getattr(part, "mime_type", "") or ""
                ).startswith("audio/"):
                    data = getattr(part, "data", None)
                    if data:
                        mime = getattr(part, "mime_type", "audio/wav") or "audio/wav"
                        return (bytes(data) if isinstance(data, (bytes, bytearray)) else base64.b64decode(data)), mime

    raise RuntimeError(
        f"Lyria レスポンスに音声データが含まれていません (status={getattr(interaction, 'status', 'unknown')})"
    )


def generate_raw_wav_with_lyria(spec: TrackSpec, api_key: str) -> Path:
    """Lyria 4 (v1beta) を呼び出して 48 kHz ステレオ WAV を生成・キャッシュ保存する。"""
    try:
        from google import genai
    except ImportError as exc:
        raise RuntimeError(
            "google-genai SDK が見つかりません。`python -m pip install -U google-genai` を実行してください。"
        ) from exc

    RAW_DIR.mkdir(parents=True, exist_ok=True)
    client = genai.Client(
        api_key=api_key,
        http_options={"api_version": "v1beta", "timeout": API_TIMEOUT_MS},
    )

    print(f"[Lyria 4] 生成中: {spec.filename} [{spec.genre}] {spec.name} ...", flush=True)
    t0 = time.time()
    interaction = client.interactions.create(
        model=MODEL_NAME,
        input=spec.full_prompt,
        response_format={"type": "audio", "mime_type": "audio/wav"},
    )
    elapsed = time.time() - t0
    audio_bytes, mime = extract_audio_bytes(interaction)

    # WAV 以外の形式が返った場合は一時保存して ffmpeg で WAV へ正規化
    if "wav" in mime.lower():
        spec.raw_wav_path.write_bytes(audio_bytes)
    else:
        ext = ".mp3" if "mpeg" in mime.lower() or "mp3" in mime.lower() else ".bin"
        tmp_path = spec.raw_wav_path.with_suffix(ext)
        tmp_path.write_bytes(audio_bytes)
        subprocess.run(
            [
                "ffmpeg",
                "-y",
                "-loglevel",
                "error",
                "-i",
                str(tmp_path),
                "-ar",
                str(SAMPLE_RATE),
                "-ac",
                "2",
                str(spec.raw_wav_path),
            ],
            check=True,
        )
        tmp_path.unlink(missing_ok=True)

    size_mb = spec.raw_wav_path.stat().st_size / (1024.0 * 1024.0)
    print(f"  -> 生成完了 ({elapsed:.1f}s, {mime}, {size_mb:.1f} MB) -> {spec.raw_wav_path.name}", flush=True)
    return spec.raw_wav_path


def parse_track_selection(tracks_arg: str | None) -> List[TrackSpec]:
    if not tracks_arg:
        return list(TRACKS)
    wanted = set()
    for token in tracks_arg.split(","):
        token = token.strip()
        if not token:
            continue
        if "-" in token:
            a, b = token.split("-", 1)
            for idx in range(int(a), int(b) + 1):
                wanted.add(idx)
        else:
            wanted.add(int(token))
    selected = [t for t in TRACKS if t.track_no in wanted]
    if not selected:
        raise ValueError(f"該当するトラック番号がありません: {tracks_arg}")
    return selected


def print_metrics_row(spec: TrackSpec, metrics: dict, size_kb: float, extended: bool = False) -> None:
    ext_flag = " [EXT]" if extended else ""
    fi_tag = "OK" if metrics["fade_in_ok"] else "NG"
    fo_tag = "OK" if metrics["fade_out_ok"] else "NG"
    print(
        f"{spec.filename} [{spec.genre}] {spec.name:<8} | {metrics['dur_sec']:5.1f}s | {size_kb:6.1f} KB | "
        f"bodyRMS={metrics['body_rms_db']:5.1f}dB peak={metrics['peak_db']:5.1f}dB | "
        f"head={metrics['head_max']:.5f} tail={metrics['tail_max']:.5f} | "
        f"FI={fi_tag} FO={fo_tag}{ext_flag}"
    )


def verify_existing(selected: Iterable[TrackSpec], fade_in_sec: float, fade_out_sec: float) -> int:
    ok_all = True
    for spec in selected:
        if not spec.out_ogg_path.exists():
            print(f"[MISSING] {spec.out_ogg_path}")
            ok_all = False
            continue
        st = decode_audio_to_f32(spec.out_ogg_path)
        m = measure_metrics(st, fade_in_sec=fade_in_sec, fade_out_sec=fade_out_sec)
        size_kb = spec.out_ogg_path.stat().st_size / 1024.0
        print_metrics_row(spec, m, size_kb)
        if (
            abs(m["dur_sec"] - DURATION_SEC) > 0.2
            or abs(m["body_rms_db"] - DEFAULT_TARGET_RMS_DB) > 1.0
            or m["peak_db"] > DEFAULT_MAX_PEAK_DB + 0.5
            or m["head_max"] > 0.001
            or m["tail_max"] > 0.001
            or not m["fade_in_ok"]
            or not m["fade_out_ok"]
        ):
            ok_all = False
    return 0 if ok_all else 1


def load_api_key() -> str:
    """環境変数（または .gitignore 対象の .env ファイル）から Gemini API キーを取得する。"""
    key = os.environ.get("GEMINI_API_KEY") or os.environ.get("GOOGLE_API_KEY") or ""
    if key:
        return key.strip()
    env_path = ROOT / ".env"
    if env_path.exists():
        for line in env_path.read_text(encoding="utf-8", errors="ignore").splitlines():
            s = line.strip()
            if not s or s.startswith("#") or "=" not in s:
                continue
            k, v = s.split("=", 1)
            if k.strip() in ("GEMINI_API_KEY", "GOOGLE_API_KEY"):
                return v.strip().strip('"').strip("'")
    return ""


def main() -> int:
    parser = argparse.ArgumentParser(description="Lyria 4 BGM 生成・統一マスタリングスクリプト")
    parser.add_argument("--tracks", type=str, default=None, help="対象トラック番号（例: 1,5,8,10 または 1-12）")
    parser.add_argument("--reprocess-only", action="store_true", help="API を呼ばずキャッシュ WAV から再マスタリング")
    parser.add_argument("--verify-only", action="store_true", help="生成済み OGG のメトリクス検証のみ実行")
    parser.add_argument("--force", action="store_true", help="既存キャッシュ WAV があっても API で再生成")
    parser.add_argument("--target-rms", type=float, default=DEFAULT_TARGET_RMS_DB, help="定常部 RMS 目標 (dB)")
    parser.add_argument("--max-peak", type=float, default=DEFAULT_MAX_PEAK_DB, help="Peak 上限 (dB)")
    parser.add_argument("--fade-in", type=float, default=DEFAULT_FADE_IN_SEC, help="冒頭フェードイン秒数")
    parser.add_argument("--fade-out", type=float, default=DEFAULT_FADE_OUT_SEC, help="末尾フェードアウト秒数")
    args = parser.parse_args()

    selected = parse_track_selection(args.tracks)

    if args.verify_only:
        return verify_existing(selected, fade_in_sec=args.fade_in, fade_out_sec=args.fade_out)

    api_key = load_api_key()
    if not args.reprocess_only:
        need_api = any(args.force or not s.raw_wav_path.exists() for s in selected)
        if need_api and not api_key:
            print(
                "エラー: 環境変数 GEMINI_API_KEY が設定されていません。\n"
                "PowerShell 例: $env:GEMINI_API_KEY = 'YOUR_KEY'; python tools/generate_lyria_bgm.py --tracks 1,5,8,10",
                file=sys.stderr,
            )
            return 2

    for spec in selected:
        if not args.reprocess_only and (args.force or not spec.raw_wav_path.exists()):
            generate_raw_wav_with_lyria(spec, api_key)
        elif not spec.raw_wav_path.exists():
            print(f"[SKIP] キャッシュ WAV が見つかりません: {spec.raw_wav_path}", file=sys.stderr)
            continue

        raw_st = decode_audio_to_f32(spec.raw_wav_path)
        mastered, extended = master_track(
            raw_st,
            target_rms_db=args.target_rms,
            max_peak_db=args.max_peak,
            fade_in_sec=args.fade_in,
            fade_out_sec=args.fade_out,
        )
        encode_ogg(mastered, spec.out_ogg_path)
        # エンコード後の OGG を実際にデコードして最終メトリクスを計測
        decoded_ogg = decode_audio_to_f32(spec.out_ogg_path)
        metrics = measure_metrics(decoded_ogg, fade_in_sec=args.fade_in, fade_out_sec=args.fade_out)
        size_kb = spec.out_ogg_path.stat().st_size / 1024.0
        print_metrics_row(spec, metrics, size_kb, extended=extended)

    return 0


if __name__ == "__main__":
    raise SystemExit(main())
