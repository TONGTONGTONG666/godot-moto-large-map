#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""
使用 Blender 4.3 后台生成 Monterey · Cannery Row 分块与地标。
默认复用已提交的底图。使用 --rebuild-base 可随建筑重烘底图，--base-only 只生成底图。
"""

import json
import math
import os
import sys
from pathlib import Path
from zlib import crc32

import bpy
import bmesh
from mathutils import Vector
from mathutils.geometry import intersect_point_tri_2d, tessellate_polygon

sys.path.insert(0, str(Path(__file__).resolve().parent))
from generate_monterey_signs import SIGN_CELL, SIGN_PANELS, SHOP_SIGNS

REPO_ROOT = Path(__file__).resolve().parents[2]
COMPILED_DIR = os.path.join(REPO_ROOT, ".runtime", "monterey", "compiled")
OUT_CHUNKS_DIR = os.path.join(REPO_ROOT, "assets", "monterey", "chunks")
OUT_DATA_DIR = os.path.join(REPO_ROOT, "assets", "monterey", "data")

DETAIL_RADIUS_M = 560.0
# 用原始连廊中心识别地物，北侧连廊沿街迁至首座拱门外约 52 米。
CROSSOVERS = (
    ((-30.55, -38.73), (-50.3, -67.5)),
    ((12.77, 21.66), (12.77, 21.66)),
    ((55.32, 82.88), (55.32, 82.88)),
    ((271.62, 541.64), (271.62, 541.64)),
)
CROSSOVER_CLEARANCE_M = 6.35
CANNERY_STACKS = {"Monterey Bay Aquarium": 2, "Monterey Canning Company Mall": 1}
ROAD_TERRAIN_DROP_M = .22
SIDEWALK_SKIRT_DEPTH_M = .45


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


def make_facade_material(name, color, roughness):
    return make_pbr_material(name, color, roughness, emission_color=color, emission_strength=.095)


def create_material_library():
    """保留 Godot 共享材质槽，并提供独立的建筑饰面。"""
    return {
        "mat_asphalt": make_pbr_material("monterey_asphalt", (0.16, 0.17, 0.19), roughness=0.72),
        "mat_sidewalk": make_pbr_material("monterey_concrete", (0.60, 0.59, 0.56), roughness=0.86),
        "mat_paver": make_pbr_material("monterey_sidewalk_paver", (0.56, 0.54, 0.50), roughness=0.58),
        "mat_stone_plinth": make_pbr_material("monterey_stone_plinth", (0.36, 0.34, 0.31), roughness=0.88),
        "mat_sidewalk_foundation": make_pbr_material("monterey_sidewalk_foundation", (0.30, 0.255, 0.21), roughness=0.91),
        "mat_road_mark_yellow": make_pbr_material("monterey_mark_yellow", (0.88, 0.67, 0.14), roughness=0.52),
        "mat_road_mark_white": make_pbr_material("monterey_mark_white", (0.90, 0.90, 0.88), roughness=0.52),
        "mat_brick": make_pbr_material("monterey_brick", (0.48, 0.24, 0.18), roughness=0.84),
        "mat_brick_warm": make_pbr_material("monterey_brick_warm", (0.58, 0.34, 0.22), roughness=0.84),
        "mat_stucco": make_pbr_material("monterey_stucco", (0.82, 0.77, 0.68), roughness=0.82),
        "mat_stucco_ochre": make_pbr_material("monterey_stucco_ochre", (0.82, 0.67, 0.48), roughness=0.82),
        "mat_wood": make_pbr_material("monterey_wood_siding", (0.44, 0.32, 0.22), roughness=0.80),
        "mat_wood_blue": make_pbr_material("monterey_wood_blue", (0.34, 0.44, 0.50), roughness=0.80),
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
        "face_brick": make_facade_material("monterey_face_warm_brick", (0.49, 0.217, 0.146), 0.86),
        "face_buff_brick": make_facade_material("monterey_face_buff_brick", (0.57, 0.306, 0.183), 0.86),
        "face_cream": make_facade_material("monterey_face_cream_stucco", (0.72, 0.61, 0.45), 0.87),
        "face_ochre": make_facade_material("monterey_face_ochre_stucco", (0.66, 0.438, 0.236), 0.85),
        "face_blue": make_facade_material("monterey_face_sea_blue", (0.32, 0.48, 0.53), 0.81),
        "face_ivory_wood": make_facade_material("monterey_face_ivory_wood", (0.65, 0.57, 0.43), 0.85),
        "face_limestone": make_facade_material("monterey_face_limestone", (0.64, 0.56, 0.44), 0.88),
        "roof_gravel": make_pbr_material("monterey_roof_charcoal_gravel", (0.055, 0.061, 0.066), roughness=0.96),
        "roof_coping": make_pbr_material("monterey_roof_charcoal_coping", (0.118, 0.114, 0.102), roughness=0.8),
        "roof_copper": make_pbr_material("monterey_roof_patinated_copper", (0.075, 0.161, 0.142), roughness=0.78, metallic=0.27),
        "roof_slate": make_pbr_material("monterey_roof_slate_metal", (0.086, 0.103, 0.117), roughness=0.74, metallic=0.22),
        "roof_tile": make_pbr_material("monterey_roof_deep_terracotta", (0.262, 0.077, 0.045), roughness=0.88),
        "roof_tile_edge": make_pbr_material("monterey_roof_terracotta_edge", (0.172, 0.047, 0.027), roughness=0.9),
        "roof_skylight": make_pbr_material("monterey_roof_skylight", (0.119, 0.208, 0.25), roughness=0.28, metallic=0.18),
        "roof_hvac": make_pbr_material("monterey_roof_hvac", (0.23, 0.253, 0.242), roughness=0.77, metallic=0.18),
        "roof_tank": make_pbr_material("monterey_roof_redwood_tank", (0.235, 0.124, 0.067), roughness=0.86),
        "roof_iron": make_pbr_material("monterey_roof_aged_iron", (0.072, 0.062, 0.055), roughness=0.78, metallic=0.40),
        "roof_rust": make_pbr_material("monterey_roof_oxidized_iron", (0.151, 0.060, 0.032), roughness=0.88, metallic=0.20),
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


def add_prism_to_bm(bm, uv_layer, pts_xy, z0, z1, wall_mat_idx, top_mat_idx, uv_scale=0.22,
                    cladding_idx=None, bottom_mat_idx=None):
    n = len(pts_xy)
    if n < 3 or z1 <= z0 + 0.04:
        return
    bot_v = [bm.verts.new((px, py, z0)) for px, py in pts_xy]
    top_v = [bm.verts.new((px, py, z1)) for px, py in pts_xy]
    for i in range(n):
        j = (i + 1) % n
        verts = [bot_v[i], bot_v[j], top_v[j], top_v[i]]
        add_box_uv_face(bm, verts, wall_mat_idx, uv_layer, uv_scale)
        if cladding_idx is not None:
            # 保留原材质的墙体碰撞面，由外层饰面提供实际颜色。
            edge = bot_v[j].co - bot_v[i].co
            offset = Vector((edge.y, -edge.x, 0.0)).normalized() * 0.015
            add_box_uv_face(bm, [bm.verts.new(vert.co + offset) for vert in verts], cladding_idx, uv_layer, uv_scale)
    if top_mat_idx is not None:
        add_box_uv_face(bm, top_v, top_mat_idx, uv_layer, uv_scale)
    if bottom_mat_idx is not None:
        add_box_uv_face(bm, bot_v[::-1], bottom_mat_idx, uv_layer, uv_scale)


def add_quad_prism(bm, uv_layer, p0: Vector, p1: Vector, p2: Vector, p3: Vector,
                   normal_out: Vector, depth: float, mat_idx: int, uv_scale=0.3, closed=False):
    off = normal_out * depth
    a0, a1, a2, a3 = bm.verts.new(p0), bm.verts.new(p1), bm.verts.new(p2), bm.verts.new(p3)
    b0, b1, b2, b3 = bm.verts.new(p0 + off), bm.verts.new(p1 + off), bm.verts.new(p2 + off), bm.verts.new(p3 + off)
    if depth >= 0.0:
        add_box_uv_face(bm, [b0, b1, b2, b3], mat_idx, uv_layer, uv_scale)
        add_box_uv_face(bm, [a0, a1, b1, b0], mat_idx, uv_layer, uv_scale)
        add_box_uv_face(bm, [a1, a2, b2, b1], mat_idx, uv_layer, uv_scale)
        add_box_uv_face(bm, [a2, a3, b3, b2], mat_idx, uv_layer, uv_scale)
        add_box_uv_face(bm, [a3, a0, b0, b3], mat_idx, uv_layer, uv_scale)
        if closed:
            add_box_uv_face(bm, [a3, a2, a1, a0], mat_idx, uv_layer, uv_scale)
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
                      tile_id: int, panel: str = "shop", double_sided: bool = False):
    """灯箱按牌面像素比例居中缩放，双面各朝来向正读。"""
    right = p1 - p0
    up = p3 - p0
    rw = right.length
    uh = up.length
    rd = right / rw
    ud = up / uh
    if rd.cross(ud).dot(out_n) < 0.0:
        p0, p1, p2, p3 = p1, p0, p3, p2
        rd = -rd
    cell_w, cell_h = SIGN_CELL
    left, top, width, height = SIGN_PANELS[panel]
    left += tile_id % 4 * cell_w
    top += tile_id // 4 * cell_h
    u0, u1 = (left + 0.5) / (4 * cell_w), (left + width - 0.5) / (4 * cell_w)
    v0, v1 = 1 - (top + height - 0.5) / (4 * cell_h), 1 - (top + 0.5) / (4 * cell_h)

    border = 0.025
    scale = min((rw - 2 * border) / width, (uh - 2 * border) / height)
    shift_r, shift_u = (rw - width * scale) * .5, (uh - height * scale) * .5
    a = p0 + rd * shift_r + ud * shift_u
    b = p1 - rd * shift_r + ud * shift_u
    c = p2 - rd * shift_r - ud * shift_u
    d = p3 + rd * shift_r - ud * shift_u
    add_quad_prism(bm, uv_layer, a - rd * border - ud * border, b + rd * border - ud * border,
                   c + rd * border + ud * border, d - rd * border + ud * border, out_n, depth, trim_idx, 0.8)
    front = out_n * (depth + 0.009)
    add_uv_quad(bm, uv_layer, a + front, b + front, c + front, d + front, sign_idx, u0, v0, u1, v1)
    if double_sided:
        back = out_n * 0.009
        add_uv_quad(bm, uv_layer, b - back, a - back, d - back, c - back, sign_idx, u0, v0, u1, v1)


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
    add_sign_tile_box(bm, uv_layer, c0, c1, c2, c3, wall_right, thick, trim_idx, sign_idx,
                      tile_id, panel="projecting", double_sided=True)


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


def oriented_rectangle(center, axis, across, start, end, left, right):
    return [tuple(center + axis * length + across * width)
            for length, width in ((start, left), (end, left), (end, right), (start, right))]


def add_gabled_shell(bm, uv_layer, low, high, ridge, eave_z, ridge_z, bottom_z, surface, wall):
    """用共边的两片坡面、端墙、檐口和底面闭合人字形屋体。"""
    def vertices(points, height):
        return [bm.verts.new((point.x, point.y, height)) for point in points]

    outline = [low[0], low[1], high[1], high[0]]
    eave = vertices(outline, eave_z)
    bottom = vertices(outline, bottom_z)
    peak = vertices(ridge, ridge_z)
    for face in ([eave[0], eave[1], peak[1], peak[0]], [peak[0], peak[1], eave[2], eave[3]]):
        add_box_uv_face(bm, face, surface, uv_layer)
    for face in (
        bottom[::-1],
        [bottom[0], bottom[1], eave[1], eave[0]],
        [bottom[1], bottom[2], eave[2], peak[1], eave[1]],
        [bottom[2], bottom[3], eave[3], eave[2]],
        [bottom[3], bottom[0], eave[0], peak[0], eave[3]],
    ):
        add_box_uv_face(bm, face, wall, uv_layer)


def roof_fixture_site(pts, axis, across, length, width, target):
    """在脚印内寻找能完整容纳设备的位置。"""
    verts = [Vector((x, y, 0)) for x, y in pts]
    triangles = [[verts[index].to_2d() for index in tri] for tri in tessellate_polygon([verts])]
    if not triangles:
        return None
    candidates = [Vector((sum(v.x for v in tri) / 3, sum(v.y for v in tri) / 3)) for tri in triangles]
    for center in [target, *sorted(candidates, key=lambda pos: (pos - target).length_squared)]:
        corners = oriented_rectangle(center, axis, across, -length / 2, length / 2, -width / 2, width / 2)
        probes = [Vector(corner) for corner in corners]
        probes.extend((probes[index] + probes[(index + 1) % 4]) / 2 for index in range(4))
        if all(any(intersect_point_tri_2d(probe, *tri) for tri in triangles) for probe in [center, *probes]):
            return center
    return None


def add_roof(bm, uv_layer, pts, top, bld, seed, mats, cladding, is_near):
    outline = [Vector(point) for point in pts]
    edges = [end - start for start, end in zip(outline, outline[1:] + outline[:1])]
    axis = max(edges, key=lambda edge: edge.length_squared).normalized()
    across = Vector((-axis.y, axis.x))
    center = sum(outline, Vector((0.0, 0.0))) / len(outline)
    span = max(point.dot(across) for point in outline) - min(point.dot(across) for point in outline)
    rectangular = len(edges) == 4 and all(
        abs(edge.normalized().dot(edges[index - 1].normalized())) < 0.12 for index, edge in enumerate(edges)
    )
    stacks = CANNERY_STACKS.get(bld["name"], 0)
    top += 0.36
    use_slope = rectangular and span >= 2.5 and not stacks and (
        bld["roof"] != "parapet_trim" or seed % 4 == 0
    ) and seed % 6 != 0
    gravel, coping = mats["roof_gravel"], mats["roof_coping"]
    if use_slope:
        if bld["roof"] == "gable_metal" or seed % 5 == 0:
            surface = mats["roof_copper" if seed % 3 == 0 else "roof_slate"]
            seam = coping
            pitch = 0.23
            spacing = 0.54 if is_near else 1.3
        else:
            surface, seam = mats["roof_tile"], mats["roof_tile_edge"]
            pitch = 0.37
            spacing = 0.48 if is_near else 1.25

        corners = sorted(outline, key=lambda point: point.dot(across))
        low, high = (sorted(side, key=lambda point: point.dot(axis)) for side in (corners[:2], corners[2:]))
        rise = min(4.1, span * pitch / 2)
        ridge = [(a + b) / 2 for a, b in zip(low, high)]

        add_gabled_shell(bm, uv_layer, low, high, ridge, top, top + rise, top - .15, surface, cladding)
        for eave in (low, high):
            ribs = min(75, max(1, int((eave[1] - eave[0]).length / spacing)))
            for rib in range(1, ribs):
                amount = rib / ribs
                foot = eave[0].lerp(eave[1], amount)
                head = ridge[0].lerp(ridge[1], amount)
                band = axis * 0.029
                strip = [Vector((point.x, point.y, height)) for point, height in
                         ((foot - band, top), (foot + band, top), (head + band, top + rise), (head - band, top + rise))]
                if eave is high:
                    strip.reverse()
                add_quad_prism(bm, uv_layer, *strip, Vector((0, 0, 1)), .035, seam, closed=True)
        ridge_center = (ridge[0] + ridge[1]) / 2
        half_run = (ridge[1] - ridge[0]).length / 2
        cap = oriented_rectangle(ridge_center, axis, across, -half_run, half_run, -.10, .10)
        add_prism_to_bm(bm, uv_layer, cap, top + rise - .04, top + rise + .10, seam, seam, bottom_mat_idx=seam)
        return

    # 按每条檐边砌女儿墙，屋面中央露出深灰砾石。
    for start, edge in zip(outline, edges):
        if edge.length < .25:
            continue
        along = edge.normalized()
        inward = Vector((-along.y, along.x))
        curb = oriented_rectangle(start, along, inward, 0, edge.length, .02, .25)
        cap = oriented_rectangle(start, along, inward, -.04, edge.length + .04, -.035, .31)
        add_prism_to_bm(bm, uv_layer, curb, top - .04, top + .47, cladding, cladding, bottom_mat_idx=cladding)
        add_prism_to_bm(bm, uv_layer, cap, top + .46, top + .59, coping, coping, bottom_mat_idx=coping)

    def box(at, length, width, bottom, height, material):
        rect = oriented_rectangle(at, axis, across, -length / 2, length / 2, -width / 2, width / 2)
        add_prism_to_bm(bm, uv_layer, rect, bottom, bottom + height, material, material, bottom_mat_idx=material)

    def ring(at, radius, count=12):
        return [(at.x + radius * math.cos(angle * math.tau / count),
                 at.y + radius * math.sin(angle * math.tau / count)) for angle in range(count)]

    stack_sites = []
    if stacks:
        target = center + axis * (6.0 if stacks == 2 else 0.0)
        site = roof_fixture_site(pts, axis, across, 7.0 if stacks == 2 else 2.5, 3, target)
        if site is None:
            raise ValueError(f"历史罐头厂屋顶无法安置烟囱：{bld['name']}")
        for index in range(stacks):
            at = site + axis * ((index - (stacks - 1) * .5) * 3.4)
            stack_sites.append(at)
            height = 6.0 + index * 1.25
            base_ring = ring(at, .65)
            add_prism_to_bm(bm, uv_layer, base_ring, top, top + height, mats["roof_rust"], mats["roof_iron"],
                            bottom_mat_idx=mats["roof_iron"])
            for band in (.38, height * .52, height - .18):
                add_prism_to_bm(bm, uv_layer, ring(at, .73), top + band, top + band + .22,
                                mats["roof_iron"], mats["roof_iron"], bottom_mat_idx=mats["roof_iron"])
    if is_near and bld["area_m2"] >= 600:
        # 大屋面按主轴布置低矮的采光棚，错开烟囱与设备通道。
        directions = (-1,) if stacks else (-1, 1)
        roof_length = max(point.dot(axis) for point in outline) - min(point.dot(axis) for point in outline)
        skylight_length = min(11.5, roof_length * .24)
        used = []
        for direction in directions:
            target = center + axis * (direction * min(12.0, roof_length * .24))
            site = roof_fixture_site(pts, axis, across, skylight_length + 1.0, 3.5, target)
            if site is None or any((site - other).length < skylight_length + .7 for other in used):
                continue
            if any(abs((site - stack).dot(axis)) < skylight_length * .5 + 2.0
                   and abs((site - stack).dot(across)) < 2.0 for stack in stack_sites):
                continue
            used.append(site)
            box(site, skylight_length, 2.8, top, .25, coping)
            ridge = [site - axis * (skylight_length / 2), site + axis * (skylight_length / 2)]
            low = [point - across * 1.35 for point in ridge]
            high = [point + across * 1.35 for point in ridge]
            add_gabled_shell(bm, uv_layer, low, high, ridge, top + .25, top + .98, top + .21,
                             mats["roof_skylight"], coping)
            box(site, skylight_length, .13, top + .94, .12, mats["roof_slate"])
        if used or stacks:
            return

    if stacks or bld["area_m2"] < 18.0:
        return
    detail = seed % 7
    length, width = ((3.6, 2.3) if detail < 3 else (2.65, 1.8) if detail < 5 else
                     (3.4, 3.4) if detail == 5 and is_near and bld["area_m2"] >= 135.0 else (1.1, 1.1))
    site = roof_fixture_site(pts, axis, across, length + .7, width + .7, center)
    if site is None:
        return
    if detail < 3:
        box(site, length, width, top, .25, coping)
        box(site, length - .22, width - .22, top + .24, .22, mats["roof_skylight"])
        for offset in (-.33, 0, .33):
            box(site + axis * (offset * length), .085, width - .14, top + .45, .055, coping)
    elif detail < 5:
        box(site, length, width, top, .18, coping)
        box(site, length - .16, width - .16, top + .17, .72, mats["roof_hvac"])
        for offset in (-.56, .56):
            add_prism_to_bm(bm, uv_layer, ring(site + axis * offset, .34), top + .89, top + .96,
                            mats["roof_iron"], mats["roof_iron"], bottom_mat_idx=mats["roof_iron"])
        for level in range(5):
            box(site + across * (width * .5 - .07), length - .52, .085, top + .31 + level * .1, .046, gravel)
    elif length > 2:
        for along in (-.88, .88):
            for side in (-.88, .88):
                box(site + axis * along + across * side, .24, .24, top, 1.3, mats["roof_iron"])
        timber = mats["roof_tank"]
        add_prism_to_bm(bm, uv_layer, ring(site, 1.32, 20), top + 1.25, top + 3.35, timber, timber, bottom_mat_idx=timber)
        for offset in (1.33, 1.91, 2.55, 3.18):
            add_prism_to_bm(bm, uv_layer, ring(site, 1.35, 20), top + offset, top + offset + .08,
                            coping, coping, bottom_mat_idx=coping)
        apex = bm.verts.new((site.x, site.y, top + 3.83))
        rim = [bm.verts.new((x, y, top + 3.35)) for x, y in ring(site, 1.44, 20)]
        for start, end in zip(rim, rim[1:] + rim[:1]):
            add_box_uv_face(bm, [start, end, apex], mats["roof_slate"], uv_layer)
        add_box_uv_face(bm, rim[::-1], mats["roof_slate"], uv_layer)
    else:
        for radius, bottom, height in ((.27, 0, .52), (.38, .48, .18), (.43, .65, .12)):
            add_prism_to_bm(bm, uv_layer, ring(site, radius), top + bottom, top + bottom + height,
                            mats["roof_slate"], coping, bottom_mat_idx=coping)


def build_single_building(bm, uv_layer, bld, mat_slots, terrain_grid, is_near: bool):
    raw_xy = [(p[0], -p[1]) for p in bld["footprint"]]
    pts_xy = ensure_ccw_2d(raw_xy)
    if len(pts_xy) < 3:
        return

    b_hash = crc32(bld["id"].encode("utf-8"))
    vert_grounds = [sample_grid_height(terrain_grid, px, -py) for px, py in pts_xy]
    min_g = min(vert_grounds)
    avg_g = sum(vert_grounds) / len(vert_grounds)
    max_g = max(vert_grounds)
    slope_diff = max_g - min_g

    height = bld["height"]
    style = bld["style"]
    floors = max(1, bld["floors"])

    # 台基与首层采用水平标高，台基下缘深入斜坡。
    base_z = min_g - 3.0
    floor_z = min_g + min(1.35, slope_diff * 0.42) + 0.18
    top_z = max(floor_z + 4.4, max_g + 3.6, avg_g + height)

    # 6 套加州海湾墙面材质
    if style == "cannery_brick":
        wall_mat_key = "mat_brick" if (b_hash % 2 == 0) else "mat_brick_warm"
        face_mat_key = "face_brick" if b_hash % 5 < 3 else "face_buff_brick"
    elif style == "coastal_stucco":
        wall_mat_key = "mat_stucco" if (b_hash % 2 == 0) else "mat_stucco_ochre"
        face_mat_key = "face_cream" if b_hash % 5 < 3 else "face_ochre"
    else:
        wall_mat_key = "mat_wood" if (b_hash % 2 == 0) else "mat_wood_blue"
        face_mat_key = ("face_blue", "face_ivory_wood", "face_cream", "face_ochre", "face_blue")[b_hash % 5]

    wall_idx = mat_slots[wall_mat_key]
    face_idx = mat_slots[face_mat_key]
    roof_idx = mat_slots["roof_gravel"]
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
    if is_near and total_h >= 6.4 and bld["area_m2"] >= 90.0:
        arcade_pts = inset_polygon_2d(pts_xy, 1.12)

    # 台基、首层柱廊与上层墙面各自贴合原始建筑轮廓。
    limestone_idx = mat_slots["face_limestone"]
    add_prism_to_bm(bm, uv_layer, pts_xy, base_z, floor_z, plinth_idx, concrete_idx,
                    uv_scale=0.32, cladding_idx=limestone_idx, bottom_mat_idx=plinth_idx)
    cap_plinth = []
    for px, py in pts_xy:
        vx, vy = px - cx, py - cy
        distance = math.hypot(vx, vy)
        scale = .16 / distance if distance > .1 else 0
        cap_plinth.append((px + vx * scale, py + vy * scale))
    add_prism_to_bm(bm, uv_layer, cap_plinth, floor_z - 0.16, floor_z + 0.06, concrete_idx,
                    limestone_idx, uv_scale=0.4, cladding_idx=limestone_idx)

    if arcade_pts is not None:
        arcade_top = floor_z + first_floor_h
        beam_bot = arcade_top - 0.52
        add_prism_to_bm(bm, uv_layer, arcade_pts, floor_z, arcade_top, wall_idx, None,
                        uv_scale=0.22, cladding_idx=face_idx)
        add_prism_to_bm(bm, uv_layer, pts_xy, beam_bot, top_z, wall_idx, roof_idx,
                        uv_scale=0.22, cladding_idx=face_idx)
        ceiling = [bm.verts.new((px, py, beam_bot)) for px, py in reversed(pts_xy)]
        add_box_uv_face(bm, ceiling, concrete_idx, uv_layer, uv_scale=0.35)
        for start, end in zip(pts_xy, pts_xy[1:] + pts_xy[:1]):
            x0, y0 = start
            x1, y1 = end
            elen = math.hypot(x1 - x0, y1 - y0)
            if elen < 2.2:
                continue
            dx, dy = (x1 - x0) / elen, (y1 - y0) / elen
            col_cnt = max(2, int(round(elen / 4.2)) + 1)
            for column in range(col_cnt):
                pos_s = 0.28 + column / (col_cnt - 1) * (elen - 0.56)
                px = x0 + dx * pos_s - dy * .26
                py = y0 + dy * pos_s + dx * .26
                pier = [(px - .26, py - .26), (px + .26, py - .26), (px + .26, py + .26), (px - .26, py + .26)]
                collar = [(px - .33, py - .33), (px + .33, py - .33), (px + .33, py + .33), (px - .33, py + .33)]
                add_prism_to_bm(bm, uv_layer, pier, floor_z, beam_bot + 0.04, wall_idx, None,
                                uv_scale=0.3, cladding_idx=face_idx)
                add_prism_to_bm(bm, uv_layer, collar, floor_z, floor_z + 0.52, plinth_idx,
                                limestone_idx, uv_scale=0.4, cladding_idx=limestone_idx)
                add_prism_to_bm(bm, uv_layer, collar, beam_bot - 0.24, beam_bot + 0.02, concrete_idx,
                                limestone_idx, uv_scale=0.4, cladding_idx=limestone_idx)
    else:
        add_prism_to_bm(bm, uv_layer, pts_xy, floor_z, top_z, wall_idx, roof_idx,
                        uv_scale=0.22, cladding_idx=face_idx)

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
    add_prism_to_bm(bm, uv_layer, cornice_sub, top_z - 0.36, top_z - 0.06, concrete_idx, concrete_idx,
                    uv_scale=0.4, bottom_mat_idx=concrete_idx)
    add_prism_to_bm(bm, uv_layer, cornice_pts, top_z - 0.08, top_z + 0.36, trim_idx, roof_idx,
                    uv_scale=0.4, bottom_mat_idx=trim_idx)

    add_roof(bm, uv_layer, pts_xy, top_z, bld, b_hash, mat_slots, face_idx, is_near)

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
            if total_h >= 3.2:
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
        if total_h >= 5.2 and edge_len >= 5.0:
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
        if arcade_pts is not None and edge_len >= 5.5:
            sign_w = min(3.4, edge_len * 0.44)
            smid = edge_len * 0.5
            sp0 = Vector((x0 + dir_x * (smid - sign_w * 0.5), y0 + dir_y * (smid - sign_w * 0.5), floor_z + first_floor_h - 0.42))
            sp1 = Vector((x0 + dir_x * (smid + sign_w * 0.5), y0 + dir_y * (smid + sign_w * 0.5), floor_z + first_floor_h - 0.42))
            add_sign_tile_box(bm, uv_layer, sp0, sp1, sp1 + Vector((0, 0, 0.76)), sp0 + Vector((0, 0, 0.76)),
                              out_n, 0.24, trim_idx, sign_idx, (b_hash + i * 3) % len(SHOP_SIGNS))
            if (b_hash + i) % 2 == 0:
                aw_z = floor_z + first_floor_h - 0.48
                add_slanted_awning(bm, uv_layer, x0 + dir_x * 0.6, y0 + dir_y * 0.6,
                                   x1 - dir_x * 0.6, y1 - dir_y * 0.6, aw_z, out_n, 1.15, 0.62, awning_idx)

        # 非骑楼核心建筑的首层：深凹 0.26m 落地商铺橱窗 + 实木大门 + 发光招牌 + 斜遮阳棚
        if arcade_pts is None and total_h >= 3.4 and edge_len >= 4.4:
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
                                              out_n, 0.22, trim_idx, sign_idx, (b_hash + i * 5 + k) % len(SHOP_SIGNS))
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
        for fl in range(1, min(floors, 5)):
            wz0 = floor_z + first_floor_h + (fl - 1) * 3.35 + 0.68
            wz1 = wz0 + 1.68
            if wz1 > top_z - 0.50:
                break
            bay_w = 2.85
            count = min(9, max(1, int((edge_len - 1.0) // bay_w)))
            margin = (edge_len - count * bay_w) * 0.5
            has_balcony = fl == 1 and (b_hash + i) % 2 == 0 and edge_len >= 7.0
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
        if total_h >= 6.4 and edge_len >= 7.5:
            sign_z = floor_z + first_floor_h + 0.55
            if sign_z + 1.9 < top_z - 0.3:
                slots = [0.22, 0.78] if edge_len >= 16.0 else [0.25 if (b_hash + i) % 2 == 0 else 0.75]
                for si, frac in enumerate(slots):
                    anchor = Vector((x0 + dir_x * (edge_len * frac), y0 + dir_y * (edge_len * frac), sign_z))
                    add_projecting_sign(bm, uv_layer, anchor, out_n, wall_right, trim_idx, sign_idx,
                                        (b_hash + i * 7 + si * 5) % len(SHOP_SIGNS), height=1.78, width=0.78)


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


def sidewalk_width(road):
    return 2.4 if road["is_cannery_corridor"] else 1.6


def clip_polygon(points, signed_distance):
    """按有向直线裁剪多边形，同时插值顶点高度。"""
    if not points:
        return []
    clipped = []
    start = points[-1]
    start_distance = signed_distance(start)
    for end in points:
        end_distance = signed_distance(end)
        if (start_distance >= 0) != (end_distance >= 0):
            portion = start_distance / (start_distance - end_distance)
            clipped.append(tuple(a + (b - a) * portion for a, b in zip(start, end)))
        if end_distance >= 0:
            clipped.append(end)
        start, start_distance = end, end_distance
    return clipped


def compiled_seam_triangles(roads):
    """与 Godot 的同名道路补缝使用相同范围与高程。"""
    endpoints = []
    for road in roads:
        points = road["points"]
        if len(points) < 2:
            continue
        for end, toward in ((points[0], points[1]), (points[-1], points[-2])):
            at = godot_to_blender(*end)
            direction = (godot_to_blender(*toward) - at).to_2d().normalized()
            endpoints.append((road, at, direction))
    for index, (road, at, inward) in enumerate(endpoints):
        for other, end, other_inward in endpoints[index + 1:]:
            if road["id"] == other["id"] or road["name"] != other["name"]:
                continue
            if tuple(math.floor(value * 2 + .5) for value in at) == tuple(math.floor(value * 2 + .5) for value in end):
                continue
            delta = end - at
            axis = delta.to_2d().normalized()
            if delta.length_squared > 25 or inward.dot(axis) > -.72 or other_inward.dot(axis) < .72:
                continue
            half_w = min(road["width"], other["width"]) * .5
            right = Vector((axis.y * half_w, -axis.x * half_w, 0))
            lift = Vector((0, 0, .019))
            a, b, c, d = at - right + lift, at + right + lift, end + right + lift, end - right + lift
            yield tuple(a), tuple(b), tuple(c)
            yield tuple(a), tuple(c), tuple(d)


def visual_terrain_heights(terrain, roads, land, junctions, segments, paved_triangles):
    """按道路距离压低地形，并用铺装三角形校验坡面插值。"""
    ox, oz = terrain["origin_xz"]
    oy = -oz
    step = terrain["step"]
    nx, nz = terrain["nx"], terrain["nz"]
    drops = [[0.0] * nx for _ in range(nz)]

    def grid_bounds(min_x, max_x, min_y, max_y, cells=False):
        low = math.floor if cells else math.ceil
        return (
            range(max(0, low((oy - max_y) / step)), min(nz - cells - 1, math.floor((oy - min_y) / step)) + 1),
            range(max(0, low((min_x - ox) / step)), min(nx - cells - 1, math.floor((max_x - ox) / step)) + 1),
        )

    for r_idx, x0, y0, x1, y1, half_w in segments:
        radius = half_w + sidewalk_width(roads[r_idx]) + 1.8
        reach = radius + step
        rows, cols = grid_bounds(min(x0, x1) - reach, max(x0, x1) + reach,
                                  min(y0, y1) - reach, max(y0, y1) + reach)
        dx, dy = x1 - x0, y1 - y0
        length_sq = dx * dx + dy * dy
        for row in rows:
            y = oy - row * step
            for col in cols:
                x = ox + col * step
                part = max(0.0, min(1.0, ((x - x0) * dx + (y - y0) * dy) / length_sq)) if length_sq else 0.0
                distance = math.hypot(x - x0 - dx * part, y - y0 - dy * part)
                blend = max(0.0, min(1.0, (reach - distance) / step))
                drops[row][col] = max(drops[row][col], ROAD_TERRAIN_DROP_M * blend ** 2 * (3 - 2 * blend))
    for x0, y0, _, radius in junctions:
        reach = radius + 1.8 + step
        rows, cols = grid_bounds(x0 - reach, x0 + reach, y0 - reach, y0 + reach)
        for row in rows:
            for col in cols:
                distance = math.hypot(ox + col * step - x0, oy - row * step - y0)
                blend = max(0.0, min(1.0, (reach - distance) / step))
                drops[row][col] = max(drops[row][col], ROAD_TERRAIN_DROP_M * blend ** 2 * (3 - 2 * blend))

    heights = [[coastal_visual_height(ox + col * step, oz + row * step, height, land) - drops[row][col]
                for col, height in enumerate(line)] for row, line in enumerate(terrain["heights"])]
    corrections = [[0.0] * nx for _ in range(nz)]
    comparisons = 0
    for triangle in paved_triangles:
        xs, ys, _ = zip(*triangle)
        rows, cols = grid_bounds(min(xs), max(xs), min(ys), max(ys), cells=True)
        for row in rows:
            y0 = oy - row * step
            for col in cols:
                x0 = ox + col * step
                cell = clip_polygon(triangle, lambda p: p[0] - x0)
                cell = clip_polygon(cell, lambda p: x0 + step - p[0])
                cell = clip_polygon(cell, lambda p: y0 - p[1])
                cell = clip_polygon(cell, lambda p: p[1] - y0 + step)
                if len(cell) < 3:
                    continue
                a, b = heights[row][col], heights[row][col + 1]
                d, c = heights[row + 1][col], heights[row + 1][col + 1]
                for lower, outer, refs in (
                    (True, d, ((row, col), (row + 1, col), (row + 1, col + 1))),
                    (False, b, ((row, col), (row, col + 1), (row + 1, col + 1))),
                ):
                    sign = 1 if lower else -1
                    overlap = clip_polygon(cell, lambda p: sign * (x0 - p[0] + y0 - p[1]))
                    if len(overlap) < 3:
                        continue
                    comparisons += 1
                    needed = 0.0
                    for x, y, h in overlap:
                        across, down = (x - x0) / step, (y0 - y) / step
                        near, far = (across, down) if lower else (down, across)
                        ground = a * (1 - far) + outer * (far - near) + c * near
                        needed = max(needed, ground - h + .012)
                    for rr, cc in refs:
                        corrections[rr][cc] = max(corrections[rr][cc], needed)
    adjusted = sum(value > 0.0 for line in corrections for value in line)
    greatest = max(max(line) for line in corrections)
    print(f"[BLENDER] 路面和地形三角面对比 {comparisons} 次，补正顶点 {adjusted} 个，最大补正 {greatest:.3f} 米")
    return [[height - correction for height, correction in zip(line, delta)] for line, delta in zip(heights, corrections)]


def add_sidewalk_shell(bm, uv_layer, outline, lower_outline, side, top_idx, skirt_idx):
    upper = [bm.verts.new(point) for point in outline]
    lower = [bm.verts.new(point) for point in lower_outline]
    faces = [
        ([upper[key] for key in (0, 1, 4, 5)], top_idx),
        ([upper[key] for key in (1, 2, 3, 4)], top_idx),
        ([lower[key] for key in (5, 4, 1, 0)], skirt_idx),
        ([lower[key] for key in (4, 3, 2, 1)], skirt_idx),
    ]
    for edge in range(6):
        after = (edge + 1) % 6
        faces.append(([lower[edge], lower[after], upper[after], upper[edge]], skirt_idx))
    for verts, material in faces:
        add_box_uv_face(bm, verts if side > 0 else verts[::-1], material, uv_layer)


def sidewalk_foundation_depth(outline, terrain, heights):
    """沿裙底与地形三角网的交点检查空隙，陡坡处补做石砌基础。"""
    ox, oz = terrain["origin_xz"]
    step = terrain["step"]
    nx, nz = terrain["nx"], terrain["nz"]
    depth = 0.0
    for start, end in zip(outline, outline[1:] + outline[:1]):
        a = ((start.x - ox) / step, (-start.y - oz) / step)
        b = ((end.x - ox) / step, (-end.y - oz) / step)
        cuts = [0.0, 1.0]
        for first, last in (*zip(a, b), (a[0] - a[1], b[0] - b[1])):
            if first == last:
                continue
            low, high = sorted((first, last))
            cuts.extend((line - first) / (last - first) for line in range(math.floor(low) + 1, math.ceil(high)))
        for portion in cuts:
            gx, gz = (min(limit - 1, max(0, first + (last - first) * portion))
                      for first, last, limit in zip(a, b, (nx, nz)))
            col, row = min(int(gx), nx - 2), min(int(gz), nz - 2)
            u, v = gx - col, gz - row
            near, far = min(u, v), max(u, v)
            outer = heights[row + 1][col] if u <= v else heights[row][col + 1]
            ground = heights[row][col] * (1 - far) + outer * (far - near) + heights[row + 1][col + 1] * near
            bottom = start.z + (end.z - start.z) * portion
            depth = max(depth, bottom - ground + .045)
    return depth


def build_terrain_and_roads_glb(terrain_grid, roads, intersections, land_polygons):
    """
    导出单一权威地形与道路底座：
      1. `MontereyDriveSurface`：4m 压印道路高程的单一连续光滑可骑行碰撞网（零台阶、零双层夹心）；
      2. `MontereyTerrain`：独立下凹、与铺装三角面校验的滨海视觉地形；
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

    # 保持导出节点顺序，待铺装完成后生成视觉地形。
    t_mesh = bpy.data.meshes.new("MontereyTerrainMesh")
    t_obj = bpy.data.objects.new("MontereyTerrain", t_mesh)
    bpy.context.collection.objects.link(t_obj)
    t_slots = attach_materials(t_obj, mat_lib)

    # 3. 纯视觉高精道路 + 路口融合广场圆盘 + 白色斑马线 + 路口已裁剪的 45° 缓坡低矮视觉路缘与人行道 + 海滨木护栏
    r_mesh = bpy.data.meshes.new("MontereyRoadsMesh")
    r_obj = bpy.data.objects.new("MontereyRoads", r_mesh)
    bpy.context.collection.objects.link(r_obj)
    r_slots = attach_materials(r_obj, mat_lib)

    rbm = bmesh.new()
    ruv = rbm.loops.layers.uv.new("UVMap")
    asph_idx = r_slots["mat_asphalt"]
    walk_idx = r_slots["mat_paver"]
    skirt_idx = r_slots["mat_stone_plinth"]
    foundation_idx = r_slots["mat_sidewalk_foundation"]
    yel_idx = r_slots["mat_road_mark_yellow"]
    wht_idx = r_slots["mat_road_mark_white"]
    wood_idx = r_slots["mat_wood"]
    trim_idx = r_slots["mat_trim"]

    junc_list, seg_list = build_road_spatial_index(roads, intersections)
    curb_skipped = 0
    curb_kept = 0
    skirt_edges = []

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
        walk_w = sidewalk_width(rd)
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

                # 人行道采用封闭厚壳，石砌外沿垂直向下 45 厘米。
                inner_b0 = p0 + r0 * (side * half_w) + lift
                inner_b1 = p1 + r1 * (side * half_w) + lift
                bevel_t0 = p0 + r0 * (side * (half_w + bevel_w)) + lift + Vector((0.0, 0.0, curb_h))
                bevel_t1 = p1 + r1 * (side * (half_w + bevel_w)) + lift + Vector((0.0, 0.0, curb_h))
                outer_t0 = p0 + r0 * (side * (half_w + walk_w)) + lift + Vector((0.0, 0.0, curb_h))
                outer_t1 = p1 + r1 * (side * (half_w + walk_w)) + lift + Vector((0.0, 0.0, curb_h))
                outline = [inner_b0, bevel_t0, outer_t0, outer_t1, bevel_t1, inner_b1]
                down = Vector((0, 0, SIDEWALK_SKIRT_DEPTH_M))
                lower = [point - down for point in outline]
                add_sidewalk_shell(rbm, ruv, outline, lower, side, walk_idx, skirt_idx)
                skirt_edges.append((lower, side))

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

    r_mesh.calc_loop_triangles()
    paved_triangles = [tuple(tuple(r_mesh.vertices[index].co) for index in tri.vertices)
                       for tri in r_mesh.loop_triangles if tri.material_index in (asph_idx, walk_idx)]
    paved_triangles.extend(compiled_seam_triangles(roads))
    visual_heights = visual_terrain_heights(terrain_grid, roads, land_polygons, junc_list, seg_list, paved_triangles)
    foundations = 0
    for outline, side in skirt_edges:
        depth = sidewalk_foundation_depth(outline, terrain_grid, visual_heights)
        if depth <= 0.0:
            continue
        foundations += 1
        lower = [point - Vector((0, 0, max(depth, .045))) for point in outline]
        add_sidewalk_shell(rbm, ruv, outline, lower, side, foundation_idx, foundation_idx)
    rbm.normal_update()
    rbm.to_mesh(r_mesh)
    rbm.free()
    print(f"[BLENDER] 为 {foundations} 段陡坡人行道补做埋入地形的石砌基础")

    bm = bmesh.new()
    uv_layer = bm.loops.layers.uv.new("UVMap")
    grid_v = [[bm.verts.new((ox + col * step, -oz - row * step, h)) for col, h in enumerate(line)]
              for row, line in enumerate(visual_heights)]
    rock_idx = t_slots["mat_terrain_coast"]
    for row in range(nz - 1):
        for col in range(nx - 1):
            v00, v10 = grid_v[row][col:col + 2]
            v01, v11 = grid_v[row + 1][col:col + 2]
            for triangle in ([v00, v01, v11], [v00, v11, v10]):
                face = bm.faces.new(triangle)
                face.material_index = rock_idx
                for loop in face.loops:
                    loop[uv_layer].uv = (loop.vert.co.x * .08, loop.vert.co.y * .08)
    bm.normal_update()
    bm.to_mesh(t_mesh)
    bm.free()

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

    print(f"[BLENDER] 已导出 {len(exported)} 个建筑分块 GLB，总大小 {sum(e['size_kb'] for e in exported)/1024.0:.2f} MB")
    return exported


def footprint_overlaps_traffic(footprint, streets):
    """判定脚印是否沿车道中心侵占足够长度，保留仅贴近路缘的建筑。"""
    points = [(x, -z) for x, z in footprint]
    area = abs(polygon_area_2d(points))
    if area < .04:
        return True
    xs, ys = zip(*points)
    min_x, max_x, min_y, max_y = min(xs), max(xs), min(ys), max(ys)
    intrusions = {}
    for road, x0, y0, x1, y1, half_w in streets:
        width = half_w * .65
        if (max_x < min(x0, x1) - width or min_x > max(x0, x1) + width
                or max_y < min(y0, y1) - width or min_y > max(y0, y1) + width):
            continue
        dx, dy = x1 - x0, y1 - y0
        length = math.hypot(dx, dy)
        if length < .1:
            continue
        dx, dy = dx / length, dy / length
        projected = [((x - x0) * dx + (y - y0) * dy, (y - y0) * dx - (x - x0) * dy) for x, y in points]
        segment = clip_polygon(projected, lambda p: p[0])
        segment = clip_polygon(segment, lambda p: length - p[0])
        center_band = clip_polygon(clip_polygon(segment, lambda p: p[1] + .35), lambda p: .35 - p[1])
        lane_band = clip_polygon(clip_polygon(segment, lambda p: p[1] + width), lambda p: width - p[1])
        core, lane = intrusions.get(road, (0.0, 0.0))
        intrusions[road] = (core + abs(polygon_area_2d(center_band)), lane + abs(polygon_area_2d(lane_band)))
    return any(core >= 4.0 or (core >= .7 and lane >= area * .15) or lane >= area * .60
               for core, lane in intrusions.values())


def add_historic_crossover(bm, uv_layer, center_xz, terrain, streets, junctions, mats):
    target = Vector((center_xz[0], -center_xz[1]))
    nearest = None
    for _, x0, y0, x1, y1, half_width in streets:
        start, end = Vector((x0, y0)), Vector((x1, y1))
        delta = end - start
        if delta.length_squared < 0.01:
            continue
        fraction = max(0.0, min(1.0, (target - start).dot(delta) / delta.length_squared))
        point = start + delta * fraction
        distance = (point - target).length_squared
        if nearest is None or distance < nearest[0]:
            nearest = distance, point, delta.normalized(), half_width
    _, center, along, half_width = nearest
    span = Vector((along.y, -along.x))
    beam_depth = 1.97

    # 柱墩的外包圆避开全部分段车道和相交道路口。
    pier_radius = math.hypot(.83, 1.12)
    pier_offsets = []
    for side in (-1, 1):
        for step in range(80):
            offset = side * (half_width + pier_radius + .35 + step * .15)
            at = center + span * offset
            if not point_conflicts_with_road_or_junction(at.x, at.y, -1, [], streets, pad=pier_radius + .22):
                if all((at - Vector((x, y))).length >= radius + pier_radius + .15
                       for x, y, _, radius in junctions):
                    pier_offsets.append(offset)
                    break
        else:
            raise ValueError(f"连廊缺少道路外的柱墩落点：{center_xz}")

    left, right = pier_offsets[0] - .86, pier_offsets[1] + .86
    corners = oriented_rectangle(center, span, along, left, right, -beam_depth, beam_depth)
    # 双线性格点可包络跨路范围内的承重三角面，额外保留 15 厘米裕量。
    grid_x, grid_z = terrain["origin_xz"]
    grid_step = terrain["step"]
    min_x = math.floor((min(x for x, _ in corners) - grid_x) / grid_step)
    max_x = math.ceil((max(x for x, _ in corners) - grid_x) / grid_step)
    min_z = math.floor((-max(y for _, y in corners) - grid_z) / grid_step)
    max_z = math.ceil((-min(y for _, y in corners) - grid_z) / grid_step)
    road_max = max(
        sample_grid_height(terrain, grid_x + col * grid_step, grid_z + row * grid_step)
        for col in range(min_x, max_x + 1) for row in range(min_z, max_z + 1)
    )
    underside = road_max + CROSSOVER_CLEARANCE_M
    deck = underside + .60
    eave = deck + 2.82
    brick, limestone = mats["mat_brick"], mats["face_limestone"]
    warm_brick = mats["face_brick"]
    iron, structural = mats["roof_iron"], mats["mat_trim"]

    def box(start, end, back, front, bottom, top, material, cladding=None, collide_bottom=False):
        rect = oriented_rectangle(center, span, along, start, end, back, front)
        add_prism_to_bm(bm, uv_layer, rect, bottom, top, material, cladding if cladding is not None else material,
                        cladding_idx=cladding, bottom_mat_idx=material if collide_bottom else None)

    for offset in pier_offsets:
        footing = oriented_rectangle(center, span, along, offset - .83, offset + .83, -1.12, 1.12)
        ground = [sample_grid_height(terrain, x, -y) for x, y in footing]
        box(offset - .83, offset + .83, -1.12, 1.12, min(ground) - .55, max(ground) + .44,
            mats["mat_stone_plinth"], limestone)
        box(offset - .64, offset + .64, -.94, .94, max(ground) + .38, deck, brick, warm_brick)
        for level in (max(ground) + .50, underside - .27):
            box(offset - .73, offset + .73, -1.03, 1.03, level, level + .14,
                mats["mat_stone_plinth"], limestone)

    for order in (-1, 1):
        girder = order * 1.58
        for bottom in (underside, underside + .43):
            box(left, right, girder - .24, girder + .24, bottom, bottom + .11,
                structural, iron, collide_bottom=True)
        box(left, right, girder - .075, girder + .075, underside + .08, underside + .47, structural, iron)
    box(left, right, -1.86, 1.86, underside + .51, deck + .12, structural, iron, collide_bottom=True)
    box(left, right, -1.76, 1.76, deck + .11, deck + .61, brick, warm_brick)
    box(left, right, -1.80, 1.80, eave - .36, eave, brick, warm_brick)
    box(left - .14, right + .14, -beam_depth, beam_depth, eave, eave + .16, mats["roof_slate"], collide_bottom=True)
    for offset in (left + .16, right - .16):
        box(offset - .16, offset + .16, -1.76, 1.76, deck + .57, eave - .30, brick, warm_brick)

    bays = max(4, round((right - left) / 2.03))
    bay_w = (right - left) / bays
    for index in range(bays):
        start = left + index * bay_w
        for side in (-1, 1):
            edge = side * 1.76
            normal = Vector((along.x * side, along.y * side, 0))
            if index:
                box(start - .12, start + .12, edge - .10, edge + .10,
                    deck + .55, eave - .32, brick, warm_brick)
            glass = []
            for width, height in ((.19, .68), (bay_w - .19, .68), (bay_w - .19, 2.40), (.19, 2.40)):
                point = center + span * (start + width) + along * edge
                glass.append(Vector((point.x, point.y, deck + height)))
            if side > 0:
                glass = [glass[1], glass[0], glass[3], glass[2]]
            add_recessed_window(bm, uv_layer, *glass, normal, warm_brick, iron, limestone,
                                mats["mat_window_warm"], float(index * 11 + (19 if side > 0 else 0)), v_div=1, h_div=1)
    print(f"[BLENDER] 历史连廊 {center_xz}：通车净空 ≥ {CROSSOVER_CLEARANCE_M:.2f} 米，"
          f"柱墩内缘间距 {pier_offsets[1] - pier_offsets[0] - 1.66:.2f} 米")


def add_cannery_arch(bm, uv_layer, center_xz, yaw: float, road_half_w: float,
                     terrain_grid, mat_slots, sign_tile: int = 0):
    """在 Cannery Row 主干道架设复古铁艺霓虹跨街拱门。"""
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
    clear_z = max(g_center, g_l, g_r) + CROSSOVER_CLEARANCE_M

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

    # 双层十二段跨街弧形钢桁架。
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
    bp0 = local_pt(-board_hw, -0.31, bz0)
    bp1 = local_pt(board_hw, -0.31, bz0)
    bp2 = local_pt(board_hw, -0.31, bz1)
    bp3 = local_pt(-board_hw, -0.31, bz1)
    add_sign_tile_box(bm, uv_layer, bp0, bp1, bp2, bp3, fwd, 0.62, trim_idx, sign_idx,
                      sign_tile, panel="arch", double_sided=True)
    # 牌匾上下暖金霓虹边条 + 顶冠
    add_oriented_box(-board_hw - 0.15, board_hw + 0.15, -0.24, 0.24, bz0 - 0.10, bz0, neon_idx, 1.0)
    add_oriented_box(-board_hw - 0.15, board_hw + 0.15, -0.24, 0.24, bz1, bz1 + 0.12, neon_idx, 1.0)
    add_oriented_box(-1.1, 1.1, -0.22, 0.22, bz1 + 0.12, bz1 + 0.56, trim_idx, 0.6)


def build_hero_landmarks_glb(terrain_grid, world, crossovers):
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
    add_cannery_arch(bm, uv_layer, arch1_xz, sp_yaw, 4.6, terrain_grid, mat_slots, sign_tile=len(SHOP_SIGNS))

    # 拱门 2：Cannery Row 南段核心商业街区入口拱门
    arch2_xz = (sp_x - fwd_x * 68.0, sp_z - fwd_z * 68.0)
    add_cannery_arch(bm, uv_layer, arch2_xz, sp_yaw, 4.6, terrain_grid, mat_slots, sign_tile=len(SHOP_SIGNS) + 1)
    junctions, streets = build_road_spatial_index(world["roads"], world["intersections"])
    for center_xz in crossovers:
        add_historic_crossover(bm, uv_layer, center_xz, terrain_grid, streets, junctions, mat_slots)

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
        "buildings": 2 + len(crossovers),
        "detailed": 2 + len(crossovers),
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
    base_glb = "monterey_base_terrain_roads.glb"
    if "--base-only" in args or "--rebuild-base" in args or not os.path.isfile(os.path.join(OUT_CHUNKS_DIR, base_glb)):
        base_glb = build_terrain_and_roads_glb(terrain_grid, world["roads"], world["intersections"], land_polygons)
    if "--base-only" in args:
        return

    with open(os.path.join(COMPILED_DIR, "buildings.json"), "r", encoding="utf-8") as f:
        buildings_doc = json.load(f)

    buildings = []
    crossovers = []
    skipped = []
    _, streets = build_road_spatial_index(world["roads"], world["intersections"])
    for building in buildings_doc["buildings"]:
        x, _, z = building["center"]
        target = next((target for (sx, sz), target in CROSSOVERS if math.hypot(x - sx, z - sz) < .75), None)
        if target is not None:
            crossovers.append(target)
        elif (any(str(building.get(key, "")).casefold() == "crossover" for key in ("type", "style", "roof"))
              or building.get("is_crossover") or footprint_overlaps_traffic(building["footprint"], streets)):
            skipped.append(building["id"])
        else:
            buildings.append(building)
    print(f"[BLENDER] 过滤无支撑连廊和侵入车道的脚印 {len(skipped)} 个：{', '.join(skipped)}")
    if len(crossovers) != len(CROSSOVERS):
        raise ValueError("编译建筑数据缺少已知的历史连廊")
    landmark_entry = build_hero_landmarks_glb(terrain_grid, world, crossovers)
    chunk_entries = build_building_chunks(buildings, terrain_grid)
    chunk_entries.append(landmark_entry)

    index_doc = {
        "base_glb": f"res://assets/monterey/chunks/{base_glb}",
        "chunks": chunk_entries,
    }
    index_path = os.path.join(OUT_DATA_DIR, "monterey_chunks_index.json")
    with open(index_path, "w", encoding="utf-8") as f:
        json.dump(index_doc, f, indent=2, ensure_ascii=False)
    print(f"[BLENDER] M5 建筑与地标分块导出完毕。索引 -> {index_path}")


if __name__ == "__main__":
    main()
