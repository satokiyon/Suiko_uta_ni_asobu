#!/usr/bin/env python3
"""
TTS 読み正規化辞書（scripts/tts_reading_normalizer.gd）の静的 Lint・
名作323首副作用チェック・AivisSpeech 実測検証スクリプト。

主なモード:
  1. --offline-lint
     AivisSpeech 未起動でも実行可能。重複キー・和歌/俳句/川柳のスペース跨ぎルール・
     テーブル間の二次置換衝突・死んだルール（どの詩にも未ヒット）を検査する。
  2. --snapshot-classic <path> / --diff-classic <path>
     poems_classic.json（323首）の正規化結果をスナップショット保存・差分比較し、
     辞書変更による意図しない副作用がないか検証する。
  3. --audit-aivis [--include-meaning] [--out <path>] [--compare-before <path>]
     ローカル AivisSpeech API（デフォルト http://127.0.0.1:10101）へ全創作詩セグメントを
     送信し、accent_phrases から実際の発音（カタカナ列・モーラ数・句切れ）を実測する。
"""

from __future__ import annotations

import argparse
import concurrent.futures
import json
import re
import subprocess
import sys
import urllib.parse
import urllib.request
from pathlib import Path

ROOT_DIR = Path(__file__).resolve().parent.parent
NORMALIZER_PATH = ROOT_DIR / "scripts" / "tts_reading_normalizer.gd"
CREATIVE_PATH = ROOT_DIR / "assets" / "data" / "poems_creative.json"
CLASSIC_PATH = ROOT_DIR / "assets" / "data" / "poems_classic.json"
CHIBI_BATCH_SCRIPT = ROOT_DIR / "tools" / "chibi_yomi_batch.mjs"

TABLE_NAMES = [
    "_KANSHI_RAW",
    "_WAKA_HAIKU_RAW",
    "_SENRYU_RAW",
    "_COMMON_RAW",
    "_HISTORICAL_KANA_RAW",
]

PAIR_RE = re.compile(r'^\s*\["([^"]+)"\s*,\s*"([^"]*)"\]\s*,?\s*(?:#.*)?$')
TABLE_START_RE = re.compile(r"^const\s+(_[A-Z_]+_RAW)\s*:=\s*\[")
ASCII_SYM_RE = re.compile(r"[A-Za-z0-9%％]")
KANJI_RE = re.compile(r"[\u4e00-\u9fff々〆ヵヶ]")
HIST_KANA_RE = re.compile(r"(?:[ぁ-ん\u4e00-\u9fff](?:ひ|ふ|へ|ゐ|ゑ)(?:[ぁ-ん、。]|$))")


def parse_normalizer_tables(gd_path: Path = NORMALIZER_PATH) -> dict[str, list[tuple[str, str]]]:
    """tts_reading_normalizer.gd から 5 つの辞書テーブルをパースする。"""
    tables: dict[str, list[tuple[str, str]]] = {name: [] for name in TABLE_NAMES}
    current: str | None = None
    for lineno, raw_line in enumerate(gd_path.read_text(encoding="utf-8").splitlines(), start=1):
        line = raw_line.strip()
        m_start = TABLE_START_RE.match(line)
        if m_start:
            tname = m_start.group(1)
            current = tname if tname in tables else None
            continue
        if current is not None:
            if line.startswith("]"):
                current = None
                continue
            if not line or line.startswith("#"):
                continue
            m_pair = PAIR_RE.match(raw_line)
            if m_pair:
                tables[current].append((m_pair.group(1), m_pair.group(2)))
            else:
                raise ValueError(f"{gd_path}:{lineno} の辞書行をパースできません: {raw_line}")
    return tables


class NormalizerSim:
    """scripts/tts_reading_normalizer.gd と同一アルゴリズムの Python 再現。"""

    def __init__(self, tables: dict[str, list[tuple[str, str]]]) -> None:
        self.raw_tables = tables
        self.sorted_tables = {
            name: sorted(pairs, key=lambda kv: len(kv[0]), reverse=True)
            for name, pairs in tables.items()
        }

    @staticmethod
    def _apply_rules(text: str, rules: list[tuple[str, str]]) -> str:
        out = text
        for src, dst in rules:
            if src in out:
                out = out.replace(src, dst)
        return out

    def normalize_for_tts(self, text: str, poem_type: str = "", phase: str = "poem") -> str:
        if not text:
            return text
        out = text
        if phase == "poem":
            if poem_type == "kanshi":
                out = self._apply_rules(out, self.sorted_tables["_KANSHI_RAW"])
            elif poem_type in ("waka", "haiku"):
                out = self._apply_rules(out, self.sorted_tables["_WAKA_HAIKU_RAW"])
            elif poem_type == "senryu":
                out = self._apply_rules(out, self.sorted_tables["_SENRYU_RAW"])
        out = self._apply_rules(out, self.sorted_tables["_COMMON_RAW"])
        out = self._apply_rules(out, self.sorted_tables["_HISTORICAL_KANA_RAW"])
        return out

    @staticmethod
    def _split_phrases_on_whitespace(line: str) -> list[str]:
        normalized = line.replace("　", " ").replace("、", " ").strip()
        return [p.strip() for p in normalized.split(" ") if p.strip()]

    @staticmethod
    def _collapse_spaces_to_comma(line: str) -> str:
        normalized = line.replace("　", " ").strip()
        parts = [p.strip() for p in normalized.split(" ") if p.strip()]
        return "、".join(parts)

    def build_recital_segments(self, raw_text: str, poem_type: str, phase: str = "poem") -> list[dict]:
        trimmed = raw_text.strip()
        if not trimmed:
            return []
        if phase != "poem":
            return [{"text": self.normalize_for_tts(trimmed, poem_type, phase), "raw_text": trimmed}]

        segments: list[dict] = []
        if poem_type == "kanshi":
            lines = [ln.strip() for ln in trimmed.split("\n") if ln.strip()]
            for line_raw in lines:
                speak_line = self.normalize_for_tts(line_raw, "kanshi", "poem")
                speak_line = self._collapse_spaces_to_comma(speak_line)
                segments.append({"text": speak_line, "raw_text": line_raw})
            return segments

        if poem_type == "waka":
            raw_lines = [ln for ln in trimmed.split("\n") if ln.strip()]
            for ln in raw_lines:
                for raw_p in self._split_phrases_on_whitespace(ln):
                    speak_p = self.normalize_for_tts(raw_p, "waka", "poem")
                    segments.append({"text": speak_p, "raw_text": raw_p})
            return segments

        for raw_p in self._split_phrases_on_whitespace(trimmed.replace("\n", " ")):
            speak_p = self.normalize_for_tts(raw_p, poem_type, "poem")
            segments.append({"text": speak_p, "raw_text": raw_p})
        return segments


def run_offline_lint(sim: NormalizerSim) -> tuple[list[str], list[str]]:
    """辞書テーブルの静的 Lint を実行する。"""
    errors: list[str] = []
    warnings: list[str] = []

    # 1. 同一テーブル内の重複キー検査
    for tname, pairs in sim.raw_tables.items():
        seen: dict[str, str] = {}
        for src, dst in pairs:
            if src in seen:
                errors.append(f"{tname}: 重複キー '{src}'（既存='{seen[src]}', 重複='{dst}'）")
            seen[src] = dst

    # 2. 和歌・俳句・川柳テーブルのスペース跨ぎルール検査（句分割後に適用されるため無効）
    for tname in ("_WAKA_HAIKU_RAW", "_SENRYU_RAW"):
        for src, _dst in sim.raw_tables[tname]:
            if " " in src or "　" in src:
                errors.append(f"{tname}: スペースを含む無効ルール '{src}'（句分割後に適用されるためマッチしません）")

    # 3. 二次置換衝突チェック（前段の出力文字列が後段テーブルのキーを含んで変化しないか）
    common_rules = sim.sorted_tables["_COMMON_RAW"]
    kana_rules = sim.sorted_tables["_HISTORICAL_KANA_RAW"]
    for tname in ("_KANSHI_RAW", "_WAKA_HAIKU_RAW", "_SENRYU_RAW"):
        for src, dst in sim.raw_tables[tname]:
            after_common = sim._apply_rules(dst, common_rules)
            if after_common != dst:
                errors.append(f"二次置換衝突: {tname} ['{src}' -> '{dst}'] が _COMMON_RAW で '{after_common}' に変化します")
            after_kana = sim._apply_rules(after_common, kana_rules)
            if after_kana != after_common:
                errors.append(f"二次置換衝突: {tname} ['{src}' -> '{dst}'] が _HISTORICAL_KANA_RAW で '{after_kana}' に変化します")

    for src, dst in sim.raw_tables["_COMMON_RAW"]:
        after_kana = sim._apply_rules(dst, kana_rules)
        if after_kana != dst:
            errors.append(f"二次置換衝突: _COMMON_RAW ['{src}' -> '{dst}'] が _HISTORICAL_KANA_RAW で '{after_kana}' に変化します")

    # 4. 全詩データ（classic + creative）に対するヒット統計（死んだルール警告）
    all_poems = json.loads(CLASSIC_PATH.read_text(encoding="utf-8")) + json.loads(CREATIVE_PATH.read_text(encoding="utf-8"))
    corpus_by_scope: dict[str, list[str]] = {
        "_KANSHI_RAW": [],
        "_WAKA_HAIKU_RAW": [],
        "_SENRYU_RAW": [],
        "_COMMON_RAW": [],
        "_HISTORICAL_KANA_RAW": [],
    }
    for p in all_poems:
        ptype = p.get("type", "")
        text = p.get("text", "")
        meaning = p.get("meaning", "")
        if ptype == "kanshi":
            corpus_by_scope["_KANSHI_RAW"].append(text)
        elif ptype in ("waka", "haiku"):
            corpus_by_scope["_WAKA_HAIKU_RAW"].extend(sim._split_phrases_on_whitespace(text.replace("\n", " ")))
        elif ptype == "senryu":
            corpus_by_scope["_SENRYU_RAW"].extend(sim._split_phrases_on_whitespace(text.replace("\n", " ")))
        corpus_by_scope["_COMMON_RAW"].append(text)
        corpus_by_scope["_COMMON_RAW"].append(meaning)
        corpus_by_scope["_HISTORICAL_KANA_RAW"].append(text)
        corpus_by_scope["_HISTORICAL_KANA_RAW"].append(meaning)

    unused_count = 0
    for tname, pairs in sim.raw_tables.items():
        joined = "\n".join(corpus_by_scope[tname])
        for src, _dst in pairs:
            if src not in joined:
                unused_count += 1
    if unused_count > 0:
        warnings.append(f"現在の収録詩（名作+創作）に未出現のルールが {unused_count} 件あります（リアルタイム創作向け含む）")

    return errors, warnings


def build_classic_snapshot(sim: NormalizerSim) -> dict[str, dict]:
    """poems_classic.json 全323首の正規化スナップショットを作成する。"""
    poems = json.loads(CLASSIC_PATH.read_text(encoding="utf-8"))
    snap: dict[str, dict] = {}
    for p in poems:
        pid = p["id"]
        ptype = p["type"]
        segs = [s["text"] for s in sim.build_recital_segments(p["text"], ptype, "poem")]
        meaning_norm = sim.normalize_for_tts(p.get("meaning", ""), ptype, "meaning")
        snap[pid] = {
            "type": ptype,
            "title": p["title"],
            "segments": segs,
            "meaning": meaning_norm,
        }
    return snap


def diff_classic_snapshot(before: dict[str, dict], after: dict[str, dict]) -> list[str]:
    diffs: list[str] = []
    for pid, b in before.items():
        a = after.get(pid)
        if not a:
            continue
        if b["segments"] != a["segments"]:
            diffs.append(f"[{pid} ({b['type']}) {b['title']}] 本文変化:\n  前: {b['segments']}\n  後: {a['segments']}")
        if b["meaning"] != a["meaning"]:
            diffs.append(f"[{pid} ({b['type']}) {b['title']}] 訳変化:\n  前: {b['meaning']}\n  後: {a['meaning']}")
    return diffs


def get_aivis_speaker_id(base_url: str) -> int:
    with urllib.request.urlopen(f"{base_url}/speakers", timeout=5) as r:
        spks = json.loads(r.read().decode("utf-8"))
    return int(spks[0]["styles"][0]["id"])


def query_aivis_reading(base_url: str, speaker_id: int, text: str) -> dict:
    q = urllib.parse.urlencode({"text": text, "speaker": speaker_id})
    req = urllib.request.Request(f"{base_url}/audio_query?{q}", method="POST")
    with urllib.request.urlopen(req, timeout=15) as r:
        aq = json.loads(r.read().decode("utf-8"))
    phrases: list[str] = []
    mora_count = 0
    for ap in aq.get("accent_phrases", []):
        moras = [m.get("text", "") for m in ap.get("moras", [])]
        mora_count += len(moras)
        phrases.append("".join(moras))
        if ap.get("pause_mora"):
            phrases.append("、")
    reading = " / ".join(phrases)
    return {
        "reading": reading,
        "plain_kana": "".join(p for p in phrases if p != "、"),
        "mora_count": mora_count,
        "phrase_count": len(aq.get("accent_phrases", [])),
    }


def detect_risk_flags(raw_text: str, norm_text: str, poem_type: str, seg_idx: int, total_segs: int, mora_count: int) -> list[str]:
    flags: list[str] = []
    if poem_type == "waka" and total_segs == 5:
        expected = [5, 7, 5, 7, 7][seg_idx]
        if abs(mora_count - expected) >= 2:
            flags.append(f"mora_mismatch({mora_count}vs{expected})")
    elif poem_type in ("haiku", "senryu") and total_segs == 3:
        expected = [5, 7, 5][seg_idx]
        if abs(mora_count - expected) >= 2:
            flags.append(f"mora_mismatch({mora_count}vs{expected})")
    if ASCII_SYM_RE.search(norm_text):
        flags.append("ascii_or_symbol")
    if HIST_KANA_RE.search(norm_text):
        flags.append("historical_kana")
    return flags


def load_poems_for_dataset(dataset: str, genre_filter: str) -> list[dict]:
    poems: list[dict] = []
    if dataset in ("all", "classic"):
        poems.extend(json.loads(CLASSIC_PATH.read_text(encoding="utf-8")))
    if dataset in ("all", "creative"):
        poems.extend(json.loads(CREATIVE_PATH.read_text(encoding="utf-8")))
    if genre_filter != "all":
        poems = [p for p in poems if p["type"] == genre_filter]
    return poems


def query_chibi_yomi_batch(texts: list[str]) -> dict[str, dict]:
    """Node.js の tools/chibi_yomi_batch.mjs 経由で Web 本番同一の chibi-yomi WASM 推論を実行する。"""
    if not CHIBI_BATCH_SCRIPT.exists():
        raise FileNotFoundError(f"chibi-yomi バッチランナーが見つかりません: {CHIBI_BATCH_SCRIPT}")
    payload = json.dumps({"texts": texts}, ensure_ascii=False)
    proc = subprocess.run(
        ["node", str(CHIBI_BATCH_SCRIPT)],
        input=payload,
        text=True,
        encoding="utf-8",
        capture_output=True,
        cwd=str(ROOT_DIR),
        check=False,
    )
    if proc.stderr.strip():
        print(proc.stderr.strip(), file=sys.stderr)
    if proc.returncode != 0:
        raise RuntimeError(f"chibi_yomi_batch.mjs が異常終了しました (code={proc.returncode})")
    data = json.loads(proc.stdout)
    return data.get("results", {})


def detect_chibi_extra_flags(norm_text: str, res: dict) -> list[str]:
    flags: list[str] = []
    if res.get("error"):
        flags.append(f"yomi_error({res['error']})")
    if not res.get("reading"):
        flags.append("empty_reading")
    return flags


def run_chibi_audit(
    sim: NormalizerSim,
    dataset: str,
    genre_filter: str,
    include_meaning: bool,
) -> dict:
    poems = load_poems_for_dataset(dataset, genre_filter)

    unique_texts: list[str] = []
    seen_texts: set[str] = set()
    poem_jobs: list[tuple[dict, list[dict], str]] = []

    def add_unique(t: str) -> None:
        if t and t not in seen_texts:
            seen_texts.add(t)
            unique_texts.append(t)

    for p in poems:
        segs = sim.build_recital_segments(p["text"], p["type"], "poem")
        for s in segs:
            add_unique(s["text"])
        meaning_norm = sim.normalize_for_tts(p.get("meaning", ""), p["type"], "meaning") if include_meaning else ""
        if include_meaning and meaning_norm:
            add_unique(meaning_norm)
        poem_jobs.append((p, segs, meaning_norm))

    cache = query_chibi_yomi_batch(unique_texts)

    results: list[dict] = []
    flagged_count = 0
    flagged_meaning_count = 0
    for p, segs, meaning_norm in poem_jobs:
        seg_out: list[dict] = []
        for idx, s in enumerate(segs):
            res = cache.get(s["text"], {})
            mora_count = int(res.get("mora_count", 0))
            flags = detect_risk_flags(s["raw_text"], s["text"], p["type"], idx, len(segs), mora_count)
            flags.extend(detect_chibi_extra_flags(s["text"], res))
            if flags:
                flagged_count += 1
            seg_out.append({
                "raw": s["raw_text"],
                "norm": s["text"],
                "reading": res.get("tokens", ""),
                "plain_kana": res.get("reading", ""),
                "mora_count": mora_count,
                "phrase_count": int(res.get("phrase_count", 0)),
                "flags": flags,
                "error": res.get("error", ""),
            })
        item = {
            "id": p["id"],
            "mode": p.get("mode", ""),
            "type": p["type"],
            "author": p["author"],
            "title": p["title"],
            "segments": seg_out,
        }
        if include_meaning and meaning_norm:
            mres = cache.get(meaning_norm, {})
            mflags: list[str] = []
            if ASCII_SYM_RE.search(meaning_norm):
                mflags.append("ascii_or_symbol")
            if HIST_KANA_RE.search(meaning_norm):
                mflags.append("historical_kana")
            mflags.extend(detect_chibi_extra_flags(meaning_norm, mres))
            if mflags:
                flagged_meaning_count += 1
            item["meaning"] = {
                "raw": p.get("meaning", ""),
                "norm": meaning_norm,
                "reading": mres.get("tokens", ""),
                "plain_kana": mres.get("reading", ""),
                "mora_count": int(mres.get("mora_count", 0)),
                "flags": mflags,
                "error": mres.get("error", ""),
            }
        results.append(item)

    return {
        "engine": "chibi-yomi:int4",
        "dataset": dataset,
        "poem_count": len(results),
        "unique_queries": len(unique_texts),
        "flagged_segments": flagged_count,
        "flagged_meanings": flagged_meaning_count,
        "items": results,
    }


def print_compare_before(before_path: Path, report: dict) -> None:
    before_rep = json.loads(before_path.read_text(encoding="utf-8"))
    before_map = {it["id"]: it for it in before_rep["items"]}
    changed_poems = 0
    changed_segs = 0
    changed_meanings = 0
    for it in report["items"]:
        b_it = before_map.get(it["id"])
        if not b_it:
            continue
        poem_changed = False
        for bs, as_ in zip(b_it["segments"], it["segments"]):
            if bs["plain_kana"] != as_["plain_kana"]:
                changed_segs += 1
                poem_changed = True
        if poem_changed:
            changed_poems += 1
        bm = b_it.get("meaning")
        am = it.get("meaning")
        if bm and am and bm.get("plain_kana") != am.get("plain_kana"):
            changed_meanings += 1
    print(
        f"修正前比較: 本文の読みが変化した詩 {changed_poems} 首 / セグメント {changed_segs} 件 / "
        f"現代語訳の変化 {changed_meanings} 首"
    )


def run_aivis_audit(
    sim: NormalizerSim,
    base_url: str,
    genre_filter: str,
    include_meaning: bool,
    workers: int = 8,
    dataset: str = "creative",
) -> dict:
    poems = load_poems_for_dataset(dataset, genre_filter)

    speaker_id = get_aivis_speaker_id(base_url)

    # 送信対象のユニーク文字列を収集
    unique_texts: set[str] = set()
    poem_jobs: list[tuple[dict, list[dict], str]] = []
    for p in poems:
        segs = sim.build_recital_segments(p["text"], p["type"], "poem")
        for s in segs:
            unique_texts.add(s["text"])
        meaning_norm = sim.normalize_for_tts(p.get("meaning", ""), p["type"], "meaning") if include_meaning else ""
        if include_meaning and meaning_norm:
            unique_texts.add(meaning_norm)
        poem_jobs.append((p, segs, meaning_norm))

    cache: dict[str, dict] = {}
    with concurrent.futures.ThreadPoolExecutor(max_workers=workers) as ex:
        fut_map = {ex.submit(query_aivis_reading, base_url, speaker_id, txt): txt for txt in unique_texts}
        for fut in concurrent.futures.as_completed(fut_map):
            txt = fut_map[fut]
            cache[txt] = fut.result()

    results: list[dict] = []
    flagged_count = 0
    for p, segs, meaning_norm in poem_jobs:
        seg_out: list[dict] = []
        for idx, s in enumerate(segs):
            res = cache[s["text"]]
            flags = detect_risk_flags(s["raw_text"], s["text"], p["type"], idx, len(segs), res["mora_count"])
            if flags:
                flagged_count += 1
            seg_out.append({
                "raw": s["raw_text"],
                "norm": s["text"],
                "reading": res["reading"],
                "plain_kana": res["plain_kana"],
                "mora_count": res["mora_count"],
                "phrase_count": res["phrase_count"],
                "flags": flags,
            })
        item = {
            "id": p["id"],
            "type": p["type"],
            "author": p["author"],
            "title": p["title"],
            "segments": seg_out,
        }
        if include_meaning and meaning_norm:
            mres = cache[meaning_norm]
            item["meaning"] = {
                "raw": p.get("meaning", ""),
                "norm": meaning_norm,
                "reading": mres["reading"],
                "plain_kana": mres["plain_kana"],
            }
        results.append(item)

    return {
        "speaker_id": speaker_id,
        "poem_count": len(results),
        "unique_queries": len(unique_texts),
        "flagged_segments": flagged_count,
        "items": results,
    }


def main() -> int:
    parser = argparse.ArgumentParser(description="TTS 読み正規化辞書の静的Lint・AivisSpeech / chibi-yomi 実測監査スクリプト")
    parser.add_argument("--offline-lint", action="store_true", help="オフライン静的Lintを実行")
    parser.add_argument("--snapshot-classic", type=Path, help="poems_classic.jsonの正規化スナップショットを保存")
    parser.add_argument("--diff-classic", type=Path, help="保存済みスナップショットとpoems_classic.jsonの差分を表示")
    parser.add_argument("--audit-aivis", action="store_true", help="AivisSpeech APIで詩を実測検証")
    parser.add_argument("--audit-chibi", action="store_true", help="chibi-yomi (WASM int4) で詩を実測検証")
    parser.add_argument("--dataset", default=None, choices=["all", "classic", "creative"], help="監査対象データセット（--audit-chibi時はデフォルトall、--audit-aivis時はデフォルトcreative）")
    parser.add_argument("--aivis-url", default="http://127.0.0.1:10101", help="AivisSpeech API URL")
    parser.add_argument("--genre", default="all", choices=["all", "kanshi", "waka", "senryu", "haiku"])
    parser.add_argument("--include-meaning", action="store_true", help="現代語訳(meaning)も実測対象に含める")
    parser.add_argument("--out", type=Path, help="実測結果のJSON出力先")
    parser.add_argument("--compare-before", type=Path, help="修正前の実測JSONと比較して変化点を表示")
    args = parser.parse_args()

    tables = parse_normalizer_tables()
    sim = NormalizerSim(tables)
    exit_code = 0

    if args.offline_lint:
        print("=== オフライン静的 Lint ===")
        for tname in TABLE_NAMES:
            print(f"  {tname}: {len(tables[tname])} 件")
        errors, warnings = run_offline_lint(sim)
        for w in warnings:
            print(f"  [WARN] {w}")
        for e in errors:
            print(f"  [ERROR] {e}")
        if errors:
            exit_code = 1
        else:
            print("静的 Lint 合格（エラー 0 件）")

    if args.snapshot_classic:
        snap = build_classic_snapshot(sim)
        args.snapshot_classic.parent.mkdir(parents=True, exist_ok=True)
        args.snapshot_classic.write_text(json.dumps(snap, ensure_ascii=False, indent=2), encoding="utf-8")
        print(f"名作スナップショット保存: {args.snapshot_classic} ({len(snap)} 首)")

    if args.diff_classic:
        before = json.loads(args.diff_classic.read_text(encoding="utf-8"))
        after = build_classic_snapshot(sim)
        diffs = diff_classic_snapshot(before, after)
        print(f"\n=== 名作323首 副作用チェック: 変化 {len(diffs)} 件 ===")
        for d in diffs:
            print(d)

    if args.audit_aivis:
        aivis_ds = args.dataset or "creative"
        print(f"\n=== AivisSpeech 実測検証 (dataset={aivis_ds}, genre={args.genre}, meaning={args.include_meaning}) ===")
        report = run_aivis_audit(sim, args.aivis_url.rstrip("/"), args.genre, args.include_meaning, dataset=aivis_ds)
        print(
            f"完了: {report['poem_count']} 首 / ユニーククエリ {report['unique_queries']} 件 / "
            f"自動フラグ {report['flagged_segments']} セグメント"
        )
        if args.out:
            args.out.parent.mkdir(parents=True, exist_ok=True)
            args.out.write_text(json.dumps(report, ensure_ascii=False, indent=2), encoding="utf-8")
            print(f"実測レポート保存: {args.out}")

        if args.compare_before:
            print_compare_before(args.compare_before, report)

    if args.audit_chibi:
        chibi_ds = args.dataset or "all"
        print(f"\n=== chibi-yomi 実測検証 (dataset={chibi_ds}, genre={args.genre}, meaning={args.include_meaning}) ===")
        report = run_chibi_audit(sim, chibi_ds, args.genre, args.include_meaning)
        print(
            f"完了: {report['poem_count']} 首 / ユニーククエリ {report['unique_queries']} 件 / "
            f"自動フラグ: 本文 {report['flagged_segments']} セグメント, 現代語訳 {report['flagged_meanings']} 首"
        )
        if args.out:
            args.out.parent.mkdir(parents=True, exist_ok=True)
            args.out.write_text(json.dumps(report, ensure_ascii=False, indent=2), encoding="utf-8")
            print(f"実測レポート保存: {args.out}")

        if args.compare_before:
            print_compare_before(args.compare_before, report)

    return exit_code


if __name__ == "__main__":
    sys.exit(main())
