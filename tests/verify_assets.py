"""
Asset verification script for Capture the Flag.
Checks every exported .glb model and .png texture for:
  - existence and non-empty file size
  - valid glTF 2.0 binary header & JSON chunk parsing
  - valid PNG magic header & IHDR dimensions
  - required hierarchical node names & parent-child relationships in player GLBs
  - required `ChainlinkPanel` child node in full fence segment GLBs
"""

from __future__ import annotations

import json
import struct
import sys
from pathlib import Path
from typing import Dict, List, Set, Tuple

PROJECT_ROOT = Path(__file__).resolve().parent.parent
MODELS_DIR = PROJECT_ROOT / "assets" / "models"
TEXTURES_DIR = PROJECT_ROOT / "assets" / "textures"

EXPECTED_TEXTURES: Dict[str, Tuple[int, int]] = {
    "splat_01.png": (512, 512),
    "splat_02.png": (512, 512),
    "splat_03.png": (512, 512),
    "splat_04.png": (512, 512),
    "splat_05.png": (512, 512),
    "splat_06.png": (512, 512),
    "flag_emblem_azure.png": (512, 256),
    "flag_emblem_crimson.png": (512, 256),
    "reticle.png": (128, 128),
}

EXPECTED_GLBS: List[str] = [
    # Bunkers (9)
    "bunker_can_azure.glb",
    "bunker_can_crimson.glb",
    "bunker_can_yellow.glb",
    "bunker_snake_azure.glb",
    "bunker_snake_crimson.glb",
    "bunker_snake_yellow.glb",
    "bunker_wedge_azure.glb",
    "bunker_wedge_crimson.glb",
    "bunker_center_tower.glb",
    # Props (3)
    "prop_tire_stack.glb",
    "prop_crate_stack.glb",
    "prop_crate_single.glb",
    # Arena & Exterior (16)
    "base_pedestal_azure.glb",
    "base_pedestal_crimson.glb",
    "flag_pole.glb",
    "flag_cloth_azure.glb",
    "flag_cloth_crimson.glb",
    "fence_segment_azure.glb",
    "fence_segment_crimson.glb",
    "fence_segment_neutral.glb",
    "fence_low_segment_azure.glb",
    "fence_low_segment_crimson.glb",
    "fence_low_segment_neutral.glb",
    "stadium_bleacher.glb",
    "stadium_floodlight.glb",
    "env_tree_broadleaf.glb",
    "env_tree_pine.glb",
    "env_hedge_row.glb",
    # Characters (2)
    "player_azure.glb",
    "player_crimson.glb",
    # Pickups (2)
    "pickup_health_bottle.glb",
    "pickup_super_star.glb",
    # Weapons (4)
    "weapon_t1_carbine.glb",
    "weapon_t2_smg.glb",
    "weapon_t3_shotgun.glb",
    "weapon_t4_railgun.glb",
]

WEAPON_GLBS: Set[str] = {
    "weapon_t1_carbine.glb",
    "weapon_t2_smg.glb",
    "weapon_t3_shotgun.glb",
    "weapon_t4_railgun.glb",
}

REQUIRED_CHARACTER_NODES: Set[str] = {
    "LegsPivot",
    "LegL",
    "LegR",
    "UpperBodyPivot",
    "Torso",
    "BackpackTank",
    "HeadHelmet",
    "ArmL",
    "ArmR",
    "FlagMountPoint",
    "WeaponPivot",
    "PaintballMarker",
    "PaintballHopper",
    "MuzzlePoint",
}

REQUIRED_CHARACTER_CHILDREN: Dict[str, Set[str]] = {
    "LegsPivot": {"LegL", "LegR"},
    "UpperBodyPivot": {
        "Torso",
        "BackpackTank",
        "HeadHelmet",
        "ArmL",
        "ArmR",
        "FlagMountPoint",
        "WeaponPivot",
    },
    "WeaponPivot": {"PaintballMarker", "PaintballHopper", "MuzzlePoint"},
}


def read_png_info(path: Path) -> Tuple[int, int, int, int]:
    data = path.read_bytes()
    if len(data) < 33:
        raise ValueError("PNG too small")
    if data[:8] != b"\x89PNG\r\n\x1a\n":
        raise ValueError(f"Invalid PNG signature: {data[:8]!r}")
    chunk_len, chunk_type = struct.unpack(">I4s", data[8:16])
    if chunk_type != b"IHDR" or chunk_len != 13:
        raise ValueError(f"Invalid IHDR chunk: type={chunk_type!r}, len={chunk_len}")
    width, height, bit_depth, color_type = struct.unpack(">IIBB", data[16:26])
    return width, height, bit_depth, color_type


def read_glb_json(path: Path) -> dict:
    data = path.read_bytes()
    if len(data) < 20:
        raise ValueError("GLB too small")
    magic, version, total_length = struct.unpack("<4sII", data[:12])
    if magic != b"glTF":
        raise ValueError(f"Invalid GLB magic: {magic!r}")
    if version != 2:
        raise ValueError(f"Unsupported glTF version: {version}")
    if total_length != len(data):
        raise ValueError(f"GLB length mismatch: header={total_length}, file={len(data)}")
    chunk_len, chunk_type = struct.unpack("<I4s", data[12:20])
    if chunk_type != b"JSON":
        raise ValueError(f"First GLB chunk is not JSON: {chunk_type!r}")
    raw_json = data[20 : 20 + chunk_len].decode("utf-8").rstrip(" \x00")
    return json.loads(raw_json)


def check_textures(errors: List[str]) -> None:
    print(f"Checking {len(EXPECTED_TEXTURES)} PNG textures...")
    for name, (exp_w, exp_h) in EXPECTED_TEXTURES.items():
        path = TEXTURES_DIR / name
        if not path.exists():
            errors.append(f"MISSING TEXTURE: {path}")
            continue
        size = path.stat().st_size
        if size < 256:
            errors.append(f"TINY TEXTURE: {name} ({size} bytes)")
            continue
        try:
            w, h, bd, ct = read_png_info(path)
        except Exception as exc:
            errors.append(f"BAD PNG {name}: {exc}")
            continue
        if (w, h) != (exp_w, exp_h) or bd != 8 or ct != 6:
            errors.append(
                f"TEXTURE FORMAT MISMATCH {name}: got {w}x{h} bd={bd} ct={ct}, expected {exp_w}x{exp_h} RGBA8"
            )
        else:
            print(f"  [OK] {name} ({w}x{h} RGBA8, {size:,} bytes)")


def check_glbs(errors: List[str]) -> None:
    print(f"Checking {len(EXPECTED_GLBS)} GLB models...")
    for name in EXPECTED_GLBS:
        path = MODELS_DIR / name
        if not path.exists():
            errors.append(f"MISSING GLB: {path}")
            continue
        size = path.stat().st_size
        if size < 512:
            errors.append(f"TINY GLB: {name} ({size} bytes)")
            continue
        try:
            gltf = read_glb_json(path)
        except Exception as exc:
            errors.append(f"BAD GLB {name}: {exc}")
            continue

        nodes = gltf.get("nodes", [])
        meshes = gltf.get("meshes", [])
        node_names = {n.get("name", "") for n in nodes}
        if not meshes:
            errors.append(f"NO MESHES in {name}")
            continue

        # Build parent -> child name mapping
        child_map: Dict[str, Set[str]] = {}
        for n in nodes:
            pname = n.get("name", "")
            children = n.get("children", [])
            if children:
                child_map[pname] = {nodes[idx].get("name", "") for idx in children if idx < len(nodes)}

        # Check ChainlinkPanel in full fence segments
        if name.startswith("fence_segment_"):
            if "ChainlinkPanel" not in node_names:
                errors.append(f"MISSING `ChainlinkPanel` node in {name}: found {sorted(node_names)}")

        # Check MuzzlePoint in tiered weapon GLBs
        if name in WEAPON_GLBS:
            if "MuzzlePoint" not in node_names:
                errors.append(f"MISSING `MuzzlePoint` node in {name}: found {sorted(node_names)}")

        # Check character hierarchy
        if name in ("player_azure.glb", "player_crimson.glb"):
            missing = REQUIRED_CHARACTER_NODES - node_names
            if missing:
                errors.append(f"MISSING character nodes in {name}: {sorted(missing)}")
            for parent_name, req_children in REQUIRED_CHARACTER_CHILDREN.items():
                actual = child_map.get(parent_name, set())
                missing_ch = req_children - actual
                if missing_ch:
                    errors.append(
                        f"BAD hierarchy in {name}: {parent_name} missing children {sorted(missing_ch)} (has {sorted(actual)})"
                    )

        print(f"  [OK] {name} (nodes={len(nodes)}, meshes={len(meshes)}, {size:,} bytes)")


def main() -> int:
    errors: List[str] = []
    check_textures(errors)
    check_glbs(errors)

    if errors:
        print("\nASSET VERIFICATION FAILED:")
        for err in errors:
            print(f"  [FAIL] {err}")
        return 1

    print(
        f"\nALL ASSETS VERIFIED: {len(EXPECTED_TEXTURES)}/{len(EXPECTED_TEXTURES)} PNG textures, "
        f"{len(EXPECTED_GLBS)}/{len(EXPECTED_GLBS)} GLB models PASS."
    )
    return 0


if __name__ == "__main__":
    sys.exit(main())
