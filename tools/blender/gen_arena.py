"""
Arena architecture, flags, perimeter fencing, stadium bleachers, floodlights,
and exterior foliage generator (Blender 5.3.0).

Exports into assets/models/:
  - base_pedestal_{azure,crimson}.glb         (Ø 5.20m, H 0.28m)
  - flag_pole.glb                             (Ø 0.10m, H 4.40m)
  - flag_cloth_{azure,crimson}.glb            (24x14 quad grid, L 2.10m +X, H 1.15m +Z, x=0 pinned)
  - fence_segment_{azure,crimson,neutral}.glb (L 4.00m, D 0.24m, H 3.20m, child `ChainlinkPanel`)
  - fence_low_segment_{azure,crimson,neutral}.glb (L 4.00m, D 0.24m, H 0.95m)
  - stadium_bleacher.glb                      (W 14.0m, D 5.80m, H 5.40m, facing +Y)
  - stadium_floodlight.glb                    (H 12.5m truss tower + LED lamp bank)
  - env_tree_broadleaf.glb                    (H ~6.5m)
  - env_tree_pine.glb                         (H ~7.2m)
  - env_hedge_row.glb                         (L 4.0m, W 1.2m, H 1.3m)
"""

from __future__ import annotations

import math
import random
import sys
from pathlib import Path
from typing import List, Sequence, Tuple

import bmesh
import bpy
from mathutils import Euler, Matrix, Vector

SCRIPT_DIR = Path(__file__).resolve().parent
if str(SCRIPT_DIR) not in sys.path:
    sys.path.insert(0, str(SCRIPT_DIR))

import common

TEAM_RAIL_COLOR = {
    "azure": "azure_primary",
    "crimson": "crimson_primary",
    "neutral": "neutral_yellow",
}

TEAM_EMISSIVE = {
    "azure": "azure_accent",
    "crimson": "crimson_accent",
}


# ---------------------------------------------------------------------------
# Helpers
# ---------------------------------------------------------------------------
def _add_ring_mesh(
    name: str,
    r_inner: float,
    r_outer: float,
    height: float,
    z_bottom: float,
    segments: int,
    material: bpy.types.Material,
    smooth: bool = True,
) -> bpy.types.Object:
    bm = bmesh.new()
    z0 = z_bottom
    z1 = z_bottom + height
    prof = [(r_inner, z0), (r_outer, z0), (r_outer, z1), (r_inner, z1)]
    rings = []
    for r, z in prof:
        ring = []
        for s in range(segments):
            ang = (s / segments) * math.tau
            ring.append(bm.verts.new((r * math.cos(ang), r * math.sin(ang), z)))
        rings.append(ring)
    for i in range(4):
        a = rings[i]
        b = rings[(i + 1) % 4]
        for s in range(segments):
            sn = (s + 1) % segments
            bm.faces.new((a[s], a[sn], b[sn], b[s]))
    obj = common.create_mesh_object(name, bm, material=material, smooth=smooth)
    common.apply_sharp_angle_split(obj, 38.0)
    return obj


def _add_strut(
    name: str,
    p0: Vector,
    p1: Vector,
    radius: float,
    material: bpy.types.Material,
    segments: int = 8,
) -> bpy.types.Object:
    diff = p1 - p0
    length = diff.length
    if length < 1e-4:
        return None
    mid = (p0 + p1) * 0.5
    quat = Vector((0.0, 0.0, 1.0)).rotation_difference(diff.normalized())
    rot = quat.to_euler("XYZ")
    return common.add_cylinder(
        name,
        radius=radius,
        height=length,
        segments=segments,
        location=(mid.x, mid.y, mid.z),
        rotation=(rot.x, rot.y, rot.z),
        material=material,
        smooth=False,
        bottom_at_z=False,
    )


def _scale_scene_to_dims(
    target_dims: Tuple[float, float, float],
    center_xy: bool = True,
) -> None:
    common.apply_transforms(rotation=True, scale=True)
    _, _, dims = common.compute_world_bounds()
    sx = target_dims[0] / max(dims.x, 1e-4)
    sy = target_dims[1] / max(dims.y, 1e-4)
    sz = target_dims[2] / max(dims.z, 1e-4)
    for obj in bpy.context.scene.objects:
        if obj.type == "MESH" and obj.parent is None:
            obj.scale = (obj.scale.x * sx, obj.scale.y * sy, obj.scale.z * sz)
            obj.location = (obj.location.x * sx, obj.location.y * sy, obj.location.z * sz)
    common.apply_transforms(rotation=True, scale=True)
    common.ground_to_z0(center_xy=center_xy)


# ---------------------------------------------------------------------------
# 1. Base Pedestals (Ø 5.20m, H 0.28m)
# ---------------------------------------------------------------------------
def build_base_pedestal(team: str) -> Path:
    common.reset_scene()
    stone_light = common.make_pbr_material("Mat_PedestalStoneLight", "stone_light", metallic=0.0, roughness=0.72)
    stone_mid = common.make_pbr_material("Mat_PedestalStoneMid", "stone_mid", metallic=0.0, roughness=0.76)
    steel_mat = common.make_metal_material("Mat_PedestalSteel", "steel_grey", metallic=0.82, roughness=0.34)
    dark_steel = common.make_metal_material("Mat_PedestalSteelDark", "steel_dark", metallic=0.85, roughness=0.40)
    team_trim = common.make_pbr_material(f"Mat_PedestalTeam_{team}", TEAM_RAIL_COLOR[team], metallic=0.15, roughness=0.36, coat_weight=0.2)
    glow_mat = common.make_emissive_material(f"Mat_PedestalGlow_{team}", TEAM_EMISSIVE[team], strength=3.4)

    # Outer beveled stone skirt (Ø 5.20m)
    common.add_cylinder(
        "Pedestal_BaseStone",
        radius=2.60,
        radius_top=2.42,
        height=0.14,
        segments=16,
        location=(0.0, 0.0, 0.0),
        material=stone_mid,
        smooth=False,
        bottom_at_z=True,
    )
    # Upper brushed stone deck (0.14 -> 0.26m)
    common.add_cylinder(
        "Pedestal_TopDeck",
        radius=2.40,
        radius_top=2.24,
        height=0.12,
        segments=16,
        location=(0.0, 0.0, 0.14),
        material=stone_light,
        smooth=False,
        bottom_at_z=True,
    )

    # Team colored recessed armor rim around edge
    _add_ring_mesh("Pedestal_TeamRim", 2.08, 2.26, 0.03, 0.245, 32, team_trim, smooth=True)
    # Brushed steel bevel collar
    _add_ring_mesh("Pedestal_SteelRingOuter", 1.72, 1.98, 0.032, 0.248, 32, steel_mat, smooth=True)
    # Recessed emissive team energy ring
    _add_ring_mesh("Pedestal_EnergyRing", 1.54, 1.72, 0.025, 0.254, 40, glow_mat, smooth=True)
    # Inner steel deck plate
    common.add_cylinder(
        "Pedestal_InnerPlate",
        radius=1.54,
        height=0.02,
        segments=32,
        location=(0.0, 0.0, 0.25),
        material=dark_steel,
        smooth=True,
        bottom_at_z=True,
    )

    # 8 radial steel chevron trim wedges pointing inward toward socket
    for i in range(8):
        ang = i * (math.tau / 8.0)
        rx = math.cos(ang) * 1.12
        ry = math.sin(ang) * 1.12
        common.add_box(
            f"Pedestal_Spoke_{i}",
            size=(0.68, 0.14, 0.022),
            location=(rx, ry, 0.265),
            rotation=(0.0, 0.0, ang),
            bevel=0.005,
            bevel_segments=1,
            material=steel_mat if i % 2 == 0 else team_trim,
            smooth=False,
        )

    # Central flag pole socket housing
    _add_ring_mesh("Pedestal_SocketRim", 0.18, 0.44, 0.055, 0.225, 24, steel_mat, smooth=True)
    _add_ring_mesh("Pedestal_SocketGlow", 0.13, 0.185, 0.048, 0.232, 24, glow_mat, smooth=True)

    _scale_scene_to_dims((5.20, 5.20, 0.28))
    return common.export_glb(f"base_pedestal_{team}.glb")


# ---------------------------------------------------------------------------
# 2. Flag Pole (Ø 0.10m, H 4.40m)
# ---------------------------------------------------------------------------
def build_flag_pole() -> Path:
    common.reset_scene()
    alu_mat = common.make_metal_material("Mat_FlagPole_Alu", "aluminum", metallic=0.92, roughness=0.24)
    steel_dark = common.make_metal_material("Mat_FlagPole_Dark", "steel_dark", metallic=0.86, roughness=0.35)
    gold_finial = common.make_metal_material("Mat_FlagPole_Finial", "#F5C542", metallic=0.92, roughness=0.20)

    # Base mount flange
    common.add_cylinder(
        "FlagPole_BaseFlange",
        radius=0.14,
        radius_top=0.095,
        height=0.14,
        segments=20,
        location=(0.0, 0.0, 0.0),
        material=steel_dark,
        smooth=True,
        bottom_at_z=True,
    )
    # Main brushed aluminum mast (Ø 0.10m)
    common.add_cylinder(
        "FlagPole_Shaft",
        radius=0.05,
        height=4.22,
        segments=24,
        location=(0.0, 0.0, 0.0),
        material=alu_mat,
        smooth=True,
        bottom_at_z=True,
    )
    # Lower & upper banner attachment collars
    for idx, cz in enumerate((3.04, 4.18)):
        common.add_cylinder(
            f"FlagPole_Collar_{idx}",
            radius=0.072,
            height=0.075,
            segments=20,
            location=(0.0, 0.0, cz),
            material=steel_dark,
            smooth=True,
            bottom_at_z=False,
        )
    # Finial neck & sphere at top (Z = 4.40m)
    common.add_cylinder(
        "FlagPole_FinialNeck",
        radius=0.068,
        radius_top=0.038,
        height=0.09,
        segments=20,
        location=(0.0, 0.0, 4.19),
        material=gold_finial,
        smooth=True,
        bottom_at_z=True,
    )
    common.add_sphere(
        "FlagPole_FinialSphere",
        radius=0.092,
        segments=20,
        ring_count=14,
        location=(0.0, 0.0, 4.308),
        material=gold_finial,
        smooth=True,
        bottom_at_z=False,
    )

    common.apply_transforms(rotation=True, scale=True)
    common.ground_to_z0(center_xy=True)
    return common.export_glb("flag_pole.glb")


# ---------------------------------------------------------------------------
# 3. Flag Cloth (24x14 quad grid, L 2.10m +X, H 1.15m +Z, bottom Z=0, x=0 pinned)
# ---------------------------------------------------------------------------
def build_flag_cloth(team: str) -> Path:
    common.reset_scene()
    tex_path = common.TEXTURES_DIR / f"flag_emblem_{team}.png"
    if tex_path.exists():
        cloth_mat = common.make_textured_material(f"Mat_FlagCloth_{team}", tex_path, roughness=0.68, metallic=0.0)
    else:
        cloth_mat = common.make_pbr_material(f"Mat_FlagCloth_{team}", TEAM_RAIL_COLOR[team], roughness=0.68)
    cloth_mat.use_backface_culling = False

    nx, nz = 24, 14
    length = 2.10
    height = 1.15

    bm = bmesh.new()
    uv_layer = bm.loops.layers.uv.verify()
    grid: List[List[bmesh.types.BMVert]] = []
    for j in range(nz + 1):
        v_coord = j / nz
        z = v_coord * height
        row: List[bmesh.types.BMVert] = []
        for i in range(nx + 1):
            u_coord = i / nx
            x = u_coord * length
            # Keep pole edge strictly pinned (x=0, y=0) for wind shader
            row.append(bm.verts.new((x, 0.0, z)))
        grid.append(row)

    for j in range(nz):
        for i in range(nx):
            v00 = grid[j][i]
            v10 = grid[j][i + 1]
            v11 = grid[j + 1][i + 1]
            v01 = grid[j + 1][i]
            face = bm.faces.new((v00, v10, v11, v01))
            uvs = (
                (i / nx, j / nz),
                ((i + 1) / nx, j / nz),
                ((i + 1) / nx, (j + 1) / nz),
                (i / nx, (j + 1) / nz),
            )
            for loop, uv in zip(face.loops, uvs):
                loop[uv_layer].uv = uv

    obj = common.create_mesh_object(f"FlagCloth_{team}", bm, material=cloth_mat, smooth=True, uv_scale=None)
    common.apply_transforms([obj], rotation=True, scale=True)
    # Keep x=0 strictly at pole edge (do NOT center XY!)
    common.ground_to_z0([obj], center_xy=False)
    return common.export_glb(f"flag_cloth_{team}.glb")


# ---------------------------------------------------------------------------
# 4. Perimeter Fence Segments (Full H 3.20m & Low H 0.95m)
# ---------------------------------------------------------------------------
def _make_chainlink_placeholder_material() -> bpy.types.Material:
    mat = common.make_pbr_material(
        "Mat_ChainlinkPlaceholder",
        (0.62, 0.68, 0.74, 0.28),
        metallic=0.75,
        roughness=0.45,
        alpha=0.28,
        use_backface_culling=False,
    )
    return mat


def _build_chainlink_quad(
    name: str,
    width: float,
    z_bottom: float,
    z_top: float,
    material: bpy.types.Material,
) -> bpy.types.Object:
    bm = bmesh.new()
    uv_layer = bm.loops.layers.uv.verify()
    hw = width * 0.5
    v0 = bm.verts.new((-hw, 0.0, z_bottom))
    v1 = bm.verts.new((hw, 0.0, z_bottom))
    v2 = bm.verts.new((hw, 0.0, z_top))
    v3 = bm.verts.new((-hw, 0.0, z_top))
    face = bm.faces.new((v0, v1, v2, v3))
    for loop, uv in zip(face.loops, ((0.0, 0.0), (1.0, 0.0), (1.0, 1.0), (0.0, 1.0))):
        loop[uv_layer].uv = uv
    obj = common.create_mesh_object(name, bm, material=material, smooth=False, uv_scale=None)
    return obj


def build_fence_segment(team: str) -> Path:
    common.reset_scene()
    wood_mat = common.make_wood_material("Mat_FenceKickboard", "wood_rail", roughness=0.76)
    bumper_mat = common.make_pbr_material(
        f"Mat_FenceBumper_{team}",
        TEAM_RAIL_COLOR[team],
        metallic=0.05,
        roughness=0.38,
        coat_weight=0.22,
    )
    steel_mat = common.make_metal_material("Mat_FenceSteel", "steel_grey", metallic=0.86, roughness=0.34)
    dark_cap = common.make_metal_material("Mat_FenceCap", "steel_dark", metallic=0.82, roughness=0.40)
    chain_mat = _make_chainlink_placeholder_material()

    length = 4.00
    depth = 0.24

    # 0.85m wooden composite kickboard
    common.add_box(
        "Fence_Kickboard",
        size=(length - 0.10, depth * 0.58, 0.72),
        location=(0.0, 0.0, 0.0),
        bevel=0.012,
        bevel_segments=1,
        material=wood_mat,
        smooth=False,
        bottom_at_z=True,
    )
    # Bottom steel plinth strip
    common.add_box(
        "Fence_BasePlinth",
        size=(length, depth * 0.78, 0.07),
        location=(0.0, 0.0, 0.0),
        material=dark_cap,
        smooth=False,
        bottom_at_z=True,
    )
    # Team-colored bumper rail (top edge at ~0.85m)
    common.add_box(
        "Fence_BumperRail",
        size=(length - 0.04, depth, 0.14),
        location=(0.0, 0.0, 0.71),
        bevel=0.022,
        bevel_segments=2,
        material=bumper_mat,
        smooth=True,
        bottom_at_z=True,
    )

    # Galvanized steel corner posts & intermediate vertical support
    for idx, px in enumerate((-length * 0.5 + 0.06, length * 0.5 - 0.06)):
        common.add_cylinder(
            f"Fence_Post_{idx}",
            radius=0.055,
            height=3.16,
            segments=16,
            location=(px, 0.0, 0.0),
            material=steel_mat,
            smooth=True,
            bottom_at_z=True,
        )
        common.add_cylinder(
            f"Fence_PostCap_{idx}",
            radius=0.066,
            height=0.04,
            segments=16,
            location=(px, 0.0, 3.16),
            material=dark_cap,
            smooth=True,
            bottom_at_z=True,
        )
    # Mid brace bar
    common.add_box(
        "Fence_MidRail",
        size=(length - 0.12, 0.055, 0.055),
        location=(0.0, 0.0, 1.98),
        material=steel_mat,
        smooth=False,
        bottom_at_z=False,
    )
    # Top galvanized bar
    common.add_cylinder(
        "Fence_TopBar",
        radius=0.042,
        height=length - 0.10,
        segments=14,
        location=(0.0, 0.0, 3.14),
        rotation=(0.0, math.pi * 0.5, 0.0),
        material=steel_mat,
        smooth=True,
        bottom_at_z=False,
    )

    # Exact required child node name: `ChainlinkPanel` (Z=0.85m..3.15m, UVs 0..1)
    _build_chainlink_quad("ChainlinkPanel", length - 0.14, 0.85, 3.15, chain_mat)

    common.apply_transforms(rotation=True, scale=True)
    common.ground_to_z0(center_xy=True)
    return common.export_glb(f"fence_segment_{team}.glb")


def build_fence_low_segment(team: str) -> Path:
    common.reset_scene()
    wood_mat = common.make_wood_material("Mat_FenceKickboard", "wood_rail", roughness=0.76)
    bumper_mat = common.make_pbr_material(
        f"Mat_FenceBumper_{team}",
        TEAM_RAIL_COLOR[team],
        metallic=0.05,
        roughness=0.38,
        coat_weight=0.22,
    )
    steel_mat = common.make_metal_material("Mat_FenceSteel", "steel_grey", metallic=0.86, roughness=0.34)
    dark_cap = common.make_metal_material("Mat_FenceCap", "steel_dark", metallic=0.82, roughness=0.40)

    length = 4.00
    depth = 0.24

    common.add_box(
        "LowFence_BasePlinth",
        size=(length, depth * 0.78, 0.07),
        location=(0.0, 0.0, 0.0),
        material=dark_cap,
        smooth=False,
        bottom_at_z=True,
    )
    common.add_box(
        "LowFence_Kickboard",
        size=(length - 0.10, depth * 0.60, 0.68),
        location=(0.0, 0.0, 0.06),
        bevel=0.012,
        bevel_segments=1,
        material=wood_mat,
        smooth=False,
        bottom_at_z=True,
    )
    common.add_box(
        "LowFence_BumperRail",
        size=(length - 0.02, depth, 0.18),
        location=(0.0, 0.0, 0.73),
        bevel=0.026,
        bevel_segments=2,
        material=bumper_mat,
        smooth=True,
        bottom_at_z=True,
    )
    # Short corner post caps bringing total height cleanly to 0.95m
    for idx, px in enumerate((-length * 0.5 + 0.06, length * 0.5 - 0.06)):
        common.add_cylinder(
            f"LowFence_Post_{idx}",
            radius=0.058,
            height=0.91,
            segments=16,
            location=(px, 0.0, 0.0),
            material=steel_mat,
            smooth=True,
            bottom_at_z=True,
        )
        common.add_cylinder(
            f"LowFence_Cap_{idx}",
            radius=0.072,
            height=0.04,
            segments=16,
            location=(px, 0.0, 0.91),
            material=dark_cap,
            smooth=True,
            bottom_at_z=True,
        )

    _scale_scene_to_dims((4.00, 0.24, 0.95))
    return common.export_glb(f"fence_low_segment_{team}.glb")


# ---------------------------------------------------------------------------
# 5. Stadium Bleacher (W 14.0m, D 5.80m, H 5.40m, facing +Y)
# ---------------------------------------------------------------------------
def build_stadium_bleacher() -> Path:
    common.reset_scene()
    concrete_mat = common.make_pbr_material("Mat_BleacherConcrete", "stone_mid", metallic=0.0, roughness=0.84)
    deck_mat = common.make_pbr_material("Mat_BleacherDeck", "stone_light", metallic=0.0, roughness=0.78)
    bench_mat = common.make_metal_material("Mat_BleacherBench", "bleacher_seat", metallic=0.72, roughness=0.36)
    steel_dark = common.make_metal_material("Mat_BleacherSteelDark", "steel_dark", metallic=0.84, roughness=0.40)
    steel_rail = common.make_metal_material("Mat_BleacherRail", "steel_grey", metallic=0.86, roughness=0.30)
    awning_white = common.make_matte_material("Mat_AwningWhite", "awning_white", roughness=0.72)
    awning_azure = common.make_matte_material("Mat_AwningAzure", "azure_primary", roughness=0.68)
    awning_crimson = common.make_matte_material("Mat_AwningCrimson", "crimson_primary", roughness=0.68)

    width = 14.0
    depth = 5.6
    y_front = depth * 0.5  # +2.80m (faces +Y toward arena)
    y_back = -depth * 0.5  # -2.80m

    # Foundation plinth
    common.add_box(
        "Bleacher_Foundation",
        size=(width, depth, 0.18),
        location=(0.0, 0.0, 0.0),
        material=concrete_mat,
        smooth=False,
        bottom_at_z=True,
    )

    # 5 ascending tiers rising from +Y (front) toward -Y (back)
    tier_count = 5
    tier_d = (depth - 0.55) / tier_count
    tier_h = 0.48
    for t in range(tier_count):
        tz_top = 0.18 + (t + 1) * tier_h
        ty_front = y_front - t * tier_d
        ty_back = y_back + 0.18
        span_d = ty_front - ty_back
        # Concrete step block
        common.add_box(
            f"Bleacher_Tier_{t}",
            size=(width - 0.24, span_d, tier_h),
            location=(0.0, ty_back + span_d * 0.5, tz_top - tier_h),
            material=deck_mat if t % 2 == 0 else concrete_mat,
            smooth=False,
            bottom_at_z=True,
        )
        # Aluminum benches split around central aisle & two outer aisles
        for seg_idx, (bx0, bx1) in enumerate(((-6.5, -1.0), (1.0, 6.5))):
            bw = bx1 - bx0
            bcx = 0.5 * (bx0 + bx1)
            by = ty_front - tier_d * 0.48
            # Bench plank
            common.add_box(
                f"Bleacher_Bench_{t}_{seg_idx}",
                size=(bw, 0.36, 0.055),
                location=(bcx, by, tz_top + 0.32),
                bevel=0.008,
                bevel_segments=1,
                material=bench_mat,
                smooth=True,
                bottom_at_z=True,
            )
            # Backrest rail bar
            common.add_box(
                f"Bleacher_Backrest_{t}_{seg_idx}",
                size=(bw, 0.045, 0.16),
                location=(bcx, by - 0.22, tz_top + 0.56),
                bevel=0.006,
                bevel_segments=1,
                material=bench_mat,
                smooth=True,
                bottom_at_z=True,
            )
            # Support brackets
            for leg_x in (bx0 + 0.35, bcx, bx1 - 0.35):
                common.add_box(
                    f"Bleacher_BenchLeg_{t}_{seg_idx}_{int(leg_x * 10)}",
                    size=(0.07, 0.30, 0.32),
                    location=(leg_x, by, tz_top),
                    material=steel_dark,
                    smooth=False,
                    bottom_at_z=True,
                )

    # Central aisle stairs (intermediate half-steps)
    for t in range(tier_count):
        tz_mid = 0.18 + t * tier_h + tier_h * 0.5
        ty = y_front - t * tier_d - 0.22
        common.add_box(
            f"Bleacher_AisleStep_{t}",
            size=(1.55, 0.48, tier_h * 0.5),
            location=(0.0, ty, tz_mid - tier_h * 0.5),
            material=steel_dark,
            smooth=False,
            bottom_at_z=True,
        )

    # Back wall fascia & side guard rails
    top_deck_z = 0.18 + tier_count * tier_h
    common.add_box(
        "Bleacher_BackWall",
        size=(width - 0.16, 0.18, top_deck_z + 0.95),
        location=(0.0, y_back + 0.12, 0.0),
        material=steel_dark,
        smooth=False,
        bottom_at_z=True,
    )
    # Front low safety guardrail
    common.add_cylinder(
        "Bleacher_FrontRailTop",
        radius=0.036,
        height=width - 0.40,
        segments=12,
        location=(0.0, y_front - 0.12, 1.08),
        rotation=(0.0, math.pi * 0.5, 0.0),
        material=steel_rail,
        smooth=True,
        bottom_at_z=False,
    )
    for idx, px in enumerate((-6.7, -3.5, -1.0, 1.0, 3.5, 6.7)):
        common.add_cylinder(
            f"Bleacher_FrontPost_{idx}",
            radius=0.032,
            height=0.92,
            segments=12,
            location=(px, y_front - 0.12, 0.18),
            material=steel_rail,
            smooth=True,
            bottom_at_z=True,
        )

    # Steel sloped side guardrails along stair slope
    for sx in (-width * 0.5 + 0.14, width * 0.5 - 0.14):
        p0 = Vector((sx, y_front - 0.12, 1.08))
        p1 = Vector((sx, y_back + 0.25, top_deck_z + 0.95))
        _add_strut(f"Bleacher_SideRail_{int(sx)}", p0, p1, 0.038, steel_rail, segments=10)

    # 4 tall roof steel columns supporting festive awning canopy
    col_xs = (-6.65, -2.25, 2.25, 6.65)
    for idx, cx in enumerate(col_xs):
        common.add_cylinder(
            f"Bleacher_RoofCol_{idx}",
            radius=0.11,
            height=5.08,
            segments=14,
            location=(cx, y_back + 0.28, 0.0),
            material=steel_dark,
            smooth=True,
            bottom_at_z=True,
        )
        # Cantilevered roof rafter beam extending forward over stands (+Y)
        p0 = Vector((cx, y_back + 0.12, 5.02))
        p1 = Vector((cx, y_front - 0.05, 5.30))
        _add_strut(f"Bleacher_Rafter_{idx}", p0, p1, 0.085, steel_dark, segments=10)

    # Festive striped stadium canopy awning (14 alternating panels)
    stripe_count = 14
    stripe_w = width / stripe_count
    tilt = math.atan2(5.30 - 5.02, (y_front - 0.05) - (y_back + 0.12))
    for i in range(stripe_count):
        sx = -width * 0.5 + (i + 0.5) * stripe_w
        if i % 2 == 0:
            mat = awning_white
        elif i < stripe_count // 2:
            mat = awning_azure
        else:
            mat = awning_crimson
        common.add_box(
            f"Bleacher_Awning_{i}",
            size=(stripe_w + 0.005, depth + 0.18, 0.09),
            location=(sx, 0.05, 5.19),
            rotation=(tilt, 0.0, 0.0),
            material=mat,
            smooth=False,
            bottom_at_z=False,
        )
    # Front awning valance flap
    common.add_box(
        "Bleacher_Valance",
        size=(width, 0.06, 0.28),
        location=(0.0, y_front + 0.08, 5.18),
        material=steel_dark,
        smooth=False,
        bottom_at_z=False,
    )

    _scale_scene_to_dims((14.0, 5.80, 5.40))
    return common.export_glb("stadium_bleacher.glb")


# ---------------------------------------------------------------------------
# 6. Stadium Floodlight Tower (H 12.5m)
# ---------------------------------------------------------------------------
def build_stadium_floodlight() -> Path:
    common.reset_scene()
    concrete_mat = common.make_pbr_material("Mat_LightBase", "stone_mid", roughness=0.84)
    steel_mat = common.make_metal_material("Mat_LightSteel", "steel_grey", metallic=0.88, roughness=0.34)
    dark_steel = common.make_metal_material("Mat_LightSteelDark", "steel_dark", metallic=0.86, roughness=0.40)
    led_mat = common.make_emissive_material("Mat_LightLED", "led_warm", strength=6.5, roughness=0.12)

    # Concrete plinth base
    common.add_cylinder(
        "Floodlight_Plinth",
        radius=0.86,
        radius_top=0.72,
        height=0.55,
        segments=8,
        location=(0.0, 0.0, 0.0),
        material=concrete_mat,
        smooth=False,
        bottom_at_z=True,
    )

    # 4-leg tapered steel lattice truss mast from Z=0.55m to Z=11.0m
    levels = 8
    z_start, z_end = 0.55, 11.0
    r_bot, r_top = 0.52, 0.22

    def corner(level_i: int, ci: int) -> Vector:
        t = level_i / levels
        z = z_start + (z_end - z_start) * t
        r = r_bot + (r_top - r_bot) * t
        sx = -r if ci in (0, 3) else r
        sy = -r if ci in (0, 1) else r
        return Vector((sx, sy, z))

    for ci in range(4):
        _add_strut(f"Truss_Leg_{ci}", corner(0, ci), corner(levels, ci), 0.052, steel_mat, segments=8)

    for li in range(levels + 1):
        for ci in range(4):
            a = corner(li, ci)
            b = corner(li, (ci + 1) % 4)
            _add_strut(f"Truss_Ring_{li}_{ci}", a, b, 0.028, steel_mat, segments=6)
            if li < levels:
                c = corner(li + 1, (ci + 1) % 4)
                d = corner(li + 1, ci)
                # Alternate X-diagonals
                if (li + ci) % 2 == 0:
                    _add_strut(f"Truss_Diag_{li}_{ci}", a, c, 0.022, steel_mat, segments=6)
                else:
                    _add_strut(f"Truss_Diag_{li}_{ci}", b, d, 0.022, steel_mat, segments=6)

    # Maintenance platform collar at top of mast
    common.add_box(
        "Floodlight_Platform",
        size=(1.15, 0.85, 0.10),
        location=(0.0, 0.0, 10.95),
        material=dark_steel,
        smooth=False,
        bottom_at_z=True,
    )

    # Angled lamp bank head facing +Y and tilted downward toward arena floor
    head = common.add_empty("Floodlight_Head", location=(0.0, 0.18, 11.72), rotation=(math.radians(-26.0), 0.0, 0.0))
    common.add_box(
        "Floodlight_Frame",
        size=(2.85, 0.42, 1.38),
        location=(0.0, 0.0, 0.0),
        bevel=0.04,
        bevel_segments=1,
        material=dark_steel,
        smooth=False,
        parent=head,
    )
    # Top glare hood
    common.add_box(
        "Floodlight_Visor",
        size=(2.90, 0.46, 0.08),
        location=(0.0, 0.28, 0.68),
        material=dark_steel,
        smooth=False,
        parent=head,
    )
    # 2x4 grid of glowing warm LED stadium lamps
    for row_i, lz in enumerate((-0.30, 0.30)):
        for col_i, lx in enumerate((-0.96, -0.32, 0.32, 0.96)):
            common.add_box(
                f"Floodlight_Housing_{row_i}_{col_i}",
                size=(0.50, 0.16, 0.44),
                location=(lx, 0.21, lz),
                material=steel_mat,
                smooth=False,
                parent=head,
            )
            common.add_box(
                f"Floodlight_LED_{row_i}_{col_i}",
                size=(0.42, 0.05, 0.36),
                location=(lx, 0.28, lz),
                material=led_mat,
                smooth=False,
                parent=head,
            )

    common.apply_transforms(rotation=True, scale=True)
    common.ground_to_z0(center_xy=True)
    _, _, dims = common.compute_world_bounds()
    sz = 12.50 / max(dims.z, 1e-4)
    for obj in bpy.context.scene.objects:
        if obj.type == "MESH" and obj.parent is None:
            obj.scale = (obj.scale.x * sz, obj.scale.y * sz, obj.scale.z * sz)
            obj.location = (obj.location.x * sz, obj.location.y * sz, obj.location.z * sz)
        elif obj.type == "EMPTY" and obj.parent is None:
            obj.scale = (obj.scale.x * sz, obj.scale.y * sz, obj.scale.z * sz)
            obj.location = (obj.location.x * sz, obj.location.y * sz, obj.location.z * sz)
    bpy.context.view_layer.update()
    common.ground_to_z0(center_xy=True)
    return common.export_glb("stadium_floodlight.glb")


# ---------------------------------------------------------------------------
# 7. Stylized Exterior Foliage (Broadleaf, Pine, Hedge Row)
# ---------------------------------------------------------------------------
def _add_faceted_foliage_puff(
    name: str,
    location: Sequence[float],
    radius: float,
    scale: Sequence[float],
    material: bpy.types.Material,
    seed: int = 1,
) -> bpy.types.Object:
    bm = bmesh.new()
    bmesh.ops.create_icosphere(bm, subdivisions=2, radius=radius)
    rng = random.Random(seed)
    for v in bm.verts:
        jitter = 1.0 + rng.uniform(-0.14, 0.14)
        v.co.x *= scale[0] * jitter
        v.co.y *= scale[1] * jitter
        v.co.z *= scale[2] * jitter
    return common.create_mesh_object(name, bm, location=location, material=material, smooth=False)


def build_tree_broadleaf() -> Path:
    common.reset_scene()
    trunk_mat = common.make_wood_material("Mat_TreeTrunk", "wood_trunk", roughness=0.90)
    leaf_dark = common.make_matte_material("Mat_FoliageDark", "foliage_dark", roughness=0.86)
    leaf_mid = common.make_matte_material("Mat_FoliageMid", "foliage_mid", roughness=0.84)
    leaf_light = common.make_matte_material("Mat_FoliageLight", "foliage_light", roughness=0.82)

    # Tapered trunk + subtle flared roots
    common.add_cylinder(
        "Tree_TrunkBase",
        radius=0.52,
        radius_top=0.32,
        height=0.85,
        segments=9,
        location=(0.0, 0.0, 0.0),
        material=trunk_mat,
        smooth=False,
        bottom_at_z=True,
    )
    common.add_cylinder(
        "Tree_TrunkMain",
        radius=0.32,
        radius_top=0.20,
        height=2.85,
        segments=9,
        location=(0.0, 0.0, 0.72),
        material=trunk_mat,
        smooth=False,
        bottom_at_z=True,
    )
    # 3 short angled branches
    for i, (bx, by, rot_x, rot_y) in enumerate(
        (
            (0.45, 0.25, -0.35, 0.58),
            (-0.42, 0.32, -0.45, -0.52),
            (0.05, -0.46, 0.56, 0.12),
        )
    ):
        common.add_cylinder(
            f"Tree_Branch_{i}",
            radius=0.14,
            radius_top=0.08,
            height=1.25,
            segments=7,
            location=(bx * 0.45, by * 0.45, 2.75),
            rotation=(rot_x, rot_y, 0.0),
            material=trunk_mat,
            smooth=False,
            bottom_at_z=True,
        )

    # Stylized multi-cluster faceted canopy
    clusters = [
        ((0.0, 0.0, 4.75), 1.65, (1.12, 1.08, 0.88), leaf_mid, 10),
        ((1.15, 0.35, 4.10), 1.15, (1.05, 1.02, 0.82), leaf_dark, 11),
        ((-1.12, 0.42, 4.25), 1.22, (1.08, 0.96, 0.85), leaf_mid, 12),
        ((0.25, -1.08, 4.05), 1.18, (1.05, 1.04, 0.80), leaf_dark, 13),
        ((-0.45, -0.82, 4.55), 1.05, (0.98, 1.02, 0.86), leaf_light, 14),
        ((0.68, 0.78, 4.88), 1.02, (1.02, 0.98, 0.82), leaf_light, 15),
        ((-0.20, 0.15, 5.65), 1.08, (1.05, 1.05, 0.78), leaf_light, 16),
    ]
    for idx, (loc, rad, scl, mat, seed) in enumerate(clusters):
        _add_faceted_foliage_puff(f"Tree_Canopy_{idx}", loc, rad, scl, mat, seed=seed)

    common.apply_transforms(rotation=True, scale=True)
    common.ground_to_z0(center_xy=True)
    _, _, dims = common.compute_world_bounds()
    s = 6.50 / max(dims.z, 1e-4)
    for obj in bpy.context.scene.objects:
        if obj.type == "MESH" and obj.parent is None:
            obj.scale = (s, s, s)
            obj.location = obj.location * s
    common.apply_transforms(rotation=True, scale=True)
    common.ground_to_z0(center_xy=True)
    return common.export_glb("env_tree_broadleaf.glb")


def build_tree_pine() -> Path:
    common.reset_scene()
    trunk_mat = common.make_wood_material("Mat_PineTrunk", "wood_trunk", roughness=0.90)
    pine_dark = common.make_matte_material("Mat_PineDark", "#1F5B2D", roughness=0.88)
    pine_mid = common.make_matte_material("Mat_PineMid", "foliage_dark", roughness=0.85)
    pine_light = common.make_matte_material("Mat_PineLight", "foliage_mid", roughness=0.82)

    common.add_cylinder(
        "Pine_Trunk",
        radius=0.34,
        radius_top=0.14,
        height=3.40,
        segments=9,
        location=(0.0, 0.0, 0.0),
        material=trunk_mat,
        smooth=False,
        bottom_at_z=True,
    )

    tiers = [
        (1.65, 2.05, 1.90, pine_dark),
        (2.75, 1.72, 1.78, pine_mid),
        (3.85, 1.38, 1.65, pine_dark),
        (4.85, 1.04, 1.50, pine_mid),
        (5.78, 0.68, 1.42, pine_light),
    ]
    for idx, (z_bot, rad, h, mat) in enumerate(tiers):
        bm = bmesh.new()
        bmesh.ops.create_cone(
            bm,
            cap_ends=True,
            cap_tris=False,
            segments=12,
            radius1=rad,
            radius2=0.06,
            depth=h,
        )
        # Subtle alternating skirt droop for crisp low-poly conifer silhouette
        for v in bm.verts:
            if v.co.z < -h * 0.35:
                ang = math.atan2(v.co.y, v.co.x)
                v.co.x *= 1.0 + 0.12 * math.cos(ang * 6.0 + idx)
                v.co.y *= 1.0 + 0.12 * math.cos(ang * 6.0 + idx)
                v.co.z -= 0.10 * math.sin(ang * 6.0 + idx)
        bmesh.ops.translate(bm, verts=bm.verts, vec=Vector((0.0, 0.0, z_bot + h * 0.5)))
        common.create_mesh_object(f"Pine_Tier_{idx}", bm, material=mat, smooth=False)

    common.apply_transforms(rotation=True, scale=True)
    common.ground_to_z0(center_xy=True)
    _, _, dims = common.compute_world_bounds()
    s = 7.20 / max(dims.z, 1e-4)
    for obj in bpy.context.scene.objects:
        if obj.type == "MESH" and obj.parent is None:
            obj.scale = (s, s, s)
            obj.location = obj.location * s
    common.apply_transforms(rotation=True, scale=True)
    common.ground_to_z0(center_xy=True)
    return common.export_glb("env_tree_pine.glb")


def build_hedge_row() -> Path:
    common.reset_scene()
    curb_mat = common.make_pbr_material("Mat_HedgeCurb", "stone_mid", roughness=0.82)
    leaf_dark = common.make_matte_material("Mat_HedgeDark", "foliage_dark", roughness=0.86)
    leaf_mid = common.make_matte_material("Mat_HedgeMid", "foliage_mid", roughness=0.84)
    leaf_light = common.make_matte_material("Mat_HedgeLight", "foliage_light", roughness=0.82)

    # Low stone planter curb
    common.add_box(
        "Hedge_Curb",
        size=(3.96, 1.16, 0.22),
        location=(0.0, 0.0, 0.0),
        bevel=0.02,
        bevel_segments=1,
        material=curb_mat,
        smooth=False,
        bottom_at_z=True,
    )
    # Core manicured hedge box with chamfered top
    common.add_box(
        "Hedge_Core",
        size=(3.82, 1.02, 0.98),
        location=(0.0, 0.0, 0.18),
        bevel=0.14,
        bevel_segments=1,
        material=leaf_dark,
        smooth=False,
        bottom_at_z=True,
    )
    # Stylized multi-tone organic tufts along top and sides
    rng = random.Random(303)
    for i in range(9):
        tx = -1.65 + i * (3.30 / 8.0)
        ty = rng.uniform(-0.18, 0.18)
        tz = rng.uniform(0.92, 1.08)
        mat = leaf_light if i % 2 == 0 else leaf_mid
        _add_faceted_foliage_puff(
            f"Hedge_TuftTop_{i}",
            (tx, ty, tz),
            radius=rng.uniform(0.32, 0.42),
            scale=(1.2, 1.15, 0.72),
            material=mat,
            seed=200 + i,
        )

    _scale_scene_to_dims((4.00, 1.20, 1.30))
    return common.export_glb("env_hedge_row.glb")


def generate_all_arena() -> List[Path]:
    paths: List[Path] = []
    for team in ("azure", "crimson"):
        paths.append(build_base_pedestal(team))
    paths.append(build_flag_pole())
    for team in ("azure", "crimson"):
        paths.append(build_flag_cloth(team))
    for team in ("azure", "crimson", "neutral"):
        paths.append(build_fence_segment(team))
    for team in ("azure", "crimson", "neutral"):
        paths.append(build_fence_low_segment(team))
    paths.append(build_stadium_bleacher())
    paths.append(build_stadium_floodlight())
    paths.append(build_tree_broadleaf())
    paths.append(build_tree_pine())
    paths.append(build_hedge_row())
    return paths


if __name__ == "__main__":
    out = generate_all_arena()
    for p in out:
        print(f"[ARENA] Exported {p.name} ({p.stat().st_size:,} bytes)")
    print(f"[ARENA] Done: {len(out)} GLBs")
