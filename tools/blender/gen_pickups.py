"""
High-readability gameplay pickup model generator (Blender 5.3.0).

Exports into assets/models/:
  - pickup_health_bottle.glb  (H ≈ 0.90m, Ø ≈ 0.56m, rounded glossy emerald med-bottle + white crosses)
  - pickup_super_star.glb     (H ≈ 1.05m, W ≈ 1.05m, plump beveled 5-pointed golden power star)
"""

from __future__ import annotations

import math
import sys
from pathlib import Path
from typing import List, Sequence, Tuple

import bmesh
import bpy
from mathutils import Vector

SCRIPT_DIR = Path(__file__).resolve().parent
if str(SCRIPT_DIR) not in sys.path:
    sys.path.insert(0, str(SCRIPT_DIR))

import common


def _create_lathe_bmesh(profile: Sequence[Tuple[float, float]], segments: int = 36) -> bmesh.types.BMesh:
    bm = bmesh.new()
    rings: List[List[bmesh.types.BMVert]] = []
    for r, z in profile:
        if r <= 1e-4:
            rings.append([bm.verts.new((0.0, 0.0, z))])
        else:
            ring = []
            for s in range(segments):
                ang = (s / segments) * math.tau
                ring.append(bm.verts.new((r * math.cos(ang), r * math.sin(ang), z)))
            rings.append(ring)

    for i in range(len(rings) - 1):
        a = rings[i]
        b = rings[i + 1]
        if len(a) == 1 and len(b) > 1:
            pole = a[0]
            for s in range(segments):
                sn = (s + 1) % segments
                bm.faces.new((pole, b[sn], b[s]))
        elif len(a) > 1 and len(b) == 1:
            pole = b[0]
            for s in range(segments):
                sn = (s + 1) % segments
                bm.faces.new((a[s], a[sn], pole))
        elif len(a) > 1 and len(b) > 1:
            for s in range(segments):
                sn = (s + 1) % segments
                bm.faces.new((a[s], a[sn], b[sn], b[s]))

    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    return bm


def _add_medical_cross(
    prefix: str,
    y_pos: float,
    z_pos: float,
    arm_len: float,
    arm_thick: float,
    depth: float,
    material: bpy.types.Material,
) -> None:
    common.add_box(
        f"{prefix}_Vert",
        size=(arm_thick, depth, arm_len),
        location=(0.0, y_pos, z_pos),
        bevel=0.008,
        bevel_segments=1,
        material=material,
        smooth=True,
    )
    common.add_box(
        f"{prefix}_Horiz",
        size=(arm_len, depth, arm_thick),
        location=(0.0, y_pos, z_pos),
        bevel=0.008,
        bevel_segments=1,
        material=material,
        smooth=True,
    )


def _scale_scene_to_dims(target_height: float, max_width: float) -> None:
    common.apply_transforms(rotation=True, scale=True)
    _, _, dims = common.compute_world_bounds()
    s_h = target_height / max(dims.z, 1e-4)
    # Uniformly scale to target height; clamp slightly only if width exceeds spec noticeably
    s_w = max_width / max(dims.x, dims.y, 1e-4)
    s = s_h if abs(dims.x * s_h - max_width) < 0.08 else min(s_h, s_w)
    for obj in bpy.context.scene.objects:
        if obj.type == "MESH" and obj.parent is None:
            obj.scale = (obj.scale.x * s, obj.scale.y * s, obj.scale.z * s)
            obj.location = obj.location * s
    common.apply_transforms(rotation=True, scale=True)
    common.ground_to_z0(center_xy=True)


# ---------------------------------------------------------------------------
# 1. Health Bottle Pickup (H ≈ 0.90m, Ø ≈ 0.56m)
# ---------------------------------------------------------------------------
def build_pickup_health_bottle() -> Path:
    common.reset_scene()

    glass_mat = common.make_pbr_material(
        "Mat_HealthBottle_Glass",
        "#10B981",
        metallic=0.0,
        roughness=0.16,
        specular=0.72,
        coat_weight=0.85,
        coat_roughness=0.08,
    )
    liquid_glow_mat = common.make_pbr_material(
        "Mat_HealthBottle_Glow",
        "#34D399",
        metallic=0.0,
        roughness=0.20,
        specular=0.65,
        coat_weight=0.6,
        emission_color="#34D399",
        emission_strength=1.6,
    )
    white_mat = common.make_pbr_material(
        "Mat_HealthBottle_White",
        "#F8FAFC",
        metallic=0.0,
        roughness=0.26,
        coat_weight=0.35,
    )
    cross_glow_mat = common.make_pbr_material(
        "Mat_HealthBottle_Cross",
        "#FFFFFF",
        metallic=0.0,
        roughness=0.22,
        emission_color="#ECFDF5",
        emission_strength=0.45,
    )

    # Rounded glossy emerald med-bottle lathe profile (Ø 0.56m, H 0.90m)
    profile = [
        (0.0, 0.0),
        (0.18, 0.0),
        (0.24, 0.03),
        (0.275, 0.09),
        (0.28, 0.16),
        (0.28, 0.48),
        (0.265, 0.56),
        (0.225, 0.625),
        (0.155, 0.675),
        (0.140, 0.71),
        (0.140, 0.76),
        (0.0, 0.76),
    ]
    bm_body = _create_lathe_bmesh(profile, segments=40)
    common.create_mesh_object("HealthBottle_Body", bm_body, material=glass_mat, smooth=True)

    # Bright glowing emerald liquid core band around mid-belly
    glow_profile = [
        (0.260, 0.18),
        (0.292, 0.20),
        (0.295, 0.34),
        (0.292, 0.48),
        (0.260, 0.50),
    ]
    bm_glow = _create_lathe_bmesh(glow_profile, segments=40)
    common.create_mesh_object("HealthBottle_LiquidBand", bm_glow, material=liquid_glow_mat, smooth=True)

    # Recessed/proud white label collar rings framing the liquid band
    for idx, rz in enumerate((0.18, 0.50)):
        common.add_cylinder(
            f"HealthBottle_Rim_{idx}",
            radius=0.296,
            height=0.036,
            segments=36,
            location=(0.0, 0.0, rz),
            material=white_mat,
            smooth=True,
            bottom_at_z=False,
        )

    # Crisp white neck collar & screw cap (reaches Z = 0.90m)
    common.add_cylinder(
        "HealthBottle_NeckCollar",
        radius=0.165,
        height=0.055,
        segments=32,
        location=(0.0, 0.0, 0.685),
        material=white_mat,
        smooth=True,
        bottom_at_z=True,
    )
    common.add_cylinder(
        "HealthBottle_ScrewCap",
        radius=0.175,
        radius_top=0.168,
        height=0.155,
        segments=28,
        location=(0.0, 0.0, 0.745),
        material=white_mat,
        smooth=True,
        bottom_at_z=True,
    )
    # Cap grip ribs around circumference
    for i in range(12):
        ang = (i / 12.0) * math.tau
        common.add_box(
            f"HealthBottle_CapRib_{i}",
            size=(0.022, 0.024, 0.115),
            location=(math.cos(ang) * 0.173, math.sin(ang) * 0.173, 0.822),
            rotation=(0.0, 0.0, ang + math.pi * 0.5),
            bevel=0.005,
            bevel_segments=1,
            material=white_mat,
            smooth=True,
        )

    # Top medical cross badge on cap lid (super readable from 53° overhead camera!)
    common.add_cylinder(
        "HealthBottle_CapBadgeDisc",
        radius=0.125,
        height=0.018,
        segments=24,
        location=(0.0, 0.0, 0.896),
        material=liquid_glow_mat,
        smooth=True,
        bottom_at_z=True,
    )
    common.add_box(
        "HealthBottle_CapCrossV",
        size=(0.048, 0.165, 0.022),
        location=(0.0, 0.0, 0.908),
        bevel=0.006,
        bevel_segments=1,
        material=cross_glow_mat,
        smooth=True,
    )
    common.add_box(
        "HealthBottle_CapCrossH",
        size=(0.165, 0.048, 0.022),
        location=(0.0, 0.0, 0.908),
        bevel=0.006,
        bevel_segments=1,
        material=cross_glow_mat,
        smooth=True,
    )

    # Bold raised white medical cross (+) emblems on front (+Y) and back (-Y)
    _add_medical_cross("HealthBottle_CrossFront", 0.302, 0.34, 0.255, 0.088, 0.052, cross_glow_mat)
    _add_medical_cross("HealthBottle_CrossBack", -0.302, 0.34, 0.255, 0.088, 0.052, cross_glow_mat)

    # Subtle side glossy badges on +X / -X for 360° readability
    for side in (-1.0, 1.0):
        common.add_box(
            f"HealthBottle_CrossSideV_{int(side)}",
            size=(0.048, 0.072, 0.205),
            location=(side * 0.298, 0.0, 0.34),
            bevel=0.007,
            bevel_segments=1,
            material=cross_glow_mat,
            smooth=True,
        )
        common.add_box(
            f"HealthBottle_CrossSideH_{int(side)}",
            size=(0.048, 0.205, 0.072),
            location=(side * 0.298, 0.0, 0.34),
            bevel=0.007,
            bevel_segments=1,
            material=cross_glow_mat,
            smooth=True,
        )

    _scale_scene_to_dims(target_height=0.90, max_width=0.62)
    return common.export_glb("pickup_health_bottle.glb")


# ---------------------------------------------------------------------------
# 2. Super Star Power-Up (H ≈ 1.05m, W ≈ 1.05m)
# ---------------------------------------------------------------------------
def build_pickup_super_star() -> Path:
    common.reset_scene()

    gold_mat = common.make_pbr_material(
        "Mat_SuperStar_Gold",
        "#FFD41F",
        metallic=0.35,
        roughness=0.18,
        specular=0.85,
        coat_weight=0.85,
        coat_roughness=0.08,
        emission_color="#FFC82C",
        emission_strength=1.4,
    )
    ridge_mat = common.make_pbr_material(
        "Mat_SuperStar_Ridge",
        "#FFF3A1",
        metallic=0.45,
        roughness=0.14,
        coat_weight=0.9,
        emission_color="#FFE066",
        emission_strength=1.75,
    )
    eye_mat = common.make_pbr_material(
        "Mat_SuperStar_Eye",
        "#181B22",
        metallic=0.1,
        roughness=0.10,
        specular=0.9,
        coat_weight=0.95,
        coat_roughness=0.04,
    )

    # Build plump beveled 5-pointed Super Mario-style star centered on X=0, facing +Y/-Y
    bm = bmesh.new()
    outer_r = 0.54
    inner_r = 0.275
    points = 10  # 5 outer + 5 inner alternating

    # Perimeter silhouette vertices (XZ plane, slight plumpness in Y)
    ring_rim: List[bmesh.types.BMVert] = []
    ring_front_bevel: List[bmesh.types.BMVert] = []
    ring_back_bevel: List[bmesh.types.BMVert] = []
    ring_front_puff: List[bmesh.types.BMVert] = []
    ring_back_puff: List[bmesh.types.BMVert] = []

    for i in range(points):
        # Start straight up (+Z = +pi/2)
        ang = math.pi * 0.5 + (i / points) * math.tau
        is_tip = (i % 2 == 0)
        r = outer_r if is_tip else inner_r
        cx = math.cos(ang)
        cz = math.sin(ang)

        # Slightly soften outer tips by pulling ring rim smoothly
        ring_rim.append(bm.verts.new((cx * r, 0.0, cz * r)))

        # Crisp mid-bevel shoulder contour (gives gorgeous catch-lights!)
        bevel_scale = 0.86 if is_tip else 0.90
        bevel_y = 0.072 if is_tip else 0.115
        ring_front_bevel.append(bm.verts.new((cx * r * bevel_scale, bevel_y, cz * r * bevel_scale)))
        ring_back_bevel.append(bm.verts.new((cx * r * bevel_scale, -bevel_y, cz * r * bevel_scale)))

        # Plump inner ridge contour leading smoothly into rounded center dome
        puff_scale = 0.48 if is_tip else 0.62
        puff_y = 0.145 if is_tip else 0.175
        ring_front_puff.append(bm.verts.new((cx * r * puff_scale, puff_y, cz * r * puff_scale)))
        ring_back_puff.append(bm.verts.new((cx * r * puff_scale, -puff_y, cz * r * puff_scale)))

    # Sculpted rounded center apexes
    apex_front = bm.verts.new((0.0, 0.245, 0.0))
    apex_back = bm.verts.new((0.0, -0.245, 0.0))

    for i in range(points):
        ni = (i + 1) % points
        # Front bevel strip
        bm.faces.new((ring_rim[i], ring_rim[ni], ring_front_bevel[ni], ring_front_bevel[i]))
        # Front sculpted dome slope
        bm.faces.new((ring_front_bevel[i], ring_front_bevel[ni], ring_front_puff[ni], ring_front_puff[i]))
        # Front center cap
        bm.faces.new((ring_front_puff[i], ring_front_puff[ni], apex_front))

        # Back bevel strip
        bm.faces.new((ring_rim[ni], ring_rim[i], ring_back_bevel[i], ring_back_bevel[ni]))
        # Back sculpted dome slope
        bm.faces.new((ring_back_bevel[ni], ring_back_bevel[i], ring_back_puff[i], ring_back_puff[ni]))
        # Back center cap
        bm.faces.new((ring_back_puff[ni], ring_back_puff[i], apex_back))

    # Bevel edges subtly for plush Nintendo toy-gold highlights
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    star = common.create_mesh_object("SuperStar_Body", bm, material=gold_mat, smooth=True)
    # Give crisp subtle faceted bevels on star ridges
    common.add_bevel_modifier(star, width=0.018, segments=2, angle_limit_deg=24.0)
    common.assign_material(star, ridge_mat, 1)

    # Highlight the outer edge rim gently using vertex-free ring trim halo
    # Wait: keep polygon smoothing clean; add plump glossy eyes on +Y and -Y faces
    for side in (-1.0, 1.0):
        for ex in (-0.088, 0.088):
            common.add_sphere(
                f"SuperStar_Eye_{int(side)}_{int(ex * 100)}",
                radius=0.042,
                segments=14,
                ring_count=10,
                location=(ex, side * 0.212, 0.032),
                scale=(0.68, 0.45, 1.78),
                material=eye_mat,
                smooth=True,
            )
            # Tiny sparkling specular glint dot inside eye
            common.add_sphere(
                f"SuperStar_EyeHighlight_{int(side)}_{int(ex * 100)}",
                radius=0.014,
                segments=10,
                ring_count=8,
                location=(ex - side * 0.008, side * 0.228, 0.068),
                material=ridge_mat,
                smooth=True,
            )

    _scale_scene_to_dims(target_height=1.05, max_width=1.08)
    return common.export_glb("pickup_super_star.glb", apply_modifiers=True)


def generate_all_pickups() -> List[Path]:
    return [
        build_pickup_health_bottle(),
        build_pickup_super_star(),
    ]


if __name__ == "__main__":
    out = generate_all_pickups()
    for p in out:
        print(f"[PICKUP] Exported {p.name} ({p.stat().st_size:,} bytes)")
    print(f"[PICKUP] Done: {len(out)} GLBs")
