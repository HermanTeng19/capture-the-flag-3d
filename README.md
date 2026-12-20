# Capture the Flag 3D

Top-down 3D competitive paintball **Capture the Flag** arena game built with **Godot 4.7** and **Blender 5.3**.

- **Play Online (WebGL2):** https://capture-the-flag-3d.vercel.app
- **Desktop Downloads (`v1.0.0`):** https://github.com/HermanTeng19/capture-the-flag-3d/releases/tag/v1.0.0
  - `CaptureTheFlag-macOS.dmg` / `CaptureTheFlag-macOS.zip` — Universal (`arm64` + `x86_64`), Forward+ graphics
  - `CaptureTheFlag-Windows-x64.zip` — Windows `x86_64` (embedded PCK), Forward+ graphics

> **macOS First-Launch Tip:** The desktop app bundle is ad-hoc signed. If Gatekeeper blocks launching it the first time, **right-click → Open** in Finder, or run:
> ```bash
> xattr -cr /path/to/CaptureTheFlag.app
> ```

---

## Key Features

- **4v4 Tactical CTF AI:** Azure vs. Crimson teams powered by a baked NavMesh with coordinated flag runners, defenders, cover usage, and flank behavior.
- **32 Custom Blender 5.3 PBR Assets + 9 Procedural Textures:** Reproducibly generated `.glb` models (`assets/models/`) covering characters, inflatable vinyl bunkers, perimeter fencing, stadium exterior, crates, tires, flags, base pedestals, and pickups, plus 9 procedural PNGs (`assets/textures/`) including 6 paint splatters, team flag emblems, and a custom reticle.
- **400-Pool Persistent Paint Splatters:** Ring-buffered splatter system that uses native Godot `Decal` projection on desktop Forward+ and automatically falls back to normal-aligned textured quads in WebGL2 / `gl_compatibility`.
- **Asymmetric Respawn Cooldowns:** `10s` respawn cooldown for eliminated enemies vs. `3s` respawn cooldown for allies.
- **Timed Relocating Health Bottles:** Field pickups that restore **`+50 HP`** and periodically relocate around the arena.
- **Super Star Shield Power-Up:** Spawns **2x per match** at random locations for a **7-second** Mario-style invincibility window featuring a rainbow shader and **`1.15x` speed boost**.
- **Procedural Audio:** Synthesized WebAudio/WAV sound effects via `AudioManager`.
- **Dual Renderer Support:** Desktop Forward+ (`4x MSAA`, `4096` soft PCF directional shadows, ACES Filmic tonemapping, Glow/Bloom, SSAO) and Web Compatibility (`gl_compatibility`).

---

## Controls

Supports both **Full-Keyboard (mouse-free)** play and seamless **Mouse + `WASD`** hybrid play.

| Action | Full-Keyboard Mode | Mouse + Hybrid Mode |
| --- | --- | --- |
| Move | `W` `A` `S` `D` | `W` `A` `S` `D` |
| Aim / Shoot Direction | `↑` `↓` `←` `→` (twin-stick aim + auto-fire) | Mouse cursor |
| 360° Manual Turn | `Q` / `E` | — |
| Fire | `J` / `Enter` / `F` | Left Click |
| Toggle Auto-Aim | `Tab` / `L` | `Tab` / `L` |
| Dash | `Shift` / `Space` / `K` | `Shift` / `Space` / `K` |
| Reload | `R` / `U` | `R` / `U` |
| Pause | `Esc` | `Esc` |
| Rematch (post-match) | `Enter` / `Space` | `Enter` / `Space` or click |

---

## Reproducible Local Builds & Verification

### Requirements

- **Godot 4.7.2-stable** (CLI at `/opt/homebrew/bin/godot` on macOS, plus 4.7.2-stable export templates for packaging)
- **Blender 5.3.0** (`/Applications/Blender.app/Contents/MacOS/Blender`)
- **Python 3**

### 1. Generate & Verify Blender Assets

```bash
/Applications/Blender.app/Contents/MacOS/Blender --background --python tools/blender/generate_all_assets.py
python3 tests/verify_assets.py
```

### 2. Import, Run & Smoke Test in Godot 4.7

```bash
/opt/homebrew/bin/godot --headless --path . --import
/opt/homebrew/bin/godot --path .
/opt/homebrew/bin/godot --headless --path . --script tests/smoke_test.gd
```

### 3. Export Web, macOS & Windows Releases

```bash
bash tools/export_all.sh
```

Outputs are generated under `build/`:
- `build/web/` (`index.html`, `index.js`, `index.wasm`, `index.pck`, `vercel.json`)
- `build/macos/` (`CaptureTheFlag.app`, `CaptureTheFlag-macOS.zip`, `CaptureTheFlag-macOS.dmg`)
- `build/windows/` (`CaptureTheFlag.exe`, `CaptureTheFlag-Windows-x64.zip`)

---

## Project Layout

```text
assets/
  models/        # 32 Blender 5.3 exported .glb assets
  textures/      # 9 procedural PNG textures (splatters, emblems, reticle)
scenes/          # Godot scenes (main, arena, actors, combat, ui)
scripts/         # GDScript source (autoload, core, actors, combat, ctf, ui)
shaders/         # Custom GDShaders (turf, flag wave, energy ring, hit flash, star shield, chainlink)
tests/           # verify_assets.py & Godot headless smoke_test.gd
tools/
  blender/       # Reproducible Python 3.13 / Blender 5.3 asset generators
  export_all.sh  # Headless Web, macOS & Windows export/packaging script
```
