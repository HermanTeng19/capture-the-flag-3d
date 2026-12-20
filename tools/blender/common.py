"""
Shared Blender 5.3.0 (Python 3.13) modeling, PBR material, UV, grounding,
and glTF 2.0 (.glb) export utilities for Capture the Flag.

Coordinate & Pivot Contract:
- 1 Blender Unit = 1.0 Meter
- Export uses `export_yup=True`:
    Blender +X -> Godot +X  (Azure base -X, Crimson base +X)
    Blender +Z -> Godot +Y  (Height up, ground at 0.0)
    Blender +Y -> Godot -Z  (Forward / toward north bleachers)
- All assets face +Y in Blender so they face -Z in Godot.
- All asset root origins sit at bottom-center (Z = 0.0).
- Never use `mesh.use_auto_smooth` (removed in Blender 4.1+/5.x).
- Never wire unbaked procedural Noise into Roughness for glTF export.
"""

from __future__ import annotations

import math
from pathlib import Path
from typing import Callable, Iterable, Optional, Sequence, Tuple

import bmesh
import bpy
from mathutils import Euler, Matrix, Vector

# ---------------------------------------------------------------------------
# Project Paths
# ---------------------------------------------------------------------------
SCRIPT_DIR = Path(__file__).resolve().parent
PROJECT_ROOT = SCRIPT_DIR.parent.parent
ASSETS_DIR = PROJECT_ROOT / "assets"
MODELS_DIR = ASSETS_DIR / "models"
TEXTURES_DIR = ASSETS_DIR / "textures"


def ensure_dirs() -> None:
    MODELS_DIR.mkdir(parents=True, exist_ok=True)
    TEXTURES_DIR.mkdir(parents=True, exist_ok=True)


# ---------------------------------------------------------------------------
# Color Palette (Matches GameConstants in Godot)
# ---------------------------------------------------------------------------
def srgb_to_linear(channel: float) -> float:
    if channel <= 0.04045:
        return channel / 12.92
    return ((channel + 0.055) / 1.055) ** 2.4


def hex_to_rgba(hex_str: str, alpha: float = 1.0) -> Tuple[float, float, float, float]:
    h = hex_str.lstrip("#")
    if len(h) != 6:
        raise ValueError(f"Expected 6-digit hex color, got {hex_str!r}")
    r = srgb_to_linear(int(h[0:2], 16) / 255.0)
    g = srgb_to_linear(int(h[2:4], 16) / 255.0)
    b = srgb_to_linear(int(h[4:6], 16) / 255.0)
    return (r, g, b, alpha)


PALETTE = {
    "azure_primary": "#147EFB",
    "azure_accent": "#22D3EE",
    "azure_dark": "#0B2A4A",
    "crimson_primary": "#F43F2E",
    "crimson_accent": "#FF7A1A",
    "crimson_dark": "#4A1410",
    "neutral_yellow": "#FFD41F",
    "stripe_white": "#F8FAFC",
    "charcoal": "#22272E",
    "tactical_dark": "#1E2530",
    "rubber_black": "#24262B",
    "rubber_hub": "#525B66",
    "wood_rail": "#B88655",
    "wood_crate": "#A67647",
    "wood_crate_dark": "#7B5330",
    "wood_trunk": "#6E4A32",
    "steel_grey": "#9AA5B1",
    "steel_dark": "#4B5563",
    "aluminum": "#C7D0D9",
    "stone_light": "#D6D3CD",
    "stone_mid": "#9E9B95",
    "visor_dark": "#111827",
    "foliage_dark": "#2E7D32",
    "foliage_mid": "#4CAF50",
    "foliage_light": "#7CB342",
    "bleacher_seat": "#B6C2CF",
    "awning_white": "#F4F7F2",
    "led_warm": "#FFF8DC",
}


# ---------------------------------------------------------------------------
# Scene Lifecycle
# ---------------------------------------------------------------------------
def reset_scene() -> None:
    bpy.ops.wm.read_factory_settings(use_empty=True)
    scene = bpy.context.scene
    scene.unit_settings.system = "METRIC"
    scene.unit_settings.scale_length = 1.0


def _link_object(obj: bpy.types.Object, collection: Optional[bpy.types.Collection] = None) -> None:
    target = collection or bpy.context.scene.collection
    if obj.name not in target.objects:
        target.objects.link(obj)


# ---------------------------------------------------------------------------
# Blender 5.3 Principled BSDF Material Factory (glTF 2.0 Safe)
# ---------------------------------------------------------------------------
def _resolve_color(color: str | Sequence[float]) -> Tuple[float, float, float, float]:
    if isinstance(color, str):
        return hex_to_rgba(PALETTE.get(color, color))
    if len(color) == 3:
        return (float(color[0]), float(color[1]), float(color[2]), 1.0)
    return (float(color[0]), float(color[1]), float(color[2]), float(color[3]))


def _set_input(bsdf: bpy.types.Node, name: str, value) -> None:
    sock = bsdf.inputs.get(name)
    if sock is not None:
        sock.default_value = value


def make_pbr_material(
    name: str,
    color: str | Sequence[float],
    metallic: float = 0.0,
    roughness: float = 0.5,
    specular: float = 0.5,
    coat_weight: float = 0.0,
    coat_roughness: float = 0.2,
    emission_color: Optional[str | Sequence[float]] = None,
    emission_strength: float = 0.0,
    alpha: float = 1.0,
    use_backface_culling: bool = False,
) -> bpy.types.Material:
    existing = bpy.data.materials.get(name)
    if existing is not None:
        return existing

    mat = bpy.data.materials.new(name=name)
    if getattr(mat, "node_tree", None) is None:
        mat.use_nodes = True

    nt = mat.node_tree
    bsdf = nt.nodes.get("Principled BSDF")
    if bsdf is None:
        nt.nodes.clear()
        bsdf = nt.nodes.new(type="ShaderNodeBsdfPrincipled")
        out = nt.nodes.new(type="ShaderNodeOutputMaterial")
        nt.links.new(bsdf.outputs["BSDF"], out.inputs["Surface"])

    rgba = _resolve_color(color)
    _set_input(bsdf, "Base Color", rgba)
    _set_input(bsdf, "Metallic", float(metallic))
    _set_input(bsdf, "Roughness", float(roughness))
    _set_input(bsdf, "Specular IOR Level", float(specular))
    _set_input(bsdf, "Coat Weight", float(coat_weight))
    _set_input(bsdf, "Coat Roughness", float(coat_roughness))
    _set_input(bsdf, "Alpha", float(alpha))

    if emission_color is not None and emission_strength > 0.0:
        _set_input(bsdf, "Emission Color", _resolve_color(emission_color))
        _set_input(bsdf, "Emission Strength", float(emission_strength))

    if hasattr(mat, "use_backface_culling"):
        mat.use_backface_culling = use_backface_culling
    if alpha < 0.999 and hasattr(mat, "blend_method"):
        mat.blend_method = "BLEND"

    return mat


def make_vinyl_bunker_material(name: str, color: str | Sequence[float]) -> bpy.types.Material:
    return make_pbr_material(
        name=name,
        color=color,
        metallic=0.0,
        roughness=0.38,
        specular=0.58,
        coat_weight=0.25,
        coat_roughness=0.22,
    )


def make_metal_material(
    name: str,
    color: str | Sequence[float],
    metallic: float = 0.85,
    roughness: float = 0.34,
) -> bpy.types.Material:
    return make_pbr_material(
        name=name,
        color=color,
        metallic=metallic,
        roughness=roughness,
        specular=0.6,
    )


def make_wood_material(
    name: str,
    color: str | Sequence[float] = "wood_crate",
    roughness: float = 0.78,
) -> bpy.types.Material:
    return make_pbr_material(
        name=name,
        color=color,
        metallic=0.0,
        roughness=roughness,
        specular=0.32,
    )


def make_rubber_material(
    name: str,
    color: str | Sequence[float] = "rubber_black",
) -> bpy.types.Material:
    return make_pbr_material(
        name=name,
        color=color,
        metallic=0.0,
        roughness=0.82,
        specular=0.28,
    )


def make_matte_material(
    name: str,
    color: str | Sequence[float],
    roughness: float = 0.85,
) -> bpy.types.Material:
    return make_pbr_material(
        name=name,
        color=color,
        metallic=0.0,
        roughness=roughness,
        specular=0.25,
    )


def make_emissive_material(
    name: str,
    color: str | Sequence[float],
    strength: float = 2.8,
    roughness: float = 0.2,
) -> bpy.types.Material:
    return make_pbr_material(
        name=name,
        color=color,
        metallic=0.0,
        roughness=roughness,
        emission_color=color,
        emission_strength=strength,
    )


def make_textured_material(
    name: str,
    image_path: str | Path,
    roughness: float = 0.65,
    metallic: float = 0.0,
    alpha_blend: bool = False,
) -> bpy.types.Material:
    existing = bpy.data.materials.get(name)
    if existing is not None:
        return existing

    path = Path(image_path).resolve()
    if not path.exists():
        raise FileNotFoundError(f"Texture not found: {path}")

    mat = make_pbr_material(
        name=name,
        color=(1.0, 1.0, 1.0, 1.0),
        metallic=metallic,
        roughness=roughness,
    )
    nt = mat.node_tree
    bsdf = nt.nodes["Principled BSDF"]
    tex = nt.nodes.new(type="ShaderNodeTexImage")
    img = bpy.data.images.load(str(path), check_existing=True)
    img.pack()
    tex.image = img
    nt.links.new(tex.outputs["Color"], bsdf.inputs["Base Color"])
    if alpha_blend:
        nt.links.new(tex.outputs["Alpha"], bsdf.inputs["Alpha"])
        if hasattr(mat, "blend_method"):
            mat.blend_method = "BLEND"
    return mat


def assign_material(obj: bpy.types.Object, mat: bpy.types.Material, slot_index: int = 0) -> None:
    if obj.type != "MESH" or obj.data is None:
        return
    mats = obj.data.materials
    while len(mats) <= slot_index:
        mats.append(None)
    mats[slot_index] = mat


def assign_material_by_face_predicate(
    obj: bpy.types.Object,
    predicate: Callable[[bpy.types.MeshPolygon], bool],
    material_index: int,
) -> None:
    if obj.type != "MESH" or obj.data is None:
        return
    for poly in obj.data.polygons:
        if predicate(poly):
            poly.material_index = material_index


# ---------------------------------------------------------------------------
# BMesh Modeling, Shading & UV Helpers (Blender 5.3 Safe)
# ---------------------------------------------------------------------------
def set_object_smooth(obj: bpy.types.Object, smooth: bool = True) -> None:
    if obj.type != "MESH" or obj.data is None:
        return
    mesh = obj.data
    values = [smooth] * len(mesh.polygons)
    if values:
        mesh.polygons.foreach_set("use_smooth", values)
    mesh.update()


def apply_sharp_angle_split(obj: bpy.types.Object, angle_deg: float = 35.0) -> None:
    """Deterministic replacement for removed `mesh.use_auto_smooth` in Blender 5.3."""
    if obj.type != "MESH":
        return
    set_object_smooth(obj, True)
    mod = obj.modifiers.new(name="EdgeSplit", type="EDGE_SPLIT")
    mod.use_edge_angle = True
    mod.split_angle = math.radians(angle_deg)
    mod.use_edge_sharp = True


def add_bevel_modifier(
    obj: bpy.types.Object,
    width: float = 0.025,
    segments: int = 2,
    angle_limit_deg: float = 30.0,
) -> bpy.types.Modifier:
    mod = obj.modifiers.new(name="Bevel", type="BEVEL")
    mod.width = width
    mod.segments = segments
    mod.limit_method = "ANGLE"
    mod.angle_limit = math.radians(angle_limit_deg)
    mod.harden_normals = False
    return mod


def generate_box_uv(obj: bpy.types.Object, scale: float = 1.0) -> None:
    """Pure bmesh triplanar/box UV projection (requires zero viewport/edit-mode context)."""
    if obj.type != "MESH" or obj.data is None:
        return
    mesh = obj.data
    bm = bmesh.new()
    bm.from_mesh(mesh)
    uv_layer = bm.loops.layers.uv.verify()
    for face in bm.faces:
        n = face.normal
        ax, ay, az = abs(n.x), abs(n.y), abs(n.z)
        for loop in face.loops:
            co = loop.vert.co
            if az >= ax and az >= ay:
                u, v = co.x * scale, co.y * scale
            elif ax >= ay and ax >= az:
                u, v = co.y * scale, co.z * scale
            else:
                u, v = co.x * scale, co.z * scale
            loop[uv_layer].uv = (u, v)
    bm.to_mesh(mesh)
    bm.free()
    mesh.update()


def add_empty(
    name: str,
    location: Sequence[float] = (0.0, 0.0, 0.0),
    rotation: Sequence[float] = (0.0, 0.0, 0.0),
    parent: Optional[bpy.types.Object] = None,
    display_size: float = 0.25,
) -> bpy.types.Object:
    obj = bpy.data.objects.new(name, None)
    obj.empty_display_type = "PLAIN_AXES"
    obj.empty_display_size = display_size
    obj.location = Vector(location)
    obj.rotation_euler = Euler(rotation, "XYZ")
    _link_object(obj)
    if parent is not None:
        obj.parent = parent
    return obj


def create_mesh_object(
    name: str,
    bm: bmesh.types.BMesh,
    location: Sequence[float] = (0.0, 0.0, 0.0),
    rotation: Sequence[float] = (0.0, 0.0, 0.0),
    material: Optional[bpy.types.Material] = None,
    smooth: bool = True,
    parent: Optional[bpy.types.Object] = None,
    uv_scale: Optional[float] = 1.0,
) -> bpy.types.Object:
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    mesh = bpy.data.meshes.new(name)
    bm.to_mesh(mesh)
    bm.free()

    obj = bpy.data.objects.new(name, mesh)
    obj.location = Vector(location)
    obj.rotation_euler = Euler(rotation, "XYZ")
    _link_object(obj)
    if parent is not None:
        obj.parent = parent
    if material is not None:
        assign_material(obj, material, 0)
    set_object_smooth(obj, smooth)
    if uv_scale is not None:
        generate_box_uv(obj, uv_scale)
    return obj


def add_box(
    name: str,
    size: Sequence[float],
    location: Sequence[float] = (0.0, 0.0, 0.0),
    rotation: Sequence[float] = (0.0, 0.0, 0.0),
    bevel: float = 0.0,
    bevel_segments: int = 2,
    material: Optional[bpy.types.Material] = None,
    smooth: bool = False,
    parent: Optional[bpy.types.Object] = None,
    bottom_at_z: bool = False,
) -> bpy.types.Object:
    sx, sy, sz = float(size[0]), float(size[1]), float(size[2])
    bm = bmesh.new()
    bmesh.ops.create_cube(bm, size=1.0, matrix=Matrix.Diagonal((sx, sy, sz, 1.0)))
    if bottom_at_z:
        bmesh.ops.translate(bm, verts=bm.verts, vec=Vector((0.0, 0.0, sz * 0.5)))
    if bevel > 0.0:
        bmesh.ops.bevel(
            bm,
            geom=list(bm.edges),
            offset=bevel,
            segments=bevel_segments,
            affect="EDGES",
            clamp_overlap=True,
        )
    return create_mesh_object(name, bm, location, rotation, material, smooth=smooth, parent=parent)


def add_cylinder(
    name: str,
    radius: float,
    height: float,
    segments: int = 24,
    location: Sequence[float] = (0.0, 0.0, 0.0),
    rotation: Sequence[float] = (0.0, 0.0, 0.0),
    material: Optional[bpy.types.Material] = None,
    smooth: bool = True,
    parent: Optional[bpy.types.Object] = None,
    bottom_at_z: bool = True,
    radius_top: Optional[float] = None,
    cap_ends: bool = True,
) -> bpy.types.Object:
    r1 = float(radius)
    r2 = r1 if radius_top is None else float(radius_top)
    bm = bmesh.new()
    bmesh.ops.create_cone(
        bm,
        cap_ends=cap_ends,
        cap_tris=False,
        segments=segments,
        radius1=r1,
        radius2=r2,
        depth=float(height),
    )
    if bottom_at_z:
        bmesh.ops.translate(bm, verts=bm.verts, vec=Vector((0.0, 0.0, height * 0.5)))
    return create_mesh_object(name, bm, location, rotation, material, smooth=smooth, parent=parent)


def add_sphere(
    name: str,
    radius: float,
    segments: int = 20,
    ring_count: int = 12,
    location: Sequence[float] = (0.0, 0.0, 0.0),
    rotation: Sequence[float] = (0.0, 0.0, 0.0),
    scale: Sequence[float] = (1.0, 1.0, 1.0),
    material: Optional[bpy.types.Material] = None,
    smooth: bool = True,
    parent: Optional[bpy.types.Object] = None,
    bottom_at_z: bool = False,
) -> bpy.types.Object:
    bm = bmesh.new()
    bmesh.ops.create_uvsphere(
        bm,
        u_segments=segments,
        v_segments=ring_count,
        radius=float(radius),
    )
    sx, sy, sz = float(scale[0]), float(scale[1]), float(scale[2])
    if sx != 1.0 or sy != 1.0 or sz != 1.0:
        bmesh.ops.scale(bm, vec=Vector((sx, sy, sz)), verts=bm.verts)
    if bottom_at_z:
        bmesh.ops.translate(bm, verts=bm.verts, vec=Vector((0.0, 0.0, radius * sz)))
    return create_mesh_object(name, bm, location, rotation, material, smooth=smooth, parent=parent)


def add_capsule(
    name: str,
    radius: float,
    total_length: float,
    segments: int = 20,
    ring_segments: int = 8,
    location: Sequence[float] = (0.0, 0.0, 0.0),
    rotation: Sequence[float] = (0.0, 0.0, 0.0),
    material: Optional[bpy.types.Material] = None,
    smooth: bool = True,
    parent: Optional[bpy.types.Object] = None,
    bottom_at_z: bool = False,
) -> bpy.types.Object:
    """Builds a clean vertical capsule along Z (rotate around X/Y for horizontal snake bunkers)."""
    cyl_len = max(0.0, float(total_length) - 2.0 * float(radius))
    half_cyl = cyl_len * 0.5
    bm = bmesh.new()
    bmesh.ops.create_uvsphere(
        bm,
        u_segments=segments,
        v_segments=ring_segments * 2,
        radius=float(radius),
    )
    for v in bm.verts:
        if v.co.z > 0.0001:
            v.co.z += half_cyl
        elif v.co.z < -0.0001:
            v.co.z -= half_cyl
    if bottom_at_z:
        bmesh.ops.translate(bm, verts=bm.verts, vec=Vector((0.0, 0.0, half_cyl + radius)))
    return create_mesh_object(name, bm, location, rotation, material, smooth=smooth, parent=parent)


# ---------------------------------------------------------------------------
# Transform, Bounds, Grounding & glTF 2.0 Export
# ---------------------------------------------------------------------------
def _select_only(objects: Iterable[bpy.types.Object]) -> list[bpy.types.Object]:
    bpy.ops.object.select_all(action="DESELECT")
    selected: list[bpy.types.Object] = []
    for obj in objects:
        if obj is not None and obj.name in bpy.data.objects:
            obj.select_set(True)
            selected.append(obj)
    if selected:
        bpy.context.view_layer.objects.active = selected[0]
    return selected


def apply_transforms(
    objects: Optional[Iterable[bpy.types.Object]] = None,
    location: bool = False,
    rotation: bool = True,
    scale: bool = True,
) -> None:
    targets = [o for o in (objects if objects is not None else bpy.context.scene.objects) if o.type == "MESH"]
    if not targets:
        return
    _select_only(targets)
    bpy.ops.object.transform_apply(location=location, rotation=rotation, scale=scale)


def compute_world_bounds(
    objects: Optional[Iterable[bpy.types.Object]] = None,
) -> Tuple[Vector, Vector, Vector]:
    bpy.context.view_layer.update()
    targets = [o for o in (objects if objects is not None else bpy.context.scene.objects) if o.type == "MESH"]
    if not targets:
        return Vector((0, 0, 0)), Vector((0, 0, 0)), Vector((0, 0, 0))

    xs, ys, zs = [], [], []
    for obj in targets:
        for corner in obj.bound_box:
            wc = obj.matrix_world @ Vector(corner)
            xs.append(wc.x)
            ys.append(wc.y)
            zs.append(wc.z)
    min_v = Vector((min(xs), min(ys), min(zs)))
    max_v = Vector((max(xs), max(ys), max(zs)))
    return min_v, max_v, max_v - min_v


def ground_to_z0(
    objects: Optional[Iterable[bpy.types.Object]] = None,
    center_xy: bool = True,
) -> Vector:
    """Shifts root objects so the combined mesh bounding box rests at Z=0.0."""
    targets = list(objects) if objects is not None else list(bpy.context.scene.objects)
    min_v, max_v, _ = compute_world_bounds(targets)
    dx = -0.5 * (min_v.x + max_v.x) if center_xy else 0.0
    dy = -0.5 * (min_v.y + max_v.y) if center_xy else 0.0
    dz = -min_v.z
    offset = Vector((dx, dy, dz))

    roots = [o for o in targets if o.parent is None]
    for root in roots:
        root.location += offset
    bpy.context.view_layer.update()
    return offset


def export_glb(
    filename: str,
    objects: Optional[Iterable[bpy.types.Object]] = None,
    output_dir: Path = MODELS_DIR,
    apply_modifiers: bool = True,
) -> Path:
    out_dir = Path(output_dir)
    out_dir.mkdir(parents=True, exist_ok=True)
    if not filename.endswith(".glb"):
        filename = f"{filename}.glb"
    out_path = out_dir / filename

    use_selection = objects is not None
    if use_selection:
        selected = _select_only(objects)
        if not selected:
            raise ValueError(f"No valid objects selected for export: {out_path}")

    bpy.ops.export_scene.gltf(
        filepath=str(out_path),
        export_format="GLB",
        export_yup=True,
        export_materials="EXPORT",
        export_apply=apply_modifiers,
        use_selection=use_selection,
        export_normals=True,
        export_texcoords=True,
    )

    if not out_path.exists() or out_path.stat().st_size < 12:
        raise RuntimeError(f"GLB export failed or produced empty file: {out_path}")
    with out_path.open("rb") as f:
        magic = f.read(4)
    if magic != b"glTF":
        raise RuntimeError(f"Invalid GLB header {magic!r} in {out_path}")

    return out_path
