#!/usr/bin/env python3
"""
AI創作詩データ（assets/data/poems_creative.json）の品質・形式・多様性検証スクリプト。

検証項目:
1. スキーマ検証（必須17キー、型、ID形式・一意性、空値チェック）
2. 外部参照整合性（authors.json への存在確認、BG_MAP 12種チェック、季節5種チェック）
3. ジャンル別フォーマット検証（漢詩の五言/七言絶句・返り点整合性・書き下し4行、和歌2行、俳句/川柳1行3句）
4. 重複・類似度・テンプレート検知（タイトル重複、本文重複、句の頻出重複、文字N-gram Jaccard類似度）
5. 多様性分布レポート（ジャンル別・ペルソナ別・テーマ別・季節別・背景別）
"""

from __future__ import annotations

import argparse
import json
import re
import sys
from collections import Counter, defaultdict
from pathlib import Path

ROOT_DIR = Path(__file__).resolve().parent.parent
DEFAULT_POEMS_PATH = ROOT_DIR / "assets" / "data" / "poems_creative.json"
AUTHORS_PATH = ROOT_DIR / "assets" / "data" / "authors.json"
MATRIX_PATH = ROOT_DIR / "tools" / "diversity_matrix.json"

REQUIRED_KEYS = [
    "id",
    "mode",
    "type",
    "title",
    "text",
    "original",
    "chinese",
    "meaning",
    "author",
    "era",
    "region",
    "season",
    "theme",
    "animal",
    "person",
    "bg",
    "kaeriten",
]

ID_PREFIX_BY_TYPE = {
    "kanshi": "a_kan_",
    "waka": "a_wak_",
    "senryu": "a_sen_",
    "haiku": "a_hai_",
}

KAERITEN_TAG_RE = re.compile(r"\[[^\]]+\]")
WHITESPACE_RE = re.compile(r"[\s　]+")


def strip_kaeriten(text: str) -> str:
    """返り点タグと空白を除去して原文文字列を復元する。"""
    lines = []
    for line in text.split("\n"):
        cleaned = KAERITEN_TAG_RE.sub("", line)
        cleaned = WHITESPACE_RE.sub("", cleaned)
        lines.append(cleaned)
    return "\n".join(lines)


def char_ngrams(text: str, n: int = 2) -> set[str]:
    """空白・改行を除いた文字N-gram集合を返す。"""
    s = WHITESPACE_RE.sub("", text)
    if len(s) < n:
        return {s} if s else set()
    return {s[i : i + n] for i in range(len(s) - n + 1)}


def jaccard(a: set[str], b: set[str]) -> float:
    if not a or not b:
        return 0.0
    inter = len(a & b)
    if inter == 0:
        return 0.0
    return inter / len(a | b)


def validate_poems(
    poems_path: Path,
    strict: bool = False,
    sim_threshold: float = 0.45,
) -> tuple[list[str], list[str]]:
    errors: list[str] = []
    warnings: list[str] = []

    with MATRIX_PATH.open("r", encoding="utf-8") as f:
        matrix = json.load(f)
    with AUTHORS_PATH.open("r", encoding="utf-8") as f:
        authors = json.load(f)
    with poems_path.open("r", encoding="utf-8") as f:
        poems = json.load(f)

    if not isinstance(poems, list):
        return [f"{poems_path} は JSON 配列である必要があります"], []

    valid_bgs = set(matrix["valid_bgs"])
    valid_seasons = set(matrix["seasons"])
    valid_genres = set(matrix["genres"])
    persona_names = {p["name"] for p in matrix["personas"]}
    target_per_genre = int(matrix["target_per_genre"])

    seen_ids: set[str] = set()
    seen_texts: dict[str, str] = {}
    seen_titles: dict[tuple[str, str], str] = {}
    by_genre: dict[str, list[dict]] = defaultdict(list)

    for idx, p in enumerate(poems):
        label = f"index={idx} (id={p.get('id', '?')})" if isinstance(p, dict) else f"index={idx}"
        if not isinstance(p, dict):
            errors.append(f"{label}: レコードがオブジェクトではありません")
            continue

        missing = [k for k in REQUIRED_KEYS if k not in p]
        if missing:
            errors.append(f"{label}: 必須キー不足 {missing}")
            continue

        pid = str(p["id"])
        ptype = str(p["type"])
        if pid in seen_ids:
            errors.append(f"{label}: ID重複 ({pid})")
        seen_ids.add(pid)

        if p["mode"] != "creative":
            errors.append(f"{label}: mode は 'creative' である必要があります（現在: {p['mode']}）")
        if ptype not in valid_genres:
            errors.append(f"{label}: 不正な type ({ptype})")
            continue

        expected_prefix = ID_PREFIX_BY_TYPE[ptype]
        if not pid.startswith(expected_prefix):
            errors.append(f"{label}: ID接頭辞は {expected_prefix} である必要があります")

        for non_empty_key in ["title", "text", "meaning", "author", "era", "region", "season", "theme", "animal", "person", "bg"]:
            if not isinstance(p[non_empty_key], str) or not p[non_empty_key].strip():
                errors.append(f"{label}: '{non_empty_key}' が空です")

        if p["author"] not in authors:
            errors.append(f"{label}: author '{p['author']}' が authors.json に存在しません")
        if p["bg"] not in valid_bgs:
            errors.append(f"{label}: bg '{p['bg']}' が BG_MAP に存在しません")
        if p["season"] not in valid_seasons:
            errors.append(f"{label}: season '{p['season']}' が不正です")

        # ジャンル別フォーマット検証
        text = p["text"]
        original = p["original"]
        chinese = p["chinese"]
        kaeriten = p["kaeriten"]

        if ptype == "kanshi":
            orig_lines = [ln.strip() for ln in original.split("\n") if ln.strip()]
            text_lines = [ln.strip() for ln in text.split("\n") if ln.strip()]
            if len(orig_lines) != 4:
                errors.append(f"{label}: 漢詩 original は4行である必要があります（現在: {len(orig_lines)}行）")
            else:
                line_lens = {len(ln) for ln in orig_lines}
                if line_lens not in ({5}, {7}):
                    errors.append(f"{label}: 漢詩 original は五言(5字)または七言(7字)で統一してください（文字数: {[len(ln) for ln in orig_lines]}）")
            if len(text_lines) != 4:
                errors.append(f"{label}: 漢詩 text（書き下し文）は4行である必要があります（現在: {len(text_lines)}行）")
            if chinese != original:
                errors.append(f"{label}: 漢詩 chinese と original が一致しません")
            if not kaeriten.strip():
                errors.append(f"{label}: 漢詩 kaeriten が空です")
            else:
                restored = strip_kaeriten(kaeriten)
                orig_norm = "\n".join(WHITESPACE_RE.sub("", ln) for ln in original.split("\n"))
                if restored != orig_norm:
                    errors.append(f"{label}: kaeriten から返り点を除いた文字列が original と一致しません")
        elif ptype == "waka":
            if original or chinese or kaeriten:
                errors.append(f"{label}: 和歌では original/chinese/kaeriten は空文字にしてください")
            lines = text.split("\n")
            if len(lines) != 2:
                errors.append(f"{label}: 和歌 text は上句・下句の2行（\\n区切り）にしてください（現在: {len(lines)}行）")
            else:
                upper_parts = [s for s in lines[0].strip().split(" ") if s]
                lower_parts = [s for s in lines[1].strip().split(" ") if s]
                if len(upper_parts) != 3 or len(lower_parts) != 2:
                    errors.append(f"{label}: 和歌は上句3句・下句2句を半角スペース区切りにしてください（現在: {len(upper_parts)}+{len(lower_parts)}）")
        else:
            # haiku / senryu
            if original or chinese or kaeriten:
                errors.append(f"{label}: {ptype} では original/chinese/kaeriten は空文字にしてください")
            if "\n" in text:
                errors.append(f"{label}: {ptype} text は1行（改行なし）にしてください")
            parts = [s for s in text.strip().split(" ") if s]
            if len(parts) != 3:
                errors.append(f"{label}: {ptype} は3句を半角スペース区切りにしてください（現在: {len(parts)}句）")

        # 完全重複チェック
        norm_text = WHITESPACE_RE.sub("", text)
        if norm_text in seen_texts:
            errors.append(f"{label}: 本文が {seen_texts[norm_text]} と完全重複しています")
        else:
            seen_texts[norm_text] = pid

        title_key = (ptype, p["title"].strip())
        if title_key in seen_titles:
            errors.append(f"{label}: タイトル '{p['title']}' が同ジャンル内の {seen_titles[title_key]} と重複しています")
        else:
            seen_titles[title_key] = pid

        by_genre[ptype].append(p)

    # ジャンル別件数・多様性・類似度チェック
    print("=== 多様性・品質レポート ===")
    print(f"総件数: {len(poems)} 首")

    for genre in matrix["genres"]:
        items = by_genre[genre]
        print(f"\n--- ジャンル: {genre} ({len(items)} 首) ---")
        if len(items) != target_per_genre:
            errors.append(f"ジャンル '{genre}' の件数が {len(items)} 首です（目標: {target_per_genre} 首）")

        author_counts = Counter(p["author"] for p in items)
        season_counts = Counter(p["season"] for p in items)
        bg_counts = Counter(p["bg"] for p in items)
        theme_counts = Counter(p["theme"] for p in items)

        print(f"  作者数: {len(author_counts)} ({dict(author_counts)})")
        print(f"  季節分布: {dict(season_counts)}")
        print(f"  背景種数: {len(bg_counts)}/12 ({dict(bg_counts)})")
        print(f"  テーマ種数: {len(theme_counts)} (上位8: {theme_counts.most_common(8)})")

        # 10ペルソナ均等チェック
        for pname in persona_names:
            cnt = author_counts.get(pname, 0)
            if cnt != 10:
                msg = f"ジャンル '{genre}' で作者 '{pname}' が {cnt} 首です（推奨: 10 首）"
                (errors if strict else warnings).append(msg)

        # 背景の極端な偏りチェック（12種すべて1回以上使われているか）
        unused_bgs = valid_bgs - set(bg_counts.keys())
        if unused_bgs:
            warnings.append(f"ジャンル '{genre}' で未使用の背景があります: {sorted(unused_bgs)}")

        # 句・行の頻出重複チェック（テンプレート再発検知）
        phrase_counter: Counter[str] = Counter()
        for p in items:
            if genre == "kanshi":
                phrases = [ln.strip() for ln in p["original"].split("\n") if ln.strip()]
            else:
                phrases = [tok for tok in re.split(r"[\s\n]+", p["text"].strip()) if tok]
            for ph in phrases:
                if len(ph) >= 3:
                    phrase_counter[ph] += 1

        repeated_phrases = [(ph, c) for ph, c in phrase_counter.most_common(10) if c >= 4]
        if repeated_phrases:
            msg = f"ジャンル '{genre}' で頻出する句があります（4回以上）: {repeated_phrases}"
            (errors if strict else warnings).append(msg)

        # N-gram Jaccard 類似度チェック
        grams = [(p["id"], char_ngrams(p["original"] if genre == "kanshi" else p["text"], 2)) for p in items]
        high_sim_pairs: list[tuple[str, str, float]] = []
        for i in range(len(grams)):
            id_a, ga = grams[i]
            for j in range(i + 1, len(grams)):
                id_b, gb = grams[j]
                sim = jaccard(ga, gb)
                if sim >= sim_threshold:
                    high_sim_pairs.append((id_a, id_b, sim))
        if high_sim_pairs:
            high_sim_pairs.sort(key=lambda x: -x[2])
            sample_str = ", ".join(f"{a}~{b}({s:.2f})" for a, b, s in high_sim_pairs[:8])
            msg = f"ジャンル '{genre}' に高類似ペア(>= {sim_threshold:.2f})が {len(high_sim_pairs)} 組あります: {sample_str}"
            (errors if strict else warnings).append(msg)

    return errors, warnings


def main() -> int:
    parser = argparse.ArgumentParser(description="AI創作詩データ検証スクリプト")
    parser.add_argument("--path", type=Path, default=DEFAULT_POEMS_PATH, help="検証対象のJSONパス")
    parser.add_argument("--strict", action="store_true", help="警告もエラーとして扱う")
    parser.add_argument("--sim-threshold", type=float, default=0.45, help="文字2-gram Jaccard類似度の閾値")
    args = parser.parse_args()

    errors, warnings = validate_poems(args.path, strict=args.strict, sim_threshold=args.sim_threshold)

    print("\n=== 検証結果 ===")
    if warnings:
        print(f"警告: {len(warnings)} 件")
        for w in warnings:
            print(f"  [WARN] {w}")
    if errors:
        print(f"エラー: {len(errors)} 件")
        for e in errors[:50]:
            print(f"  [ERROR] {e}")
        if len(errors) > 50:
            print(f"  ... 他 {len(errors) - 50} 件")
        return 1

    print("すべての検証に合格しました！")
    return 0


if __name__ == "__main__":
    sys.exit(main())
