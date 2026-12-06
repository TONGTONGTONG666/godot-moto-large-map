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

DETAIL_RADIUS_M = 560.0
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
    """Pack M4 共享材质槽库（与 Godot monterey_world.gd 严格一一对应）"""
    return {
        "mat_asphalt": make_pbr_material("monterey_asphalt", (0.16, 0.17, 0.19), roughness=0.72),
        "mat_sidewalk": make_pbr_material("monterey_concrete", (0.60, 0.59, 0.56), roughness=0.86),
        "mat_paver": make_pbr_material("monterey_sidewalk_paver", (0.56, 0.54, 0.50), roughness=0.58),
        "mat_stone_plinth": make_pbr_material("monterey_stone_plinth", (0.36, 0.34, 0.31), roughness=0.88),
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
        "mat_trim": make_pbr_material("monterey_trim_dark", (0.16, 0.18, 0.20), roughness=0.48, metallic=0.42),
        "mat_door_wood": make_pbr_material("monterey_door_wood", (0.28, 0.17, 0.10), roughness=0.65),
        "mat_window_day": make_pbr_material("monterey_upper_window", (0.12, 0.18, 0.24), roughness=0.10, metallic=0.25),
        "mat_window_warm": make_pbr_material("monterey_window_warm", (0.16, 0.20, 0.24), roughness=0.12, metallic=0.2,
                                             emission_color=(1.0, 0.76, 0.42), emission_strength=0.18),
        "mat_storefront": make_pbr_material("monterey_storefront_glass", (0.18, 0.22, 0.26), roughness=0.08, metallic=0.2,
                                            emission_color=(1.0, 0.78, 0.46), emission_strength=0.45),
        "mat_terrain_coast": make_pbr_material("monterey_coastal_rock", (0.34, 0.39, 0.30), roughness=0.92),
        "mat_awning_navy": make_pbr_material("monterey_awning_navy", (0.11, 0.22, 0.36), roughness=0.88),
        "mat_awning_burgundy": make_pbr_material("monterey_awning_burgundy", (0.46, 0.13, 0.14), roughness=0.88),
        "mat_awning_forest": make_pbr_material("monterey_awning_forest", (0.13, 0.29, 0.20), roughness=0.88),
        "mat_signboard": make_pbr_material("monterey_sign_lightbox", (0.88, 0.80, 0.62), roughness=0.42,
                                           emission_color=(1.0, 0.82, 0.56), emission_strength=0.6),
        "mat_neon_arch": make_pbr_material("monterey_neon_arch", (0.95, 0.76, 0.32), roughness=0.25,
                                           emission_color=(1.0, 0.72, 0.28), emission_strength=1.5),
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


def add_uv_quad(bm, uv_layer, p0: Vector, p1: Vector, p2: Vector, p3: Vector,
                mat_idx: int, u0=0.0, v0=0.0, u1=1.0, v1=1.0):
    try:
        f = bm.faces.new([bm.verts.new(p0), bm.verts.new(p1), bm.verts.new(p2), bm.verts.new(p3)])
    except ValueError:
        return None
    f.material_index = mat_idx
    uvs = [(u0, v0), (u1, v0), (u1, v1), (u0, v1)]
    for lp, uv in zip(f.loops, uvs):
        lp[uv_layer].uv = uv
    return f


def polygon_area_2d(pts_xy) -> float:
    area = 0.0
    n = len(pts_xy)
    for i in range(n):
        x0, y0 = pts_xy[i]
        x1, y1 = pts_xy[(i + 1) % n]
        area += x0 * y1 - x1 * y0
    return 0.5 * area


def inset_polygon_2d(pts_xy, dist: float):
    """对 CCW 简单多边形安全向内偏移 dist，若出现自交或退化则返回 None"""
    n = len(pts_xy)
    if n < 3 or n > 10:
        return None
    orig_area = polygon_area_2d(pts_xy)
    if orig_area < 75.0:
        return None
    xs = [p[0] for p in pts_xy]
    ys = [p[1] for p in pts_xy]
    min_x, max_x = min(xs), max(xs)
    min_y, max_y = min(ys), max(ys)

    lines = []
    for i in range(n):
        x0, y0 = pts_xy[i]
        x1, y1 = pts_xy[(i + 1) % n]
        dx, dy = x1 - x0, y1 - y0
        elen = math.hypot(dx, dy)
        if elen < dist * 2.4:
            return None
        # CCW 向内法向量 (-dy, dx) / elen
        nx, ny = -dy / elen, dx / elen
        lines.append((x0 + nx * dist, y0 + ny * dist, dx / elen, dy / elen))

    out = []
    for i in range(n):
        ax, ay, adx, ady = lines[(i - 1) % n]
        bx, by, bdx, bdy = lines[i]
        det = adx * bdy - ady * bdx
        if abs(det) < 0.18:
            # 近似共线，直接取内移中点
            out.append((bx, by))
            continue
        rx, ry = bx - ax, by - ay
        t = (rx * bdy - ry * bdx) / det
        ix, iy = ax + adx * t, ay + ady * t
        if ix < min_x or ix > max_x or iy < min_y or iy > max_y:
            return None
        if math.hypot(ix - pts_xy[i][0], iy - pts_xy[i][1]) > dist * 3.0:
            return None
        out.append((ix, iy))

    new_area = polygon_area_2d(out)
    if new_area < orig_area * 0.32 or new_area >= orig_area * 0.96:
        return None
    for i in range(n):
        ox0, oy0 = pts_xy[i]
        ox1, oy1 = pts_xy[(i + 1) % n]
        nx0, ny0 = out[i]
        nx1, ny1 = out[(i + 1) % n]
        if (ox1 - ox0) * (nx1 - nx0) + (oy1 - oy0) * (ny1 - ny0) <= 0.0:
            return None
    return out


def add_sign_tile_box(bm, uv_layer, p0: Vector, p1: Vector, p2: Vector, p3: Vector,
                      out_n: Vector, depth: float, trim_idx: int, sign_idx: int,
                      tile_id: int, double_sided: bool = False):
    """生成带深铁艺外框与精确 4x4 商铺招牌 UV 映射的立体发光灯箱"""
    add_quad_prism(bm, uv_layer, p0, p1, p2, p3, out_n, depth, trim_idx, 0.8)
    gx, gy = tile_id % 4, (tile_id // 4) % 4
    u0 = gx * 0.25 + 0.008
    u1 = (gx + 1) * 0.25 - 0.008
    # Blender/glTF V 轴翻转适配 Pillow 顶向下坐标
    v1 = 1.0 - gy * 0.25 - 0.008
    v0 = 1.0 - (gy + 1) * 0.25 + 0.008

    right = (p1 - p0)
    up = (p3 - p0)
    rw = right.length
    uh = up.length
    if rw < 0.2 or uh < 0.2:
        return
    rd = right / rw
    ud = up / uh
    pad = 0.04
    f0 = p0 + rd * pad + ud * pad + out_n * (depth + 0.012)
    f1 = p1 - rd * pad + ud * pad + out_n * (depth + 0.012)
    f2 = p2 - rd * pad - ud * pad + out_n * (depth + 0.012)
    f3 = p3 + rd * pad - ud * pad + out_n * (depth + 0.012)
    add_uv_quad(bm, uv_layer, f0, f1, f2, f3, sign_idx, u0, v0, u1, v1)
    if double_sided:
        b0 = p1 - rd * pad + ud * pad - out_n * 0.012
        b1 = p0 + rd * pad + ud * pad - out_n * 0.012
        b2 = p3 + rd * pad - ud * pad - out_n * 0.012
        b3 = p2 - rd * pad - ud * pad - out_n * 0.012
        add_uv_quad(bm, uv_layer, b0, b1, b2, b3, sign_idx, u0, v0, u1, v1)


def add_projecting_sign(bm, uv_layer, anchor: Vector, wall_out: Vector, wall_right: Vector,
                        trim_idx: int, sign_idx: int, tile_id: int, height: float = 1.75, width: float = 0.78):
    """生成从二楼外墙垂直挑出街道的复古铁艺双面发光侧挂灯箱（对标商业街夜景核心氛围）"""
    standoff = 0.26
    thick = 0.14
    # 上下两根铁艺吊臂支架
    for z_off in (0.18, height - 0.18):
        b0 = anchor + Vector((0, 0, z_off)) - wall_right * 0.035
        b1 = anchor + Vector((0, 0, z_off)) + wall_right * 0.035
        b2 = b1 + Vector((0, 0, 0.055))
        b3 = b0 + Vector((0, 0, 0.055))
        add_quad_prism(bm, uv_layer, b0, b1, b2, b3, wall_out, standoff + width * 0.85, trim_idx, 1.0)
    # 灯箱主体（平行于 wall_out 方向挑出，双面朝向来车方向）
    c0 = anchor + wall_out * standoff - wall_right * (thick * 0.5)
    c1 = anchor + wall_out * (standoff + width) - wall_right * (thick * 0.5)
    c2 = c1 + Vector((0, 0, height))
    c3 = c0 + Vector((0, 0, height))
    add_sign_tile_box(bm, uv_layer, c0, c1, c2, c3, wall_right, thick, trim_idx, sign_idx, tile_id, double_sided=True)


def add_recessed_window(bm, uv_layer, p0: Vector, p1: Vector, p2: Vector, p3: Vector,
                        out_n: Vector, wall_idx: int, trim_idx: int, concrete_idx: int,
                        glass_idx: int, seed_u: float, v_div: int = 1, h_div: int = 1):
    """生成真三维深凹 0.26m 窗井：四周厚框壁、突出石窗台、突出古典窗楣、细铁艺十字棂与室内视差玻璃"""
    right = p1 - p0
    up = p3 - p0
    w = right.length
    h = up.length
    if w < 0.65 or h < 0.75:
        return
    rd = right / w
    ud = up / h
    frame_d = 0.24
    frame_t = 0.11

    # 四周厚框形成 0.24m 深凹窗井（玻璃退在最里面，白模侧光下有深阴影！）
    # 左侧竖框
    add_quad_prism(bm, uv_layer, p0, p0 + rd * frame_t, p3 + rd * frame_t, p3, out_n, frame_d, wall_idx, 0.3)
    # 右侧竖框
    add_quad_prism(bm, uv_layer, p1 - rd * frame_t, p1, p2, p2 - rd * frame_t, out_n, frame_d, wall_idx, 0.3)
    # 底部突出厚重石窗台
    sill0 = p0 - rd * 0.12 - ud * 0.12
    sill1 = p1 + rd * 0.12 - ud * 0.12
    add_quad_prism(bm, uv_layer, sill0, sill1, sill1 + ud * 0.14, sill0 + ud * 0.14, out_n, frame_d + 0.12, concrete_idx, 0.5)
    # 顶部突出古典窗楣（Lintel）
    lin0 = p3 - rd * 0.14
    lin1 = p2 + rd * 0.14
    add_quad_prism(bm, uv_layer, lin0, lin1, lin1 + ud * 0.20, lin0 + ud * 0.20, out_n, frame_d + 0.10, concrete_idx, 0.5)

    # 内凹玻璃面（贴近原始墙面 +0.035m，比外框凹进 0.205m！UV 映射给 3D 室内视差 Shader）
    g0 = p0 + rd * frame_t + ud * 0.02 + out_n * 0.045
    g1 = p1 - rd * frame_t + ud * 0.02 + out_n * 0.045
    g2 = p2 - rd * frame_t - ud * 0.02 + out_n * 0.045
    g3 = p3 + rd * frame_t - ud * 0.02 + out_n * 0.045
    # 用整数单元格 UV 偏置给每个房间独立随机陈设与开关灯种子（小数部分保持 0..1 室内坐标）
    u_off = float(int(seed_u) % 16)
    v_off = float(int(seed_u // 16) % 16)
    add_uv_quad(bm, uv_layer, g0, g1, g2, g3, glass_idx, u_off + 0.02, v_off + 0.02, u_off + 0.98, v_off + 0.98)

    # 细青铜铁艺窗棂（比玻璃凸出 0.06m，依然在窗井凹槽内）
    add_window_mullions(bm, uv_layer, g0, g1, g2, g3, out_n, trim_idx, vertical_div=v_div, horizontal_div=h_div)


def add_octagonal_turret(bm, uv_layer, cx: float, cy: float, base_z: float,
                         wall_idx: int, trim_idx: int, roof_idx: int, glass_idx: int, concrete_idx: int):
    """在主街醒目转角英雄建筑顶部精雕八角采光穹顶塔楼"""
    rad = 2.65
    tower_h = 4.2
    segs = 8
    pts = [(cx + math.cos(a * math.tau / segs) * rad, cy + math.sin(a * math.tau / segs) * rad) for a in range(segs)]
    # 塔基挑檐环
    base_pts = [(cx + math.cos(a * math.tau / segs) * (rad + 0.35), cy + math.sin(a * math.tau / segs) * (rad + 0.35)) for a in range(segs)]
    add_prism_to_bm(bm, uv_layer, base_pts, base_z - 0.2, base_z + 0.35, concrete_idx, concrete_idx, 0.4)
    # 塔身八面柱体 + 顶部深檐口
    add_prism_to_bm(bm, uv_layer, pts, base_z + 0.35, base_z + tower_h, wall_idx, roof_idx, 0.25)
    cap_pts = [(cx + math.cos(a * math.tau / segs) * (rad + 0.42), cy + math.sin(a * math.tau / segs) * (rad + 0.42)) for a in range(segs)]
    add_prism_to_bm(bm, uv_layer, cap_pts, base_z + tower_h - 0.15, base_z + tower_h + 0.32, trim_idx, roof_idx, 0.4)
    # 八面塔窗（夜间通亮成为天际线灯塔）
    for a in range(segs):
        x0, y0 = pts[a]
        x1, y1 = pts[(a + 1) % segs]
        dx, dy = x1 - x0, y1 - y0
        elen = math.hypot(dx, dy)
        if elen < 0.8:
            continue
        out_n = Vector((dy / elen, -dx / elen, 0.0))
        wp0 = Vector((x0 + dx * 0.22, y0 + dy * 0.22, base_z + 1.05))
        wp1 = Vector((x0 + dx * 0.78, y0 + dy * 0.78, base_z + 1.05))
        wp2 = wp1 + Vector((0, 0, 2.25))
        wp3 = wp0 + Vector((0, 0, 2.25))
        add_uv_quad(bm, uv_layer, wp0 + out_n * 0.08, wp1 + out_n * 0.08, wp2 + out_n * 0.08, wp3 + out_n * 0.08,
                    glass_idx, float(a) + 0.04, 1.04, float(a) + 0.96, 1.96)
        add_window_mullions(bm, uv_layer, wp0 + out_n * 0.09, wp1 + out_n * 0.09, wp2 + out_n * 0.09, wp3 + out_n * 0.09,
                            out_n, trim_idx, vertical_div=1, horizontal_div=1)
    # 双层优雅弧形尖顶穹顶 + 避雷尖针
    z_top = base_z + tower_h + 0.32
    mid_r = rad * 0.68
    mid_z = z_top + 2.35
    apex_z = z_top + 4.45
    ring0 = [bm.verts.new((px, py, z_top)) for px, py in cap_pts]
    ring1 = [bm.verts.new((cx + math.cos(a * math.tau / segs) * mid_r, cy + math.sin(a * math.tau / segs) * mid_r, mid_z)) for a in range(segs)]
    apex = bm.verts.new((cx, cy, apex_z))
    for a in range(segs):
        b = (a + 1) % segs
        add_box_uv_face(bm, [ring0[a], ring0[b], ring1[b], ring1[a]], roof_idx, uv_layer, 0.35)
        add_box_uv_face(bm, [ring1[a], ring1[b], apex], roof_idx, uv_layer, 0.35)
    # 尖针
    sp_pts = [(cx + math.cos(a * math.tau / 6) * 0.08, cy + math.sin(a * math.tau / 6) * 0.08) for a in range(6)]
    add_prism_to_bm(bm, uv_layer, sp_pts, apex_z - 0.1, apex_z + 1.55, trim_idx, trim_idx, 0.8)


def build_single_building(bm, uv_layer, bld, mat_slots, terrain_grid, is_near: bool):
    raw_xy = [(p[0], -p[1]) for p in bld["footprint"]]
    pts_xy = ensure_ccw_2d(raw_xy)
    if len(pts_xy) < 3:
        return

    b_hash = abs(hash(bld["id"]))
    center_x, _, center_z = bld["center"]
    is_crossover = any(math.hypot(center_x - x, center_z - z) < 0.75 for x, z in ELEVATED_CROSSOVERS)

    vert_grounds = [sample_grid_height(terrain_grid, px, -py) for px, py in pts_xy]
    min_g = min(vert_grounds)
    avg_g = sum(vert_grounds) / len(vert_grounds)
    max_g = max(vert_grounds)
    slope_diff = max_g - min_g

    height = bld["height"]
    style = bld["style"]
    roof_kind = bld["roof"]
    floors = max(1, bld["floors"])

    # 统一水平基准标高 + 深暖灰砌石阶梯台基/挡土墙（彻底消除斜坡建筑门窗歪斜的毛病！）
    if is_crossover:
        base_z = max_g + CROSSOVER_CLEARANCE_M
        floor_z = base_z
        top_z = base_z + 3.4
        floors = 1
    else:
        base_z = min_g - 1.8
        # 水平首层基准略高于建筑平均地势低侧，陡坡处用厚重石砌台基稳稳托平
        floor_z = min_g + min(1.35, slope_diff * 0.42) + 0.18
        top_z = max(floor_z + 4.4, max_g + 3.6, avg_g + height)

    # 6 套加州海湾墙面材质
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
    plinth_idx = mat_slots["mat_stone_plinth"]
    door_idx = mat_slots["mat_door_wood"]
    store_idx = mat_slots["mat_storefront"]
    upper_win_idx = mat_slots["mat_window_day"]
    sign_idx = mat_slots["mat_signboard"]

    cx = sum(p[0] for p in pts_xy) / len(pts_xy)
    cy = sum(p[1] for p in pts_xy) / len(pts_xy)

    # 判断核心区建筑是否启用“真三维 1.15m 内退首层商业骑楼柱廊”
    total_h = top_z - floor_z
    first_floor_h = 3.75
    arcade_pts = None
    if is_near and not is_crossover and total_h >= 6.4 and bld["area_m2"] >= 90.0:
        arcade_pts = inset_polygon_2d(pts_xy, 1.12)

    # 1. 建筑主体结构：水平石砌台基 + 真内退商业骑楼底廊 + 柱廊 + 上层主楼体
    if is_crossover:
        add_prism_to_bm(bm, uv_layer, pts_xy, base_z, top_z, wall_idx, roof_idx, uv_scale=0.22)
    else:
        # 深暖灰砌石台基与挡土墙（稳稳扎根地面，彻底消灭建筑悬空与歪斜）
        add_prism_to_bm(bm, uv_layer, pts_xy, base_z, floor_z, plinth_idx, concrete_idx, uv_scale=0.32)
        # 台基石砌水平压顶线脚
        cap_plinth = []
        for px, py in pts_xy:
            vx, vy = px - cx, py - cy
            d = math.hypot(vx, vy)
            out = 0.16 if d > 0.1 else 0.0
            cap_plinth.append((px + (vx / d) * out if d > 0.1 else px, py + (vy / d) * out if d > 0.1 else py))
        add_prism_to_bm(bm, uv_layer, cap_plinth, floor_z - 0.16, floor_z + 0.06, concrete_idx, concrete_idx, uv_scale=0.4)

        if arcade_pts is not None:
            # 首层内退 1.12m 形成深邃商业骑楼长廊！
            arcade_top = floor_z + first_floor_h
            add_prism_to_bm(bm, uv_layer, arcade_pts, floor_z, arcade_top, wall_idx, None, uv_scale=0.22)
            # 骑楼上方厚重挑梁 + 二楼及以上恢复大轮廓实体（天然悬挑阴影极强！）
            beam_bot = arcade_top - 0.52
            add_prism_to_bm(bm, uv_layer, pts_xy, beam_bot, top_z, wall_idx, roof_idx, uv_scale=0.22)
            # 骑楼天花板底面（朝下封口，避免抬头穿帮）
            ceil_v = [bm.verts.new((px, py, beam_bot)) for px, py in reversed(pts_xy)]
            add_box_uv_face(bm, ceil_v, concrete_idx, uv_layer, uv_scale=0.35)
            # 沿原始外轮廓竖立厚重骑楼立柱（带石砌柱础 + 柱头线条）
            n_out = len(pts_xy)
            for i in range(n_out):
                x0, y0 = pts_xy[i]
                x1, y1 = pts_xy[(i + 1) % n_out]
                elen = math.hypot(x1 - x0, y1 - y0)
                if elen < 2.2:
                    continue
                dx, dy = (x1 - x0) / elen, (y1 - y0) / elen
                in_nx, in_ny = -dy, dx
                col_cnt = max(2, int(round(elen / 4.2)) + 1)
                for ci in range(col_cnt):
                    frac = ci / max(1, col_cnt - 1)
                    # 首尾立柱微内移 0.28m 贴合转角
                    pos_s = 0.28 + frac * max(0.0, elen - 0.56)
                    px = x0 + dx * pos_s + in_nx * 0.26
                    py = y0 + dy * pos_s + in_ny * 0.26
                    cw = 0.26
                    col_pts = [(px - cw, py - cw), (px + cw, py - cw), (px + cw, py + cw), (px - cw, py + cw)]
                    add_prism_to_bm(bm, uv_layer, col_pts, floor_z, beam_bot + 0.04, wall_idx, None, uv_scale=0.3)
                    # 柱础
                    cw2 = 0.33
                    b_pts = [(px - cw2, py - cw2), (px + cw2, py - cw2), (px + cw2, py + cw2), (px - cw2, py + cw2)]
                    add_prism_to_bm(bm, uv_layer, b_pts, floor_z, floor_z + 0.52, plinth_idx, concrete_idx, uv_scale=0.4)
                    # 柱头
                    add_prism_to_bm(bm, uv_layer, b_pts, beam_bot - 0.24, beam_bot + 0.02, concrete_idx, concrete_idx, uv_scale=0.4)
        else:
            add_prism_to_bm(bm, uv_layer, pts_xy, floor_z, top_z, wall_idx, roof_idx, uv_scale=0.22)

    # 2. 双层深挑檐（突出 0.52m，白模侧光下轮廓极其硬朗！）
    cornice_pts = []
    cornice_sub = []
    for px, py in pts_xy:
        vx, vy = px - cx, py - cy
        d = math.hypot(vx, vy)
        out1 = 0.52 if d > 0.1 else 0.0
        out2 = 0.30 if d > 0.1 else 0.0
        cornice_pts.append((px + (vx / d) * out1 if d > 0.1 else px, py + (vy / d) * out1 if d > 0.1 else py))
        cornice_sub.append((px + (vx / d) * out2 if d > 0.1 else px, py + (vy / d) * out2 if d > 0.1 else py))
    add_prism_to_bm(bm, uv_layer, cornice_sub, top_z - 0.36, top_z - 0.06, concrete_idx, None, uv_scale=0.4)
    add_prism_to_bm(bm, uv_layer, cornice_pts, top_z - 0.08, top_z + 0.36, trim_idx, roof_idx, uv_scale=0.4)

    # 3. 立体丰富天际线屋顶（坡屋顶 + 工业天窗 + 商业退台阁楼 + 英雄地标八角塔楼与水族馆烟囱群）
    if not is_crossover:
        is_aquarium_hero = (math.hypot(center_x + 28.0, center_z + 40.0) < 95.0 and bld["area_m2"] > 360.0)
        is_turret_hero = (is_near and not is_aquarium_hero and math.hypot(center_x - 25.0, center_z - 20.0) < 160.0
                          and 180.0 < bld["area_m2"] < 900.0 and (b_hash % 9 == 0))
        use_pitched = (roof_kind in ("gable_metal", "pitched_tile") or (b_hash % 3 == 0)) and len(pts_xy) <= 14 and not is_turret_hero
        if use_pitched:
            ridge_h = min(4.1, max(1.6, math.sqrt(bld["area_m2"]) * 0.17))
            apex = bm.verts.new((cx, cy, top_z + 0.36 + ridge_h))
            ring_v = [bm.verts.new((px, py, top_z + 0.34)) for px, py in cornice_pts]
            n_r = len(ring_v)
            r_mat = mat_slots["mat_metal_roof"] if style == "cannery_brick" else mat_slots["mat_tile_roof"]
            for i in range(n_r):
                j = (i + 1) % n_r
                add_box_uv_face(bm, [ring_v[i], ring_v[j], apex], r_mat, uv_layer, uv_scale=0.22)
            # 工业高侧采光天窗（Clerestory）
            if style == "cannery_brick" and bld["area_m2"] > 340.0:
                cl_pts = [(cx + (px - cx) * 0.45, cy + (py - cy) * 0.45) for px, py in pts_xy]
                add_prism_to_bm(bm, uv_layer, cl_pts, top_z + ridge_h * 0.40, top_z + ridge_h * 0.92 + 1.35,
                                upper_win_idx, r_mat, uv_scale=0.4)
        else:
            # 女儿墙 + 商业多层级退台阁楼（Setback Penthouse，显著提升城市天际线层次！）
            parapet_pts = [(cx + (px - cx) * 0.94, cy + (py - cy) * 0.94) for px, py in pts_xy]
            add_prism_to_bm(bm, uv_layer, parapet_pts, top_z + 0.34, top_z + 1.05, wall_idx, concrete_idx, uv_scale=0.3)
            if bld["area_m2"] > 140.0:
                set_pts = [(cx + (px - cx) * 0.62, cy + (py - cy) * 0.62) for px, py in pts_xy]
                ph_h = 2.45 if bld["area_m2"] > 300.0 else 1.65
                add_prism_to_bm(bm, uv_layer, set_pts, top_z + 1.0, top_z + 1.0 + ph_h, wall_idx, roof_idx, uv_scale=0.25)
                set_cap = [(cx + (px - cx) * 0.66, cy + (py - cy) * 0.66) for px, py in pts_xy]
                add_prism_to_bm(bm, uv_layer, set_cap, top_z + 0.92 + ph_h, top_z + 1.24 + ph_h, trim_idx, roof_idx, uv_scale=0.4)

        # 英雄地标 2：蒙特雷湾水族馆标志性多排工业大烟囱群
        if is_aquarium_hero or (bld.get("is_landmark") and style == "cannery_brick"):
            chimney_offsets = [(-5.5, -2.5), (-1.8, -2.5), (1.8, -2.5), (5.5, -2.5), (-2.2, 2.5), (2.2, 2.5)] if is_aquarium_hero else [(-2.4, 0.0), (2.4, 0.0)]
            for si, (ox, oy) in enumerate(chimney_offsets):
                ch_pts = [(cx + ox + math.cos(a * math.tau / 10.0) * 0.62, cy + oy + math.sin(a * math.tau / 10.0) * 0.62) for a in range(10)]
                ch_top = top_z + 8.5 + (si % 3) * 1.4
                add_prism_to_bm(bm, uv_layer, ch_pts, top_z + 0.4, ch_top, mat_slots["mat_metal_roof"], trim_idx, uv_scale=0.5)
                ring_pts = [(cx + ox + math.cos(a * math.tau / 10.0) * 0.78, cy + oy + math.sin(a * math.tau / 10.0) * 0.78) for a in range(10)]
                add_prism_to_bm(bm, uv_layer, ring_pts, ch_top - 0.45, ch_top + 0.12, trim_idx, trim_idx, uv_scale=0.6)

        # 英雄地标 3：主街转角八角尖顶塔楼
        if is_turret_hero:
            # 选最靠近 Cannery Row 方向的一个顶角建八角塔楼
            best_v = min(pts_xy, key=lambda p: math.hypot(p[0], p[1]))
            tx = best_v[0] * 0.68 + cx * 0.32
            ty = best_v[1] * 0.68 + cy * 0.32
            add_octagonal_turret(bm, uv_layer, tx, ty, top_z + 0.36, wall_idx, trim_idx,
                                 mat_slots["mat_metal_roof"], store_idx, concrete_idx)

    # 4. 立面门窗、骑楼橱窗与发光店招：全城 657 栋 100% 覆盖（彻底告别 467 栋远景光板盒！）
    n = len(pts_xy)
    awning_keys = ("mat_awning_navy", "mat_awning_burgundy", "mat_awning_forest")
    awning_idx = mat_slots[awning_keys[b_hash % 3]]

    # 4a. 若启用首层真内退骑楼，在内退内墙上铺满大尺度 3D 室内视差落地橱窗与实木大门！
    if arcade_pts is not None:
        n_in = len(arcade_pts)
        for i in range(n_in):
            x0, y0 = arcade_pts[i]
            x1, y1 = arcade_pts[(i + 1) % n_in]
            elen = math.hypot(x1 - x0, y1 - y0)
            if elen < 3.0:
                continue
            dx, dy = (x1 - x0) / elen, (y1 - y0) / elen
            out_n = Vector((dy, -dx, 0.0))
            bay_w = 3.2
            cnt = min(10, max(1, int((elen - 0.6) // bay_w)))
            margin = (elen - cnt * bay_w) * 0.5
            door_slot = cnt // 2
            for k in range(cnt):
                s0 = margin + k * bay_w + 0.18
                s1 = s0 + bay_w - 0.36
                if k == door_slot and elen >= 5.0:
                    dp0 = Vector((x0 + dx * (s0 + 0.25), y0 + dy * (s0 + 0.25), floor_z + 0.04))
                    dp1 = Vector((x0 + dx * (s1 - 0.25), y0 + dy * (s1 - 0.25), floor_z + 0.04))
                    dh = 2.65
                    add_quad_prism(bm, uv_layer, dp0, dp1, dp1 + Vector((0, 0, dh)), dp0 + Vector((0, 0, dh)), out_n, 0.14, trim_idx, 0.7)
                    add_box_uv_face(bm, [
                        bm.verts.new(dp0 + Vector((dx * 0.12, dy * 0.12, 0.06)) + out_n * 0.16),
                        bm.verts.new(dp1 - Vector((dx * 0.12, dy * 0.12, -0.06)) + out_n * 0.16),
                        bm.verts.new(dp1 - Vector((dx * 0.12, dy * 0.12, -(dh - 0.14))) + out_n * 0.16),
                        bm.verts.new(dp0 + Vector((dx * 0.12, dy * 0.12, dh - 0.14)) + out_n * 0.16),
                    ], door_idx, uv_layer, 0.6)
                else:
                    wz0 = floor_z + 0.34
                    wz1 = floor_z + first_floor_h - 0.62
                    wp0 = Vector((x0 + dx * s0, y0 + dy * s0, wz0))
                    wp1 = Vector((x0 + dx * s1, y0 + dy * s1, wz0))
                    wp2 = Vector((x0 + dx * s1, y0 + dy * s1, wz1))
                    wp3 = Vector((x0 + dx * s0, y0 + dy * s0, wz1))
                    u_off = float((b_hash + i * 7 + k * 5) % 16)
                    v_off = float(((b_hash // 7) + k) % 16)
                    add_uv_quad(bm, uv_layer, wp0 + out_n * 0.05, wp1 + out_n * 0.05,
                                wp2 + out_n * 0.05, wp3 + out_n * 0.05,
                                store_idx, u_off + 0.02, v_off + 0.02, u_off + 0.98, v_off + 0.98)
                    add_window_mullions(bm, uv_layer, wp0 + out_n * 0.07, wp1 + out_n * 0.07,
                                        wp2 + out_n * 0.07, wp3 + out_n * 0.07, out_n, trim_idx, vertical_div=2, horizontal_div=1)

    # 4b. 外立面循环：处理非骑楼首层橱窗、骑楼外沿遮阳棚与横排发光灯箱、二楼真凹窗井/阳台/竖排侧挂灯箱，以及远景全楼层窗列
    for i in range(n):
        x0, y0 = pts_xy[i]
        x1, y1 = pts_xy[(i + 1) % n]
        edge_len = math.hypot(x1 - x0, y1 - y0)
        if edge_len < 3.4:
            continue
        dir_x = (x1 - x0) / edge_len
        dir_y = (y1 - y0) / edge_len
        out_n = Vector((dir_y, -dir_x, 0.0))
        wall_right = Vector((dir_x, dir_y, 0.0))

        # 远景建筑（> 560m）：轻量但绝非光板盒！保留完整全楼层室内视差窗列 + 水平腰线
        if not is_near:
            if not is_crossover and total_h >= 3.2:
                max_fl_far = min(floors, 5)
                for fl in range(0, max_fl_far):
                    wz0 = floor_z + fl * 3.35 + 0.78
                    wz1 = wz0 + 1.55
                    if wz1 > top_z - 0.50:
                        break
                    bay_w = 3.4
                    cnt = min(8, max(1, int((edge_len - 1.2) // bay_w)))
                    margin = (edge_len - cnt * bay_w) * 0.5
                    for k in range(cnt):
                        s0 = margin + k * bay_w + 0.6
                        s1 = s0 + 1.55
                        g0 = Vector((x0 + dir_x * s0, y0 + dir_y * s0, wz0)) + out_n * 0.08
                        g1 = Vector((x0 + dir_x * s1, y0 + dir_y * s1, wz0)) + out_n * 0.08
                        g2 = Vector((x0 + dir_x * s1, y0 + dir_y * s1, wz1)) + out_n * 0.08
                        g3 = Vector((x0 + dir_x * s0, y0 + dir_y * s0, wz1)) + out_n * 0.08
                        u_off = float((b_hash + fl * 11 + i * 5 + k * 3) % 16)
                        v_off = float((fl + i) % 16)
                        add_uv_quad(bm, uv_layer, g0, g1, g2, g3, upper_win_idx, u_off + 0.03, v_off + 0.03, u_off + 0.97, v_off + 0.97)
                        # 简易突出窗台增加立体感
                        add_quad_prism(bm, uv_layer, g0 - out_n * 0.08 - Vector((0, 0, 0.09)),
                                       g1 - out_n * 0.08 - Vector((0, 0, 0.09)),
                                       g1 - out_n * 0.08, g0 - out_n * 0.08, out_n, 0.18, concrete_idx, 0.5)
            continue

        # === 核心区（<= 560m）电影级全三维精雕 ===
        # 厚重水平楼层腰线 + 突出罗马壁柱
        if not is_crossover and total_h >= 5.2 and edge_len >= 5.0:
            belt_z = floor_z + first_floor_h - 0.12
            if belt_z + 0.34 < top_z - 0.5:
                bp0 = Vector((x0, y0, belt_z))
                bp1 = Vector((x1, y1, belt_z))
                add_quad_prism(bm, uv_layer, bp0, bp1, bp1 + Vector((0, 0, 0.32)), bp0 + Vector((0, 0, 0.32)),
                               out_n, 0.26, concrete_idx, 0.5)
            pil_cnt = min(7, max(2, int(edge_len // 5.4) + 1))
            pil_z0 = (floor_z + first_floor_h - 0.52) if arcade_pts is not None else floor_z
            for pi in range(pil_cnt):
                frac = pi / max(1, pil_cnt - 1)
                ps = 0.32 + frac * max(0.0, edge_len - 0.64)
                pp0 = Vector((x0 + dir_x * (ps - 0.24), y0 + dir_y * (ps - 0.24), pil_z0))
                pp1 = Vector((x0 + dir_x * (ps + 0.24), y0 + dir_y * (ps + 0.24), pil_z0))
                add_quad_prism(bm, uv_layer, pp0, pp1, Vector((pp1.x, pp1.y, top_z - 0.28)),
                               Vector((pp0.x, pp0.y, top_z - 0.28)), out_n, 0.20, wall_idx, 0.25)

        # 首层骑楼外沿横排发光灯箱 + 彩色斜遮阳棚
        if not is_crossover and arcade_pts is not None and edge_len >= 5.5:
            sign_w = min(3.4, edge_len * 0.44)
            smid = edge_len * 0.5
            sp0 = Vector((x0 + dir_x * (smid - sign_w * 0.5), y0 + dir_y * (smid - sign_w * 0.5), floor_z + first_floor_h - 0.42))
            sp1 = Vector((x0 + dir_x * (smid + sign_w * 0.5), y0 + dir_y * (smid + sign_w * 0.5), floor_z + first_floor_h - 0.42))
            add_sign_tile_box(bm, uv_layer, sp0, sp1, sp1 + Vector((0, 0, 0.76)), sp0 + Vector((0, 0, 0.76)),
                              out_n, 0.24, trim_idx, sign_idx, (b_hash + i * 3) % 16)
            if (b_hash + i) % 2 == 0:
                aw_z = floor_z + first_floor_h - 0.48
                add_slanted_awning(bm, uv_layer, x0 + dir_x * 0.6, y0 + dir_y * 0.6,
                                   x1 - dir_x * 0.6, y1 - dir_y * 0.6, aw_z, out_n, 1.15, 0.62, awning_idx)

        # 非骑楼核心建筑的首层：深凹 0.26m 落地商铺橱窗 + 实木大门 + 发光招牌 + 斜遮阳棚
        if not is_crossover and arcade_pts is None and total_h >= 3.4 and edge_len >= 4.4:
            bay_w = 3.15
            count = min(9, max(1, int((edge_len - 0.9) // bay_w)))
            margin = (edge_len - count * bay_w) * 0.5
            has_awning = ((b_hash + i * 3) % 2 == 0) and (edge_len >= 6.0)
            door_slot = count // 2
            for k in range(count):
                s0 = margin + k * bay_w + 0.26
                s1 = s0 + bay_w - 0.52
                if k == door_slot and edge_len >= 6.0:
                    dz0 = floor_z + 0.04
                    dz1 = min(floor_z + 2.65, top_z - 0.65)
                    if dz1 > dz0 + 1.5:
                        dp0 = Vector((x0 + dir_x * (s0 + 0.30), y0 + dir_y * (s0 + 0.30), dz0))
                        dp1 = Vector((x0 + dir_x * (s1 - 0.30), y0 + dir_y * (s1 - 0.30), dz0))
                        add_quad_prism(bm, uv_layer, dp0, dp1, dp1 + Vector((0, 0, dz1 - dz0)),
                                       dp0 + Vector((0, 0, dz1 - dz0)), out_n, 0.22, trim_idx, 0.6)
                        in_p0 = dp0 + Vector((dir_x * 0.14, dir_y * 0.14, 0.06)) + out_n * 0.07
                        in_p1 = dp1 - Vector((dir_x * 0.14, dir_y * 0.14, -0.06)) + out_n * 0.07
                        add_box_uv_face(bm, [bm.verts.new(in_p0), bm.verts.new(in_p1),
                                             bm.verts.new(in_p1 + Vector((0, 0, dz1 - dz0 - 0.16))),
                                             bm.verts.new(in_p0 + Vector((0, 0, dz1 - dz0 - 0.16)))], door_idx, uv_layer, 0.6)
                        if dz1 + 0.72 < top_z - 0.25:
                            sp0 = Vector((dp0.x - dir_x * 0.45, dp0.y - dir_y * 0.45, dz1 + 0.14))
                            sp1 = Vector((dp1.x + dir_x * 0.45, dp1.y + dir_y * 0.45, dz1 + 0.14))
                            add_sign_tile_box(bm, uv_layer, sp0, sp1, sp1 + Vector((0, 0, 0.66)), sp0 + Vector((0, 0, 0.66)),
                                              out_n, 0.22, trim_idx, sign_idx, (b_hash + i * 5 + k) % 16)
                    continue
                wz0 = floor_z + 0.40
                wz1 = min(floor_z + 2.85, top_z - 0.65)
                if wz1 <= wz0 + 0.9:
                    continue
                p0 = Vector((x0 + dir_x * s0, y0 + dir_y * s0, wz0))
                p1 = Vector((x0 + dir_x * s1, y0 + dir_y * s1, wz0))
                p2 = Vector((x0 + dir_x * s1, y0 + dir_y * s1, wz1))
                p3 = Vector((x0 + dir_x * s0, y0 + dir_y * s0, wz1))
                add_recessed_window(bm, uv_layer, p0, p1, p2, p3, out_n, wall_idx, trim_idx, concrete_idx,
                                    store_idx, float(b_hash + i * 11 + k * 7), v_div=2, h_div=1)
                if has_awning and wz1 + 0.42 < top_z - 0.30:
                    add_slanted_awning(bm, uv_layer, p3.x, p3.y, p2.x, p2.y, wz1 + 0.38, out_n, 1.05, 0.58, awning_idx)

        # 二层及以上：0.24m 真凹窗井 + 挑檐铁艺小阳台 + 竖排外挑双面发光商业灯箱！
        base_upper = floor_z
        max_fl = 1 if is_crossover else min(floors, 5)
        start_fl = 0 if is_crossover else 1
        for fl in range(start_fl, max_fl):
            wz0 = (base_upper + 0.65) if is_crossover else (base_upper + first_floor_h + (fl - 1) * 3.35 + 0.68)
            wz1 = wz0 + 1.68
            if wz1 > top_z - 0.50:
                break
            bay_w = 2.85
            count = min(9, max(1, int((edge_len - 1.0) // bay_w)))
            margin = (edge_len - count * bay_w) * 0.5
            has_balcony = (not is_crossover) and (fl == 1) and ((b_hash + i) % 2 == 0) and (edge_len >= 7.0)
            for k in range(count):
                s0 = margin + k * bay_w + 0.46
                s1 = s0 + 1.56
                p0 = Vector((x0 + dir_x * s0, y0 + dir_y * s0, wz0))
                p1 = Vector((x0 + dir_x * s1, y0 + dir_y * s1, wz0))
                p2 = Vector((x0 + dir_x * s1, y0 + dir_y * s1, wz1))
                p3 = Vector((x0 + dir_x * s0, y0 + dir_y * s0, wz1))
                add_recessed_window(bm, uv_layer, p0, p1, p2, p3, out_n, wall_idx, trim_idx, concrete_idx,
                                    upper_win_idx, float(b_hash + fl * 19 + i * 7 + k * 13), v_div=1, h_div=1)
                if has_balcony and k in (0, count - 1):
                    add_balcony(bm, uv_layer, p0 + Vector((-dir_x * 0.22, -dir_y * 0.22, -0.22)),
                                p1 + Vector((dir_x * 0.22, dir_y * 0.22, -0.22)), out_n, concrete_idx, trim_idx)

        # 二楼外挑竖排侧挂发光招牌灯箱（每条长临街面挂 1-2 块，商业街夜晚纵深感直接炸裂！）
        if not is_crossover and total_h >= 6.4 and edge_len >= 7.5:
            sign_z = floor_z + first_floor_h + 0.55
            if sign_z + 1.9 < top_z - 0.3:
                slots = [0.22, 0.78] if edge_len >= 16.0 else [0.25 if (b_hash + i) % 2 == 0 else 0.75]
                for si, frac in enumerate(slots):
                    anchor = Vector((x0 + dir_x * (edge_len * frac), y0 + dir_y * (edge_len * frac), sign_z))
                    add_projecting_sign(bm, uv_layer, anchor, out_n, wall_right, trim_idx, sign_idx,
                                        (b_hash + i * 7 + si * 5) % 16, height=1.78, width=0.78)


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
    walk_idx = r_slots["mat_paver"]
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

    print(f"[BLENDER] 已导出 {len(exported)} 个 M4 电影级精雕建筑分块 GLB，总大小 {sum(e['size_kb'] for e in exported)/1024.0:.2f} MB")
    return exported


def add_cannery_arch(bm, uv_layer, center_xz, yaw: float, road_half_w: float,
                     terrain_grid, mat_slots, sign_tile: int = 0):
    """在 Cannery Row 主干道架设复古铁艺霓虹地标跨街拱门（净空 5.4m 绝不挡车）"""
    gx, gz = center_xz
    # Godot yaw：forward = (-sin(yaw), -cos(yaw)) in XZ；转换到 Blender XY=(x, -z)
    fwd_x = -math.sin(yaw)
    fwd_y = math.cos(yaw)
    right_x = fwd_y
    right_y = -fwd_x
    fwd = Vector((fwd_x, fwd_y, 0.0))
    right = Vector((right_x, right_y, 0.0))

    cx, cy = gx, -gz
    span_half = road_half_w + 1.45  # 柱脚稳落人行道外缘，绝不占行车道
    g_center = sample_grid_height(terrain_grid, gx, gz)
    g_l = sample_grid_height(terrain_grid, gx - right_x * span_half, gz + right_y * span_half)
    g_r = sample_grid_height(terrain_grid, gx + right_x * span_half, gz - right_y * span_half)
    clear_z = max(g_center, g_l, g_r) + 5.45

    plinth_idx = mat_slots["mat_stone_plinth"]
    trim_idx = mat_slots["mat_trim"]
    neon_idx = mat_slots["mat_neon_arch"]
    sign_idx = mat_slots["mat_signboard"]
    conc_idx = mat_slots["mat_sidewalk"]

    def local_pt(rx: float, fy: float, z: float) -> Vector:
        return Vector((cx + right_x * rx + fwd_x * fy, cy + right_y * rx + fwd_y * fy, z))

    def add_oriented_box(rx0, rx1, fy0, fy1, z0, z1, m_idx, uvs=0.5):
        pts = [
            (cx + right_x * rx0 + fwd_x * fy0, cy + right_y * rx0 + fwd_y * fy0),
            (cx + right_x * rx1 + fwd_x * fy0, cy + right_y * rx1 + fwd_y * fy0),
            (cx + right_x * rx1 + fwd_x * fy1, cy + right_y * rx1 + fwd_y * fy1),
            (cx + right_x * rx0 + fwd_x * fy1, cy + right_y * rx0 + fwd_y * fy1),
        ]
        add_prism_to_bm(bm, uv_layer, ensure_ccw_2d(pts), z0, z1, m_idx, m_idx, uv_scale=uvs)

    # 1. 左右双侧砌石柱基 + 铸铁雕花双塔柱 + 复古球形柱顶灯
    for side in (-1.0, 1.0):
        px = side * span_half
        gz_side = g_l if side < 0 else g_r
        # 厚重石砌底座
        add_oriented_box(px - 0.52, px + 0.52, -0.52, 0.52, gz_side - 1.0, gz_side + 1.35, plinth_idx, 0.4)
        add_oriented_box(px - 0.60, px + 0.60, -0.60, 0.60, gz_side + 1.35, gz_side + 1.56, conc_idx, 0.5)
        # 主铸铁塔柱（4 根细钢柱构成镂空桁架塔！）
        for dx_c in (-0.28, 0.28):
            for dy_c in (-0.24, 0.24):
                add_oriented_box(px + dx_c - 0.08, px + dx_c + 0.08, dy_c - 0.08, dy_c + 0.08,
                                 gz_side + 1.50, clear_z + 2.35, trim_idx, 0.8)
        # 塔柱中段装饰铁箍 + 顶部冠帽与暖金灯球
        for hz in (gz_side + 3.2, clear_z - 0.2, clear_z + 1.55, clear_z + 2.30):
            add_oriented_box(px - 0.42, px + 0.42, -0.38, 0.38, hz, hz + 0.16, trim_idx, 0.7)
        add_oriented_box(px - 0.22, px + 0.22, -0.22, 0.22, clear_z + 2.48, clear_z + 2.95, neon_idx, 1.0)

    # 2. 双层优雅弧形跨街铁艺钢桁架（12 段拱弧，下弦净空 5.45m，拱顶高达 +2.4m！）
    segs = 12
    for i in range(segs):
        t0 = -1.0 + 2.0 * i / segs
        t1 = -1.0 + 2.0 * (i + 1) / segs
        rx0, rx1 = t0 * span_half, t1 * span_half
        arch0 = (1.0 - t0 * t0) * 1.45
        arch1 = (1.0 - t1 * t1) * 1.45
        # 下弦弧梁 + 上弦弧梁
        for z_off, thick, m_use in ((0.0, 0.20, trim_idx), (1.35, 0.24, trim_idx), (0.14, 0.09, neon_idx)):
            p0 = local_pt(rx0, -0.24, clear_z + arch0 + z_off)
            p1 = local_pt(rx1, -0.24, clear_z + arch1 + z_off)
            p2 = p1 + Vector((0, 0, thick))
            p3 = p0 + Vector((0, 0, thick))
            add_quad_prism(bm, uv_layer, p0, p1, p2, p3, fwd, 0.48, m_use, 0.8)
        # 桁架竖腹杆
        if 0 < i < segs:
            add_oriented_box(rx0 - 0.06, rx0 + 0.06, -0.18, 0.18,
                             clear_z + arch0 + 0.15, clear_z + arch0 + 1.38, trim_idx, 0.8)

    # 3. 拱心双面大尺寸复古发光牌匾（CANNERY ROW 视觉地标焦点！）
    board_hw = min(3.4, span_half * 0.62)
    bz0 = clear_z + 1.05
    bz1 = clear_z + 2.55
    bp0 = local_pt(-board_hw, -0.18, bz0)
    bp1 = local_pt(board_hw, -0.18, bz0)
    bp2 = local_pt(board_hw, -0.18, bz1)
    bp3 = local_pt(-board_hw, -0.18, bz1)
    add_sign_tile_box(bm, uv_layer, bp0, bp1, bp2, bp3, fwd, 0.36, trim_idx, sign_idx, sign_tile, double_sided=True)
    # 牌匾上下暖金霓虹边条 + 顶冠
    add_oriented_box(-board_hw - 0.15, board_hw + 0.15, -0.24, 0.24, bz0 - 0.10, bz0, neon_idx, 1.0)
    add_oriented_box(-board_hw - 0.15, board_hw + 0.15, -0.24, 0.24, bz1, bz1 + 0.12, neon_idx, 1.0)
    add_oriented_box(-1.1, 1.1, -0.22, 0.22, bz1 + 0.12, bz1 + 0.56, trim_idx, 0.6)


def build_hero_landmarks_glb(terrain_grid, world):
    """导出独立英雄地标分块 monterey_landmarks.glb（跨街复古霓虹拱门等标志性建筑）"""
    clear_scene()
    mat_lib = create_material_library()
    mesh = bpy.data.meshes.new("MontereyLandmarksMesh")
    obj = bpy.data.objects.new("MontereyLandmarks", mesh)
    bpy.context.collection.objects.link(obj)
    mat_slots = attach_materials(obj, mat_lib)

    bm = bmesh.new()
    uv_layer = bm.loops.layers.uv.new("UVMap")

    spawn = world["manifest"]["spawn"]
    sp_x, _, sp_z = spawn["pos"]
    sp_yaw = float(spawn["yaw"])
    # 拱门 1：紧邻出生点正前方 19m 处的 Cannery Row 主干道正上方，一进入游戏即可一眼看到！
    fwd_x = -math.sin(sp_yaw)
    fwd_z = -math.cos(sp_yaw)
    arch1_xz = (sp_x + fwd_x * 19.5, sp_z + fwd_z * 19.5)
    add_cannery_arch(bm, uv_layer, arch1_xz, sp_yaw, 4.6, terrain_grid, mat_slots, sign_tile=0)

    # 拱门 2：Cannery Row 南段核心商业街区入口拱门
    arch2_xz = (sp_x - fwd_x * 68.0, sp_z - fwd_z * 68.0)
    add_cannery_arch(bm, uv_layer, arch2_xz, sp_yaw, 4.6, terrain_grid, mat_slots, sign_tile=1)

    bm.normal_update()
    bm.to_mesh(mesh)
    bm.free()

    bpy.ops.object.select_all(action="DESELECT")
    obj.select_set(True)
    fname = "monterey_landmarks.glb"
    out_path = os.path.join(OUT_CHUNKS_DIR, fname)
    export_glb(out_path)
    size_kb = os.path.getsize(out_path) // 1024
    print(f"[BLENDER] 已导出英雄地标分块 -> {out_path} ({size_kb} KB)")
    return {
        "id": "landmarks",
        "file": f"res://assets/monterey/chunks/{fname}",
        "buildings": 2,
        "detailed": 2,
        "center_xz": [round(sp_x, 1), round(sp_z, 1)],
        "size_kb": size_kb,
    }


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
    landmark_entry = build_hero_landmarks_glb(terrain_grid, world)
    chunk_entries.append(landmark_entry)

    index_doc = {
        "base_glb": f"res://assets/monterey/chunks/{base_glb}",
        "chunks": chunk_entries,
    }
    index_path = os.path.join(OUT_DATA_DIR, "monterey_chunks_index.json")
    with open(index_path, "w", encoding="utf-8") as f:
        json.dump(index_doc, f, indent=2, ensure_ascii=False)
    print(f"[BLENDER] M4 全部建城资产与英雄地标导出完毕！索引 -> {index_path}")


if __name__ == "__main__":
    main()
