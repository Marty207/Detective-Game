# AI Detective

A single-player, third-person 3D detective game set in a fictional Miami-inspired city.
Investigate AI-generated cases, interview suspects, collect evidence and make arrests
with real consequences.

**Current status:** Phase 2 (Driving) complete. See [`docs/DEVELOPMENT_CHECKLIST.md`](docs/DEVELOPMENT_CHECKLIST.md).

## Tech stack

| Technology | Purpose |
| --- | --- |
| Godot 4 (Standard, 4.8) | Game engine, Mobile renderer |
| GDScript | Gameplay programming |
| Blender | 3D assets |
| Python + FastAPI | AI backend (Phase 6) |
| OpenAI + DeepSeek | Investigations and dialogue (Phase 6) |
| JSON + SQLite | Game data |
| Git + GitHub | Version control |

## Getting started

1. Install Godot 4 Standard (not .NET): `brew install --cask godot` or download from <https://godotengine.org>.
2. Open Godot, click **Import**, select this folder's `project.godot`, then **Import & Edit**.
3. Press **F5** (or the ▶ button, top right) to run the game.

### Controls

| Key | Action |
| --- | --- |
| W A S D | Move (relative to camera) |
| Mouse | Look around |
| Shift | Run |
| Space | Jump |
| F | Get in the nearest car (within ~3.5 m) / get out |
| Esc | Release the mouse cursor (click the game to recapture) |
| F3 | Toggle debug overlay (FPS, memory, speed) |

**While driving:** W accelerate, S brake then reverse, A / D steer, Space handbrake.

`E`, `Tab` and `M` are already defined in the Input Map (interact, notebook, map)
but do nothing yet.

The main scene is now the driving test area (`scenes/city/test_driving_area.tscn`).
The walking-only test level is still available at `scenes/city/test_environment.tscn`.

### Running the automated tests

```bash
godot --headless -s tests/test_player_movement.gd
godot --headless -s tests/test_driving.gd
```

Exit code `0` means all checks passed.

## Project structure

```
scenes/        Godot scenes (.tscn) — what things are made of
  player/      Detective character
  city/        Test environment, future city districts; city/props for reusable pieces
  ui/          HUD, menus, debug overlay
  vehicles/ police_department/ npc/   (later phases)
scripts/       GDScript — how things behave
  player/ city/ ui/
  vehicles/ traffic/ pedestrians/ investigations/ dialogue/ save_system/   (later phases)
assets/        models/ textures/ animations/ audio/  (only free, properly licensed assets)
data/          cases/ suspects/ evidence/  (JSON case data)
backend/       api/ services/ database/  (Python FastAPI, Phase 6)
tests/         Automated checks
docs/          Development checklist and notes
```

## Architecture notes

- **Scenes vs. scripts.** Scenes describe a node tree (body, collision, camera); scripts attach
  behaviour. Keeping them in parallel folders makes systems easy to find and reuse.
- **Player = `CharacterBody3D`.** Kinematic body we move ourselves with `move_and_slide()`.
  Gives tight, predictable "game feel" control, unlike a physics-simulated `RigidBody3D`
  (which vehicles will use in Phase 2).
- **Camera rig.** `CameraPivot` (yaw) → `SpringArm3D` (pitch) → `Camera3D`. The spring arm casts a
  sphere backwards and pulls the camera in when a wall is in the way.
- **Movement is camera-relative.** W always moves "into the screen"; the `Visual` child turns to face
  the movement direction while the physics body itself never rotates.
- **Vehicle = `VehicleBody3D`.** Godot's built-in car physics. Four `VehicleWheel3D` children handle
  suspension and grip; `vehicle_controller.gd` only sets engine, brake and steering. The car's nose
  points along **+Z**, so its front wheels sit at +Z.
- **Getting in and out.** The player finds the nearest node in the `vehicles` group, hides itself,
  and hands the camera to the car. Exiting reverses this.
- **Collision layers** (Project Settings → Layer Names → 3D Physics): 1 world, 2 player, 3 vehicles,
  4 npc, 5 interactables. The camera only collides with layer 1.
- **Input actions, not keys.** Code asks for `"run"`, not `Shift`. That makes customizable
  controls possible later without touching gameplay code.
- **Placeholder geometry.** `PlaceholderBlock` (`scripts/city/placeholder_block.gd`) is a coloured box
  with matching collision, editable live in the editor, until Blender models replace it.

## Secrets

API keys will live in `backend/.env`, which is git-ignored. Never commit keys.
