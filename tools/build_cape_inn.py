"""Build the Cape Inn with Blender in background mode.

blender --background --factory-startup --python tools/build_cape_inn.py -- --render --night --cottage
"""

import argparse
from collections import defaultdict
from dataclasses import dataclass
from functools import lru_cache
import json
from math import ceil, cos, pi, sin, sqrt, tau
import os
from pathlib import Path
import random
import struct
import sys

import bpy
from mathutils import Vector
import numpy as np


PROJECT = Path(__file__).resolve().parents[1]
OUTPUT = PROJECT / "assets" / "cape_showcase" / "architecture"
RUNTIME = PROJECT / ".runtime" / "cape-inn"
SCANS = PROJECT / "assets" / "surfaces"
PLASTER = (
    PROJECT / "assets" / "scenery" / "modular_urban_apartments_facade" / "textures"
)
RNG = random.Random(14927)
CELLS = (
    "stone", "joint", "clay", "timber",
    "paint", "metal", "brass", "cloth",
    "linen", "leaf", "petal", "earth",
    "paper", "ceramic", "interior", "stain",
)
ATLAS = {name: (index % 4, index // 4) for index, name in enumerate(CELLS)}
SANDSTONE = ("baa88e", "aa9c85", "c2b295", "8b867a", "9d9384", "b9a892", "a99c90", "c2ae9c")
CLAY = ("a1604a", "a3614d", "a6654c", "aa6a4d", "995947", "ad6a4f", "9d624f", "b37855")
WALNUT = ("6f4a36", "60402d", "78513b", "7a5843", "664737")
GREEN = ("4b6257", "526758", "586e60", "495e53", "64766a")
IRON = "464940"
BRASS = "aa8051"


def mix(first, second, amount):
    return first + (second - first) * amount


@lru_cache(maxsize=None)
def color(hexcode):
    srgb = tuple(int(hexcode[offset:offset + 2], 16) / 255 for offset in (0, 2, 4))
    return tuple(channel / 12.92 if channel < 0.04045 else ((channel + 0.055) / 1.055) ** 2.4
                 for channel in srgb)


@dataclass(frozen=True)
class Finish:
    batch: str
    cell: str
    rgb: tuple

    def shaded(self, shade):
        return Finish(self.batch, self.cell, tuple(channel * shade for channel in self.rgb))


def finish(cell, hexcode):
    return Finish("Cape_Weathered_Atlas", cell, color(hexcode))


LIME = Finish("Cape_Limewash", "", color("e5d8c0"))
GLASS = Finish("Cape_Glass", "", (1, 1, 1))
FLAME = Finish("Cape_Emissive_Lantern", "", (1, 1, 1))
ROOM_GLOW = Finish("Cape_Emissive_Room", "", (1, 1, 1))
MORTAR = finish("joint", "7d7465")
TIMBER = finish("timber", "694a36")
FRAME = finish("paint", "4c5445")


def read_image(path, *, noncolor=False):
    image = bpy.data.images.load(str(path), check_existing=False)
    if noncolor:
        image.colorspace_settings.name = "Non-Color"
    width, height = image.size
    raw = np.empty(width * height * 4, dtype=np.float32)
    image.pixels.foreach_get(raw)
    bpy.data.images.remove(image)
    return raw.reshape(height, width, 4)[:, :, :3]


def save_image(name, rgb, *, noncolor=False):
    height, width = rgb.shape[:2]
    image = bpy.data.images.new(name, width, height, alpha=False)
    if noncolor:
        image.colorspace_settings.name = "Non-Color"
    data = np.ones((height, width, 4), dtype=np.float32)
    data[:, :, :3] = np.clip(rgb, 0.0, 1.0)
    image.pixels.foreach_set(data.ravel())
    path = RUNTIME / f"{name}.png"
    image.file_format = "PNG"
    image.filepath_raw = str(path)
    image.save()
    bpy.data.images.remove(image)
    image = bpy.data.images.load(str(path), check_existing=False)
    if noncolor:
        image.colorspace_settings.name = "Non-Color"
    image.pack()
    return image


def texture_set():
    random_pixels = np.random.default_rng(4068)
    cell_size = 256
    size = cell_size * 4
    diffuse = np.empty((size, size, 3), dtype=np.float32)
    normals = np.empty_like(diffuse)
    rock = read_image(SCANS / "aerial_rocks_02_color.jpg")
    rock_normal = read_image(SCANS / "aerial_rocks_02_normal.jpg", noncolor=True)
    plaster_name = "modular_urban_apartments_facade_plaster"
    plaster = read_image(PLASTER / f"{plaster_name}_diff_1k.jpg")
    plaster_normal = read_image(PLASTER / f"{plaster_name}_nor_gl_1k.jpg", noncolor=True)
    plaster_grey = plaster.mean(axis=2)
    plaster_grey = np.clip(0.83 + 0.57 * (plaster_grey - np.median(plaster_grey)), 0.44, 0.98)
    lime_map = save_image("Cape_Limewash_Color", np.repeat(plaster_grey[:, :, None], 3, axis=2))
    lime_normal = save_image("Cape_Limewash_Normal", plaster_normal, noncolor=True)
    grid_v, grid_u = np.mgrid[0:cell_size, 0:cell_size].astype(np.float32) / cell_size

    def noise(columns, rows):
        values = random_pixels.random((rows + 1, columns + 1), dtype=np.float32)
        values[-1, :] = values[0, :]
        values[:, -1] = values[:, 0]
        pos_u, pos_v = grid_u * columns, grid_v * rows
        index_u, index_v = pos_u.astype(int), pos_v.astype(int)
        blend_u, blend_v = pos_u - index_u, pos_v - index_v
        blend_u = blend_u * blend_u * (3 - 2 * blend_u)
        blend_v = blend_v * blend_v * (3 - 2 * blend_v)
        return mix(
            mix(values[index_v, index_u], values[index_v, index_u + 1], blend_u),
            mix(values[index_v + 1, index_u], values[index_v + 1, index_u + 1], blend_u),
            blend_v,
        )

    for tile, (column, row) in ATLAS.items():
        soft = noise(8, 8) - 0.5
        detail = noise(51, 51) - 0.5
        grain = random_pixels.random((cell_size, cell_size), dtype=np.float32) - 0.5
        height = soft * 0.08 + detail * 0.06 + grain * 0.028
        grey = 0.93 + soft * 0.15 + detail * 0.065 + grain * 0.045
        direct_normal = None
        if tile in {"stone", "joint", "earth"}:
            span = min(rock.shape[0], rock_normal.shape[0]) // 2
            axis = np.linspace(0, span - 1, cell_size, dtype=int)
            loc_u, loc_v = (77, 129) if tile == "stone" else (230, 45)
            source = rock[np.ix_(axis + loc_v, axis + loc_u)].mean(axis=2)
            grey = 0.86 + (source - np.median(source)) * 0.76 + soft * 0.15 + grain * 0.035
            direct_normal = rock_normal[np.ix_(axis + loc_v, axis + loc_u)]
        if tile in {"timber", "paint"}:
            fiber = noise(65, 5) - 0.5
            bends = noise(5, 4)
            wood = np.sin(tau * (grid_u * 35 + bends * 1.9 + fiber * .33))
            strength = 1 if tile == "timber" else .67
            grey -= strength * (0.08 + 0.21 * fiber + 0.045 * wood)
            grey -= 0.21 * np.maximum(0, noise(33, 3) - 0.70)
            height += strength * (fiber * .25 + wood * .032)
        if tile == "clay":
            blooms = noise(19, 13) + noise(5, 5) * .86
            grey -= 0.38 * np.clip(blooms - .77, 0, .7)
            grey -= .10 * (grid_v ** 3)
            height += detail * .09
        if tile in {"cloth", "linen"}:
            weave = np.cos(tau * grid_u * 69) * np.sin(tau * grid_v * 75)
            grey += weave * .04 - .035
            height += weave * .035
        if tile == "metal":
            grey -= .14 * np.clip(noise(35, 25) - .47, 0, 1)
        if tile == "stain":
            grey = 0.55 + soft * .33 + detail * .2
        region = np.s_[row * cell_size:(row + 1) * cell_size,
                       column * cell_size:(column + 1) * cell_size]
        diffuse[region] = grey[:, :, None]
        if direct_normal is None:
            gradient_v, gradient_u = np.gradient(height)
            normal = np.stack((-gradient_u * 3.1, -gradient_v * 3.1, np.ones_like(height)), axis=2)
            normals[region] = normal / np.linalg.norm(normal, axis=2, keepdims=True) * .5 + .5
        else:
            normals[region] = mix(np.array([.5, .5, 1.0]), direct_normal, .74)

    return (
        save_image("Cape_Architecture_Color", diffuse),
        save_image("Cape_Architecture_Normal", normals, noncolor=True),
        lime_map,
        lime_normal,
    )


def material(name, roughness):
    result = bpy.data.materials.new(name)
    result.use_nodes = True
    shader = result.node_tree.nodes.get("Principled BSDF")
    shader.inputs["Roughness"].default_value = roughness
    return result, shader


def map_material(name, diffuse, normal, roughness, strength):
    result, shader = material(name, roughness)
    nodes, links = result.node_tree.nodes, result.node_tree.links
    color_image = nodes.new("ShaderNodeTexImage")
    color_image.image = diffuse
    vertex = nodes.new("ShaderNodeVertexColor")
    vertex.layer_name = "Patina"
    multiply = nodes.new("ShaderNodeMixRGB")
    multiply.blend_type = "MULTIPLY"
    multiply.inputs[0].default_value = 1
    links.new(color_image.outputs["Color"], multiply.inputs[1])
    links.new(vertex.outputs["Color"], multiply.inputs[2])
    links.new(multiply.outputs["Color"], shader.inputs["Base Color"])
    normal_image = nodes.new("ShaderNodeTexImage")
    normal_image.image = normal
    normal_node = nodes.new("ShaderNodeNormalMap")
    normal_node.inputs["Strength"].default_value = strength
    links.new(normal_image.outputs["Color"], normal_node.inputs["Color"])
    links.new(normal_node.outputs["Normal"], shader.inputs["Normal"])
    return result


def make_materials():
    atlas, atlas_normal, lime, lime_normal = texture_set()
    materials = {
        "Cape_Weathered_Atlas": map_material("Cape_Weathered_Atlas", atlas, atlas_normal, .81, .65),
        "Cape_Limewash": map_material("Cape_Limewash", lime, lime_normal, .94, .65),
    }
    glass, shader = material("Cape_Glass", .21)
    shader.inputs["Base Color"].default_value = (.39, .52, .47, 1)
    shader.inputs["Alpha"].default_value = .16
    shader.inputs["Metallic"].default_value = .26
    glass.surface_render_method = "BLENDED"
    materials[glass.name] = glass
    for name, base, emission, strength in (
        ("Cape_Emissive_Lantern", "ffc887", "ffb16a", 3.7),
        ("Cape_Emissive_Room", "e9b57a", "ffbc7d", .76),
    ):
        mat, shader = material(name, .56)
        shader.inputs["Base Color"].default_value = (*color(base), 1)
        shader.inputs["Emission Color"].default_value = (*color(emission), 1)
        shader.inputs["Emission Strength"].default_value = strength
        materials[name] = mat
    return materials


class Batch:
    def __init__(self):
        self.vertices = []
        self.faces = []
        self.face_uv = []
        self.face_tints = []
        self.smooth = []

    def append(self, vertices, faces, style, uvs, smooth):
        offset = len(self.vertices)
        self.vertices.extend(vertices)
        for indices, coords, tint in zip(faces, uvs, style):
            if tint.cell:
                cell_u, cell_v = ATLAS[tint.cell]
                coords = [((cell_u + mix(.044, .956, uv[0])) / 4,
                           (cell_v + mix(.044, .956, uv[1])) / 4) for uv in coords]
            self.faces.append(tuple(offset + index for index in indices))
            self.face_uv.extend(coords)
            if tint.batch == LIME.batch:
                for index in indices:
                    pos_x, pos_y, height = vertices[index]
                    weathering = (
                        .91 + .07 * sin(pos_x * .86 + pos_y * .54 + height * .61)
                        + .047 * cos(pos_x * 1.75 - pos_y * 1.28 + height * 1.17)
                        + .025 * sin(pos_x * 3.19 + pos_y * 2.13 + height * .47)
                    )
                    self.face_tints.append((*tint.shaded(weathering).rgb, 1))
            else:
                self.face_tints.extend([(*tint.rgb, 1)] * len(indices))
            self.smooth.append(smooth)

    def object(self, name, material_slot, parent):
        mesh = bpy.data.meshes.new(name)
        mesh.from_pydata(self.vertices, [], self.faces)
        mesh.update()
        mesh.materials.append(material_slot)
        mesh.uv_layers.new(name="SurfaceUV").data.foreach_set("uv", np.array(self.face_uv, dtype=np.float32).ravel())
        if name in {"Cape_Weathered_Atlas", "Cape_Limewash"}:
            patina = mesh.color_attributes.new(name="Patina", type="BYTE_COLOR", domain="CORNER")
            patina.data.foreach_set("color", np.array(self.face_tints, dtype=np.float32).ravel())
        mesh.polygons.foreach_set("use_smooth", self.smooth)
        result = bpy.data.objects.new(name, mesh)
        bpy.context.collection.objects.link(result)
        result.parent = parent
        return result


BATCHES = defaultdict(Batch)


def projected_uv(points, style):
    normal = (Vector(points[1]) - Vector(points[0])).cross(Vector(points[-1]) - Vector(points[0]))
    discard = max(range(3), key=lambda axis: abs(normal[axis]))
    axes = [axis for axis in range(3) if axis != discard]
    if style.batch == LIME.batch:
        if discard != 2:
            axes.reverse()
        return [(point[axes[0]] / 2.4, point[axes[1]] / 2.4) for point in points]
    if style.cell in {"paint", "timber"}:
        axes.sort(key=lambda axis: max(point[axis] for point in points) - min(point[axis] for point in points))
    result = []
    for axis in axes:
        minimum = min(point[axis] for point in points)
        length = max(point[axis] for point in points) - minimum
        reference = 0.43 if style.cell in {"stone", "clay"} else 1.1
        span = max(.034, min(.96, length / reference))
        head = RNG.uniform(0, 1 - span)
        result.append([head + span * (point[axis] - minimum) / max(length, .000001) for point in points])
    return list(zip(*result))


def shape(vertices, faces, style, *, uvs=None, smooth=False):
    styles = [style] * len(faces) if isinstance(style, Finish) else style
    if uvs is None:
        uvs = [projected_uv([vertices[index] for index in face], tint) for face, tint in zip(faces, styles)]
    BATCHES[styles[0].batch].append(vertices, faces, styles, uvs, smooth)


def face(points, style, *, uv=None):
    shape(points, [tuple(range(len(points)))], style, uvs=[uv] if uv is not None else None)


def box(center, size, style, *, basis=None, bevel=0):
    where = Vector(center)
    axes = basis or (Vector((1, 0, 0)), Vector((0, 1, 0)), Vector((0, 0, 1)))
    half_x, half_y, half_z = (dimension * .5 for dimension in size)
    cut = min(bevel, half_x * .48, half_y * .48)
    outline = [(-half_x, -half_y), (half_x, -half_y), (half_x, half_y), (-half_x, half_y)]
    if cut:
        outline = [
            (-half_x + cut, -half_y), (half_x - cut, -half_y), (half_x, -half_y + cut),
            (half_x, half_y - cut), (half_x - cut, half_y), (-half_x + cut, half_y),
            (-half_x, half_y - cut), (-half_x, -half_y + cut),
        ]
    points = [where + axes[0] * local_x + axes[1] * local_y + axes[2] * local_z
              for local_z in (-half_z, half_z) for local_x, local_y in outline]
    ring = len(outline)
    faces = [tuple(reversed(range(ring))), tuple(range(ring, ring * 2))]
    faces += [(index, (index + 1) % ring, (index + 1) % ring + ring, index + ring)
              for index in range(ring)]
    shape(points, faces, style)


def beam(first, second, width, depth, style, *, bevel=.012):
    start, end = Vector(first), Vector(second)
    axis = (end - start).normalized()
    width_axis = axis.cross(Vector((0, 1, 0)))
    if width_axis.length < .01:
        width_axis = axis.cross(Vector((1, 0, 0)))
    width_axis.normalize()
    depth_axis = axis.cross(width_axis)
    box((start + end) * .5, (width, depth, (end - start).length), style,
        basis=(width_axis, depth_axis, axis), bevel=bevel)


def cylinder(first, second, radius, style, *, top_radius=None, sides=8):
    start, end = Vector(first), Vector(second)
    if (end - start).length < .00001:
        return
    axis = (end - start).normalized()
    across = axis.cross(Vector((0, 1, 0)))
    if across.length < .01:
        across = axis.cross(Vector((1, 0, 0)))
    across.normalize()
    up = axis.cross(across)
    top_radius = radius if top_radius is None else top_radius
    points = [pos + (cos(tau * index / sides) * across + sin(tau * index / sides) * up) * rad
              for pos, rad in ((start, radius), (end, top_radius)) for index in range(sides)]
    walls = [(index, (index + 1) % sides, (index + 1) % sides + sides, index + sides)
             for index in range(sides)]
    shape(points, walls, style, smooth=True)
    face(points[:sides][::-1], style)
    face(points[sides:], style)


def chain(points, radius, style):
    for first, second in zip(points, points[1:]):
        cylinder(first, second, radius, style, sides=6)


@dataclass(frozen=True)
class Opening:
    center: float
    width: float
    bottom: float
    top: float
    arch: float = 0.0

    def half(self, height):
        if not self.arch or height <= self.top - self.arch:
            return self.width * .5
        return self.width * .5 * sqrt(max(0, 1 - ((height - self.top + self.arch) / self.arch) ** 2))

    def cuts(self):
        if not self.arch:
            return [self.bottom, self.top]
        return [self.bottom, *[self.top - self.arch + self.arch * sin(index * pi / 16)
                               for index in range(9)]]

    def outline(self):
        left, right = self.center - self.width / 2, self.center + self.width / 2
        if not self.arch:
            return [(left, self.bottom), (right, self.bottom), (right, self.top), (left, self.top)]
        return [(left, self.bottom), (right, self.bottom)] + [
            (self.center + self.width * .5 * cos(index * pi / 16),
             self.top - self.arch + self.arch * sin(index * pi / 16))
            for index in range(17)
        ]


@dataclass(frozen=True)
class Wall:
    origin: tuple
    along: tuple
    left: float
    right: float

    @property
    def axes(self):
        lateral = Vector((*self.along, 0))
        outward = Vector((self.along[1], -self.along[0], 0))
        return lateral, -outward, Vector((0, 0, 1))

    def point(self, length, height, depth=0):
        return (self.origin[0] + self.along[0] * length - self.along[1] * depth,
                self.origin[1] + self.along[1] * length + self.along[0] * depth, height)

    def panel(self, points, style, depth=0):
        face([self.point(length, height, depth) for length, height in points], style)

    def block(self, length, height, depth, width, tall, thick, style, *, bevel=.012):
        box(self.point(length, height, depth), (width, thick, tall), style, basis=self.axes, bevel=bevel)

    def rail(self, first, second, width, thick, style, depth=0):
        beam(self.point(*first, depth), self.point(*second, depth), width, thick, style)


FRONT = Wall((0, -3.48), (1, 0), -5.86, 5.86)
EAST = Wall((5.86, 0), (0, 1), -3.48, 3.48)
WEST = Wall((-5.86, 0), (0, -1), -3.48, 3.48)
BACK = Wall((0, 3.48), (-1, 0), -5.86, 5.86)


def solid_intervals(wall, holes, bottom, top):
    current_lower = current_upper = wall.left
    active = [hole for hole in holes if hole.bottom < (bottom + top) / 2 < hole.top]
    for hole in sorted(active, key=lambda hole: hole.center):
        lower_width, upper_width = hole.half(bottom), hole.half(top)
        yield current_lower, hole.center - lower_width, current_upper, hole.center - upper_width
        current_lower, current_upper = hole.center + lower_width, hole.center + upper_width
    yield current_lower, wall.right, current_upper, wall.right


def wall_skin(wall, holes, bottom, top, style, *, depth=0):
    cuts = {bottom, top, *(cut for hole in holes for cut in hole.cuts() if bottom < cut < top)}
    if style.batch == LIME.batch:
        cuts.update(mix(bottom, top, index / 5) for index in range(1, 5))
    cuts = sorted(cuts)
    for low, high in zip(cuts, cuts[1:]):
        for left_lo, right_lo, left_hi, right_hi in solid_intervals(wall, holes, low, high):
            count = max(1, ceil(max(right_lo - left_lo, right_hi - left_hi) / 1.10)) if style.batch == LIME.batch else 1
            for index in range(count):
                near, far = index / count, (index + 1) / count
                points = [(mix(left_lo, right_lo, near), low), (mix(left_lo, right_lo, far), low),
                          (mix(left_hi, right_hi, far), high), (mix(left_hi, right_hi, near), high)]
                if depth > 0:
                    points.reverse()
                wall.panel(points, style, depth)


def rocky_block(wall, bottom_left, bottom_right, top_left, top_right, bottom, top, style,
                *, rise=None, depth=0):
    width = min(bottom_right - bottom_left, top_right - top_left)
    height = top - bottom
    if width < .041 or height < .041:
        return
    edge = min(width, height) * RNG.uniform(.12, .23)
    corners = [(bottom_left + edge, bottom), (bottom_right - edge, bottom),
               (mix(bottom_right, top_right, .17), bottom + edge),
               (mix(bottom_right, top_right, .83), top - edge),
               (top_right - edge, top), (top_left + edge, top),
               (mix(bottom_left, top_left, .8), top - edge),
               (mix(bottom_left, top_left, .2), bottom + edge)]
    center_u = sum(point[0] for point in corners) / len(corners)
    center_z = sum(point[1] for point in corners) / len(corners)
    out = RNG.uniform(.043, .106) if rise is None else rise
    bends = [RNG.uniform(-.015, .015) for _ in corners]
    points = [wall.point(length, height + bend, depth + .013)
              for (length, height), bend in zip(corners, bends)]
    inset = RNG.uniform(.71, .90)
    points += [wall.point(mix(center_u, length, inset), mix(center_z, height + bend, inset),
                          depth - out * RNG.uniform(.68, 1.14))
               for (length, height), bend in zip(corners, bends)]
    points.append(wall.point(center_u + width * RNG.uniform(-.09, .09), center_z, depth - out * 1.06))
    faces = [(index, (index + 1) % 8, (index + 1) % 8 + 8, index + 8) for index in range(8)]
    faces += [(8 + index, 8 + (index + 1) % 8, 16) for index in range(8)]
    shading = [style.shaded(amount) for amount in (.65, .75, .79, .83, .96, .95, .77, .75)]
    shading += [style.shaded(RNG.uniform(.88, 1.06)) for _ in range(8)]
    crop_u, crop_v = RNG.uniform(0, .32), RNG.uniform(0, .33)
    coords = [(crop_u + .62 * (length - min(bottom_left, top_left)) /
               (max(bottom_right, top_right) - min(bottom_left, top_left)),
               crop_v + .61 * (height - bottom) / (top - bottom)) for length, height in corners]
    coords += [(mix(crop_u + .31, uv[0], inset), mix(crop_v + .30, uv[1], inset)) for uv in coords]
    coords.append((crop_u + .31, crop_v + .30))
    shape(points, faces, shading, uvs=[[coords[index] for index in polygon] for polygon in faces])


def masonry(wall, holes, bottom, top, *, scale=1.0, depth=0):
    cuts = {bottom, top, *(cut for hole in holes for cut in hole.cuts()
                           if bottom < cut < top and (not hole.arch or cut <= hole.top - hole.arch or cut == hole.top))}
    current = bottom
    while current < top - .10:
        current += RNG.uniform(.245, .405) * scale
        if current < top - .13 and all(abs(current - cut) > .12 for cut in cuts):
            cuts.add(current)
    cuts = sorted(cuts)
    for low, high in zip(cuts, cuts[1:]):
        for left_lo, right_lo, left_hi, right_hi in solid_intervals(wall, holes, low, high):
            span = min(right_lo - left_lo, right_hi - left_hi)
            if span < .035:
                continue
            count = max(1, round(span / RNG.uniform(.62, .87) / scale))
            widths = [RNG.uniform(.44, 1.39) for _ in range(count)]
            near = 0
            for width in widths:
                far = near + width / sum(widths)
                margin = min(.019 / span, (far - near) * .14)
                style = finish("stone", RNG.choice(SANDSTONE)).shaded(RNG.uniform(.72, 1.04))
                shift = RNG.uniform(-.016, .016)
                rocky_block(
                    wall, mix(left_lo, right_lo, near + margin), mix(left_lo, right_lo, far - margin),
                    mix(left_hi, right_hi, near + margin), mix(left_hi, right_hi, far - margin),
                    low + .018 + shift, high - .012 + shift, style, depth=depth,
                )
                near = far


def reveal(wall, hole, depth):
    outline = hole.outline()
    for index, (length, zval) in enumerate(outline):
        following = outline[(index + 1) % len(outline)]
        shade = .98 if index == 0 else (.64 if index > 1 else .79)
        style = finish("stone", "a0937f").shaded(shade)
        face([wall.point(length, zval, -.018), wall.point(*following, -.018),
              wall.point(*following, depth), wall.point(length, zval, depth)], style)


def arch_stones(wall, hole, depth, height):
    center, spring = hole.center, hole.top - hole.arch
    width = hole.width * .5
    for index in range(11):
        angle_lo = pi * (index + .037) / 11
        angle_hi = pi * (index + .96) / 11
        outward = height * RNG.uniform(.87, 1.10) * (1.16 if index == 5 else 1)
        outline = [(center + (width + extra) * cos(angle), spring + (hole.arch + extra) * sin(angle))
                   for extra, angle in ((0, angle_lo), (outward, angle_lo), (outward, angle_hi), (0, angle_hi))]
        surface = finish("stone", RNG.choice(SANDSTONE))
        wall.panel(outline, surface, depth - RNG.uniform(.005, .035))
        for edge_index, point in enumerate(outline):
            following = outline[(edge_index + 1) % len(outline)]
            face([wall.point(*following, depth), wall.point(*point, depth),
                  wall.point(*point, .015), wall.point(*following, .015)], surface.shaded(.79))


def cutout_decor(wall, hole, *, shutters=False, cafe=False, shutter_colors=GREEN):
    rebate = min(.425, .355 if cafe else .43)
    reveal(wall, hole, rebate + .10)
    left, right = hole.center - hole.width * .5, hole.center + hole.width * .5
    if hole.arch:
        arch_stones(wall, hole, -.080, .177)
        for side in (-1, 1):
            for index in range(5):
                bottom = mix(hole.bottom, hole.top - hole.arch, index / 5)
                top = mix(hole.bottom, hole.top - hole.arch, (index + 1) / 5)
                length = hole.center + side * (hole.width * .5 + .097)
                style = finish("stone", RNG.choice(SANDSTONE))
                rocky_block(wall, length - .093, length + .092, length - .09, length + .10,
                            bottom + .008, top - .008, style, rise=.125, depth=-.015)
    else:
        for side in (-1, 1):
            for index in range(4):
                length = hole.center + side * (hole.width * .5 + .077)
                bottom = mix(hole.bottom, hole.top, index / 4)
                top = mix(hole.bottom, hole.top, (index + 1) / 4)
                style = finish("stone", RNG.choice(SANDSTONE)).shaded(.97)
                rocky_block(wall, length - .084, length + .069, length - .072, length + .083,
                            bottom + .01, top - .01, style, rise=.067, depth=-.01)
        wall.block(hole.center, hole.top + .073, -.014, hole.width + .42, .146, .16,
                   finish("stone", "bda98b"), bevel=.033)
    if hole.bottom > .65:
        wall.block(hole.center, hole.bottom - .063, -.021, hole.width + .38, .123, .41,
                   finish("stone", "c5b696"), bevel=.037)
        wall.block(hole.center, hole.bottom - .14, -.018, hole.width + .22, .045, .23,
                   finish("stone", "877862"), bevel=.018)
    jamb = finish("timber", "614938") if cafe else FRAME
    outline = hole.outline()
    for index, point in enumerate(outline):
        following = outline[(index + 1) % len(outline)]
        wall.rail(point, following, .086, .099, jamb, depth=rebate)
    glass_outline = [(mix(hole.center, length, .97), mix((hole.bottom + hole.top) / 2, height, .972))
                     for length, height in outline]
    wall.panel(glass_outline, GLASS, rebate + .04)
    split_height = hole.top - (hole.arch if hole.arch else (hole.top - hole.bottom) * .31)
    wall.rail((left, split_height), (right, split_height), .059, .069, jamb, depth=rebate - .014)
    cols = 4 if cafe else 2
    for index in range(1, cols):
        length = mix(left, right, index / cols)
        if hole.arch:
            rel = (length - hole.center) / (hole.width * .5)
            top = hole.top - hole.arch + hole.arch * sqrt(max(0, 1 - rel * rel))
        else:
            top = hole.top
        width = .070 if index == cols // 2 else .034
        wall.rail((length, hole.bottom), (length, top), width, .052, jamb, depth=rebate - .026)
    if cafe:
        center = mix(hole.bottom, split_height, .48)
        wall.rail((left, center), (right, center), .033, .051, jamb, depth=rebate - .022)
    if shutters:
        shutter_pair(wall, hole, shutter_colors)


def shutter_pair(wall, hole, palette):
    height = hole.top - hole.bottom
    for side in (-1, 1):
        hinge = hole.center + side * (hole.width * .5 + .16)
        span = hole.width * RNG.uniform(.40, .47)
        hinge_depth = -.112
        lean = side * RNG.uniform(.16, .4)
        length = hinge + side * span * .5
        shutter = finish("paint", RNG.choice(palette))
        area = Wall(wall.point(hinge, 0, hinge_depth)[:2],
                    (wall.along[0] * cos(lean) - wall.along[1] * sin(lean),
                     wall.along[1] * cos(lean) + wall.along[0] * sin(lean)), -span, span)
        area.block(side * span * .5, hole.bottom + height * .5, .014, span, height, .045, shutter.shaded(.46))
        for border in (side * .035, side * (span - .035)):
            area.block(border, hole.bottom + height * .5, -.011, .068, height + .024, .07, shutter)
        for rel_height in (.04, height * .55, height - .018):
            area.block(side * span * .5, hole.bottom + rel_height, -.019, span - .10, .085, .07,
                       shutter.shaded(1.09))
        for index in range(13):
            zval = hole.bottom + .106 + index / 13 * (height - .18)
            area.block(side * span * .5, zval, -.034, span - .105, .041, .044,
                       shutter.shaded(RNG.uniform(.81, 1.15)), bevel=.004)
        for zval in (hole.bottom + .17, hole.top - .15):
            area.block(side * .072, zval, -.067, .17, .032, .023, finish("metal", IRON), bevel=.004)
        wall.block(length + side * .20, hole.bottom + .12, -.07, .065, .032, .10, finish("metal", IRON))


def facade():
    cafe = [Opening(-3.93, 1.93, 1.11, 2.83, .23),
            Opening(-1.45, 1.75, 1.11, 2.83, .23),
            Opening(1.06, 1.75, .49, 2.96, .42),
            Opening(3.84, 2.08, 1.08, 2.83, .23)]
    front_rooms = [Opening(center, width, bottom, top) for center, width, bottom, top in (
        (-4.00, 1.00, 3.98, 5.20), (-1.66, .92, 4.02, 5.24),
        (1.47, 1.02, 3.99, 5.22), (4.30, 1.05, 3.95, 5.23),
    )]
    walls = (
        (FRONT, cafe, front_rooms),
        (EAST, [Opening(-1.77, 1.40, 1.14, 2.64, .18), Opening(1.40, .91, 1.16, 2.49)],
         [Opening(-.94, 1.01, 3.95, 5.16), Opening(1.49, .92, 3.95, 5.16)]),
        (WEST, [Opening(1.59, 1.17, 1.30, 2.55), Opening(-1.55, .87, 1.42, 2.55)],
         [Opening(.72, .98, 3.98, 5.21), Opening(-1.74, .89, 4.04, 5.23)]),
        (BACK, [Opening(-3.50, .86, 1.08, 2.48), Opening(3.70, 1.04, .49, 2.68, .16)],
         [Opening(-3.78, .94, 3.96, 5.18), Opening(.40, .93, 3.96, 5.18),
          Opening(3.77, .90, 3.96, 5.18)]),
    )
    for wall, lower, upper in walls:
        wall_skin(wall, lower, .44, 3.34, MORTAR)
        wall_skin(wall, lower, .44, 3.34, finish("interior", "655244"), depth=.49)
        masonry(wall, lower, .44, 3.34)
        wall_skin(wall, upper, 3.34, 5.72, LIME)
        for hole in lower:
            cutout_decor(wall, hole, cafe=wall is FRONT)
        for hole in upper:
            cutout_decor(wall, hole, shutters=True)
            room(wall, hole, warm=wall is FRONT and hole.center != -1.66)
        for index in range(8):
            for side in (-1, 1):
                length = wall.left if side < 0 else wall.right
                stride = RNG.uniform(.24, .43) if index % 2 else RNG.uniform(.39, .60)
                start = length + .026 if side < 0 else length - stride - .026
                bottom = 3.34 + index * .296
                rocky_block(wall, start, start + stride, start, start + stride * .9,
                            bottom + .012, bottom + .261, finish("stone", RNG.choice(SANDSTONE)),
                            rise=RNG.uniform(.028, .061))
        weather_lime(wall, upper)
    for wall in (WEST, EAST):
        center = -.22 if wall is WEST else .22
        wall.panel([(wall.left, 5.72), (wall.right, 5.72), (center, 7.09)], LIME.shaded(.84))
        attic_vent(wall, center, 6.13, .26)
    wall = Wall((0, -3.53), (1, 0), .93, 5.58)
    wall.panel([(.93, 5.62), (5.58, 5.62), (3.25, 6.94)], LIME.shaded(.96))
    attic_vent(wall, 3.25, 6.08, .273)
    for hole in cafe:
        if hole.bottom < .50:
            entrance(FRONT, hole)


def weather_lime(wall, holes, bottom=3.34, top=5.72):
    for index in range(15):
        center = RNG.uniform(wall.left + .42, wall.right - .42)
        height = RNG.choice([RNG.uniform(bottom + .22, bottom + .39), RNG.uniform(top - .35, top - .18)])
        span = RNG.uniform(.16, .42)
        if any(abs(center - hole.center) < hole.width / 2 + .25 and hole.bottom < height < hole.top for hole in holes):
            continue
        if index % 3 == 0:
            for pebble in range(RNG.randint(2, 5)):
                length = center + (pebble % 3 - 1) * .17
                zval = height + (pebble // 3) * .10
                style = finish("stone", RNG.choice(SANDSTONE)).shaded(.9)
                rocky_block(wall, length - .083, length + .08, length - .07, length + .07,
                            zval - .044, zval + .039, style, rise=.007, depth=-.002)
        else:
            points = [(center, height), (center + span * .21, height - .085),
                      (center + span * .09, height - .141), (center + span * .51, height - .216)]
            for first, second in zip(points, points[1:]):
                wall.panel([first, (first[0] + .009, first[1]),
                            (second[0] + .005, second[1]), second],
                           finish("stain", "9b8f7c"), -.005)


def attic_vent(wall, center, height, radius):
    finish_stone = finish("stone", "b09b81")
    for index in range(12):
        low, high = tau * (index + .027) / 12, tau * (index + .973) / 12
        outline = [(center + cos(angle) * span, height + sin(angle) * span)
                   for span, angle in ((radius, low), (radius + .094, low), (radius + .094, high), (radius, high))]
        wall.panel(outline, finish_stone.shaded(RNG.uniform(.8, 1.12)), -.091)
    wall.panel([(center + radius * cos(tau * index / 24), height + radius * sin(tau * index / 24))
                for index in range(24)], finish("interior", "372f25"), -.009)
    for index in range(-3, 4):
        zval = index * radius / 4
        width = 2 * sqrt(radius * radius - zval * zval) - .028
        wall.block(center, height + zval, -.032, width, .032, .068, FRAME, bevel=.007)


def entrance(wall, hole):
    shift = hole.bottom - .49
    for side in (-1, 1):
        center = hole.center + side * hole.width * .25
        wall.block(center, .81 + shift, .29, hole.width * .47, .62, .087, finish("paint", "555948"))
        wall.block(center, .82 + shift, .234, hole.width * .38, .42, .075, finish("paint", "69715d"))
        wall.block(center, 1.132 + shift, .225, hole.width * .46, .091, .081, FRAME)
        handle = center - side * min(.31, hole.width * .197)
        wall.block(handle, 1.17 + shift, .19, .051, .145, .045, finish("brass", BRASS))
        wall.block(handle - side * .045, 1.19 + shift, .151, .10, .032, .04, finish("brass", "c39761"))
    wall.block(hole.center, .505 + shift, .10, hole.width + .15, .046, .53,
               finish("stone", "b6a181"), bevel=.023)


def tiles(point, across_min, across_max, slope_run, *, clips=None, spacing=.278, lap=.299,
          palette=CLAY):
    plank = finish("clay", "72503b")
    clips = clips or (lambda run: [(across_min, across_max)])
    for index in range(28):
        upper, lower = slope_run * index / 28, slope_run * (index + 1) / 28
        for (start_a, stop_a), (start_b, stop_b) in zip(clips(upper), clips(lower)):
            if max(stop_a - start_a, stop_b - start_b) < .003:
                continue
            vertices = [point(start_a, upper, -.029), point(stop_a, upper, -.029),
                        point(stop_b, lower, -.029), point(start_b, lower, -.029)]
            reverse = ((Vector(vertices[1]) - Vector(vertices[0])).cross(
                Vector(vertices[3]) - Vector(vertices[0])).z < 0)
            face(vertices[::-1] if reverse else vertices, plank)
    rows = ceil(slope_run / lap)
    row_size = slope_run / rows
    for row in range(rows):
        start = row * row_size
        stop = min(slope_run, start + row_size + .074)
        offsets = [start, mix(start, stop, .51), stop]
        region_layers = [clips(run) for run in offsets]
        current = across_min - (row % 2) * spacing * .37
        while current < across_max:
            width = spacing * RNG.uniform(.965, 1.045)
            next_tile = current + width
            side_margin = min(.006, width * .025)
            for region in range(len(region_layers[0])):
                intervals = [(max(current + side_margin, interval[region][0]),
                              min(next_tile, interval[region][1])) for interval in region_layers]
                if max(end - near for near, end in intervals) < .027:
                    continue
                valid = [(max(across_min, min(across_max, near)),
                          max(across_min, min(across_max, max(near + .002, end)))) for near, end in intervals]
                if min(far - near for near, far in valid) < .00001:
                    continue
                weather = RNG.uniform(.79, 1.14)
                tile = finish("clay", RNG.choice(palette)).shaded(weather)
                points = []
                profile = ((0, .019), (.15, .060), (.31, .066), (.50, .043), (.75, .015), (1, .021))
                for layer, ((near, far), run) in enumerate(zip(valid, offsets)):
                    for ratio, raise_by in profile:
                        points.append(point(mix(near, far, ratio), run,
                                            raise_by * RNG.uniform(.93, 1.07) + (.008 if layer else 0)))
                parts = len(profile)
                faces = [(course * parts + index, course * parts + index + 1,
                          (course + 1) * parts + index + 1, (course + 1) * parts + index)
                         for course in (0, 1) for index in range(parts - 1)]
                normal = (Vector(points[1]) - Vector(points[0])).cross(Vector(points[parts]) - Vector(points[0]))
                if normal.z < 0:
                    faces = [polygon[::-1] for polygon in faces]
                coords = [(ratio * .90 + .04, layer * .43 + .052)
                          for layer in range(3) for ratio, _ in profile]
                shape(points, faces, tile, uvs=[[coords[index] for index in polygon] for polygon in faces], smooth=True)
                lip = points[-parts:]
                for left, right in zip(lip, lip[1:]):
                    lip_points = [left, right, (right[0], right[1], right[2] - .033),
                                  (left[0], left[1], left[2] - .033)]
                    outward = Vector(point(0, .01, 0)) - Vector(point(0, 0, 0))
                    normal = (Vector(right) - Vector(left)).cross(Vector(lip_points[-1]) - Vector(left))
                    face(lip_points if normal.dot(outward) > 0 else lip_points[::-1], tile.shaded(.74))
            current = next_tile


def cap_tiles(start, end, radius=.136, *, palette=CLAY):
    start, end = Vector(start), Vector(end)
    axis = (end - start).normalized()
    cross = Vector((0, 0, 1)).cross(axis).normalized()
    up = axis.cross(cross)
    count = ceil((end - start).length / .365)
    for index in range(count):
        left, right = start.lerp(end, index / count), start.lerp(end, (index + 1.08) / count)
        clay = finish("clay", RNG.choice(palette)).shaded(RNG.uniform(.86, 1.12))
        roll = RNG.uniform(.95, 1.06)
        points = [endpoint + radius * (cos(step * pi / 7) * cross +
                                       sin(step * pi / 7) * up) * roll * taper
                  for endpoint, taper in ((left, .88), (right, 1.0)) for step in range(8)]
        shape(points, [(index, index + 1, index + 9, index + 8) for index in range(7)], clay, smooth=True)
        face(points[:8][::-1], clay.shaded(.65))
        face(points[8:], clay.shaded(.76))


def gutter(start, end, radius=.080):
    first, last = Vector(start), Vector(end)
    axis = (last - first).normalized()
    across = Vector((0, 0, 1)).cross(axis).normalized()
    up = axis.cross(across).normalized()
    lead = finish("metal", "5e6254")
    for side in (-1, 1):
        girth = radius + side * .012
        for index in range(7):
            low, high = pi + pi * index / 7, pi + pi * (index + 1) / 7
            points = [center + girth * (cos(angle) * across + sin(angle) * up)
                      for center, angle in ((first, low), (first, high), (last, high), (last, low))]
            face(points if side > 0 else points[::-1], lead if side > 0 else lead.shaded(.54))
        for index in range(2):
            trim = across * (girth * (index * 2 - 1))
            cylinder(first + trim, last + trim, .021, lead.shaded(1.11), sides=7)
    for index in range(10):
        pos = first.lerp(last, (index + .5) / 10)
        box(pos - up * (radius + .005), (.039, radius * 2.1, .044),
            finish("metal", IRON), bevel=.006)


def pipe(points):
    copper = finish("metal", "5b6256")
    for first, second in zip(points, points[1:]):
        cylinder(first, second, .063, copper, sides=10)
    lowest, highest = points[-2], points[-3]
    for amount in (.20, .58, .91):
        anchor = Vector(lowest).lerp(Vector(highest), amount)
        cylinder(anchor - Vector((0, 0, .035)), anchor + Vector((0, 0, .035)),
                 .078, finish("metal", "737565"), sides=10)


def roof():
    ridge_y, ridge_z, front_run, back_run = .22, 7.19, 4.08, 3.72
    left, right = -6.13, 6.13
    gable_x, gable_z, gable_front = 3.25, 6.96, -4.02
    front_pitch, back_pitch, cross_pitch = .380, .415, .55
    fascia = finish("timber", "684a35")
    edge = finish("timber", "8a6647")

    def main_front(across, run, raise_by):
        return (across, ridge_y - run, ridge_z - front_pitch * run + raise_by)

    def main_back(across, run, raise_by):
        return (across, ridge_y + run, ridge_z - back_pitch * run + raise_by)

    def valleys(run):
        half = max(0.0, (gable_z - (ridge_z - front_pitch * run)) / cross_pitch)
        return [(left, gable_x - half), (gable_x + half, right)]

    tiles(main_front, left, right, front_run, clips=valleys)
    tiles(main_back, left, right, back_run)
    cap_tiles((left - .018, ridge_y, ridge_z + .051), (right + .019, ridge_y, ridge_z + .051))
    for slope, length in ((main_front, front_run), (main_back, back_run)):
        across_limits = valleys(length) if slope is main_front else [(left, right)]
        for first, last in across_limits:
            beam(slope(first, length - .047, -.093), slope(last, length - .047, -.093), .195, .146, fascia)
            gutter(slope(first + .035, length + .055, -.031), slope(last - .035, length + .055, -.046))
        for index in range(26):
            across = mix(left + .12, right - .12, index / 25)
            if any(near < across < far for near, far in across_limits):
                beam(slope(across, length - .49, -.142), slope(across, length - .026, -.173),
                     .112, .102, TIMBER)
        for across in (left + .04, right - .04):
            beam(slope(across, 0, -.095), slope(across, length + .016, -.098), .19, .11, fascia)
            for offset in (.073, .186):
                beam(slope(across, .04, -offset), slope(across, length, -offset), .042, .124, edge)
    for side in (-1, 1):
        def cross(across, run, raise_by):
            return (gable_x + side * run, across, gable_z - cross_pitch * run + raise_by)

        def cross_clip(run):
            end = ridge_y - (ridge_z - gable_z + cross_pitch * run) / front_pitch
            return [(gable_front, min(-.33, end - .006))]

        tiles(cross, gable_front, -.36, 2.44, clips=cross_clip)
        beam(cross(gable_front + .018, 0, -.103), cross(gable_front + .018, 2.44, -.100),
             .17, .11, fascia)
        beam(cross(gable_front - .033, 0, -.064), cross(gable_front - .033, 2.44, -.052),
             .041, .086, edge)
        valley_first = cross(cross_clip(0)[0][1], 0, .022)
        valley_end = cross(cross_clip(2.24)[0][1], 2.24, .020)
        beam(valley_first, valley_end, .086, .035, finish("metal", "675c50"), bevel=.006)
    cap_tiles((gable_x, gable_front - .020, gable_z + .047), (gable_x, -.389, gable_z + .047))
    for pos_x, direction in ((-5.55, -1), (5.67, 1)):
        pipe([(pos_x, -3.91, 5.66), (pos_x, -3.92, 5.46),
              (pos_x, -3.65, 5.25), (pos_x, -3.65, .66), (pos_x + direction * .095, -3.72, .56)])
    for pos_x in (-5.57, 5.57):
        pipe([(pos_x, 3.99, 5.62), (pos_x, 4.00, 5.45),
              (pos_x, 3.65, 5.18), (pos_x, 3.65, .55), (pos_x, 3.76, .49)])
    chimney(4.99, 1.65, 6.35)
    chimney(-2.74, .96, 6.73, small=True)


def chimney(pos_x, pos_y, bottom, *, small=False):
    width, depth, height = (.49, .47, .93) if small else (.78, .69, 1.57)
    brick = finish("stone", "a08b72")
    box((pos_x, pos_y, bottom + height / 2), (width, depth, height), MORTAR, bevel=.019)
    for index in range(ceil(height / .154)):
        level = bottom + (index + .5) * .151
        for side in (-1, 1):
            box((pos_x, pos_y + side * depth * .5, level), (width + .035, .058, .123),
                brick.shaded(RNG.uniform(.78, 1.12)), bevel=.026)
            offset = (index % 2 - .50) * .09
            for across in (-1, 1):
                box((pos_x + across * width * .5, pos_y + offset + side * depth * .23, level),
                    (.055, depth * .46, .124), brick.shaded(RNG.uniform(.73, 1.10)), bevel=.017)
    box((pos_x, pos_y, bottom + height + .03), (width + .18, depth + .18, .12),
        finish("stone", "857864"), bevel=.033)
    for shift_x in ([0] if small else [-.21, .21]):
        cylinder((pos_x + shift_x, pos_y, bottom + height + .07),
                 (pos_x + shift_x, pos_y, bottom + height + .29), .128, finish("clay", "a36c52"), sides=12)
        cylinder((pos_x + shift_x, pos_y, bottom + height + .25),
                 (pos_x + shift_x, pos_y, bottom + height + .31), .156, finish("clay", "9a6451"), sides=12)
        cylinder((pos_x + shift_x, pos_y, bottom + height + .309),
                 (pos_x + shift_x, pos_y, bottom + height + .313), .097, finish("stain", "3b342e"), sides=12)


POSTS = (-5.36, -2.76, -.53, 2.68, 5.37)
TERRACE_WIDTH = 11.64
TERRACE_HEIGHT = .485


def paving(xmin, xmax, ymin, ymax, height):
    row = 0
    pos_y = ymin
    while pos_y < ymax - .052:
        next_y = min(ymax, pos_y + RNG.uniform(.32, .53))
        pos_x = xmin
        first = True
        while pos_x < xmax - .064:
            span = RNG.uniform(.39, .78) * (.45 if first and row % 2 else 1)
            next_x = min(xmax, pos_x + span)
            if xmax - next_x < .065:
                next_x = xmax
            margin = RNG.uniform(.008, .018)
            width, depth = next_x - pos_x, next_y - pos_y
            if width > .052 and depth > .052:
                center_x, center_y = (pos_x + next_x) * .5, (pos_y + next_y) * .5
                stone = finish("stone", RNG.choice(SANDSTONE)).shaded(RNG.uniform(.81, 1.14))
                box((center_x, center_y, height - .012 + RNG.uniform(-.006, .006)),
                    (width - margin, depth - margin, .039), stone, bevel=.041)
            pos_x = next_x
            first = False
        pos_y = next_y
        row += 1


def raised_entry():
    base = finish("stone", "8e7e6b")
    box((0, .03, .226), (11.72, 6.94, .452), MORTAR, bevel=.045)
    box((0, -4.31, .229), (TERRACE_WIDTH, 1.72, .458), MORTAR, bevel=.035)
    ledge = Wall((0, -5.17), (1, 0), -TERRACE_WIDTH / 2, TERRACE_WIDTH / 2)
    masonry(ledge, [], .033, .426, scale=.89)
    for wall in (EAST, WEST, BACK):
        masonry(wall, [], .022, .44, scale=1.18)
    for index in range(17):
        pos_x = mix(-5.48, 5.48, index / 16)
        box((pos_x, -5.12, .462), (.664, .29, .100), base.shaded(RNG.uniform(.95, 1.15)), bevel=.048)
    paving(-5.80, 5.80, -5.01, -3.44, TERRACE_HEIGHT)
    for step, (front, height) in enumerate(((-6, .139), (-5.72, .265), (-5.443, .383))):
        back = -5.14
        recessed = front + .021
        riser_top = height - .025
        box((1.04, (recessed + back) / 2, riser_top / 2), (3.005, back - recessed, riser_top),
            base.shaded(RNG.uniform(.90, 1.08)), bevel=.022)
        next_front = front + .303
        for stone_index in range(4):
            pos_x = 1.04 + (stone_index - 1.5) * .756
            finish_stone = finish("stone", RNG.choice(SANDSTONE)).shaded(.90)
            box((pos_x, (front + next_front) / 2, height - .013), (.748, next_front - front, .045),
                finish_stone, bevel=.029)
    for center in (-.66, 2.76):
        for tier in range(2):
            box((center, -5.24, .12 + tier * .205), (.34, .40, .229),
                finish("stone", RNG.choice(SANDSTONE)), bevel=.051)
        box((center, -5.24, .452), (.42, .45, .101), finish("stone", "a39881"), bevel=.056)


def veranda():
    fascia = finish("timber", "79573e")
    rail = finish("timber", "77553d")
    porch_front = -5.235

    def slope(across, run, raise_by):
        return (across, -3.37 - run, 3.654 - run * .376 + raise_by)

    tiles(slope, -5.88, 5.85, 1.92, spacing=.272, lap=.289)
    beam((-5.83, -5.22, 2.835), (5.82, -5.22, 2.835), .218, .169, fascia)
    beam((-5.80, -5.23, 2.952), (5.80, -5.23, 2.952), .095, .222, rail)
    beam((-5.74, -3.46, 3.499), (5.73, -3.46, 3.499), .213, .191, TIMBER)
    gutter((-5.83, -5.36, 2.928), (5.82, -5.36, 2.904), .067)
    pipe([(5.62, -5.36, 2.9), (5.60, -5.36, 2.738), (5.43, -5.13, 2.60),
          (5.43, -5.13, .675), (5.47, -5.20, .52)])
    for index in range(30):
        pos_x = mix(-5.77, 5.77, index / 29)
        beam((pos_x, -3.43, 3.51), (pos_x, -5.34, 2.903), .095, .093, rail)
    for post in POSTS:
        box((post, -4.94, .615), (.41, .40, .273), finish("stone", "9f927a"), bevel=.048)
        box((post, -4.94, .771), (.315, .317, .087), finish("stone", "aaa08a"), bevel=.026)
        box((post, -4.94, 1.798), (.207, .235, 2.043),
            finish("timber", RNG.choice(WALNUT)), bevel=.037)
        box((post, -4.94, 2.739), (.286, .31, .124), fascia, bevel=.023)
        beam((post, -4.94, 2.25), (post, -4.12, 3.23), .137, .139, rail)
        for side in (-1, 1):
            if post + side * .49 > 5.78 or post + side * .49 < -5.80:
                continue
            path = [(post, -5.03, 2.281), (post + side * .14, -5.04, 2.465),
                    (post + side * .27, -5.09, 2.602), (post + side * .57, -5.16, 2.75)]
            for first, second in zip(path, path[1:]):
                beam(first, second, .119, .128, rail, bevel=.025)
        for height in (.935, 2.66):
            cylinder((post, -5.058, height), (post, -5.086, height), .027, finish("metal", IRON), sides=8)
    for left, right in ((-5.48, -2.84), (-2.70, -.72), (2.83, 5.22)):
        beam((left, -4.93, 1.283), (right, -4.93, 1.283), .092, .122, rail)
        beam((left, -4.93, .746), (right, -4.93, .746), .058, .089, TIMBER)
        for index in range(ceil((right - left) / .20)):
            pos_x = left + .1 + index * .184
            if pos_x < right - .04:
                beam((pos_x, -4.93, .762), (pos_x, -4.93, 1.245), .047, .046, rail, bevel=.008)
    awning(-5.77, -.68, porch_front)


def awning(left, right, attach_y):
    stripe_count = 29
    reaches = .74
    linen = ("dbceb1", "739189", "dbceb1", "527c73")
    for stripe in range(stripe_count):
        style = finish("linen", linen[stripe % len(linen)]).shaded(RNG.uniform(.91, 1.05))
        width = (right - left) / stripe_count
        near = left + stripe * width
        points = []
        for run in (0, .32, .71, 1.0):
            for across in (0, .5, 1):
                sag = .040 * sin(across * pi) * sin(run * pi)
                pos_y = attach_y - reaches * run
                points.append((near + across * width, pos_y, 2.887 - run * .302 - sag))
        faces = [(layer * 3 + column, (layer + 1) * 3 + column,
                  (layer + 1) * 3 + column + 1, layer * 3 + column + 1)
                 for layer in range(3) for column in range(2)]
        shape(points, faces, style, smooth=True)
        valance_top = points[-3:]
        bottom = [(point[0], point[1] - (.015 if index == 1 else 0),
                   point[2] - .134 - (.052 if index == 1 else 0)) for index, point in enumerate(valance_top)]
        for segment in range(2):
            face([bottom[segment], bottom[segment + 1], valance_top[segment + 1], valance_top[segment]], style)
        chain(bottom, .009, finish("cloth", "c8b99f"))
    for pos_x in (left + .052, (left + right) / 2, right - .052):
        beam((pos_x, -5.17, 2.468), (pos_x, -5.93, 2.571), .034, .031, finish("metal", IRON), bevel=.005)


def curtain(wall, center, height, span, *, style, depth, side=1):
    points = []
    for row in range(6):
        drop = row / 5
        intermediate = 1 - .44 * sin(pi * drop)
        for column in range(13):
            across = column / 12
            billow = cos(across * pi * 8 + .52 * drop) * .041 * (1 - .32 * drop)
            length = center + side * across * span * intermediate
            points.append(wall.point(length, height - drop * 1.19 + billow * drop,
                                     depth - billow + .047 * drop))
    faces = [(row * 13 + column, (row + 1) * 13 + column,
              (row + 1) * 13 + column + 1, row * 13 + column + 1)
             for row in range(5) for column in range(12)]
    shape(points, faces if side == 1 else [polygon[::-1] for polygon in faces], style, smooth=True)


def lamp_shade(center, lower_radius, height):
    pos_x, pos_y, pos_z = center
    brass = finish("brass", "9f7950")
    cylinder(center, (pos_x, pos_y, pos_z + height), lower_radius, ROOM_GLOW,
             top_radius=lower_radius * .65, sides=9)
    for offset, radius in ((.005, lower_radius + .008), (height - .007, lower_radius * .69)):
        cylinder((pos_x, pos_y, pos_z + offset - .01), (pos_x, pos_y, pos_z + offset),
                 radius, brass, sides=12)


def room(wall, hole, *, warm):
    center, width = hole.center, hole.width
    backdrop = finish("interior", "b09275" if warm else "6b6256")
    interior_wood = finish("timber", "865e43")
    floor = hole.bottom - .014
    end = 1.49 if warm else 1.12
    wall.block(center, (floor + hole.top) / 2, end, width + .34, hole.top - floor + .10, .105, backdrop)
    for sign in (-1, 1):
        wall.block(center + sign * (width / 2 + .035), (floor + hole.top) / 2, .90, .10,
                   hole.top - floor + .115, 1.12, backdrop.shaded(.79))
    wall.block(center, floor, .94, width + .21, .058, 1.13, interior_wood)
    wall.block(center, hole.top + .043, .91, width + .206, .065, 1.12, backdrop.shaded(.65))
    side = -1 if RNG.random() > .38 else 1
    curtain_color = finish("linen", "d1ad83" if warm else "7b7c70")
    curtain(wall, center + side * (width * .46), hole.top - .007, width * .32,
            style=curtain_color, depth=.576, side=-side)
    start = wall.point(center - width * .50, hole.top - .016, .58)
    end_rod = wall.point(center + width * .50, hole.top - .016, .58)
    cylinder(start, end_rod, .019, interior_wood)
    if warm:
        wall.block(center + side * .10, floor + .244, 1.24, width * .84, .494, .32, interior_wood)
        wall.block(center + side * .10, floor + .498, 1.207, width * .93, .062, .388, TIMBER)
        pos_x, pos_y, _ = wall.point(center - side * .19, 0, 1.24)
        cylinder((pos_x, pos_y, floor + .514), (pos_x, pos_y, floor + .77),
                 .030, finish("brass", BRASS), sides=10)
        lamp_shade((pos_x, pos_y, floor + .723), .132, .179)
        wall.block(center + side * .25, floor + .942, 1.423, .23, .276, .032, interior_wood)
        wall.block(center + side * .25, floor + .942, 1.40, .186, .232, .018,
                   finish("paper", "beb799"))


def lathe(pos_x, pos_y, bottom, profile, style, *, sides=12, inner=None):
    points = [(pos_x + cos(tau * index / sides) * radius,
               pos_y + sin(tau * index / sides) * radius, bottom + height)
              for radius, height in profile for index in range(sides)]
    faces = []
    for ring in range(len(profile) - 1):
        for index in range(sides):
            neighbor = (index + 1) % sides
            faces.append((ring * sides + index, ring * sides + neighbor,
                          (ring + 1) * sides + neighbor, (ring + 1) * sides + index))
    shape(points, faces, style, smooth=True)
    if inner is not None:
        position, material = inner
        first, last = profile[position]
        face([(pos_x + cos(tau * index / sides) * first, pos_y + sin(tau * index / sides) * first,
               bottom + last) for index in range(sides)], material)


def crockery(pos_x, pos_y, bottom, scale=1.0, *, bottle=False):
    if bottle:
        tint = RNG.choice(("50684f", "6c6943", "677b67", "8e7251", "604738", "a9a180"))
        profile = ((.063, 0), (.074, .028), (.071, .179), (.030, .226), (.027, .286),
                   (.033, .288), (.033, .306), (.017, .307))
    else:
        tint = RNG.choice(("d9cfb7", "9d9e88", "d0c2a6", "70877c", "b39176"))
        profile = ((.040, 0), (.053, .02), (.062, .074), (.069, .093),
                   (.059, .094), (.046, .018))
    lathe(pos_x, pos_y, bottom, [(radius * scale, height * scale) for radius, height in profile],
          finish("ceramic", tint), sides=9, inner=(len(profile) - 1, finish("interior", tint).shaded(.58)))


def table(pos_x, pos_y, *, zbase=.508, radius=.37, stool=False, metal=False):
    walnut = finish("timber", "a47756")
    iron = finish("metal", "4a4840") if metal else TIMBER
    height = .55 if stool else .77
    cylinder((pos_x, pos_y, zbase + height - .057), (pos_x, pos_y, zbase + height),
             radius, walnut, sides=14)
    if metal:
        cylinder((pos_x, pos_y, zbase + .05), (pos_x, pos_y, zbase + height - .052), .047, iron, sides=8)
        for index in range(3):
            angle = tau * index / 3 + .34
            beam((pos_x, pos_y, zbase + .12),
                 (pos_x + .23 * cos(angle), pos_y + .23 * sin(angle), zbase + .042), .033, .047, iron)
    else:
        for index in range(3):
            angle = tau * index / 3 + .3
            beam((pos_x + radius * .74 * cos(angle), pos_y + radius * .74 * sin(angle), zbase),
                 (pos_x + radius * .55 * cos(angle), pos_y + radius * .55 * sin(angle),
                  zbase + height - .04), .039, .043, iron)
    if not stool:
        for lateral in [-.12, .12]:
            crockery(pos_x + lateral, pos_y - .12, zbase + height, .71)
        crockery(pos_x, pos_y + .12, zbase + height, .73, bottle=True)


def cafe_room():
    floor = .465
    wall_style = finish("interior", "b8a087")
    timber = finish("timber", "aa8363")
    box((0, -1.58, floor - .037), (10.69, 3.12, .072), TIMBER)
    for index in range(23):
        pos_x = (index - 11) * .451
        box((pos_x, -1.57, floor), (.432, 3.08, .028),
            timber.shaded(RNG.uniform(.66, 1.10)), bevel=.008)
    for side in (-1, 1):
        box((side * 5.35, -1.58, 1.80), (.15, 3.11, 2.69), wall_style.shaded(.76))
    box((0, -.075, 1.81), (10.73, .118, 2.70), wall_style)
    box((0, -.157, .715), (10.69, .07, .52), finish("timber", "86573a"))
    box((0, -.18, .982), (10.72, .075, .09), timber, bevel=.017)
    box((0, -1.57, 3.147), (10.80, 3.18, .09), finish("interior", "7a6352"))
    for index in range(11):
        pos_x = index - 5
        beam((pos_x, -3.08, 3.075), (pos_x, -.09, 3.075), .12, .114, TIMBER)
    for center in [-3.81, -1.77, 3.88]:
        beam((center, -2.0, 3.08), (center, -2.0, 2.65), .018, .018, finish("metal", IRON), bevel=.004)
        lamp_shade((center, -2.0, 2.51), .218, .152)
    box((-3.19, -1.35, .934), (3.27, .74, .918), finish("timber", "98684b"), bevel=.029)
    box((-3.19, -1.35, 1.408), (3.46, .88, .089), finish("stone", "bbaa91"), bevel=.045)
    for index in range(11):
        pos_x = -4.65 + .292 * index
        box((pos_x, -1.735, .922), (.261, .069, .768), finish("timber", RNG.choice(WALNUT)), bevel=.018)
        box((pos_x, -1.777, .923), (.185, .027, .66), timber.shaded(RNG.uniform(.64, .91)), bevel=.021)
    for index in range(11):
        crockery(-4.59 + index * .25, -1.23 + RNG.uniform(-.10, .10), 1.462, RNG.uniform(.78, 1.13),
                 bottle=index in (1, 8, 10))
    for shelf_height in (1.46, 1.83, 2.23):
        box((-3.22, -.43, shelf_height), (3.57, .52, .079), TIMBER, bevel=.022)
        for index in range(22):
            if RNG.random() < .70:
                crockery(-4.89 + .156 * index, -.54 + RNG.uniform(-.10, .10), shelf_height + .046,
                         RNG.uniform(.60, 1.25), bottle=RNG.random() > .42)
    for pos_x in (-4.10, -2.23):
        table(pos_x, -2.35, zbase=floor + .018, radius=.179, stool=True)
    for pos_x, pos_y in ((-.9, -2.59), (3.775, -2.75), (2.77, -1.25), (4.62, -1.24)):
        table(pos_x, pos_y, zbase=floor, radius=.365)
        for shift in (-.59, .59):
            table(pos_x + shift, pos_y + .16, zbase=floor, radius=.155, stool=True)
    for pos_x in (2.9, 4.35):
        box((pos_x, -.153, 2.13), (.73, .066, .68), TIMBER, bevel=.026)
        box((pos_x, -.195, 2.13), (.622, .036, .564), finish("paper", "b5a17e"))
        for index in range(6):
            box((pos_x, -.22, 1.94 + index * .073), (.38 + RNG.uniform(-.09, .08), .007, .011),
                finish("paint", "494737"))
    for side in (EAST, WEST, BACK):
        shade = finish("interior", "64574b")
        for center in ((-1.5, 1.45) if side is not BACK else (-3.5, 3.70)):
            side.block(center, 1.65, .82, 1.60, 2.53, .09, shade)


def leaf(at, toward, span, breadth, scale_color):
    base = Vector(at)
    extent = Vector(toward).normalized() * span
    axis = extent.cross(Vector((0, 0, 1))).normalized() * breadth
    crease = Vector((0, 0, breadth * .31))
    points = [base, base + extent * .40 + axis, base + extent,
              base + extent * .53 - axis * .86, base + extent * .46 + crease]
    style = finish("leaf", scale_color)
    shape(points, [(0, 1, 4), (1, 2, 4), (2, 3, 4), (3, 0, 4)], style, smooth=True)


def flower(center, size, color_hex):
    point = Vector(center)
    style = finish("petal", color_hex)
    rotation = RNG.uniform(0, tau)
    for petal_index in range(4):
        angle = rotation + tau * petal_index / 4
        root = point + Vector((0, 0, -.006))
        points = [root]
        for offset, radius, lift in ((-.45, .60, .13), (-.39, .97, .30), (.33, 1.04, .17), (.46, .60, .22)):
            points.append(point + Vector((cos(angle + offset) * size * radius,
                                          sin(angle + offset) * size * radius, lift * size)))
        face(points, style.shaded(RNG.uniform(.86, 1.18)))
    face([point + Vector((size * .20 * cos(tau * index / 5), size * .20 * sin(tau * index / 5), .008))
          for index in range(5)], finish("petal", "d4bf88"))


LEAVES = ("586b43", "677a4c", "75814e", "435b42", "7a8b5e", "4a6748", "65794f")
HYDRANGEA = ("a78093", "b397ac", "c1a4bb", "b499ad", "a28da4", "8d788f", "d2b8c0")
SALMON = ("bc6951", "d9836f", "cd8771", "cb765b", "d8a587", "af6a56")
CREAM = ("c2b58b", "d0c79a", "bda87a", "ded0ab", "afa373")


def plant(pos_x, pos_y, bottom, size, *, blooms=HYDRANGEA, spike=False):
    stalk = finish("leaf", "687049")
    for spray in range(12 if not spike else 16):
        angle = RNG.uniform(0, tau)
        reach = size * RNG.uniform(.19, .56)
        height = size * RNG.uniform(.26, .73)
        stem = [(pos_x, pos_y, bottom), (pos_x + cos(angle) * reach * .48,
                 pos_y + sin(angle) * reach * .48, bottom + height * .55),
                (pos_x + cos(angle) * reach, pos_y + sin(angle) * reach, bottom + height)]
        chain(stem, .008 if not spike else .005, stalk)
        for index in range(7 if spike else 6):
            factor = .29 + index * .095
            root = Vector(stem[0]).lerp(Vector(stem[-1]), factor)
            turn = angle + (-1 if index % 2 else 1) * RNG.uniform(.54, 1.39)
            leaf_span = size * RNG.uniform(.115, .216)
            leaf(root, (cos(turn), sin(turn), RNG.uniform(.06, .62)), leaf_span,
                 leaf_span * (.13 if spike else RNG.uniform(.29, .45)), RNG.choice(LEAVES))
        if blooms and spray % 3 != 1:
            center = Vector(stem[-1])
            for little in range(RNG.randint(6, 12) if not spike else 4):
                turn = RNG.uniform(0, tau)
                spread = size * RNG.uniform(0, .128)
                offset = Vector((cos(turn) * spread, sin(turn) * spread,
                                 (size * .112 - spread * .45) * RNG.uniform(.28, 1.10)))
                flower(center + offset, size * RNG.uniform(.035, .064), RNG.choice(blooms))


def pot(pos_x, pos_y, bottom, radius, height, *, decor=HYDRANGEA, glaze="a07660", spike=False):
    profile = ((.63, .015), (.66, .082), (.69, .12), (.79, .3), (.94, .82),
               (1.01, .85), (1.015, .99), (.99, 1), (.88, 1.0), (.874, .91), (.85, .86))
    lathe(pos_x, pos_y, bottom, [(radius * width, height * vertical) for width, vertical in profile],
          finish("clay" if glaze != "6f8276" else "ceramic", glaze),
          sides=18, inner=(len(profile) - 1, finish("earth", "615343")))
    plant(pos_x, pos_y, bottom + height * .86, radius * 2.98, blooms=decor, spike=spike)


def window_box(center):
    box((center, -3.686, 1.006), (1.53, .358, .237), finish("timber", "835d43"), bevel=.021)
    box((center, -3.69, 1.122), (1.558, .404, .05), finish("timber", "9d7555"), bevel=.018)
    box((center, -3.69, 1.148), (1.449, .30, .021), finish("earth", "51463b"))
    for shift in (-.45, 0, .45):
        plant(center + shift, -3.718, 1.154, .48, blooms=SALMON if shift != 0 else CREAM)
    for shift in (-.55, .55):
        beam((center + shift, -3.503, .792), (center + shift, -3.81, .929), .051, .049,
             finish("metal", IRON), bevel=.007)


def vine(pos_x, pos_y, height):
    wood = finish("timber", "655447")
    trunk = [(pos_x + .081 * sin(index * 1.07), pos_y + .045 * cos(index * .8),
              .61 + height * index / 17) for index in range(18)]
    chain(trunk, .016, wood)
    for index, anchor in enumerate(trunk[2:]):
        for spray in range(3):
            angle = RNG.uniform(0, tau)
            spread = RNG.uniform(.118, .335)
            end = Vector(anchor) + Vector((spread * cos(angle), spread * sin(angle), RNG.uniform(.08, .24)))
            cylinder(anchor, end, .0048, wood, sides=5)
            for leaf_index in range(5):
                turn = angle + (-1 if leaf_index % 2 else 1) * RNG.uniform(.56, 1.29)
                leaf(Vector(anchor).lerp(end, .38 + leaf_index * .15), (cos(turn), sin(turn), .43),
                     RNG.uniform(.084, .154), RNG.uniform(.033, .055), RNG.choice(LEAVES))
            if spray == 0 and index % 4 == 0:
                for _ in range(3):
                    flower(end + Vector((RNG.uniform(-.048, .048), RNG.uniform(-.048, .048), .025)),
                           .045, RNG.choice(CREAM))


FIXTURES = {}


def lantern(name, pos_x, pos_y, pos_z, *, mount_y=None):
    iron = finish("metal", "4c4a3e")
    brass = finish("brass", "987953")
    cylinder((pos_x, pos_y, pos_z - .21), (pos_x, pos_y, pos_z - .157), .147, iron, sides=6)
    cylinder((pos_x, pos_y, pos_z + .151), (pos_x, pos_y, pos_z + .259), .171, iron, top_radius=.064, sides=6)
    cylinder((pos_x, pos_y, pos_z -.14), (pos_x, pos_y, pos_z + .121), .042, FLAME, sides=10)
    cylinder((pos_x, pos_y, pos_z + .25), (pos_x, pos_y, pos_z + .30), .039, brass, sides=8)
    for index in range(6):
        length = cos(tau * index / 6 + .13)
        depth = sin(tau * index / 6 + .13)
        next_length = cos(tau * (index + 1) / 6 + .13)
        next_depth = sin(tau * (index + 1) / 6 + .13)
        bottom = (pos_x + length * .130, pos_y + depth * .130, pos_z - .165)
        next_bottom = (pos_x + next_length * .130, pos_y + next_depth * .130, pos_z - .165)
        top = (pos_x + length * .151, pos_y + depth * .151, pos_z + .152)
        next_top = (pos_x + next_length * .151, pos_y + next_depth * .151, pos_z + .152)
        cylinder(bottom, top, .011, iron, sides=6)
        face([bottom, next_bottom, next_top, top], GLASS)
    if pos_y < -4.5 and mount_y is None:
        beam((pos_x, pos_y, pos_z + .30), (pos_x, pos_y, pos_z + .53), .033, .035, iron)
    else:
        mount_y = -3.56 if mount_y is None else mount_y
        cylinder((pos_x, mount_y, pos_z + .23), (pos_x, mount_y - .08, pos_z + .23), .081, iron, sides=9)
        chain([(pos_x, mount_y - .07, pos_z + .26), (pos_x, pos_y, pos_z + .45),
               (pos_x, pos_y - .053, pos_z + .41), (pos_x, pos_y, pos_z + .287)], .026, iron)
    FIXTURES[name] = (pos_x, pos_y, pos_z)


def sign_letters(text, center, size, style, *, tilt=pi / 2, serif=True):
    curve = bpy.data.curves.new("Sign Lettering", "FONT")
    curve.body = text
    curve.align_x = "CENTER"
    curve.align_y = "CENTER"
    curve.size = size
    curve.resolution_u = 4
    curve.space_character = 1.12
    font = Path(os.environ.get("WINDIR", "C:/Windows")) / "Fonts" / ("georgiab.ttf" if serif else "arial.ttf")
    if font.is_file():
        curve.font = bpy.data.fonts.load(str(font), check_existing=True)
    obj = bpy.data.objects.new("Sign Lettering", curve)
    bpy.context.collection.objects.link(obj)
    obj.location = center
    obj.rotation_euler.x = tilt
    bpy.context.view_layer.update()
    evaluating = obj.evaluated_get(bpy.context.evaluated_depsgraph_get())
    mesh = evaluating.to_mesh()
    points = [evaluating.matrix_world @ vertex.co for vertex in mesh.vertices]
    faces = [tuple(polygon.vertices) for polygon in mesh.polygons]
    shape(points, faces, style)
    evaluating.to_mesh_clear()
    bpy.data.objects.remove(obj, do_unlink=True)
    bpy.data.curves.remove(curve)


def menu_board(pos_x, pos_y):
    wood = finish("timber", "916e52")
    board = finish("paint", "48524a")
    normal = Vector((0, -.986, .165))
    raised = Vector((0, .165, .986))
    axis = (Vector((1, 0, 0)), -normal, raised)
    box((pos_x, pos_y, .841), (.52, .072, .631), wood, basis=axis, bevel=.014)
    box((pos_x, pos_y - .042, .855), (.453, .013, .542), board, basis=axis, bevel=.009)
    for side in (-1, 1):
        length = pos_x + side * .237
        beam((length, pos_y - .088, .51), (length, pos_y + .041, 1.166), .043, .047, wood)
        beam((length, pos_y + .233, .515), (length, pos_y + .036, 1.16), .040, .041, wood)
    accent = finish("paper", "ddd0aa")
    sign_letters("CAFÉ", (pos_x, pos_y - .067, 1.006), .134, accent, tilt=1.409)
    for index in range(5):
        height = .908 - index * .048
        box((pos_x + RNG.uniform(-.024, .024), pos_y - .084 + .165 * (height - .841), height),
            (RNG.uniform(.13, .285), .006, .009), accent.shaded(RNG.uniform(.62, .94)), basis=axis)


def dress_veranda():
    for name, pos_x, pos_y, pos_z in (
        ("FX_Lantern_Porch_Left", -3.42, -4.91, 2.406),
        ("FX_Lantern_Porch_Right", 3.73, -4.98, 2.414),
        ("FX_Lantern_Door_Left", -.19, -3.79, 2.426),
        ("FX_Lantern_Door_Right", 2.37, -3.81, 2.428),
    ):
        lantern(name, pos_x, pos_y, pos_z)
    FIXTURES["FX_Cafe_Interior_Left"] = (-2.86, -2.28, 2.45)
    FIXTURES["FX_Cafe_Interior_Right"] = (3.81, -2.14, 2.56)
    sign_wood = finish("timber", "79543e")
    cream = finish("paper", "e6d2a4")
    box((1.055, -5.378, 2.657), (2.45, .089, .495), sign_wood, bevel=.060)
    box((1.055, -5.43, 2.657), (2.34, .028, .417), finish("paint", "4c675d"), bevel=.057)
    box((1.055, -5.448, 2.657), (2.274, .011, .353), finish("paint", "405b51"), bevel=.051)
    for pos_x in (.22, 1.89):
        chain([(pos_x, -5.35, 2.87), (pos_x, -5.37, 2.927)], .019, finish("metal", IRON))
        cylinder((pos_x, -5.452, 2.643), (pos_x, -5.47, 2.643), .020, finish("brass", BRASS))
    sign_letters("CAPE INN", (1.055, -5.461, 2.688), .266, cream)
    sign_letters("COASTAL  CAFÉ", (1.055, -5.462, 2.524), .094, cream, serif=False)
    window_box(-3.93)
    window_box(3.84)
    for pos_x, pos_y, radius, height, blooms, glaze in (
        (-5.34, -4.37, .267, .351, CREAM, "a07660"),
        (-4.84, -5.35, .224, .286, SALMON, "a67759"),
        (-5.27, -5.39, .293, .360, HYDRANGEA, "af836d"),
        (-.71, -4.66, .215, .291, HYDRANGEA, "6f8276"),
        (-.72, -5.34, .287, .308, HYDRANGEA, "af836d"),
        (2.90, -5.31, .304, .316, HYDRANGEA, "a8836e"),
        (3.44, -5.25, .226, .302, SALMON, "a67759"),
        (4.89, -4.64, .239, .384, CREAM, "6f8276"),
        (5.37, -5.28, .353, .384, HYDRANGEA, "a77958"),
    ):
        bottom = .49 if pos_y > -5.22 else 0.0
        pot(pos_x, pos_y, bottom, radius, height, decor=blooms, glaze=glaze, spike=blooms == CREAM)
    vine(5.48, -4.97, 2.29)
    menu_board(-.363, -4.595)
    table(-2.11, -4.19, radius=.285, metal=True)
    table(-1.64, -4.27, radius=.139, stool=True, metal=True)
    table(4.68, -4.10, radius=.287, metal=True)
    table(4.23, -4.26, radius=.139, stool=True, metal=True)
    box((-4.82, -3.887, .959), (.69, .318, .078), TIMBER, bevel=.025)
    for side in (-1, 1):
        beam((-4.82 + side * .27, -3.99, .517), (-4.82 + side * .27, -3.88, .931),
             .062, .067, TIMBER)


def hillside_cottage():
    front = Wall((0, -2.44), (1, 0), -3.22, 3.22)
    east = Wall((3.22, 0), (0, 1), -2.44, 2.44)
    west = Wall((-3.22, 0), (0, -1), -2.44, 2.44)
    back = Wall((0, 2.44), (-1, 0), -3.22, 3.22)
    entry = Opening(-1.94, 1.13, .281, 2.50, .28)
    walls = (
        (front, [entry, Opening(1.06, 1.46, .97, 2.40), Opening(1.64, .94, 3.07, 4.16)]),
        (back, [Opening(-.98, 1.02, .99, 2.35), Opening(.79, .86, 2.97, 4.08)]),
        (west, [Opening(.60, .90, 1.19, 2.31), Opening(-.80, .83, 2.99, 4.08)]),
        (east, [Opening(-.46, 1.05, 1.03, 2.52), Opening(.58, .89, 2.98, 4.12)]),
    )
    ochre = Finish("Cape_Limewash", "", color("d8b685"))
    blue = ("566b71", "5c747b", "667780", "56696b")
    sepia_clay = ("966549", "a16d4f", "9e6b47", "b07b56", "95684f", "aa7352")
    box((0, 0, .18), (6.44, 4.88, .36), MORTAR, bevel=.025)
    for wall, holes in walls:
        masonry(wall, holes, .025, .91, scale=.89)
        wall_skin(wall, holes, .36, .91, MORTAR)
        wall_skin(wall, holes, .91, 4.62, ochre)
        for hole in holes:
            cutout_decor(wall, hole, shutters=not hole.arch, cafe=hole is entry, shutter_colors=blue)
            room(wall, hole, warm=(wall is front and not hole.arch))
        for edge in (wall.left, wall.right):
            for index in range(11):
                span = RNG.uniform(.21, .32) if index % 2 else RNG.uniform(.36, .46)
                begin = edge + .019 if edge == wall.left else edge - span - .018
                bottom = .91 + index * .324
                rocky_block(wall, begin, begin + span, begin - .014, begin + span * .92,
                            bottom, bottom + .306, finish("stone", RNG.choice(SANDSTONE)), rise=.048)
        weather_lime(wall, holes, bottom=.91, top=4.62)
    for wall in (west, east):
        center = -.18 if wall is west else .18
        wall.panel([(wall.left, 4.62), (wall.right, 4.62), (center, 5.86)], ochre)
        attic_vent(wall, center, 5.11, .207)

    for side, length, pitch in ((-1, 2.94, .478), (1, 2.58, .543)):
        def slope(across, run, raise_by):
            return (across, .18 + side * run, 5.88 - pitch * run + raise_by)

        tiles(slope, -3.52, 3.52, length, spacing=.302, lap=.335, palette=sepia_clay)
        gutter(slope(-3.51, length + .035, -.023), slope(3.51, length + .035, -.042), .058)
        for edge in (-3.5, 3.5):
            beam(slope(edge, 0, -.067), slope(edge, length, -.068), .152, .128, TIMBER)
        for index in range(15):
            across = mix(-3.50, 3.50, index / 14)
            beam(slope(across, length - .38, -.130), slope(across, length - .015, -.143),
                 .086, .079, TIMBER)
    cap_tiles((-3.54, .18, 5.928), (3.53, .18, 5.928), .12, palette=sepia_clay)
    chimney(-2.24, .70, 5.29, small=True)
    pipe([(3.07, -2.85, 4.48), (3.047, -2.85, 4.29), (3.047, -2.58, 4.105),
          (3.047, -2.58, .242), (3.06, -2.68, .133)])
    entrance(front, entry)
    stoop = finish("stone", "a4977f")
    box((-1.92, -2.79, .1375), (1.96, .70, .275), MORTAR, bevel=.043)
    paving(-2.88, -.96, -3.14, -2.44, .284)
    box((-1.92, -3.244, .070), (1.98, .356, .140), stoop, bevel=.036)

    def lean_to(across, run, raise_by):
        return (across, -2.405 - run, 2.96 - .38 * run + raise_by)

    tiles(lean_to, -3.21, -.721, 1.015, spacing=.285, lap=.330, palette=sepia_clay)
    beam(lean_to(-3.17, 1.01, -.059), lean_to(-.743, 1.01, -.059), .135, .132, TIMBER)
    for pos_x in (-2.972, -.920):
        beam((pos_x, -2.54, 2.21), (pos_x, -3.33, 2.542), .102, .091, TIMBER)
        beam((pos_x, -2.54, 2.19), (pos_x, -2.54, 2.89), .113, .126, TIMBER)
        beam((pos_x, -2.51, 2.824), (pos_x, -3.38, 2.498), .108, .109, TIMBER)
    box((1.06, -2.64, .883), (.99, .32, .174), finish("timber", "907758"), bevel=.020)
    box((1.06, -2.64, .969), (.93, .27, .025), finish("earth", "61564b"))
    for pos_x in (.76, 1.05, 1.34):
        plant(pos_x, -2.65, .983, .35, blooms=SALMON)
    pot(2.52, -2.91, 0, .28, .345, decor=CREAM, spike=True)
    pot(-.69, -2.81, 0, .191, .306, decor=SALMON, glaze="a57961")
    lantern("FX_Cottage_Stoop", -.922, -2.72, 2.139, mount_y=-2.52)
    FIXTURES["FX_Cottage_Interior"] = (1.10, -1.46, 1.82)


def godot_coordinates(blender_coordinates):
    pos_x, pos_y, pos_z = blender_coordinates
    return [round(pos_x, 4), round(pos_z, 4), round(-pos_y, 4)]


def empty(name, parent=None, location=(0, 0, 0), **metadata):
    result = bpy.data.objects.new(name, None)
    bpy.context.collection.objects.link(result)
    result.parent = parent
    result.location = location
    result.empty_display_size = .16
    for key, value in metadata.items():
        result[key] = value
    return result


def inn_boxes():
    markers = [
        ("COL_Building", (0, 0, 2.86), (11.72, 5.72, 6.96)),
        ("COL_Veranda", (0, -4.33, .238), (11.64, .476, 1.70)),
        ("COL_Step_Low", (1.04, -5.86, .073), (3.02, .146, .28)),
        ("COL_Step_Middle", (1.04, -5.5815, .136), (3.02, .272, .277)),
        ("COL_Step_High", (1.04, -5.2915, .196), (3.02, .392, .303)),
    ]
    markers.extend((f"COL_Post_{index + 1:02}", (pos_x, -4.94, 1.654), (.337, 2.348, .335))
                   for index, pos_x in enumerate(POSTS))
    return markers


def collision_markers(root, markers):
    shapes = []
    for name, center, size in markers:
        empty(name, root, center, marker_type="box_collider", size_xyz_godot=list(size))
        shapes.append({"name": name, "center_xyz": godot_coordinates(center), "size_xyz": list(size)})
    return shapes


def use_patina_as_base_color(path):
    # Blender exports a white COLOR_0 and the multiply input as COLOR_1.
    # glTF viewers multiply baseColorTexture by COLOR_0, so keep the patina
    # in that slot for both Blender and Godot to show the same surface.
    original = path.read_bytes()
    json_length = struct.unpack_from("<I", original, 12)[0]
    data = json.loads(original[20:20 + json_length])
    for mesh in data["meshes"]:
        for primitive in mesh["primitives"]:
            attributes = primitive["attributes"]
            if "COLOR_1" in attributes:
                attributes["COLOR_0"] = attributes.pop("COLOR_1")
    metadata = json.dumps(data, separators=(",", ":")).encode("utf-8")
    metadata += b" " * (-len(metadata) % 4)
    binary_chunk = original[20 + json_length:]
    path.write_bytes(struct.pack("<4sIII4s", b"glTF", 2, 20 + len(metadata) + len(binary_chunk),
                                 len(metadata), b"JSON") + metadata + binary_chunk)


def verify_glb(path, collision, front_edge):
    with path.open("rb") as glb:
        magic, version, length, json_length, kind = struct.unpack("<4sIII4s", glb.read(20))
        if (magic, version, kind, length) != (b"glTF", 2, b"JSON", path.stat().st_size):
            raise RuntimeError(f"Invalid GLB header in {path}")
        data = json.loads(glb.read(json_length))
        buffer_size, buffer_kind = struct.unpack("<I4s", glb.read(8))
        buffer_start = glb.tell()
        if buffer_kind != b"BIN\0" or buffer_start + buffer_size != length:
            raise RuntimeError(f"Invalid GLB binary buffer in {path}")
        for image in data["images"]:
            view = data["bufferViews"][image["bufferView"]]
            offset, size = view.get("byteOffset", 0), view["byteLength"]
            if (image.get("mimeType") != "image/png" or view["buffer"] != 0 or
                    offset < 0 or size < 45 or offset + size > buffer_size):
                raise RuntimeError(f"Expected an embedded PNG for {image['name']}")
            glb.seek(buffer_start + offset)
            head = glb.read(16)
            glb.seek(buffer_start + offset + size - 12)
            tail = glb.read(12)
            if head != b"\x89PNG\r\n\x1a\n\x00\x00\x00\rIHDR" or tail != b"\x00\x00\x00\x00IEND\xaeB`\x82":
                raise RuntimeError(f"Invalid embedded PNG payload for {image['name']}")
    nodes = {node["name"]: node for node in data["nodes"]}
    materials = {material["name"]: material for material in data["materials"]}
    if set(materials) != BATCHES.keys():
        raise RuntimeError(f"Unexpected render materials {list(materials)}")
    if materials["Cape_Glass"].get("alphaMode") != "BLEND":
        raise RuntimeError("Glass transparency was not exported")
    for name in ("Cape_Weathered_Atlas", "Cape_Limewash"):
        if ("baseColorTexture" not in materials[name].get("pbrMetallicRoughness", {}) or
                "normalTexture" not in materials[name]):
            raise RuntimeError(f"Missing color or normal texture in {name}")
    for shape_data in collision:
        node = nodes[shape_data["name"]]
        actual = np.asarray(node["translation"])
        if not np.allclose(actual, shape_data["center_xyz"], atol=.0001):
            raise RuntimeError(f"Unexpected collider transform {node}")
        if not np.allclose(node["extras"]["size_xyz_godot"], shape_data["size_xyz"]):
            raise RuntimeError(f"Unexpected collider size {node}")
    for name, position in FIXTURES.items():
        if not np.allclose(nodes[name]["translation"], godot_coordinates(position), atol=.0001):
            raise RuntimeError(f"Unexpected fixture transform {nodes[name]}")
    positions, triangles = [], 0
    primitives = [primitive for mesh in data["meshes"] for primitive in mesh["primitives"]]
    for primitive in primitives:
        accessor = data["accessors"][primitive["attributes"]["POSITION"]]
        if data["materials"][primitive["material"]]["name"] in {"Cape_Weathered_Atlas", "Cape_Limewash"}:
            color_index = primitive["attributes"].get("COLOR_0")
            if color_index is None or data["accessors"][color_index]["type"] not in {"VEC3", "VEC4"}:
                raise RuntimeError("Missing baked color and patina")
        positions.append((accessor["min"], accessor["max"]))
        triangles += data["accessors"][primitive["indices"]]["count"] // 3
    bounds_min = list(np.min(np.asarray(positions)[:, 0, :], axis=0).round(4))
    bounds_max = list(np.max(np.asarray(positions)[:, 1, :], axis=0).round(4))
    if abs(bounds_min[1]) > .004 or abs(bounds_max[2] - front_edge) > .041:
        raise RuntimeError(f"Asset origin or front edge incorrect {bounds_min} / {bounds_max}")
    if (len(primitives) != len(materials) or len(data.get("images", [])) != 4 or
            "KHR_lights_punctual" in data.get("extensionsUsed", [])):
        raise RuntimeError("Unexpected scenery batches, textures or preview lights")
    return {
        "render_bounds_xyz_m": {"min": bounds_min, "max": bounds_max},
        "render_surfaces": len(primitives),
        "triangles": triangles,
        "embedded_images": len(data["images"]),
        "glb_bytes": length,
        "mesh_nodes": [node["name"] for node in data["nodes"] if "mesh" in node],
    }


def export(root, collision, stem, wall_bounds, front_edge, *, write_manifest=True):
    bpy.ops.object.select_all(action="DESELECT")
    for item in (root, *root.children):
        item.select_set(True)
    bpy.context.view_layer.objects.active = root
    staged = RUNTIME / f"{stem}.glb"
    bpy.ops.export_scene.gltf(
        filepath=str(staged), export_format="GLB", use_selection=True, export_yup=True,
        export_extras=True, export_materials="EXPORT", export_vertex_color="MATERIAL",
        export_image_format="AUTO", export_animations=False, export_cameras=False, export_lights=False,
    )
    use_patina_as_base_color(staged)
    details = verify_glb(staged, collision, front_edge)
    manifest = {
        "asset": staged.name,
        "root": root.name,
        "units": "Godot local XYZ in meters, +Y up, front faces +Z",
        "main_wall_bounds_xyz": {"min": wall_bounds[0], "max": wall_bounds[1]},
        **details,
        "materials": sorted(BATCHES),
        "fixture_markers": [{"name": name, "position_xyz": godot_coordinates(pos)}
                            for name, pos in FIXTURES.items()],
        "box_colliders": collision,
        "collision_note": "Each size is the full BoxShape3D size. The building collider closes the interior for roadside use.",
        "texture_sources": [
            "Poly Haven aerial_rocks_02 color and normal, assets/surfaces/ATTRIBUTION.txt (CC0)",
            "Poly Haven modular_urban_apartments_facade plaster color and normal, assets/scenery/modular_urban_apartments_facade/SOURCE.txt (CC0)",
        ],
    }
    staged.replace(OUTPUT / staged.name)
    if write_manifest:
        pending_manifest = RUNTIME / f"{stem}.json"
        pending_manifest.write_text(json.dumps(manifest, indent=2) + "\n", encoding="utf-8")
        pending_manifest.replace(OUTPUT / pending_manifest.name)
    print(stem, json.dumps(details), flush=True)


def lighting(name, kind, location, energy, tone, target=None, size=1.0):
    data = bpy.data.lights.new(name, kind)
    data.energy = energy
    data.color = tone
    if kind == "AREA":
        data.shape = "DISK"
        data.size = size
    elif kind == "SUN":
        data.angle = size
    else:
        data.shadow_soft_size = size
    obj = bpy.data.objects.new(name, data)
    bpy.context.collection.objects.link(obj)
    obj.location = location
    if target is not None:
        obj.rotation_euler = (Vector(target) - obj.location).to_track_quat("-Z", "Y").to_euler()
    return obj


def preview_setup():
    scene = bpy.context.scene
    bpy.ops.mesh.primitive_plane_add(size=200, location=(0, 0, -.006))
    ground = bpy.context.object
    ground.name = "Preview Ground"
    ground_mat, shader = material("Preview Ground", .96)
    shader.inputs["Base Color"].default_value = (*color("979082"), 1)
    ground.data.materials.append(ground_mat)
    scene.world = bpy.data.worlds.new("Preview Sky")
    scene.world.use_nodes = True
    backdrop = scene.world.node_tree.nodes["Background"]
    backdrop.inputs["Color"].default_value = (.64, .76, .97, 1)
    backdrop.inputs["Strength"].default_value = .42
    sun = lighting("Preview Sun", "SUN", (-5, -7, 11), 2.05, (1, .825, .661), (0, 0, 1), size=.105)
    for name, position in FIXTURES.items():
        if "_Interior_" in name:
            lighting(f"Preview {name}", "AREA", position, 53, (1, .613, .336),
                     (position[0], -.70, 1.45), size=1.26)
        else:
            lighting(f"Preview {name}", "POINT", position, 18.5, (1, .58, .28), size=.121)
    camera_data = bpy.data.cameras.new("Cape Inn Preview")
    camera = bpy.data.objects.new("Cape Inn Preview", camera_data)
    bpy.context.collection.objects.link(camera)
    camera.location = (-10.2, -18.6, 4.28)
    camera.rotation_euler = (Vector((0, -1.05, 3.49)) - camera.location).to_track_quat("-Z", "Y").to_euler()
    camera_data.lens = 42
    scene.camera = camera
    scene.render.engine = "CYCLES"
    scene.cycles.samples = 12
    scene.cycles.use_denoising = True
    scene.cycles.max_bounces = 5
    scene.cycles.transparent_max_bounces = 8
    scene.render.resolution_x, scene.render.resolution_y = 1280, 900
    scene.render.resolution_percentage = 100
    scene.render.threads_mode = "FIXED"
    scene.render.threads = min(8, os.cpu_count() or 4)
    scene.render.image_settings.file_format = "PNG"
    scene.view_settings.view_transform = "AgX"
    scene.render.filepath = str(RUNTIME / "cape_inn_day.png")
    scene.render.use_file_extension = True
    return scene, sun, backdrop


def start_asset(root_name):
    BATCHES.clear()
    FIXTURES.clear()
    bpy.ops.wm.read_factory_settings(use_empty=True)
    bpy.context.preferences.filepaths.save_version = 0
    bpy.context.scene.unit_settings.system = "METRIC"
    materials = make_materials()
    return empty(root_name, units="meters", front_axis_godot="+Z"), materials


def finish_asset(root, materials, boxes, stem, wall_bounds, front_edge, *, write_manifest=True):
    for name, batch in BATCHES.items():
        batch.object(name, materials[name], root)
    for name, position in FIXTURES.items():
        empty(name, root, position, marker_type="warm_fixture")
    for font in list(bpy.data.fonts):
        if Path(font.filepath).suffix.lower() == ".ttf":
            bpy.data.fonts.remove(font)
    collision = collision_markers(root, boxes)
    bpy.context.view_layer.update()
    export(root, collision, stem, wall_bounds, front_edge, write_manifest=write_manifest)


def build_inn(args):
    root, materials = start_asset("CapeInn")
    raised_entry()
    facade()
    roof()
    veranda()
    cafe_room()
    dress_veranda()
    finish_asset(root, materials, inn_boxes(), "cape_inn",
                 ([-5.86, 0.0, -3.48], [5.86, 5.72, 3.48]), 6.0,
                 write_manifest=not args.glb_only)
    if args.glb_only:
        return
    scene, sun, backdrop = preview_setup()
    for pos_x in (-4.11, 1.57, 4.13):
        lighting("Preview Upstairs Room", "POINT", (pos_x, -2.67, 4.64), 12,
                 (1, .63, .38), size=.108)
    bpy.ops.wm.save_as_mainfile(filepath=str(RUNTIME / "cape_inn.blend"), compress=True)
    if args.render:
        bpy.ops.render.render(write_still=True)
    if args.night:
        sun.data.energy = .12
        sun.data.color = (.47, .62, 1)
        backdrop.inputs["Color"].default_value = (.37, .53, 1, 1)
        backdrop.inputs["Strength"].default_value = .18
        for obj in scene.objects:
            if obj.type == "LIGHT" and obj is not sun:
                obj.data.energy *= 2.1
        scene.camera.location = (8.5, -16.2, 3.37)
        scene.camera.rotation_euler = (Vector((0, -1.3, 3.37)) - scene.camera.location).to_track_quat("-Z", "Y").to_euler()
        scene.camera.data.lens = 36
        scene.render.filepath = str(RUNTIME / "cape_inn_dusk.png")
        bpy.ops.render.render(write_still=True)


def build_cottage(args):
    RNG.seed(92631)
    root, materials = start_asset("CapeHillsideCottage")
    hillside_cottage()
    boxes = [
        ("COL_Building", (0, 0, 2.31), (6.44, 4.62, 4.88)),
        ("COL_Stoop", (-1.92, -2.79, .143), (1.96, .286, .70)),
        ("COL_Step", (-1.92, -3.244, .070), (1.98, .140, .356)),
    ]
    finish_asset(root, materials, boxes, "cape_hillside_cottage",
                 ([-3.22, 0.0, -2.44], [3.22, 4.62, 2.44]), 3.48)
    if args.render:
        scene, _, _ = preview_setup()
        scene.camera.location = (-6.85, -11.55, 3.23)
        scene.camera.rotation_euler = (Vector((0, -.49, 2.81)) - scene.camera.location).to_track_quat("-Z", "Y").to_euler()
        scene.camera.data.lens = 39
        scene.render.resolution_x, scene.render.resolution_y = 1100, 900
        scene.render.filepath = str(RUNTIME / "cape_hillside_cottage.png")
        bpy.ops.render.render(write_still=True)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--render", action="store_true")
    parser.add_argument("--night", action="store_true")
    parser.add_argument("--cottage", action="store_true")
    parser.add_argument("--glb-only", action="store_true", help="Refresh only cape_inn.glb")
    args = parser.parse_args(sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else [])
    OUTPUT.mkdir(parents=True, exist_ok=True)
    RUNTIME.mkdir(parents=True, exist_ok=True)
    build_inn(args)
    if args.cottage and not args.glb_only:
        build_cottage(args)


if __name__ == "__main__":
    main()
