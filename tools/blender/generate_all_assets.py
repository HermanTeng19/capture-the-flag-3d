"""
Master Blender 5.3.0 asset generation runner for Capture the Flag.

Runs all procedural generators in order:
  1. gen_textures.py   -> 9 PNG textures (splats, team flags, reticle)
  2. gen_bunkers.py    -> 9 inflatable speedball bunker GLBs
  3. gen_props.py      -> 3 tactical cover prop GLBs
  4. gen_arena.py      -> 16 arena/stadium/foliage GLBs
  5. gen_characters.py -> 2 player/AI character GLBs
  6. gen_pickups.py    -> 2 pickup GLBs (health bottle, super star)
  7. gen_weapons.py    -> 4 tiered paintball weapon GLBs

Usage:
  /Applications/Blender.app/Contents/MacOS/Blender --background --python tools/blender/generate_all_assets.py
"""

from __future__ import annotations

import sys
import time
from pathlib import Path

SCRIPT_DIR = Path(__file__).resolve().parent
if str(SCRIPT_DIR) not in sys.path:
    sys.path.insert(0, str(SCRIPT_DIR))

import common
import gen_arena
import gen_bunkers
import gen_characters
import gen_pickups
import gen_props
import gen_textures
import gen_weapons


def main() -> None:
    t0 = time.perf_counter()
    common.ensure_dirs()

    print("=== [1/5] Generating Procedural Textures ===")
    textures = gen_textures.generate_all_textures()
    for p in textures:
        print(f"  + {p.name} ({p.stat().st_size:,} bytes)")

    print("=== [2/5] Generating Inflatable Bunkers ===")
    bunkers = gen_bunkers.generate_all_bunkers()
    for p in bunkers:
        print(f"  + {p.name} ({p.stat().st_size:,} bytes)")

    print("=== [3/5] Generating Tactical Props ===")
    props = gen_props.generate_all_props()
    for p in props:
        print(f"  + {p.name} ({p.stat().st_size:,} bytes)")

    print("=== [4/5] Generating Arena, Stadium & Foliage ===")
    arena = gen_arena.generate_all_arena()
    for p in arena:
        print(f"  + {p.name} ({p.stat().st_size:,} bytes)")

    print("=== [5/6] Generating Tactical Characters ===")
    characters = gen_characters.generate_all_characters()
    for p in characters:
        print(f"  + {p.name} ({p.stat().st_size:,} bytes)")

    print("=== [6/7] Generating Pickups ===")
    pickups = gen_pickups.generate_all_pickups()
    for p in pickups:
        print(f"  + {p.name} ({p.stat().st_size:,} bytes)")

    print("=== [7/7] Generating Tiered Paintball Weapons ===")
    weapons = gen_weapons.generate_all_weapons()
    for p in weapons:
        print(f"  + {p.name} ({p.stat().st_size:,} bytes)")

    all_glbs = bunkers + props + arena + characters + pickups + weapons
    elapsed = time.perf_counter() - t0
    print(f"=== COMPLETE in {elapsed:.2f}s: {len(textures)} textures, {len(all_glbs)} GLBs ===")


if __name__ == "__main__":
    main()
