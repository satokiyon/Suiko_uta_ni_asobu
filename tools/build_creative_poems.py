#!/usr/bin/env python3
"""
tools/creative_sources/{kanshi,waka,senryu,haiku}.json を統合し、
ID・フィールド順序を正規化して assets/data/poems_creative.json を生成・検証するスクリプト。
"""

from __future__ import annotations

import argparse
import json
import sys
from pathlib import Path

from validate_creative_poems import ID_PREFIX_BY_TYPE, REQUIRED_KEYS, validate_poems

ROOT_DIR = Path(__file__).resolve().parent.parent
SOURCES_DIR = ROOT_DIR / "tools" / "creative_sources"
OUTPUT_PATH = ROOT_DIR / "assets" / "data" / "poems_creative.json"
GENRE_ORDER = ["kanshi", "waka", "senryu", "haiku"]


def build_poems(strict: bool = False) -> int:
    merged: list[dict] = []

    for genre in GENRE_ORDER:
        src_path = SOURCES_DIR / f"{genre}.json"
        if not src_path.exists():
            print(f"[ERROR] ソースファイルが見つかりません: {src_path}")
            return 1
        with src_path.open("r", encoding="utf-8") as f:
            items = json.load(f)
        if not isinstance(items, list):
            print(f"[ERROR] {src_path} は JSON 配列である必要があります")
            return 1

        prefix = ID_PREFIX_BY_TYPE[genre]
        for idx, raw in enumerate(items, start=1):
            rec = dict(raw)
            rec["id"] = f"{prefix}{idx:04d}"
            rec["mode"] = "creative"
            rec["type"] = genre
            if genre == "kanshi":
                rec["chinese"] = rec.get("original", "")
            else:
                rec["original"] = ""
                rec["chinese"] = ""
                rec["kaeriten"] = ""

            ordered = {k: rec.get(k, "") for k in REQUIRED_KEYS}
            merged.append(ordered)

    OUTPUT_PATH.parent.mkdir(parents=True, exist_ok=True)
    with OUTPUT_PATH.open("w", encoding="utf-8") as f:
        json.dump(merged, f, ensure_ascii=False, indent=2)
        f.write("\n")

    print(f"生成完了: {OUTPUT_PATH} ({len(merged)} 首)")

    errors, warnings = validate_poems(OUTPUT_PATH, strict=strict)
    if warnings:
        print(f"\n警告: {len(warnings)} 件")
        for w in warnings:
            print(f"  [WARN] {w}")
    if errors:
        print(f"\nエラー: {len(errors)} 件")
        for e in errors[:50]:
            print(f"  [ERROR] {e}")
        return 1

    print("\nビルドおよび全検証に合格しました！")
    return 0


def main() -> int:
    parser = argparse.ArgumentParser(description="創作詩データ統合ビルドスクリプト")
    parser.add_argument("--strict", action="store_true", help="検証を厳格モードで実行する")
    args = parser.parse_args()
    return build_poems(strict=args.strict)


if __name__ == "__main__":
    sys.exit(main())
