#!/usr/bin/env python3
"""詩の切り替えSE（sfx_page_turn.wav）用の静かな和風環境・楽器系SE生成スクリプト。

使い方:
  # 4系統の試聴サンプルを指定ディレクトリへ出力
  python tools/generate_page_turn_sfx.py --preview-dir <出力先ディレクトリ>

  # 採用した候補を assets/audio/sfx_page_turn.wav へ直接書き出し
  python tools/generate_page_turn_sfx.py --install 01_water_drop
"""

from __future__ import annotations

import argparse
import math
import os
import wave
from pathlib import Path
from typing import Callable, Dict, Tuple

import numpy as np

SAMPLE_RATE = 44100
TARGET_PEAK_DB = -17.0
TARGET_RMS_DB = -31.5


def db_to_linear(db: float) -> float:
    return 10.0 ** (db / 20.0)


def linear_to_db(val: float) -> float:
    return 20.0 * math.log10(max(val, 1e-12))


def fft_band_filter(
    x: np.ndarray,
    sr: int = SAMPLE_RATE,
    low_cut: float | None = None,
    high_cut: float | None = None,
    order: float = 2.0,
) -> np.ndarray:
    """FFTベースの滑らかなソフト・ローパス／ハイパスフィルタ（リンギングを最小化）。"""
    n = len(x)
    # ゼロパディングで巡回畳み込みを防止
    n_fft = 1 << (n * 2 - 1).bit_length()
    spec = np.fft.rfft(x, n=n_fft)
    freqs = np.fft.rfftfreq(n_fft, 1.0 / sr)
    gain = np.ones_like(freqs)
    if high_cut is not None and high_cut > 0.0:
        gain *= 1.0 / np.sqrt(1.0 + (freqs / high_cut) ** (2.0 * order))
    if low_cut is not None and low_cut > 0.0:
        safe_f = np.maximum(freqs, 1e-6)
        hp = 1.0 / np.sqrt(1.0 + (low_cut / safe_f) ** (2.0 * order))
        hp[0] = 0.0
        gain *= hp
    y = np.fft.irfft(spec * gain, n=n_fft)[:n]
    return y


def apply_soft_room_reverb(
    x: np.ndarray,
    sr: int = SAMPLE_RATE,
    wet: float = 0.24,
    high_cut: float = 2200.0,
) -> np.ndarray:
    """和室・庭の空気感を添えるごく自然な初期反射＋淡いテール。"""
    taps = [
        (0.013, 0.42),
        (0.024, 0.31),
        (0.039, 0.23),
        (0.058, 0.17),
        (0.083, 0.12),
        (0.114, 0.08),
        (0.152, 0.05),
    ]
    tail_pad = int(0.18 * sr)
    out = np.zeros(len(x) + tail_pad, dtype=np.float64)
    out[: len(x)] += x

    wet_buf = np.zeros_like(out)
    for delay_sec, amp in taps:
        d = int(delay_sec * sr)
        wet_buf[d : d + len(x)] += x * amp

    wet_buf = fft_band_filter(wet_buf, sr=sr, low_cut=120.0, high_cut=high_cut, order=1.8)
    out += wet_buf * wet
    return out


def apply_fade_edges(
    x: np.ndarray,
    sr: int = SAMPLE_RATE,
    fade_in_ms: float = 4.0,
    fade_out_ms: float = 45.0,
) -> np.ndarray:
    """クリックノイズを防ぐ滑らかなコサイン・フェードイン／アウト。"""
    y = x.copy()
    fi = min(int(sr * fade_in_ms / 1000.0), len(y) // 4)
    fo = min(int(sr * fade_out_ms / 1000.0), len(y) // 2)
    if fi > 1:
        win = 0.5 * (1.0 - np.cos(np.pi * np.linspace(0.0, 1.0, fi)))
        y[:fi] *= win
    if fo > 1:
        win = 0.5 * (1.0 + np.cos(np.pi * np.linspace(0.0, 1.0, fo)))
        y[-fo:] *= win
    return y


def normalize_quiet(
    x: np.ndarray,
    target_peak_db: float = TARGET_PEAK_DB,
    target_rms_db: float = TARGET_RMS_DB,
) -> np.ndarray:
    """他SEより控えめなピーク・RMSへ安全に正規化する。"""
    y = x - np.mean(x)
    peak = float(np.max(np.abs(y)))
    rms = float(np.sqrt(np.mean(y * y)))
    if peak < 1e-12 or rms < 1e-12:
        return y

    # RMS基準とPeak基準のうち、より控えめ（小さい）ゲインを採用して過剰な音圧を防ぐ
    gain_rms = db_to_linear(target_rms_db) / rms
    gain_peak = db_to_linear(target_peak_db) / peak
    gain = min(gain_rms, gain_peak)
    return y * gain


def gen_01_water_drop() -> np.ndarray:
    """01: 静かな水滴（露の雫・水琴窟風の丸く澄んだ一滴）。"""
    sr = SAMPLE_RATE
    dur = 0.30
    t = np.arange(int(sr * dur), dtype=np.float64) / sr

    # 1. 水面へのごく柔らかな着水インパルス（低域の丸い気配）
    impact_env = np.exp(-t / 0.006) * (1.0 - np.exp(-t / 0.0015))
    impact = np.sin(2.0 * np.pi * 240.0 * t) * impact_env * 0.22

    # 2. 気泡共鳴（Minnaertモデル風：低い方から高い方へ滑らかにピッチ上昇）
    t_bubble = np.maximum(t - 0.004, 0.0)
    f_start = 480.0
    f_end = 980.0
    tau_pitch = 0.042
    # 周波数 f(t) = f_end - (f_end - f_start) * exp(-t / tau_pitch) の厳密積分（位相）
    phase = 2.0 * np.pi * (
        f_end * t_bubble
        - (f_end - f_start) * tau_pitch * (1.0 - np.exp(-t_bubble / tau_pitch))
    )
    bubble_attack = 1.0 - np.exp(-t_bubble / 0.005)
    bubble_decay = np.exp(-t_bubble / 0.052)
    bubble = (
        np.sin(phase) * 0.88
        + np.sin(phase * 1.995 + 0.4) * 0.09 * np.exp(-t_bubble / 0.025)
    ) * bubble_attack * bubble_decay
    bubble[t < 0.004] = 0.0

    # 3. 遠く水面に広がる淡い余韻（低めの落ち着いた倍音）
    ripple_t = np.maximum(t - 0.012, 0.0)
    ripple = (
        np.sin(2.0 * np.pi * 520.0 * ripple_t) * 0.14 * np.exp(-ripple_t / 0.11)
        + np.sin(2.0 * np.pi * 780.0 * ripple_t) * 0.07 * np.exp(-ripple_t / 0.085)
    ) * (1.0 - np.exp(-ripple_t / 0.018))
    ripple[t < 0.012] = 0.0

    dry = impact + bubble + ripple
    wet = apply_soft_room_reverb(dry, sr=sr, wet=0.28, high_cut=1900.0)
    # 先頭・末尾を整える（約0.44秒）
    wet = wet[: int(sr * 0.44)]
    wet = fft_band_filter(wet, sr=sr, low_cut=110.0, high_cut=2600.0, order=2.0)
    wet = apply_fade_edges(wet, sr=sr, fade_in_ms=4.0, fade_out_ms=65.0)
    return normalize_quiet(wet, target_peak_db=-17.0, target_rms_db=-32.0)


def gen_02_bamboo_tap() -> np.ndarray:
    """02: 丸みのある竹の音（静かなししおどし・中空竹筒の温かな「ことん」）。"""
    sr = SAMPLE_RATE
    rng = np.random.default_rng(202604)
    dur = 0.22
    t = np.arange(int(sr * dur), dtype=np.float64) / sr

    # 1. 竹筒の中空共鳴モード（低めで丸く、高次ほど速く減衰）
    modes = [
        (315.0, 1.00, 0.048, 0.0035),
        (548.0, 0.42, 0.030, 0.0030),
        (865.0, 0.18, 0.018, 0.0025),
        (1240.0, 0.06, 0.010, 0.0020),
    ]
    body = np.zeros_like(t)
    for freq, amp, decay, atk in modes:
        # 打撃直後にわずかにピッチが下がる木質の落ち着き
        f_inst = freq * (1.0 + 0.018 * np.exp(-t / 0.008))
        phase = 2.0 * np.pi * np.cumsum(f_inst) / sr
        env = (1.0 - np.exp(-t / atk)) * np.exp(-t / decay)
        body += np.sin(phase) * amp * env

    # 2. 柔らかな木質接触の気配（帯域を狭く抑えた短いノイズ）
    raw_noise = rng.standard_normal(len(t))
    wood_touch = fft_band_filter(raw_noise, sr=sr, low_cut=260.0, high_cut=1100.0, order=2.5)
    touch_env = (1.0 - np.exp(-t / 0.002)) * np.exp(-t / 0.0065)
    wood_touch = wood_touch * touch_env * 0.28

    dry = body + wood_touch
    wet = apply_soft_room_reverb(dry, sr=sr, wet=0.22, high_cut=1600.0)
    wet = wet[: int(sr * 0.34)]
    wet = fft_band_filter(wet, sr=sr, low_cut=90.0, high_cut=2100.0, order=2.0)
    wet = apply_fade_edges(wet, sr=sr, fade_in_ms=3.5, fade_out_ms=55.0)
    return normalize_quiet(wet, target_peak_db=-17.0, target_rms_db=-31.5)


def gen_03_koto_harmonic() -> np.ndarray:
    """03: ごく淡い琴のハーモニクス（調性を主張しすぎず、ふっと溶ける倍音の余韻）。"""
    sr = SAMPLE_RATE
    dur = 0.56
    t = np.arange(int(sr * dur), dtype=np.float64) / sr

    # 柔らかいアタック（爪弾きの硬さを抜き、倍音がふわっと立ち上がる）
    atk = 1.0 - np.exp(-t / 0.016)
    # 陰音階・平調子・どの和風BGMとも馴染みやすい淡い五度・オクターブの倍音構成
    partials = [
        (392.0, 0.72, 0.175),   # 基音（G4付近・丸み）
        (587.3, 0.38, 0.145),   # 完全五度上の淡い共鳴（D5付近）
        (784.0, 0.20, 0.105),   # 1オクターブ上
        (1174.7, 0.06, 0.060),  # 極めて淡い煌めき
    ]
    tone = np.zeros_like(t)
    for i, (freq, amp, decay) in enumerate(partials):
        # ごく微かな揺らぎ（自然な弦の振動感）
        vib = 1.0 + 0.0012 * np.sin(2.0 * np.pi * (3.2 + i * 0.4) * t)
        phase = 2.0 * np.pi * np.cumsum(freq * vib) / sr
        tone += np.sin(phase) * amp * atk * np.exp(-t / decay)

    wet = apply_soft_room_reverb(tone, sr=sr, wet=0.30, high_cut=1800.0)
    wet = wet[: int(sr * 0.68)]
    wet = fft_band_filter(wet, sr=sr, low_cut=120.0, high_cut=2200.0, order=2.0)
    wet = apply_fade_edges(wet, sr=sr, fade_in_ms=10.0, fade_out_ms=110.0)
    return normalize_quiet(wet, target_peak_db=-17.5, target_rms_db=-31.0)


def gen_04_bamboo_water_blend() -> np.ndarray:
    """04: 和庭の静寂（柔らかな竹の気配＋遠い水滴の余韻）。"""
    sr = SAMPLE_RATE
    rng = np.random.default_rng(202609)
    dur = 0.38
    t = np.arange(int(sr * dur), dtype=np.float64) / sr

    # 前半：ごく静かな低めの竹の気配
    bamboo = (
        np.sin(2.0 * np.pi * 295.0 * t) * 0.75 * np.exp(-t / 0.038)
        + np.sin(2.0 * np.pi * 510.0 * t) * 0.25 * np.exp(-t / 0.022)
    ) * (1.0 - np.exp(-t / 0.004))

    raw_noise = rng.standard_normal(len(t))
    soft_touch = fft_band_filter(raw_noise, sr=sr, low_cut=240.0, high_cut=950.0, order=2.2)
    soft_touch *= (1.0 - np.exp(-t / 0.002)) * np.exp(-t / 0.0055) * 0.16

    # 後半（約52ms後）：遠くに落ちる小さな水滴の余韻
    delay = 0.052
    td = np.maximum(t - delay, 0.0)
    f0, f1, tau = 590.0, 1060.0, 0.036
    phase = 2.0 * np.pi * (f1 * td - (f1 - f0) * tau * (1.0 - np.exp(-td / tau)))
    drop = np.sin(phase) * 0.52 * (1.0 - np.exp(-td / 0.005)) * np.exp(-td / 0.055)
    drop[t < delay] = 0.0

    dry = bamboo + soft_touch + drop
    wet = apply_soft_room_reverb(dry, sr=sr, wet=0.28, high_cut=1800.0)
    wet = wet[: int(sr * 0.50)]
    wet = fft_band_filter(wet, sr=sr, low_cut=100.0, high_cut=2400.0, order=2.0)
    wet = apply_fade_edges(wet, sr=sr, fade_in_ms=4.0, fade_out_ms=80.0)
    return normalize_quiet(wet, target_peak_db=-17.0, target_rms_db=-32.0)


CANDIDATES: Dict[str, Tuple[str, Callable[[], np.ndarray]]] = {
    "01_water_drop": ("静かな水滴（露の雫・水琴窟風）", gen_01_water_drop),
    "02_bamboo_tap": ("丸みのある竹の音（静かなししおどし）", gen_02_bamboo_tap),
    "03_koto_harmonic": ("ごく淡い琴のハーモニクス（倍音の余韻）", gen_03_koto_harmonic),
    "04_bamboo_water_blend": ("和庭の静寂（柔らかな竹＋遠い水滴）", gen_04_bamboo_water_blend),
}


def save_wav_16bit(path: Path, samples: np.ndarray, sr: int = SAMPLE_RATE) -> None:
    path.parent.mkdir(parents=True, exist_ok=True)
    clipped = np.clip(samples, -1.0, 1.0)
    pcm = np.round(clipped * 32767.0).astype("<i2")
    with wave.open(str(path), "wb") as wf:
        wf.setnchannels(1)
        wf.setsampwidth(2)
        wf.setframerate(sr)
        wf.writeframes(pcm.tobytes())


def inspect_samples(name: str, samples: np.ndarray, sr: int = SAMPLE_RATE) -> str:
    dur = len(samples) / sr
    peak = float(np.max(np.abs(samples)))
    rms = float(np.sqrt(np.mean(samples * samples)))
    spec = np.abs(np.fft.rfft(samples)) ** 2
    freqs = np.fft.rfftfreq(len(samples), 1.0 / sr)
    tot = float(np.sum(spec)) + 1e-12
    low_pct = 100.0 * float(np.sum(spec[freqs < 1000.0])) / tot
    mid_pct = 100.0 * float(np.sum(spec[(freqs >= 1000.0) & (freqs < 3000.0)])) / tot
    hi_pct = 100.0 * float(np.sum(spec[freqs >= 3000.0])) / tot
    edge_start = float(np.max(np.abs(samples[:8])))
    edge_end = float(np.max(np.abs(samples[-8:])))
    return (
        f"{name:22s} | dur={dur:.2f}s | peak={linear_to_db(peak):5.1f}dB | "
        f"rms={linear_to_db(rms):5.1f}dB | <1k:{low_pct:4.1f}% 1-3k:{mid_pct:4.1f}% >3k:{hi_pct:4.1f}% | "
        f"edge=({edge_start:.4f}, {edge_end:.4f})"
    )


def main() -> None:
    parser = argparse.ArgumentParser(description="詩の切り替えSE（sfx_page_turn.wav）生成ツール")
    parser.add_argument(
        "--preview-dir",
        type=Path,
        help="4系統の試聴サンプルを出力するディレクトリ",
    )
    parser.add_argument(
        "--install",
        choices=list(CANDIDATES.keys()),
        help="指定した候補を assets/audio/sfx_page_turn.wav へ書き出す",
    )
    parser.add_argument(
        "--out",
        type=Path,
        default=Path("assets/audio/sfx_page_turn.wav"),
        help="--install 時の出力先パス（既定: assets/audio/sfx_page_turn.wav）",
    )
    args = parser.parse_args()

    if not args.preview_dir and not args.install:
        parser.error("--preview-dir または --install のいずれかを指定してください。")

    if args.preview_dir:
        args.preview_dir.mkdir(parents=True, exist_ok=True)
        for key, (label, fn) in CANDIDATES.items():
            samples = fn()
            out_path = args.preview_dir / f"{key}.wav"
            save_wav_16bit(out_path, samples)
            print(inspect_samples(key, samples))
            print(f"  -> {out_path} ({label})")

    if args.install:
        label, fn = CANDIDATES[args.install]
        samples = fn()
        save_wav_16bit(args.out, samples)
        print(f"Installed: {args.install} ({label})")
        print(inspect_samples(args.install, samples))
        print(f"  -> {os.path.abspath(args.out)}")


if __name__ == "__main__":
    main()
