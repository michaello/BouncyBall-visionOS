"""Build and render regulation-scale table tennis visual assets in Blender.

Run with Blender, not the system Python:
    blender --background --factory-startup --python create_realistic_table_tennis_test.py -- <output-directory>
"""

from __future__ import annotations

import math
import sys
from pathlib import Path

import bpy
from mathutils import Vector


OUTPUT_DIR = Path(sys.argv[sys.argv.index("--") + 1]) if "--" in sys.argv else Path("/tmp/bouncyball-blender-test")
OUTPUT_DIR.mkdir(parents=True, exist_ok=True)


def clear_scene() -> None:
    bpy.ops.object.select_all(action="SELECT")
    bpy.ops.object.delete(use_global=False)
    for datablocks in (bpy.data.meshes, bpy.data.curves, bpy.data.materials, bpy.data.cameras, bpy.data.lights):
        for datablock in list(datablocks):
            if datablock.users == 0:
                datablocks.remove(datablock)


def make_collection(name: str) -> bpy.types.Collection:
    collection = bpy.data.collections.new(name)
    bpy.context.scene.collection.children.link(collection)
    return collection


def move_to_collection(obj: bpy.types.Object, collection: bpy.types.Collection) -> None:
    for current in list(obj.users_collection):
        current.objects.unlink(obj)
    collection.objects.link(obj)


def principled_material(
    name: str,
    color: tuple[float, float, float, float],
    roughness: float,
    metallic: float = 0.0,
    coat: float = 0.0,
    noise_scale: float | None = None,
    noise_strength: float = 0.0,
) -> bpy.types.Material:
    material = bpy.data.materials.new(name)
    material.use_nodes = True
    nodes = material.node_tree.nodes
    links = material.node_tree.links
    principled = nodes.get("Principled BSDF")
    principled.inputs["Base Color"].default_value = color
    principled.inputs["Metallic"].default_value = metallic
    principled.inputs["Roughness"].default_value = roughness
    if "Coat Weight" in principled.inputs:
        principled.inputs["Coat Weight"].default_value = coat
        principled.inputs["Coat Roughness"].default_value = min(0.55, roughness + 0.08)

    if noise_scale is not None and noise_strength > 0:
        noise = nodes.new("ShaderNodeTexNoise")
        noise.inputs["Scale"].default_value = noise_scale
        noise.inputs["Detail"].default_value = 4.0
        noise.inputs["Roughness"].default_value = 0.68
        bump = nodes.new("ShaderNodeBump")
        bump.inputs["Strength"].default_value = noise_strength
        bump.inputs["Distance"].default_value = 0.08
        links.new(noise.outputs["Fac"], bump.inputs["Height"])
        links.new(bump.outputs["Normal"], principled.inputs["Normal"])
    return material


def add_bevel(obj: bpy.types.Object, width: float, segments: int = 3) -> None:
    modifier = obj.modifiers.new(name="Edge bevel", type="BEVEL")
    modifier.width = width
    modifier.segments = segments
    modifier.limit_method = "ANGLE"


def add_box(
    name: str,
    dimensions: tuple[float, float, float],
    location: tuple[float, float, float],
    material: bpy.types.Material,
    collection: bpy.types.Collection,
    parent: bpy.types.Object | None = None,
    bevel: float = 0.0,
    rotation: tuple[float, float, float] = (0.0, 0.0, 0.0),
) -> bpy.types.Object:
    bpy.ops.mesh.primitive_cube_add(location=location, rotation=rotation)
    obj = bpy.context.object
    obj.name = name
    obj.dimensions = dimensions
    bpy.ops.object.transform_apply(location=False, rotation=False, scale=True)
    if bevel > 0:
        add_bevel(obj, bevel)
    obj.data.materials.append(material)
    obj.parent = parent
    move_to_collection(obj, collection)
    return obj


def add_cylinder(
    name: str,
    radius: float,
    depth: float,
    location: tuple[float, float, float],
    material: bpy.types.Material,
    collection: bpy.types.Collection,
    parent: bpy.types.Object | None = None,
    rotation: tuple[float, float, float] = (0.0, 0.0, 0.0),
    vertices: int = 48,
    bevel: float = 0.0,
) -> bpy.types.Object:
    bpy.ops.mesh.primitive_cylinder_add(vertices=vertices, radius=radius, depth=depth, location=location, rotation=rotation)
    obj = bpy.context.object
    obj.name = name
    if bevel > 0:
        add_bevel(obj, bevel, 2)
    obj.data.materials.append(material)
    obj.parent = parent
    move_to_collection(obj, collection)
    return obj


def add_sphere(
    name: str,
    radius: float,
    location: tuple[float, float, float],
    material: bpy.types.Material,
    collection: bpy.types.Collection,
    parent: bpy.types.Object | None = None,
) -> bpy.types.Object:
    bpy.ops.mesh.primitive_uv_sphere_add(segments=64, ring_count=32, radius=radius, location=location)
    obj = bpy.context.object
    obj.name = name
    obj.data.materials.append(material)
    obj.parent = parent
    move_to_collection(obj, collection)
    for polygon in obj.data.polygons:
        polygon.use_smooth = True
    return obj


def add_beam_between(
    name: str,
    start: tuple[float, float, float],
    end: tuple[float, float, float],
    thickness: float,
    material: bpy.types.Material,
    collection: bpy.types.Collection,
    parent: bpy.types.Object,
) -> bpy.types.Object:
    start_vector = Vector(start)
    end_vector = Vector(end)
    direction = end_vector - start_vector
    obj = add_box(
        name,
        (thickness, thickness, direction.length),
        tuple((start_vector + end_vector) * 0.5),
        material,
        collection,
        parent,
        bevel=thickness * 0.18,
    )
    obj.rotation_mode = "QUATERNION"
    obj.rotation_quaternion = direction.to_track_quat("Z", "Y")
    return obj


def add_cord_between(
    name: str,
    start: tuple[float, float, float],
    end: tuple[float, float, float],
    radius: float,
    material: bpy.types.Material,
    collection: bpy.types.Collection,
    parent: bpy.types.Object,
) -> bpy.types.Object:
    start_vector = Vector(start)
    end_vector = Vector(end)
    direction = end_vector - start_vector
    obj = add_cylinder(
        name,
        radius,
        direction.length,
        tuple((start_vector + end_vector) * 0.5),
        material,
        collection,
        parent,
        vertices=12,
    )
    obj.rotation_mode = "QUATERNION"
    obj.rotation_quaternion = direction.to_track_quat("Z", "Y")
    return obj


def add_prism(
    name: str,
    outline: list[tuple[float, float]],
    depth: float,
    material: bpy.types.Material,
    collection: bpy.types.Collection,
    parent: bpy.types.Object,
    z_offset: float = 0.0,
    bevel: float = 0.0,
) -> bpy.types.Object:
    count = len(outline)
    half_depth = depth * 0.5
    vertices = [(x, y, z_offset - half_depth) for x, y in outline] + [
        (x, y, z_offset + half_depth) for x, y in outline
    ]
    faces: list[tuple[int, ...]] = []
    faces.append(tuple(reversed(range(count))))
    faces.append(tuple(range(count, count * 2)))
    for index in range(count):
        next_index = (index + 1) % count
        faces.append((index, next_index, count + next_index, count + index))
    mesh = bpy.data.meshes.new(f"{name} Mesh")
    mesh.from_pydata(vertices, [], faces)
    mesh.update()
    obj = bpy.data.objects.new(name, mesh)
    collection.objects.link(obj)
    obj.data.materials.append(material)
    obj.parent = parent
    if bevel > 0:
        add_bevel(obj, bevel, 3)
    return obj


def ellipse_outline(center_y: float, radius_x: float, radius_y: float, points: int = 96) -> list[tuple[float, float]]:
    return [
        (
            math.sin(2.0 * math.pi * index / points) * radius_x,
            center_y + math.cos(2.0 * math.pi * index / points) * radius_y,
        )
        for index in range(points)
    ]


def add_lofted_handle_scale(
    name: str,
    sections: list[tuple[float, float, float]],
    core_half_depth: float,
    material: bpy.types.Material,
    collection: bpy.types.Collection,
    parent: bpy.types.Object,
    front: bool,
) -> bpy.types.Object:
    """Create a solid ergonomic handle scale lofted over the blade tang."""
    cross_steps = 16
    row_size = cross_steps + 1
    direction = 1.0 if front else -1.0
    vertices: list[tuple[float, float, float]] = []

    for y, half_width, crown_height in sections:
        for index in range(row_size):
            normalized_x = -1.0 + 2.0 * index / cross_steps
            crown = math.sqrt(max(0.0, 1.0 - normalized_x * normalized_x))
            vertices.append((normalized_x * half_width, y, direction * (core_half_depth + crown_height * crown)))

    base_offset = len(vertices)
    for y, half_width, _ in sections:
        for index in range(row_size):
            normalized_x = -1.0 + 2.0 * index / cross_steps
            vertices.append((normalized_x * half_width, y, direction * core_half_depth))

    def outer(section: int, index: int) -> int:
        return section * row_size + index

    def base(section: int, index: int) -> int:
        return base_offset + section * row_size + index

    faces: list[tuple[int, ...]] = []
    for section in range(len(sections) - 1):
        for index in range(cross_steps):
            faces.append((outer(section, index), outer(section, index + 1), outer(section + 1, index + 1), outer(section + 1, index)))
            faces.append((base(section + 1, index), base(section + 1, index + 1), base(section, index + 1), base(section, index)))
        faces.append((outer(section, 0), outer(section + 1, 0), base(section + 1, 0), base(section, 0)))
        faces.append((outer(section + 1, cross_steps), outer(section, cross_steps), base(section, cross_steps), base(section + 1, cross_steps)))

    for index in range(cross_steps):
        faces.append((outer(0, index + 1), outer(0, index), base(0, index), base(0, index + 1)))
        last = len(sections) - 1
        faces.append((outer(last, index), outer(last, index + 1), base(last, index + 1), base(last, index)))

    # Sections descend along Y, so the crown faces -Z. Mirror the winding
    # with the front grip to avoid exposing the base coplanar with the tang.
    if front:
        faces = [face[::-1] for face in faces]

    mesh = bpy.data.meshes.new(f"{name} Mesh")
    mesh.from_pydata(vertices, [], faces)
    mesh.update()
    obj = bpy.data.objects.new(name, mesh)
    collection.objects.link(obj)
    obj.data.materials.append(material)
    obj.parent = parent
    add_bevel(obj, 0.00055, 2)
    return obj


def add_text(
    name: str,
    body: str,
    location: tuple[float, float, float],
    size: float,
    material: bpy.types.Material,
    collection: bpy.types.Collection,
    parent: bpy.types.Object | None = None,
    rotation: tuple[float, float, float] = (0.0, 0.0, 0.0),
    extrude: float = 0.00025,
) -> bpy.types.Object:
    bpy.ops.object.text_add(location=location, rotation=rotation)
    obj = bpy.context.object
    obj.name = name
    obj.data.body = body
    obj.data.align_x = "CENTER"
    obj.data.align_y = "CENTER"
    obj.data.size = size
    obj.data.extrude = extrude
    obj.data.bevel_depth = extrude * 0.35
    obj.data.materials.append(material)
    obj.parent = parent
    move_to_collection(obj, collection)
    return obj


def create_table(materials: dict[str, bpy.types.Material], collection: bpy.types.Collection) -> bpy.types.Object:
    root = bpy.data.objects.new("AuthoredTable", None)
    collection.objects.link(root)

    table_length = 2.74
    table_width = 1.525
    table_height = 0.760
    top_thickness = 0.025
    surface_z = table_height
    add_box(
        "Tabletop",
        (table_length, table_width, top_thickness),
        (0.0, 0.0, table_height - top_thickness * 0.5),
        materials["tabletop"],
        collection,
        root,
        bevel=0.009,
    )

    # Tournament markings are silk-screened into the finish. Keep the geometry
    # nearly flush so it cannot read as a raised rail in RealityKit.
    line_height = 0.00018
    line_z = surface_z + line_height * 0.5 + 0.00002
    line_width = 0.020
    add_box("Near sideline", (table_length - 0.020, line_width, line_height), (0.0, -table_width * 0.5 + 0.010, line_z), materials["line"], collection, root, bevel=0.0005)
    add_box("Far sideline", (table_length - 0.020, line_width, line_height), (0.0, table_width * 0.5 - 0.010, line_z), materials["line"], collection, root, bevel=0.0005)
    add_box("Left endline", (line_width, table_width - 0.040, line_height), (-table_length * 0.5 + 0.010, 0.0, line_z), materials["line"], collection, root, bevel=0.0005)
    add_box("Right endline", (line_width, table_width - 0.040, line_height), (table_length * 0.5 - 0.010, 0.0, line_z), materials["line"], collection, root, bevel=0.0005)
    add_box("Doubles centerline", (table_length - 0.040, 0.003, line_height), (0.0, 0.0, line_z), materials["line"], collection, root, bevel=0.0004)

    edge_band_z = table_height - top_thickness + 0.004
    add_box("Near ABS edge band", (table_length + 0.006, 0.010, 0.017), (0.0, -table_width * 0.5 - 0.004, edge_band_z), materials["edge_band"], collection, root, bevel=0.0012)
    add_box("Far ABS edge band", (table_length + 0.006, 0.010, 0.017), (0.0, table_width * 0.5 + 0.004, edge_band_z), materials["edge_band"], collection, root, bevel=0.0012)
    add_box("Left ABS edge band", (0.010, table_width + 0.012, 0.017), (-table_length * 0.5 - 0.004, 0.0, edge_band_z), materials["edge_band"], collection, root, bevel=0.0012)
    add_box("Right ABS edge band", (0.010, table_width + 0.012, 0.017), (table_length * 0.5 + 0.004, 0.0, edge_band_z), materials["edge_band"], collection, root, bevel=0.0012)

    apron_height = 0.050
    apron_z = table_height - top_thickness - apron_height * 0.5
    add_box("Near apron", (table_length + 0.018, 0.032, apron_height), (0.0, -table_width * 0.5 - 0.012, apron_z), materials["apron"], collection, root, bevel=0.003)
    add_box("Far apron", (table_length + 0.018, 0.032, apron_height), (0.0, table_width * 0.5 + 0.012, apron_z), materials["apron"], collection, root, bevel=0.003)
    add_box("Left apron", (0.032, table_width + 0.078, apron_height), (-table_length * 0.5 - 0.012, 0.0, apron_z), materials["apron"], collection, root, bevel=0.003)
    add_box("Right apron", (0.032, table_width + 0.078, apron_height), (table_length * 0.5 + 0.012, 0.0, apron_z), materials["apron"], collection, root, bevel=0.003)

    leg_x_positions = (-0.98, 0.98)
    leg_y_positions = (-0.57, 0.57)
    for x in leg_x_positions:
        for y in leg_y_positions:
            add_box(
                f"Leg {x:+.2f} {y:+.2f}",
                (0.055, 0.055, 0.620),
                (x, y, 0.405),
                materials["steel"],
                collection,
                root,
                bevel=0.007,
            )
            for fork_y in (-0.031, 0.031):
                add_box(
                    f"Caster fork {x:+.2f} {y:+.2f} {fork_y:+.3f}",
                    (0.052, 0.010, 0.112),
                    (x, y + fork_y, 0.112),
                    materials["steel"],
                    collection,
                    root,
                    bevel=0.003,
                )
            add_box(
                f"Caster crown {x:+.2f} {y:+.2f}",
                (0.074, 0.082, 0.022),
                (x, y, 0.170),
                materials["steel"],
                collection,
                root,
                bevel=0.004,
            )
            add_cylinder(
                f"Wheel {x:+.2f} {y:+.2f}",
                0.060,
                0.034,
                (x, y, 0.060),
                materials["rubber"],
                collection,
                root,
                rotation=(math.pi * 0.5, 0.0, 0.0),
                bevel=0.004,
            )
            add_cylinder(
                f"Wheel hub {x:+.2f} {y:+.2f}",
                0.021,
                0.039,
                (x, y, 0.060),
                materials["hub"],
                collection,
                root,
                rotation=(math.pi * 0.5, 0.0, 0.0),
                bevel=0.002,
            )
            add_cylinder(
                f"Caster axle {x:+.2f} {y:+.2f}",
                0.010,
                0.086,
                (x, y, 0.060),
                materials["hub"],
                collection,
                root,
                rotation=(math.pi * 0.5, 0.0, 0.0),
                bevel=0.001,
            )
            add_box(
                f"Caster brake {x:+.2f} {y:+.2f}",
                (0.052, 0.036, 0.010),
                (x + 0.036, y, 0.088),
                materials["brake"],
                collection,
                root,
                bevel=0.002,
                rotation=(0.0, math.radians(-18.0), 0.0),
            )

    for x in leg_x_positions:
        add_box(f"Width crossbar {x:+.2f}", (0.048, 1.18, 0.048), (x, 0.0, 0.365), materials["steel"], collection, root, bevel=0.006)
    add_box("Length spine", (2.03, 0.052, 0.052), (0.0, 0.0, 0.350), materials["steel"], collection, root, bevel=0.006)
    add_beam_between("Near left brace", (-0.98, -0.57, 0.67), (-0.15, -0.57, 0.37), 0.046, materials["steel"], collection, root)
    add_beam_between("Near right brace", (0.98, -0.57, 0.67), (0.15, -0.57, 0.37), 0.046, materials["steel"], collection, root)
    add_beam_between("Far left brace", (-0.98, 0.57, 0.67), (-0.15, 0.57, 0.37), 0.046, materials["steel"], collection, root)
    add_beam_between("Far right brace", (0.98, 0.57, 0.67), (0.15, 0.57, 0.37), 0.046, materials["steel"], collection, root)

    for x in (-0.98, 0.98):
        for y in (-0.598, 0.598):
            add_cylinder(
                f"Brace pivot bolt {x:+.2f} {y:+.3f}",
                0.013,
                0.010,
                (x, y, 0.665),
                materials["hub"],
                collection,
                root,
                rotation=(math.pi * 0.5, 0.0, 0.0),
                vertices=6,
                bevel=0.0015,
            )

    net_bottom = surface_z + 0.004
    net_top = surface_z + 0.1525
    net_half_width = table_width * 0.5 + 0.050
    for index in range(47):
        y = -net_half_width + index * (net_half_width * 2.0 / 46.0)
        add_cord_between(f"Net vertical {index:02d}", (0.0, y, net_bottom), (0.0, y, net_top), 0.00115, materials["net"], collection, root)
    for index in range(7):
        z = net_bottom + index * ((net_top - net_bottom) / 6.0)
        add_cord_between(f"Net horizontal {index:02d}", (0.0, -net_half_width, z), (0.0, net_half_width, z), 0.00115, materials["net"], collection, root)
    add_box("Net top tape", (0.008, net_half_width * 2.0 + 0.020, 0.015), (0.0, 0.0, net_top), materials["net_tape"], collection, root, bevel=0.002)

    for y in (-net_half_width - 0.035, net_half_width + 0.035):
        add_cylinder("Net post", 0.0105, 0.215, (0.0, y, surface_z + 0.075), materials["post"], collection, root, bevel=0.0015)
        add_box("Clamp upper jaw", (0.078, 0.040, 0.012), (0.018, y, surface_z - 0.006), materials["post"], collection, root, bevel=0.003)
        add_box("Clamp lower jaw", (0.068, 0.040, 0.012), (0.024, y, surface_z - 0.078), materials["post"], collection, root, bevel=0.003)
        add_box("Clamp spine", (0.012, 0.040, 0.078), (0.056, y, surface_z - 0.042), materials["post"], collection, root, bevel=0.003)
        add_cylinder("Clamp screw", 0.010, 0.055, (0.050, y, surface_z - 0.065), materials["post"], collection, root, bevel=0.002)
        add_cylinder("Clamp knob", 0.021, 0.015, (0.050, y, surface_z - 0.094), materials["rubber"], collection, root, bevel=0.003)
        add_cylinder("Net tension knob", 0.012, 0.034, (0.0, y, surface_z + 0.174), materials["hub"], collection, root, rotation=(math.pi * 0.5, 0.0, 0.0), bevel=0.0015)

    add_text(
        "Table branding",
        "BOUNCYBALL",
        (0.63, -table_width * 0.5 - 0.029, apron_z),
        0.036,
        materials["brand"],
        collection,
        root,
        rotation=(math.pi * 0.5, 0.0, 0.0),
        extrude=0.00005,
    )
    return root


def create_paddle(materials: dict[str, bpy.types.Material], collection: bpy.types.Collection) -> bpy.types.Object:
    root = bpy.data.objects.new("AuthoredPaddle", None)
    collection.objects.link(root)

    blade = ellipse_outline(center_y=0.029, radius_x=0.075, radius_y=0.079)
    rubber = ellipse_outline(center_y=0.0335, radius_x=0.072, radius_y=0.0725)
    handle = [
        (-0.014, -0.044),
        (-0.013, -0.057),
        (-0.0125, -0.095),
        (-0.0145, -0.125),
        (-0.017, -0.150),
        (0.017, -0.150),
        (0.0145, -0.125),
        (0.0125, -0.095),
        (0.013, -0.057),
        (0.014, -0.044),
    ]
    handle_sections = [
        (-0.058, 0.0130, 0.0006),
        (-0.073, 0.0132, 0.0058),
        (-0.095, 0.0125, 0.0072),
        (-0.122, 0.0142, 0.0075),
        (-0.147, 0.0170, 0.0065),
    ]

    ply_layers = [
        ("Center ayous ply", 0.0018, 0.0, "ply_center"),
        ("Front carbon veil", 0.0003, 0.00105, "ply_carbon"),
        ("Back carbon veil", 0.0003, -0.00105, "ply_carbon"),
        ("Front limba ply", 0.0010, 0.00170, "ply_light"),
        ("Back limba ply", 0.0010, -0.00170, "ply_light"),
        ("Front koto ply", 0.0008, 0.00260, "ply_outer"),
        ("Back koto ply", 0.0008, -0.00260, "ply_outer"),
    ]
    for layer_name, depth, offset, material_name in ply_layers:
        add_prism(layer_name, blade, depth, materials[material_name], collection, root, z_offset=offset, bevel=0.00012)
    add_prism("Forehand sponge", rubber, 0.0018, materials["sponge"], collection, root, z_offset=0.0039, bevel=0.00035)
    add_prism("Backhand sponge", rubber, 0.0018, materials["sponge"], collection, root, z_offset=-0.0039, bevel=0.00035)
    add_prism("Red forehand rubber", rubber, 0.0008, materials["red_rubber"], collection, root, z_offset=0.0052, bevel=0.00035)
    add_prism("Black backhand rubber", rubber, 0.0008, materials["black_rubber"], collection, root, z_offset=-0.0052, bevel=0.00035)
    for layer_name, depth, offset, material_name in ply_layers:
        add_prism(f"Tang {layer_name}", handle, depth, materials[material_name], collection, root, z_offset=offset, bevel=0.00010)
    add_lofted_handle_scale("Front ergonomic handle scale", handle_sections, 0.0030, materials["handle_light"], collection, root, front=True)
    add_lofted_handle_scale("Back ergonomic handle scale", handle_sections, 0.0030, materials["handle_dark"], collection, root, front=False)

    add_text("Paddle mark", "BB", (0.0, -0.035, 0.00562), 0.008, materials["rubber_mark"], collection, root, extrude=0.000035)
    add_text(
        "Back paddle mark",
        "BB",
        (0.0, -0.035, -0.00562),
        0.008,
        materials["rubber_mark"],
        collection,
        root,
        rotation=(0.0, math.pi, 0.0),
        extrude=0.00004,
    )
    add_cylinder("Front handle badge", 0.0075, 0.0006, (0.0, -0.132, 0.01035), materials["badge"], collection, root, vertices=48, bevel=0.00025)
    add_cylinder("Back handle badge", 0.0075, 0.0006, (0.0, -0.132, -0.01035), materials["badge"], collection, root, vertices=48, bevel=0.00025)
    add_text("Front handle mark", "B", (0.0, -0.132, 0.01068), 0.0045, materials["badge_ink"], collection, root, extrude=0.00002)
    add_text("Back handle mark", "B", (0.0, -0.132, -0.01068), 0.0045, materials["badge_ink"], collection, root, rotation=(0.0, math.pi, 0.0), extrude=0.00002)
    return root


def select_hierarchy(root: bpy.types.Object) -> None:
    bpy.ops.object.select_all(action="DESELECT")
    root.select_set(True)
    for child in root.children_recursive:
        child.select_set(True)
    bpy.context.view_layer.objects.active = root


def export_usd(root: bpy.types.Object, output_path: Path, root_path: str) -> None:
    select_hierarchy(root)
    bpy.ops.wm.usd_export(
        filepath=str(output_path),
        selected_objects_only=True,
        export_animation=False,
        export_materials=True,
        export_cameras=False,
        export_lights=False,
        export_curves=True,
        export_uvmaps=True,
        export_normals=True,
        evaluation_mode="RENDER",
        convert_orientation=True,
        export_global_forward_selection="NEGATIVE_Z",
        export_global_up_selection="Y",
        convert_scene_units="METERS",
        meters_per_unit=1.0,
        root_prim_path=root_path,
        generate_preview_surface=True,
    )


def duplicate_hierarchy(source: bpy.types.Object, collection: bpy.types.Collection) -> bpy.types.Object:
    duplicate = source.copy()
    duplicate.data = source.data.copy() if source.data else None
    collection.objects.link(duplicate)
    for child in source.children:
        child_duplicate = duplicate_hierarchy(child, collection)
        child_duplicate.parent = duplicate
        child_duplicate.matrix_parent_inverse = child.matrix_parent_inverse.copy()
        child_duplicate.matrix_basis = child.matrix_basis.copy()
    return duplicate


def set_hierarchy_hidden(root: bpy.types.Object, hidden: bool) -> None:
    root.hide_render = hidden
    root.hide_viewport = hidden
    for child in root.children_recursive:
        child.hide_render = hidden
        child.hide_viewport = hidden


def look_at(obj: bpy.types.Object, target: tuple[float, float, float]) -> None:
    direction = Vector(target) - obj.location
    obj.rotation_euler = direction.to_track_quat("-Z", "Y").to_euler()


def configure_render() -> bpy.types.Scene:
    scene = bpy.context.scene
    scene.unit_settings.system = "METRIC"
    scene.unit_settings.length_unit = "METERS"
    scene.render.engine = "CYCLES"
    scene.cycles.samples = 56
    scene.cycles.use_denoising = True
    scene.cycles.preview_samples = 24
    scene.cycles.max_bounces = 7
    scene.cycles.diffuse_bounces = 3
    scene.cycles.glossy_bounces = 3
    scene.cycles.transmission_bounces = 2
    scene.cycles.device = "GPU"
    scene.render.resolution_x = 1200
    scene.render.resolution_y = 900
    scene.render.resolution_percentage = 100
    scene.render.image_settings.file_format = "PNG"
    scene.render.film_transparent = False
    scene.view_settings.look = "AgX - Medium High Contrast"
    scene.view_settings.exposure = -0.85

    bpy.ops.preferences.addon_enable(module="cycles")
    cycles_preferences = bpy.context.preferences.addons["cycles"].preferences
    cycles_preferences.compute_device_type = "METAL"
    cycles_preferences.get_devices()
    for device in cycles_preferences.devices:
        device.use = device.type == "METAL"

    world = bpy.data.worlds.new("Studio World") if not scene.world else scene.world
    scene.world = world
    world.use_nodes = True
    background = world.node_tree.nodes.get("Background")
    background.inputs["Color"].default_value = (0.008, 0.010, 0.013, 1.0)
    background.inputs["Strength"].default_value = 0.18
    return scene


def add_area_light(
    name: str,
    location: tuple[float, float, float],
    energy: float,
    size: float,
    color: tuple[float, float, float],
    target: tuple[float, float, float],
) -> bpy.types.Object:
    light_data = bpy.data.lights.new(name=name, type="AREA")
    light_data.energy = energy
    light_data.shape = "DISK"
    light_data.size = size
    light_data.color = color
    light = bpy.data.objects.new(name, light_data)
    bpy.context.scene.collection.objects.link(light)
    light.location = location
    look_at(light, target)
    return light


def render_view(scene: bpy.types.Scene, camera: bpy.types.Object, path: Path) -> None:
    scene.camera = camera
    scene.render.filepath = str(path)
    bpy.ops.render.render(write_still=True)


def main() -> None:
    clear_scene()
    scene = configure_render()
    asset_collection = make_collection("Game Asset Sources")
    presentation_collection = make_collection("Presentation Set")

    materials = {
        "tabletop": principled_material("Tournament green laminate", (0.010, 0.070, 0.039, 1.0), 0.52, coat=0.12, noise_scale=125.0, noise_strength=0.035),
        "line": principled_material("Silk screened white", (0.78, 0.80, 0.76, 1.0), 0.56),
        "apron": principled_material("Dark green edge rail", (0.010, 0.040, 0.026, 1.0), 0.46, metallic=0.72, coat=0.10),
        "edge_band": principled_material("Protective ABS edge band", (0.010, 0.012, 0.013, 1.0), 0.50, coat=0.08),
        "steel": principled_material("Powder coated steel", (0.075, 0.082, 0.088, 1.0), 0.50, metallic=1.0, noise_scale=80.0, noise_strength=0.025),
        "hub": principled_material("Brushed hub metal", (0.32, 0.35, 0.37, 1.0), 0.24, metallic=0.88),
        "brake": principled_material("Caster brake polymer", (0.28, 0.035, 0.020, 1.0), 0.62),
        "rubber": principled_material("Caster rubber", (0.008, 0.009, 0.010, 1.0), 0.78, noise_scale=48.0, noise_strength=0.12),
        "net": principled_material("Braided net cord", (0.012, 0.014, 0.016, 1.0), 0.72, noise_scale=95.0, noise_strength=0.08),
        "net_tape": principled_material("Cotton net tape", (0.93, 0.92, 0.86, 1.0), 0.84, noise_scale=75.0, noise_strength=0.10),
        "post": principled_material("Anodized net hardware", (0.10, 0.12, 0.13, 1.0), 0.20, metallic=0.86),
        "blade_edge": principled_material("Laminated blade edge", (0.56, 0.31, 0.12, 1.0), 0.54, coat=0.08, noise_scale=38.0, noise_strength=0.10),
        "ply_center": principled_material("Ayous center ply", (0.24, 0.085, 0.018, 1.0), 0.58, noise_scale=30.0, noise_strength=0.055),
        "ply_carbon": principled_material("Carbon composite veil", (0.0005, 0.0008, 0.0012, 1.0), 0.42, coat=0.05),
        "ply_light": principled_material("Limba middle ply", (0.44, 0.18, 0.040, 1.0), 0.54, noise_scale=34.0, noise_strength=0.045),
        "ply_outer": principled_material("Koto outer ply", (0.62, 0.34, 0.095, 1.0), 0.50, coat=0.06, noise_scale=38.0, noise_strength=0.040),
        "sponge": principled_material("Rubber sponge layer", (0.16, 0.018, 0.003, 1.0), 0.78, noise_scale=220.0, noise_strength=0.16),
        "red_rubber": principled_material("Competition red rubber", (0.19, 0.003, 0.004, 1.0), 0.30, coat=0.10, noise_scale=420.0, noise_strength=0.085),
        "black_rubber": principled_material("Competition black rubber", (0.002, 0.002, 0.002, 1.0), 0.35, coat=0.10, noise_scale=420.0, noise_strength=0.085),
        "handle_light": principled_material("Koto handle veneer", (0.34, 0.12, 0.025, 1.0), 0.48, coat=0.12, noise_scale=26.0, noise_strength=0.12),
        "handle_dark": principled_material("Walnut handle veneer", (0.20, 0.065, 0.022, 1.0), 0.52, coat=0.10, noise_scale=26.0, noise_strength=0.12),
        "handle_stripe": principled_material("Handle accent veneer", (0.055, 0.020, 0.008, 1.0), 0.46, coat=0.18),
        "brand": principled_material("Warm white branding", (0.92, 0.77, 0.42, 1.0), 0.36, metallic=0.18),
        "brand_dark": principled_material("Handle dark branding", (0.025, 0.012, 0.006, 1.0), 0.46),
        "rubber_mark": principled_material("Debossed rubber mark", (0.58, 0.58, 0.55, 1.0), 0.52),
        "badge": principled_material("Handle badge metal", (0.52, 0.58, 0.64, 1.0), 0.15, metallic=1.0, coat=0.25),
        "badge_ink": principled_material("Handle badge ink", (0.015, 0.020, 0.024, 1.0), 0.38),
        "ball": principled_material("Three star polymer ball", (0.86, 0.82, 0.75, 1.0), 0.32, coat=0.15, noise_scale=310.0, noise_strength=0.018),
        "floor": principled_material("Studio floor", (0.025, 0.029, 0.034, 1.0), 0.62, noise_scale=18.0, noise_strength=0.05),
    }

    table_root = create_table(materials, asset_collection)
    paddle_root = create_paddle(materials, asset_collection)

    clean_blend = OUTPUT_DIR / "RealisticTableTennisAssets.blend"
    bpy.ops.wm.save_as_mainfile(filepath=str(clean_blend))
    export_usd(table_root, OUTPUT_DIR / "AuthoredTable-Test.usdc", "/AuthoredTable")
    # The paddle is modeled in Blender's XY plane, which already matches the
    # RealityKit contract after export: handle on -Y and blade normal on Z.
    # Counter the exporter's Z-up to Y-up conversion so it does not lay the
    # authored paddle flat in RealityKit.
    paddle_root.rotation_euler.x = math.pi * 0.5
    export_usd(paddle_root, OUTPUT_DIR / "AuthoredPaddle-Test.usdc", "/AuthoredPaddle")
    paddle_root.scale = (1.0 / 0.48, 1.0 / 0.48, 1.0 / 0.48)
    export_usd(paddle_root, OUTPUT_DIR / "AuthoredPaddle-RealityKit.usdc", "/AuthoredPaddle")
    paddle_root.scale = (1.0, 1.0, 1.0)
    paddle_root.rotation_euler.x = 0.0

    paddle_display = duplicate_hierarchy(paddle_root, presentation_collection)
    paddle_display.name = "Paddle Presentation Copy"
    paddle_display.location = (0.68, -0.43, 0.805)
    paddle_display.rotation_euler = (math.radians(24.0), math.radians(-8.0), math.radians(-38.0))
    set_hierarchy_hidden(paddle_root, True)

    add_sphere("Presentation ball", 0.020, (0.39, -0.30, 0.784), materials["ball"], presentation_collection)
    add_box("Studio floor", (6.6, 5.2, 0.035), (0.0, 0.0, -0.020), materials["floor"], presentation_collection, bevel=0.015)

    add_area_light("Key softbox", (1.2, -2.0, 3.7), 900.0, 2.4, (1.0, 0.82, 0.66), (0.0, 0.0, 0.65))
    add_area_light("Cool fill", (-2.5, -0.5, 2.1), 420.0, 2.0, (0.55, 0.72, 1.0), (0.0, 0.0, 0.62))
    add_area_light("Net rim", (-0.2, 2.5, 2.7), 600.0, 1.8, (0.70, 0.84, 1.0), (0.0, 0.0, 0.88))
    add_area_light("Paddle highlight", (1.7, -1.2, 1.7), 125.0, 0.75, (1.0, 0.62, 0.40), (0.62, -0.42, 0.80))

    camera_data = bpy.data.cameras.new("Presentation Camera")
    camera = bpy.data.objects.new("Presentation Camera", camera_data)
    bpy.context.scene.collection.objects.link(camera)
    camera_data.lens = 50
    camera_data.sensor_width = 36
    camera_data.dof.use_dof = True
    focus = bpy.data.objects.new("Camera Focus", None)
    bpy.context.scene.collection.objects.link(focus)
    camera_data.dof.focus_object = focus

    camera.location = (3.25, -3.25, 2.45)
    focus.location = (0.0, 0.0, 0.62)
    camera_data.dof.aperture_fstop = 5.6
    look_at(camera, tuple(focus.location))
    render_view(scene, camera, OUTPUT_DIR / "table-wide.png")

    camera.location = (1.28, -1.48, 1.08)
    focus.location = (0.64, -0.40, 0.790)
    camera_data.lens = 68
    camera_data.dof.aperture_fstop = 4.5
    look_at(camera, tuple(focus.location))
    render_view(scene, camera, OUTPUT_DIR / "paddle-close.png")

    paddle_display.location.z = 0.805
    paddle_display.rotation_euler = (math.radians(156.0), math.radians(8.0), math.radians(-38.0))
    render_view(scene, camera, OUTPUT_DIR / "paddle-back.png")

    paddle_display.location.z = 0.815
    paddle_display.rotation_euler = (math.radians(68.0), math.radians(-7.0), math.radians(-38.0))
    camera_data.dof.aperture_fstop = 5.6
    render_view(scene, camera, OUTPUT_DIR / "paddle-profile.png")

    paddle_display.location.z = 0.805
    paddle_display.rotation_euler = (math.radians(24.0), math.radians(-8.0), math.radians(-38.0))

    presentation_blend = OUTPUT_DIR / "RealisticTableTennisPresentation.blend"
    bpy.ops.wm.save_as_mainfile(filepath=str(presentation_blend))
    print(f"BOUNCYBALL_OUTPUT={OUTPUT_DIR}")


if __name__ == "__main__":
    main()
