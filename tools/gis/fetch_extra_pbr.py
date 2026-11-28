#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""
补充下载 Poly Haven CC0 2K 写实建筑 PBR 材质（粉刷墙面、瓦片屋顶、海湾岩石），
并合并更新 .runtime/monterey/textures/textures_manifest.json。
"""

import json
import os
import requests

TEX_DIR = r"D:\chatgpt_L\godot-moto-large-map\.runtime\monterey\textures"
MANIFEST_PATH = os.path.join(TEX_DIR, "textures_manifest.json")

EXTRA_CANDIDATES = {
    "stucco": ["painted_plaster_wall", "rough_plasterbrick_05", "beige_wall_001"],
    "roof_tiles": ["roof_slates_02", "clay_roof_tiles", "terracotta_tiles"],
    "coastal_rock": ["coastal_rock_01", "rock_face_03", "aerial_rocks_02"],
}


def main():
    os.makedirs(TEX_DIR, exist_ok=True)
    manifest = {}
    if os.path.exists(MANIFEST_PATH):
        with open(MANIFEST_PATH, "r", encoding="utf-8") as f:
            manifest = json.load(f)

    headers = {"User-Agent": "MontereyMotoGIS/1.0"}
    for role, ids in EXTRA_CANDIDATES.items():
        if role in manifest:
            print(f"[PBR] 已存在 {role}，跳过")
            continue
        for asset_id in ids:
            r = requests.get(f"https://api.polyhaven.com/files/{asset_id}", headers=headers, timeout=15)
            if r.status_code != 200:
                continue
            data = r.json()
            role_dir = os.path.join(TEX_DIR, role)
            os.makedirs(role_dir, exist_ok=True)
            saved = {}
            for channel, aliases in [
                ("diff", ["Diffuse", "diff"]),
                ("nor", ["nor_gl", "NormalGL"]),
                ("rough", ["Rough", "rough", "arm"]),
            ]:
                for al in aliases:
                    if al in data and isinstance(data[al], dict):
                        res_key = "2k" if "2k" in data[al] else ("1k" if "1k" in data[al] else None)
                        if res_key:
                            fmt = "jpg" if "jpg" in data[al][res_key] else ("png" if "png" in data[al][res_key] else None)
                            if fmt and "url" in data[al][res_key][fmt]:
                                url = data[al][res_key][fmt]["url"]
                                ext = ".jpg" if fmt == "jpg" else ".png"
                                outp = os.path.join(role_dir, f"{role}_{channel}{ext}")
                                if not os.path.exists(outp):
                                    b = requests.get(url, headers=headers, timeout=30).content
                                    with open(outp, "wb") as bf:
                                        bf.write(b)
                                saved[channel] = outp
                                break
            if "diff" in saved:
                manifest[role] = {"asset_id": asset_id, "license": "CC0 (Poly Haven)", "files": saved}
                print(f"[PBR] 下载成功 {role} <= {asset_id}: {list(saved.keys())}")
                break

    with open(MANIFEST_PATH, "w", encoding="utf-8") as f:
        json.dump(manifest, f, indent=2, ensure_ascii=False)
    print(f"[PBR] 清单总计 {len(manifest)} 套 2K 材质")


if __name__ == "__main__":
    main()
