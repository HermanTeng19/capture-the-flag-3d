"""
Tactical cover prop generator (Blender 5.3.0).

Exports into assets/models/:
  - prop_tire_stack.glb   (3 stacked offset rubber tires, Ø 1.35m, H 1.35m)
  - prop_crate_stack.glb  (wood pallet + 2 offset framed crates, 1.85x1.55x1.45m)
  - prop_crate_single.glb (framed weathered wood crate, 1.15x1.15x1.05m)
"""

from __future__ import annotations

import math
import sys
from pathlib import Path
from typing import List, Sequence, Tuple

import bmesh
import bpy
from mathutils import Matrix, Vector

SCRIPT_DIR = Path(__file__).resolve().parent
if str(SCRIPT_DIR) not in sys.path:
    sys.path.insert(0, str(SCRIPT_DIR))

import common


def _scale_scene_to_dims(target_dims: Tuple[float, float, float]) -> None:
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
    common.ground_to_z0(center_xy=True)


# ---------------------------------------------------------------------------
# 1. Tire Stack (3 stacked offset rubber tires, Ø 1.35m, H 1.35m)
# ---------------------------------------------------------------------------
def _build_single_tire(
    name: str,
    location: Sequence[float],
    yaw: float,
    outer_r: float,
    inner_r: float,
    height: float,
    rubber_mat: bpy.types.Material,
    tread_mat: bpy.types.Material,
    hub_mat: bpy.types.Material,
    steel_mat: bpy.types.Material,
) -> None:
    cx, cy, cz = location
    half_h = height * 0.5
    segs = 32

    # Sculpted automotive tire profile (r, z) revolved around Z
    shoulder_r = outer_r * 0.96
    mid_r = 0.5 * (outer_r + inner_r)
    sidewall_bulge = height * 0.44
    profile = [
        (inner_r, -half_h * 0.72),
        (inner_r + 0.05, -half_h * 0.88),
        (mid_r - 0.03, -half_h),
        (shoulder_r - 0.04, -half_h * 0.96),
        (outer_r - 0.015, -sidewall_bulge * 0.82),
        (outer_r, -sidewall_bulge * 0.40),
        (outer_r, 0.0),
        (outer_r, sidewall_bulge * 0.40),
        (outer_r - 0.015, sidewall_bulge * 0.82),
        (shoulder_r - 0.04, half_h * 0.96),
        (mid_r - 0.03, half_h),
        (inner_r + 0.05, half_h * 0.88),
        (inner_r, half_h * 0.72),
        (inner_r, -half_h * 0.72),
    ]

    bm = bmesh.new()
    rings: List[List[bmesh.types.BMVert]] = []
    for r, z in profile[:-1]:
        ring = []
        for s in range(segs):
            ang = (s / segs) * math.tau + yaw
            ring.append(bm.verts.new((r * math.cos(ang), r * math.sin(ang), z)))
        rings.append(ring)

    n_prof = len(rings)
    for i in range(n_prof):
        a = rings[i]
        b = rings[(i + 1) % n_prof]
        for s in range(segs):
            sn = (s + 1) % segs
            bm.faces.new((a[s], a[sn], b[sn], b[s]))

    tire = common.create_mesh_object(name, bm, location=(cx, cy, cz + half_h), material=rubber_mat, smooth=True)
    common.apply_sharp_angle_split(tire, 48.0)

    # Sculpted tread rib blocks around outer perimeter (2 staggered rows)
    tread_count = 20
    for i in range(tread_count):
        ang = (i / tread_count) * math.tau + yaw
        for row_idx, z_off in enumerate((-height * 0.21, height * 0.21)):
            ang_off = ang + (math.pi / tread_count if row_idx == 1 else 0.0)
            tx = cx + math.cos(ang_off) * (outer_r + 0.008)
            ty = cy + math.sin(ang_off) * (outer_r + 0.008)
            common.add_box(
                f"{name}_Tread_{i}_{row_idx}",
                size=(0.115, 0.042, height * 0.24),
                location=(tx, ty, cz + half_h + z_off),
                rotation=(0.16 if row_idx == 0 else -0.16, 0.0, ang_off + math.pi * 0.5),
                bevel=0.008,
                bevel_segments=1,
                material=tread_mat,
                smooth=True,
            )

    # Recessed rim flange & hub disc inside tire hole
    common.add_cylinder(
        f"{name}_RimLip",
        radius=inner_r + 0.015,
        height=height * 0.54,
        segments=24,
        location=(cx, cy, cz + half_h),
        material=hub_mat,
        smooth=True,
        bottom_at_z=False,
    )
    common.add_cylinder(
        f"{name}_HubRecess",
        radius=inner_r * 0.62,
        height=height * 0.34,
        segments=20,
        location=(cx, cy, cz + half_h),
        material=steel_mat,
        smooth=True,
        bottom_at_z=False,
    )
    # 5 lug bolts visible on top side of hub
    for b_i in range(5):
        bang = (b_i / 5.0) * math.tau + yaw
        bx = cx + math.cos(bang) * (inner_r * 0.36)
        by = cy + math.sin(bang) * (inner_r * 0.36)
        common.add_cylinder(
            f"{name}_Lug_{b_i}",
            radius=0.022,
            height=0.036,
            segments=8,
            location=(bx, by, cz + half_h + height * 0.17),
            material=hub_mat,
            smooth=False,
            bottom_at_z=True,
        )


def build_tire_stack() -> Path:
    common.reset_scene()
    rubber_mat = common.make_rubber_material("Mat_TireRubber", "rubber_black")
    tread_mat = common.make_pbr_material("Mat_TireTread", "#1A1D22", metallic=0.0, roughness=0.88, specular=0.24)
    hub_mat = common.make_metal_material("Mat_TireHubDark", "rubber_hub", metallic=0.68, roughness=0.48)
    steel_mat = common.make_metal_material("Mat_TireHubSteel", "steel_dark", metallic=0.78, roughness=0.38)

    tire_h = 0.45
    _build_single_tire("Tire_0", (0.0, 0.0, 0.0), 0.15, 0.62, 0.32, tire_h, rubber_mat, tread_mat, hub_mat, steel_mat)
    _build_single_tire("Tire_1", (0.065, -0.055, tire_h * 0.985), 0.85, 0.61, 0.315, tire_h, rubber_mat, tread_mat, hub_mat, steel_mat)
    _build_single_tire("Tire_2", (-0.045, 0.045, tire_h * 1.97), 1.72, 0.59, 0.305, tire_h, rubber_mat, tread_mat, hub_mat, steel_mat)

    _scale_scene_to_dims((1.35, 1.35, 1.35))
    return common.export_glb("prop_tire_stack.glb")


# ---------------------------------------------------------------------------
# 2. Framed Tactical Wood Crate Helper
# ---------------------------------------------------------------------------
def _build_framed_crate(
    prefix: str,
    size: Tuple[float, float, float],
    location: Sequence[float],
    yaw: float,
    plank_mat: bpy.types.Material,
    frame_mat: bpy.types.Material,
    metal_mat: bpy.types.Material,
    rivet_mat: bpy.types.Material,
) -> None:
    sx, sy, sz = size
    parent = common.add_empty(f"{prefix}_Root", location=location, rotation=(0.0, 0.0, yaw))

    inset = 0.065
    frame_t = 0.085
    frame_d = 0.055

    # Core recessed plank body
    common.add_box(
        f"{prefix}_Core",
        size=(sx - inset * 1.2, sy - inset * 1.2, sz - inset * 1.2),
        location=(0.0, 0.0, sz * 0.5),
        bevel=0.012,
        bevel_segments=1,
        material=plank_mat,
        smooth=False,
        parent=parent,
    )

    # Subtle horizontal plank seam slats on all 4 vertical faces
    plank_rows = 4
    for r in range(plank_rows):
        rz = (r + 0.5) * ((sz - 2.0 * frame_t) / plank_rows) + frame_t
        ph = ((sz - 2.0 * frame_t) / plank_rows) * 0.84
        for side_y in (-1.0, 1.0):
            common.add_box(
                f"{prefix}_PlankY_{r}_{int(side_y)}",
                size=(sx - frame_t * 1.9, 0.022, ph),
                location=(0.0, side_y * (sy * 0.5 - inset * 0.52), rz),
                material=plank_mat,
                smooth=False,
                parent=parent,
            )
        for side_x in (-1.0, 1.0):
            common.add_box(
                f"{prefix}_PlankX_{r}_{int(side_x)}",
                size=(0.022, sy - frame_t * 1.9, ph),
                location=(side_x * (sx * 0.5 - inset * 0.52), 0.0, rz),
                material=plank_mat,
                smooth=False,
                parent=parent,
            )

    # Outer timber framing rails (4 vertical corners, 4 bottom, 4 top)
    for cx_s in (-1.0, 1.0):
        for cy_s in (-1.0, 1.0):
            common.add_box(
                f"{prefix}_Post_{int(cx_s)}_{int(cy_s)}",
                size=(frame_t, frame_t, sz),
                location=(cx_s * (sx * 0.5 - frame_t * 0.5), cy_s * (sy * 0.5 - frame_t * 0.5), sz * 0.5),
                bevel=0.008,
                bevel_segments=1,
                material=frame_mat,
                smooth=False,
                parent=parent,
            )

    for cz in (frame_t * 0.5, sz - frame_t * 0.5):
        for cy_s in (-1.0, 1.0):
            common.add_box(
                f"{prefix}_RailX_{int(cz * 10)}_{int(cy_s)}",
                size=(sx, frame_d, frame_t),
                location=(0.0, cy_s * (sy * 0.5 - frame_d * 0.5), cz),
                bevel=0.008,
                bevel_segments=1,
                material=frame_mat,
                smooth=False,
                parent=parent,
            )
        for cx_s in (-1.0, 1.0):
            common.add_box(
                f"{prefix}_RailY_{int(cz * 10)}_{int(cx_s)}",
                size=(frame_d, sy, frame_t),
                location=(cx_s * (sx * 0.5 - frame_d * 0.5), 0.0, cz),
                bevel=0.008,
                bevel_segments=1,
                material=frame_mat,
                smooth=False,
                parent=parent,
            )

    # Diagonal cross-braces on all 4 side faces + top lid brace
    brace_len_x = math.hypot(sx - frame_t * 2.0, sz - frame_t * 2.0) * 0.96
    brace_ang_x = math.atan2(sz - frame_t * 2.0, sx - frame_t * 2.0)
    for cy_s in (-1.0, 1.0):
        common.add_box(
            f"{prefix}_BraceY_{int(cy_s)}",
            size=(brace_len_x, 0.036, 0.078),
            location=(0.0, cy_s * (sy * 0.5 - 0.022), sz * 0.5),
            rotation=(0.0, brace_ang_x * cy_s, 0.0),
            bevel=0.006,
            bevel_segments=1,
            material=frame_mat,
            smooth=False,
            parent=parent,
        )
    brace_len_y = math.hypot(sy - frame_t * 2.0, sz - frame_t * 2.0) * 0.96
    brace_ang_y = math.atan2(sz - frame_t * 2.0, sy - frame_t * 2.0)
    for cx_s in (-1.0, 1.0):
        common.add_box(
            f"{prefix}_BraceX_{int(cx_s)}",
            size=(0.036, brace_len_y, 0.078),
            location=(cx_s * (sx * 0.5 - 0.022), 0.0, sz * 0.5),
            rotation=(brace_ang_y * cx_s, 0.0, 0.0),
            bevel=0.006,
            bevel_segments=1,
            material=frame_mat,
            smooth=False,
            parent=parent,
        )
    # Top diagonal brace
    top_brace_len = math.hypot(sx - frame_t * 2.0, sy - frame_t * 2.0) * 0.94
    top_brace_ang = math.atan2(sy - frame_t * 2.0, sx - frame_t * 2.0)
    common.add_box(
        f"{prefix}_TopBrace",
        size=(top_brace_len, 0.08, 0.032),
        location=(0.0, 0.0, sz - 0.018),
        rotation=(0.0, 0.0, top_brace_ang),
        bevel=0.005,
        bevel_segments=1,
        material=frame_mat,
        smooth=False,
        parent=parent,
    )

    # Galvanized steel corner brackets & bolt rivets
    b_size = 0.145
    b_thick = 0.022
    for cx_s in (-1.0, 1.0):
        for cy_s in (-1.0, 1.0):
            for cz_s in (0.0, 1.0):
                bz = b_size * 0.45 if cz_s == 0.0 else sz - b_size * 0.45
                common.add_box(
                    f"{prefix}_CornerBracket_{int(cx_s)}_{int(cy_s)}_{int(cz_s)}",
                    size=(b_size, b_size, b_size * 0.72),
                    location=(
                        cx_s * (sx * 0.5 - b_size * 0.5 + b_thick * 0.45),
                        cy_s * (sy * 0.5 - b_size * 0.5 + b_thick * 0.45),
                        bz,
                    ),
                    bevel=0.005,
                    bevel_segments=1,
                    material=metal_mat,
                    smooth=False,
                    parent=parent,
                )
                common.add_cylinder(
                    f"{prefix}_Rivet_{int(cx_s)}_{int(cy_s)}_{int(cz_s)}",
                    radius=0.015,
                    height=0.022,
                    segments=8,
                    location=(
                        cx_s * (sx * 0.5 + 0.004),
                        cy_s * (sy * 0.5 - 0.065),
                        bz,
                    ),
                    rotation=(0.0, math.pi * 0.5, 0.0),
                    material=rivet_mat,
                    smooth=True,
                    bottom_at_z=False,
                    parent=parent,
                )


def _build_pallet(
    name: str,
    width: float,
    depth: float,
    height: float,
    plank_mat: bpy.types.Material,
    dark_mat: bpy.types.Material,
) -> None:
    slat_t = 0.028
    runner_h = height - 2.0 * slat_t

    # 3 longitudinal stringer runners
    for idx, ry in enumerate((-depth * 0.41, 0.0, depth * 0.41)):
        common.add_box(
            f"{name}_Runner_{idx}",
            size=(width, 0.095, runner_h),
            location=(0.0, ry, slat_t + runner_h * 0.5),
            bevel=0.004,
            bevel_segments=1,
            material=dark_mat,
            smooth=False,
        )

    # 7 top deck slats
    top_count = 7
    slat_w = (width / top_count) * 0.78
    for i in range(top_count):
        sx = -width * 0.5 + (i + 0.5) * (width / top_count)
        common.add_box(
            f"{name}_TopSlat_{i}",
            size=(slat_w, depth, slat_t),
            location=(sx, 0.0, height - slat_t * 0.5),
            bevel=0.004,
            bevel_segments=1,
            material=plank_mat,
            smooth=False,
        )

    # 3 bottom slats
    for idx, bx in enumerate((-width * 0.40, 0.0, width * 0.40)):
        common.add_box(
            f"{name}_BotSlat_{idx}",
            size=(0.14, depth, slat_t),
            location=(bx, 0.0, slat_t * 0.5),
            bevel=0.004,
            bevel_segments=1,
            material=dark_mat,
            smooth=False,
        )


def build_crate_stack() -> Path:
    common.reset_scene()
    plank_mat = common.make_wood_material("Mat_CrateWood_light", "wood_crate", roughness=0.78)
    frame_mat = common.make_wood_material("Mat_CrateWood_dark", "wood_crate_dark", roughness=0.82)
    metal_mat = common.make_metal_material("Mat_CrateSteel", "steel_dark", metallic=0.84, roughness=0.38)
    rivet_mat = common.make_metal_material("Mat_CrateRivet", "steel_grey", metallic=0.90, roughness=0.28)

    pallet_h = 0.14
    _build_pallet("Pallet", width=1.82, depth=1.48, height=pallet_h, plank_mat=plank_mat, dark_mat=frame_mat)

    _build_framed_crate(
        "CrateBase",
        size=(1.08, 1.02, 0.88),
        location=(-0.31, -0.06, pallet_h),
        yaw=0.04,
        plank_mat=plank_mat,
        frame_mat=frame_mat,
        metal_mat=metal_mat,
        rivet_mat=rivet_mat,
    )
    _build_framed_crate(
        "CrateSide",
        size=(0.66, 0.88, 0.68),
        location=(0.56, 0.12, pallet_h),
        yaw=-0.12,
        plank_mat=plank_mat,
        frame_mat=frame_mat,
        metal_mat=metal_mat,
        rivet_mat=rivet_mat,
    )
    _build_framed_crate(
        "CrateTop",
        size=(0.68, 0.68, 0.44),
        location=(-0.22, -0.04, pallet_h + 0.87),
        yaw=0.28,
        plank_mat=plank_mat,
        frame_mat=frame_mat,
        metal_mat=metal_mat,
        rivet_mat=rivet_mat,
    )

    _scale_scene_to_dims((1.85, 1.55, 1.45))
    return common.export_glb("prop_crate_stack.glb")


def build_crate_single() -> Path:
    common.reset_scene()
    plank_mat = common.make_wood_material("Mat_CrateWood_light", "wood_crate", roughness=0.78)
    frame_mat = common.make_wood_material("Mat_CrateWood_dark", "wood_crate_dark", roughness=0.82)
    metal_mat = common.make_metal_material("Mat_CrateSteel", "steel_dark", metallic=0.84, roughness=0.38)
    rivet_mat = common.make_metal_material("Mat_CrateRivet", "steel_grey", metallic=0.90, roughness=0.28)

    _build_framed_crate(
        "CrateSingle",
        size=(1.15, 1.15, 1.05),
        location=(0.0, 0.0, 0.0),
        yaw=0.0,
        plank_mat=plank_mat,
        frame_mat=frame_mat,
        metal_mat=metal_mat,
        rivet_mat=rivet_mat,
    )

    _scale_scene_to_dims((1.15, 1.15, 1.05))
    return common.export_glb("prop_crate_single.glb")


def generate_all_props() -> List[Path]:
    return [
        build_tire_stack(),
        build_crate_stack(),
        build_crate_single(),
    ]


if __name__ == "__main__":
    out = generate_all_props()
    for p in out:
        print(f"[PROP] Exported {p.name} ({p.stat().st_size:,} bytes)")
    print(f"[PROP] Done: {len(out)} GLBs")
