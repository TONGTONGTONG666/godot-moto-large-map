#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""
Monterey · Cannery Row Blender 4.3 Headless 自动化高精度建城引擎（Pack M3 质变升级版）
运行方式：
  D:\DevTools\blender\blender-4.3.2-windows-x64\blender.exe -b --python D:\chatgpt_L\godot-moto-large-map\tools\gis\build_monterey_blender.py

Pack M3 核心突破：
  1. 单一连续光滑可骑行物理碰撞层 `MontereyDriveSurface`（4m 压印道路高程连续单面网）：
     街道、缓坡路肩与自然地形全焊接共边，彻底消灭 18cm 悬空路面薄片台阶与路缘石卡车陷阱！
  2. 交叉路口融合圆盘 + 路口路缘石/人行道自动裁剪 + 美式白色斑马线：
     凡落入任意交叉路口或与其他道路路面重叠的路缘石与人行道段一律裁剪不生成，
     视觉路缘石改为低矮 6.5cm 45° 斜倒角纯视觉路缘，绝不在路口横插一根路缘石！
  3. 建筑与街景脱胎换骨升级：
     - 每条墙边直接双线性采样真实地形高程，彻底消除斜坡处 2 米高的死灰勒脚大墙；
     - 一楼沿坡贴地生成凹陷实木商铺大门、落地十字窗棂橱窗、彩色斜坡遮阳棚与招牌灯箱；
     - 二楼加立体窗台、窗棂、水平腰线、垂直壁柱及挑檐小阳台；
     - 屋顶全面立体化（双坡/四坡瓦顶、带工业高侧天窗的罐头厂双坡铁皮顶 + 双烟囱）；
     - 6 套加州海岸配色材质槽 + 靠海道路自动生成加州海滨木桩观景护栏！
"""

import json
import math
import os
import sys

import bpy
import bmesh
from mathutils import Vector

REPO_ROOT = r"D:\chatgpt_L\godot-moto-large-map"
COMPILED_DIR = os.path.join(REPO_ROOT, ".runtime", "monterey", "compiled")
OUT_CHUNKS_DIR = os.path.join(REPO_ROOT, "assets", "monterey", "chunks")
OUT_DATA_DIR = os.path.join(REPO_ROOT, "assets", "monterey", "data")

DETAIL_RADIUS_M = 380.0
# 用已核验的连廊中心定位，避免 Overture 要素编号随数据重编漂移。
ELEVATED_CROSSOVERS = ((-30.55, -38.73), (12.77, 21.66), (55.32, 82.88), (271.62, 541.64))
CROSSOVER_CLEARANCE_M = 4.8


def clear_scene():
    bpy.ops.wm.read_factory_settings(use_empty=True)


def make_pbr_material(name: str, base_color, roughness=0.78, metallic=0.0,
                      emission_color=None, emission_strength=0.0):
    mat = bpy.data.materials.new(name=name)
    mat.use_nodes = True
    nt = mat.node_tree
    bsdf = nt.nodes.get("Principled BSDF")
    if bsdf:
        bsdf.inputs["Base Color"].default_value = (*base_color, 1.0)
        bsdf.inputs["Roughness"].default_value = roughness
        bsdf.inputs["Metallic"].default_value = metallic
        if emission_color is not None and emission_strength > 0.0:
            bsdf.inputs["Emission Color"].default_value = (*emission_color, 1.0)
            bsdf.inputs["Emission Strength"].default_value = emission_strength
    return mat


def create_material_library():
    """共享材质槽库（与 Godot monterey_world.gd 一一对应，复用同一批 2K VRAM 压缩贴图零冗余显存）"""
    return {
        "mat_asphalt": make_pbr_material("monterey_asphalt", (0.16, 0.17, 0.19), roughness=0.72),
        "mat_sidewalk": make_pbr_material("monterey_concrete", (0.60, 0.59, 0.56), roughness=0.86),
        "mat_road_mark_yellow": make_pbr_material("monterey_mark_yellow", (0.88, 0.67, 0.14), roughness=0.52),
        "mat_road_mark_white": make_pbr_material("monterey_mark_white", (0.90, 0.90, 0.88), roughness=0.52),
        "mat_brick": make_pbr_material("monterey_brick", (0.48, 0.24, 0.18), roughness=0.84),
        "mat_brick_warm": make_pbr_material("monterey_brick_warm", (0.58, 0.34, 0.22), roughness=0.84),
        "mat_stucco": make_pbr_material("monterey_stucco", (0.82, 0.77, 0.68), roughness=0.82),
        "mat_stucco_ochre": make_pbr_material("monterey_stucco_ochre", (0.82, 0.67, 0.48), roughness=0.82),
        "mat_wood": make_pbr_material("monterey_wood_siding", (0.44, 0.32, 0.22), roughness=0.80),
        "mat_wood_blue": make_pbr_material("monterey_wood_blue", (0.34, 0.44, 0.50), roughness=0.80),
        "mat_metal_roof": make_pbr_material("monterey_metal_roof", (0.32, 0.37, 0.41), roughness=0.46, metallic=0.65),
        "mat_tile_roof": make_pbr_material("monterey_roof_tiles", (0.48, 0.24, 0.16), roughness=0.74),
        "mat_trim": make_pbr_material("monterey_trim_dark", (0.19, 0.21, 0.23), roughness=0.58, metallic=0.18),
        "mat_door_wood": make_pbr_material("monterey_door_wood", (0.28, 0.17, 0.10), roughness=0.65),
        "mat_window_day": make_pbr_material("monterey_window_glass", (0.11, 0.18, 0.25), roughness=0.10, metallic=0.28),
        "mat_window_warm": make_pbr_material("monterey_window_warm", (0.16, 0.20, 0.24), roughness=0.12, metallic=0.2,
                                             emission_color=(1.0, 0.76, 0.42), emission_strength=0.18),
        "mat_terrain_coast": make_pbr_material("monterey_coastal_rock", (0.34, 0.39, 0.30), roughness=0.92),
        "mat_awning_navy": make_pbr_material("monterey_awning_navy", (0.11, 0.22, 0.36), roughness=0.88),
        "mat_awning_burgundy": make_pbr_material("monterey_awning_burgundy", (0.46, 0.13, 0.14), roughness=0.88),
        "mat_awning_forest": make_pbr_material("monterey_awning_forest", (0.13, 0.29, 0.20), roughness=0.88),
        "mat_signboard": make_pbr_material("monterey_signboard", (0.85, 0.77, 0.60), roughness=0.56),
        "mat_drive_col": make_pbr_material("monterey_drive_collision", (0.2, 0.2, 0.2), roughness=1.0),
    }


def godot_to_blender(x: float, y: float, z: float) -> Vector:
    return Vector((x, -z, y))


def sample_grid_height(terrain_grid, x_g: float, z_g: float) -> float:
    """在已融合道路高程的 4m terrain_grid 中双线性采样 Godot (x, z) 的真实贴地高度"""
    ox, oz = terrain_grid["origin_xz"]
    step = terrain_grid["step"]
    nx, nz = terrain_grid["nx"], terrain_grid["nz"]
    heights = terrain_grid["heights"]
    fx = max(0.0, min(float(nx - 1.001), (x_g - ox) / step))
    fz = max(0.0, min(float(nz - 1.001), (z_g - oz) / step))
    c = int(math.floor(fx))
    r = int(math.floor(fz))
    tx = fx - c
    ty = fz - r
    h00 = heights[r][c]
    h10 = heights[r][c + 1]
    h01 = heights[r + 1][c]
    h11 = heights[r + 1][c + 1]
    return (h00 * (1.0 - tx) + h10 * tx) * (1.0 - ty) + (h01 * (1.0 - tx) + h11 * tx) * ty


def ensure_ccw_2d(pts_xy):
    area2 = 0.0
    n = len(pts_xy)
    for i in range(n):
        x0, y0 = pts_xy[i]
        x1, y1 = pts_xy[(i + 1) % n]
        area2 += x0 * y1 - x1 * y0
    if area2 < 0.0:
        return list(reversed(pts_xy))
    return pts_xy


def add_box_uv_face(bm, verts, mat_idx, uv_layer, uv_scale=0.25):
    try:
        face = bm.faces.new(verts)
    except ValueError:
        return None
    face.material_index = mat_idx
    face.normal_update()
    n = face.normal
    ax, ay, az = abs(n.x), abs(n.y), abs(n.z)
    for loop in face.loops:
        co = loop.vert.co
        if az >= ax and az >= ay:
            loop[uv_layer].uv = (co.x * uv_scale, co.y * uv_scale)
        elif ax >= ay:
            loop[uv_layer].uv = (co.y * uv_scale, co.z * uv_scale)
        else:
            loop[uv_layer].uv = (co.x * uv_scale, co.z * uv_scale)
    return face


def add_prism_to_bm(bm, uv_layer, pts_xy, z0, z1, wall_mat_idx, top_mat_idx, uv_scale=0.22):
    n = len(pts_xy)
    if n < 3 or z1 <= z0 + 0.04:
        return
    bot_v = [bm.verts.new((px, py, z0)) for px, py in pts_xy]
    top_v = [bm.verts.new((px, py, z1)) for px, py in pts_xy]
    for i in range(n):
        j = (i + 1) % n
        add_box_uv_face(bm, [bot_v[i], bot_v[j], top_v[j], top_v[i]], wall_mat_idx, uv_layer, uv_scale)
    if top_mat_idx is not None:
        add_box_uv_face(bm, top_v, top_mat_idx, uv_layer, uv_scale)


def add_quad_prism(bm, uv_layer, p0: Vector, p1: Vector, p2: Vector, p3: Vector,
                   normal_out: Vector, depth: float, mat_idx: int, uv_scale=0.3):
    off = normal_out * depth
    a0, a1, a2, a3 = bm.verts.new(p0), bm.verts.new(p1), bm.verts.new(p2), bm.verts.new(p3)
    b0, b1, b2, b3 = bm.verts.new(p0 + off), bm.verts.new(p1 + off), bm.verts.new(p2 + off), bm.verts.new(p3 + off)
    if depth >= 0.0:
        add_box_uv_face(bm, [b0, b1, b2, b3], mat_idx, uv_layer, uv_scale)
        add_box_uv_face(bm, [a0, a1, b1, b0], mat_idx, uv_layer, uv_scale)
        add_box_uv_face(bm, [a1, a2, b2, b1], mat_idx, uv_layer, uv_scale)
        add_box_uv_face(bm, [a2, a3, b3, b2], mat_idx, uv_layer, uv_scale)
        add_box_uv_face(bm, [a3, a0, b0, b3], mat_idx, uv_layer, uv_scale)
    else:
        add_box_uv_face(bm, [b0, b1, b2, b3], mat_idx, uv_layer, uv_scale)


def add_slanted_awning(bm, uv_layer, x0, y0, x1, y1, z_top, out_n: Vector,
                       depth: float, drop: float, mat_idx: int):
    p_top0 = Vector((x0, y0, z_top))
    p_top1 = Vector((x1, y1, z_top))
    p_out0 = p_top0 + out_n * depth + Vector((0.0, 0.0, -drop))
    p_out1 = p_top1 + out_n * depth + Vector((0.0, 0.0, -drop))
    p_val0 = p_out0 + Vector((0.0, 0.0, -0.22))
    p_val1 = p_out1 + Vector((0.0, 0.0, -0.22))
    p_back0 = p_top0 + Vector((0.0, 0.0, -drop))
    p_back1 = p_top1 + Vector((0.0, 0.0, -drop))

    vt0, vt1 = bm.verts.new(p_top0), bm.verts.new(p_top1)
    vo0, vo1 = bm.verts.new(p_out0), bm.verts.new(p_out1)
    vv0, vv1 = bm.verts.new(p_val0), bm.verts.new(p_val1)
    vb0, vb1 = bm.verts.new(p_back0), bm.verts.new(p_back1)
    add_box_uv_face(bm, [vt0, vt1, vo1, vo0], mat_idx, uv_layer, 0.6)
    add_box_uv_face(bm, [vo0, vo1, vv1, vv0], mat_idx, uv_layer, 0.6)
    add_box_uv_face(bm, [vt0, vo0, vb0], mat_idx, uv_layer, 0.6)
    add_box_uv_face(bm, [vt1, vb1, vo1], mat_idx, uv_layer, 0.6)
    add_box_uv_face(bm, [vb0, vo0, vo1, vb1], mat_idx, uv_layer, 0.6)


def add_window_mullions(bm, uv_layer, g0: Vector, g1: Vector, g2: Vector, g3: Vector,
                        out_n: Vector, mat_idx: int, vertical_div: int = 1, horizontal_div: int = 1):
    right = g1 - g0
    up = g3 - g0
    w = right.length
    h = up.length
    if w < 0.5 or h < 0.5:
        return
    r_dir = right / w
    u_dir = up / h
    bar = 0.030
    for vi in range(1, vertical_div + 1):
        t = vi / (vertical_div + 1)
        c = g0 + right * t
        p0, p1 = c - r_dir * bar, c + r_dir * bar
        add_quad_prism(bm, uv_layer, p0, p1, p1 + up, p0 + up, out_n, 0.045, mat_idx, 1.0)
    for hi in range(1, horizontal_div + 1):
        t = hi / (horizontal_div + 1)
        c = g0 + up * t
        p0 = c - u_dir * bar
        p1 = p0 + right
        add_quad_prism(bm, uv_layer, p0, p1, p1 + u_dir * (bar * 2.0), p0 + u_dir * (bar * 2.0),
                       out_n, 0.045, mat_idx, 1.0)


def add_balcony(bm, uv_layer, p0: Vector, p1: Vector, out_n: Vector, concrete_idx: int, trim_idx: int):
    """在二楼窗下加加州复古挑檐铁艺小阳台，显著打破平直建筑侧面"""
    depth = 0.62
    slab_h = 0.14
    # 阳台底板
    add_quad_prism(bm, uv_layer, p0, p1, p1 + Vector((0, 0, slab_h)), p0 + Vector((0, 0, slab_h)),
                   out_n, depth, concrete_idx, 0.5)
    # 顶部横栏杆 + 两侧立柱
    rail_z = slab_h + 0.86
    f0 = p0 + out_n * (depth - 0.04) + Vector((0, 0, rail_z))
    f1 = p1 + out_n * (depth - 0.04) + Vector((0, 0, rail_z))
    add_quad_prism(bm, uv_layer, f0, f1, f1 + Vector((0, 0, 0.05)), f0 + Vector((0, 0, 0.05)),
                   out_n, 0.05, trim_idx, 1.0)
    span = p1 - p0
    w = span.length
    posts = max(3, int(w // 0.45) + 1)
    r_dir = span / max(0.01, w)
    for pi in range(posts):
        t = pi / max(1, posts - 1)
        c = p0 + span * t + out_n * (depth - 0.04) + Vector((0, 0, slab_h))
        add_quad_prism(bm, uv_layer, c - r_dir * 0.02, c + r_dir * 0.02,
                       c + r_dir * 0.02 + Vector((0, 0, 0.86)), c - r_dir * 0.02 + Vector((0, 0, 0.86)),
                       out_n, 0.04, trim_idx, 1.0)


def build_single_building(bm, uv_layer, bld, mat_slots, terrain_grid, is_near: bool):
    raw_xy = [(p[0], -p[1]) for p in bld["footprint"]]
    pts_xy = ensure_ccw_2d(raw_xy)
    if len(pts_xy) < 3:
        return

    b_hash = abs(hash(bld["id"]))
    center_x, _, center_z = bld["center"]
    is_crossover = any(math.hypot(center_x - x, center_z - z) < 0.75 for x, z in ELEVATED_CROSSOVERS)

    # 精确采样多边形各顶点的融合地形贴地高程，彻底消除 2m 死灰高勒脚！
    vert_grounds = [sample_grid_height(terrain_grid, px, -py) for px, py in pts_xy]
    min_g = min(vert_grounds)
    avg_g = sum(vert_grounds) / len(vert_grounds)
    max_g = max(vert_grounds)

    height = bld["height"]
    style = bld["style"]
    roof_kind = bld["roof"]
    floors = max(1, bld["floors"])

    if is_crossover:
        base_z = max_g + CROSSOVER_CLEARANCE_M
        ground_z = base_z
        top_z = base_z + 3.2
        floors = 1
    else:
        base_z = min_g - 1.4
        ground_z = min_g
        top_z = max(max_g + 3.8, avg_g + height)

    # 6 套加州海湾墙面材质自然混搭
    if style == "cannery_brick":
        wall_mat_key = "mat_brick" if (b_hash % 2 == 0) else "mat_brick_warm"
    elif style == "coastal_stucco":
        wall_mat_key = "mat_stucco" if (b_hash % 2 == 0) else "mat_stucco_ochre"
    else:
        wall_mat_key = "mat_wood" if (b_hash % 2 == 0) else "mat_wood_blue"

    roof_mat_key = "mat_metal_roof" if roof_kind == "gable_metal" else ("mat_tile_roof" if roof_kind == "pitched_tile" else "mat_sidewalk")

    wall_idx = mat_slots[wall_mat_key]
    roof_idx = mat_slots[roof_mat_key]
    trim_idx = mat_slots["mat_trim"]
    concrete_idx = mat_slots["mat_sidewalk"]
    door_idx = mat_slots["mat_door_wood"]
    win_day_idx = mat_slots["mat_window_day"]
    win_warm_idx = mat_slots["mat_window_warm"]

    # 1. 仅保留紧贴地面的 0.32m 矮石基（再也不画大片死灰高勒脚！）
    if is_crossover:
        add_prism_to_bm(bm, uv_layer, pts_xy, base_z, top_z, wall_idx, roof_idx, uv_scale=0.22)
    else:
        plinth_top = min_g + 0.28
        add_prism_to_bm(bm, uv_layer, pts_xy, base_z, plinth_top, concrete_idx, None, uv_scale=0.35)
        add_prism_to_bm(bm, uv_layer, pts_xy, plinth_top, top_z, wall_idx, roof_idx, uv_scale=0.22)

    cx = sum(p[0] for p in pts_xy) / len(pts_xy)
    cy = sum(p[1] for p in pts_xy) / len(pts_xy)

    # 2. 立体挑檐与女儿墙装饰线脚
    cornice_pts = []
    for px, py in pts_xy:
        vx, vy = px - cx, py - cy
        d = math.hypot(vx, vy)
        out = 0.36 if d > 0.1 else 0.0
        cornice_pts.append((px + (vx / d) * out if d > 0.1 else px, py + (vy / d) * out if d > 0.1 else py))
    add_prism_to_bm(bm, uv_layer, cornice_pts, top_z - 0.18, top_z + 0.34, trim_idx, roof_idx, uv_scale=0.4)

    # 3. 立体非方块屋顶：绝大多数做人字/四坡屋顶或罐头厂高侧天窗（Clerestory）双坡铁皮顶
    if not is_crossover:
        use_pitched = (roof_kind in ("gable_metal", "pitched_tile") or (b_hash % 3 != 0)) and len(pts_xy) <= 14
        if use_pitched:
            ridge_h = min(3.8, max(1.5, math.sqrt(bld["area_m2"]) * 0.16))
            apex = bm.verts.new((cx, cy, top_z + 0.34 + ridge_h))
            ring_v = [bm.verts.new((px, py, top_z + 0.32)) for px, py in cornice_pts]
            n = len(ring_v)
            r_mat = mat_slots["mat_metal_roof"] if style == "cannery_brick" else mat_slots["mat_tile_roof"]
            for i in range(n):
                j = (i + 1) % n
                add_box_uv_face(bm, [ring_v[i], ring_v[j], apex], r_mat, uv_layer, uv_scale=0.22)
            # 大型老罐头厂屋脊加工业高侧采光天窗带（Clerestory）
            if style == "cannery_brick" and bld["area_m2"] > 420.0:
                cl_pts = [(cx + (px - cx) * 0.42, cy + (py - cy) * 0.42) for px, py in pts_xy]
                add_prism_to_bm(bm, uv_layer, cl_pts, top_z + ridge_h * 0.45, top_z + ridge_h * 0.95 + 1.1,
                                win_day_idx, r_mat, uv_scale=0.4)
        else:
            # 商业建筑加女儿墙内缩层 + 屋顶护栏/通风机房
            inset_pts = [(cx + (px - cx) * 0.88, cy + (py - cy) * 0.88) for px, py in pts_xy]
            add_prism_to_bm(bm, uv_layer, inset_pts, top_z + 0.32, top_z + 0.98, concrete_idx, concrete_idx, uv_scale=0.35)
            if is_near and bld["area_m2"] > 100.0:
                hx, hy = 1.7, 1.3
                hvac_pts = [(cx - hx, cy - hy), (cx + hx, cy - hy), (cx + hx, cy + hy), (cx - hx, cy + hy)]
                add_prism_to_bm(bm, uv_layer, hvac_pts, top_z + 0.95, top_z + 2.25, trim_idx, trim_idx, uv_scale=0.5)

    if not is_near:
        return

    n = len(pts_xy)
    awning_keys = ("mat_awning_navy", "mat_awning_burgundy", "mat_awning_forest")
    awning_idx = mat_slots[awning_keys[b_hash % 3]]
    sign_idx = mat_slots["mat_signboard"]

    for i in range(n):
        x0, y0 = pts_xy[i]
        x1, y1 = pts_xy[(i + 1) % n]
        edge_len = math.hypot(x1 - x0, y1 - y0)
        if edge_len < 3.4:
            continue
        dir_x = (x1 - x0) / edge_len
        dir_y = (y1 - y0) / edge_len
        out_n = Vector((dir_y, -dir_x, 0.0))

        # 关键升级：按本条墙边两端点的实际地面高程贴合放置一楼门窗（永不出现 2m 空白灰墙！）
        eg0 = vert_grounds[i]
        eg1 = vert_grounds[(i + 1) % n]
        edge_ground = ground_z if is_crossover else (0.5 * (eg0 + eg1))
        edge_h = top_z - edge_ground

        # 水平腰线 + 垂直壁柱
        if not is_crossover and edge_h >= 5.2 and edge_len >= 5.5:
            belt_z0 = edge_ground + 3.35
            belt_z1 = belt_z0 + 0.24
            if belt_z1 < top_z - 0.5:
                bp0 = Vector((x0, y0, belt_z0))
                bp1 = Vector((x1, y1, belt_z0))
                add_quad_prism(bm, uv_layer, bp0, bp1, bp1 + Vector((0, 0, 0.24)), bp0 + Vector((0, 0, 0.24)),
                               out_n, 0.16, concrete_idx, 0.5)
            pil_cnt = min(6, max(2, int(edge_len // 6.2) + 1))
            for pi in range(pil_cnt):
                frac = pi / max(1, pil_cnt - 1)
                ps = 0.28 + frac * max(0.0, edge_len - 0.56)
                pp0 = Vector((x0 + dir_x * (ps - 0.22), y0 + dir_y * (ps - 0.22), edge_ground))
                pp1 = Vector((x0 + dir_x * (ps + 0.22), y0 + dir_y * (ps + 0.22), edge_ground))
                add_quad_prism(bm, uv_layer, pp0, pp1, Vector((pp1.x, pp1.y, top_z - 0.18)),
                               Vector((pp0.x, pp0.y, top_z - 0.18)), out_n, 0.15, wall_idx, 0.25)

        # 一楼沿坡落地商铺门面（含实木入口大门 + 落地橱窗 + 彩色遮阳棚 + 门楣招牌）
        if not is_crossover and edge_h >= 3.4 and edge_len >= 4.5:
            bay_w = 3.1
            count = min(9, max(1, int((edge_len - 1.0) // bay_w)))
            margin = (edge_len - count * bay_w) * 0.5
            has_awning = ((b_hash + i * 3) % 2 == 0) and (edge_len >= 6.0)
            door_slot = count // 2
            for k in range(count):
                s0 = margin + k * bay_w + 0.30
                s1 = s0 + bay_w - 0.60
                # 按本开间沿墙位置的插值地形高程精准落脚
                t_mid = 0.5 * (s0 + s1) / edge_len
                local_g = eg0 * (1.0 - t_mid) + eg1 * t_mid
                if k == door_slot and edge_len >= 6.2:
                    # 实木商铺入口大门（落地到人行道！）
                    dz0 = local_g + 0.04
                    dz1 = min(local_g + 2.55, top_z - 0.60)
                    if dz1 > dz0 + 1.5:
                        dp0 = Vector((x0 + dir_x * (s0 + 0.35), y0 + dir_y * (s0 + 0.35), dz0))
                        dp1 = Vector((x0 + dir_x * (s1 - 0.35), y0 + dir_y * (s1 - 0.35), dz0))
                        add_quad_prism(bm, uv_layer, dp0, dp1, dp1 + Vector((0, 0, dz1 - dz0)),
                                       dp0 + Vector((0, 0, dz1 - dz0)), out_n, 0.16, trim_idx, 0.6)
                        in_p0 = dp0 + Vector((dir_x * 0.12, dir_y * 0.12, 0.05)) + out_n * 0.17
                        in_p1 = dp1 - Vector((dir_x * 0.12, dir_y * 0.12, -0.05)) + out_n * 0.17
                        in_p2 = in_p1 + Vector((0, 0, dz1 - dz0 - 0.15))
                        in_p3 = in_p0 + Vector((0, 0, dz1 - dz0 - 0.15))
                        add_box_uv_face(bm, [bm.verts.new(in_p0), bm.verts.new(in_p1),
                                             bm.verts.new(in_p2), bm.verts.new(in_p3)], door_idx, uv_layer, 0.6)
                        # 门口招牌板
                        if dz1 + 0.55 < top_z - 0.25:
                            sp0 = Vector((dp0.x - dir_x * 0.25, dp0.y - dir_y * 0.25, dz1 + 0.12))
                            sp1 = Vector((dp1.x + dir_x * 0.25, dp1.y + dir_y * 0.25, dz1 + 0.12))
                            add_quad_prism(bm, uv_layer, sp0, sp1, sp1 + Vector((0, 0, 0.44)),
                                           sp0 + Vector((0, 0, 0.44)), out_n, 0.16, sign_idx, 0.5)
                    continue

                # 落地商铺橱窗（从地面上方仅 0.45m 起窗，彻底消除高死灰墙！）
                wz0 = local_g + 0.45
                wz1 = min(local_g + 2.75, top_z - 0.65)
                if wz1 <= wz0 + 0.9:
                    continue
                p0 = Vector((x0 + dir_x * s0, y0 + dir_y * s0, wz0))
                p1 = Vector((x0 + dir_x * s1, y0 + dir_y * s1, wz0))
                p2 = Vector((x0 + dir_x * s1, y0 + dir_y * s1, wz1))
                p3 = Vector((x0 + dir_x * s0, y0 + dir_y * s0, wz1))
                add_quad_prism(bm, uv_layer, p0, p1, p2, p3, out_n, 0.14, trim_idx, 0.6)
                sill0 = p0 + Vector((-dir_x * 0.08, -dir_y * 0.08, -0.09))
                sill1 = p1 + Vector((dir_x * 0.08, dir_y * 0.08, -0.09))
                add_quad_prism(bm, uv_layer, sill0, sill1, sill1 + Vector((0, 0, 0.11)),
                               sill0 + Vector((0, 0, 0.11)), out_n, 0.24, concrete_idx, 0.6)
                inset = 0.11
                g0 = p0 + Vector((dir_x * inset, dir_y * inset, inset)) + out_n * 0.15
                g1 = p1 - Vector((dir_x * inset, dir_y * inset, -inset)) + out_n * 0.15
                g2 = p2 - Vector((dir_x * inset, dir_y * inset, inset)) + out_n * 0.15
                g3 = p3 + Vector((dir_x * inset, dir_y * inset, -inset)) + out_n * 0.15
                use_warm = ((b_hash + i * 7 + k * 13) % 3 == 0)
                add_box_uv_face(bm, [bm.verts.new(g0), bm.verts.new(g1), bm.verts.new(g2), bm.verts.new(g3)],
                                win_warm_idx if use_warm else win_day_idx, uv_layer, 0.5)
                add_window_mullions(bm, uv_layer, g0, g1, g2, g3, out_n, trim_idx, vertical_div=2, horizontal_div=1)
                if has_awning and wz1 + 0.36 < top_z - 0.30:
                    add_slanted_awning(bm, uv_layer, p3.x, p3.y, p2.x, p2.y, wz1 + 0.34, out_n, 0.96, 0.56, awning_idx)

        # 二层及以上立面窗户 + 部分加挑檐铁艺小阳台
        base_upper = edge_ground if not is_crossover else ground_z
        max_fl = 1 if is_crossover else min(floors, 5)
        start_fl = 0 if is_crossover else 1
        for fl in range(start_fl, max_fl):
            wz0 = (base_upper + 0.65) if is_crossover else (base_upper + fl * 3.35 + 0.72)
            wz1 = wz0 + 1.58
            if wz1 > top_z - 0.45:
                break
            bay_w = 2.85
            count = min(9, max(1, int((edge_len - 1.0) // bay_w)))
            margin = (edge_len - count * bay_w) * 0.5
            has_balcony = (not is_crossover) and (fl == 1) and ((b_hash + i) % 3 == 0) and (edge_len >= 7.5)
            for k in range(count):
                s0 = margin + k * bay_w + 0.52
                s1 = s0 + 1.48
                p0 = Vector((x0 + dir_x * s0, y0 + dir_y * s0, wz0))
                p1 = Vector((x0 + dir_x * s1, y0 + dir_y * s1, wz0))
                p2 = Vector((x0 + dir_x * s1, y0 + dir_y * s1, wz1))
                p3 = Vector((x0 + dir_x * s0, y0 + dir_y * s0, wz1))
                add_quad_prism(bm, uv_layer, p0, p1, p2, p3, out_n, 0.12, trim_idx, 0.6)
                sill0 = p0 + Vector((-dir_x * 0.08, -dir_y * 0.08, -0.09))
                sill1 = p1 + Vector((dir_x * 0.08, dir_y * 0.08, -0.09))
                add_quad_prism(bm, uv_layer, sill0, sill1, sill1 + Vector((0, 0, 0.10)),
                               sill0 + Vector((0, 0, 0.10)), out_n, 0.22, concrete_idx, 0.6)
                g0 = p0 + Vector((dir_x * 0.08, dir_y * 0.08, 0.08)) + out_n * 0.13
                g1 = p1 - Vector((dir_x * 0.08, dir_y * 0.08, -0.08)) + out_n * 0.13
                g2 = p2 - Vector((dir_x * 0.08, dir_y * 0.08, 0.08)) + out_n * 0.13
                g3 = p3 + Vector((dir_x * 0.08, dir_y * 0.08, -0.08)) + out_n * 0.13
                use_warm = ((b_hash + fl * 17 + i * 5 + k * 11) % 4 == 0)
                add_box_uv_face(bm, [bm.verts.new(g0), bm.verts.new(g1), bm.verts.new(g2), bm.verts.new(g3)],
                                win_warm_idx if use_warm else win_day_idx, uv_layer, 0.5)
                add_window_mullions(bm, uv_layer, g0, g1, g2, g3, out_n, trim_idx, vertical_div=1, horizontal_div=1)
                if has_balcony and k in (0, count - 1):
                    add_balcony(bm, uv_layer, p0 + Vector((-dir_x * 0.18, -dir_y * 0.18, -0.22)),
                                p1 + Vector((dir_x * 0.18, dir_y * 0.18, -0.22)), out_n, concrete_idx, trim_idx)

    # 老罐头厂地标双铁皮烟囱
    if not is_crossover and bld.get("is_landmark") and style == "cannery_brick":
        for si, off_x in enumerate((-2.2, 2.2)):
            ch_pts = []
            for a in range(8):
                ang = a * math.tau / 8.0
                ch_pts.append((cx + off_x + math.cos(ang) * 0.55, cy + math.sin(ang) * 0.55))
            add_prism_to_bm(bm, uv_layer, ch_pts, top_z + 0.4, top_z + 6.4 + si * 1.1, trim_idx, trim_idx, uv_scale=0.6)


def attach_materials(obj, mat_lib):
    mat_slots = {}
    for idx, (k, mat) in enumerate(mat_lib.items()):
        obj.data.materials.append(mat)
        mat_slots[k] = idx
    return mat_slots


def export_glb(filepath: str):
    bpy.ops.export_scene.gltf(
        filepath=filepath,
        export_format="GLB",
        use_selection=True,
        export_yup=True,
        export_apply=True,
        export_normals=True,
        export_texcoords=True,
        export_materials="EXPORT",
    )


def build_road_spatial_index(roads, intersections):
    """构建路口圆盘与各路段二维空间索引，用于精准裁剪所有横穿路口/其他车道的路缘石与人行道"""
    junc_list = []
    for ix in intersections:
        px, py, pz = ix["pos"]
        # Blender 2D: (px, -pz)
        junc_list.append((px, -pz, py, 6.8 if ix.get("degree", 2) >= 3 else 5.4))

    seg_list = []
    for r_idx, rd in enumerate(roads):
        pts = rd["points"]
        hw = rd["width"] * 0.5
        for i in range(len(pts) - 1):
            x0, y0, z0 = pts[i]
            x1, y1, z1 = pts[i + 1]
            # Blender 2D: (x, -z)
            seg_list.append((r_idx, x0, -z0, x1, -z1, hw))
    return junc_list, seg_list


def point_conflicts_with_road_or_junction(bx: float, by: float, owner_road_idx: int,
                                          junc_list, seg_list, pad: float = 0.85) -> bool:
    """检查待生成的路缘石/人行道点是否侵入任意路口或横穿其他道路车道"""
    for jx, jy, _, jr in junc_list:
        if (bx - jx) ** 2 + (by - jy) ** 2 <= (jr + 0.6) ** 2:
            return True
    for r_idx, x0, y0, x1, y1, hw in seg_list:
        if r_idx == owner_road_idx:
            continue
        dx, dy = x1 - x0, y1 - y0
        l2 = dx * dx + dy * dy
        if l2 < 1e-4:
            continue
        # 快速包围盒剔除
        margin = hw + pad
        if bx < min(x0, x1) - margin or bx > max(x0, x1) + margin:
            continue
        if by < min(y0, y1) - margin or by > max(y0, y1) + margin:
            continue
        t = max(0.0, min(1.0, ((bx - x0) * dx + (by - y0) * dy) / l2))
        px = x0 + dx * t
        py = y0 + dy * t
        if (bx - px) ** 2 + (by - py) ** 2 <= margin * margin:
            return True
    return False


def coastal_visual_height(x, z, raw_height, land_polygons):
    land_height = raw_height - 0.035
    seabed_height = -1.2
    blend_width = 4.0
    nearest_squared = blend_width ** 2
    for polygon in land_polygons:
        inside = False
        start_x, start_z = polygon[-1]
        for end_x, end_z in polygon:
            dx, dz = end_x - start_x, end_z - start_z
            if (start_z > z) != (end_z > z) and x < start_x + dx * (z - start_z) / dz:
                inside = not inside
            if (min(start_x, end_x) - blend_width <= x <= max(start_x, end_x) + blend_width
                    and min(start_z, end_z) - blend_width <= z <= max(start_z, end_z) + blend_width):
                length_squared = dx * dx + dz * dz
                if length_squared > 0.0:
                    portion = max(0.0, min(1.0, ((x - start_x) * dx + (z - start_z) * dz) / length_squared))
                    distance_squared = (x - start_x - dx * portion) ** 2 + (z - start_z - dz * portion) ** 2
                    nearest_squared = min(nearest_squared, distance_squared)
            start_x, start_z = end_x, end_z
        if inside:
            return land_height
    # 陆地及其边界保留原高程，只在海侧四米内平滑过渡到海床。
    blend = math.sqrt(nearest_squared) / blend_width
    return land_height + (seabed_height - land_height) * blend * blend * (3.0 - 2.0 * blend)


def build_terrain_and_roads_glb(terrain_grid, roads, intersections, land_polygons):
    """
    导出单一权威地形与道路底座：
      1. `MontereyDriveSurface`：4m 压印道路高程的单一连续光滑可骑行碰撞网（零台阶、零双层夹心）；
      2. `MontereyTerrain`：视觉滨海地形底座（略微下沉 0.03m 防与视觉沥青 Z-fighting）；
      3. `MontereyRoads`：纯视觉高精沥青路面 + 路口融合广场圆盘 + 白色斑马线 + 路口已裁剪的 6.5cm 45° 斜倒角路缘与人行道 + 海滨观景木护栏！
    """
    clear_scene()
    mat_lib = create_material_library()

    ox, oz = terrain_grid["origin_xz"]
    step = terrain_grid["step"]
    nx, nz = terrain_grid["nx"], terrain_grid["nz"]
    heights = terrain_grid["heights"]

    # 1. 构建单一连续光滑可骑行碰撞层 `MontereyDriveSurface`（4m 步长，全焊接共边、朝上单面！）
    col_mesh = bpy.data.meshes.new("MontereyDriveSurfaceMesh")
    col_obj = bpy.data.objects.new("MontereyDriveSurface", col_mesh)
    bpy.context.collection.objects.link(col_obj)
    col_slots = attach_materials(col_obj, mat_lib)

    cbm = bmesh.new()
    # 承重网逐顶点读取运行时使用的 4 米压印高程，避免二次采样压平坡折。
    col_grid_v = []
    for r in range(nz):
        z_g = oz + r * step
        row_v = []
        for c in range(nx):
            x_g = ox + c * step
            h = heights[r][c]
            row_v.append(cbm.verts.new((x_g, -z_g, h)))
        col_grid_v.append(row_v)

    col_mat_idx = col_slots["mat_drive_col"]
    for r in range(nz - 1):
        for c in range(nx - 1):
            v00 = col_grid_v[r][c]
            v10 = col_grid_v[r][c + 1]
            v11 = col_grid_v[r + 1][c + 1]
            v01 = col_grid_v[r + 1][c]
            cbm.faces.new([v00, v01, v11, v10]).material_index = col_mat_idx
    cbm.normal_update()
    cbm.to_mesh(col_mesh)
    cbm.free()

    # 2. 视觉地形网格 `MontereyTerrain`，陆地贴合承重面，海侧单独下沉。
    t_mesh = bpy.data.meshes.new("MontereyTerrainMesh")
    t_obj = bpy.data.objects.new("MontereyTerrain", t_mesh)
    bpy.context.collection.objects.link(t_obj)
    t_slots = attach_materials(t_obj, mat_lib)

    bm = bmesh.new()
    uv_layer = bm.loops.layers.uv.new("UVMap")
    stride = 2
    grid_v = []
    rows_idx = list(range(0, nz, stride))
    cols_idx = list(range(0, nx, stride))
    for rz in rows_idx:
        row_v = []
        z_g = oz + rz * step
        for cx in cols_idx:
            x_g = ox + cx * step
            h = coastal_visual_height(x_g, z_g, heights[rz][cx], land_polygons)
            row_v.append(bm.verts.new((x_g, -z_g, h)))
        grid_v.append(row_v)

    rock_idx = t_slots["mat_terrain_coast"]
    for r in range(len(grid_v) - 1):
        for c in range(len(grid_v[0]) - 1):
            v00, v10 = grid_v[r][c], grid_v[r][c + 1]
            v11, v01 = grid_v[r + 1][c + 1], grid_v[r + 1][c]
            try:
                f = bm.faces.new([v00, v01, v11, v10])
                f.material_index = rock_idx
                for lp in f.loops:
                    lp[uv_layer].uv = (lp.vert.co.x * 0.08, lp.vert.co.y * 0.08)
            except ValueError:
                pass
    bm.normal_update()
    bm.to_mesh(t_mesh)
    bm.free()

    # 3. 纯视觉高精道路 + 路口融合广场圆盘 + 白色斑马线 + 路口已裁剪的 45° 缓坡低矮视觉路缘与人行道 + 海滨木护栏
    r_mesh = bpy.data.meshes.new("MontereyRoadsMesh")
    r_obj = bpy.data.objects.new("MontereyRoads", r_mesh)
    bpy.context.collection.objects.link(r_obj)
    r_slots = attach_materials(r_obj, mat_lib)

    rbm = bmesh.new()
    ruv = rbm.loops.layers.uv.new("UVMap")
    asph_idx = r_slots["mat_asphalt"]
    walk_idx = r_slots["mat_sidewalk"]
    yel_idx = r_slots["mat_road_mark_yellow"]
    wht_idx = r_slots["mat_road_mark_white"]
    wood_idx = r_slots["mat_wood"]
    trim_idx = r_slots["mat_trim"]

    junc_list, seg_list = build_road_spatial_index(roads, intersections)
    curb_skipped = 0
    curb_kept = 0

    # 3a. 先为所有交叉路口铺设圆润平滑的融合沥青广场圆盘（消除路口路面接缝）
    for jx, jy, jz, jr in junc_list:
        center_h = sample_grid_height(terrain_grid, jx, -jy) + 0.032
        rad = jr * 0.78
        ring = []
        segs = 14
        for a in range(segs):
            ang = a * math.tau / segs
            px = jx + math.cos(ang) * rad
            py = jy + math.sin(ang) * rad
            ph = sample_grid_height(terrain_grid, px, -py) + 0.032
            ring.append(rbm.verts.new((px, py, ph)))
        ctr = rbm.verts.new((jx, jy, center_h))
        for a in range(segs):
            b = (a + 1) % segs
            try:
                jf = rbm.faces.new([ctr, ring[a], ring[b]])
                jf.material_index = asph_idx
                for lp in jf.loops:
                    lp[ruv].uv = (lp.vert.co.x * 0.18, lp.vert.co.y * 0.18)
            except ValueError:
                pass

    # 3b. 逐条道路铺设视觉沥青、标线、路口斑马线、裁剪后 45° 缓坡低路缘与海滨栏杆
    for r_idx, rd in enumerate(roads):
        pts = rd["points"]
        if len(pts) < 2:
            continue
        half_w = rd["width"] * 0.5
        walk_w = 2.4 if rd["is_cannery_corridor"] else 1.6
        curb_h = 0.065   # 视觉低矮 6.5cm 缓坡路缘，绝不突兀
        bevel_w = 0.22   # 45° 斜坡路缘过渡宽度
        is_primary = rd["highway"] in ("primary", "secondary", "tertiary") or rd["is_cannery_corridor"]

        # 路段点高程与统一碰撞网格对齐（仅抬高 0.024m 作为纯视觉路面）
        b_pts = [Vector((p[0], -p[2], sample_grid_height(terrain_grid, p[0], p[2]))) for p in pts]
        rights = []
        for i in range(len(b_pts)):
            if i == 0:
                d = b_pts[1] - b_pts[0]
            elif i == len(b_pts) - 1:
                d = b_pts[-1] - b_pts[-2]
            else:
                d = b_pts[i + 1] - b_pts[i - 1]
            d.z = 0.0
            if d.length < 1e-4:
                rights.append(Vector((1.0, 0.0, 0.0)))
            else:
                d.normalize()
                rights.append(Vector((d.y, -d.x, 0.0)))

        cum_dist = 0.0
        for i in range(len(b_pts) - 1):
            p0, p1 = b_pts[i], b_pts[i + 1]
            r0, r1 = rights[i], rights[i + 1]
            seg_len = (p1 - p0).length
            if seg_len < 0.1:
                continue
            v0_uv = cum_dist * 0.18
            v1_uv = (cum_dist + seg_len) * 0.18
            cum_dist += seg_len

            # 主车道视觉沥青带（微抬 0.024m 贴合单一碰撞层，按 r_idx 加极小微偏避免重叠闪烁）
            z_bias = 0.022 + (r_idx % 5) * 0.0012
            lift = Vector((0.0, 0.0, z_bias))
            al0 = rbm.verts.new(p0 - r0 * half_w + lift)
            ar0 = rbm.verts.new(p0 + r0 * half_w + lift)
            ar1 = rbm.verts.new(p1 + r1 * half_w + lift)
            al1 = rbm.verts.new(p1 - r1 * half_w + lift)
            try:
                f = rbm.faces.new([al0, ar0, ar1, al1])
                f.material_index = asph_idx
                uvs = [(0.0, v0_uv), (rd["width"] * 0.18, v0_uv), (rd["width"] * 0.18, v1_uv), (0.0, v1_uv)]
                for lp, uv in zip(f.loops, uvs):
                    lp[ruv].uv = uv
            except ValueError:
                pass

            # 判断段中点是否处于路口内（路口内不画中心黄线与白边线，保持清爽真实路口！）
            mid = (p0 + p1) * 0.5
            in_junc = any((mid.x - jx) ** 2 + (mid.y - jy) ** 2 <= (jr * 0.9) ** 2 for jx, jy, _, jr in junc_list)

            if is_primary and not rd["oneway"] and rd["width"] >= 6.0 and not in_junc:
                for off_c in (-0.12, 0.12):
                    mw = 0.055
                    ml = Vector((0.0, 0.0, z_bias + 0.015))
                    m0 = rbm.verts.new(p0 + r0 * (off_c - mw) + ml)
                    m1 = rbm.verts.new(p0 + r0 * (off_c + mw) + ml)
                    m2 = rbm.verts.new(p1 + r1 * (off_c + mw) + ml)
                    m3 = rbm.verts.new(p1 + r1 * (off_c - mw) + ml)
                    try:
                        mf = rbm.faces.new([m0, m1, m2, m3])
                        mf.material_index = yel_idx
                    except ValueError:
                        pass

            # 路口入口处画美式白色斑马线
            if is_primary and not in_junc and seg_len >= 2.8:
                fwd = (p1 - p0)
                fwd.z = 0.0
                if fwd.length > 0.1:
                    fwd.normalize()
                    for end_pt, end_r, sgn in ((p0, r0, 1.0), (p1, r1, -1.0)):
                        near_j = any((end_pt.x - jx) ** 2 + (end_pt.y - jy) ** 2 <= (jr * 1.15) ** 2
                                     for jx, jy, _, jr in junc_list)
                        if near_j and (i == 0 or i == len(b_pts) - 2):
                            z_cw = Vector((0.0, 0.0, z_bias + 0.018))
                            cw_c = end_pt + fwd * (sgn * 1.6)
                            stripes = max(3, int(rd["width"] // 1.15))
                            for si in range(stripes):
                                lat = -half_w + 0.75 + si * ((rd["width"] - 1.5) / max(1, stripes - 1))
                                sw = 0.24
                                sl = 0.95
                                c0 = cw_c + end_r * (lat - sw) - fwd * sl + z_cw
                                c1 = cw_c + end_r * (lat + sw) - fwd * sl + z_cw
                                c2 = cw_c + end_r * (lat + sw) + fwd * sl + z_cw
                                c3 = cw_c + end_r * (lat - sw) + fwd * sl + z_cw
                                try:
                                    cf = rbm.faces.new([rbm.verts.new(c0), rbm.verts.new(c1),
                                                        rbm.verts.new(c2), rbm.verts.new(c3)])
                                    cf.material_index = wht_idx
                                except ValueError:
                                    pass

            # 两侧白色边缘线 + 路口严格裁剪后的 45° 斜坡低矮视觉路缘与人行道 + 临海木护栏
            for side in (-1.0, 1.0):
                if is_primary and not in_junc:
                    el = Vector((0.0, 0.0, z_bias + 0.014))
                    ew0 = side * (half_w - 0.26)
                    ew1 = side * (half_w - 0.15)
                    if side > 0:
                        verts = [rbm.verts.new(p0 + r0 * ew0 + el), rbm.verts.new(p0 + r0 * ew1 + el),
                                 rbm.verts.new(p1 + r1 * ew1 + el), rbm.verts.new(p1 + r1 * ew0 + el)]
                    else:
                        verts = [rbm.verts.new(p0 + r0 * ew1 + el), rbm.verts.new(p0 + r0 * ew0 + el),
                                 rbm.verts.new(p1 + r1 * ew0 + el), rbm.verts.new(p1 + r1 * ew1 + el)]
                    try:
                        ef = rbm.faces.new(verts)
                        ef.material_index = wht_idx
                    except ValueError:
                        pass

                # 严格裁剪：检测路缘与人行道三个采样点是否落入路口或其他道路路面
                chk0 = p0 + r0 * (side * (half_w + walk_w * 0.5))
                chk1 = p1 + r1 * (side * (half_w + walk_w * 0.5))
                chkm = (chk0 + chk1) * 0.5
                if (point_conflicts_with_road_or_junction(chk0.x, chk0.y, r_idx, junc_list, seg_list)
                        or point_conflicts_with_road_or_junction(chk1.x, chk1.y, r_idx, junc_list, seg_list)
                        or point_conflicts_with_road_or_junction(chkm.x, chkm.y, r_idx, junc_list, seg_list)):
                    curb_skipped += 1
                    continue
                curb_kept += 1

                # 45° 斜倒角低矮纯视觉路缘（仅 6.5cm 高）+ 平整人行道 + 外缘斜裙贴地
                inner_b0 = p0 + r0 * (side * half_w) + lift
                inner_b1 = p1 + r1 * (side * half_w) + lift
                bevel_t0 = p0 + r0 * (side * (half_w + bevel_w)) + lift + Vector((0.0, 0.0, curb_h))
                bevel_t1 = p1 + r1 * (side * (half_w + bevel_w)) + lift + Vector((0.0, 0.0, curb_h))
                outer_t0 = p0 + r0 * (side * (half_w + walk_w)) + lift + Vector((0.0, 0.0, curb_h))
                outer_t1 = p1 + r1 * (side * (half_w + walk_w)) + lift + Vector((0.0, 0.0, curb_h))
                skirt_0 = p0 + r0 * (side * (half_w + walk_w + 0.55)) + Vector((0.0, 0.0, -0.04))
                skirt_1 = p1 + r1 * (side * (half_w + walk_w + 0.55)) + Vector((0.0, 0.0, -0.04))

                if side > 0:
                    w_bevel = [rbm.verts.new(inner_b0), rbm.verts.new(bevel_t0), rbm.verts.new(bevel_t1), rbm.verts.new(inner_b1)]
                    w_top = [rbm.verts.new(bevel_t0), rbm.verts.new(outer_t0), rbm.verts.new(outer_t1), rbm.verts.new(bevel_t1)]
                    w_skirt = [rbm.verts.new(outer_t0), rbm.verts.new(skirt_0), rbm.verts.new(skirt_1), rbm.verts.new(outer_t1)]
                else:
                    w_bevel = [rbm.verts.new(bevel_t0), rbm.verts.new(inner_b0), rbm.verts.new(inner_b1), rbm.verts.new(bevel_t1)]
                    w_top = [rbm.verts.new(outer_t0), rbm.verts.new(bevel_t0), rbm.verts.new(bevel_t1), rbm.verts.new(outer_t1)]
                    w_skirt = [rbm.verts.new(skirt_0), rbm.verts.new(outer_t0), rbm.verts.new(outer_t1), rbm.verts.new(skirt_1)]

                for face_v in (w_bevel, w_top, w_skirt):
                    try:
                        wf = rbm.faces.new(face_v)
                        wf.material_index = walk_idx
                        for lp in wf.loops:
                            lp[ruv].uv = (lp.vert.co.x * 0.25, lp.vert.co.y * 0.25)
                    except ValueError:
                        pass

                # 靠海一侧自动生成加州海滨木桩观景护栏（外侧 10m 处海拔 < 1.2m 判定为临海侧）
                if rd["is_cannery_corridor"] and seg_len >= 2.0:
                    sea_probe = chkm + r0 * (side * 10.0)
                    if sample_grid_height(terrain_grid, sea_probe.x, -sea_probe.y) < 1.2:
                        # 栏杆横梁 + 立柱
                        rp0 = outer_t0 + Vector((0.0, 0.0, 0.88))
                        rp1 = outer_t1 + Vector((0.0, 0.0, 0.88))
                        add_quad_prism(rbm, ruv, rp0, rp1, rp1 + Vector((0, 0, 0.08)), rp0 + Vector((0, 0, 0.08)),
                                       r0 * side, 0.08, wood_idx, 0.5)
                        rp0_m = outer_t0 + Vector((0.0, 0.0, 0.48))
                        rp1_m = outer_t1 + Vector((0.0, 0.0, 0.48))
                        add_quad_prism(rbm, ruv, rp0_m, rp1_m, rp1_m + Vector((0, 0, 0.06)), rp0_m + Vector((0, 0, 0.06)),
                                       r0 * side, 0.06, trim_idx, 0.5)
                        post_pts = [(outer_t0.x - 0.07, outer_t0.y - 0.07), (outer_t0.x + 0.07, outer_t0.y - 0.07),
                                    (outer_t0.x + 0.07, outer_t0.y + 0.07), (outer_t0.x - 0.07, outer_t0.y + 0.07)]
                        add_prism_to_bm(rbm, ruv, post_pts, outer_t0.z - 0.05, outer_t0.z + 1.02, wood_idx, wood_idx, 0.5)

    rbm.normal_update()
    rbm.to_mesh(r_mesh)
    rbm.free()

    bpy.ops.object.select_all(action="DESELECT")
    col_obj.select_set(True)
    t_obj.select_set(True)
    r_obj.select_set(True)
    out_path = os.path.join(OUT_CHUNKS_DIR, "monterey_base_terrain_roads.glb")
    export_glb(out_path)
    print(
        f"[BLENDER] 已导出单一光滑碰撞底座+融合路口道路 -> {out_path} ({os.path.getsize(out_path)//1024} KB)\n"
        f"          路口/交叉裁剪路缘石段={curb_skipped} | 保留干净路段路缘石={curb_kept}"
    )
    return "monterey_base_terrain_roads.glb"


def build_building_chunks(buildings, terrain_grid):
    by_chunk = {}
    for b in buildings:
        by_chunk.setdefault(b["chunk"], []).append(b)

    exported = []
    for cid, b_list in sorted(by_chunk.items()):
        clear_scene()
        mat_lib = create_material_library()
        mesh = bpy.data.meshes.new(f"Buildings_{cid}")
        obj = bpy.data.objects.new(f"Buildings_{cid}", mesh)
        bpy.context.collection.objects.link(obj)
        mat_slots = attach_materials(obj, mat_lib)

        bm = bmesh.new()
        uv_layer = bm.loops.layers.uv.new("UVMap")

        cx_sum, cz_sum = 0.0, 0.0
        near_cnt = 0
        for b in b_list:
            bx, _, bz = b["center"]
            cx_sum += bx
            cz_sum += bz
            is_near = math.hypot(bx, bz) <= DETAIL_RADIUS_M
            if is_near:
                near_cnt += 1
            build_single_building(bm, uv_layer, b, mat_slots, terrain_grid, is_near=is_near)

        bm.normal_update()
        bm.to_mesh(mesh)
        bm.free()

        bpy.ops.object.select_all(action="DESELECT")
        obj.select_set(True)
        fname = f"buildings_{cid}.glb"
        out_path = os.path.join(OUT_CHUNKS_DIR, fname)
        export_glb(out_path)
        size_kb = os.path.getsize(out_path) // 1024
        exported.append({
            "id": cid,
            "file": f"res://assets/monterey/chunks/{fname}",
            "buildings": len(b_list),
            "detailed": near_cnt,
            "center_xz": [round(cx_sum / len(b_list), 1), round(cz_sum / len(b_list), 1)],
            "size_kb": size_kb,
        })

    print(f"[BLENDER] 已导出 {len(exported)} 个 M3 精雕建筑分块 GLB，总大小 {sum(e['size_kb'] for e in exported)/1024.0:.2f} MB")
    return exported


def main():
    args = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []
    os.makedirs(OUT_CHUNKS_DIR, exist_ok=True)
    os.makedirs(OUT_DATA_DIR, exist_ok=True)

    with open(os.path.join(OUT_DATA_DIR, "monterey_world_data.json"), "r", encoding="utf-8") as f:
        world = json.load(f)
    land_polygons = [polygon for polygon in world["land_polygons"] if len(polygon) >= 3]
    if not land_polygons:
        raise ValueError("Monterey 缺少有效陆域多边形")
    terrain_grid = world["terrain"]
    base_glb = build_terrain_and_roads_glb(terrain_grid, world["roads"], world["intersections"], land_polygons)
    if "--base-only" in args:
        return

    with open(os.path.join(COMPILED_DIR, "buildings.json"), "r", encoding="utf-8") as f:
        buildings_doc = json.load(f)

    chunk_entries = build_building_chunks(buildings_doc["buildings"], terrain_grid)

    index_doc = {
        "base_glb": f"res://assets/monterey/chunks/{base_glb}",
        "chunks": chunk_entries,
    }
    index_path = os.path.join(OUT_DATA_DIR, "monterey_chunks_index.json")
    with open(index_path, "w", encoding="utf-8") as f:
        json.dump(index_doc, f, indent=2, ensure_ascii=False)
    print(f"[BLENDER] M3 全部建城资产导出完毕！索引 -> {index_path}")


if __name__ == "__main__":
    main()
