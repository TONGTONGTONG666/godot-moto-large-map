#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""生成 Cannery Row 商铺和跨街拱门的灯箱图集。使用 --paver 可单独生成石板铺装贴图。"""

import argparse
import os
from functools import lru_cache
from pathlib import Path

REPO_ROOT = Path(__file__).resolve().parents[2]
SIGN_DIR = REPO_ROOT / "assets" / "monterey" / "textures" / "signs"
PAVER_DIR = SIGN_DIR.parent / "paver"

SIGN_CELL = (1024, 320)
SIGN_PANELS = {
    "shop": (20, 40, 864, 240),
    "projecting": (906, 31, 112, 258),
    "arch": (26, 52, 972, 216),
}
SHOP_SIGNS = (
    ("CANNERY", "SEAFOOD GRILL"), ("MONTEREY", "BAY COFFEE"),
    ("PACIFIC", "BREWERY"), ("WHARF", "OYSTER BAR"),
    ("AQUARIUM", "BOOKS & ART"), ("SURF &", "DIVE SHOP"),
    ("OLD ROW", "WINE CELLAR"), ("COASTAL", "BAKERY"),
    ("HARBOR", "MOTO CLUB"), ("PIER 19", "CHOWDER"),
    ("DEL MONTE", "GALLERY"), ("ROASTERY", "ESPRESSO"),
    ("SEA OTTER", "OUTFITTERS"), ("SUNSET", "JAZZ LOUNGE"),
)
ARCH_SIGNS = ("CANNERY ROW · MONTEREY", "MONTEREY BAY · WATERFRONT")
PALETTES = (
    ((19, 49, 78), (199, 151, 79), (255, 238, 199), (157, 222, 245)),
    ((88, 25, 41), (205, 145, 97), (255, 236, 209), (255, 182, 144)),
    ((17, 70, 58), (222, 173, 87), (255, 232, 171), (166, 237, 195)),
    ((151, 60, 40), (249, 178, 106), (255, 243, 214), (255, 196, 139)),
)


@lru_cache(maxsize=256)
def load_font(size, serif):
    from PIL import ImageFont

    fonts = Path(os.environ.get("SystemRoot", r"C:\Windows")) / "Fonts"
    for path in (str(fonts / ("georgiab.ttf" if serif else "arialbd.ttf")),
                 "DejaVuSerif-Bold.ttf" if serif else "DejaVuSans-Bold.ttf"):
        try:
            return ImageFont.truetype(path, size)
        except OSError:
            continue
    raise OSError("缺少用于绘制招牌的粗体字体")


def draw_centered_text(draw, glow, text, center, max_width, max_size, ink, light, serif):
    for size in range(max_size, 7, -2):
        font = load_font(size, serif)
        left, top, right, bottom = font.getbbox(text)
        if right - left <= max_width:
            break
    x = round(center[0] - (left + right) / 2)
    y = round(center[1] - (top + bottom) / 2)
    draw.text((x + 2, y + 3), text, font=font, fill=(20, 17, 16))
    draw.text((x, y), text, font=font, fill=ink)
    glow.text((x, y), text, font=font, fill=light)


def render_sign(panel, title, subtitle, palette):
    from PIL import Image, ImageChops, ImageDraw, ImageFilter

    _, _, width, height = SIGN_PANELS[panel]
    w, h = width * 2, height * 2
    bg, metal, cream, accent = palette
    color = Image.new("RGB", (w, h))
    emit = Image.new("RGB", (w, h))
    draw, glow = ImageDraw.Draw(color), ImageDraw.Draw(emit)
    for y in range(h):
        falloff = 1.0 - abs(y / (h - 1) - 0.42)
        draw.line((0, y, w, y), tuple(round(channel * (.76 + .36 * falloff)) for channel in bg))
        glow.line((0, y, w, y), tuple(round(channel * (.23 + .20 * falloff)) for channel in bg))

    for inset, radius, stroke, ink in ((6, 20, 10, (39, 30, 25)), (17, 16, 5, metal), (29, 11, 2, metal)):
        draw.rounded_rectangle((inset, inset, w - 1 - inset, h - 1 - inset),
                               radius, outline=ink, width=stroke)
    glow.rounded_rectangle((18, 18, w - 19, h - 19), 16, outline=accent, width=4)
    for x in (42, w - 42):
        for y in (41, h - 41):
            draw.ellipse((x - 4, y - 4, x + 4, y + 4), fill=metal)
            glow.ellipse((x - 3, y - 3, x + 3, y + 3), fill=accent)

    if panel == "arch":
        draw_centered_text(draw, glow, title, (w / 2, h * .50), w - 186, 136, cream, cream, True)
        line_y = round(h * .74)
    elif panel == "projecting":
        title_words = title.split()
        lines = title_words + subtitle.split()
        for index, line in enumerate(lines):
            y = h * (.22 + .56 * (index + .5) / len(lines))
            primary = index < len(title_words)
            draw_centered_text(draw, glow, line, (w / 2, y), w - 70, 49,
                               cream if primary else metal, cream if primary else accent, primary)
        line_y = round(h * .83)
    else:
        draw_centered_text(draw, glow, title, (w / 2, h * .39), w - 140, 170, cream, cream, True)
        draw_centered_text(draw, glow, subtitle, (w / 2, h * .75), w - 180, 70, cream, accent, False)
        line_y = round(h * .60)

    mid = w // 2
    for canvas, ink in ((draw, metal), (glow, accent)):
        canvas.line((w * .24, line_y, mid - 19, line_y), fill=ink, width=2)
        canvas.line((mid + 19, line_y, w * .76, line_y), fill=ink, width=2)
        canvas.polygon(((mid - 9, line_y), (mid, line_y - 5),
                        (mid + 9, line_y), (mid, line_y + 5)), fill=ink)

    bloom = emit.filter(ImageFilter.GaussianBlur(7))
    emit = ImageChops.screen(emit, ImageChops.blend(Image.new("RGB", emit.size), bloom, .43))
    return tuple(image.resize((width, height), Image.Resampling.LANCZOS) for image in (color, emit))


def generate_signboard_atlas():
    from PIL import Image

    SIGN_DIR.mkdir(parents=True, exist_ok=True)
    cell_w, cell_h = SIGN_CELL
    atlas_size = (4 * cell_w, 4 * cell_h)
    color = Image.new("RGB", atlas_size, (39, 30, 25))
    emission = Image.new("RGB", atlas_size)
    for tile in range(len(SHOP_SIGNS) + len(ARCH_SIGNS)):
        if tile < len(SHOP_SIGNS):
            title, subtitle = SHOP_SIGNS[tile]
            panels = ("shop", "projecting")
            palette = PALETTES[tile % len(PALETTES)]
        else:
            arch = tile - len(SHOP_SIGNS)
            title, subtitle = ARCH_SIGNS[arch], ""
            panels = ("arch",)
            palette = PALETTES[arch * 2]
        for panel in panels:
            left, top, _, _ = SIGN_PANELS[panel]
            offset = (tile % 4 * cell_w + left, tile // 4 * cell_h + top)
            painted, lit = render_sign(panel, title, subtitle, palette)
            color.paste(painted, offset)
            emission.paste(lit, offset)

    color.save(SIGN_DIR / "signboard_atlas.png", optimize=True)
    emission.save(SIGN_DIR / "signboard_emissive.png", optimize=True)
    print(f"[SIGNS] 已生成 {atlas_size[0]}×{atlas_size[1]} 招牌与发光图集 -> {SIGN_DIR}")


def generate_sidewalk_paver():
    """生成 1024×1024 商业街暖灰石板铺装的颜色、法线与粗糙度贴图。"""
    import numpy as np
    from PIL import Image, ImageFilter

    PAVER_DIR.mkdir(parents=True, exist_ok=True)
    w, h = 1024, 1024
    rng = np.random.default_rng(42)

    # 八列十六行错缝长条石板砖。
    rows, cols = 16, 8
    tile_h = h // rows
    tile_w = w // cols
    grout = 4

    height_map = np.ones((h, w), dtype=np.float32) * 0.82
    albedo = np.zeros((h, w, 3), dtype=np.float32)
    rough = np.ones((h, w), dtype=np.float32) * 0.62

    grain = rng.normal(0.0, 1.0, (h, w)).astype(np.float32)
    grain_img = Image.fromarray(np.clip(128 + grain * 28, 0, 255).astype(np.uint8)).filter(ImageFilter.GaussianBlur(1.2))
    grain_s = (np.asarray(grain_img, dtype=np.float32) - 128.0) / 128.0

    for row in range(rows):
        y0 = row * tile_h
        y1 = y0 + tile_h
        shift = (tile_w // 2) if (row % 2 == 1) else 0
        for col in range(-1, cols + 1):
            x0 = col * tile_w + shift
            x1 = x0 + tile_w
            cx0, cx1 = max(0, x0), min(w, x1)
            if cx0 >= cx1:
                continue
            tint = rng.uniform(-0.07, 0.07)
            warm = rng.uniform(-0.02, 0.03)
            base_r = np.clip(0.56 + tint + warm, 0.35, 0.78)
            base_g = np.clip(0.54 + tint + warm * 0.5, 0.34, 0.76)
            base_b = np.clip(0.51 + tint - warm * 0.3, 0.32, 0.72)
            tile_rough = rng.uniform(0.46, 0.66)
            albedo[y0:y1, cx0:cx1, 0] = base_r
            albedo[y0:y1, cx0:cx1, 1] = base_g
            albedo[y0:y1, cx0:cx1, 2] = base_b
            rough[y0:y1, cx0:cx1] = tile_rough
            height_map[y0:y1, cx0:cx1] = rng.uniform(0.76, 0.88)

            if y0 + grout < h:
                height_map[y0:y0 + grout, cx0:cx1] = 0.25
                albedo[y0:y0 + grout, cx0:cx1] *= 0.48
                rough[y0:y0 + grout, cx0:cx1] = 0.92
            if 0 <= x0 < w:
                gx1 = min(w, x0 + grout)
                height_map[y0:y1, x0:gx1] = 0.25
                albedo[y0:y1, x0:gx1] *= 0.48
                rough[y0:y1, x0:gx1] = 0.92

    albedo = np.clip(albedo + grain_s[:, :, None] * 0.06, 0.0, 1.0)
    height_map = np.clip(height_map + grain_s * 0.06, 0.0, 1.0)
    rough = np.clip(rough + grain_s * 0.08, 0.22, 0.96)

    # 首尾相接的高度差分保持纹理可平铺。
    hx = np.roll(height_map, -1, axis=1) - np.roll(height_map, 1, axis=1)
    hy = np.roll(height_map, -1, axis=0) - np.roll(height_map, 1, axis=0)
    nx = -hx * 4.2
    ny = -hy * 4.2
    inv = 1.0 / np.sqrt(nx * nx + ny * ny + 1.0)
    nor = np.stack([(nx * inv * 0.5 + 0.5), (ny * inv * 0.5 + 0.5), (inv * 0.5 + 0.5)], axis=-1)

    Image.fromarray((albedo * 255).astype(np.uint8), "RGB").save(PAVER_DIR / "paver_diff.png", optimize=True)
    Image.fromarray((nor * 255).astype(np.uint8), "RGB").save(PAVER_DIR / "paver_nor.png", optimize=True)
    Image.fromarray((rough * 255).astype(np.uint8), "L").save(PAVER_DIR / "paver_rough.png", optimize=True)
    print(f"[PAVER] 已生成石板铺装贴图 -> {PAVER_DIR}")


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--paver", action="store_true", help="只生成石板铺装贴图")
    if parser.parse_args().paver:
        generate_sidewalk_paver()
    else:
        generate_signboard_atlas()
