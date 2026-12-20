"""
Pure-Python procedural RGBA PNG texture generator for Capture the Flag.
Zero external dependencies (uses only stdlib zlib, struct, math, random).

Generates into assets/textures/:
  - splat_01.png .. splat_06.png  (512x512 crisp white RGBA paint splat masks)
  - flag_emblem_azure.png         (512x256 bold Azure team banner)
  - flag_emblem_crimson.png       (512x256 bold Crimson team banner)
  - reticle.png                   (128x128 crisp tactical crosshair RGBA)
"""

from __future__ import annotations

import math
import random
import struct
import zlib
from pathlib import Path
from typing import Callable, List, Tuple

SCRIPT_DIR = Path(__file__).resolve().parent
PROJECT_ROOT = SCRIPT_DIR.parent.parent
TEXTURES_DIR = PROJECT_ROOT / "assets" / "textures"


# ---------------------------------------------------------------------------
# Pure-Python PNG Encoder (RGBA 8-bit)
# ---------------------------------------------------------------------------
def _png_chunk(chunk_type: bytes, data: bytes) -> bytes:
    crc = zlib.crc32(chunk_type + data) & 0xFFFFFFFF
    return struct.pack(">I", len(data)) + chunk_type + data + struct.pack(">I", crc)


def write_png_rgba(path: Path, width: int, height: int, rgba_bytes: bytearray) -> Path:
    path.parent.mkdir(parents=True, exist_ok=True)
    expected = width * height * 4
    if len(rgba_bytes) != expected:
        raise ValueError(f"Expected {expected} RGBA bytes, got {len(rgba_bytes)}")

    stride = width * 4
    raw = bytearray((stride + 1) * height)
    for y in range(height):
        src_off = y * stride
        dst_off = y * (stride + 1)
        raw[dst_off] = 0  # Filter type 0 (None)
        raw[dst_off + 1 : dst_off + 1 + stride] = rgba_bytes[src_off : src_off + stride]

    ihdr = struct.pack(">IIBBBBB", width, height, 8, 6, 0, 0, 0)
    idat = zlib.compress(bytes(raw), level=6)
    png_data = (
        b"\x89PNG\r\n\x1a\n"
        + _png_chunk(b"IHDR", ihdr)
        + _png_chunk(b"IDAT", idat)
        + _png_chunk(b"IEND", b"")
    )
    path.write_bytes(png_data)
    return path


def _clamp01(v: float) -> float:
    if v <= 0.0:
        return 0.0
    if v >= 1.0:
        return 1.0
    return v


def _smoothstep(edge0: float, edge1: float, x: float) -> float:
    if edge0 == edge1:
        return 0.0
    t = _clamp01((x - edge0) / (edge1 - edge0))
    return t * t * (3.0 - 2.0 * t)


def _hex_rgb(hex_str: str) -> Tuple[float, float, float]:
    h = hex_str.lstrip("#")
    return (
        int(h[0:2], 16) / 255.0,
        int(h[2:4], 16) / 255.0,
        int(h[4:6], 16) / 255.0,
    )


def _blend_rgb(
    base: Tuple[float, float, float],
    over: Tuple[float, float, float],
    t: float,
) -> Tuple[float, float, float]:
    a = _clamp01(t)
    inv = 1.0 - a
    return (
        base[0] * inv + over[0] * a,
        base[1] * inv + over[1] * a,
        base[2] * inv + over[2] * a,
    )


def _blend_rgba(
    dst: Tuple[float, float, float, float],
    src: Tuple[float, float, float, float],
) -> Tuple[float, float, float, float]:
    sa = _clamp01(src[3])
    da = _clamp01(dst[3])
    out_a = sa + da * (1.0 - sa)
    if out_a <= 1e-6:
        return (0.0, 0.0, 0.0, 0.0)
    r = (src[0] * sa + dst[0] * da * (1.0 - sa)) / out_a
    g = (src[1] * sa + dst[1] * da * (1.0 - sa)) / out_a
    b = (src[2] * sa + dst[2] * da * (1.0 - sa)) / out_a
    return (r, g, b, out_a)


def _set_px(buf: bytearray, width: int, x: int, y: int, r: int, g: int, b: int, a: int) -> None:
    idx = (y * width + x) * 4
    buf[idx] = r
    buf[idx + 1] = g
    buf[idx + 2] = b
    buf[idx + 3] = a


# ---------------------------------------------------------------------------
# 1. Paint Splatter Masks (splat_01.png .. splat_06.png, 512x512 white RGBA)
# ---------------------------------------------------------------------------
def _stamp_disk_max_alpha(
    alpha: bytearray,
    size: int,
    cx: float,
    cy: float,
    radius: float,
    feather: float = 1.8,
) -> None:
    outer = radius + feather
    x0 = max(0, int(math.floor(cx - outer)))
    x1 = min(size - 1, int(math.ceil(cx + outer)))
    y0 = max(0, int(math.floor(cy - outer)))
    y1 = min(size - 1, int(math.ceil(cy + outer)))
    inner = max(0.0, radius - feather * 0.4)
    inv_span = 1.0 / max(1e-4, outer - inner)
    for y in range(y0, y1 + 1):
        dy = y - cy
        row = y * size
        for x in range(x0, x1 + 1):
            dx = x - cx
            d = math.sqrt(dx * dx + dy * dy)
            if d >= outer:
                continue
            if d <= inner:
                a = 255
            else:
                t = (outer - d) * inv_span
                a = int(round(_clamp01(t * t * (3.0 - 2.0 * t)) * 255.0))
            if a > alpha[row + x]:
                alpha[row + x] = a


def _stamp_capsule_max_alpha(
    alpha: bytearray,
    size: int,
    x0f: float,
    y0f: float,
    x1f: float,
    y1f: float,
    r0: float,
    r1: float,
    feather: float = 1.8,
) -> None:
    max_r = max(r0, r1) + feather
    min_x = max(0, int(math.floor(min(x0f, x1f) - max_r)))
    max_x = min(size - 1, int(math.ceil(max(x0f, x1f) + max_r)))
    min_y = max(0, int(math.floor(min(y0f, y1f) - max_r)))
    max_y = min(size - 1, int(math.ceil(max(y0f, y1f) + max_r)))
    vx = x1f - x0f
    vy = y1f - y0f
    seg_len_sq = vx * vx + vy * vy
    if seg_len_sq < 1e-6:
        _stamp_disk_max_alpha(alpha, size, x0f, y0f, max(r0, r1), feather)
        return
    inv_len_sq = 1.0 / seg_len_sq
    for y in range(min_y, max_y + 1):
        py = y - y0f
        row = y * size
        for x in range(min_x, max_x + 1):
            px = x - x0f
            t = _clamp01((px * vx + py * vy) * inv_len_sq)
            proj_x = px - vx * t
            proj_y = py - vy * t
            d = math.sqrt(proj_x * proj_x + proj_y * proj_y)
            r = r0 + (r1 - r0) * t
            outer = r + feather
            if d >= outer:
                continue
            inner = max(0.0, r - feather * 0.4)
            if d <= inner:
                a = 255
            else:
                u = (outer - d) / max(1e-4, outer - inner)
                a = int(round(_clamp01(u * u * (3.0 - 2.0 * u)) * 255.0))
            if a > alpha[row + x]:
                alpha[row + x] = a


def _stamp_disk_cutout(
    alpha: bytearray,
    size: int,
    cx: float,
    cy: float,
    radius: float,
    feather: float = 1.5,
) -> None:
    outer = radius + feather
    x0 = max(0, int(math.floor(cx - outer)))
    x1 = min(size - 1, int(math.ceil(cx + outer)))
    y0 = max(0, int(math.floor(cy - outer)))
    y1 = min(size - 1, int(math.ceil(cy + outer)))
    inner = max(0.0, radius - feather * 0.5)
    inv_span = 1.0 / max(1e-4, outer - inner)
    for y in range(y0, y1 + 1):
        dy = y - cy
        row = y * size
        for x in range(x0, x1 + 1):
            dx = x - cx
            d = math.sqrt(dx * dx + dy * dy)
            if d >= outer:
                continue
            if d <= inner:
                keep = 0.0
            else:
                keep = (d - inner) * inv_span
                keep = keep * keep * (3.0 - 2.0 * keep)
            cur = alpha[row + x]
            new_val = int(round(cur * keep))
            if new_val < cur:
                alpha[row + x] = new_val


def generate_splat_texture(index: int, size: int = 512) -> Path:
    """
    Generates an organic, fluid paint splatter RGBA mask using a 2D metaball
    implicit field with smooth necking tendrils + natural satellite droplets.
    Pure white RGB (255, 255, 255) for artifact-free Decal.modulate tinting.
    """
    rng = random.Random(9001 + index * 1361)
    # Build metaball list: (x, y, support_radius, weight)
    balls: List[Tuple[float, float, float, float]] = []
    cx = size * 0.5 + rng.uniform(-10.0, 10.0)
    cy = size * 0.5 + rng.uniform(-10.0, 10.0)

    # Compact irregular puddle cluster (central mass + 5-7 overlapping offset lobes)
    balls.append((cx, cy, size * rng.uniform(0.18, 0.21), 1.05))
    lobe_count = rng.randint(5, 7)
    for _ in range(lobe_count):
        ang = rng.uniform(0.0, math.tau)
        dist = size * rng.uniform(0.07, 0.155)
        r = size * rng.uniform(0.105, 0.155)
        balls.append((cx + math.cos(ang) * dist, cy + math.sin(ang) * dist, r, 0.92))

    # 6-9 organic uneven splash fingers (smooth necking bridges + bulbous paint tips)
    finger_count = rng.randint(6, 9)
    used_angles: List[float] = []
    for _ in range(finger_count * 4):
        if len(used_angles) >= finger_count:
            break
        ang = rng.uniform(0.0, math.tau)
        if any(abs(math.atan2(math.sin(ang - ua), math.cos(ang - ua))) < 0.36 for ua in used_angles):
            continue
        used_angles.append(ang)
        reach = size * rng.uniform(0.24, 0.40)
        curve = rng.uniform(-0.22, 0.22)
        for step_t, rad_mul, w in (
            (0.42, rng.uniform(0.075, 0.095), 0.78),
            (0.62, rng.uniform(0.052, 0.070), 0.70),
            (0.80, rng.uniform(0.042, 0.058), 0.68),
            (1.00, rng.uniform(0.058, 0.082), 0.96),  # bulbous paint tip
        ):
            cur_ang = ang + curve * step_t * step_t
            dist = min(size * 0.42, reach * step_t)
            balls.append((cx + math.cos(cur_ang) * dist, cy + math.sin(cur_ang) * dist, size * rad_mul, w))

    # Compact Wyvill/cubic metaball kernel (zero infinite tail -> crisp organic waists!)
    grid_n = 256
    scale = grid_n / size
    field = [0.0] * (grid_n * grid_n)

    for bx, by, br, bw in balls:
        gbx = bx * scale
        gby = by * scale
        gbr = max(1.0, br * scale)
        inv_r2 = 1.0 / (gbr * gbr)
        x0 = max(0, int(gbx - gbr))
        x1 = min(grid_n - 1, int(gbx + gbr) + 1)
        y0 = max(0, int(gby - gbr))
        y1 = min(grid_n - 1, int(gby + gbr) + 1)
        for y in range(y0, y1 + 1):
            dy = y - gby
            dy2 = dy * dy
            row = y * grid_n
            for x in range(x0, x1 + 1):
                dx = x - gbx
                q = (dx * dx + dy2) * inv_r2
                if q < 1.0:
                    t = 1.0 - q
                    field[row + x] += bw * t * t * t

    # Crisp anti-aliased edge threshold on upsampled field
    alpha = bytearray(size * size)
    iso = 0.28
    feather = 0.032
    inv_span = 1.0 / (feather * 2.0)
    lo = iso - feather

    for y in range(size):
        fy = (y + 0.5) * scale - 0.5
        y0 = max(0, min(grid_n - 2, int(math.floor(fy))))
        ty = _clamp01(fy - y0)
        row0 = y0 * grid_n
        row1 = (y0 + 1) * grid_n
        out_row = y * size
        for x in range(size):
            fx = (x + 0.5) * scale - 0.5
            x0 = max(0, min(grid_n - 2, int(math.floor(fx))))
            tx = _clamp01(fx - x0)
            v00 = field[row0 + x0]
            v10 = field[row0 + x0 + 1]
            v01 = field[row1 + x0]
            v11 = field[row1 + x0 + 1]
            v0 = v00 + (v10 - v00) * tx
            v1 = v01 + (v11 - v01) * tx
            val = v0 + (v1 - v0) * ty
            if val <= lo:
                continue
            t = _clamp01((val - lo) * inv_span)
            alpha[out_row + x] = int(round(t * t * (3.0 - 2.0 * t) * 255.0))

    # Crisp detached satellite droplets (varied sizes, natural scatter)
    drop_count = rng.randint(14, 24)
    for _ in range(drop_count):
        ang = rng.uniform(0.0, math.tau)
        dist = size * rng.uniform(0.24, 0.445)
        dx = cx + math.cos(ang) * dist
        dy = cy + math.sin(ang) * dist
        dr = size * rng.uniform(0.008, 0.028)
        if rng.random() < 0.42:
            tail = dr * rng.uniform(0.7, 1.5)
            tx = dx - math.cos(ang) * tail
            ty = dy - math.sin(ang) * tail
            _stamp_capsule_max_alpha(alpha, size, tx, ty, dx, dy, dr * 0.45, dr, feather=1.5)
        else:
            _stamp_disk_max_alpha(alpha, size, dx, dy, dr, feather=1.5)

    # Tiny fine spray flecks near splash tips
    fleck_count = rng.randint(16, 26)
    for _ in range(fleck_count):
        ang = rng.uniform(0.0, math.tau)
        dist = size * rng.uniform(0.28, 0.46)
        fx = cx + math.cos(ang) * dist
        fy = cy + math.sin(ang) * dist
        fr = size * rng.uniform(0.004, 0.010)
        _stamp_disk_max_alpha(alpha, size, fx, fy, fr, feather=1.2)

    # Strictly zero border alpha so decals never clip into a square edge
    rgba = bytearray(size * size * 4)
    margin = 6
    for y in range(size):
        row = y * size
        y_edge = y < margin or y >= size - margin
        for x in range(size):
            a = 0 if (y_edge or x < margin or x >= size - margin) else alpha[row + x]
            idx = (row + x) * 4
            rgba[idx] = 255
            rgba[idx + 1] = 255
            rgba[idx + 2] = 255
            rgba[idx + 3] = a

    out_path = TEXTURES_DIR / f"splat_{index:02d}.png"
    return write_png_rgba(out_path, size, size, rgba)


# ---------------------------------------------------------------------------
# 2. Team Flag Emblem Banners (512x256 opaque RGBA)
# ---------------------------------------------------------------------------
def _sd_polygon_signed(px: float, py: float, verts: List[Tuple[float, float]]) -> float:
    """Negative inside polygon, positive outside (Euclidean distance)."""
    n = len(verts)
    d2 = 1e20
    s = 1.0
    j = n - 1
    for i in range(n):
        xi, yi = verts[i]
        xj, yj = verts[j]
        ex = xj - xi
        ey = yj - yi
        wx = px - xi
        wy = py - yi
        denom = ex * ex + ey * ey
        t = _clamp01((wx * ex + wy * ey) / denom) if denom > 1e-8 else 0.0
        bx = wx - ex * t
        by = wy - ey * t
        cur = bx * bx + by * by
        if cur < d2:
            d2 = cur
        c1 = py >= yi
        c2 = py < yj
        c3 = ex * wy > ey * wx
        if (c1 and c2 and c3) or (not c1 and not c2 and not c3):
            s = -s
        j = i
    return s * math.sqrt(d2)


def generate_flag_texture(team: str, width: int = 512, height: int = 256) -> Path:
    if team == "azure":
        primary = _hex_rgb("#147EFB")
        secondary = _hex_rgb("#0B4EB8")
        deep = _hex_rgb("#0B2A4A")
        accent = _hex_rgb("#22D3EE")
        white = _hex_rgb("#F8FAFC")
    else:
        primary = _hex_rgb("#F43F2E")
        secondary = _hex_rgb("#C41F17")
        deep = _hex_rgb("#4A1410")
        accent = _hex_rgb("#FFAA1A")
        white = _hex_rgb("#F8FAFC")

    # Outer shield/crest silhouette centered slightly left-of-middle (reads strong in wind)
    cx, cy = 0.46, 0.50
    aspect = width / height  # 2.0

    def to_local(u: float, v: float) -> Tuple[float, float]:
        return ((u - cx) * aspect, v - cy)

    if team == "azure":
        # Stylized tactical shield + lightning bolt
        shield_outer = [
            (0.0, 0.34),
            (0.28, 0.24),
            (0.24, -0.06),
            (0.0, -0.34),
            (-0.24, -0.06),
            (-0.28, 0.24),
        ]
        shield_inner = [(x * 0.78, y * 0.78) for (x, y) in shield_outer]
        bolt = [
            (0.05, 0.21),
            (-0.10, 0.01),
            (0.01, 0.01),
            (-0.06, -0.22),
            (0.12, -0.01),
            (0.01, -0.01),
        ]
    else:
        # Bold diamond crest + stylized star/chevron flame
        shield_outer = [
            (0.0, 0.35),
            (0.30, 0.0),
            (0.0, -0.35),
            (-0.30, 0.0),
        ]
        shield_inner = [(x * 0.77, y * 0.77) for (x, y) in shield_outer]
        # 4-point dynamic flare star inside diamond
        bolt = [
            (0.0, 0.22),
            (0.065, 0.065),
            (0.20, 0.0),
            (0.065, -0.065),
            (0.0, -0.22),
            (-0.065, -0.065),
            (-0.20, 0.0),
            (-0.065, 0.065),
        ]

    rgba = bytearray(width * height * 4)
    aa = 0.006

    for y in range(height):
        # PNG row 0 = top (v=1), row height-1 = bottom (v=0)
        v = 1.0 - (y + 0.5) / height
        dv_mid = abs(v - 0.5)
        for x in range(width):
            u = (x + 0.5) / width

            # Base bold field with subtle diagonal tonal band
            diag = u * 0.85 + (v - 0.5) * 0.45
            col = primary
            if 0.26 < diag < 0.60:
                col = _blend_rgb(col, secondary, 0.38)
            elif diag >= 0.78:
                col = _blend_rgb(col, secondary, 0.52)

            # Subtle diagonal woven cloth sheen lines
            weave = 0.03 * math.sin((u * 140.0 + v * 70.0) * math.pi)
            col = (
                _clamp01(col[0] + weave),
                _clamp01(col[1] + weave),
                _clamp01(col[2] + weave),
            )

            # Horizontal team racing stripes top & bottom
            top_bot_dist = min(v, 1.0 - v)
            # Outer dark trim border
            if top_bot_dist < 0.065:
                col = deep
            # Crisp white stripe
            w_stripe = 1.0 - _smoothstep(0.022 - aa, 0.022 + aa, abs(top_bot_dist - 0.115))
            col = _blend_rgb(col, white, w_stripe)
            # Bright accent thin stripe
            a_stripe = 1.0 - _smoothstep(0.013 - aa, 0.013 + aa, abs(top_bot_dist - 0.165))
            col = _blend_rgb(col, accent, a_stripe)

            # Dynamic center horizontal speed bars behind emblem
            bar_mask = 1.0 - _smoothstep(0.052 - aa, 0.052 + aa, dv_mid)
            col = _blend_rgb(col, deep, bar_mask * 0.65)
            bar_edge = 1.0 - _smoothstep(0.011 - aa, 0.011 + aa, abs(dv_mid - 0.068))
            col = _blend_rgb(col, white, bar_edge)

            # Flying-edge chevron arrow bars (u ~ 0.72..0.98) for strong motion read
            chev_coord = u - (0.5 - dv_mid) * 0.28
            c1 = 1.0 - _smoothstep(0.026 - aa, 0.026 + aa, abs(chev_coord - 0.72))
            c2 = 1.0 - _smoothstep(0.022 - aa, 0.022 + aa, abs(chev_coord - 0.82))
            col = _blend_rgb(col, white, c1)
            col = _blend_rgb(col, accent, c2)

            # Left pole sleeve header band (u < 0.075)
            if u < 0.088:
                col = deep
            pipe_mask = 1.0 - _smoothstep(0.008 - aa, 0.008 + aa, abs(u - 0.095))
            col = _blend_rgb(col, white, pipe_mask)

            # Central emblem crest
            lx, ly = to_local(u, v)
            d_outer = _sd_polygon_signed(lx, ly, shield_outer)
            if d_outer < 0.04:
                # Subtle drop shadow
                d_shadow = _sd_polygon_signed(lx - 0.02, ly + 0.025, shield_outer)
                col = _blend_rgb(col, deep, (1.0 - _smoothstep(-0.015, 0.015, d_shadow)) * 0.55)
                # Outer white border
                col = _blend_rgb(col, white, 1.0 - _smoothstep(-0.008, 0.008, d_outer))
                # Inner dark shield body
                d_inner = _sd_polygon_signed(lx, ly, shield_inner)
                col = _blend_rgb(col, deep, 1.0 - _smoothstep(-0.008, 0.008, d_inner))
                # Inner accent ring
                ring = 1.0 - _smoothstep(0.010, 0.020, abs(d_inner + 0.025))
                col = _blend_rgb(col, accent, ring * (1.0 if d_inner < 0.0 else 0.0))
                # Center graphic glyph
                d_bolt = _sd_polygon_signed(lx, ly, bolt)
                col = _blend_rgb(col, white, 1.0 - _smoothstep(-0.007, 0.007, d_bolt))

            _set_px(
                rgba,
                width,
                x,
                y,
                int(round(_clamp01(col[0]) * 255.0)),
                int(round(_clamp01(col[1]) * 255.0)),
                int(round(_clamp01(col[2]) * 255.0)),
                255,
            )

    out_path = TEXTURES_DIR / f"flag_emblem_{team}.png"
    return write_png_rgba(out_path, width, height, rgba)


# ---------------------------------------------------------------------------
# 3. Tactical Aiming Reticle (128x128 RGBA)
# ---------------------------------------------------------------------------
def generate_reticle_texture(size: int = 128) -> Path:
    rgba = bytearray(size * size * 4)
    center = (size - 1) * 0.5

    def sd_round_rect(px: float, py: float, hx: float, hy: float, r: float) -> float:
        qx = abs(px) - (hx - r)
        qy = abs(py) - (hy - r)
        outside = math.sqrt(max(qx, 0.0) ** 2 + max(qy, 0.0) ** 2)
        inside = min(max(qx, qy), 0.0)
        return outside + inside - r

    for y in range(size):
        py = y - center
        for x in range(size):
            px = x - center
            d = math.sqrt(px * px + py * py)
            ang = math.atan2(py, px)

            # Signed distance to white reticle elements (negative = inside)
            # 1) Crisp center dot
            sd = d - 3.2

            # 2) Four cardinal tactical ticks with clean center gap
            for tx, ty, hx, hy in (
                (0.0, -25.0, 2.2, 10.5),
                (0.0, 25.0, 2.2, 10.5),
                (-25.0, 0.0, 10.5, 2.2),
                (25.0, 0.0, 10.5, 2.2),
            ):
                sd = min(sd, sd_round_rect(px - tx, py - ty, hx, hy, 1.4))

            # 3) Four diagonal subtle outer bracket arcs (radius ~41px)
            abs_sin2 = abs(math.sin(2.0 * ang))
            if abs_sin2 > 0.35:
                # Angle gap cutoff around cardinal axes
                arc_dist = abs(d - 42.0) - 2.1
                edge_ang = (abs(math.asin(min(1.0, abs_sin2))) - math.asin(0.35)) * 21.0
                # Trim ends cleanly
                sd_arc = max(arc_dist, -edge_ang)
                sd = min(sd, sd_arc)

            # 4) Four small inner diagonal corner pips (radius ~14px)
            if abs_sin2 > 0.96:
                sd_pip = abs(d - 16.5) - 1.3
                sd_pip = max(sd_pip, -(abs_sin2 - 0.96) * 60.0)
                sd = min(sd, sd_pip)

            # Compose dark outline shadow + crisp white fill
            outline_a = 1.0 - _smoothstep(0.6, 2.8, sd)
            fill_a = 1.0 - _smoothstep(-0.7, 0.7, sd)

            dst = (0.0, 0.0, 0.0, 0.0)
            if outline_a > 0.0:
                dst = _blend_rgba(dst, (0.04, 0.07, 0.12, outline_a * 0.72))
            if fill_a > 0.0:
                dst = _blend_rgba(dst, (1.0, 1.0, 1.0, fill_a))

            _set_px(
                rgba,
                size,
                x,
                y,
                int(round(_clamp01(dst[0]) * 255.0)),
                int(round(_clamp01(dst[1]) * 255.0)),
                int(round(_clamp01(dst[2]) * 255.0)),
                int(round(_clamp01(dst[3]) * 255.0)),
            )

    out_path = TEXTURES_DIR / "reticle.png"
    return write_png_rgba(out_path, size, size, rgba)


def generate_all_textures() -> List[Path]:
    TEXTURES_DIR.mkdir(parents=True, exist_ok=True)
    generated: List[Path] = []
    for i in range(1, 7):
        generated.append(generate_splat_texture(i))
    generated.append(generate_flag_texture("azure"))
    generated.append(generate_flag_texture("crimson"))
    generated.append(generate_reticle_texture())
    return generated


if __name__ == "__main__":
    paths = generate_all_textures()
    for p in paths:
        print(f"[TEXTURE] Generated {p.name} ({p.stat().st_size:,} bytes)")
    print(f"[TEXTURE] Done: {len(paths)} textures written to {TEXTURES_DIR}")
