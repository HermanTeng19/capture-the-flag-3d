# Project Rules: Capture the Flag (Godot 4.7 + Blender 5.3)

## 1. Blender Asset Pipeline Standards (Blender 5.3.0 / Python 3.13)
- All 3D assets must be generated via reproducible Python scripts in `tools/blender/` (sharing `tools/blender/common.py`) and exported headlessly (`/Applications/Blender.app/Contents/MacOS/Blender --background --python <script>`).
- Export format: `.glb` (glTF 2.0 binary, `export_yup=True`, `export_apply=True`) into `assets/models/`; procedural textures into `assets/textures/`.
- Scale & Orientation: 1 Blender unit = 1 meter. Characters ~1.7m–1.8m tall, facing `+Y` in Blender (`-Z` in Godot). Apply all transforms (`bpy.ops.object.transform_apply(location=False, rotation=True, scale=True)`). Pivot/origin at bottom-center (`Z=0` in Blender -> `Y=0` in Godot) for props, bunkers, arena pieces, and characters.
- Blender 5.3 Compatibility & Materials: Never use removed `mesh.use_auto_smooth` (use `bmesh` bevel + `EdgeSplit` / smooth polygons from `common.py`). Use clean Principled BSDF PBR materials (subtle roughness/coat differentiation, avoid flat plastic look unless intentional for inflatable vinyl bunkers, and avoid wiring unbaked procedural Noise into `Roughness` for glTF export).

## 2. Godot 4.7 Architecture & Visual Standards
- Renderer: Forward+ with 4x MSAA, 4096 soft PCF directional shadows, ACES Filmic tonemapping, subtle Glow/Bloom (`hdr_threshold >= 1.05`), and SSAO.
- Single Source of Truth: Use Autoloads `GameConstants` (`scripts/autoload/game_constants.gd`) and `AudioManager` (`scripts/autoload/audio_manager.gd`); never add matching `class_name` declarations to Autoload scripts.
- 3D Physics Collision Layers (10 layers, strictly enforced and registered in `project.godot` & `GameConstants`):
  - Layer 1: `WorldGround` (Arena turf & pedestal walkable tops)
  - Layer 2: `CoverHard` (Bunkers, crates, tires, perimeter kickboards — blocks movement, sightlines, and paintballs)
  - Layer 3: `ArenaBoundary` (Full-height perimeter boundary walls)
  - Layer 4: `TeamAzureBody` (Azure player + Azure AI characters)
  - Layer 5: `TeamCrimsonBody` (Crimson AI characters)
  - Layer 6: `AzureProjectile` (Azure paintballs — hits Crimson & world, ignores Azure teammates)
  - Layer 7: `CrimsonProjectile` (Crimson paintballs — hits Azure & world, ignores Crimson teammates)
  - Layer 8: `FlagTrigger` (Flag pickup / return `Area3D`)
  - Layer 9: `BaseZoneTrigger` (Base capture scoring `Area3D`)
  - Layer 10: `AimRaycastPlane` (Invisible aim plane at `Y = 1.05m`)
- 3D Visual Render Layers (Decal isolation):
  - Layer 1: `ArenaSurfacesDecalTarget` (Turf, bunkers, props, pedestals — `Decal.cull_mask = 1`)
  - Layer 2: `ActorsAndVFX` (Characters, flags, projectiles, rings — excluded from Decals)
  - Layer 3: `StadiumExterior` (Bleachers, floodlights, trees, hedges)
- Performance & Paint Splatter Decal Rules:
  - Use an object pool (ring buffer, max 400 decals) for persistent paint splatters so frame rate remains locked at 60+ FPS.
  - Align each Decal's local `+Y` axis strictly with `hit_normal` (via `GameConstants.build_decal_basis_from_normal`) and keep projection depth (`size.y`) at ~`0.35m` (`GameConstants.SPLATTER_PROJECTION_DEPTH`) so paint never bleeds through bunker backsides.
- Verification: After every major change, run Godot CLI headless checks (`/opt/homebrew/bin/godot --headless --path . --import`, `--check-only --script` for modified GDScripts, and once `scenes/main.tscn` is registered, `--headless --quit --path .` + `tests/smoke_test.gd`) to confirm zero parse errors, zero broken `res://` paths, and clean scene loading.
