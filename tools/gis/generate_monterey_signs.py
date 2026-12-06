#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""
生成 Monterey · Cannery Row 电影级商业街专用高精 PBR 贴图：
  1. assets/monterey/textures/signs/signboard_atlas.png (2048x2048, 4x4=16 种加州复古海滨商业招牌)
  2. assets/monterey/textures/signs/signboard_emissive.png (2048x2048, 对应文字与灯框夜间自发光遮罩)
  3. assets/monterey/textures/paver/paver_diff.png / paver_nor.png / paver_rough.png (1024x1024 石板地砖铺装)
"""

import math
import os
import random
import numpy as np
from PIL import Image, ImageDraw, ImageFont, ImageFilter

REPO_ROOT = r"D:\chatgpt_L\godot-moto-large-map"
SIGN_DIR = os.path.join(REPO_ROOT, "assets", "monterey", "textures", "signs")
PAVER_DIR = os.path.join(REPO_ROOT, "assets", "monterey", "textures", "paver")


def load_font(size: int, bold: bool = True):
    candidates = [
        r"C:\Windows\Fonts\georgia.ttf" if not bold else r"C:\Windows\Fonts\georgiab.ttf",
        r"C:\Windows\Fonts\arialbd.ttf" if bold else r"C:\Windows\Fonts\arial.ttf",
        r"C:\Windows\Fonts\impact.ttf",
        r"C:\Windows\Fonts\segoeui.ttf",
    ]
    for path in candidates:
        if os.path.exists(path):
            try:
                return ImageFont.truetype(path, size)
            except Exception:
                pass
    return ImageFont.load_default()


def generate_signboard_atlas():
    os.makedirs(SIGN_DIR, exist_ok=True)
    size = 2048
    cell = size // 4  # 512x512 per tile
    diff = Image.new("RGB", (size, size), (24, 24, 28))
    emis = Image.new("RGB", (size, size), (0, 0, 0))
    dd = ImageDraw.Draw(diff)
    ed = ImageDraw.Draw(emis)

    # 16 款高级复古加州海湾商铺招牌（横招与竖招兼容排版）
    # (背景色, 边框色, 主字色, 副字色, 主标题, 副标题, 发光强度系数)
    signs = [
        ((138, 28, 30), (242, 198, 118), (255, 244, 214), (255, 196, 116), "CANNERY", "SEAFOOD GRILL", 1.0),
        ((22, 46, 78), (226, 184, 108), (255, 240, 198), (156, 214, 242), "MONTEREY", "BAY COFFEE", 0.95),
        ((28, 66, 52), (235, 206, 138), (252, 244, 220), (192, 232, 198), "PACIFIC", "BREWERY", 0.9),
        ((164, 62, 26), (255, 218, 146), (255, 246, 224), (255, 208, 132), "WHARF", "OYSTER BAR", 1.0),
        ((38, 30, 56), (222, 172, 235), (255, 232, 246), (178, 216, 255), "AQUARIUM", "BOOKS & ART", 0.85),
        ((26, 78, 92), (244, 212, 142), (255, 248, 230), (168, 234, 240), "SURF &", "DIVE SHOP", 0.95),
        ((118, 38, 48), (246, 208, 134), (255, 242, 216), (255, 198, 152), "OLD ROW", "WINE CELLAR", 0.9),
        ((46, 56, 36), (232, 202, 128), (255, 244, 214), (218, 232, 174), "COASTAL", "BAKERY", 0.9),
        ((24, 34, 48), (250, 182, 86), (255, 236, 196), (255, 168, 82), "HARBOR", "MOTO CLUB", 1.0),
        ((152, 44, 34), (252, 224, 158), (255, 248, 228), (255, 212, 136), "PIER 19", "CHOWDER", 0.95),
        ((32, 54, 74), (238, 196, 120), (248, 244, 232), (166, 212, 244), "DEL MONTE", "GALLERY", 0.85),
        ((96, 46, 26), (248, 206, 132), (255, 244, 218), (242, 196, 126), "ROASTERY", "ESPRESSO", 0.95),
        ((26, 58, 62), (242, 214, 142), (255, 246, 222), (164, 236, 218), "SEA OTTER", "OUTFITTERS", 0.9),
        ((126, 32, 54), (255, 212, 148), (255, 240, 224), (255, 182, 196), "SUNSET", "JAZZ LOUNGE", 1.0),
        ((44, 42, 38), (242, 194, 96), (255, 238, 192), (234, 192, 114), "CANNERY", "GENERAL CO.", 0.85),
        ((18, 62, 88), (255, 210, 124), (255, 246, 222), (146, 220, 255), "BAYVIEW", "ICE CREAM", 0.95),
    ]

    f_main = load_font(78, bold=True)
    f_sub = load_font(42, bold=True)
    f_tag = load_font(26, bold=False)

    for idx, (bg, border, fg, sub_fg, t1, t2, glow_k) in enumerate(signs):
        gx, gy = idx % 4, idx // 4
        x0, y0 = gx * cell, gy * cell
        x1, y1 = x0 + cell, y0 + cell

        # 深色金属外框 + 牌面底色
        dd.rectangle([x0, y0, x1 - 1, y1 - 1], fill=(28, 30, 34))
        dd.rectangle([x0 + 16, y0 + 16, x1 - 17, y1 - 17], fill=bg, outline=border, width=10)
        dd.rectangle([x0 + 34, y0 + 34, x1 - 35, y1 - 35], outline=border, width=3)

        # 灯箱漫反射底光（夜晚招牌整体柔和通亮，边框和文字更亮）
        bg_em = tuple(int(c * 0.55 * glow_k) for c in bg)
        bd_em = tuple(int(c * 0.88 * glow_k) for c in border)
        ed.rectangle([x0 + 18, y0 + 18, x1 - 19, y1 - 19], fill=bg_em, outline=bd_em, width=8)

        # 装饰水平分隔线与复古菱形点
        cy = y0 + cell // 2 + 24
        dd.line([x0 + 58, cy, x1 - 58, cy], fill=border, width=4)
        ed.line([x0 + 58, cy, x1 - 58, cy], fill=bd_em, width=4)

        # 顶部复古字标
        top_txt = "EST. 1928 · MONTEREY"
        tb = dd.textbbox((0, 0), top_txt, font=f_tag)
        tw = tb[2] - tb[0]
        dd.text((x0 + (cell - tw) // 2, y0 + 58), top_txt, fill=border, font=f_tag)
        ed.text((x0 + (cell - tw) // 2, y0 + 58), top_txt, fill=bd_em, font=f_tag)

        # 主标题自动适配宽度居中（绝不压边框！）
        sz1 = 76
        f1 = load_font(sz1, bold=True)
        b1 = dd.textbbox((0, 0), t1, font=f1)
        while (b1[2] - b1[0]) > cell - 110 and sz1 > 40:
            sz1 -= 4
            f1 = load_font(sz1, bold=True)
            b1 = dd.textbbox((0, 0), t1, font=f1)
        w1, h1 = b1[2] - b1[0], b1[3] - b1[1]
        tx1 = x0 + (cell - w1) // 2
        ty1 = y0 + 148 + (76 - sz1) // 2
        dd.text((tx1 + 4, ty1 + 4), t1, fill=(18, 16, 18), font=f1)
        dd.text((tx1, ty1), t1, fill=fg, font=f1)
        ed.text((tx1, ty1), t1, fill=tuple(int(c * glow_k) for c in fg), font=f1)

        # 副标题居中
        b2 = dd.textbbox((0, 0), t2, font=f_sub)
        w2 = b2[2] - b2[0]
        tx2 = x0 + (cell - w2) // 2
        ty2 = y0 + 314
        dd.text((tx2 + 2, ty2 + 2), t2, fill=(18, 16, 18), font=f_sub)
        dd.text((tx2, ty2), t2, fill=sub_fg, font=f_sub)
        ed.text((tx2, ty2), t2, fill=tuple(int(c * 0.92 * glow_k) for c in sub_fg), font=f_sub)

        # 四角铆钉/灯珠
        for rx in (x0 + 50, x1 - 50):
            for ry in (y0 + 50, y1 - 50):
                dd.ellipse([rx - 7, ry - 7, rx + 7, ry + 7], fill=border)
                ed.ellipse([rx - 6, ry - 6, rx + 6, ry + 6], fill=bd_em)

    # 给自发光加一点点柔光辉晕，模拟灯箱亚克力漫散射
    emis_soft = emis.filter(ImageFilter.GaussianBlur(radius=3.0))
    emis_arr = np.clip(np.asarray(emis, dtype=np.float32) * 0.85 + np.asarray(emis_soft, dtype=np.float32) * 0.45, 0, 255).astype(np.uint8)
    emis_out = Image.fromarray(emis_arr, "RGB")

    diff_path = os.path.join(SIGN_DIR, "signboard_atlas.png")
    emis_path = os.path.join(SIGN_DIR, "signboard_emissive.png")
    diff.save(diff_path, optimize=True)
    emis_out.save(emis_path, optimize=True)
    print(f"[SIGNS] 已生成 2K 商业招牌图集 -> {diff_path} & {emis_path}")


def generate_sidewalk_paver():
    """生成 1024x1024 商业街暖灰石板地砖 PBR（Albedo + Normal + Roughness）"""
    os.makedirs(PAVER_DIR, exist_ok=True)
    w, h = 1024, 1024
    rng = np.random.default_rng(42)

    # 8x16 错缝长条石板砖
    rows, cols = 16, 8
    tile_h = h // rows
    tile_w = w // cols
    grout = 4

    height_map = np.ones((h, w), dtype=np.float32) * 0.82
    albedo = np.zeros((h, w, 3), dtype=np.float32)
    rough = np.ones((h, w), dtype=np.float32) * 0.62

    # 细微石材颗粒噪声
    grain = rng.normal(0.0, 1.0, (h, w)).astype(np.float32)
    grain_img = Image.fromarray(np.clip(128 + grain * 28, 0, 255).astype(np.uint8)).filter(ImageFilter.GaussianBlur(1.2))
    grain_s = (np.asarray(grain_img, dtype=np.float32) - 128.0) / 128.0

    for r in range(rows):
        y0 = r * tile_h
        y1 = y0 + tile_h
        shift = (tile_w // 2) if (r % 2 == 1) else 0
        for c in range(-1, cols + 1):
            x0 = c * tile_w + shift
            x1 = x0 + tile_w
            cx0, cx1 = max(0, x0), min(w, x1)
            if cx0 >= cx1:
                continue
            # 每块石板独立暖灰/微褐自然色差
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

            # 砖缝压暗与凹陷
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

    # Sobel 法线贴图（周期无缝）
    hx = np.roll(height_map, -1, axis=1) - np.roll(height_map, 1, axis=1)
    hy = np.roll(height_map, -1, axis=0) - np.roll(height_map, 1, axis=0)
    strength = 4.2
    nx = -hx * strength
    ny = -hy * strength
    nz = np.ones_like(height_map)
    inv = 1.0 / np.sqrt(nx * nx + ny * ny + nz * nz)
    nor = np.stack([(nx * inv * 0.5 + 0.5), (ny * inv * 0.5 + 0.5), (nz * inv * 0.5 + 0.5)], axis=-1)

    Image.fromarray((albedo * 255).astype(np.uint8), "RGB").save(os.path.join(PAVER_DIR, "paver_diff.png"), optimize=True)
    Image.fromarray((nor * 255).astype(np.uint8), "RGB").save(os.path.join(PAVER_DIR, "paver_nor.png"), optimize=True)
    Image.fromarray((rough * 255).astype(np.uint8), "L").save(os.path.join(PAVER_DIR, "paver_rough.png"), optimize=True)
    print(f"[PAVER] 已生成 1K 石板地砖 PBR 贴图 -> {PAVER_DIR}")


if __name__ == "__main__":
    generate_signboard_atlas()
    generate_sidewalk_paver()
