#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""
Monterey · Cannery Row Blender 4.3 Headless 自动化高精度建城引擎
运行方式：
  D:\DevTools\blender\blender-4.3.2-windows-x64\blender.exe -b --python D:\chatgpt_L\godot-moto-large-map\tools\gis\build_monterey_blender.py

功能说明：
  1. 读取 .runtime/monterey/compiled/ 下的真实 USGS 1m DEM、OSM 道路与 Overture+OSM 657 栋真实建筑；
  2. 为每栋建筑程序化生成【非方块化】高精度几何体：
     - 真实多边形轮廓 + 埋深基座（适应加州海岸真实坡度不悬空）
     - 分层立体檐口 / 女儿墙压顶 / 屋脊坡顶 / 屋顶设备（水箱/通风箱/老罐头厂铁皮烟囱）
     - 真实沿街立面内凹窗洞 + 窗框 + 夜景可发光室内玻璃材质槽
     - 准确世界尺度的立方体/柱面 PBR UV 映射，绑定 8 套 Poly Haven CC0 摄影测量贴图
  3. 生成真实坡度滨海地形网格（含海湾沙滩/海岸岩岸分级）与真实沥青路面 + 人行道/路缘石网格；
  4. 按 160m 区块导出分块 .glb 至 assets/monterey/chunks/，并输出 chunks_index.json 供 Godot MontereyWorld 流式/一次性装配。
"""

import json
import math
import os
import sys
from argparse import ArgumentParser

import bpy
import bmesh
from mathutils import Vector, Matrix

REPO_ROOT = r"D:\chatgpt_L\godot-moto-large-map"
COMPILED_DIR = os.path.join(REPO_ROOT, ".runtime", "monterey", "compiled")
TEX_DIR = os.path.join(REPO_ROOT, "assets", "monterey", "textures")
OUT_CHUNKS_DIR = os.path.join(REPO_ROOT, "assets", "monterey", "chunks")
OUT_DATA_DIR = os.path.join(REPO_ROOT, "assets", "monterey", "data")

# 为了让首版 POC 既有极高近景精度、又严格把控 16GB RAM / 8GB VRAM，
# 将 657 栋建筑按距离核心骑行街区的远近分层精装：
#   - 核心精装圈（距原点 <= 360m）：完整立体窗框/檐口/屋脊/屋顶设备
#   - 中远景背景圈（360m ~ 560m）：真实多边形 + 檐口 + 屋顶（轻量多边形省 Draw Call）
DETAIL_RADIUS_M = 360.0

# GIS 平面轮廓未标记跨街连廊的离地高度，按街道路面预留通行净空。
ELEVATED_CROSSOVERS = {"ovb_823", "ovb_831", "ovb_1041"}
CROSSOVER_CLEARANCE_M = 4.8


def clear_scene():
    bpy.ops.wm.read_factory_settings(use_empty=True)


def make_pbr_material(name: str, base_color, roughness=0.78, metallic=0.0,
                      tex_role=None, uv_scale=0.22, emission_color=None, emission_strength=0.0):
    """创建干净的 Principled BSDF 材质（导出 GLB 时可嵌入或引用外部贴图；为控制 GLB 体积，
    在 Blender 中保留精确材质槽名与基础参数，Godot 端加载时自动绑定共享 2K CC0 PBR 贴图实现零重复显存！）"""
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
    """统一共享材质库（名称与 Godot 端 MontereyMaterials 一一对应，确保全城复用同一套 2K 共享图集！）"""
    return {
        "mat_asphalt": make_pbr_material("monterey_asphalt", (0.16, 0.17, 0.19), roughness=0.72),
        "mat_sidewalk": make_pbr_material("monterey_concrete", (0.58, 0.57, 0.54), roughness=0.86),
        "mat_road_mark_yellow": make_pbr_material("monterey_mark_yellow", (0.86, 0.65, 0.14), roughness=0.55),
        "mat_road_mark_white": make_pbr_material("monterey_mark_white", (0.88, 0.88, 0.86), roughness=0.55),
        "mat_brick": make_pbr_material("monterey_brick", (0.48, 0.24, 0.18), roughness=0.84),
        "mat_stucco": make_pbr_material("monterey_stucco", (0.78, 0.72, 0.62), roughness=0.82),
        "mat_wood": make_pbr_material("monterey_wood_siding", (0.42, 0.31, 0.22), roughness=0.80),
        "mat_metal_roof": make_pbr_material("monterey_metal_roof", (0.34, 0.38, 0.41), roughness=0.48, metallic=0.65),
        "mat_tile_roof": make_pbr_material("monterey_roof_tiles", (0.44, 0.23, 0.16), roughness=0.75),
        "mat_trim": make_pbr_material("monterey_trim_dark", (0.20, 0.22, 0.24), roughness=0.62, metallic=0.15),
        "mat_window_day": make_pbr_material("monterey_window_glass", (0.12, 0.19, 0.26), roughness=0.10, metallic=0.25),
        "mat_window_warm": make_pbr_material("monterey_window_warm", (0.16, 0.20, 0.24), roughness=0.12, metallic=0.2,
                                             emission_color=(1.0, 0.76, 0.42), emission_strength=0.18),
        "mat_terrain_coast": make_pbr_material("monterey_coastal_rock", (0.36, 0.39, 0.31), roughness=0.92),
        "mat_awning_navy": make_pbr_material("monterey_awning_navy", (0.11, 0.21, 0.34), roughness=0.88),
        "mat_awning_burgundy": make_pbr_material("monterey_awning_burgundy", (0.44, 0.13, 0.14), roughness=0.88),
        "mat_awning_forest": make_pbr_material("monterey_awning_forest", (0.13, 0.28, 0.20), roughness=0.88),
        "mat_signboard": make_pbr_material("monterey_signboard", (0.86, 0.78, 0.62), roughness=0.58),
    }


def godot_to_blender(x: float, y: float, z: float) -> Vector:
    """
    Godot (+X东, +Y上, -Z北) -> Blender (+X东, +Y北, +Z上)
    glTF 导出（默认 +Y Up）会自动将 Blender (X, Y, Z) 映回 Godot (X, Z, -Y)，即原汁原味无镜像！
    """
    return Vector((x, -z, y))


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
    if n < 3 or z1 <= z0 + 0.05:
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
    """在建筑墙面上生成真实三维凸出/内凹窗框、挑檐或屋顶设备盒"""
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
    """在商铺一楼橱窗上方生成斜坡布艺遮阳棚（加厚前垂帘，打破平直墙面）"""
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
    # 顶斜面 + 前垂帘 + 两侧三角挡片 + 底面
    add_box_uv_face(bm, [vt0, vt1, vo1, vo0], mat_idx, uv_layer, 0.6)
    add_box_uv_face(bm, [vo0, vo1, vv1, vv0], mat_idx, uv_layer, 0.6)
    add_box_uv_face(bm, [vt0, vo0, vb0], mat_idx, uv_layer, 0.6)
    add_box_uv_face(bm, [vt1, vb1, vo1], mat_idx, uv_layer, 0.6)
    add_box_uv_face(bm, [vb0, vo0, vo1, vb1], mat_idx, uv_layer, 0.6)


def add_window_mullions(bm, uv_layer, g0: Vector, g1: Vector, g2: Vector, g3: Vector,
                        out_n: Vector, mat_idx: int, vertical_div: int = 1, horizontal_div: int = 1):
    """在窗户玻璃前方生成立体十字/多格窗棂，彻底消除平贴纯色色块感"""
    right = g1 - g0
    up = g3 - g0
    w = right.length
    h = up.length
    if w < 0.5 or h < 0.5:
        return
    r_dir = right / w
    u_dir = up / h
    bar = 0.032
    # 竖向窗棂
    for vi in range(1, vertical_div + 1):
        t = vi / (vertical_div + 1)
        c = g0 + right * t
        p0 = c - r_dir * bar
        p1 = c + r_dir * bar
        p2 = p1 + up
        p3 = p0 + up
        add_quad_prism(bm, uv_layer, p0, p1, p2, p3, out_n, 0.045, mat_idx, 1.0)
    # 横向窗棂
    for hi in range(1, horizontal_div + 1):
        t = hi / (horizontal_div + 1)
        c = g0 + up * t
        p0 = c - u_dir * bar
        p1 = p0 + right
        p2 = p1 + u_dir * (bar * 2.0)
        p3 = p0 + u_dir * (bar * 2.0)
        add_quad_prism(bm, uv_layer, p0, p1, p2, p3, out_n, 0.045, mat_idx, 1.0)


def build_single_building(bm, uv_layer, bld, mat_slots, is_near: bool):
    # Godot (x, z) -> Blender (x, -z)
    raw_xy = [(p[0], -p[1]) for p in bld["footprint"]]
    pts_xy = ensure_ccw_2d(raw_xy)
    if len(pts_xy) < 3:
        return

    base_z = bld["base_y"]
    ground_z = bld["ground_y"]
    height = bld["height"]
    top_z = ground_z + height
    style = bld["style"]
    roof_kind = bld["roof"]
    floors = max(1, bld["floors"])
    if bld["id"] in ELEVATED_CROSSOVERS:
        base_z = ground_z + CROSSOVER_CLEARANCE_M
        ground_z = base_z
        top_z = base_z + 3.2
        floors = 1

    wall_mat_key = {
        "cannery_brick": "mat_brick",
        "coastal_stucco": "mat_stucco",
        "coastal_wood": "mat_wood",
    }.get(style, "mat_stucco")
    roof_mat_key = "mat_metal_roof" if roof_kind == "gable_metal" else ("mat_tile_roof" if roof_kind == "pitched_tile" else "mat_sidewalk")

    wall_idx = mat_slots[wall_mat_key]
    roof_idx = mat_slots[roof_mat_key]
    trim_idx = mat_slots["mat_trim"]
    concrete_idx = mat_slots["mat_sidewalk"]
    win_day_idx = mat_slots["mat_window_day"]
    win_warm_idx = mat_slots["mat_window_warm"]

    # 1. 基座防悬空勒脚（从 base_z 到 ground_z + 0.55m，带真实水泥墙基质感）
    plinth_top = ground_z + 0.45
    add_prism_to_bm(bm, uv_layer, pts_xy, base_z, plinth_top, concrete_idx, None, uv_scale=0.35)

    # 2. 主体建筑立面
    add_prism_to_bm(bm, uv_layer, pts_xy, plinth_top, top_z, wall_idx, roof_idx, uv_scale=0.22)

    # 计算多边形质心与包围盒（用于屋顶和屋脊）
    cx = sum(p[0] for p in pts_xy) / len(pts_xy)
    cy = sum(p[1] for p in pts_xy) / len(pts_xy)

    # 3. 立体屋檐 / 女儿墙压顶（彻底消除“纸片切顶盒子感”）
    cornice_pts = []
    for px, py in pts_xy:
        vx, vy = px - cx, py - cy
        d = math.hypot(vx, vy)
        out = 0.32 if d > 0.1 else 0.0
        cornice_pts.append((px + (vx / d) * out if d > 0.1 else px, py + (vy / d) * out if d > 0.1 else py))
    add_prism_to_bm(bm, uv_layer, cornice_pts, top_z - 0.18, top_z + 0.38, trim_idx, roof_idx, uv_scale=0.4)

    # 4. 非方块屋顶：罐头厂双坡金属屋顶 / 加州斜坡瓦顶 / 屋顶设备盒
    if roof_kind in ("gable_metal", "pitched_tile") and len(pts_xy) <= 12:
        ridge_h = min(3.4, max(1.3, math.sqrt(bld["area_m2"]) * 0.14))
        apex = bm.verts.new((cx, cy, top_z + 0.38 + ridge_h))
        ring_v = [bm.verts.new((px, py, top_z + 0.36)) for px, py in cornice_pts]
        n = len(ring_v)
        for i in range(n):
            j = (i + 1) % n
            add_box_uv_face(bm, [ring_v[i], ring_v[j], apex], roof_idx, uv_layer, uv_scale=0.22)
    else:
        # 商业平顶加屋顶机房/女儿墙内缩层 + 空调/排气箱
        inset_pts = [(cx + (px - cx) * 0.88, cy + (py - cy) * 0.88) for px, py in pts_xy]
        add_prism_to_bm(bm, uv_layer, inset_pts, top_z + 0.35, top_z + 0.95, trim_idx, concrete_idx, uv_scale=0.35)
        if is_near and bld["area_m2"] > 120.0:
            # 屋顶通风设备箱（破坏水平顶线单调感）
            hx, hy = 1.6, 1.2
            hvac_pts = [(cx - hx, cy - hy), (cx + hx, cy - hy), (cx + hx, cy + hy), (cx - hx, cy + hy)]
            add_prism_to_bm(bm, uv_layer, hvac_pts, top_z + 0.92, top_z + 2.15, trim_idx, trim_idx, uv_scale=0.5)

    # 5. 近景核心建筑：沿每条墙面生成真实三维窗户/窗楣/一楼橱窗！
    if not is_near:
        return

    n = len(pts_xy)
    b_hash = abs(hash(bld["id"]))
    is_crossover = bld["id"] in ELEVATED_CROSSOVERS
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
        # CCW 多边形外法线为 (dir_y, -dir_x)
        out_n = Vector((dir_y, -dir_x, 0.0))

        # 建筑一二层腰线装饰带 + 墙面垂直壁柱（黄昏侧光立体阴影的关键！）
        if not is_crossover and height >= 5.6 and edge_len >= 6.0:
            belt_z0 = ground_z + 3.25
            belt_z1 = belt_z0 + 0.24
            if belt_z1 < top_z - 0.5:
                bp0 = Vector((x0, y0, belt_z0))
                bp1 = Vector((x1, y1, belt_z0))
                bp2 = Vector((x1, y1, belt_z1))
                bp3 = Vector((x0, y0, belt_z1))
                add_quad_prism(bm, uv_layer, bp0, bp1, bp2, bp3, out_n, 0.16, concrete_idx, 0.5)
            # 垂直壁柱（每 ~6.5m 一根）
            pil_cnt = min(5, max(2, int(edge_len // 6.5) + 1))
            for pi in range(pil_cnt):
                frac = pi / max(1, pil_cnt - 1)
                ps = 0.28 + frac * max(0.0, edge_len - 0.56)
                pp0 = Vector((x0 + dir_x * (ps - 0.22), y0 + dir_y * (ps - 0.22), plinth_top))
                pp1 = Vector((x0 + dir_x * (ps + 0.22), y0 + dir_y * (ps + 0.22), plinth_top))
                pp2 = Vector((pp1.x, pp1.y, top_z - 0.18))
                pp3 = Vector((pp0.x, pp0.y, top_z - 0.18))
                add_quad_prism(bm, uv_layer, pp0, pp1, pp2, pp3, out_n, 0.14, wall_idx, 0.25)

        # 一楼商铺橱窗带 + 彩色斜坡遮阳棚 + 门楣招牌板
        if not is_crossover and height >= 4.2 and edge_len >= 5.0:
            bay_w = 3.2
            count = min(8, max(1, int((edge_len - 1.2) // bay_w)))
            margin = (edge_len - count * bay_w) * 0.5
            has_awning = ((b_hash + i * 3) % 2 == 0) and (edge_len >= 6.5)
            for k in range(count):
                s0 = margin + k * bay_w + 0.35
                s1 = s0 + bay_w - 0.70
                wz0 = ground_z + 0.65
                wz1 = min(ground_z + 2.85, top_z - 0.65)
                if wz1 <= wz0 + 0.8:
                    continue
                p0 = Vector((x0 + dir_x * s0, y0 + dir_y * s0, wz0))
                p1 = Vector((x0 + dir_x * s1, y0 + dir_y * s1, wz0))
                p2 = Vector((x0 + dir_x * s1, y0 + dir_y * s1, wz1))
                p3 = Vector((x0 + dir_x * s0, y0 + dir_y * s0, wz1))
                # 外框 + 窗台石板
                add_quad_prism(bm, uv_layer, p0, p1, p2, p3, out_n, 0.14, trim_idx, 0.6)
                sill0 = p0 + Vector((-dir_x * 0.08, -dir_y * 0.08, -0.09))
                sill1 = p1 + Vector((dir_x * 0.08, dir_y * 0.08, -0.09))
                add_quad_prism(bm, uv_layer, sill0, sill1, sill1 + Vector((0, 0, 0.11)), sill0 + Vector((0, 0, 0.11)),
                               out_n, 0.24, concrete_idx, 0.6)
                # 内嵌玻璃面 + 十字窗棂
                inset = 0.12
                g0 = p0 + Vector((dir_x * inset, dir_y * inset, inset)) + out_n * 0.15
                g1 = p1 - Vector((dir_x * inset, dir_y * inset, -inset)) + out_n * 0.15
                g2 = p2 - Vector((dir_x * inset, dir_y * inset, inset)) + out_n * 0.15
                g3 = p3 + Vector((dir_x * inset, dir_y * inset, -inset)) + out_n * 0.15
                use_warm = ((b_hash + i * 7 + k * 13) % 3 == 0)
                add_box_uv_face(bm, [bm.verts.new(g0), bm.verts.new(g1), bm.verts.new(g2), bm.verts.new(g3)],
                                win_warm_idx if use_warm else win_day_idx, uv_layer, 0.5)
                add_window_mullions(bm, uv_layer, g0, g1, g2, g3, out_n, trim_idx, vertical_div=2, horizontal_div=1)

                # 商铺彩色遮阳棚或复古门楣招牌
                if has_awning and wz1 + 0.35 < top_z - 0.3:
                    add_slanted_awning(bm, uv_layer, p3.x, p3.y, p2.x, p2.y, wz1 + 0.36, out_n, 0.92, 0.55, awning_idx)
                elif (not has_awning) and k == count // 2 and wz1 + 0.62 < top_z - 0.25:
                    sp0 = Vector((p3.x, p3.y, wz1 + 0.14))
                    sp1 = Vector((p2.x, p2.y, wz1 + 0.14))
                    add_quad_prism(bm, uv_layer, sp0, sp1, sp1 + Vector((0, 0, 0.44)), sp0 + Vector((0, 0, 0.44)),
                                   out_n, 0.14, sign_idx, 0.5)

        # 二层及以上立面窗户阵列（加外凸窗台板 + 窗楣 + 十字窗棂）
        for fl in range(1, min(floors, 5)):
            wz0 = ground_z + fl * 3.3 + 0.75
            wz1 = wz0 + 1.55
            if wz1 > top_z - 0.45:
                break
            bay_w = 2.8
            count = min(9, max(1, int((edge_len - 1.0) // bay_w)))
            margin = (edge_len - count * bay_w) * 0.5
            for k in range(count):
                s0 = margin + k * bay_w + 0.55
                s1 = s0 + 1.45
                p0 = Vector((x0 + dir_x * s0, y0 + dir_y * s0, wz0))
                p1 = Vector((x0 + dir_x * s1, y0 + dir_y * s1, wz0))
                p2 = Vector((x0 + dir_x * s1, y0 + dir_y * s1, wz1))
                p3 = Vector((x0 + dir_x * s0, y0 + dir_y * s0, wz1))
                # 窗框 + 凸窗台 + 窗楣
                add_quad_prism(bm, uv_layer, p0, p1, p2, p3, out_n, 0.12, trim_idx, 0.6)
                sill0 = p0 + Vector((-dir_x * 0.08, -dir_y * 0.08, -0.09))
                sill1 = p1 + Vector((dir_x * 0.08, dir_y * 0.08, -0.09))
                add_quad_prism(bm, uv_layer, sill0, sill1, sill1 + Vector((0, 0, 0.10)), sill0 + Vector((0, 0, 0.10)),
                               out_n, 0.22, concrete_idx, 0.6)
                g0 = p0 + Vector((dir_x * 0.08, dir_y * 0.08, 0.08)) + out_n * 0.13
                g1 = p1 - Vector((dir_x * 0.08, dir_y * 0.08, -0.08)) + out_n * 0.13
                g2 = p2 - Vector((dir_x * 0.08, dir_y * 0.08, 0.08)) + out_n * 0.13
                g3 = p3 + Vector((dir_x * 0.08, dir_y * 0.08, -0.08)) + out_n * 0.13
                use_warm = ((b_hash + fl * 17 + i * 5 + k * 11) % 4 == 0)
                add_box_uv_face(bm, [bm.verts.new(g0), bm.verts.new(g1), bm.verts.new(g2), bm.verts.new(g3)],
                                win_warm_idx if use_warm else win_day_idx, uv_layer, 0.5)
                add_window_mullions(bm, uv_layer, g0, g1, g2, g3, out_n, trim_idx, vertical_div=1, horizontal_div=1)

    # 6. 老罐头厂地标加标志性双铁皮烟囱（Monterey Cannery Row 灵魂剪影！）
    if bld.get("is_landmark") and style == "cannery_brick":
        for si, off_x in enumerate((-2.2, 2.2)):
            ch_pts = []
            for a in range(8):
                ang = a * math.tau / 8.0
                ch_pts.append((cx + off_x + math.cos(ang) * 0.55, cy + math.sin(ang) * 0.55))
            add_prism_to_bm(bm, uv_layer, ch_pts, top_z + 0.5, top_z + 6.2 + si * 1.1, trim_idx, trim_idx, uv_scale=0.6)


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


def build_terrain_and_roads_glb(terrain_grid, roads, mat_lib):
    """生成权威 1 米 USGS 滨海坡度地形 + 真实沥青道路、双黄线与混凝土路缘石（单份精准底座）"""
    clear_scene()
    mat_lib = create_material_library()

    # 1. 地形网格（略微下沉 0.14m 避免与精确路面 Z-fighting，同时海岸坡面原汁原味）
    t_mesh = bpy.data.meshes.new("MontereyTerrainMesh")
    t_obj = bpy.data.objects.new("MontereyTerrain", t_mesh)
    bpy.context.collection.objects.link(t_obj)
    t_slots = attach_materials(t_obj, mat_lib)

    bm = bmesh.new()
    uv_layer = bm.loops.layers.uv.new("UVMap")
    ox, oz = terrain_grid["origin_xz"]
    step = terrain_grid["step"]
    nx, nz = terrain_grid["nx"], terrain_grid["nz"]
    heights = terrain_grid["heights"]

    # 地形按步长 2 格（8m 网格）构建视觉底座，顶点约 161x161 = 25,921 极轻巧！
    stride = 2
    grid_v = []
    rows_idx = list(range(0, nz, stride))
    cols_idx = list(range(0, nx, stride))
    for rz in rows_idx:
        row_v = []
        z_g = oz + rz * step
        for cx in cols_idx:
            x_g = ox + cx * step
            h = heights[rz][cx] - 0.16
            # Godot (x, h, z) -> Blender (x, -z, h)
            row_v.append(bm.verts.new((x_g, -z_g, h)))
        grid_v.append(row_v)

    rock_idx = t_slots["mat_terrain_coast"]
    for r in range(len(grid_v) - 1):
        for c in range(len(grid_v[0]) - 1):
            v00 = grid_v[r][c]
            v10 = grid_v[r][c + 1]
            v11 = grid_v[r + 1][c + 1]
            v01 = grid_v[r + 1][c]
            # 注意 Blender y=-z 轴向翻转，保证法线朝 +Z 上方
            try:
                f = bm.faces.new([v00, v01, v11, v10])
                f.material_index = rock_idx
                for lp in f.loops:
                    lp[uv_layer].uv = (lp.vert.co.x * 0.06, lp.vert.co.y * 0.06)
            except ValueError:
                pass

    bm.normal_update()
    bm.to_mesh(t_mesh)
    bm.free()

    # 2. 真实沥青道路 + 路缘人行道 + 双黄/白标线网格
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

    for rd in roads:
        pts = rd["points"]
        if len(pts) < 2:
            continue
        half_w = rd["width"] * 0.5
        walk_w = 2.1 if rd["is_cannery_corridor"] else 1.4
        curb_h = 0.14
        is_primary = rd["highway"] in ("primary", "secondary", "tertiary") or rd["is_cannery_corridor"]

        # 为每个路段点计算平滑横向右向量
        b_pts = [godot_to_blender(p[0], p[1], p[2]) for p in pts]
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

        # 按路段距离累积 V 坐标，保证沥青 PBR 纹理自然无缝衔接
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

            # 主车道沥青带（微抬 0.02m）
            lift = Vector((0.0, 0.0, 0.02))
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

            # 双黄中心实线（非单行主力路段）
            if is_primary and not rd["oneway"] and rd["width"] >= 6.0:
                for off_c in (-0.12, 0.12):
                    mw = 0.055
                    ml = Vector((0.0, 0.0, 0.036))
                    m0 = rbm.verts.new(p0 + r0 * (off_c - mw) + ml)
                    m1 = rbm.verts.new(p0 + r0 * (off_c + mw) + ml)
                    m2 = rbm.verts.new(p1 + r1 * (off_c + mw) + ml)
                    m3 = rbm.verts.new(p1 + r1 * (off_c - mw) + ml)
                    try:
                        mf = rbm.faces.new([m0, m1, m2, m3])
                        mf.material_index = yel_idx
                    except ValueError:
                        pass

            # 两侧白色边缘线 + 立体路缘石与人行道
            for side in (-1.0, 1.0):
                if is_primary:
                    el = Vector((0.0, 0.0, 0.035))
                    ew0 = side * (half_w - 0.28)
                    ew1 = side * (half_w - 0.16)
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

                # 路缘石立面 + 人行道顶面
                inner_b0 = p0 + r0 * (side * half_w) + lift
                inner_b1 = p1 + r1 * (side * half_w) + lift
                inner_t0 = inner_b0 + Vector((0.0, 0.0, curb_h))
                inner_t1 = inner_b1 + Vector((0.0, 0.0, curb_h))
                outer_t0 = p0 + r0 * (side * (half_w + walk_w)) + lift + Vector((0.0, 0.0, curb_h))
                outer_t1 = p1 + r1 * (side * (half_w + walk_w)) + lift + Vector((0.0, 0.0, curb_h))
                if side > 0:
                    w_top = [rbm.verts.new(inner_t0), rbm.verts.new(outer_t0), rbm.verts.new(outer_t1), rbm.verts.new(inner_t1)]
                    w_curb = [rbm.verts.new(inner_b0), rbm.verts.new(inner_t0), rbm.verts.new(inner_t1), rbm.verts.new(inner_b1)]
                else:
                    w_top = [rbm.verts.new(outer_t0), rbm.verts.new(inner_t0), rbm.verts.new(inner_t1), rbm.verts.new(outer_t1)]
                    w_curb = [rbm.verts.new(inner_t0), rbm.verts.new(inner_b0), rbm.verts.new(inner_b1), rbm.verts.new(inner_t1)]
                for face_v in (w_top, w_curb):
                    try:
                        wf = rbm.faces.new(face_v)
                        wf.material_index = walk_idx
                        for lp in wf.loops:
                            lp[ruv].uv = (lp.vert.co.x * 0.25, lp.vert.co.y * 0.25)
                    except ValueError:
                        pass

    rbm.normal_update()
    rbm.to_mesh(r_mesh)
    rbm.free()

    bpy.ops.object.select_all(action="DESELECT")
    t_obj.select_set(True)
    r_obj.select_set(True)
    out_path = os.path.join(OUT_CHUNKS_DIR, "monterey_base_terrain_roads.glb")
    export_glb(out_path)
    print(f"[BLENDER] 已导出地形与道路底座 -> {out_path} ({os.path.getsize(out_path)//1024} KB)")
    return "monterey_base_terrain_roads.glb"


def build_building_chunks(buildings, subset=None):
    """按 160m 区块逐块导出高精度真实建筑 .glb，控制每块体积与 Draw Call"""
    by_chunk = {}
    for b in buildings:
        by_chunk.setdefault(b["chunk"], []).append(b)

    exported = []
    for cid, b_list in sorted(by_chunk.items()):
        if subset and cid not in subset:
            continue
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
            build_single_building(bm, uv_layer, b, mat_slots, is_near=is_near)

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


def main():
    parser = ArgumentParser()
    parser.add_argument("--chunk", action="append", help="只重建指定建筑分块，可重复传入")
    cli_args = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []
    args = parser.parse_args(cli_args)
    os.makedirs(OUT_CHUNKS_DIR, exist_ok=True)
    os.makedirs(OUT_DATA_DIR, exist_ok=True)

    with open(os.path.join(COMPILED_DIR, "buildings.json"), "r", encoding="utf-8") as f:
        buildings_doc = json.load(f)

    index_path = os.path.join(OUT_DATA_DIR, "monterey_chunks_index.json")
    if args.chunk:
        with open(index_path, "r", encoding="utf-8") as f:
            index_doc = json.load(f)
        available = {b["chunk"] for b in buildings_doc["buildings"]}
        unknown = set(args.chunk) - available
        if unknown:
            parser.error(f"找不到建筑分块：{', '.join(sorted(unknown))}")
        updated = {entry["id"]: entry for entry in build_building_chunks(buildings_doc["buildings"], set(args.chunk))}
        index_doc["chunks"] = [updated.get(entry["id"], entry) for entry in index_doc["chunks"]]
    else:
        with open(os.path.join(COMPILED_DIR, "terrain_grid.json"), "r", encoding="utf-8") as f:
            terrain_grid = json.load(f)
        with open(os.path.join(COMPILED_DIR, "lanes.json"), "r", encoding="utf-8") as f:
            lanes_doc = json.load(f)
        print(f"[BLENDER] 开始自动化建城：roads={len(lanes_doc['roads'])}, buildings={len(buildings_doc['buildings'])}")
        base_glb = build_terrain_and_roads_glb(terrain_grid, lanes_doc["roads"], None)
        index_doc = {
            "base_glb": f"res://assets/monterey/chunks/{base_glb}",
            "chunks": build_building_chunks(buildings_doc["buildings"]),
        }
    with open(index_path, "w", encoding="utf-8") as f:
        json.dump(index_doc, f, indent=2, ensure_ascii=False)
    print(f"[BLENDER] 全部建城资产导出完毕！索引 -> {index_path}")


if __name__ == "__main__":
    main()
