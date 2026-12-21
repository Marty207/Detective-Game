# Development Checklist

## Phase 1 — Foundation ✅
- [x] Initialize the Godot project (Godot 4.8, Mobile renderer)
- [x] Configure Git, `.gitignore`, `.gitattributes`
- [x] Create folder structure
- [x] Configure input actions (move, run, jump, interact, vehicle, notebook, map, pause, debug)
- [x] Named physics collision layers
- [x] Basic 3D test environment (road, sidewalks, pastel placeholder buildings, palms, ramp, jump boxes, pillars, corridor)
- [x] Third-person character: walk, run, jump, camera-relative movement, turning
- [x] Orbit camera with mouse look, pitch limits and wall collision (SpringArm3D)
- [x] Debug overlay (FPS, draw calls, memory, speed) — F3
- [x] Automated movement test (`tests/test_player_movement.gd`)
- [ ] Push to GitHub (needs a repository from you)

## Phase 2 — Driving
- [ ] Basic vehicle (VehicleBody3D placeholder)
- [ ] Driving physics: acceleration, braking, steering, reverse
- [ ] Enter / exit vehicle (F)
- [ ] Driving camera
- [ ] Small test road network

## Phase 3 — City
- [ ] Small Miami-inspired neighbourhood
- [ ] Roads and sidewalks
- [ ] Intersections and traffic lights
- [ ] Short highway
- [ ] Civilian traffic
- [ ] Pedestrians

## Phase 4 — Police department
- [ ] Basic police station
- [ ] Detective's office
- [ ] Case computer
- [ ] Interrogation room
- [ ] Parking lot

## Phase 5 — Investigations
- [ ] One complete hand-authored case
- [ ] Suspect profiles
- [ ] Evidence management
- [ ] Suspect selection + map markers
- [ ] Travel to suspects / transportation
- [ ] Scripted questioning and arrests
- [ ] Case evaluation and wrongful-arrest consequences

## Phase 6 — Artificial intelligence
- [ ] FastAPI backend
- [ ] OpenAI + DeepSeek integration
- [ ] AI-generated investigations with fixed ground truth
- [ ] AI suspect conversations
- [ ] NPC memories
- [ ] Case consistency validation
- [ ] API usage limits and error handling

## Phase 7 — Expansion
- [ ] Expand city, more cases, animations, audio, driving polish
- [ ] Day / night cycle, weather
- [ ] Performance optimization
- [ ] Save / load

## Known limitations (Phase 1)
- Player is a capsule placeholder; no animations yet.
- No stair stepping: the character can walk up ramps and jump onto boxes up to ~0.9 m, but not climb steps.
- Esc only releases the mouse; a real pause menu comes with the UI work.
