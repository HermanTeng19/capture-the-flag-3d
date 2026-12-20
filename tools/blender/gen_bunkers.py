"""
Stylized ribbed inflatable speedball bunker generator (Blender 5.3.0).

Exports into assets/models/:
  - bunker_can_azure.glb      (Ø 1.90m, H 2.10m)
  - bunker_can_crimson.glb    (Ø 1.90m, H 2.10m)
  - bunker_can_yellow.glb     (Ø 1.90m, H 2.10m)
  - bunker_snake_azure.glb    (L 4.00m along X, W 1.35m along Y, H 1.25m)
  - bunker_snake_crimson.glb  (L 4.00m along X, W 1.35m along Y, H 1.25m)
  - bunker_snake_yellow.glb   (L 4.00m along X, W 1.35m along Y, H 1.25m)
  - bunker_wedge_azure.glb    (W 2.80m, D 1.60m, H 1.90m, sloped front -> +Y)
  - bunker_wedge_crimson.glb  (W 2.80m, D 1.60m, H 1.90m, sloped front -> +Y)
  - bunker_center_tower.glb   (tiered Canary Yellow: base Ø 3.40m, upper Ø 2.20m, H 2.30m)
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

TEAM_COLORS = {
    "azure": "azure_primary",
    "crimson": "crimson_primary",
    "yellow": "neutral_yellow",
}


# ---------------------------------------------------------------------------
# Shared Bunker Detail Helpers
# ---------------------------------------------------------------------------
def _make_bunker_mats(team: str):
    main_mat = common.make_vinyl_bunker_material(f"Mat_BunkerVinyl_{team}", TEAM_COLORS[team])
    stripe_mat = common.make_vinyl_bunker_material("Mat_BunkerStripe_white", "stripe_white")
    strap_mat = common.make_matte_material("Mat_BunkerStrap_charcoal", "charcoal", roughness=0.72)
    valve_mat = common.make_pbr_material(
        "Mat_BunkerValve_dark",
        "steel_dark",
        metallic=0.25,
        roughness=0.45,
    )
    ring_mat = common.make_metal_material("Mat_BunkerAnchorRing", "steel_grey", metallic=0.82, roughness=0.35)
    return main_mat, stripe_mat, strap_mat, valve_mat, ring_mat


def _create_lathe_bmesh(profile: Sequence[Tuple[float, float]], segments: int = 36) -> bmesh.types.BMesh:
    """Revolves an (r, z) profile around the Z axis cleanly with caps when r>0."""
    bm = bmesh.new()
    rings: List[List[bmesh.types.BMVert]] = []
    for r, z in profile:
        if r <= 1e-4:
            v = bm.verts.new((0.0, 0.0, z))
            rings.append([v])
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


def _build_ribbed_cylinder_profile(
    radius: float,
    height: float,
    z_offset: float = 0.0,
    rib_count: int = 4,
    rib_bulge: float = 0.032,
    cap_dome: float = 0.14,
) -> List[Tuple[float, float]]:
    """Builds a puffy stitched vinyl cylinder profile with rounded bottom/top & ribbed grooves."""
    profile: List[Tuple[float, float]] = [(0.0, z_offset)]
    body_bottom = z_offset + radius * 0.14
    body_top = z_offset + height - cap_dome

    # Rounded base roll
    base_steps = 5
    for i in range(1, base_steps + 1):
        t = i / base_steps
        ang = -math.pi * 0.5 + t * (math.pi * 0.5)
        r = radius * 0.72 + (radius * 0.28) * math.cos(ang)
        z = z_offset + (body_bottom - z_offset) * (1.0 + math.sin(ang))
        profile.append((r, z))

    # Ribbed vertical wall
    wall_samples = rib_count * 8
    for i in range(1, wall_samples + 1):
        t = i / wall_samples
        z = body_bottom + (body_top - body_bottom) * t
        phase = t * rib_count * math.tau
        # Soft pillowed ribs with crisp recessed stitch grooves
        pillow = abs(math.sin(t * rib_count * math.pi)) ** 0.58
        groove = -0.022 if math.sin(t * rib_count * math.pi) < 0.12 else 0.0
        r = radius - rib_bulge * 0.45 + rib_bulge * pillow + groove * 0.35
        if i == wall_samples:
            r = radius * 0.99
        profile.append((r, z))

    # Rounded puffy top shoulder + subtle domed crown
    top_steps = 8
    for i in range(1, top_steps):
        t = i / top_steps
        ang = t * (math.pi * 0.5)
        r = radius * math.cos(ang) * 0.99
        z = body_top + cap_dome * math.sin(ang)
        profile.append((r, z))

    profile.append((0.0, z_offset + height))
    return profile


def _add_anchor_strap(
    name: str,
    x: float,
    y: float,
    z: float,
    yaw: float,
    strap_mat: bpy.types.Material,
    ring_mat: bpy.types.Material,
    length: float = 0.28,
    width: float = 0.11,
    tilt_deg: float = 28.0,
) -> None:
    """Adds a charcoal webbing anchor strap + steel D-ring tab at a bunker base."""
    rot_z = yaw
    strap = common.add_box(
        f"{name}_Strap",
        size=(width, length, 0.032),
        location=(x, y, z + 0.045),
        rotation=(math.radians(tilt_deg), 0.0, rot_z),
        bevel=0.008,
        bevel_segments=1,
        material=strap_mat,
        smooth=True,
    )
    # Small ground tab foot
    dx = math.sin(-rot_z) * (length * 0.46)
    dy = math.cos(-rot_z) * (length * 0.46)
    common.add_cylinder(
        f"{name}_Ring",
        radius=0.038,
        height=0.022,
        segments=14,
        location=(x + dx, y + dy, z + 0.015),
        rotation=(0.0, 0.0, rot_z),
        material=ring_mat,
        smooth=True,
        bottom_at_z=True,
    )
    return strap


def _add_valve_cap(
    name: str,
    location: Sequence[float],
    rotation: Sequence[float],
    valve_mat: bpy.types.Material,
    strap_mat: bpy.types.Material,
) -> None:
    common.add_cylinder(
        f"{name}_Collar",
        radius=0.075,
        height=0.032,
        segments=18,
        location=location,
        rotation=rotation,
        material=strap_mat,
        smooth=True,
        bottom_at_z=False,
    )
    common.add_cylinder(
        f"{name}_Cap",
        radius=0.052,
        height=0.048,
        segments=14,
        location=location,
        rotation=rotation,
        material=valve_mat,
        smooth=True,
        bottom_at_z=False,
    )


def _add_band_ring(
    name: str,
    radius_inner: float,
    radius_outer: float,
    height: float,
    z_center: float,
    material: bpy.types.Material,
    segments: int = 36,
) -> bpy.types.Object:
    bm = bmesh.new()
    top_z = z_center + height * 0.5
    bot_z = z_center - height * 0.5
    rings = []
    for z, r in ((bot_z, radius_inner), (bot_z, radius_outer), (top_z, radius_outer), (top_z, radius_inner)):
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
    obj = common.create_mesh_object(name, bm, material=material, smooth=True)
    common.apply_sharp_angle_split(obj, 42.0)
    return obj


def _scale_mesh_to_dims(
    target_dims: Tuple[float, float, float],
    center_xy: bool = True,
) -> None:
    common.apply_transforms(rotation=True, scale=True)
    min_v, max_v, dims = common.compute_world_bounds()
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
# 1. Can Bunker (Ø 1.90m, H 2.10m)
# ---------------------------------------------------------------------------
def build_bunker_can(team: str) -> Path:
    common.reset_scene()
    main_mat, stripe_mat, strap_mat, valve_mat, ring_mat = _make_bunker_mats(team)

    radius = 0.93
    height = 2.10
    profile = _build_ribbed_cylinder_profile(
        radius=radius,
        height=height,
        z_offset=0.0,
        rib_count=4,
        rib_bulge=0.042,
        cap_dome=0.16,
    )
    bm = _create_lathe_bmesh(profile, segments=40)
    body = common.create_mesh_object(f"BunkerCan_{team}_Body", bm, material=main_mat, smooth=True)
    common.assign_material(body, stripe_mat, 1)
    common.assign_material(body, strap_mat, 2)

    # White racing stripes & charcoal stitched seam bands on the body
    # (Skip polygon stripe coloring so the proud beveled collars render razor-sharp!)
    for poly in body.data.polygons:
        zc = poly.center.z
        if abs(poly.normal.z) < 0.72:
            if (0.20 <= zc <= 0.25) or (0.98 <= zc <= 1.03) or (1.79 <= zc <= 1.85):
                poly.material_index = 2

    # Subtle proud white racing collars for strong silhouette readability
    _add_band_ring("RacingStripeLow", radius - 0.05, radius + 0.032, 0.14, 0.60, stripe_mat, segments=40)
    _add_band_ring("RacingStripeHigh", radius - 0.05, radius + 0.032, 0.16, 1.45, stripe_mat, segments=40)
    _add_band_ring("BaseSkirtBand", radius - 0.06, radius + 0.025, 0.09, 0.22, strap_mat, segments=40)

    # Vertical raised seam ribs on 4 quadrants (proud enough to clear puffy ribs cleanly)
    for i in range(4):
        ang = i * (math.pi * 0.5) + math.pi * 0.25
        sx = math.cos(ang) * (radius + 0.004)
        sy = math.sin(ang) * (radius + 0.004)
        common.add_box(
            f"SeamStrip_{i}",
            size=(0.048, 0.052, 1.56),
            location=(sx, sy, 1.02),
            rotation=(0.0, 0.0, ang + math.pi * 0.5),
            bevel=0.01,
            bevel_segments=1,
            material=strap_mat,
            smooth=True,
        )

    # Top circular decal patch
    common.add_cylinder(
        "TopAccentPatch",
        radius=0.38,
        height=0.035,
        segments=28,
        location=(0.0, 0.0, height - 0.045),
        material=stripe_mat,
        smooth=True,
        bottom_at_z=False,
    )

    # Four base anchor straps + steel D-rings
    for i in range(4):
        ang = i * (math.pi * 0.5)
        ax = math.cos(ang) * (radius - 0.06)
        ay = math.sin(ang) * (radius - 0.06)
        _add_anchor_strap(f"Anchor_{i}", ax, ay, 0.0, ang - math.pi * 0.5, strap_mat, ring_mat)

    # Side inflation valve cap
    _add_valve_cap(
        "Valve",
        location=(0.0, -radius + 0.01, 0.36),
        rotation=(math.pi * 0.5, 0.0, 0.0),
        valve_mat=valve_mat,
        strap_mat=strap_mat,
    )

    _scale_mesh_to_dims((1.90, 1.90, 2.10))
    return common.export_glb(f"bunker_can_{team}.glb")


# ---------------------------------------------------------------------------
# 2. Snake Bunker (L 4.00m along X, W 1.35m along Y, H 1.25m)
# ---------------------------------------------------------------------------
def build_bunker_snake(team: str) -> Path:
    common.reset_scene()
    main_mat, stripe_mat, strap_mat, valve_mat, ring_mat = _make_bunker_mats(team)

    # Horizontal ribbed inflatable beam along X with arched ends
    bm = bmesh.new()
    length = 4.00
    half_len = length * 0.5
    radius_y = 0.675
    radius_z = 0.625
    x_steps = 40
    ring_segs = 28

    rings: List[List[bmesh.types.BMVert]] = []
    # Cap pole -X
    pole_neg = bm.verts.new((-half_len, 0.0, radius_z * 0.90))
    for i in range(1, x_steps):
        u = i / x_steps  # 0..1
        x = -half_len + u * length
        # Taper into rounded capsule-like end caps
        end_dist = min(abs(x + half_len), abs(half_len - x))
        cap_len = 0.58
        if end_dist < cap_len:
            t = end_dist / cap_len
            cap_scale = math.sin(t * math.pi * 0.5) ** 0.72
        else:
            cap_scale = 1.0

        # Segmented inflatable ribs along the beam (5 plump cushions)
        rib_phase = (u * 5.0)
        pillow = abs(math.sin(rib_phase * math.pi)) ** 0.52
        rib_scale = 0.91 + 0.11 * pillow
        if end_dist < cap_len * 0.75:
            rib_scale = 1.0

        # Slight upward arch in center for classic speedball snake silhouette
        arch_z = 0.05 * math.sin(u * math.pi)
        ry = radius_y * cap_scale * rib_scale
        rz = radius_z * cap_scale * rib_scale

        ring: List[bmesh.types.BMVert] = []
        for s in range(ring_segs):
            ang = (s / ring_segs) * math.tau
            vy = math.cos(ang) * ry
            vz = math.sin(ang) * rz + radius_z * 0.94 + arch_z
            # Flatten bottom slightly so it sits firmly planted on turf
            if vz < 0.0:
                vz *= 0.08
            ring.append(bm.verts.new((x, vy, vz)))
        rings.append(ring)
    pole_pos = bm.verts.new((half_len, 0.0, radius_z * 0.90))

    # Connect poles and body rings
    first_ring = rings[0]
    for s in range(ring_segs):
        sn = (s + 1) % ring_segs
        bm.faces.new((pole_neg, first_ring[sn], first_ring[s]))
    for i in range(len(rings) - 1):
        a = rings[i]
        b = rings[i + 1]
        for s in range(ring_segs):
            sn = (s + 1) % ring_segs
            bm.faces.new((a[s], a[sn], b[sn], b[s]))
    last_ring = rings[-1]
    for s in range(ring_segs):
        sn = (s + 1) % ring_segs
        bm.faces.new((last_ring[s], last_ring[sn], pole_pos))

    body = common.create_mesh_object(f"BunkerSnake_{team}_Body", bm, material=main_mat, smooth=True)
    common.assign_material(body, stripe_mat, 1)
    common.assign_material(body, strap_mat, 2)

    # White side racing stripe + charcoal rib seam grooves
    for poly in body.data.polygons:
        xc = poly.center.x
        zc = poly.center.z
        # Charcoal stitched rings between segments
        seam_hit = any(abs(xc - sx) < 0.045 for sx in (-1.2, -0.4, 0.4, 1.2))
        if seam_hit:
            poly.material_index = 2
        elif 0.56 <= zc <= 0.78 and abs(poly.normal.y) > 0.45:
            poly.material_index = 1
        elif abs(xc) < 0.14 and zc > 0.92:
            poly.material_index = 1

    # Add proud stitched charcoal strap bands wrapping over each rib groove
    for idx, sx in enumerate((-1.2, -0.4, 0.4, 1.2)):
        common.add_cylinder(
            f"RibStrap_{idx}",
            radius=0.615,
            height=0.068,
            segments=28,
            location=(sx, 0.0, 0.625),
            rotation=(0.0, math.pi * 0.5, 0.0),
            material=strap_mat,
            smooth=True,
            bottom_at_z=False,
        )

    # Anchor straps along both long sides + ends
    for idx, (ax, ay, yaw) in enumerate(
        (
            (-1.25, 0.58, 0.0),
            (0.0, 0.60, 0.0),
            (1.25, 0.58, 0.0),
            (-1.25, -0.58, math.pi),
            (0.0, -0.60, math.pi),
            (1.25, -0.58, math.pi),
            (-1.82, 0.0, math.pi * 0.5),
            (1.82, 0.0, -math.pi * 0.5),
        )
    ):
        _add_anchor_strap(f"Anchor_{idx}", ax, ay, 0.0, yaw, strap_mat, ring_mat, length=0.24, width=0.10)

    # Inflation valve on end cushion
    _add_valve_cap(
        "Valve",
        location=(1.56, -0.56, 0.34),
        rotation=(math.pi * 0.5, 0.0, 0.0),
        valve_mat=valve_mat,
        strap_mat=strap_mat,
    )

    _scale_mesh_to_dims((4.00, 1.35, 1.25))
    return common.export_glb(f"bunker_snake_{team}.glb")


# ---------------------------------------------------------------------------
# 3. Wedge Bunker (W 2.80m, D 1.60m, H 1.90m, sloped front face -> +Y)
# ---------------------------------------------------------------------------
def build_bunker_wedge(team: str) -> Path:
    common.reset_scene()
    main_mat, stripe_mat, strap_mat, valve_mat, ring_mat = _make_bunker_mats(team)

    # Build a puffy subdivided inflatable wedge lofted along X with vertical ribs
    half_w = 1.40
    y_back = -0.80
    y_front = 0.80
    h_back = 1.90
    h_front_lip = 0.42

    def wedge_cross_section(u_x: float, rib_bulge: float, ring_pts: int = 24) -> List[Tuple[float, float]]:
        """Closed puffy wedge contour in (y, z) plane, sloped downward toward +Y."""
        pts: List[Tuple[float, float]] = []
        # Corners (back-bottom -> front-bottom -> front-lip -> back-top)
        anchors = [
            (y_back, 0.06),
            (y_front, 0.06),
            (y_front - 0.08, h_front_lip),
            (y_back + 0.14, h_back),
        ]
        # Sample along each of the 4 rounded edges
        per_edge = ring_pts // 4
        for e in range(4):
            y0, z0 = anchors[e]
            y1, z1 = anchors[(e + 1) % 4]
            ey, ez = y1 - y0, z1 - z0
            elen = max(1e-4, math.hypot(ey, ez))
            # Outward normal in (y,z) for CCW ordering in (y,z)
            # Check orientation: bottom edge goes +Y -> outward normal is (0, -1) -> (ez, -ey)/elen
            ny, nz = ez / elen, -ey / elen
            for j in range(per_edge):
                t = j / per_edge
                # Slight pillow puff across each face
                puff = math.sin(t * math.pi) * (0.08 + rib_bulge)
                if e == 0:
                    puff *= 0.12  # Keep base flat on ground
                # Soft corner rounding near edge endpoints
                py = y0 + ey * t + ny * puff
                pz = max(0.0, z0 + ez * t + nz * puff)
                pts.append((py, pz))
        return pts

    bm = bmesh.new()
    x_segs = 28
    ring_pts = 32
    rings: List[List[bmesh.types.BMVert]] = []

    for i in range(x_segs + 1):
        u = i / x_segs
        x = -half_w + u * (half_w * 2.0)
        end_dist = min(u, 1.0 - u)
        end_scale = 1.0
        if end_dist < 0.09:
            end_scale = 0.84 + 0.16 * math.sin((end_dist / 0.09) * math.pi * 0.5)
        # 4 vertical ribbed cushions across width
        pillow = abs(math.sin(u * 4.0 * math.pi)) ** 0.55
        rib_bulge = 0.045 * pillow - 0.015
        profile = wedge_cross_section(u, rib_bulge, ring_pts=ring_pts)
        ring: List[bmesh.types.BMVert] = []
        cy = 0.0
        cz = 0.72
        for py, pz in profile:
            sy = cy + (py - cy) * end_scale
            sz = max(0.0, cz + (pz - cz) * end_scale) if end_scale < 0.99 else pz
            ring.append(bm.verts.new((x, sy, sz)))
        rings.append(ring)

    # Connect loft faces
    for i in range(len(rings) - 1):
        a = rings[i]
        b = rings[i + 1]
        for s in range(ring_pts):
            sn = (s + 1) % ring_pts
            bm.faces.new((a[s], b[s], b[sn], a[sn]))

    # Cap ends using centroid fan
    for end_ring, flip in ((rings[0], True), (rings[-1], False)):
        center_co = sum((v.co for v in end_ring), Vector((0, 0, 0))) / len(end_ring)
        pole = bm.verts.new(center_co)
        for s in range(ring_pts):
            sn = (s + 1) % ring_pts
            if flip:
                bm.faces.new((pole, end_ring[sn], end_ring[s]))
            else:
                bm.faces.new((pole, end_ring[s], end_ring[sn]))

    body = common.create_mesh_object(f"BunkerWedge_{team}_Body", bm, material=main_mat, smooth=True)
    common.assign_material(body, stripe_mat, 1)
    common.assign_material(body, strap_mat, 2)

    # Assign charcoal stitched rib channels only (avoid jagged polygon stripes!)
    for poly in body.data.polygons:
        xc = poly.center.x
        zc = poly.center.z
        seam = any(abs(xc - sx) < 0.032 for sx in (-0.70, 0.0, 0.70))
        if seam and zc > 0.16:
            poly.material_index = 2

    # Clean proud white racing stripe wrapping strictly flush across the sloped front face
    y_top = y_back + 0.14
    y_lip = y_front - 0.08
    slope_dy = y_lip - y_top
    slope_dz = h_front_lip - h_back
    slope_len = math.hypot(slope_dy, slope_dz)
    # Outward normal of the sloped front face in (y, z)
    n_y = -slope_dz / slope_len
    n_z = slope_dy / slope_len
    # Midpoint along sloped face (slightly proud to clear puffy rib pillowing)
    mid_t = 0.52
    mid_y = y_top + slope_dy * mid_t + n_y * 0.11
    mid_z = h_back + slope_dz * mid_t + n_z * 0.11
    slope_tilt_x = math.atan2(slope_dy, -slope_dz)
    common.add_box(
        "FrontRacingBar",
        size=(2.68, 0.065, 0.24),
        location=(0.0, mid_y, mid_z),
        rotation=(slope_tilt_x, 0.0, 0.0),
        bevel=0.018,
        bevel_segments=2,
        material=stripe_mat,
        smooth=True,
    )
    # Upper secondary thin white accent band near top ridge
    hi_t = 0.22
    common.add_box(
        "FrontAccentBar",
        size=(2.62, 0.055, 0.095),
        location=(0.0, y_top + slope_dy * hi_t + n_y * 0.105, h_back + slope_dz * hi_t + n_z * 0.105),
        rotation=(slope_tilt_x, 0.0, 0.0),
        bevel=0.014,
        bevel_segments=2,
        material=stripe_mat,
        smooth=True,
    )

    # Vertical charcoal seam cords over each rib divider
    for idx, sx in enumerate((-0.70, 0.0, 0.70)):
        common.add_box(
            f"BackSeam_{idx}",
            size=(0.048, 0.036, 1.62),
            location=(sx, y_back - 0.01, 0.98),
            bevel=0.01,
            bevel_segments=1,
            material=strap_mat,
            smooth=True,
        )

    # Anchor straps along perimeter base
    for idx, (ax, ay, yaw) in enumerate(
        (
            (-1.02, y_front - 0.08, 0.0),
            (0.0, y_front - 0.08, 0.0),
            (1.02, y_front - 0.08, 0.0),
            (-1.02, y_back + 0.08, math.pi),
            (0.0, y_back + 0.08, math.pi),
            (1.02, y_back + 0.08, math.pi),
        )
    ):
        _add_anchor_strap(f"Anchor_{idx}", ax, ay, 0.0, yaw, strap_mat, ring_mat)

    _add_valve_cap(
        "Valve",
        location=(1.22, -0.45, 0.42),
        rotation=(0.0, math.pi * 0.5, 0.0),
        valve_mat=valve_mat,
        strap_mat=strap_mat,
    )

    _scale_mesh_to_dims((2.80, 1.60, 1.90))
    return common.export_glb(f"bunker_wedge_{team}.glb")


# ---------------------------------------------------------------------------
# 4. Center Tower Bunker (Canary Yellow tiered: base Ø 3.40m, upper Ø 2.20m, H 2.30m)
# ---------------------------------------------------------------------------
def build_bunker_center_tower() -> Path:
    common.reset_scene()
    main_mat, stripe_mat, strap_mat, valve_mat, ring_mat = _make_bunker_mats("yellow")

    # Tier 1 (base Ø 3.40m, height 1.18m)
    lower_profile = _build_ribbed_cylinder_profile(
        radius=1.68,
        height=1.22,
        z_offset=0.0,
        rib_count=3,
        rib_bulge=0.055,
        cap_dome=0.14,
    )
    bm_low = _create_lathe_bmesh(lower_profile, segments=48)
    lower = common.create_mesh_object("CenterTower_Lower", bm_low, material=main_mat, smooth=True)
    common.assign_material(lower, stripe_mat, 1)
    common.assign_material(lower, strap_mat, 2)
    for poly in lower.data.polygons:
        zc = poly.center.z
        if abs(poly.normal.z) < 0.72:
            if 0.52 <= zc <= 0.70:
                poly.material_index = 1
            elif 0.18 <= zc <= 0.25 or 0.96 <= zc <= 1.03:
                poly.material_index = 2

    # Tier 2 (upper Ø 2.20m, sits into tier 1 up to H 2.30m)
    upper_profile = _build_ribbed_cylinder_profile(
        radius=1.08,
        height=1.28,
        z_offset=1.02,
        rib_count=3,
        rib_bulge=0.045,
        cap_dome=0.18,
    )
    bm_up = _create_lathe_bmesh(upper_profile, segments=44)
    upper = common.create_mesh_object("CenterTower_Upper", bm_up, material=main_mat, smooth=True)
    common.assign_material(upper, stripe_mat, 1)
    common.assign_material(upper, strap_mat, 2)
    for poly in upper.data.polygons:
        zc = poly.center.z
        if abs(poly.normal.z) < 0.72:
            if 1.56 <= zc <= 1.76:
                poly.material_index = 1
            elif 1.18 <= zc <= 1.26 or 1.98 <= zc <= 2.05:
                poly.material_index = 2

    # Proud white racing collars & charcoal structural belt between tiers
    _add_band_ring("LowerStripe", 1.62, 1.725, 0.16, 0.61, stripe_mat, segments=48)
    _add_band_ring("UpperStripe", 1.02, 1.125, 0.16, 1.66, stripe_mat, segments=44)
    _add_band_ring("TierCollar", 1.04, 1.21, 0.11, 1.16, strap_mat, segments=44)

    # Top sunburst crown emblem pad
    common.add_cylinder(
        "CrownPad",
        radius=0.58,
        height=0.04,
        segments=32,
        location=(0.0, 0.0, 2.24),
        material=stripe_mat,
        smooth=True,
        bottom_at_z=False,
    )
    common.add_cylinder(
        "CrownRing",
        radius=0.40,
        height=0.05,
        segments=24,
        location=(0.0, 0.0, 2.245),
        material=strap_mat,
        smooth=True,
        bottom_at_z=False,
    )

    # 8 perimeter anchor straps
    for i in range(8):
        ang = i * (math.tau / 8.0)
        ax = math.cos(ang) * 1.60
        ay = math.sin(ang) * 1.60
        _add_anchor_strap(f"Anchor_{i}", ax, ay, 0.0, ang - math.pi * 0.5, strap_mat, ring_mat)

    # Dual vertical seam ribs on both tiers (proud enough to clear puffy ribs cleanly)
    for i in range(6):
        ang = i * (math.tau / 6.0)
        common.add_box(
            f"LowSeam_{i}",
            size=(0.055, 0.06, 0.88),
            location=(math.cos(ang) * 1.675, math.sin(ang) * 1.675, 0.60),
            rotation=(0.0, 0.0, ang + math.pi * 0.5),
            bevel=0.01,
            bevel_segments=1,
            material=strap_mat,
            smooth=True,
        )
        common.add_box(
            f"UpSeam_{i}",
            size=(0.048, 0.056, 0.88),
            location=(math.cos(ang) * 1.075, math.sin(ang) * 1.075, 1.62),
            rotation=(0.0, 0.0, ang + math.pi * 0.5),
            bevel=0.01,
            bevel_segments=1,
            material=strap_mat,
            smooth=True,
        )

    _add_valve_cap(
        "Valve",
        location=(0.0, -1.66, 0.34),
        rotation=(math.pi * 0.5, 0.0, 0.0),
        valve_mat=valve_mat,
        strap_mat=strap_mat,
    )

    _scale_mesh_to_dims((3.40, 3.40, 2.30))
    return common.export_glb("bunker_center_tower.glb")


def generate_all_bunkers() -> List[Path]:
    paths: List[Path] = []
    for team in ("azure", "crimson", "yellow"):
        paths.append(build_bunker_can(team))
    for team in ("azure", "crimson", "yellow"):
        paths.append(build_bunker_snake(team))
    for team in ("azure", "crimson"):
        paths.append(build_bunker_wedge(team))
    paths.append(build_bunker_center_tower())
    return paths


if __name__ == "__main__":
    out = generate_all_bunkers()
    for p in out:
        print(f"[BUNKER] Exported {p.name} ({p.stat().st_size:,} bytes)")
    print(f"[BUNKER] Done: {len(out)} GLBs")
