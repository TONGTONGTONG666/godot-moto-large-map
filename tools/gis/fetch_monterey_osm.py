#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""
拉取加州 Monterey · Cannery Row 真实 OpenStreetMap (OSM) 矢量数据（含道路、车道、单行/禁转、
红绿灯、建筑轮廓、海岸线），并保存至仓库 .runtime/monterey/raw/monterey_osm.json。
"""

import json
import os
import sys
import requests

# 默认锁定 Monterey Cannery Row 核心滨海街区及合法回路包围盒（南、西、北、东）
DEFAULT_BBOX = (36.610, -121.908, 36.622, -121.892)
RAW_DIR = r"D:\chatgpt_L\godot-moto-large-map\.runtime\monterey\raw"

OVERPASS_MIRRORS = [
    "https://overpass-api.de/api/interpreter",
    "https://lz4.overpass-api.de/api/interpreter",
    "https://overpass.kumi.systems/api/interpreter",
]


def build_query(bbox):
    south, west, north, east = bbox
    coast_bbox = (south - 0.002, west - 0.002, north + 0.002, east + 0.002)
    b = f"{south},{west},{north},{east}"
    cb = f"{coast_bbox[0]},{coast_bbox[1]},{coast_bbox[2]},{coast_bbox[3]}"
    return f"""[out:json][timeout:40];
(
  way["highway"]({b});
  way["building"]({b});
  way["natural"="coastline"]({cb});
  way["leisure"~"park|pier"]({b});
  way["man_made"="pier"]({b});
  node["highway"~"traffic_signals|stop|crossing"]({b});
  relation["type"="restriction"]({b});
);
(._;>;);
out body;
"""


def main():
    os.makedirs(RAW_DIR, exist_ok=True)
    out_path = os.path.join(RAW_DIR, "monterey_osm.json")
    query = build_query(DEFAULT_BBOX)
    headers = {
        "User-Agent": "MontereyMotoRealCity/1.0 (+local-godot-gis)",
        "Accept": "application/json",
    }

    last_err = None
    for url in OVERPASS_MIRRORS:
        try:
            print(f"[OSM] 正在请求 {url} ...")
            resp = requests.post(url, data={"data": query}, headers=headers, timeout=50)
            print(f"[OSM] 状态码={resp.status_code}, 字节数={len(resp.content)}")
            if resp.status_code == 200 and len(resp.content) > 2000:
                data = resp.json()
                with open(out_path, "w", encoding="utf-8") as f:
                    json.dump(data, f, ensure_ascii=False)
                els = data.get("elements", [])
                ways = [e for e in els if e.get("type") == "way"]
                nodes = [e for e in els if e.get("type") == "node"]
                rels = [e for e in els if e.get("type") == "relation"]
                hw = [w for w in ways if "highway" in w.get("tags", {})]
                bld = [w for w in ways if "building" in w.get("tags", {})]
                coast = [w for w in ways if w.get("tags", {}).get("natural") == "coastline"]
                sigs = [n for n in nodes if n.get("tags", {}).get("highway") in ("traffic_signals", "stop")]
                print(
                    f"[OSM] 拉取成功 -> {out_path}\n"
                    f"      总要素={len(els)} | 道路={len(hw)} | 建筑={len(bld)} | "
                    f"海岸线={len(coast)} | 信号/停牌={len(sigs)} | 转向限制={len(rels)}"
                )
                return 0
            last_err = f"HTTP {resp.status_code}: {resp.text[:200]}"
        except Exception as exc:
            last_err = str(exc)
            print(f"[OSM] 镜像失败 ({url}): {exc}")

    print(f"[OSM] 全部镜像请求失败: {last_err}", file=sys.stderr)
    return 1


if __name__ == "__main__":
    sys.exit(main())
