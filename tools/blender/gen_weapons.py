"""
Stylized 4-tier paintball weapon model generator (Blender 5.3.0).

Exports into assets/models/ in EXACT WeaponPivot local space
(receiver/grip origin at (0, 0, 0), barrel pointing along +Y -> Godot -Z,
each containing an Empty named `MuzzlePoint` at exact barrel tip):
  - weapon_t1_carbine.glb   (T1 Standard Marker,  muzzle_y = 0.74)
  - weapon_t2_smg.glb       (T2 Cyclone SMG,      muzzle_y = 0.66)
  - weapon_t3_shotgun.glb   (T3 Splash Shotgun,   muzzle_y = 0.78)
  - weapon_t4_railgun.glb   (T4 Apex Railgun,     muzzle_y = 0.96)
"""

from __future__ import annotations

import math
import sys
from pathlib import Path
from typing import List

import bpy
from mathutils import Euler, Matrix, Vector

SCRIPT_DIR = Path(__file__).resolve().parent
if str(SCRIPT_DIR) not in sys.path:
    sys.path.insert(0, str(SCRIPT_DIR))

import common


def _make_weapon_materials() -> dict:
    return {
        "cobalt": common.make_pbr_material(
            "Mat_WpnCobalt",
            "#147EFB",
            metallic=0.18,
            roughness=0.28,
            coat_weight=0.42,
            coat_roughness=0.14,
        ),
        "cobalt_dark": common.make_pbr_material(
            "Mat_WpnCobaltDark",
            "#0B2A4A",
            metallic=0.22,
            roughness=0.42,
        ),
        "titanium": common.make_metal_material("Mat_WpnTitanium", "#C9D4E0", metallic=0.88, roughness=0.22),
        "aluminum": common.make_metal_material("Mat_WpnAluminum", "#DCE3EB", metallic=0.92, roughness=0.20),
        "gunmetal": common.make_metal_material("Mat_WpnGunmetal", "#3B4450", metallic=0.84, roughness=0.34),
        "rubber": common.make_rubber_material("Mat_WpnRubber", "#20242B"),
        "white": common.make_pbr_material("Mat_WpnWhite", "#F8FAFC", metallic=0.05, roughness=0.26, coat_weight=0.3),
        "sky": common.make_emissive_material("Mat_WpnSky", "#38BDF8", strength=1.45, roughness=0.2),
        "cyan": common.make_emissive_material("Mat_WpnCyan", "#22D3EE", strength=2.0, roughness=0.18),
        "yellow": common.make_pbr_material(
            "Mat_WpnYellow",
            "#FFD41F",
            metallic=0.10,
            roughness=0.26,
            coat_weight=0.38,
            emission_color="#FFC82C",
            emission_strength=0.35,
        ),
        "gold": common.make_emissive_material("Mat_WpnGold", "#FACC15", strength=2.2, roughness=0.16),
        "magenta": common.make_emissive_material("Mat_WpnMagenta", "#F472B6", strength=2.4, roughness=0.15),
        "visor": common.make_pbr_material(
            "Mat_WpnOpticLens",
            "#0EA5E9",
            metallic=0.55,
            roughness=0.08,
            specular=0.95,
            coat_weight=0.95,
            emission_color="#38BDF8",
            emission_strength=1.25,
        ),
    }


def _finalize_weapon(
    root_name: str,
    mesh_name: str,
    parts: List[bpy.types.Object],
    muzzle_y: float,
    filename: str,
) -> Path:
    root = common.add_empty(root_name, location=(0.0, 0.0, 0.0), display_size=0.16)

    # Join parts into one clean multi-material mesh centered at WeaponPivot origin (0,0,0)
    bpy.ops.object.select_all(action="DESELECT")
    for p in parts:
        p.select_set(True)
    bpy.context.view_layer.objects.active = parts[0]
    bpy.ops.object.transform_apply(location=False, rotation=True, scale=True)
    bpy.ops.object.join()

    joined = bpy.context.view_layer.objects.active
    joined.name = mesh_name
    joined.data.name = f"{mesh_name}_Data"
    shift = joined.location.copy()
    if shift.length_squared > 1e-10:
        for v in joined.data.vertices:
            v.co += shift
        joined.data.update()
    joined.location = Vector((0.0, 0.0, 0.0))
    joined.rotation_euler = Euler((0.0, 0.0, 0.0), "XYZ")
    joined.scale = Vector((1.0, 1.0, 1.0))
    joined.parent = root
    joined.matrix_parent_inverse = Matrix.Identity(4)

    muzzle = common.add_empty("MuzzlePoint", location=(0.0, muzzle_y, 0.0), parent=root, display_size=0.12)
    muzzle.matrix_parent_inverse = Matrix.Identity(4)

    bpy.context.view_layer.update()
    min_v, max_v, dims = common.compute_world_bounds([joined])
    print(
        f"[WEAPON:{filename}] dims=({dims.x:.3f}, {dims.y:.3f}, {dims.z:.3f}) "
        f"y=[{min_v.y:.3f}, {max_v.y:.3f}] muzzle_y={muzzle_y:.3f}"
    )
    return common.export_glb(filename, apply_modifiers=True)


def _add_common_grip_and_stock(parts: List[bpy.types.Object], mats: dict, stock_len: float = 0.16) -> None:
    # Angled ergonomic pistol grip
    parts.append(
        common.add_box(
            "Grip",
            size=(0.056, 0.076, 0.165),
            location=(0.0, 0.04, -0.105),
            rotation=(-0.22, 0.0, 0.0),
            bevel=0.012,
            bevel_segments=1,
            material=mats["rubber"],
            smooth=True,
        )
    )
    # Trigger guard
    parts.append(
        common.add_box(
            "TriggerGuard",
            size=(0.042, 0.095, 0.024),
            location=(0.0, 0.115, -0.082),
            bevel=0.005,
            bevel_segments=1,
            material=mats["gunmetal"],
            smooth=False,
        )
    )
    # Rear stock / mini regulator rail
    parts.append(
        common.add_box(
            "Stock",
            size=(0.068, stock_len, 0.090),
            location=(0.0, -0.01 - stock_len * 0.5, -0.01),
            bevel=0.014,
            bevel_segments=1,
            material=mats["rubber"],
            smooth=True,
        )
    )


# ---------------------------------------------------------------------------
# 1. T1 Standard Marker (muzzle_y = 0.74)
# ---------------------------------------------------------------------------
def build_weapon_t1_carbine() -> Path:
    common.reset_scene()
    mats = _make_weapon_materials()
    parts: List[bpy.types.Object] = []
    muzzle_y = 0.74

    _add_common_grip_and_stock(parts, mats, stock_len=0.16)

    # Receiver body
    parts.append(
        common.add_box(
            "Receiver",
            size=(0.090, 0.42, 0.118),
            location=(0.0, 0.16, 0.0),
            bevel=0.016,
            bevel_segments=2,
            material=mats["gunmetal"],
            smooth=True,
        )
    )
    for side in (-1.0, 1.0):
        parts.append(
            common.add_box(
                f"SidePanel_{int(side)}",
                size=(0.024, 0.28, 0.074),
                location=(side * 0.045, 0.15, 0.01),
                bevel=0.006,
                bevel_segments=1,
                material=mats["cobalt"],
                smooth=True,
            )
        )
    # Forward vertical regulator foregrip
    parts.append(
        common.add_cylinder(
            "Foregrip",
            radius=0.032,
            height=0.145,
            segments=12,
            location=(0.0, 0.26, -0.095),
            material=mats["rubber"],
            smooth=True,
            bottom_at_z=False,
        )
    )
    # Top rail sight accent
    parts.append(
        common.add_box(
            "TopRail",
            size=(0.034, 0.23, 0.024),
            location=(0.0, 0.06, 0.068),
            bevel=0.004,
            bevel_segments=1,
            material=mats["white"],
            smooth=False,
        )
    )
    # Brushed aluminum single barrel
    parts.append(
        common.add_cylinder(
            "BarrelBack",
            radius=0.034,
            height=0.14,
            segments=16,
            location=(0.0, 0.41, 0.0),
            rotation=(math.pi * 0.5, 0.0, 0.0),
            material=mats["cobalt"],
            smooth=True,
            bottom_at_z=False,
        )
    )
    parts.append(
        common.add_cylinder(
            "BarrelFront",
            radius=0.025,
            height=0.28,
            segments=16,
            location=(0.0, 0.58, 0.0),
            rotation=(math.pi * 0.5, 0.0, 0.0),
            material=mats["aluminum"],
            smooth=True,
            bottom_at_z=False,
        )
    )
    # Sky-blue muzzle tip
    parts.append(
        common.add_cylinder(
            "MuzzleTip",
            radius=0.032,
            height=0.052,
            segments=16,
            location=(0.0, muzzle_y - 0.026, 0.0),
            rotation=(math.pi * 0.5, 0.0, 0.0),
            material=mats["sky"],
            smooth=True,
            bottom_at_z=False,
        )
    )
    # Classic top spherical hopper
    parts.append(
        common.add_cylinder(
            "FeedNeck",
            radius=0.034,
            height=0.095,
            segments=14,
            location=(0.0, 0.22, 0.092),
            material=mats["titanium"],
            smooth=True,
            bottom_at_z=False,
        )
    )
    parts.append(
        common.add_sphere(
            "Hopper",
            radius=0.118,
            segments=20,
            ring_count=14,
            location=(0.0, 0.215, 0.212),
            scale=(0.94, 1.30, 0.96),
            material=mats["cobalt"],
            smooth=True,
        )
    )
    parts.append(
        common.add_cylinder(
            "HopperBand",
            radius=0.121,
            height=0.032,
            segments=20,
            location=(0.0, 0.215, 0.212),
            rotation=(math.pi * 0.5, 0.0, 0.0),
            material=mats["rubber"],
            smooth=True,
            bottom_at_z=False,
        )
    )
    parts.append(
        common.add_cylinder(
            "HopperLid",
            radius=0.062,
            height=0.028,
            segments=16,
            location=(0.0, 0.165, 0.312),
            rotation=(-0.18, 0.0, 0.0),
            material=mats["white"],
            smooth=True,
            bottom_at_z=False,
        )
    )

    return _finalize_weapon("WeaponT1Carbine", "T1Carbine_Mesh", parts, muzzle_y, "weapon_t1_carbine.glb")


# ---------------------------------------------------------------------------
# 2. T2 Cyclone SMG (muzzle_y = 0.66)
# ---------------------------------------------------------------------------
def build_weapon_t2_smg() -> Path:
    common.reset_scene()
    mats = _make_weapon_materials()
    parts: List[bpy.types.Object] = []
    muzzle_y = 0.66

    _add_common_grip_and_stock(parts, mats, stock_len=0.12)

    # Compact chunky SMG receiver
    parts.append(
        common.add_box(
            "Receiver",
            size=(0.112, 0.38, 0.132),
            location=(0.0, 0.15, 0.005),
            bevel=0.018,
            bevel_segments=2,
            material=mats["cobalt_dark"],
            smooth=True,
        )
    )
    # Bright cyan speed stripes along receiver flanks & top
    for side in (-1.0, 1.0):
        parts.append(
            common.add_box(
                f"SpeedStripe_{int(side)}",
                size=(0.024, 0.31, 0.044),
                location=(side * 0.056, 0.16, 0.025),
                bevel=0.006,
                bevel_segments=1,
                material=mats["cyan"],
                smooth=True,
            )
        )
        parts.append(
            common.add_box(
                f"SpeedStripeLow_{int(side)}",
                size=(0.022, 0.26, 0.028),
                location=(side * 0.054, 0.18, -0.028),
                bevel=0.005,
                bevel_segments=1,
                material=mats["white"],
                smooth=True,
            )
        )
    # Compact angled foregrip
    parts.append(
        common.add_box(
            "Foregrip",
            size=(0.054, 0.105, 0.115),
            location=(0.0, 0.295, -0.085),
            rotation=(0.35, 0.0, 0.0),
            bevel=0.012,
            bevel_segments=1,
            material=mats["rubber"],
            smooth=True,
        )
    )
    # Vented rapid-fire barrel shroud
    parts.append(
        common.add_cylinder(
            "Shroud",
            radius=0.058,
            height=0.30,
            segments=12,
            location=(0.0, 0.45, 0.0),
            rotation=(math.pi * 0.5, 0.0, 0.0),
            material=mats["gunmetal"],
            smooth=False,
            bottom_at_z=False,
        )
    )
    # Vent cooling collars along shroud
    for idx, cy in enumerate((0.36, 0.44, 0.52)):
        parts.append(
            common.add_cylinder(
                f"VentRing_{idx}",
                radius=0.066,
                height=0.028,
                segments=16,
                location=(0.0, cy, 0.0),
                rotation=(math.pi * 0.5, 0.0, 0.0),
                material=mats["cyan"] if idx == 1 else mats["titanium"],
                smooth=True,
                bottom_at_z=False,
            )
        )
    # Inner rapid-fire barrel + glowing cyan flared muzzle collar
    parts.append(
        common.add_cylinder(
            "BarrelCore",
            radius=0.026,
            height=0.28,
            segments=14,
            location=(0.0, 0.50, 0.0),
            rotation=(math.pi * 0.5, 0.0, 0.0),
            material=mats["aluminum"],
            smooth=True,
            bottom_at_z=False,
        )
    )
    parts.append(
        common.add_cylinder(
            "MuzzleTip",
            radius=0.044,
            radius_top=0.036,
            height=0.068,
            segments=16,
            location=(0.0, muzzle_y - 0.034, 0.0),
            rotation=(math.pi * 0.5, 0.0, 0.0),
            material=mats["cyan"],
            smooth=True,
            bottom_at_z=False,
        )
    )
    # Oversized dual-pod high-capacity drum hopper on top
    parts.append(
        common.add_cylinder(
            "FeedNeck",
            radius=0.040,
            height=0.095,
            segments=14,
            location=(0.0, 0.19, 0.095),
            material=mats["titanium"],
            smooth=True,
            bottom_at_z=False,
        )
    )
    for side in (-1.0, 1.0):
        parts.append(
            common.add_cylinder(
                f"DrumPod_{int(side)}",
                radius=0.118,
                height=0.135,
                segments=22,
                location=(side * 0.095, 0.185, 0.215),
                rotation=(math.pi * 0.5, 0.0, 0.0),
                material=mats["cobalt"],
                smooth=True,
                bottom_at_z=False,
            )
        )
        parts.append(
            common.add_cylinder(
                f"DrumCap_{int(side)}",
                radius=0.072,
                height=0.152,
                segments=18,
                location=(side * 0.095, 0.185, 0.215),
                rotation=(math.pi * 0.5, 0.0, 0.0),
                material=mats["cyan"],
                smooth=True,
                bottom_at_z=False,
            )
        )
    parts.append(
        common.add_box(
            "DrumBridge",
            size=(0.19, 0.125, 0.115),
            location=(0.0, 0.185, 0.215),
            bevel=0.02,
            bevel_segments=1,
            material=mats["white"],
            smooth=True,
        )
    )

    return _finalize_weapon("WeaponT2SMG", "T2SMG_Mesh", parts, muzzle_y, "weapon_t2_smg.glb")


# ---------------------------------------------------------------------------
# 3. T3 Splash Shotgun (muzzle_y = 0.78)
# ---------------------------------------------------------------------------
def build_weapon_t3_shotgun() -> Path:
    common.reset_scene()
    mats = _make_weapon_materials()
    parts: List[bpy.types.Object] = []
    muzzle_y = 0.78

    _add_common_grip_and_stock(parts, mats, stock_len=0.20)

    # Heavy reinforced shotgun receiver
    parts.append(
        common.add_box(
            "Receiver",
            size=(0.145, 0.44, 0.155),
            location=(0.0, 0.17, 0.01),
            bevel=0.022,
            bevel_segments=2,
            material=mats["gunmetal"],
            smooth=True,
        )
    )
    # Bold canary-yellow tactical hazard bands
    for by in (0.04, 0.26):
        parts.append(
            common.add_box(
                f"HazardBand_{int(by * 100)}",
                size=(0.158, 0.078, 0.168),
                location=(0.0, by, 0.01),
                bevel=0.012,
                bevel_segments=1,
                material=mats["yellow"],
                smooth=True,
            )
        )
    # Chunky ribbed pump-action foregrip under barrels
    parts.append(
        common.add_cylinder(
            "PumpHandle",
            radius=0.068,
            height=0.24,
            segments=14,
            location=(0.0, 0.41, -0.078),
            rotation=(math.pi * 0.5, 0.0, 0.0),
            material=mats["rubber"],
            smooth=False,
            bottom_at_z=False,
        )
    )
    for ry in (0.33, 0.39, 0.45, 0.51):
        parts.append(
            common.add_cylinder(
                f"PumpRib_{int(ry * 100)}",
                radius=0.074,
                height=0.022,
                segments=14,
                location=(0.0, ry, -0.078),
                rotation=(math.pi * 0.5, 0.0, 0.0),
                material=mats["yellow"],
                smooth=True,
                bottom_at_z=False,
            )
        )

    # Iconic clustered tri-barrel paint cannon
    tri_offsets = ((0.0, 0.045), (-0.044, -0.026), (0.044, -0.026))
    for idx, (ox, oz) in enumerate(tri_offsets):
        parts.append(
            common.add_cylinder(
                f"Barrel_{idx}",
                radius=0.036,
                height=0.40,
                segments=16,
                location=(ox, 0.55, oz),
                rotation=(math.pi * 0.5, 0.0, 0.0),
                material=mats["aluminum"],
                smooth=True,
                bottom_at_z=False,
            )
        )
        parts.append(
            common.add_cylinder(
                f"BarrelTip_{idx}",
                radius=0.042,
                radius_top=0.048,
                height=0.056,
                segments=16,
                location=(ox, muzzle_y - 0.028, oz),
                rotation=(math.pi * 0.5, 0.0, 0.0),
                material=mats["yellow"],
                smooth=True,
                bottom_at_z=False,
            )
        )
    # Heavy barrel clamp collar
    parts.append(
        common.add_cylinder(
            "BarrelClamp",
            radius=0.095,
            height=0.068,
            segments=18,
            location=(0.0, 0.62, 0.0),
            rotation=(math.pi * 0.5, 0.0, 0.0),
            material=mats["cobalt_dark"],
            smooth=True,
            bottom_at_z=False,
        )
    )
    parts.append(
        common.add_cylinder(
            "BarrelClampStripe",
            radius=0.100,
            height=0.026,
            segments=18,
            location=(0.0, 0.62, 0.0),
            rotation=(math.pi * 0.5, 0.0, 0.0),
            material=mats["gold"],
            smooth=True,
            bottom_at_z=False,
        )
    )

    # Big chunky cylindrical drum paint loader on top
    parts.append(
        common.add_cylinder(
            "FeedNeck",
            radius=0.048,
            height=0.09,
            segments=16,
            location=(0.0, 0.16, 0.115),
            material=mats["titanium"],
            smooth=True,
            bottom_at_z=False,
        )
    )
    parts.append(
        common.add_cylinder(
            "BigDrum",
            radius=0.162,
            height=0.175,
            segments=24,
            location=(0.0, 0.16, 0.255),
            rotation=(math.pi * 0.5, 0.0, 0.0),
            material=mats["cobalt"],
            smooth=True,
            bottom_at_z=False,
        )
    )
    parts.append(
        common.add_cylinder(
            "BigDrumRing",
            radius=0.170,
            height=0.044,
            segments=24,
            location=(0.0, 0.16, 0.255),
            rotation=(math.pi * 0.5, 0.0, 0.0),
            material=mats["yellow"],
            smooth=True,
            bottom_at_z=False,
        )
    )
    parts.append(
        common.add_cylinder(
            "BigDrumCap",
            radius=0.092,
            height=0.195,
            segments=20,
            location=(0.0, 0.16, 0.255),
            rotation=(math.pi * 0.5, 0.0, 0.0),
            material=mats["rubber"],
            smooth=True,
            bottom_at_z=False,
        )
    )

    return _finalize_weapon("WeaponT3Shotgun", "T3Shotgun_Mesh", parts, muzzle_y, "weapon_t3_shotgun.glb")


# ---------------------------------------------------------------------------
# 4. T4 Apex Railgun (muzzle_y = 0.96)
# ---------------------------------------------------------------------------
def build_weapon_t4_railgun() -> Path:
    common.reset_scene()
    mats = _make_weapon_materials()
    parts: List[bpy.types.Object] = []
    muzzle_y = 0.96

    _add_common_grip_and_stock(parts, mats, stock_len=0.22)

    # Sleek cobalt/titanium railgun chassis
    parts.append(
        common.add_box(
            "ChassisCore",
            size=(0.122, 0.48, 0.148),
            location=(0.0, 0.16, 0.01),
            bevel=0.020,
            bevel_segments=2,
            material=mats["cobalt_dark"],
            smooth=True,
        )
    )
    for side in (-1.0, 1.0):
        parts.append(
            common.add_box(
                f"ChassisArmor_{int(side)}",
                size=(0.032, 0.38, 0.092),
                location=(side * 0.056, 0.16, 0.015),
                bevel=0.010,
                bevel_segments=1,
                material=mats["titanium"],
                smooth=True,
            )
        )
        parts.append(
            common.add_box(
                f"ChassisGlow_{int(side)}",
                size=(0.018, 0.30, 0.026),
                location=(side * 0.072, 0.19, 0.018),
                bevel=0.005,
                bevel_segments=1,
                material=mats["magenta"],
                smooth=True,
            )
        )

    # Support hand foregrip shroud
    parts.append(
        common.add_box(
            "ForeShroud",
            size=(0.084, 0.18, 0.070),
            location=(0.0, 0.365, -0.070),
            bevel=0.014,
            bevel_segments=1,
            material=mats["cobalt"],
            smooth=True,
        )
    )

    # Elongated twin electromagnetic accelerator rails flanking glowing plasma track
    for rz, label in ((0.054, "Upper"), (-0.034, "Lower")):
        parts.append(
            common.add_box(
                f"Rail_{label}",
                size=(0.078, 0.56, 0.038),
                location=(0.0, 0.65, rz),
                bevel=0.009,
                bevel_segments=1,
                material=mats["titanium"],
                smooth=True,
            )
        )
        parts.append(
            common.add_box(
                f"RailTrim_{label}",
                size=(0.086, 0.10, 0.044),
                location=(0.0, muzzle_y - 0.06, rz),
                bevel=0.008,
                bevel_segments=1,
                material=mats["gold"],
                smooth=True,
            )
        )

    # Glowing central accelerator plasma core spine
    parts.append(
        common.add_box(
            "PlasmaCore",
            size=(0.034, 0.54, 0.038),
            location=(0.0, 0.64, 0.010),
            bevel=0.008,
            bevel_segments=1,
            material=mats["cyan"],
            smooth=True,
        )
    )
    # Alternating cyan / magenta / gold accelerator coil rings along twin rails
    coil_specs = (
        (0.45, mats["cyan"]),
        (0.57, mats["magenta"]),
        (0.69, mats["gold"]),
        (0.81, mats["magenta"]),
    )
    for idx, (cy, cmat) in enumerate(coil_specs):
        parts.append(
            common.add_box(
                f"Coil_{idx}",
                size=(0.118, 0.038, 0.148),
                location=(0.0, cy, 0.010),
                bevel=0.010,
                bevel_segments=1,
                material=cmat,
                smooth=True,
            )
        )

    # Top precision optic scope with glowing lens
    parts.append(
        common.add_box(
            "ScopeMount",
            size=(0.044, 0.18, 0.068),
            location=(0.0, 0.16, 0.112),
            bevel=0.008,
            bevel_segments=1,
            material=mats["gunmetal"],
            smooth=False,
        )
    )
    parts.append(
        common.add_cylinder(
            "ScopeBody",
            radius=0.046,
            height=0.30,
            segments=20,
            location=(0.0, 0.18, 0.175),
            rotation=(math.pi * 0.5, 0.0, 0.0),
            material=mats["cobalt"],
            smooth=True,
            bottom_at_z=False,
        )
    )
    parts.append(
        common.add_cylinder(
            "ScopeFrontBell",
            radius=0.056,
            radius_top=0.064,
            height=0.082,
            segments=20,
            location=(0.0, 0.34, 0.175),
            rotation=(math.pi * 0.5, 0.0, 0.0),
            material=mats["titanium"],
            smooth=True,
            bottom_at_z=False,
        )
    )
    parts.append(
        common.add_cylinder(
            "ScopeLens",
            radius=0.052,
            height=0.022,
            segments=20,
            location=(0.0, 0.376, 0.175),
            rotation=(math.pi * 0.5, 0.0, 0.0),
            material=mats["visor"],
            smooth=True,
            bottom_at_z=False,
        )
    )
    parts.append(
        common.add_cylinder(
            "ScopeBand",
            radius=0.052,
            height=0.032,
            segments=20,
            location=(0.0, 0.12, 0.175),
            rotation=(math.pi * 0.5, 0.0, 0.0),
            material=mats["magenta"],
            smooth=True,
            bottom_at_z=False,
        )
    )

    return _finalize_weapon("WeaponT4Railgun", "T4Railgun_Mesh", parts, muzzle_y, "weapon_t4_railgun.glb")


def generate_all_weapons() -> List[Path]:
    return [
        build_weapon_t1_carbine(),
        build_weapon_t2_smg(),
        build_weapon_t3_shotgun(),
        build_weapon_t4_railgun(),
    ]


if __name__ == "__main__":
    out = generate_all_weapons()
    for p in out:
        print(f"[WEAPON] Exported {p.name} ({p.stat().st_size:,} bytes)")
    print(f"[WEAPON] Done: {len(out)} GLBs")
