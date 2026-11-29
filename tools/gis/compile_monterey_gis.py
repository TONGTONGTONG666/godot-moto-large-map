#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""
Monterey · Cannery Row 多源真实 GIS 数据编译器（离线权威源）

融合三套真实公开数据源：
  1. USGS 3DEP 1 米 LiDAR DEM（EPSG:26910 / UTM 10N，NAVD88 高程）
  2. OpenStreetMap (OSM) 道路/车道/单行/红绿灯/海岸线/建筑标签
  3. Overture Maps 高精度建筑底面与高度/层数属性

全部统一投影至 UTM 10N，再以 Cannery Row 核心街口为局部米制原点
转换为 Godot 右手坐标系（+X 东, +Y 上, -Z 北），输出同一份权威数据
喂给 Blender 自动化建城、Godot 路面/简碰、智能车流与地平线约战系统：
  - .runtime/monterey/compiled/manifest.json
  - .runtime/monterey/compiled/lanes.json
  - .runtime/monterey/compiled/buildings.json
  - .runtime/monterey/compiled/terrain_grid.json
  - assets/monterey/data/monterey_world_data.json  (供 Godot 运行时直接读取)
"""

import json
import math
import os
import sys
from collections import defaultdict

import numpy as np
import rasterio
from pyproj import Transformer
from shapely.geometry import LineString, Polygon, Point, box as shapely_box
from shapely.ops import polygonize, unary_union

REPO_ROOT = r"D:\chatgpt_L\godot-moto-large-map"
RAW_DIR = os.path.join(REPO_ROOT, ".runtime", "monterey", "raw")
COMPILED_DIR = os.path.join(REPO_ROOT, ".runtime", "monterey", "compiled")
GODOT_DATA_DIR = os.path.join(REPO_ROOT, "assets", "monterey", "data")

# Monterey Cannery Row 核心坐标原点（700 Cannery Row 附近，紧邻蒙特雷湾与跨街栈桥）
ORIGIN_LAT = 36.6164
ORIGIN_LON = -121.9006

# 160m 分块网格大小（控制单个 GLB 体积与 Draw Call）
CHUNK_SIZE = 160.0
# 核心精装范围（以原点为中心，覆盖 Cannery Row 400-600m 主街 + Wave St / Foam St 合法回路 + 海湾）
CORE_HALF_EXTENT_X = 560.0
CORE_HALF_EXTENT_Z = 560.0
# 地形高程网格步长（2 米精度，直接从 1 米 USGS LiDAR 采样，足够平滑且文件轻巧）
TERRAIN_STEP = 4.0
TERRAIN_HALF_EXTENT = 640.0

DRIVABLE_HIGHWAYS = {
    "primary", "primary_link",
    "secondary", "secondary_link",
    "tertiary", "tertiary_link",
    "residential", "unclassified", "service",
}

DEFAULT_LANES_AND_WIDTH = {
    "primary": (2, 7.6, 55.0),
    "secondary": (2, 7.4, 50.0),
    "tertiary": (2, 7.0, 45.0),
    "residential": (2, 6.4, 40.0),
    "unclassified": (2, 6.4, 40.0),
    "service": (1, 4.6, 30.0),
}


class GeoProjector:
    """WGS84 <-> UTM 10N <-> Godot 局部米制坐标 (+X东, +Y上, -Z北)"""

    def __init__(self, origin_lat: float, origin_lon: float, dem_path: str):
        self.wgs_to_utm = Transformer.from_crs("EPSG:4326", "EPSG:32610", always_xy=True)
        self.origin_e, self.origin_n = self.wgs_to_utm.transform(origin_lon, origin_lat)
        self.dem = rasterio.open(dem_path)
        self.dem_crs = str(self.dem.crs)
        self.utm_to_dem = (
            Transformer.from_crs("EPSG:32610", self.dem.crs, always_xy=True)
            if self.dem.crs and self.dem.crs.to_epsg() != 32610
            else None
        )
        self.band = self.dem.read(1)
        self.nodata = self.dem.nodata

    def lonlat_to_local_xz(self, lon: float, lat: float):
        e, n = self.wgs_to_utm.transform(lon, lat)
        return float(e - self.origin_e), float(-(n - self.origin_n))

    def sample_elevation(self, x: float, z: float) -> float:
        e = self.origin_e + x
        n = self.origin_n - z
        if self.utm_to_dem is not None:
            e, n = self.utm_to_dem.transform(e, n)
        row, col = self.dem.index(e, n)
        h, w = self.band.shape
        if 0 <= row < h and 0 <= col < w:
            val = float(self.band[row, col])
            if np.isfinite(val) and (self.nodata is None or abs(val - self.nodata) > 1e-3) and -20.0 < val < 500.0:
                return val
        return 0.0

    def sample_elevation_bilinear(self, x: float, z: float) -> float:
        e = self.origin_e + x
        n = self.origin_n - z
        if self.utm_to_dem is not None:
            e, n = self.utm_to_dem.transform(e, n)
        # 连续像素坐标
        inv = ~self.dem.transform
        fx, fy = inv * (e, n)
        col0 = int(math.floor(fx))
        row0 = int(math.floor(fy))
        tx = fx - col0
        ty = fy - row0
        h, w = self.band.shape

        def _get(r, c):
            if 0 <= r < h and 0 <= c < w:
                v = float(self.band[r, c])
                if np.isfinite(v) and (self.nodata is None or abs(v - self.nodata) > 1e-3) and -20.0 < v < 500.0:
                    return v
            return None

        vals = [_get(row0, col0), _get(row0, col0 + 1), _get(row0 + 1, col0), _get(row0 + 1, col0 + 1)]
        valid = [v for v in vals if v is not None]
        if not valid:
            return 0.0
        if len(valid) < 4:
            return float(sum(valid) / len(valid))
        v0 = vals[0] * (1.0 - tx) + vals[1] * tx
        v1 = vals[2] * (1.0 - tx) + vals[3] * tx
        return float(v0 * (1.0 - ty) + v1 * ty)


def chunk_id_of(x: float, z: float):
    cx = int(math.floor(x / CHUNK_SIZE))
    cz = int(math.floor(z / CHUNK_SIZE))
    return f"c_{cx:+d}_{cz:+d}", cx, cz


def load_osm_data(osm_path: str):
    if not os.path.exists(osm_path):
        return {}, [], [], []
    with open(osm_path, "r", encoding="utf-8") as f:
        raw = json.load(f)
    nodes = {}
    ways = []
    signal_nodes = []
    restrictions = []
    for el in raw.get("elements", []):
        t = el.get("type")
        if t == "node":
            nodes[el["id"]] = el
            hw = el.get("tags", {}).get("highway", "")
            if hw in ("traffic_signals", "stop", "crossing"):
                signal_nodes.append(el)
        elif t == "way":
            ways.append(el)
        elif t == "relation":
            restrictions.append(el)
    return nodes, ways, signal_nodes, restrictions


def load_overture_geojson(path: str):
    if not os.path.exists(path) or os.path.getsize(path) < 10:
        return []
    try:
        with open(path, "r", encoding="utf-8") as f:
            data = json.load(f)
        return data.get("features", [])
    except Exception:
        return []


def smooth_elevations(pts_xyz, passes: int = 3):
    """对真实道路中心线做轻度纵向平滑，保留真实坡度同时消除 1m LiDAR 车顶/路缘毛刺"""
    if len(pts_xyz) < 3:
        return pts_xyz
    ys = [p[1] for p in pts_xyz]
    for _ in range(passes):
        nxt = ys[:]
        for i in range(1, len(ys) - 1):
            nxt[i] = 0.25 * ys[i - 1] + 0.5 * ys[i] + 0.25 * ys[i + 1]
        ys = nxt
    return [(pts_xyz[i][0], round(ys[i], 3), pts_xyz[i][2]) for i in range(len(pts_xyz))]


def resample_polyline_xz(coords_xz, max_step: float = 6.0):
    if len(coords_xz) < 2:
        return coords_xz
    out = [coords_xz[0]]
    for i in range(len(coords_xz) - 1):
        x0, z0 = coords_xz[i]
        x1, z1 = coords_xz[i + 1]
        dist = math.hypot(x1 - x0, z1 - z0)
        if dist < 0.2:
            continue
        steps = max(1, int(math.ceil(dist / max_step)))
        for s in range(1, steps + 1):
            t = s / steps
            out.append((x0 + (x1 - x0) * t, z0 + (z1 - z0) * t))
    return out


def compile_roads(proj: GeoProjector, osm_nodes, osm_ways, overture_segments, signal_nodes):
    roads = []
    seen_names = defaultdict(int)
    node_use_count = defaultdict(int)
    signals_local = []

    for sn in signal_nodes:
        x, z = proj.lonlat_to_local_xz(sn["lon"], sn["lat"])
        if abs(x) <= CORE_HALF_EXTENT_X and abs(z) <= CORE_HALF_EXTENT_Z:
            y = max(0.5, proj.sample_elevation_bilinear(x, z))
            signals_local.append({
                "id": sn["id"],
                "kind": sn.get("tags", {}).get("highway", "stop"),
                "pos": [round(x, 2), round(y, 2), round(z, 2)],
            })

    # 优先采用 OSM 道路（含精细车道、单行、街名）
    if osm_ways:
        for w in osm_ways:
            tags = w.get("tags", {})
            hw = tags.get("highway", "")
            if hw not in DRIVABLE_HIGHWAYS:
                continue
            if hw == "service" and tags.get("service") in ("driveway", "parking_aisle"):
                continue
            nds = w.get("nodes", [])
            coords_xz = []
            for nid in nds:
                nd = osm_nodes.get(nid)
                if nd is None:
                    continue
                x, z = proj.lonlat_to_local_xz(nd["lon"], nd["lat"])
                coords_xz.append((x, z))
            if len(coords_xz) < 2:
                continue
            # 过滤完全在核心范围之外的路段
            if not any(abs(x) <= CORE_HALF_EXTENT_X and abs(z) <= CORE_HALF_EXTENT_Z for x, z in coords_xz):
                continue
            for nid in nds:
                node_use_count[nid] += 1

            base_lanes, base_width, base_speed = DEFAULT_LANES_AND_WIDTH.get(hw, (2, 6.8, 40.0))
            oneway = tags.get("oneway", "no") in ("yes", "1", "true")
            try:
                lanes = max(1, min(4, int(str(tags.get("lanes", base_lanes)).split(";")[0])))
            except Exception:
                lanes = base_lanes
            if oneway and lanes == 1:
                width = max(4.8, base_width * 0.68)
            else:
                width = max(base_width, lanes * 3.35)

            name = tags.get("name", f"Monterey {hw.title()}")
            seen_names[name] += 1
            resampled = resample_polyline_xz(coords_xz, max_step=5.5)
            pts_xyz = [(round(x, 2), max(0.8, proj.sample_elevation_bilinear(x, z)), round(z, 2)) for x, z in resampled]
            pts_xyz = smooth_elevations(pts_xyz, passes=4)
            length_m = sum(
                math.hypot(pts_xyz[i + 1][0] - pts_xyz[i][0], pts_xyz[i + 1][2] - pts_xyz[i][2])
                for i in range(len(pts_xyz) - 1)
            )
            if length_m < 8.0:
                continue
            roads.append({
                "id": f"osm_{w['id']}",
                "name": name,
                "highway": hw,
                "oneway": oneway,
                "lanes": lanes,
                "width": round(width, 2),
                "speed_limit_kph": base_speed,
                "length_m": round(length_m, 2),
                "is_cannery_corridor": any(k in name.lower() for k in ("cannery", "wave", "foam", "lighthouse", "david", "prescott", "hoffman", "drake", "reeside", "dickman")),
                "points": [[p[0], p[1], p[2]] for p in pts_xyz],
            })
    elif overture_segments:
        # 兜底：若 OSM 未拉取到则使用 Overture segments
        for idx, feat in enumerate(overture_segments):
            geom = feat.get("geometry", {})
            props = feat.get("properties", {})
            if geom.get("type") != "LineString":
                continue
            cls = props.get("class", "")
            if cls not in DRIVABLE_HIGHWAYS:
                continue
            coords_xz = [proj.lonlat_to_local_xz(c[0], c[1]) for c in geom.get("coordinates", [])]
            if len(coords_xz) < 2:
                continue
            if not any(abs(x) <= CORE_HALF_EXTENT_X and abs(z) <= CORE_HALF_EXTENT_Z for x, z in coords_xz):
                continue
            base_lanes, base_width, base_speed = DEFAULT_LANES_AND_WIDTH.get(cls, (2, 7.0, 45.0))
            resampled = resample_polyline_xz(coords_xz, max_step=5.5)
            pts_xyz = smooth_elevations(
                [(round(x, 2), max(0.8, proj.sample_elevation_bilinear(x, z)), round(z, 2)) for x, z in resampled],
                passes=4,
            )
            length_m = sum(
                math.hypot(pts_xyz[i + 1][0] - pts_xyz[i][0], pts_xyz[i + 1][2] - pts_xyz[i][2])
                for i in range(len(pts_xyz) - 1)
            )
            if length_m < 8.0:
                continue
            names = props.get("names", {}) or {}
            name = names.get("primary") or f"Monterey {cls.title()}"
            roads.append({
                "id": f"ov_{idx}",
                "name": name,
                "highway": cls,
                "oneway": False,
                "lanes": base_lanes,
                "width": round(base_width, 2),
                "speed_limit_kph": base_speed,
                "length_m": round(length_m, 2),
                "is_cannery_corridor": any(k in name.lower() for k in ("cannery", "wave", "foam", "lighthouse")),
                "points": [[p[0], p[1], p[2]] for p in pts_xyz],
            })

    # 识别真实路口节点（被 >=2 条道路共享的点）
    intersections = []
    if osm_nodes:
        for nid, cnt in node_use_count.items():
            if cnt >= 2 and nid in osm_nodes:
                nd = osm_nodes[nid]
                x, z = proj.lonlat_to_local_xz(nd["lon"], nd["lat"])
                if abs(x) <= CORE_HALF_EXTENT_X and abs(z) <= CORE_HALF_EXTENT_Z:
                    y = max(0.8, proj.sample_elevation_bilinear(x, z))
                    intersections.append({
                        "id": f"ix_{nid}",
                        "degree": cnt,
                        "pos": [round(x, 2), round(y, 2), round(z, 2)],
                    })

    return roads, signals_local, intersections


def classify_building_style(name: str, btype: str, height_m: float, area_m2: float, x: float, z: float):
    """按 Monterey Cannery Row 真实建筑语义分配立面模块与材质风格（打破方块感）"""
    low_name = (name or "").lower()
    low_type = (btype or "").lower()
    if any(k in low_name for k in ("cannery", "aquarium", "warehouse", "sardine", "hovden", "monterey plaza")):
        return "cannery_brick", "gable_metal"
    if area_m2 > 900.0 or height_m >= 11.5:
        return "cannery_brick", "gable_metal"
    if low_type in ("commercial", "retail", "hotel", "apartments") or area_m2 > 360.0:
        return "coastal_stucco", "parapet_trim"
    if low_type in ("house", "detached", "residential"):
        return "coastal_wood", "pitched_tile"
    # 按位置做确定性真实混搭（海边偏老罐头厂木构与红砖，内陆偏加州灰泥与坡顶木屋）
    h_idx = abs(int(round(x * 0.13 + z * 0.17))) % 3
    if h_idx == 0:
        return "cannery_brick", "gable_metal"
    elif h_idx == 1:
        return "coastal_stucco", "parapet_trim"
    return "coastal_wood", "pitched_tile"


def compile_buildings(proj: GeoProjector, overture_buildings, osm_nodes, osm_ways):
    buildings = []
    used_centers = []

    def _add_poly(bid, ring_lonlat, height_m, floors, name, btype, source):
        if len(ring_lonlat) < 4:
            return
        pts_xz = [proj.lonlat_to_local_xz(c[0], c[1]) for c in ring_lonlat]
        try:
            poly = Polygon(pts_xz)
            if not poly.is_valid:
                poly = poly.buffer(0)
            if poly.is_empty or poly.geom_type != "Polygon":
                return
            area = poly.area
            if area < 18.0 or area > 25000.0:
                return
            # 轻度简化消除 0.25m 锯齿噪点，同时保留真实多边形折角
            poly = poly.simplify(0.25, preserve_topology=True)
            cx, cz = poly.centroid.x, poly.centroid.y
            if abs(cx) > CORE_HALF_EXTENT_X or abs(cz) > CORE_HALF_EXTENT_Z:
                return
        except Exception:
            return

        # 去重（Overture 与 OSM 融合时避免同一建筑重叠）
        for ux, uz in used_centers:
            if abs(ux - cx) < 3.5 and abs(uz - cz) < 3.5:
                return
        used_centers.append((cx, cz))

        ext_coords = list(poly.exterior.coords)[:-1]
        if len(ext_coords) < 3:
            return

        # 在建筑底面角点采样真实 USGS 1 米高程，基座埋深 1.5m 防斜坡悬空
        elevs = [proj.sample_elevation_bilinear(px, pz) for px, pz in ext_coords]
        base_min = min(elevs)
        base_top = max(elevs)
        # 过滤完全落在深海里的误标多边形
        if base_top < -0.5:
            return

        if height_m is None or height_m < 3.2:
            if floors and floors > 0:
                height_m = floors * 3.5
            else:
                # 根据面积与位置赋予符合 Monterey 滨海低层城镇比例的真实高度（4.5–13.5m）
                if area > 1200.0:
                    height_m = 11.5
                elif area > 450.0:
                    height_m = 8.4
                else:
                    height_m = 5.6 + (abs(int(cx * 7 + cz * 11)) % 3) * 1.4
        height_m = max(3.8, min(22.0, float(height_m)))
        floors = max(1, int(round(height_m / 3.4)))

        style, roof = classify_building_style(name, btype, height_m, area, cx, cz)
        cid, chx, chz = chunk_id_of(cx, cz)
        buildings.append({
            "id": bid,
            "source": source,
            "name": name or "",
            "type": btype or "yes",
            "style": style,
            "roof": roof,
            "chunk": cid,
            "chunk_xy": [chx, chz],
            "center": [round(cx, 2), round(base_top, 2), round(cz, 2)],
            "base_y": round(base_min - 1.6, 2),
            "ground_y": round(base_top, 2),
            "height": round(height_m, 2),
            "floors": floors,
            "area_m2": round(area, 1),
            "is_landmark": (
                any(k in (name or "").lower() for k in ("cannery", "aquarium", "plaza", "sardine", "hovden"))
                or (abs(cx) < 160.0 and abs(cz) < 140.0 and area > 700.0)
            ),
            "footprint": [[round(px, 2), round(pz, 2)] for px, pz in ext_coords],
        })

    # 优先加载 Overture Maps 建筑（底面更规整、带官方 LiDAR 高度）
    for idx, feat in enumerate(overture_buildings):
        geom = feat.get("geometry", {})
        props = feat.get("properties", {}) or {}
        gtype = geom.get("type")
        names = props.get("names") or {}
        name = names.get("primary", "") if isinstance(names, dict) else ""
        btype = props.get("subtype") or props.get("class") or "yes"
        height_m = props.get("height")
        floors = props.get("num_floors")
        if gtype == "Polygon":
            _add_poly(f"ovb_{idx}", geom["coordinates"][0], height_m, floors, name, btype, "overture")
        elif gtype == "MultiPolygon":
            for si, poly_coords in enumerate(geom["coordinates"]):
                _add_poly(f"ovb_{idx}_{si}", poly_coords[0], height_m, floors, name, btype, "overture")

    # 再补充 OSM 建筑（补全 Overture 漏掉的地标名称与细节建筑）
    for w in osm_ways:
        tags = w.get("tags", {})
        if "building" not in tags:
            continue
        nds = w.get("nodes", [])
        ring = []
        for nid in nds:
            nd = osm_nodes.get(nid)
            if nd is not None:
                ring.append((nd["lon"], nd["lat"]))
        if len(ring) >= 4:
            if ring[0] != ring[-1]:
                ring.append(ring[0])
            h_raw = tags.get("height")
            height_m = None
            if h_raw:
                try:
                    height_m = float(str(h_raw).replace("m", "").strip())
                except Exception:
                    height_m = None
            f_raw = tags.get("building:levels")
            floors = None
            if f_raw:
                try:
                    floors = int(float(str(f_raw).split(";")[0]))
                except Exception:
                    floors = None
            _add_poly(
                f"osmb_{w['id']}",
                ring,
                height_m,
                floors,
                tags.get("name", ""),
                tags.get("building", "yes"),
                "osm",
            )

    return buildings


def compile_terrain_grid(proj: GeoProjector):
    """从 USGS 1 米 LiDAR DEM 导出统一规律高程网格，供 Blender 地面和 Godot height_at 共享"""
    xs = np.arange(-TERRAIN_HALF_EXTENT, TERRAIN_HALF_EXTENT + 0.1, TERRAIN_STEP)
    zs = np.arange(-TERRAIN_HALF_EXTENT, TERRAIN_HALF_EXTENT + 0.1, TERRAIN_STEP)
    nx = len(xs)
    nz = len(zs)
    heights = []
    min_h, max_h = 9999.0, -9999.0
    for z in zs:
        row = []
        for x in xs:
            h = round(proj.sample_elevation_bilinear(float(x), float(z)), 2)
            row.append(h)
            if h < min_h:
                min_h = h
            if h > max_h:
                max_h = h
        heights.append(row)
    return {
        "origin_xz": [-TERRAIN_HALF_EXTENT, -TERRAIN_HALF_EXTENT],
        "step": TERRAIN_STEP,
        "nx": nx,
        "nz": nz,
        "min_height": round(min_h, 2),
        "max_height": round(max_h, 2),
        "heights": heights,
    }


def extract_primary_loop(roads):
    """
    在真实 Cannery Row 街区道路中挑选最具代表性的主干道（Cannery Row + Wave St / Foam St），
    为玩家出生点、约战回路与站台提供稳定锚点。
    """
    cannery_roads = [r for r in roads if "cannery" in r["name"].lower()]
    wave_roads = [r for r in roads if "wave" in r["name"].lower() or "foam" in r["name"].lower()]
    # 选出离原点最近的 Cannery Row 路段作为默认出生街段
    best = None
    best_dist = 1e9
    pool = cannery_roads if cannery_roads else roads
    for r in pool:
        pts = r["points"]
        mid = pts[len(pts) // 2]
        d = math.hypot(mid[0], mid[2])
        if r["length_m"] >= 45.0 and d < best_dist:
            best_dist = d
            best = r
    if best is None and roads:
        best = max(roads, key=lambda item: item["length_m"])

    spawn = {"pos": [0.0, 6.0, 0.0], "yaw": 0.0, "road_id": "", "road_name": "Cannery Row"}
    if best:
        pts = best["points"]
        i0 = max(0, len(pts) // 2 - 1)
        i1 = min(len(pts) - 1, i0 + 1)
        p0, p1 = pts[i0], pts[i1]
        dx = p1[0] - p0[0]
        dz = p1[2] - p0[2]
        yaw = math.atan2(-dx, -dz)
        spawn = {
            "pos": [round(p0[0], 2), round(p0[1] + 0.16, 2), round(p0[2], 2)],
            "yaw": round(yaw, 4),
            "road_id": best["id"],
            "road_name": best["name"],
        }

    # 选取同城异站（Cannery Row 东端码头广场 <-> Cannery Row 西端水族馆广场 <-> Wave St 高地站）
    stations = []
    if cannery_roads:
        all_c_pts = [p for r in cannery_roads for p in r["points"]]
        all_c_pts.sort(key=lambda p: p[0])
        if len(all_c_pts) >= 2:
            west_pt = all_c_pts[min(len(all_c_pts) - 1, int(len(all_c_pts) * 0.15))]
            east_pt = all_c_pts[min(len(all_c_pts) - 1, int(len(all_c_pts) * 0.85))]
            stations.append({
                "id": "monterey_aquarium_plaza",
                "name": "蒙特雷湾水族馆口",
                "city": "Monterey",
                "pos": [round(west_pt[0], 2), round(west_pt[1], 2), round(west_pt[2], 2)],
            })
            stations.append({
                "id": "monterey_cannery_wharf",
                "name": "罐头厂滨海广场",
                "city": "Monterey",
                "pos": [round(east_pt[0], 2), round(east_pt[1], 2), round(east_pt[2], 2)],
            })
    if wave_roads:
        w_pts = [p for r in wave_roads for p in r["points"]]
        w_pts.sort(key=lambda p: math.hypot(p[0], p[2]))
        if w_pts:
            p = w_pts[0]
            stations.append({
                "id": "monterey_wave_terrace",
                "name": "Wave St 海湾高地",
                "city": "Monterey",
                "pos": [round(p[0], 2), round(p[1], 2), round(p[2], 2)],
            })

    return spawn, stations


def unify_junction_elevations(roads, intersections):
    """统一交叉路口高程并沿接路 12 米做余弦平滑过渡，消除路口接缝错台"""
    # 建立空间哈希把 2.5m 内的道路交汇点归并到同一路口目标高程
    buckets = defaultdict(list)
    for ix in intersections:
        px, py, pz = ix["pos"]
        key = (int(round(px / 2.5)), int(round(pz / 2.5)))
        buckets[key].append(py)
    for rd in roads:
        for p in rd["points"]:
            key = (int(round(p[0] / 2.5)), int(round(p[2] / 2.5)))
            if key in buckets:
                buckets[key].append(p[1])

    junction_y = {k: sum(v) / len(v) for k, v in buckets.items() if v}
    # 回写 intersections
    for ix in intersections:
        px, py, pz = ix["pos"]
        key = (int(round(px / 2.5)), int(round(pz / 2.5)))
        if key in junction_y:
            ix["pos"][1] = round(junction_y[key], 3)

    # 沿每条道路对靠近路口 12m 的采样点做平滑过渡
    BLEND_DIST = 12.0
    for rd in roads:
        pts = rd["points"]
        n = len(pts)
        if n < 2:
            continue
        # 找出该道路上落在路口里的锚点索引及目标高程
        anchors = []
        for idx, p in enumerate(pts):
            key = (int(round(p[0] / 2.5)), int(round(p[2] / 2.5)))
            if key in junction_y:
                anchors.append((idx, junction_y[key]))
        if not anchors:
            continue
        # 计算累计里程
        cum = [0.0] * n
        for i in range(1, n):
            cum[i] = cum[i - 1] + math.hypot(pts[i][0] - pts[i - 1][0], pts[i][2] - pts[i - 1][2])
        deltas = [0.0] * n
        weights = [0.0] * n
        for a_idx, target_y in anchors:
            diff = target_y - pts[a_idx][1]
            a_s = cum[a_idx]
            for i in range(n):
                d = abs(cum[i] - a_s)
                if d <= BLEND_DIST:
                    w = 0.5 * (1.0 + math.cos(math.pi * d / BLEND_DIST))
                    deltas[i] += diff * w
                    weights[i] += w
        for i in range(n):
            if weights[i] > 1e-4:
                pts[i][1] = round(pts[i][1] + deltas[i] / max(1.0, weights[i]), 3)


def imprint_roads_onto_terrain(terrain_grid, roads):
    """
    将真实道路高程平滑压印进 4m 统一高程网格，使街道、缓坡路肩与自然地形
    共用同一张连续光滑表面（彻底消灭 18cm 悬空路面薄片台阶卡车陷阱！）。
    """
    ox, oz = terrain_grid["origin_xz"]
    step = terrain_grid["step"]
    nx, nz = terrain_grid["nx"], terrain_grid["nz"]
    heights = terrain_grid["heights"]

    # 为每个网格点收集最近的道路高程影响
    best_dist = [[1e9] * nx for _ in range(nz)]
    best_y = [[0.0] * nx for _ in range(nz)]
    best_hw = [[3.5] * nx for _ in range(nz)]

    SHOULDER_BLEND = 4.5
    for rd in roads:
        pts = rd["points"]
        hw = rd["width"] * 0.5
        pad = hw + SHOULDER_BLEND + step
        for i in range(len(pts) - 1):
            x0, y0, z0 = pts[i]
            x1, y1, z1 = pts[i + 1]
            dx, dz = x1 - x0, z1 - z0
            seg_len2 = dx * dx + dz * dz
            if seg_len2 < 1e-4:
                continue
            min_x = min(x0, x1) - pad
            max_x = max(x0, x1) + pad
            min_z = min(z0, z1) - pad
            max_z = max(z0, z1) + pad
            c0 = max(0, int(math.floor((min_x - ox) / step)))
            c1 = min(nx - 1, int(math.ceil((max_x - ox) / step)))
            r0 = max(0, int(math.floor((min_z - oz) / step)))
            r1 = min(nz - 1, int(math.ceil((max_z - oz) / step)))
            for r in range(r0, r1 + 1):
                gz = oz + r * step
                for c in range(c0, c1 + 1):
                    gx = ox + c * step
                    t = max(0.0, min(1.0, ((gx - x0) * dx + (gz - z0) * dz) / seg_len2))
                    px = x0 + dx * t
                    pz = z0 + dz * t
                    dist = math.hypot(gx - px, gz - pz)
                    edge_d = dist - hw
                    if edge_d < best_dist[r][c]:
                        best_dist[r][c] = edge_d
                        best_y[r][c] = y0 + (y1 - y0) * t
                        best_hw[r][c] = hw

    # 平滑融合：路面内部完全贴合道路高程，路缘外 0~4.5m 平滑余弦过渡至自然地形
    for r in range(nz):
        for c in range(nx):
            ed = best_dist[r][c]
            if ed <= SHOULDER_BLEND:
                road_h = best_y[r][c]
                nat_h = heights[r][c]
                if ed <= 0.6:
                    heights[r][c] = round(road_h, 3)
                else:
                    u = (ed - 0.6) / (SHOULDER_BLEND - 0.6)
                    w = 0.5 * (1.0 + math.cos(math.pi * u))
                    heights[r][c] = round(road_h * w + nat_h * (1.0 - w), 3)


def extract_land_polygons(terrain_grid, coastlines, sea_level: float = 0.25):
    """优先由 OSM 海岸线闭合陆域。潮位与 DEM 垂直基准的差异只影响高程兜底。"""
    ox, oz = terrain_grid["origin_xz"]
    step = terrain_grid["step"]
    nx, nz = terrain_grid["nx"], terrain_grid["nz"]
    heights = terrain_grid["heights"]

    extent = shapely_box(ox, oz, ox + (nx - 1) * step, oz + (nz - 1) * step)
    shore = [LineString(points) for points in coastlines]
    faces = list(polygonize(unary_union([extent.boundary] + [line.intersection(extent) for line in shore])))
    if len(faces) > 1:
        # OSM 规定沿海岸线行进时陆地在左侧。投影到向南增大的 Z 后，陆地落在平面右侧。
        land_side = unary_union([line.offset_curve(-0.75).intersection(extent) for line in shore])
        sea_side = unary_union([line.offset_curve(0.75).intersection(extent) for line in shore])
        land = [face for face in faces if face.area >= 400.0
                and face.intersection(land_side).length > face.intersection(sea_side).length]
        if land:
            return [[[round(x, 2), round(z, 2)] for x, z in polygon.simplify(0.75, preserve_topology=True).exterior.coords[:-1]]
                    for polygon in land]

    # 按 16m 采样格合并陆地（速度快且轮廓优雅自然）
    stride = 4
    cell = step * stride
    boxes = []
    for r in range(0, nz - stride, stride):
        for c in range(0, nx - stride, stride):
            h_avg = 0.25 * (
                heights[r][c]
                + heights[r][c + stride]
                + heights[r + stride][c]
                + heights[r + stride][c + stride]
            )
            if h_avg >= sea_level:
                x0 = ox + c * step
                z0 = oz + r * step
                boxes.append(shapely_box(x0, z0, x0 + cell, z0 + cell))
    if not boxes:
        return []
    merged = unary_union(boxes)
    polys = [merged] if merged.geom_type == "Polygon" else list(merged.geoms)
    result = []
    for p in polys:
        if p.area < 400.0:
            continue
        simp = p.simplify(6.0, preserve_topology=True)
        coords = [[round(pt[0], 1), round(pt[1], 1)] for pt in list(simp.exterior.coords)[:-1]]
        if len(coords) >= 3:
            result.append(coords)
    return result


def main():
    os.makedirs(COMPILED_DIR, exist_ok=True)
    os.makedirs(GODOT_DATA_DIR, exist_ok=True)

    dem_path = os.path.join(RAW_DIR, "monterey_usgs_1m_x59y406.tif")
    osm_path = os.path.join(RAW_DIR, "monterey_osm.json")
    ov_bld_path = os.path.join(RAW_DIR, "overture_buildings.geojson")
    ov_seg_path = os.path.join(RAW_DIR, "overture_segments.geojson")

    if not os.path.exists(dem_path):
        print(f"[ERROR] 缺少 USGS 1m DEM: {dem_path}", file=sys.stderr)
        return 1

    print("[GIS] 正在初始化 UTM 10N 投影与 USGS 1 米 LiDAR 高程引擎...")
    proj = GeoProjector(ORIGIN_LAT, ORIGIN_LON, dem_path)

    print("[GIS] 加载 OSM 与 Overture Maps 原始矢量...")
    osm_nodes, osm_ways, signal_nodes, restrictions = load_osm_data(osm_path)
    ov_buildings = load_overture_geojson(ov_bld_path)
    ov_segments = load_overture_geojson(ov_seg_path)
    print(f"      OSM nodes={len(osm_nodes)}, ways={len(osm_ways)} | Overture buildings={len(ov_buildings)}, segments={len(ov_segments)}")

    print("[GIS] 编译真实道路拓扑与坡度采样...")
    roads, signals, intersections = compile_roads(proj, osm_nodes, osm_ways, ov_segments, signal_nodes)

    print("[GIS] 统一交叉路口高程并平滑 12m 接路坡度...")
    unify_junction_elevations(roads, intersections)

    print("[GIS] 融合 Overture + OSM 建筑底面与真实高程...")
    buildings = compile_buildings(proj, ov_buildings, osm_nodes, osm_ways)

    print("[GIS] 生成 4m 步长 USGS 1 米真实地形高程网格并压印平滑路床...")
    terrain_grid = compile_terrain_grid(proj)
    imprint_roads_onto_terrain(terrain_grid, roads)

    # 海岸线轮廓提取
    coastlines = []
    for w in osm_ways:
        if w.get("tags", {}).get("natural") == "coastline":
            pts = []
            for nid in w.get("nodes", []):
                nd = osm_nodes.get(nid)
                if nd:
                    x, z = proj.lonlat_to_local_xz(nd["lon"], nd["lat"])
                    if abs(x) <= TERRAIN_HALF_EXTENT + 120 and abs(z) <= TERRAIN_HALF_EXTENT + 120:
                        pts.append([round(x, 2), round(z, 2)])
            if len(pts) >= 2:
                coastlines.append(pts)

    land_polygons = extract_land_polygons(terrain_grid, coastlines)
    print(f"      已提取陆域多边形 {len(land_polygons)} 个（顶点总计 {sum(len(p) for p in land_polygons)}）")

    spawn, stations = extract_primary_loop(roads)
    chunk_counts = defaultdict(int)
    for b in buildings:
        chunk_counts[b["chunk"]] += 1

    manifest = {
        "region": "Monterey · Cannery Row, California, USA",
        "origin_wgs84": {"lat": ORIGIN_LAT, "lon": ORIGIN_LON},
        "projection": "EPSG:32610 (WGS 84 / UTM zone 10N) -> Local Godot (+X East, +Y Up, -Z North)",
        "vertical_datum": "NAVD88 (USGS 3DEP 1m LiDAR x59y406)",
        "sources_and_licenses": [
            {"name": "USGS 3DEP 1 Meter LiDAR DEM (x59y406)", "license": "Public Domain (USGS)"},
            {"name": "OpenStreetMap", "license": "ODbL 1.0"},
            {"name": "Overture Maps Foundation", "license": "ODbL / CDLA-Permissive-2.0"},
            {"name": "Poly Haven PBR Materials", "license": "CC0 1.0"},
        ],
        "chunk_size_m": CHUNK_SIZE,
        "core_half_extent_m": [CORE_HALF_EXTENT_X, CORE_HALF_EXTENT_Z],
        "spawn": spawn,
        "stations": stations,
        "chunks": [{"id": k, "building_count": v} for k, v in sorted(chunk_counts.items())],
        "stats": {
            "road_segments": len(roads),
            "total_road_km": round(sum(r["length_m"] for r in roads) / 1000.0, 2),
            "cannery_corridor_segments": sum(1 for r in roads if r["is_cannery_corridor"]),
            "buildings": len(buildings),
            "landmarks": sum(1 for b in buildings if b["is_landmark"]),
            "signals": len(signals),
            "intersections": len(intersections),
            "chunks": len(chunk_counts),
            "elevation_min_m": terrain_grid["min_height"],
            "elevation_max_m": terrain_grid["max_height"],
        },
    }

    lanes_doc = {
        "spawn": spawn,
        "roads": roads,
        "signals": signals,
        "intersections": intersections,
        "coastlines": coastlines,
    }
    buildings_doc = {"chunk_size_m": CHUNK_SIZE, "buildings": buildings}

    # 写入离线编译目录
    with open(os.path.join(COMPILED_DIR, "manifest.json"), "w", encoding="utf-8") as f:
        json.dump(manifest, f, indent=2, ensure_ascii=False)
    with open(os.path.join(COMPILED_DIR, "lanes.json"), "w", encoding="utf-8") as f:
        json.dump(lanes_doc, f, ensure_ascii=False)
    with open(os.path.join(COMPILED_DIR, "buildings.json"), "w", encoding="utf-8") as f:
        json.dump(buildings_doc, f, ensure_ascii=False)
    with open(os.path.join(COMPILED_DIR, "terrain_grid.json"), "w", encoding="utf-8") as f:
        json.dump(terrain_grid, f)

    # 同步导出轻量运行时包供 Godot MontereyWorld 直接加载
    godot_runtime = {
        "manifest": manifest,
        "roads": roads,
        "signals": signals,
        "intersections": intersections,
        "coastlines": coastlines,
        "land_polygons": land_polygons,
        "terrain": terrain_grid,
    }
    godot_out = os.path.join(GODOT_DATA_DIR, "monterey_world_data.json")
    with open(godot_out, "w", encoding="utf-8") as f:
        json.dump(godot_runtime, f, ensure_ascii=False)

    print("[GIS] 编译完成！统计摘要：")
    print(json.dumps(manifest["stats"], indent=2, ensure_ascii=False))
    print(f"[GIS] 推荐出生点：{manifest['spawn']}")
    print(f"[GIS] 站点数量：{len(stations)} -> {[s['name'] for s in stations]}")
    return 0


if __name__ == "__main__":
    sys.exit(main())
