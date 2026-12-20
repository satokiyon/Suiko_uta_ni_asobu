#!/usr/bin/env python3
"""Google Play ストア向けフィーチャーグラフィック (1024x500 / 24bit RGB PNG) 生成スクリプト"""

from pathlib import Path
from PIL import Image, ImageDraw, ImageFilter, ImageFont

ROOT = Path(__file__).resolve().parent.parent
BG_PATH = ROOT / "assets" / "backgrounds" / "bg_moon_river.png"
EMBLEM_PATH = ROOT / "assets" / "sprites" / "suiko_emblem.png"
TITLE_PATH = ROOT / "assets" / "sprites" / "title_calligraphy.png"
FONT_SERIF = ROOT / "assets" / "fonts" / "ShipporiMincho-Regular.ttf"
FONT_SANS = ROOT / "assets" / "fonts" / "NotoSansCJK-Regular.otf"
OUT_PATH = ROOT / "docs" / "screenshots" / "store" / "feature_graphic.png"

W, H = 1024, 500


def make_cover_background(bg: Image.Image) -> Image.Image:
    """月夜の川背景を 1024x500 にカバー配置し、文字が映える墨ビネットを重ねる"""
    scale = max(W / bg.width, H / bg.height)
    nw = int(round(bg.width * scale))
    nh = int(round(bg.height * scale))
    resized = bg.convert("RGBA").resize((nw, nh), Image.Resampling.LANCZOS)

    # 月と川面のバランスが良い位置でクロップ
    left = (nw - W) // 2
    top = int((nh - H) * 0.35)
    canvas = resized.crop((left, top, left + W, top + H))

    # 全体をやわらかく引き締める墨グラデーションオーバーレイ
    overlay = Image.new("RGBA", (W, H), (0, 0, 0, 0))
    px = overlay.load()
    for y in range(H):
        # 上下端をわずかに締めるビネット
        ny = abs((y / (H - 1)) - 0.5) * 2.0
        v_alpha = int(42 * (ny ** 1.8))
        for x in range(W):
            # 右側のテキスト領域を読みやすくするため、左→右へ穏やかに濃くする
            nx = x / (W - 1)
            base_alpha = int(95 + 58 * (nx ** 1.15))
            a = min(210, base_alpha + v_alpha)
            px[x, y] = (14, 16, 23, a)
    return Image.alpha_composite(canvas, overlay)


def draw_soft_glow(canvas: Image.Image, center: tuple[int, int], radius: int, color: tuple[int, int, int], max_alpha: int) -> Image.Image:
    """背後に柔らかい月光グローを重ねる"""
    glow = Image.new("RGBA", (W, H), (0, 0, 0, 0))
    draw = ImageDraw.Draw(glow)
    cx, cy = center
    draw.ellipse((cx - radius, cy - radius, cx + radius, cy + radius), fill=(*color, max_alpha))
    glow = glow.filter(ImageFilter.GaussianBlur(radius=radius // 2))
    return Image.alpha_composite(canvas, glow)


def draw_drop_shadow(img: Image.Image, offset: tuple[int, int], blur: int, alpha: int) -> tuple[Image.Image, tuple[int, int]]:
    """アルファマスクからドロップシャドウ画像を生成する"""
    pad = blur * 2 + max(abs(offset[0]), abs(offset[1]))
    sw, sh = img.width + pad * 2, img.height + pad * 2
    shadow = Image.new("RGBA", (sw, sh), (0, 0, 0, 0))
    mask = img.split()[3]
    black = Image.new("RGBA", img.size, (8, 9, 14, alpha))
    shadow.paste(black, (pad + offset[0], pad + offset[1]), mask)
    shadow = shadow.filter(ImageFilter.GaussianBlur(radius=blur))
    return shadow, (pad, pad)


def draw_gold_frame(canvas: Image.Image) -> Image.Image:
    """上品な和風の金線フレームを描画する"""
    layer = Image.new("RGBA", (W, H), (0, 0, 0, 0))
    draw = ImageDraw.Draw(layer)
    gold_outer = (196, 158, 86, 130)
    gold_inner = (196, 158, 86, 65)
    draw.rounded_rectangle((18, 18, W - 19, H - 19), radius=14, outline=gold_outer, width=2)
    draw.rounded_rectangle((26, 26, W - 27, H - 27), radius=10, outline=gold_inner, width=1)
    return Image.alpha_composite(canvas, layer)


def draw_gold_divider(canvas: Image.Image, x1: int, x2: int, y: int) -> Image.Image:
    """両端がフェードする金の区切り線を描画する"""
    layer = Image.new("RGBA", (W, H), (0, 0, 0, 0))
    px = layer.load()
    length = max(1, x2 - x1)
    for x in range(x1, x2 + 1):
        t = (x - x1) / length
        # 中央で最大、両端で 0 にフェード
        fade = 1.0 - abs(t - 0.5) * 2.0
        a = int(195 * (fade ** 0.75))
        px[x, y] = (214, 178, 106, a)
        px[x, y + 1] = (214, 178, 106, a // 2)
    return Image.alpha_composite(canvas, layer)


def main() -> None:
    bg = Image.open(BG_PATH)
    emblem = Image.open(EMBLEM_PATH).convert("RGBA")
    title = Image.open(TITLE_PATH).convert("RGBA")

    canvas = make_cover_background(bg)

    # 左側: 白虎紋章の背後に柔らかい月光グローを配置
    emb_w = 296
    emb_h = int(round(emblem.height * (emb_w / emblem.width)))
    emblem_rs = emblem.resize((emb_w, emb_h), Image.Resampling.LANCZOS)
    emb_x = 76
    emb_y = (H - emb_h) // 2 + 4

    canvas = draw_soft_glow(canvas, (emb_x + emb_w // 2, emb_y + emb_h // 2 - 10), 175, (238, 224, 188), 46)
    emb_shadow, (sp_x, sp_y) = draw_drop_shadow(emblem_rs, (0, 8), 14, 150)
    canvas.alpha_composite(emb_shadow, (emb_x - sp_x, emb_y - sp_y))
    canvas.alpha_composite(emblem_rs, (emb_x, emb_y))

    # 右側エリア中心 X
    right_center_x = 678

    # 筆文字タイトルロゴ
    title_w = 516
    title_h = int(round(title.height * (title_w / title.width)))
    title_rs = title.resize((title_w, title_h), Image.Resampling.LANCZOS)
    title_x = right_center_x - title_w // 2
    title_y = 92

    title_shadow, (tp_x, tp_y) = draw_drop_shadow(title_rs, (0, 6), 12, 190)
    canvas.alpha_composite(title_shadow, (title_x - tp_x, title_y - tp_y))
    canvas.alpha_composite(title_rs, (title_x, title_y))

    # 金の装飾ライン
    canvas = draw_gold_divider(canvas, right_center_x - 240, right_center_x + 240, 224)

    # キャッチコピー（明朝体）
    txt_layer = Image.new("RGBA", (W, H), (0, 0, 0, 0))
    draw = ImageDraw.Draw(txt_layer)

    font_copy = ImageFont.truetype(str(FONT_SERIF), 26)
    font_sub = ImageFont.truetype(str(FONT_SERIF), 20)
    font_chip = ImageFont.truetype(str(FONT_SANS), 17)

    line1 = "古今の漢詩・和歌・川柳・俳句と創作詩を、"
    line2 = "ゆったりとした調べと音声朗読で"

    for idx, text in enumerate([line1, line2]):
        bbox = draw.textbbox((0, 0), text, font=font_copy)
        tw = bbox[2] - bbox[0]
        tx = right_center_x - tw // 2
        ty = 248 + idx * 40
        # 視認性向上の微細な影
        draw.text((tx + 1, ty + 2), text, font=font_copy, fill=(8, 10, 14, 210))
        draw.text((tx, ty), text, font=font_copy, fill=(246, 240, 228, 255))

    # 特徴チップ（3種）
    chips = ["縦書き・返り点", "名作323首＋AI創作", "和風BGM・TTS朗読"]
    chip_pad_x = 18
    chip_h = 36
    chip_gap = 12
    chip_widths = []
    for c in chips:
        bb = draw.textbbox((0, 0), c, font=font_chip)
        chip_widths.append((bb[2] - bb[0]) + chip_pad_x * 2)

    total_cw = sum(chip_widths) + chip_gap * (len(chips) - 1)
    cx = right_center_x - total_cw // 2
    cy = 358

    for c, cw in zip(chips, chip_widths):
        draw.rounded_rectangle(
            (cx, cy, cx + cw, cy + chip_h),
            radius=18,
            fill=(24, 22, 20, 195),
            outline=(198, 160, 88, 175),
            width=1,
        )
        bb = draw.textbbox((0, 0), c, font=font_chip)
        tw = bb[2] - bb[0]
        th = bb[3] - bb[1]
        draw.text(
            (cx + (cw - tw) // 2, cy + (chip_h - th) // 2 - bb[1]),
            c,
            font=font_chip,
            fill=(238, 225, 198, 255),
        )
        cx += cw + chip_gap

    # さりげないサブ表記
    sub_text = "— 水墨画と季節の演出で味わう詩歌鑑賞アプリ —"
    sbb = draw.textbbox((0, 0), sub_text, font=font_sub)
    sw = sbb[2] - sbb[0]
    draw.text((right_center_x - sw // 2 + 1, 414), sub_text, font=font_sub, fill=(8, 10, 14, 190))
    draw.text((right_center_x - sw // 2, 412), sub_text, font=font_sub, fill=(212, 184, 128, 235))

    canvas = Image.alpha_composite(canvas, txt_layer)
    canvas = draw_gold_frame(canvas)

    # Google Play 要件: 透過なし 24bit RGB PNG (1024x500)
    OUT_PATH.parent.mkdir(parents=True, exist_ok=True)
    final_rgb = canvas.convert("RGB")
    final_rgb.save(OUT_PATH, format="PNG", optimize=True)
    print(f"SAVED: {OUT_PATH} ({final_rgb.width}x{final_rgb.height}, mode={final_rgb.mode}, {OUT_PATH.stat().st_size / 1024:.1f} KB)")


if __name__ == "__main__":
    main()
