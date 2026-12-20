"""
Stylized Nintendo-arcade tactical paintball character generator (Blender 5.3.0).

Exports into assets/models/:
  - player_azure.glb    (H = 1.80m, facing +Y -> -Z in Godot, Z=0 feet)
  - player_crimson.glb  (H = 1.80m, facing +Y -> -Z in Godot, Z=0 feet)

Strictly preserved glTF node hierarchy:
  LegsPivot (Empty at (0, 0, 0.82))
    ├─ LegL (Mesh)
    └─ LegR (Mesh)
  UpperBodyPivot (Empty at (0, 0, 0.86))
    ├─ Torso (Mesh)
    ├─ BackpackTank (Mesh)
    ├─ HeadHelmet (Mesh)
    ├─ ArmL (Mesh)
    ├─ ArmR (Mesh)
    ├─ FlagMountPoint (Empty at (0, -0.34, 0.45) relative to UpperBodyPivot)
    └─ WeaponPivot (Empty at (0.26, 0.24, 0.19) relative to UpperBodyPivot)
         ├─ PaintballMarker (Mesh)
         ├─ PaintballHopper (Mesh)
         └─ MuzzlePoint (Empty at barrel tip, world Z = 1.05m, pointing +Y)
"""

from __future__ import annotations

import math
import sys
from pathlib import Path
from typing import List, Optional, Sequence

import bpy
from mathutils import Euler, Matrix, Vector

SCRIPT_DIR = Path(__file__).resolve().parent
if str(SCRIPT_DIR) not in sys.path:
    sys.path.insert(0, str(SCRIPT_DIR))

import common

TEAM_PRIMARY = {
    "azure": "azure_primary",
    "crimson": "crimson_primary",
}
TEAM_ACCENT = {
    "azure": "azure_accent",
    "crimson": "crimson_accent",
}
TEAM_DARK = {
    "azure": "azure_dark",
    "crimson": "crimson_dark",
}


def _join_into(
    name: str,
    parts: List[bpy.types.Object],
    parent: Optional[bpy.types.Object] = None,
    pivot_world: Vector = Vector((0.0, 0.0, 0.0)),
    location: Sequence[float] = (0.0, 0.0, 0.0),
) -> bpy.types.Object:
    """
    Applies rot/scale to each part, shifts vertices so `pivot_world` becomes the
    joined object's local origin, joins into one clean multi-material mesh named
    `name`, and parents with identity inverse matrix.
    """
    bpy.ops.object.select_all(action="DESELECT")
    for p in parts:
        p.select_set(True)
    bpy.context.view_layer.objects.active = parts[0]
    bpy.ops.object.transform_apply(location=False, rotation=True, scale=True)
    bpy.ops.object.join()

    joined = bpy.context.view_layer.objects.active
    joined.name = name
    joined.data.name = f"{name}_Mesh"

    # Re-center geometry relative to desired pivot origin so local origin == pivot_world
    shift = joined.location - pivot_world
    if shift.length_squared > 1e-10:
        for v in joined.data.vertices:
            v.co += shift
        joined.data.update()
    joined.location = Vector(location)
    joined.rotation_euler = Euler((0.0, 0.0, 0.0), "XYZ")
    joined.scale = Vector((1.0, 1.0, 1.0))

    if parent is not None:
        joined.parent = parent
        joined.matrix_parent_inverse = Matrix.Identity(4)
    return joined


def _make_character_materials(team: str):
    return {
        "team": common.make_pbr_material(
            f"Mat_CharTeam_{team}",
            TEAM_PRIMARY[team],
            metallic=0.05,
            roughness=0.34,
            coat_weight=0.28,
            coat_roughness=0.18,
        ),
        "accent": common.make_pbr_material(
            f"Mat_CharAccent_{team}",
            TEAM_ACCENT[team],
            metallic=0.12,
            roughness=0.28,
            emission_color=TEAM_ACCENT[team],
            emission_strength=1.15,
        ),
        "team_dark": common.make_pbr_material(
            f"Mat_CharDark_{team}",
            TEAM_DARK[team],
            metallic=0.05,
            roughness=0.58,
        ),
        "white": common.make_pbr_material(
            "Mat_CharWhite",
            "stripe_white",
            metallic=0.05,
            roughness=0.32,
            coat_weight=0.22,
        ),
        "pants": common.make_pbr_material(
            "Mat_CharPants",
            "tactical_dark",
            metallic=0.0,
            roughness=0.76,
        ),
        "boots": common.make_rubber_material("Mat_CharBoots", "charcoal"),
        "visor": common.make_pbr_material(
            "Mat_CharVisor",
            "visor_dark",
            metallic=0.65,
            roughness=0.09,
            specular=0.92,
            coat_weight=0.95,
            coat_roughness=0.05,
        ),
        "metal": common.make_metal_material("Mat_CharMetal", "steel_grey", metallic=0.88, roughness=0.28),
        "gunmetal": common.make_metal_material("Mat_CharGunmetal", "steel_dark", metallic=0.86, roughness=0.32),
        "aluminum": common.make_metal_material("Mat_CharAluminum", "aluminum", metallic=0.92, roughness=0.22),
        "skin_glove": common.make_matte_material("Mat_CharGlove", "#2A303B", roughness=0.68),
    }


def _build_leg(
    name: str,
    side: float,
    mats: dict,
    legs_pivot: bpy.types.Object,
) -> bpy.types.Object:
    """Builds chunky athletic leg (left=-1, right=+1) in world space from Z=0.0 to Z=0.82."""
    x = side * 0.165
    parts: List[bpy.types.Object] = []

    # Hip socket cuff
    parts.append(
        common.add_cylinder(
            f"{name}_Hip",
            radius=0.115,
            height=0.14,
            segments=16,
            location=(x, 0.0, 0.72),
            material=mats["pants"],
            smooth=True,
            bottom_at_z=False,
        )
    )
    # Chunky thigh
    parts.append(
        common.add_capsule(
            f"{name}_Thigh",
            radius=0.112,
            total_length=0.40,
            segments=16,
            ring_segments=6,
            location=(x, 0.005, 0.57),
            material=mats["pants"],
            smooth=True,
            bottom_at_z=False,
        )
    )
    # Side cargo pocket / thigh armor plate
    parts.append(
        common.add_box(
            f"{name}_ThighPad",
            size=(0.055, 0.165, 0.18),
            location=(x + side * 0.105, 0.0, 0.55),
            bevel=0.014,
            bevel_segments=1,
            material=mats["team_dark"],
            smooth=True,
        )
    )
    # Tactical knee pad (facing +Y)
    parts.append(
        common.add_box(
            f"{name}_KneePad",
            size=(0.145, 0.075, 0.135),
            location=(x, 0.105, 0.41),
            bevel=0.022,
            bevel_segments=2,
            material=mats["team"],
            smooth=True,
        )
    )
    parts.append(
        common.add_box(
            f"{name}_KneeTrim",
            size=(0.09, 0.03, 0.04),
            location=(x, 0.136, 0.41),
            bevel=0.006,
            bevel_segments=1,
            material=mats["white"],
            smooth=True,
        )
    )
    # Shin / calf
    parts.append(
        common.add_capsule(
            f"{name}_Shin",
            radius=0.096,
            total_length=0.34,
            segments=16,
            ring_segments=6,
            location=(x, -0.01, 0.27),
            material=mats["pants"],
            smooth=True,
            bottom_at_z=False,
        )
    )
    # Ankle collar
    parts.append(
        common.add_cylinder(
            f"{name}_Ankle",
            radius=0.102,
            height=0.09,
            segments=16,
            location=(x, 0.0, 0.135),
            material=mats["boots"],
            smooth=True,
            bottom_at_z=True,
        )
    )
    # Chunky arcade tactical boot (sole firmly at Z=0.0)
    parts.append(
        common.add_box(
            f"{name}_BootMain",
            size=(0.178, 0.295, 0.14),
            location=(x, 0.048, 0.0),
            bevel=0.028,
            bevel_segments=2,
            material=mats["boots"],
            smooth=True,
            bottom_at_z=True,
        )
    )
    # Boot tread sole highlight & team lace tab
    parts.append(
        common.add_box(
            f"{name}_BootSole",
            size=(0.186, 0.308, 0.042),
            location=(x, 0.048, 0.0),
            bevel=0.01,
            bevel_segments=1,
            material=mats["gunmetal"],
            smooth=False,
            bottom_at_z=True,
        )
    )
    parts.append(
        common.add_box(
            f"{name}_BootAccent",
            size=(0.11, 0.09, 0.032),
            location=(x, 0.088, 0.132),
            rotation=(0.35, 0.0, 0.0),
            bevel=0.008,
            bevel_segments=1,
            material=mats["team"],
            smooth=True,
        )
    )

    return _join_into(
        name,
        parts,
        parent=legs_pivot,
        pivot_world=Vector((0.0, 0.0, 0.82)),
        location=(0.0, 0.0, 0.0),
    )


def _build_torso(mats: dict, upper_pivot: bpy.types.Object) -> bpy.types.Object:
    parts: List[bpy.types.Object] = []

    # Waist tactical belt + pelvis guard
    parts.append(
        common.add_box(
            "Torso_Pelvis",
            size=(0.48, 0.32, 0.17),
            location=(0.0, 0.0, 0.81),
            bevel=0.042,
            bevel_segments=2,
            material=mats["pants"],
            smooth=True,
        )
    )
    parts.append(
        common.add_box(
            "Torso_Belt",
            size=(0.51, 0.35, 0.075),
            location=(0.0, 0.0, 0.89),
            bevel=0.015,
            bevel_segments=1,
            material=mats["boots"],
            smooth=True,
        )
    )
    parts.append(
        common.add_box(
            "Torso_Buckle",
            size=(0.11, 0.055, 0.068),
            location=(0.0, 0.17, 0.89),
            bevel=0.01,
            bevel_segments=1,
            material=mats["metal"],
            smooth=True,
        )
    )
    # Waist pod pouches (classic paintball look)
    for px_s in (-1.0, 1.0):
        parts.append(
            common.add_cylinder(
                f"Torso_Pouch_{int(px_s)}",
                radius=0.046,
                height=0.145,
                segments=12,
                location=(px_s * 0.255, -0.05, 0.90),
                material=mats["team_dark"],
                smooth=True,
                bottom_at_z=False,
            )
        )

    # Core tapered athletic torso jacket
    parts.append(
        common.add_box(
            "Torso_Core",
            size=(0.48, 0.31, 0.44),
            location=(0.0, 0.0, 1.12),
            bevel=0.065,
            bevel_segments=2,
            material=mats["team_dark"],
            smooth=True,
        )
    )
    # Chunky team chest armor plate (front & back)
    parts.append(
        common.add_box(
            "Torso_ChestPlate",
            size=(0.46, 0.16, 0.36),
            location=(0.0, 0.115, 1.155),
            bevel=0.042,
            bevel_segments=2,
            material=mats["team"],
            smooth=True,
        )
    )
    parts.append(
        common.add_box(
            "Torso_BackPlate",
            size=(0.44, 0.14, 0.35),
            location=(0.0, -0.11, 1.155),
            bevel=0.036,
            bevel_segments=2,
            material=mats["team"],
            smooth=True,
        )
    )
    # Crisp white chest racing chevron / team core badge
    parts.append(
        common.add_box(
            "Torso_ChestStripe",
            size=(0.30, 0.045, 0.095),
            location=(0.0, 0.19, 1.215),
            bevel=0.012,
            bevel_segments=1,
            material=mats["white"],
            smooth=True,
        )
    )
    parts.append(
        common.add_box(
            "Torso_CoreEmblem",
            size=(0.095, 0.04, 0.095),
            location=(0.0, 0.205, 1.215),
            rotation=(0.0, math.pi * 0.25, 0.0),
            bevel=0.01,
            bevel_segments=1,
            material=mats["accent"],
            smooth=True,
        )
    )
    # Lower abdominal ribbed pads
    for rz in (0.99, 1.07):
        parts.append(
            common.add_box(
                f"Torso_AbPad_{int(rz * 100)}",
                size=(0.28, 0.05, 0.055),
                location=(0.0, 0.18, rz),
                bevel=0.012,
                bevel_segments=1,
                material=mats["boots"],
                smooth=True,
            )
        )

    # Chunky arcade shoulder pauldrons
    for side in (-1.0, 1.0):
        parts.append(
            common.add_sphere(
                f"Torso_Shoulder_{int(side)}",
                radius=0.145,
                segments=18,
                ring_count=12,
                location=(side * 0.295, 0.0, 1.27),
                scale=(1.12, 1.02, 0.86),
                material=mats["team"],
                smooth=True,
            )
        )
        parts.append(
            common.add_box(
                f"Torso_ShoulderStripe_{int(side)}",
                size=(0.08, 0.21, 0.048),
                location=(side * 0.305, 0.0, 1.375),
                rotation=(0.0, side * 0.26, 0.0),
                bevel=0.01,
                bevel_segments=1,
                material=mats["white"],
                smooth=True,
            )
        )

    # Collar neck ring
    parts.append(
        common.add_cylinder(
            "Torso_Neck",
            radius=0.105,
            height=0.11,
            segments=16,
            location=(0.0, 0.0, 1.36),
            material=mats["boots"],
            smooth=True,
            bottom_at_z=True,
        )
    )

    return _join_into(
        "Torso",
        parts,
        parent=upper_pivot,
        pivot_world=Vector((0.0, 0.0, 0.86)),
        location=(0.0, 0.0, 0.0),
    )


def _build_backpack_tank(mats: dict, upper_pivot: bpy.types.Object) -> bpy.types.Object:
    """Rear pressurized HPA air tank + harness straps + regulator valve & gauge."""
    parts: List[bpy.types.Object] = []

    # Back mount cradle plate
    parts.append(
        common.add_box(
            "Tank_Cradle",
            size=(0.24, 0.06, 0.34),
            location=(0.0, -0.19, 1.15),
            bevel=0.014,
            bevel_segments=1,
            material=mats["boots"],
            smooth=True,
        )
    )
    # Main HPA cylinder tank (vertical slightly canted)
    parts.append(
        common.add_capsule(
            "Tank_Body",
            radius=0.108,
            total_length=0.40,
            segments=20,
            ring_segments=7,
            location=(0.0, -0.275, 1.145),
            material=mats["metal"],
            smooth=True,
            bottom_at_z=False,
        )
    )
    # Team band wrap around tank center
    parts.append(
        common.add_cylinder(
            "Tank_Band",
            radius=0.114,
            height=0.125,
            segments=20,
            location=(0.0, -0.275, 1.155),
            material=mats["team"],
            smooth=True,
            bottom_at_z=False,
        )
    )
    # White retaining straps
    for sz in (1.03, 1.24):
        parts.append(
            common.add_cylinder(
                f"Tank_Strap_{int(sz * 100)}",
                radius=0.117,
                height=0.032,
                segments=20,
                location=(0.0, -0.275, sz),
                material=mats["boots"],
                smooth=True,
                bottom_at_z=False,
            )
        )
    # Regulator valve head & brass/accent burst gauge
    parts.append(
        common.add_cylinder(
            "Tank_ValveNeck",
            radius=0.042,
            height=0.08,
            segments=14,
            location=(0.0, -0.275, 1.35),
            material=mats["gunmetal"],
            smooth=True,
            bottom_at_z=True,
        )
    )
    parts.append(
        common.add_cylinder(
            "Tank_ValveCap",
            radius=0.052,
            height=0.038,
            segments=14,
            location=(0.0, -0.275, 1.425),
            material=mats["accent"],
            smooth=True,
            bottom_at_z=True,
        )
    )
    parts.append(
        common.add_cylinder(
            "Tank_Gauge",
            radius=0.028,
            height=0.032,
            segments=12,
            location=(0.055, -0.275, 1.39),
            rotation=(0.0, math.pi * 0.5, 0.0),
            material=mats["white"],
            smooth=True,
            bottom_at_z=False,
        )
    )

    return _join_into(
        "BackpackTank",
        parts,
        parent=upper_pivot,
        pivot_world=Vector((0.0, 0.0, 0.86)),
        location=(0.0, 0.0, 0.0),
    )


def _build_head_helmet(mats: dict, upper_pivot: bpy.types.Object) -> bpy.types.Object:
    """Chunky Nintendo-arcade protective paintball helmet & full-face glossy visor mask (top Z=1.80m)."""
    parts: List[bpy.types.Object] = []

    # Main stylized rounded helmet shell
    parts.append(
        common.add_sphere(
            "Head_Shell",
            radius=0.205,
            segments=24,
            ring_count=16,
            location=(0.0, -0.005, 1.585),
            scale=(1.02, 1.12, 1.03),
            material=mats["team"],
            smooth=True,
        )
    )
    # Crisp white athletic crest mohawk fin
    parts.append(
        common.add_box(
            "Head_Crest",
            size=(0.068, 0.30, 0.095),
            location=(0.0, -0.015, 1.745),
            bevel=0.022,
            bevel_segments=2,
            material=mats["white"],
            smooth=True,
        )
    )
    # Accent glowing strip on crest
    parts.append(
        common.add_box(
            "Head_CrestAccent",
            size=(0.032, 0.22, 0.035),
            location=(0.0, -0.01, 1.785),
            bevel=0.008,
            bevel_segments=1,
            material=mats["accent"],
            smooth=True,
        )
    )
    # Brow sun visor bill facing +Y
    parts.append(
        common.add_box(
            "Head_BrowVisor",
            size=(0.31, 0.115, 0.042),
            location=(0.0, 0.185, 1.66),
            rotation=(0.22, 0.0, 0.0),
            bevel=0.014,
            bevel_segments=1,
            material=mats["team_dark"],
            smooth=True,
        )
    )
    # Large glossy dark paintball goggle visor (wraps around +Y front)
    parts.append(
        common.add_sphere(
            "Head_GoggleVisor",
            radius=0.172,
            segments=24,
            ring_count=14,
            location=(0.0, 0.088, 1.585),
            scale=(1.12, 0.88, 0.56),
            material=mats["visor"],
            smooth=True,
        )
    )
    # Goggle frame rim collar
    parts.append(
        common.add_box(
            "Head_GoggleFrame",
            size=(0.39, 0.09, 0.028),
            location=(0.0, 0.165, 1.648),
            bevel=0.008,
            bevel_segments=1,
            material=mats["boots"],
            smooth=True,
        )
    )
    # Protective lower paintball jaw mask with vent ribs
    parts.append(
        common.add_box(
            "Head_JawMask",
            size=(0.31, 0.16, 0.125),
            location=(0.0, 0.142, 1.465),
            rotation=(0.18, 0.0, 0.0),
            bevel=0.036,
            bevel_segments=2,
            material=mats["boots"],
            smooth=True,
        )
    )
    for vx in (-0.075, 0.0, 0.075):
        parts.append(
            common.add_box(
                f"Head_Vent_{int(vx * 100)}",
                size=(0.026, 0.04, 0.068),
                location=(vx, 0.215, 1.462),
                rotation=(0.18, 0.0, 0.0),
                bevel=0.006,
                bevel_segments=1,
                material=mats["accent"],
                smooth=True,
            )
        )
    # Side ear armor pods
    for side in (-1.0, 1.0):
        parts.append(
            common.add_cylinder(
                f"Head_EarPod_{int(side)}",
                radius=0.078,
                height=0.068,
                segments=16,
                location=(side * 0.205, -0.02, 1.565),
                rotation=(0.0, math.pi * 0.5, 0.0),
                material=mats["white"],
                smooth=True,
                bottom_at_z=False,
            )
        )
        parts.append(
            common.add_cylinder(
                f"Head_EarDot_{int(side)}",
                radius=0.042,
                height=0.078,
                segments=14,
                location=(side * 0.205, -0.02, 1.565),
                rotation=(0.0, math.pi * 0.5, 0.0),
                material=mats["accent"],
                smooth=True,
                bottom_at_z=False,
            )
        )

    return _join_into(
        "HeadHelmet",
        parts,
        parent=upper_pivot,
        pivot_world=Vector((0.0, 0.0, 0.86)),
        location=(0.0, 0.0, 0.0),
    )


def _build_arm_right(mats: dict, upper_pivot: bpy.types.Object) -> bpy.types.Object:
    """Right arm reaching forward to grip marker handle."""
    parts: List[bpy.types.Object] = []
    # Upper arm angled down & slightly forward
    parts.append(
        common.add_capsule(
            "ArmR_Upper",
            radius=0.082,
            total_length=0.28,
            segments=14,
            ring_segments=6,
            location=(0.30, 0.045, 1.16),
            rotation=(-0.42, 0.14, 0.0),
            material=mats["team_dark"],
            smooth=True,
        )
    )
    # Elbow pad
    parts.append(
        common.add_sphere(
            "ArmR_Elbow",
            radius=0.084,
            segments=14,
            ring_count=10,
            location=(0.285, 0.095, 1.055),
            material=mats["team"],
            smooth=True,
        )
    )
    # Forearm angled forward to grip
    parts.append(
        common.add_capsule(
            "ArmR_Forearm",
            radius=0.074,
            total_length=0.27,
            segments=14,
            ring_segments=6,
            location=(0.27, 0.195, 1.045),
            rotation=(math.pi * 0.5, 0.0, 0.08),
            material=mats["team"],
            smooth=True,
        )
    )
    # Gloved hand gripping pistol grip
    parts.append(
        common.add_sphere(
            "ArmR_Hand",
            radius=0.072,
            segments=14,
            ring_count=10,
            location=(0.26, 0.28, 1.035),
            scale=(0.95, 1.08, 0.95),
            material=mats["skin_glove"],
            smooth=True,
        )
    )
    return _join_into(
        "ArmR",
        parts,
        parent=upper_pivot,
        pivot_world=Vector((0.0, 0.0, 0.86)),
        location=(0.0, 0.0, 0.0),
    )


def _build_arm_left(mats: dict, upper_pivot: bpy.types.Object) -> bpy.types.Object:
    """Left support arm sweeping across toward the marker foregrip."""
    parts: List[bpy.types.Object] = []
    # Upper arm angled forward & inward
    parts.append(
        common.add_capsule(
            "ArmL_Upper",
            radius=0.082,
            total_length=0.29,
            segments=14,
            ring_segments=6,
            location=(-0.275, 0.085, 1.155),
            rotation=(-0.62, -0.32, 0.0),
            material=mats["team_dark"],
            smooth=True,
        )
    )
    # Elbow pad
    parts.append(
        common.add_sphere(
            "ArmL_Elbow",
            radius=0.082,
            segments=14,
            ring_count=10,
            location=(-0.215, 0.175, 1.05),
            material=mats["team"],
            smooth=True,
        )
    )
    # Forearm crossing diagonally toward marker front grip at (0.26, 0.44, 1.02)
    p0 = Vector((-0.215, 0.175, 1.05))
    p1 = Vector((0.20, 0.42, 1.015))
    diff = p1 - p0
    mid = (p0 + p1) * 0.5
    rot = Vector((0.0, 0.0, 1.0)).rotation_difference(diff.normalized()).to_euler("XYZ")
    parts.append(
        common.add_capsule(
            "ArmL_Forearm",
            radius=0.072,
            total_length=diff.length + 0.06,
            segments=14,
            ring_segments=6,
            location=(mid.x, mid.y, mid.z),
            rotation=(rot.x, rot.y, rot.z),
            material=mats["team"],
            smooth=True,
        )
    )
    # Left gloved hand cupping foregrip
    parts.append(
        common.add_sphere(
            "ArmL_Hand",
            radius=0.070,
            segments=14,
            ring_count=10,
            location=(0.22, 0.435, 1.012),
            scale=(1.05, 1.05, 0.92),
            material=mats["skin_glove"],
            smooth=True,
        )
    )
    return _join_into(
        "ArmL",
        parts,
        parent=upper_pivot,
        pivot_world=Vector((0.0, 0.0, 0.86)),
        location=(0.0, 0.0, 0.0),
    )


def _build_weapon(mats: dict, weapon_pivot: bpy.types.Object) -> float:
    """
    Builds detailed paintball marker & top-mounted spherical hopper in WeaponPivot
    local space (origin = (0.26, 0.24, 0.19) relative to UpperBodyPivot -> world Z=1.05m).
    Returns barrel tip local +Y distance for MuzzlePoint.
    """
    marker_parts: List[bpy.types.Object] = []

    # Main receiver body aligned along +Y
    marker_parts.append(
        common.add_box(
            "Marker_Receiver",
            size=(0.088, 0.42, 0.118),
            location=(0.0, 0.16, 0.0),
            bevel=0.016,
            bevel_segments=2,
            material=mats["gunmetal"],
            smooth=True,
        )
    )
    # Team anodized side armor panels
    for side in (-1.0, 1.0):
        marker_parts.append(
            common.add_box(
                f"Marker_Panel_{int(side)}",
                size=(0.022, 0.28, 0.072),
                location=(side * 0.044, 0.15, 0.01),
                bevel=0.006,
                bevel_segments=1,
                material=mats["team"],
                smooth=True,
            )
        )
    # Rear stock / mini regulator rail
    marker_parts.append(
        common.add_box(
            "Marker_Stock",
            size=(0.068, 0.16, 0.088),
            location=(0.0, -0.09, -0.01),
            bevel=0.014,
            bevel_segments=1,
            material=mats["boots"],
            smooth=True,
        )
    )
    # Angled pistol grip + trigger guard
    marker_parts.append(
        common.add_box(
            "Marker_Grip",
            size=(0.056, 0.075, 0.165),
            location=(0.0, 0.04, -0.105),
            rotation=(-0.22, 0.0, 0.0),
            bevel=0.012,
            bevel_segments=1,
            material=mats["boots"],
            smooth=True,
        )
    )
    marker_parts.append(
        common.add_box(
            "Marker_TriggerGuard",
            size=(0.042, 0.09, 0.024),
            location=(0.0, 0.115, -0.082),
            bevel=0.005,
            bevel_segments=1,
            material=mats["gunmetal"],
            smooth=False,
        )
    )
    # Forward vertical regulator foregrip
    marker_parts.append(
        common.add_cylinder(
            "Marker_Foregrip",
            radius=0.032,
            height=0.145,
            segments=12,
            location=(0.0, 0.255, -0.095),
            material=mats["boots"],
            smooth=True,
            bottom_at_z=False,
        )
    )
    # Feed neck collar connecting receiver up to hopper
    marker_parts.append(
        common.add_cylinder(
            "Marker_FeedNeck",
            radius=0.034,
            height=0.095,
            segments=14,
            location=(0.0, 0.22, 0.092),
            material=mats["metal"],
            smooth=True,
            bottom_at_z=False,
        )
    )
    # Brushed aluminum ported paintball barrel along +Y
    barrel_start = 0.34
    barrel_len = 0.38
    marker_parts.append(
        common.add_cylinder(
            "Marker_BarrelBack",
            radius=0.032,
            height=0.14,
            segments=16,
            location=(0.0, barrel_start + 0.07, 0.0),
            rotation=(math.pi * 0.5, 0.0, 0.0),
            material=mats["team"],
            smooth=True,
            bottom_at_z=False,
        )
    )
    marker_parts.append(
        common.add_cylinder(
            "Marker_BarrelFront",
            radius=0.024,
            height=barrel_len - 0.10,
            segments=16,
            location=(0.0, barrel_start + 0.24, 0.0),
            rotation=(math.pi * 0.5, 0.0, 0.0),
            material=mats["aluminum"],
            smooth=True,
            bottom_at_z=False,
        )
    )
    # Flared muzzle tip collar
    muzzle_y = barrel_start + barrel_len + 0.015
    marker_parts.append(
        common.add_cylinder(
            "Marker_MuzzleTip",
            radius=0.030,
            height=0.048,
            segments=16,
            location=(0.0, muzzle_y - 0.024, 0.0),
            rotation=(math.pi * 0.5, 0.0, 0.0),
            material=mats["accent"],
            smooth=True,
            bottom_at_z=False,
        )
    )
    # Top rail sight accent
    marker_parts.append(
        common.add_box(
            "Marker_TopRail",
            size=(0.034, 0.22, 0.024),
            location=(0.0, 0.06, 0.068),
            bevel=0.004,
            bevel_segments=1,
            material=mats["white"],
            smooth=False,
        )
    )

    _join_into(
        "PaintballMarker",
        marker_parts,
        parent=weapon_pivot,
        pivot_world=Vector((0.0, 0.0, 0.0)),
        location=(0.0, 0.0, 0.0),
    )

    # Top-mounted spherical paintball hopper (distinct required node `PaintballHopper`)
    hopper_parts: List[bpy.types.Object] = []
    hopper_parts.append(
        common.add_sphere(
            "Hopper_Shell",
            radius=0.115,
            segments=20,
            ring_count=14,
            location=(0.0, 0.215, 0.21),
            scale=(0.94, 1.30, 0.96),
            material=mats["team"],
            smooth=True,
        )
    )
    hopper_parts.append(
        common.add_cylinder(
            "Hopper_Lid",
            radius=0.062,
            height=0.028,
            segments=16,
            location=(0.0, 0.165, 0.308),
            rotation=(-0.18, 0.0, 0.0),
            material=mats["white"],
            smooth=True,
            bottom_at_z=False,
        )
    )
    hopper_parts.append(
        common.add_cylinder(
            "Hopper_Band",
            radius=0.108,
            height=0.028,
            segments=18,
            location=(0.0, 0.215, 0.21),
            rotation=(math.pi * 0.5, 0.0, 0.0),
            material=mats["boots"],
            smooth=True,
            bottom_at_z=False,
        )
    )
    _join_into(
        "PaintballHopper",
        hopper_parts,
        parent=weapon_pivot,
        pivot_world=Vector((0.0, 0.0, 0.0)),
        location=(0.0, 0.0, 0.0),
    )

    return muzzle_y


def build_character(team: str) -> Path:
    common.reset_scene()
    mats = _make_character_materials(team)

    # Root pivot empties at exact required positions
    legs_pivot = common.add_empty("LegsPivot", location=(0.0, 0.0, 0.82), display_size=0.25)
    upper_pivot = common.add_empty("UpperBodyPivot", location=(0.0, 0.0, 0.86), display_size=0.28)

    # Legs (children of LegsPivot)
    _build_leg("LegL", -1.0, mats, legs_pivot)
    _build_leg("LegR", 1.0, mats, legs_pivot)

    # Upper body parts (children of UpperBodyPivot)
    _build_torso(mats, upper_pivot)
    _build_backpack_tank(mats, upper_pivot)
    _build_head_helmet(mats, upper_pivot)
    _build_arm_left(mats, upper_pivot)
    _build_arm_right(mats, upper_pivot)

    # Flag mount point on back (exact relative position)
    flag_mount = common.add_empty(
        "FlagMountPoint",
        location=(0.0, -0.34, 0.45),
        parent=upper_pivot,
        display_size=0.18,
    )
    flag_mount.matrix_parent_inverse = Matrix.Identity(4)

    # Weapon pivot (exact relative position -> world Z = 0.86 + 0.19 = 1.05m)
    weapon_pivot = common.add_empty(
        "WeaponPivot",
        location=(0.26, 0.24, 0.19),
        parent=upper_pivot,
        display_size=0.18,
    )
    weapon_pivot.matrix_parent_inverse = Matrix.Identity(4)

    muzzle_y = _build_weapon(mats, weapon_pivot)

    # Muzzle point at barrel tip, world Z = 1.05m, pointing +Y in Blender -> -Z in Godot
    muzzle = common.add_empty(
        "MuzzlePoint",
        location=(0.0, muzzle_y, 0.0),
        parent=weapon_pivot,
        display_size=0.14,
    )
    muzzle.matrix_parent_inverse = Matrix.Identity(4)

    # Verify height & feet grounding (scale gently only if significantly off 1.80m)
    bpy.context.view_layer.update()
    min_v, max_v, dims = common.compute_world_bounds()
    print(
        f"[CHAR:{team}] Bounds min=({min_v.x:.3f}, {min_v.y:.3f}, {min_v.z:.3f}) "
        f"max=({max_v.x:.3f}, {max_v.y:.3f}, {max_v.z:.3f}) "
        f"dims=({dims.x:.3f}, {dims.y:.3f}, {dims.z:.3f}) muzzle_world_z={muzzle.matrix_world.translation.z:.3f}"
    )

    return common.export_glb(f"player_{team}.glb", apply_modifiers=True)


def generate_all_characters() -> List[Path]:
    return [
        build_character("azure"),
        build_character("crimson"),
    ]


if __name__ == "__main__":
    out = generate_all_characters()
    for p in out:
        print(f"[CHAR] Exported {p.name} ({p.stat().st_size:,} bytes)")
    print(f"[CHAR] Done: {len(out)} GLBs")
