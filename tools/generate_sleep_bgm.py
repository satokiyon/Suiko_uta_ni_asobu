#!/usr/bin/env python3
"""「酔虎、歌に遊ぶ」用 眠れる静かな和風アンビエントBGM（厳選8曲・各90秒）生成スクリプト。

仕様:
  - 44,100 Hz / ステレオ / OGG Vorbis (libvorbis -q:a 4)
  - 長さ: 各 90.0 秒
  - 音量: 定常部 RMS 約 -26.5 dB / Peak -13.0 dB 以下（朗読を邪魔せず眠れる静けさ）
  - ループ配慮: 冒頭 0.2s 無音 + 4.0s コサインフェードイン / 末尾 5.0s コサインフェードアウト + 0.5s 無音

使い方:
  python tools/generate_sleep_bgm.py
"""

from __future__ import annotations

import math
import subprocess
from dataclasses import dataclass
from pathlib import Path
from typing import Callable, List, Tuple

import numpy as np

SAMPLE_RATE = 44100
DURATION_SEC = 90.0
NUM_SAMPLES = int(SAMPLE_RATE * DURATION_SEC)

LEAD_SILENCE_SEC = 0.2
FADE_IN_SEC = 4.0
FADE_OUT_SEC = 5.0
TAIL_SILENCE_SEC = 0.5

TARGET_BODY_RMS_DB = -26.5
MAX_PEAK_DB = -13.0


def db_to_lin(db: float) -> float:
    return 10.0 ** (db / 20.0)


def lin_to_db(val: float) -> float:
    return 20.0 * math.log10(max(val, 1e-12))


def fft_filter_mono(
    x: np.ndarray,
    low_cut: float | None = None,
    high_cut: float | None = None,
    order: float = 2.0,
) -> np.ndarray:
    """float32 向け高速FFTバンドフィルタ。"""
    n = len(x)
    spec = np.fft.rfft(x)
    freqs = np.fft.rfftfreq(n, 1.0 / SAMPLE_RATE).astype(np.float32)
    gain = np.ones_like(freqs, dtype=np.float32)
    if high_cut is not None and high_cut > 0.0:
        gain /= np.sqrt(1.0 + (freqs / np.float32(high_cut)) ** (2.0 * order))
    if low_cut is not None and low_cut > 0.0:
        safe_f = np.maximum(freqs, np.float32(1e-3))
        hp = 1.0 / np.sqrt(1.0 + (np.float32(low_cut) / safe_f) ** (2.0 * order))
        hp[0] = 0.0
        gain *= hp
    return np.fft.irfft(spec * gain, n=n).astype(np.float32)


def fft_filter_stereo(
    st: np.ndarray,
    low_cut: float | None = None,
    high_cut: float | None = None,
    order: float = 2.0,
) -> np.ndarray:
    out = np.empty_like(st, dtype=np.float32)
    out[:, 0] = fft_filter_mono(st[:, 0], low_cut=low_cut, high_cut=high_cut, order=order)
    out[:, 1] = fft_filter_mono(st[:, 1], low_cut=low_cut, high_cut=high_cut, order=order)
    return out


def make_colored_noise(rng: np.random.Generator, n: int, slope: float = 1.2) -> np.ndarray:
    """1/f^slope の滑らかなカラーノイズ（slope=1.0: ピンク、1.5〜2.0: ブラウン寄り）。"""
    white = rng.standard_normal(n).astype(np.float32)
    spec = np.fft.rfft(white)
    freqs = np.fft.rfftfreq(n, 1.0 / SAMPLE_RATE).astype(np.float32)
    scale = 1.0 / np.maximum(freqs, np.float32(18.0)) ** np.float32(slope * 0.5)
    scale[0] = 0.0
    y = np.fft.irfft(spec * scale, n=n).astype(np.float32)
    std = float(np.std(y))
    return y / std if std > 1e-8 else y


def apply_ambient_reverb(
    st: np.ndarray,
    wet: float = 0.48,
    high_cut: float = 1400.0,
    seed: int = 100,
) -> np.ndarray:
    """深い夜の和室・庭の広がりを作るマルチタップ拡散リバーブ。"""
    rng = np.random.default_rng(seed)
    n = st.shape[0]
    wet_buf = np.zeros_like(st, dtype=np.float32)

    # 左右非対称の20タップで金属的なコムフィルタ感を避ける
    delays_l = np.linspace(0.047, 1.65, 20) + rng.uniform(-0.012, 0.012, 20)
    delays_r = np.linspace(0.059, 1.78, 20) + rng.uniform(-0.012, 0.012, 20)

    for i in range(20):
        decay = float(0.46 * math.exp(-i * 0.145))
        dl = max(1, int(delays_l[i] * SAMPLE_RATE))
        dr = max(1, int(delays_r[i] * SAMPLE_RATE))
        sign = 1.0 if (i % 2 == 0) else -1.0
        # クロスフィードで自然なステレオ拡散
        wet_buf[dl:, 0] += (st[: n - dl, 0] * 0.72 + st[: n - dl, 1] * 0.28) * (decay * sign)
        wet_buf[dr:, 1] += (st[: n - dr, 1] * 0.72 + st[: n - dr, 0] * 0.28) * (decay * -sign)

    wet_buf = fft_filter_stereo(wet_buf, low_cut=85.0, high_cut=high_cut, order=1.8)
    return st * np.float32(1.0 - wet * 0.35) + wet_buf * np.float32(wet)


def build_warm_drone(
    root_hz: float,
    rng: np.random.Generator,
    level: float = 0.45,
    high_cut: float = 680.0,
) -> np.ndarray:
    """呼吸のリズム（10〜18秒周期）で揺らぐ温かいステレオ・ディープドローン。"""
    t = (np.arange(NUM_SAMPLES, dtype=np.float32) / np.float32(SAMPLE_RATE))
    st = np.zeros((NUM_SAMPLES, 2), dtype=np.float32)

    # 基音、完全五度、1オクターブ上（すべて低域の丸い倍音のみ）
    voices = [
        (root_hz, 0.55, 0.071),
        (root_hz * 1.498, 0.30, 0.053),
        (root_hz * 2.0, 0.16, 0.089),
    ]
    for freq, amp, lfo_hz in voices:
        detune = float(rng.uniform(0.0012, 0.0024))
        ph_l = float(rng.uniform(0.0, 2.0 * math.pi))
        ph_r = float(rng.uniform(0.0, 2.0 * math.pi))
        lfo_ph_l = float(rng.uniform(0.0, 2.0 * math.pi))
        lfo_ph_r = lfo_ph_l + 1.35

        # 呼吸のようにゆっくり膨らみ引くエンベロープ
        env_l = np.float32(0.68) + np.float32(0.32) * np.sin(
            np.float32(2.0 * math.pi * lfo_hz) * t + np.float32(lfo_ph_l)
        )
        env_r = np.float32(0.68) + np.float32(0.32) * np.sin(
            np.float32(2.0 * math.pi * lfo_hz * 0.93) * t + np.float32(lfo_ph_r)
        )
        wave_l = np.sin(np.float32(2.0 * math.pi * freq * (1.0 - detune)) * t + np.float32(ph_l))
        wave_r = np.sin(np.float32(2.0 * math.pi * freq * (1.0 + detune)) * t + np.float32(ph_r))
        st[:, 0] += wave_l * env_l * np.float32(amp)
        st[:, 1] += wave_r * env_r * np.float32(amp)

    st = fft_filter_stereo(st, low_cut=48.0, high_cut=high_cut, order=2.0)
    return st * np.float32(level)


def add_soft_koto_note(
    buf: np.ndarray,
    start_sec: float,
    freq: float,
    amp: float,
    pan: float,
    decay_sec: float = 3.8,
) -> None:
    """硬いアタックを抜いた、遠く夜に溶ける柔らかい琴の一音。"""
    dur = min(decay_sec * 3.2, 9.0)
    idx0 = int(start_sec * SAMPLE_RATE)
    n = min(int(dur * SAMPLE_RATE), buf.shape[0] - idx0)
    if n <= 16:
        return
    t = np.arange(n, dtype=np.float32) / np.float32(SAMPLE_RATE)
    # 柔らかな立ち上がり（32ms）＋穏やかな減衰
    atk = 1.0 - np.exp(-t / np.float32(0.032))
    sig = (
        np.sin(np.float32(2.0 * math.pi * freq) * t) * np.float32(0.80) * np.exp(-t / np.float32(decay_sec))
        + np.sin(np.float32(2.0 * math.pi * freq * 2.001) * t + np.float32(0.4))
        * np.float32(0.16)
        * np.exp(-t / np.float32(decay_sec * 0.45))
        + np.sin(np.float32(2.0 * math.pi * freq * 2.998) * t + np.float32(1.1))
        * np.float32(0.04)
        * np.exp(-t / np.float32(decay_sec * 0.22))
    ) * atk
    # 末尾クリック防止
    fo = min(int(0.35 * SAMPLE_RATE), n // 3)
    sig[-fo:] *= 0.5 * (1.0 + np.cos(np.linspace(0.0, math.pi, fo, dtype=np.float32)))

    gl = math.sqrt(0.5 * (1.0 - pan)) * amp
    gr = math.sqrt(0.5 * (1.0 + pan)) * amp
    buf[idx0 : idx0 + n, 0] += sig * np.float32(gl)
    buf[idx0 : idx0 + n, 1] += sig * np.float32(gr)


def add_soft_biwa_note(
    buf: np.ndarray,
    start_sec: float,
    freq: float,
    amp: float,
    pan: float,
) -> None:
    """角を落とした温かく深い琵琶の遠い一音。"""
    dur = 7.5
    idx0 = int(start_sec * SAMPLE_RATE)
    n = min(int(dur * SAMPLE_RATE), buf.shape[0] - idx0)
    if n <= 16:
        return
    t = np.arange(n, dtype=np.float32) / np.float32(SAMPLE_RATE)
    atk = 1.0 - np.exp(-t / np.float32(0.022))
    # わずかなピッチ沈み込みで和の弦のニュアンス
    f_inst = np.float32(freq) * (np.float32(1.0) + np.float32(0.008) * np.exp(-t / np.float32(0.06)))
    ph = np.float32(2.0 * math.pi) * np.cumsum(f_inst) / np.float32(SAMPLE_RATE)
    sig = (
        np.sin(ph) * np.float32(0.76) * np.exp(-t / np.float32(2.8))
        + np.sin(ph * np.float32(2.0)) * np.float32(0.18) * np.exp(-t / np.float32(1.4))
        + np.sin(ph * np.float32(3.01)) * np.float32(0.06) * np.exp(-t / np.float32(0.65))
    ) * atk
    fo = min(int(0.35 * SAMPLE_RATE), n // 3)
    sig[-fo:] *= 0.5 * (1.0 + np.cos(np.linspace(0.0, math.pi, fo, dtype=np.float32)))

    gl = math.sqrt(0.5 * (1.0 - pan)) * amp
    gr = math.sqrt(0.5 * (1.0 + pan)) * amp
    buf[idx0 : idx0 + n, 0] += sig * np.float32(gl)
    buf[idx0 : idx0 + n, 1] += sig * np.float32(gr)


def add_flute_long_tone(
    buf: np.ndarray,
    start_sec: float,
    dur_sec: float,
    freq: float,
    amp: float,
    pan: float,
    rng: np.random.Generator,
    breathiness: float = 0.05,
) -> None:
    """尺八・横笛のごく静かで息づかいのあるロングトーン。"""
    idx0 = int(start_sec * SAMPLE_RATE)
    n = min(int(dur_sec * SAMPLE_RATE), buf.shape[0] - idx0)
    if n <= 64:
        return
    t = np.arange(n, dtype=np.float32) / np.float32(SAMPLE_RATE)
    # ゆっくり立ち上がり、ゆっくり消える鐘型の呼吸エンベロープ
    env = np.sin(np.pi * t / np.float32(dur_sec)) ** np.float32(1.45)
    vib = np.float32(1.0) + np.float32(0.0038) * np.sin(np.float32(2.0 * math.pi * 3.6) * t) * env
    # 冒頭にほんのわずかなしゃくり（和の笛の息遣い）
    glide = np.float32(1.0) - np.float32(0.015) * np.exp(-t / np.float32(0.35))
    ph = np.float32(2.0 * math.pi) * np.cumsum(np.float32(freq) * vib * glide) / np.float32(SAMPLE_RATE)

    tone = (
        np.sin(ph) * np.float32(0.84)
        + np.sin(ph * np.float32(2.0)) * np.float32(0.12)
        + np.sin(ph * np.float32(3.0)) * np.float32(0.03)
    )
    # 微かな息の気配（帯域制限ノイズ）
    breath = make_colored_noise(rng, n, slope=0.8)
    breath = fft_filter_mono(breath, low_cut=max(180.0, freq * 0.65), high_cut=min(2000.0, freq * 2.6), order=2.0)
    sig = (tone + breath * np.float32(breathiness)) * env

    gl = math.sqrt(0.5 * (1.0 - pan)) * amp
    gr = math.sqrt(0.5 * (1.0 + pan)) * amp
    buf[idx0 : idx0 + n, 0] += sig * np.float32(gl)
    buf[idx0 : idx0 + n, 1] += sig * np.float32(gr)


def add_temple_bell(
    buf: np.ndarray,
    start_sec: float,
    base_hz: float,
    amp: float,
    pan: float,
) -> None:
    """遠く古寺からかすかに届く丸い梵鐘の長い余韻。"""
    dur = 16.0
    idx0 = int(start_sec * SAMPLE_RATE)
    n = min(int(dur * SAMPLE_RATE), buf.shape[0] - idx0)
    if n <= 64:
        return
    t = np.arange(n, dtype=np.float32) / np.float32(SAMPLE_RATE)
    atk = 1.0 - np.exp(-t / np.float32(0.09))
    # 梵鐘特有の緩やかなうなり（約0.35Hz）＋丸い非整数倍音
    beat = np.float32(0.82) + np.float32(0.18) * np.cos(np.float32(2.0 * math.pi * 0.35) * t)
    sig = (
        np.sin(np.float32(2.0 * math.pi * base_hz) * t) * np.float32(0.75) * np.exp(-t / np.float32(6.5)) * beat
        + np.sin(np.float32(2.0 * math.pi * base_hz * 2.004) * t) * np.float32(0.20) * np.exp(-t / np.float32(4.2))
        + np.sin(np.float32(2.0 * math.pi * base_hz * 2.756) * t) * np.float32(0.08) * np.exp(-t / np.float32(2.4))
    ) * atk
    fo = min(int(1.2 * SAMPLE_RATE), n // 3)
    sig[-fo:] *= 0.5 * (1.0 + np.cos(np.linspace(0.0, math.pi, fo, dtype=np.float32)))

    gl = math.sqrt(0.5 * (1.0 - pan)) * amp
    gr = math.sqrt(0.5 * (1.0 + pan)) * amp
    buf[idx0 : idx0 + n, 0] += sig * np.float32(gl)
    buf[idx0 : idx0 + n, 1] += sig * np.float32(gr)


def add_water_drop(
    buf: np.ndarray,
    start_sec: float,
    f0: float,
    f1: float,
    amp: float,
    pan: float,
) -> None:
    """水琴窟のように丸く遠く響く一滴。"""
    dur = 1.1
    idx0 = int(start_sec * SAMPLE_RATE)
    n = min(int(dur * SAMPLE_RATE), buf.shape[0] - idx0)
    if n <= 32:
        return
    t = np.arange(n, dtype=np.float32) / np.float32(SAMPLE_RATE)
    tau = np.float32(0.048)
    ph = np.float32(2.0 * math.pi) * (
        np.float32(f1) * t - np.float32(f1 - f0) * tau * (np.float32(1.0) - np.exp(-t / tau))
    )
    env = (np.float32(1.0) - np.exp(-t / np.float32(0.008))) * np.exp(-t / np.float32(0.18))
    sig = np.sin(ph) * env

    gl = math.sqrt(0.5 * (1.0 - pan)) * amp
    gr = math.sqrt(0.5 * (1.0 + pan)) * amp
    buf[idx0 : idx0 + n, 0] += sig * np.float32(gl)
    buf[idx0 : idx0 + n, 1] += sig * np.float32(gr)


def add_distant_chime(
    buf: np.ndarray,
    start_sec: float,
    freq: float,
    amp: float,
    pan: float,
) -> None:
    """高域を抑えた、遠くの風鈴・雪の結晶のような淡い倍音。"""
    dur = 5.5
    idx0 = int(start_sec * SAMPLE_RATE)
    n = min(int(dur * SAMPLE_RATE), buf.shape[0] - idx0)
    if n <= 32:
        return
    t = np.arange(n, dtype=np.float32) / np.float32(SAMPLE_RATE)
    atk = np.float32(1.0) - np.exp(-t / np.float32(0.045))
    sig = (
        np.sin(np.float32(2.0 * math.pi * freq) * t) * np.float32(0.82) * np.exp(-t / np.float32(2.2))
        + np.sin(np.float32(2.0 * math.pi * freq * 2.002) * t) * np.float32(0.14) * np.exp(-t / np.float32(1.2))
    ) * atk
    fo = min(int(0.4 * SAMPLE_RATE), n // 3)
    sig[-fo:] *= 0.5 * (1.0 + np.cos(np.linspace(0.0, math.pi, fo, dtype=np.float32)))

    gl = math.sqrt(0.5 * (1.0 - pan)) * amp
    gr = math.sqrt(0.5 * (1.0 + pan)) * amp
    buf[idx0 : idx0 + n, 0] += sig * np.float32(gl)
    buf[idx0 : idx0 + n, 1] += sig * np.float32(gr)


def build_soft_rain(rng: np.random.Generator, level: float = 0.24, high_cut: float = 1750.0) -> np.ndarray:
    """耳障りな高域を落とした、眠りを誘う穏やかな夜雨・春雨。"""
    t = np.arange(NUM_SAMPLES, dtype=np.float32) / np.float32(SAMPLE_RATE)
    nl = make_colored_noise(rng, NUM_SAMPLES, slope=1.15)
    nr = make_colored_noise(rng, NUM_SAMPLES, slope=1.15)
    # ゆっくりした雨脚の強弱
    mod_l = np.float32(0.84) + np.float32(0.16) * np.sin(np.float32(2.0 * math.pi * 0.055) * t + np.float32(0.3))
    mod_r = np.float32(0.84) + np.float32(0.16) * np.sin(np.float32(2.0 * math.pi * 0.047) * t + np.float32(1.9))
    st = np.stack([nl * mod_l, nr * mod_r], axis=1)
    st = fft_filter_stereo(st, low_cut=170.0, high_cut=high_cut, order=2.0)
    return st * np.float32(level)


def build_soft_wind(rng: np.random.Generator, level: float = 0.22, high_cut: float = 520.0) -> np.ndarray:
    """夜の風・山霧のような深く柔らかな空気の流れ。"""
    t = np.arange(NUM_SAMPLES, dtype=np.float32) / np.float32(SAMPLE_RATE)
    nl = make_colored_noise(rng, NUM_SAMPLES, slope=1.75)
    nr = make_colored_noise(rng, NUM_SAMPLES, slope=1.75)
    sw_l = np.float32(0.62) + np.float32(0.38) * np.sin(np.float32(2.0 * math.pi * 0.068) * t + np.float32(0.7))
    sw_r = np.float32(0.62) + np.float32(0.38) * np.sin(np.float32(2.0 * math.pi * 0.059) * t + np.float32(2.4))
    st = np.stack([nl * sw_l, nr * sw_r], axis=1)
    st = fft_filter_stereo(st, low_cut=70.0, high_cut=high_cut, order=2.2)
    return st * np.float32(level)


def build_soft_stream(rng: np.random.Generator, level: float = 0.24) -> np.ndarray:
    """穏やかな夜のせせらぎ（低域の丸い流れ＋ごく柔らかな水面の揺らぎ）。"""
    t = np.arange(NUM_SAMPLES, dtype=np.float32) / np.float32(SAMPLE_RATE)
    base_l = make_colored_noise(rng, NUM_SAMPLES, slope=1.35)
    base_r = make_colored_noise(rng, NUM_SAMPLES, slope=1.35)
    mod_l = (
        np.float32(0.78)
        + np.float32(0.14) * np.sin(np.float32(2.0 * math.pi * 0.17) * t)
        + np.float32(0.08) * np.sin(np.float32(2.0 * math.pi * 0.41) * t + np.float32(1.1))
    )
    mod_r = (
        np.float32(0.78)
        + np.float32(0.14) * np.sin(np.float32(2.0 * math.pi * 0.15) * t + np.float32(1.6))
        + np.float32(0.08) * np.sin(np.float32(2.0 * math.pi * 0.37) * t + np.float32(2.8))
    )
    st = np.stack([base_l * mod_l, base_r * mod_r], axis=1)
    st = fft_filter_stereo(st, low_cut=150.0, high_cut=1250.0, order=2.0)
    return st * np.float32(level)


def build_night_waves(rng: np.random.Generator, level: float = 0.28) -> np.ndarray:
    """約12秒の呼吸周期でゆっくり寄せて返す夜の波音。"""
    t = np.arange(NUM_SAMPLES, dtype=np.float32) / np.float32(SAMPLE_RATE)
    # 深い底波 + 柔らかな白波の2層をゆっくりした周期でブレンド
    deep_l = fft_filter_mono(make_colored_noise(rng, NUM_SAMPLES, slope=1.8), low_cut=55.0, high_cut=360.0, order=2.0)
    deep_r = fft_filter_mono(make_colored_noise(rng, NUM_SAMPLES, slope=1.8), low_cut=55.0, high_cut=360.0, order=2.0)
    foam_l = fft_filter_mono(make_colored_noise(rng, NUM_SAMPLES, slope=1.15), low_cut=180.0, high_cut=1100.0, order=2.0)
    foam_r = fft_filter_mono(make_colored_noise(rng, NUM_SAMPLES, slope=1.15), low_cut=180.0, high_cut=1100.0, order=2.0)

    # 12.2秒周期のゆったりしたうねり（左右にわずかな位相差）
    cyc_l = (np.float32(0.5) - np.float32(0.5) * np.cos(np.float32(2.0 * math.pi / 12.2) * t)) ** np.float32(1.8)
    cyc_r = (np.float32(0.5) - np.float32(0.5) * np.cos(np.float32(2.0 * math.pi / 12.2) * (t - np.float32(0.55)))) ** np.float32(1.8)

    l = deep_l * (np.float32(0.55) + np.float32(0.45) * cyc_l) + foam_l * (np.float32(0.12) + np.float32(0.55) * cyc_l)
    r = deep_r * (np.float32(0.55) + np.float32(0.45) * cyc_r) + foam_r * (np.float32(0.12) + np.float32(0.55) * cyc_r)
    return np.stack([l, r], axis=1).astype(np.float32) * np.float32(level)


def finalize_sleep_track(st: np.ndarray) -> np.ndarray:
    """朗読共存EQ、定常RMS統一、ピーク保護、ループ向けフェードイン／アウトを適用。"""
    # 1. DC除去 + 聴き疲れする超高域と超低域の整理
    st = st - np.mean(st, axis=0, keepdims=True)
    st = fft_filter_stereo(st, low_cut=42.0, high_cut=2900.0, order=2.0)

    # 2. 定常区間（10s〜80s）のRMSを TARGET_BODY_RMS_DB へ統一
    i0 = int(10.0 * SAMPLE_RATE)
    i1 = int(80.0 * SAMPLE_RATE)
    body_rms = float(np.sqrt(np.mean(st[i0:i1] ** 2)))
    if body_rms > 1e-8:
        gain = db_to_lin(TARGET_BODY_RMS_DB) / body_rms
        st = st * np.float32(gain)

    # 3. 突発ピークを穏やかに抑える（MAX_PEAK_DB 以下を保証）
    peak = float(np.max(np.abs(st)))
    max_lin = db_to_lin(MAX_PEAK_DB)
    if peak > max_lin:
        # ソフトな圧縮で自然な丸みを維持
        st = np.tanh(st / np.float32(max_lin)) * np.float32(max_lin)

    # 4. 冒頭無音 + 4.0秒コサインフェードイン / 末尾5.0秒コサインフェードアウト + 末尾無音
    n = st.shape[0]
    lead = int(LEAD_SILENCE_SEC * SAMPLE_RATE)
    fi = int(FADE_IN_SEC * SAMPLE_RATE)
    fo = int(FADE_OUT_SEC * SAMPLE_RATE)
    tail = int(TAIL_SILENCE_SEC * SAMPLE_RATE)

    env = np.ones(n, dtype=np.float32)
    env[:lead] = 0.0
    env[lead : lead + fi] = 0.5 * (1.0 - np.cos(np.linspace(0.0, math.pi, fi, dtype=np.float32)))
    env[n - tail - fo : n - tail] = 0.5 * (1.0 + np.cos(np.linspace(0.0, math.pi, fo, dtype=np.float32)))
    env[n - tail :] = 0.0

    st *= env[:, None]
    return st.astype(np.float32)


# ---------------------------------------------------------------------------
# 厳選8曲の個別レシピ（各90秒・すべて異なる調性・情景・音色）
# ---------------------------------------------------------------------------

def gen_bgm_01() -> np.ndarray:
    """01. 月下の琴 — 静かな月夜に遠く響く琴と柔らかな夜風（平調子 D系）"""
    rng = np.random.default_rng(101)
    drone = build_warm_drone(73.42, rng, level=0.52, high_cut=560.0)  # D2
    wind = build_soft_wind(rng, level=0.14, high_cut=460.0)
    inst = np.zeros((NUM_SAMPLES, 2), dtype=np.float32)

    # 平調子 (D, Eb, G, A, Bb, D) の低い落ち着いた音域をごく疎らに
    scale = [293.66, 311.13, 392.00, 440.00, 466.16, 587.33]
    times = [6.5, 13.0, 20.5, 27.0, 34.5, 41.0, 48.5, 55.0, 62.5, 69.5, 76.5]
    notes = [0, 2, 3, 2, 4, 3, 0, 5, 3, 2, 0]
    for tm, ni in zip(times, notes):
        add_soft_koto_note(
            inst,
            tm + float(rng.uniform(-0.4, 0.4)),
            scale[ni],
            amp=float(rng.uniform(0.24, 0.34)),
            pan=float(rng.uniform(-0.45, 0.45)),
            decay_sec=4.6,
        )
    inst = apply_ambient_reverb(inst, wet=0.56, high_cut=1350.0, seed=101)
    return finalize_sleep_track(drone + wind + inst)


def gen_bgm_02() -> np.ndarray:
    """02. 夜雨の尺八 — しとしと降る夜雨と深い息づかいの尺八（陰音階 A系）"""
    rng = np.random.default_rng(202)
    drone = build_warm_drone(82.41, rng, level=0.40, high_cut=520.0)  # E2
    rain = build_soft_rain(rng, level=0.25, high_cut=1550.0)
    inst = np.zeros((NUM_SAMPLES, 2), dtype=np.float32)

    # 陰音階 (A, Bb, D, E, F) のゆったり長い尺八の息づかい（90秒間に7フレーズ）
    phrases = [
        (8.0, 7.5, 220.00, -0.22),
        (19.0, 8.2, 293.66, 0.18),
        (31.0, 7.0, 329.63, -0.15),
        (42.5, 8.5, 293.66, 0.25),
        (55.0, 7.8, 233.08, -0.20),
        (66.5, 8.0, 220.00, 0.15),
        (76.5, 7.0, 164.81, 0.0),
    ]
    for st_s, dur_s, hz, pan in phrases:
        add_flute_long_tone(inst, st_s, dur_s, hz, amp=0.26, pan=pan, rng=rng, breathiness=0.06)
    inst = apply_ambient_reverb(inst, wet=0.58, high_cut=1250.0, seed=202)
    return finalize_sleep_track(drone + rain + inst)


def gen_bgm_03() -> np.ndarray:
    """03. 禅庭のせせらぎ — 夜のせせらぎと遠く微かな水琴窟の響き（律音階 G系）"""
    rng = np.random.default_rng(303)
    drone = build_warm_drone(65.41, rng, level=0.38, high_cut=480.0)  # C2
    stream = build_soft_stream(rng, level=0.26)
    inst = np.zeros((NUM_SAMPLES, 2), dtype=np.float32)

    # 遠い水琴窟の雫をゆったり疎らに散りばめる
    t_cur = 7.0
    while t_cur < 81.0:
        f0 = float(rng.choice([392.0, 440.0, 523.25, 587.33]))
        add_water_drop(inst, t_cur, f0 * 0.86, f0 * 1.18, amp=float(rng.uniform(0.18, 0.28)), pan=float(rng.uniform(-0.55, 0.55)))
        t_cur += float(rng.uniform(4.8, 8.8))

    # ごく淡い琴の低音ハーモニクスを数回だけ添える
    for tm, hz in [(16.0, 261.63), (38.0, 293.66), (59.0, 329.63), (74.0, 261.63)]:
        add_soft_koto_note(inst, tm, hz, amp=0.16, pan=float(rng.uniform(-0.3, 0.3)), decay_sec=5.5)

    inst = apply_ambient_reverb(inst, wet=0.62, high_cut=1450.0, seed=303)
    return finalize_sleep_track(drone + stream + inst)


def gen_bgm_04() -> np.ndarray:
    """04. 古寺の遠鐘 — 夕闇の風と遠くかすかに溶ける梵鐘の余韻"""
    rng = np.random.default_rng(404)
    drone = build_warm_drone(61.74, rng, level=0.50, high_cut=460.0)  # B1
    wind = build_soft_wind(rng, level=0.20, high_cut=440.0)
    inst = np.zeros((NUM_SAMPLES, 2), dtype=np.float32)

    # 90秒間に4回だけ、遠く古寺から梵鐘が静かに響く
    for tm, hz, pan in [(9.0, 123.47, -0.25), (30.5, 110.00, 0.22), (52.0, 123.47, -0.18), (71.5, 110.00, 0.15)]:
        add_temple_bell(inst, tm, hz, amp=0.34, pan=pan)

    inst = apply_ambient_reverb(inst, wet=0.55, high_cut=1100.0, seed=404)
    return finalize_sleep_track(drone + wind + inst)


def gen_bgm_05() -> np.ndarray:
    """05. 春雨の縁側 — 穏やかな春雨と遠く微かな琵琶の余韻"""
    rng = np.random.default_rng(505)
    drone = build_warm_drone(77.78, rng, level=0.42, high_cut=540.0)  # Eb2
    rain = build_soft_rain(rng, level=0.24, high_cut=1450.0)
    inst = np.zeros((NUM_SAMPLES, 2), dtype=np.float32)

    # 穏やかな和の五音音階（Eb, F, G, Bb, C）で疎らに丸い琵琶の単音
    scale = [155.56, 174.61, 196.00, 233.08, 261.63, 311.13]
    times = [7.5, 16.0, 24.5, 34.0, 43.0, 52.5, 61.5, 70.5, 78.0]
    idxs = [0, 3, 2, 4, 3, 1, 5, 3, 0]
    for tm, idx in zip(times, idxs):
        add_soft_biwa_note(
            inst,
            tm + float(rng.uniform(-0.3, 0.3)),
            scale[idx],
            amp=float(rng.uniform(0.24, 0.34)),
            pan=float(rng.uniform(-0.4, 0.4)),
        )
    inst = apply_ambient_reverb(inst, wet=0.55, high_cut=1250.0, seed=505)
    return finalize_sleep_track(drone + rain + inst)


def gen_bgm_06() -> np.ndarray:
    """06. 幽谷の横笛 — 深い山霧と夢うつつに漂う横笛の調べ"""
    rng = np.random.default_rng(606)
    drone = build_warm_drone(69.30, rng, level=0.48, high_cut=500.0)  # C#2
    mist = build_soft_wind(rng, level=0.18, high_cut=520.0)
    inst = np.zeros((NUM_SAMPLES, 2), dtype=np.float32)

    # 岩戸・都節寄りの幽玄なロングトーン
    phrases = [
        (7.0, 8.5, 277.18, 0.22),
        (19.5, 8.0, 329.63, -0.24),
        (32.0, 9.0, 415.30, 0.18),
        (45.5, 8.5, 369.99, -0.20),
        (58.5, 9.0, 329.63, 0.25),
        (71.5, 9.5, 277.18, -0.10),
    ]
    for st_s, dur_s, hz, pan in phrases:
        add_flute_long_tone(inst, st_s, dur_s, hz, amp=0.22, pan=pan, rng=rng, breathiness=0.045)
    inst = apply_ambient_reverb(inst, wet=0.64, high_cut=1300.0, seed=606)
    return finalize_sleep_track(drone + mist + inst)


def gen_bgm_07() -> np.ndarray:
    """07. 雪夜の灯火 — 音もなく降る雪夜と温かな和の残響"""
    rng = np.random.default_rng(707)
    drone = build_warm_drone(58.27, rng, level=0.56, high_cut=430.0)  # Bb1
    air = build_soft_wind(rng, level=0.10, high_cut=360.0)
    inst = np.zeros((NUM_SAMPLES, 2), dtype=np.float32)

    # 雪の気配のような、ごく遠く淡い丸い倍音（高域は抑えて温かく）
    scale = [349.23, 392.00, 466.16, 523.25, 587.33]
    times = [9.5, 19.0, 29.0, 39.5, 49.0, 59.5, 69.0, 77.5]
    idxs = [0, 2, 3, 2, 4, 2, 1, 0]
    for tm, idx in zip(times, idxs):
        add_distant_chime(
            inst,
            tm + float(rng.uniform(-0.5, 0.5)),
            scale[idx],
            amp=float(rng.uniform(0.18, 0.26)),
            pan=float(rng.uniform(-0.5, 0.5)),
        )
    inst = apply_ambient_reverb(inst, wet=0.66, high_cut=1200.0, seed=707)
    return finalize_sleep_track(drone + air + inst)


def gen_bgm_08() -> np.ndarray:
    """08. 月波の微睡み — 穏やかな夜の波音とまどろみの調べ"""
    rng = np.random.default_rng(808)
    drone = build_warm_drone(65.41, rng, level=0.40, high_cut=460.0)  # C2
    waves = build_night_waves(rng, level=0.30)
    inst = np.zeros((NUM_SAMPLES, 2), dtype=np.float32)

    # 波の合間にごく遠く響く鐘と柔らかい琴のハーモニクス
    for tm, hz, pan in [(14.0, 130.81, -0.30), (44.0, 146.83, 0.28), (70.0, 130.81, -0.18)]:
        add_temple_bell(inst, tm, hz, amp=0.22, pan=pan)
    for tm, hz in [(26.0, 329.63), (56.0, 392.00)]:
        add_soft_koto_note(inst, tm, hz, amp=0.18, pan=float(rng.uniform(-0.35, 0.35)), decay_sec=5.2)

    inst = apply_ambient_reverb(inst, wet=0.60, high_cut=1250.0, seed=808)
    return finalize_sleep_track(drone + waves + inst)


@dataclass(frozen=True)
class TrackSpec:
    filename: str
    name: str
    desc: str
    builder: Callable[[], np.ndarray]


TRACKS: List[TrackSpec] = [
    TrackSpec("bgm_01.ogg", "月下の琴", "静かな月夜に遠く響く琴と柔らかな夜風", gen_bgm_01),
    TrackSpec("bgm_02.ogg", "夜雨の尺八", "しとしと降る夜雨と深い息づかいの尺八", gen_bgm_02),
    TrackSpec("bgm_03.ogg", "禅庭のせせらぎ", "夜のせせらぎと遠く微かな水琴窟の響き", gen_bgm_03),
    TrackSpec("bgm_04.ogg", "古寺の遠鐘", "夕闇の風と遠くかすかに溶ける梵鐘の余韻", gen_bgm_04),
    TrackSpec("bgm_05.ogg", "春雨の縁側", "穏やかな春雨と遠く微かな琵琶の余韻", gen_bgm_05),
    TrackSpec("bgm_06.ogg", "幽谷の横笛", "深い山霧と夢うつつに漂う横笛の調べ", gen_bgm_06),
    TrackSpec("bgm_07.ogg", "雪夜の灯火", "音もなく降る雪夜と温かな和の残響", gen_bgm_07),
    TrackSpec("bgm_08.ogg", "月波の微睡み", "穏やかな夜の波音とまどろみの調べ", gen_bgm_08),
]


def encode_ogg(st: np.ndarray, out_path: Path) -> None:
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


def measure_metrics(st: np.ndarray) -> Tuple[float, float, float, float]:
    rms_all = lin_to_db(float(np.sqrt(np.mean(st ** 2))))
    peak = lin_to_db(float(np.max(np.abs(st))))
    # 冒頭0.2sと末尾0.5sの最大振幅（無音確認）
    head_max = float(np.max(np.abs(st[: int(LEAD_SILENCE_SEC * SAMPLE_RATE)])))
    tail_max = float(np.max(np.abs(st[-int(TAIL_SILENCE_SEC * SAMPLE_RATE) :])))
    return rms_all, peak, head_max, tail_max


def main() -> None:
    out_dir = Path("assets/audio")
    for spec in TRACKS:
        st = spec.builder()
        rms_db, peak_db, head_max, tail_max = measure_metrics(st)
        out_path = out_dir / spec.filename
        encode_ogg(st, out_path)
        size_kb = out_path.stat().st_size / 1024.0
        print(
            f"{spec.filename} ({spec.name}) | {DURATION_SEC:.0f}s | {size_kb:6.1f} KB | "
            f"rms={rms_db:5.1f}dB peak={peak_db:5.1f}dB | head={head_max:.5f} tail={tail_max:.5f}"
        )


if __name__ == "__main__":
    main()
