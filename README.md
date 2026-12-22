# AI Detective

A single-player, third-person 3D detective game set in a fictional Miami-inspired city.
Investigate AI-generated cases, interview suspects, collect evidence and make arrests
with real consequences.

**Current status:** Phase 4 (Police department) complete. See [`docs/DEVELOPMENT_CHECKLIST.md`](docs/DEVELOPMENT_CHECKLIST.md).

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
| E | Use / talk to what's in front of you (prompt appears at the bottom) |
| F | Get in the nearest car (within ~3.5 m) / get out |
| Esc | Release the mouse cursor (click the game to recapture) |
| M | Open / close the city map |
| F3 | Toggle debug overlay (FPS, memory, speed) |

**While driving:** W accelerate, S brake then reverse, A / D steer, Space handbrake.

`Tab` (notebook) is defined in the Input Map but does nothing yet.

The main scene is **Bay Harbor** (`scenes/city/bay_harbor.tscn`), a Dexter-inspired Miami city.
You start in your office at **Miami Metro PD**. Press E at the desk to open the case computer and pick a
case; your car is parked out front. The older test levels
(`test_driving_area.tscn`, `test_environment.tscn`) are still there for quick experiments.

### Running the automated tests

```bash
godot --headless -s tests/test_player_movement.gd
godot --headless -s tests/test_driving.gd
godot --headless -s tests/test_city.gd
godot --headless -s tests/test_police_station.gd
```

New `class_name` scripts need one `godot --headless --editor --quit` before the tests can find them.

Exit code `0` means all checks passed.

## Project structure

```
scenes/        Godot scenes (.tscn) — what things are made of
  player/      Detective character
  city/        Test environment, future city districts; city/props for reusable pieces
  ui/          HUD, menus, debug overlay
  vehicles/    Detective car
  police_department/   Miami Metro PD station (generated, see tools/)
  npc/         Placeholder people
scripts/       GDScript — how things behave
  core/ player/ city/ ui/ vehicles/ traffic/ npc/ interaction/ investigations/ environment/
  police_department/   dialogue/ save_system/ pedestrians/ (later phases)
tools/         Python helpers that generate scenes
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
- **The city is generated from data.** `data/city/bay_harbor.json` describes the land, districts,
  roads (I-95, A1A, causeways…) and landmarks in map pixels. `city_builder.gd` turns that into roads,
  sidewalks, bridges, buildings and palms when the scene starts (~1.3 s). Change the JSON, not the code,
  to reshape the city.
- **I-95 expressway loop.** A 5.5 km, 10-lane elevated ring around the city (concrete columns, centre
  barrier, light poles), built for high-speed driving and weaving through traffic. Twelve on/off ramps at
  six interchanges connect it to the boulevards, with green exit signs. Streets pass underneath it.
- **Everything connects.** After generating streets the builder groups roads that physically join
  (same height, overlapping surfaces) and removes any street that can't be reached, so every district
  is drivable from every other. `tests/test_city.gd` checks this.
- **Highway traffic** (`scripts/traffic/highway_traffic.gd`). ~650 cars are simulated as plain numbers
  (lane, distance, speed); only the ~70 nearest the player get a real body you can see and hit. Cars keep
  a safe gap, brake for the player, and change lanes to pass slower traffic.
- **City performance (8 GB MacBook Air).** Geometry is merged per 400 m tile, buildings and palms are
  `MultiMesh` (thousands of copies in one draw call), and palms fade out past 450 m. Result: ~60 draw
  calls and ~118 MB at 60 FPS, including highway traffic.
- **Triangle winding.** Godot lights only the front of a triangle correctly; `MeshBucket.add_triangle`
  winds every triangle to match its normal, otherwise some roads render black.
- **Colours are sRGB.** Vertex and instance colours are marked as sRGB (`vertex_color_is_srgb`, and a
  `pow(…, 2.2)` in the building shader); otherwise Godot treats them as linear light and they look
  washed out.
- **Car damage** (`car_damage.gd`). On a hard hit, vertices of the car mesh near the impact are pushed
  inward with a smooth falloff and normals are recomputed. Meshes are subdivided so they have vertices to
  bend. Traffic cars you hit get their own dented copy.
- **Police station is generated.** `tools/generate_police_station.py` writes the station scene from a floor
  plan in code (~180 placeholder boxes, 11 lights, 7 NPCs). Edit the script and re-run it instead of moving
  boxes by hand. The city builder instances the scene at the `police_department` landmark.
- **Interaction.** Anything usable is an `Interactable` (Area3D on layer 5). The player's sphere finds the
  closest one in front of the camera, the HUD shows "E  prompt", and E emits `interacted`. Scripts
  (`police_station.gd`) connect to that signal.
- **Indoor lighting.** `InteriorZone` swaps the sky's blue ambient light for neutral indoor light while the
  camera is inside a building; otherwise floors look blue.
- **Case data.** Each case is a JSON file in `data/cases/`; `CaseDatabase` loads them. The `GameState`
  autoload (always loaded, reachable from any script) remembers the active case.
- **Placeholder geometry.** `PlaceholderBlock` (`scripts/city/placeholder_block.gd`) is a coloured box
  with matching collision, editable live in the editor, until Blender models replace it.

## Secrets

API keys will live in `backend/.env`, which is git-ignored. Never commit keys.
