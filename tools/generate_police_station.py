#!/usr/bin/env python3
"""Generates scenes/police_department/police_station.tscn (Miami Metro PD).

The station is built from PlaceholderBlocks (coloured boxes with collision) until
real Blender models exist. Writing ~200 boxes by hand in the editor is slow and
error-prone, so the layout lives here as code: edit, re-run, reopen in Godot.

    python3 tools/generate_police_station.py

Coordinates are metres, local to the station. The front door faces north (-Z),
toward the parking lot. Floor plan (46 x 30 m):

    z -15 +-----------+-----------+-----------+   north (entrance in lobby)
          | Forensics |   Lobby   | Lieutenant|
    z  -6 +----D------+--  ----  -+------D----+
          |            Bullpen (12 desks)     |
    z   6 +---D----+--D---+--D--+-------D-----+
          | Office |Interr.|Obs.|  Evidence   |
    z  15 +--------+-------+----+-------------+
        x -23    -10    -2    4              23
"""

from pathlib import Path

OUT = Path(__file__).resolve().parent.parent / "scenes/police_department/police_station.tscn"

FLOOR_Y = 0.02          # top of the floor (land is at 0)
CEILING_Y = 4.0
DOOR_HEIGHT = 2.4
DOOR_WIDTH = 1.6
EXTERIOR_HEIGHT = 14.0
PROP_VIEW = 70.0        # interior props are hidden beyond this distance

WALL = (0.86, 0.85, 0.8)
EXTERIOR = (0.93, 0.92, 0.88)
TRIM_BLUE = (0.12, 0.25, 0.5)
WINDOW = (0.12, 0.2, 0.28)
WOOD = (0.42, 0.29, 0.19)
DARK_WOOD = (0.28, 0.19, 0.13)
METAL = (0.5, 0.52, 0.55)
SCREEN = (0.35, 0.65, 0.95)
CHAIR = (0.12, 0.12, 0.14)
LIGHT_PANEL = (0.95, 0.95, 0.9)

nodes = []      # (header, properties) in scene order
counters = {}   # name -> count, keeps node names unique
sub_resources = []


def unique(name):
    counters[name] = counters.get(name, 0) + 1
    return name if counters[name] == 1 else f"{name}{counters[name]}"


def fmt(v):
    return f"{v:.4g}"


def vec3(v):
    return "Vector3(" + ", ".join(fmt(c) for c in v) + ")"


def color(c):
    a = c[3] if len(c) > 3 else 1.0
    return f"Color({fmt(c[0])}, {fmt(c[1])}, {fmt(c[2])}, {fmt(a)})"


def transform(pos, flip=False):
    s = -1 if flip else 1
    return f"Transform3D({s}, 0, 0, 0, 1, 0, 0, 0, {s}, {fmt(pos[0])}, {fmt(pos[1])}, {fmt(pos[2])})"


def group(name, parent="."):
    nodes.append((f'[node name="{name}" type="Node3D" parent="{parent}"]', {}))


def block(parent, name, pos, size, col, collide=True, emissive=False, view=0.0):
    """A box resting on `pos` (bottom centre)."""
    props = {
        "transform": transform(pos),
        "script": 'ExtResource("2_block")',
        "size": vec3(size),
        "color": color(col),
    }
    if not collide:
        props["collide"] = "false"
    if emissive:
        props["emissive"] = "true"
    if view:
        props["view_distance"] = fmt(view)
    nodes.append((f'[node name="{unique(name)}" type="StaticBody3D" parent="{parent}"]', props))


def prop(name, pos, size, col, collide=True, emissive=False):
    block("Furniture", name, (pos[0], FLOOR_Y + pos[1], pos[2]), size, col, collide, emissive, PROP_VIEW)


def wall_x(z, x0, x1, gaps=(), height=CEILING_Y, thickness=0.2, col=WALL, parent="Structure", gap_height=DOOR_HEIGHT):
    """Wall running along X at `z`, with door gaps given as (centre, width)."""
    cur = x0
    for centre, width in sorted(gaps):
        g0, g1 = centre - width / 2, centre + width / 2
        if g0 > cur:
            block(parent, "Wall", ((cur + g0) / 2, 0, z), (g0 - cur, height, thickness), col)
        block(parent, "Lintel", (centre, gap_height, z), (width, height - gap_height, thickness), col)
        cur = g1
    if x1 > cur:
        block(parent, "Wall", ((cur + x1) / 2, 0, z), (x1 - cur, height, thickness), col)


def wall_z(x, z0, z1, gaps=(), height=CEILING_Y, thickness=0.2, col=WALL, parent="Structure"):
    """Wall running along Z at `x`, with door gaps given as (centre, width)."""
    cur = z0
    for centre, width in sorted(gaps):
        g0, g1 = centre - width / 2, centre + width / 2
        if g0 > cur:
            block(parent, "Wall", (x, 0, (cur + g0) / 2), (thickness, height, g0 - cur), col)
        block(parent, "Lintel", (x, DOOR_HEIGHT, centre), (thickness, height - DOOR_HEIGHT, width), col)
        cur = g1
    if z1 > cur:
        block(parent, "Wall", (x, 0, (cur + z1) / 2), (thickness, height, z1 - cur), col)


def room(name, x0, x1, z0, z1, floor_col, light_energy=1.0, light_col=(1.0, 0.97, 0.9), lights=None):
    """Floor, ceiling, ceiling light panels and OmniLights for one room.

    Each room gets its own floor/ceiling mesh: the Mobile renderer lights a mesh
    with at most 8 lights, so one big floor would drop some room lights.
    """
    cx, cz = (x0 + x1) / 2, (z0 + z1) / 2
    w, d = x1 - x0, z1 - z0
    block("Structure", name + "Floor", (cx, FLOOR_Y - 0.1, cz), (w, 0.1, d), floor_col)
    block("Structure", name + "Ceiling", (cx, CEILING_Y, cz), (w, 0.2, d), (0.88, 0.88, 0.86))
    for lx, lz in lights or [(cx, cz)]:
        block("Structure", name + "LightPanel", (lx, CEILING_Y - 0.04, lz), (1.2, 0.04, 0.6), LIGHT_PANEL,
              collide=False, emissive=True, view=PROP_VIEW)
        nodes.append((f'[node name="{unique(name + "Light")}" type="OmniLight3D" parent="Lights"]', {
            "transform": transform((lx, CEILING_Y - 0.4, lz)),
            "light_color": color(light_col),
            "light_energy": fmt(light_energy),
            "omni_range": fmt(max(w, d) * 0.75 if lights is None else 9.0),
            "distance_fade_enabled": "true",
            "distance_fade_begin": "60.0",
            "distance_fade_length": "15.0",
        }))


def desk(x, z, chair_dz, col=WOOD, monitor=True):
    """Desk centred at (x, z); the chair sits on the `chair_dz` side, monitor faces it."""
    prop("Desk", (x, 0, z), (1.8, 0.76, 0.9), col)
    if monitor:
        back = z - 0.3 if chair_dz > 0 else z + 0.3
        prop("Monitor", (x, 0.76, back), (0.6, 0.42, 0.06), SCREEN, collide=False, emissive=True)
        prop("Keyboard", (x, 0.76, z + (0.1 if chair_dz > 0 else -0.1)), (0.45, 0.02, 0.15), CHAIR, collide=False)
    prop("Chair", (x, 0, z + chair_dz), (0.55, 0.5, 0.55), CHAIR)


def npc(name, pos, shirt, lines, seated=False):
    props = {
        "transform": transform((pos[0], FLOOR_Y, pos[1])),
        "display_name": f'"{name}"',
        "shirt_color": color(shirt),
        "lines": "Array[String](["+ ", ".join('"' + l.replace('"', '\\"') + '"' for l in lines) + "])",
    }
    if seated:
        props["seated"] = "true"
    node_name = unique("".join(ch for ch in name.split(" ")[-1] if ch.isalnum()))
    nodes.append((f'[node name="{node_name}" parent="NPCs" instance=ExtResource("4_npc")]', props))
    return node_name


def interactable(name, pos, size, prompt, message=""):
    shape_id = f"Box_{name}"
    sub_resources.append(f'[sub_resource type="BoxShape3D" id="{shape_id}"]\nsize = {vec3(size)}\n')
    props = {"transform": transform(pos), "script": 'ExtResource("3_interact")', "prompt": f'"{prompt}"'}
    if message:
        props["message"] = f'"{message}"'
    nodes.append((f'[node name="{name}" type="Area3D" parent="Interactables"]', props))
    nodes.append((f'[node name="Shape" type="CollisionShape3D" parent="Interactables/{name}"]',
                  {"shape": f'SubResource("{shape_id}")'}))


def label(parent, name, text, pos, font_size, col, flip=True, pixel=0.01):
    nodes.append((f'[node name="{name}" type="Label3D" parent="{parent}"]', {
        "transform": transform(pos, flip),
        "pixel_size": fmt(pixel),
        "modulate": color(col),
        "text": f'"{text}"',
        "font_size": str(font_size),
        "outline_size": "0",
    }))


# --- Scene ------------------------------------------------------------------------

for g in ("Structure", "Exterior", "Furniture", "Lights", "NPCs", "Interactables"):
    group(g)

# Exterior shell: 0.4 m thick walls whose outer faces sit on the footprint edge.
wall_x(-14.8, -23, 23, gaps=[(0, 4.0)], height=EXTERIOR_HEIGHT, thickness=0.4, col=EXTERIOR, parent="Exterior", gap_height=3.0)
wall_x(14.8, -23, 23, height=EXTERIOR_HEIGHT, thickness=0.4, col=EXTERIOR, parent="Exterior")
wall_z(-22.8, -14.6, 14.6, height=EXTERIOR_HEIGHT, thickness=0.4, col=EXTERIOR, parent="Exterior")
wall_z(22.8, -14.6, 14.6, height=EXTERIOR_HEIGHT, thickness=0.4, col=EXTERIOR, parent="Exterior")
block("Exterior", "Roof", (0, EXTERIOR_HEIGHT - 0.3, 0), (46, 0.3, 30), (0.6, 0.6, 0.6))

# Blue cornice and dark window bands, just outside the walls (no collision needed).
for y, h, col in [(12.0, 1.2, TRIM_BLUE), (9.4, 1.8, WINDOW), (5.4, 1.8, WINDOW)]:
    block("Exterior", "Band", (0, y, -15.05), (46.2, h, 0.1), col, collide=False)
    block("Exterior", "Band", (0, y, 15.05), (46.2, h, 0.1), col, collide=False)
    block("Exterior", "Band", (-23.05, y, 0), (0.1, h, 30.2), col, collide=False)
    block("Exterior", "Band", (23.05, y, 0), (0.1, h, 30.2), col, collide=False)
for x0, x1 in [(-22, -3.5), (3.5, 22)]:
    block("Exterior", "Window", ((x0 + x1) / 2, 1.1, -15.05), (x1 - x0, 1.6, 0.1), WINDOW, collide=False)
block("Exterior", "Window", (0, 1.1, 15.05), (44, 1.6, 0.1), WINDOW, collide=False)
block("Exterior", "Window", (-23.05, 1.1, 0), (0.1, 1.6, 28), WINDOW, collide=False)
block("Exterior", "Window", (23.05, 1.1, 0), (0.1, 1.6, 28), WINDOW, collide=False)

# Entrance: canopy on two posts, glass above the doorway, walkway to the parking lot.
block("Exterior", "Canopy", (0, 3.2, -17.0), (10, 0.4, 4), TRIM_BLUE)
block("Exterior", "CanopyPost", (-4.6, 0, -18.7), (0.3, 3.2, 0.3), METAL)
block("Exterior", "CanopyPost", (4.6, 0, -18.7), (0.3, 3.2, 0.3), METAL)
block("Exterior", "Walkway", (0, -0.06, -20.0), (46, 0.1, 10), (0.72, 0.71, 0.68))
block("Exterior", "FlagPole", (20, 0, -20), (0.2, 14, 0.2), (0.85, 0.85, 0.85))
block("Exterior", "Flag", (20.9, 12, -20), (1.6, 1.0, 0.05), (0.15, 0.25, 0.6), collide=False)
label("Exterior", "Sign", "MIAMI METRO POLICE DEPARTMENT", (0, 7.6, -15.15), 160, (0.1, 0.2, 0.45), pixel=0.012)
label("Exterior", "CanopySign", "MIAMI METRO PD", (0, 3.25, -19.05), 48, (1, 1, 1))

# Interior walls (doors are DOOR_WIDTH gaps; the lobby opens into the bullpen).
wall_x(-6, -22.6, 22.6, gaps=[(-15, DOOR_WIDTH), (0, 4.0), (15, DOOR_WIDTH)])
wall_x(6, -22.6, 22.6, gaps=[(-16.5, DOOR_WIDTH), (-6, DOOR_WIDTH), (1, DOOR_WIDTH), (13.5, DOOR_WIDTH)])
wall_z(-8, -14.6, -6.1)
wall_z(8, -14.6, -6.1)
wall_z(-10, 6.1, 14.6)
wall_z(4, 6.1, 14.6)
# Interrogation / observation wall with the one-way mirror (glass from 1.0 to 2.4 m).
wall_z(-2, 6.1, 8.5)
wall_z(-2, 12.5, 14.6)
block("Structure", "MirrorBase", (-2, 0, 10.5), (0.2, 1.0, 4.0), WALL)
block("Structure", "MirrorTop", (-2, 2.4, 10.5), (0.2, CEILING_Y - 2.4, 4.0), WALL)
block("Structure", "OneWayMirror", (-2, 1.0, 10.5), (0.06, 1.4, 4.0), (0.15, 0.18, 0.2, 0.55))

# Indoors the sky's ambient light would tint every room; this zone swaps it for a
# neutral indoor colour while the camera is inside.
nodes.append(('[node name="InteriorZone" type="Node3D" parent="Lights"]', {
    "transform": transform((0, CEILING_Y / 2, 0)),
    "script": 'ExtResource("5_zone")',
    "size": vec3((45.6, CEILING_Y, 29.6)),
}))

# Rooms: floors, ceilings, lights.
room("Lab", -22.6, -8, -14.6, -6, (0.85, 0.87, 0.88))
room("Lobby", -8, 8, -14.6, -6, (0.78, 0.76, 0.7))
room("Lieutenant", 8, 22.6, -14.6, -6, (0.45, 0.36, 0.3))
room("Bullpen", -22.6, 22.6, -6, 6, (0.32, 0.36, 0.42), lights=[(-14, 0), (0, 0), (14, 0)])
room("Office", -22.6, -10, 6, 14.6, (0.45, 0.36, 0.3))
room("Interrogation", -10, -2, 6, 14.6, (0.42, 0.42, 0.42), light_energy=0.7, light_col=(1.0, 0.88, 0.7))
room("Observation", -2, 4, 6, 14.6, (0.3, 0.3, 0.32), light_energy=0.35)
room("Evidence", 4, 22.6, 6, 14.6, (0.5, 0.5, 0.5), lights=[(9, 10.5), (18, 10.5)])

# Forensics lab
prop("LabBench", (-15.5, 0, -12.6), (7, 0.95, 1.2), (0.85, 0.87, 0.9))
prop("LabBench", (-15.5, 0, -9.0), (7, 0.95, 1.2), (0.85, 0.87, 0.9))
prop("Microscope", (-17.5, 0.95, -12.6), (0.3, 0.45, 0.3), CHAIR, collide=False)
prop("Microscope", (-13.5, 0.95, -9.0), (0.3, 0.45, 0.3), CHAIR, collide=False)
prop("LabScreen", (-15.0, 0.95, -12.9), (0.7, 0.45, 0.06), SCREEN, collide=False, emissive=True)
prop("SampleFridge", (-22.0, 0, -13.0), (0.9, 2.0, 1.0), (0.95, 0.95, 0.97))
prop("Cabinet", (-22.2, 0, -8.5), (0.7, 1.4, 2.0), METAL)

# Lobby
prop("Reception", (4.6, 0, -10.5), (0.8, 1.1, 4.0), WOOD)
prop("ReceptionTop", (4.6, 1.1, -10.5), (1.0, 0.05, 4.2), (0.8, 0.78, 0.72))
prop("Bench", (-7.3, 0, -11.0), (0.6, 0.45, 3.0), DARK_WOOD)
prop("Plant", (-7.2, 0, -14.0), (0.6, 1.4, 0.6), (0.2, 0.45, 0.2))
prop("Plant", (7.2, 0, -14.0), (0.6, 1.4, 0.6), (0.2, 0.45, 0.2))
prop("FloorSeal", (0, 0, -10.5), (3.0, 0.01, 3.0), TRIM_BLUE, collide=False)
label("Structure", "HomicideSign", "HOMICIDE DIVISION", (0, 3.3, -6.15), 64, TRIM_BLUE)

# Lieutenant's office
prop("Desk", (16.5, 0, -11.0), (2.4, 0.78, 1.1), DARK_WOOD)
prop("Monitor", (16.0, 0.78, -11.3), (0.6, 0.42, 0.06), SCREEN, collide=False, emissive=True)
prop("Chair", (16.5, 0, -12.4), (0.6, 0.55, 0.6), CHAIR)
prop("Chair", (15.7, 0, -9.4), (0.55, 0.5, 0.55), CHAIR)
prop("Chair", (17.3, 0, -9.4), (0.55, 0.5, 0.55), CHAIR)
prop("Bookshelf", (22.2, 0, -10.5), (0.6, 2.2, 3.0), DARK_WOOD)
label("Structure", "LieutenantDoorSign", "LIEUTENANT", (15, 2.75, -5.85), 40, (0.15, 0.15, 0.15), flip=False)

# Bullpen: two rows of six desks around a central aisle.
for x in (-17, -11, -5, 5, 11, 17):
    desk(x, -3.0, 0.9)
    desk(x, 3.0, -0.9)
prop("CoffeeCounter", (22.2, 0, 0), (0.7, 0.95, 2.0), WOOD)
prop("CoffeeMachine", (22.2, 0.95, -0.4), (0.4, 0.5, 0.4), CHAIR)
prop("WaterCooler", (-22.2, 0, 0), (0.4, 1.2, 0.4), (0.7, 0.85, 0.95))
prop("FilingCabinet", (-22.25, 0, -4.2), (0.6, 1.3, 0.9), METAL)
prop("FilingCabinet", (-22.25, 0, 4.2), (0.6, 1.3, 0.9), METAL)

# Detective's office (your office)
prop("Desk", (-16.5, 0, 11.8), (2.0, 0.78, 1.0), DARK_WOOD)
prop("Monitor", (-16.5, 0.78, 12.1), (0.62, 0.44, 0.06), SCREEN, collide=False, emissive=True)
prop("Keyboard", (-16.5, 0.78, 11.6), (0.45, 0.02, 0.15), CHAIR, collide=False)
prop("DeskLamp", (-15.8, 0.78, 12.0), (0.15, 0.4, 0.15), (0.9, 0.85, 0.6), collide=False, emissive=True)
prop("Chair", (-16.5, 0, 10.7), (0.6, 0.55, 0.6), CHAIR)
prop("EvidenceBoard", (-22.55, 0.9, 10.5), (0.06, 1.5, 2.8), (0.62, 0.47, 0.3))
for i, (dz, dy, col) in enumerate([(-0.9, 0.3, (0.95, 0.95, 0.9)), (-0.2, 0.8, (0.9, 0.9, 0.7)),
                                    (0.6, 0.4, (0.95, 0.95, 0.9)), (1.0, 0.9, (0.85, 0.3, 0.3))]):
    prop("Note", (-22.5, 0.9 + dy, 10.5 + dz), (0.02, 0.35, 0.28), col, collide=False)
prop("FilingCabinet", (-10.8, 0, 14.0), (0.9, 1.3, 0.6), METAL)
prop("Plant", (-22.0, 0, 14.0), (0.6, 1.2, 0.6), (0.2, 0.45, 0.2))
label("Structure", "OfficeDoorSign", "DETECTIVE", (-16.5, 2.75, 5.85), 40, (0.15, 0.15, 0.15))

# Interrogation and observation
prop("InterrogationTable", (-6, 0, 10.5), (1.6, 0.75, 0.9), METAL)
prop("Chair", (-6, 0, 9.4), (0.5, 0.5, 0.5), CHAIR)
prop("Chair", (-6, 0, 11.6), (0.5, 0.5, 0.5), CHAIR)
prop("HangingLamp", (-6, 3.3, 10.5), (0.5, 0.2, 0.5), (1.0, 0.9, 0.7), collide=False, emissive=True)
prop("RecordingDesk", (-1.4, 0, 10.5), (0.8, 0.8, 3.0), DARK_WOOD)
prop("Recorder", (-1.4, 0.8, 10.0), (0.4, 0.15, 0.3), CHAIR, collide=False)
prop("Chair", (-0.4, 0, 10.5), (0.5, 0.5, 0.5), CHAIR)
label("Structure", "InterrogationDoorSign", "INTERROGATION", (-6, 2.75, 5.85), 40, (0.15, 0.15, 0.15))

# Evidence room
for x in (8, 11, 18, 21):
    prop("Shelf", (x, 0, 11.6), (0.6, 2.2, 5.0), METAL)
prop("IntakeCounter", (15.5, 0, 8.4), (3.0, 1.05, 0.7), WOOD)
prop("EvidenceBox", (14.8, 1.05, 8.4), (0.4, 0.3, 0.3), (0.75, 0.6, 0.4), collide=False)
label("Structure", "EvidenceDoorSign", "EVIDENCE", (13.5, 2.75, 5.85), 40, (0.15, 0.15, 0.15))

# People (original placeholder characters; real models and AI dialogue come later).
npc("Sgt. Tommy Ruiz", (6.0, -10.5), (0.12, 0.18, 0.35),
    ["Welcome to Miami Metro. Homicide is straight through, past the bullpen.",
     "Your office is in the back, on the left. Don't get lost."])
npc("Lt. Elena Vargas", (16.5, -12.9), (0.45, 0.12, 0.15),
    ["Detective. There's a body at the marina. The case file is on your computer.",
     "Don't keep me waiting."])
npc("Ray Castillo", (-13.0, -10.8), (0.9, 0.55, 0.2),
    ["Blood doesn't lie, Detective. People do.",
     "Bring me samples from a scene and I'll tell you what happened."])
npc("Det. Angela Brooks", (-11.0, -2.1), (0.3, 0.45, 0.35),
    ["Heard you caught the marina case. Rough way to start the week.",
     "The marina guys don't talk to cops. Buy them a coffee first."], seated=True)
npc("Det. Mike Santos", (11.0, 2.1), (0.55, 0.5, 0.4),
    ["If you're looking for the good coffee, there isn't any.",
     "Paperwork, paperwork, paperwork."], seated=True)
npc("Officer Dana Kim", (21.0, 1.6), (0.12, 0.18, 0.35),
    ["Patrol's been busy on I-95 tonight. Somebody keeps cutting through traffic.",
     "Need a cruiser? Ask the lieutenant. Nicely."])
npc("Officer Gus Mendez", (15.5, 9.4), (0.12, 0.18, 0.35),
    ["Evidence room. Sign everything in, sign everything out.",
     "Nothing logged for your case yet."])

# Things to use with E. The station script wires these up.
interactable("CaseComputer", (-16.5, FLOOR_Y + 0.6, 11.7), (1.4, 1.0, 1.0), "Use case computer")
interactable("EvidenceBoard", (-22.1, FLOOR_Y + 0.9, 10.5), (0.8, 1.6, 2.8), "Look at evidence board")
interactable("EvidenceIntake", (15.5, FLOOR_Y + 0.5, 8.0), (3.0, 1.0, 0.8), "Check evidence log")
interactable("InterrogationTable", (-6, FLOOR_Y + 0.5, 10.5), (1.8, 1.0, 1.4), "Interrogation table",
             "Nobody to question yet. Suspects you bring in will sit here.")
interactable("OneWayMirror", (-1.2, FLOOR_Y + 1.5, 10.5), (0.8, 1.2, 3.6), "Look through the mirror",
             "From this side the mirror is a window. The interrogation room is empty.")
interactable("CoffeeMachine", (21.8, FLOOR_Y + 1.0, -0.4), (0.8, 1.0, 0.8), "Get coffee",
             "You pour a cup. It tastes like it was brewed during the last administration.")
interactable("WaterCooler", (-21.8, FLOOR_Y + 0.8, 0), (0.8, 1.2, 0.8), "Drink water", "Ice cold. Small mercies.")

# Where the detective starts each day: in the office, facing the desk.
nodes.append(('[node name="PlayerSpawn" type="Marker3D" parent="." groups=["player_spawn"]]',
              {"transform": transform((-16.5, FLOOR_Y + 0.6, 9.9), flip=True)}))

# --- Write ------------------------------------------------------------------------

ext = [
    '[ext_resource type="Script" path="res://scripts/police_department/police_station.gd" id="1_station"]',
    '[ext_resource type="Script" path="res://scripts/city/placeholder_block.gd" id="2_block"]',
    '[ext_resource type="Script" path="res://scripts/interaction/interactable.gd" id="3_interact"]',
    '[ext_resource type="PackedScene" path="res://scenes/npc/npc_placeholder.tscn" id="4_npc"]',
    '[ext_resource type="Script" path="res://scripts/environment/interior_zone.gd" id="5_zone"]',
]
out = [f"[gd_scene load_steps={len(ext) + len(sub_resources) + 1} format=3]", ""]
out += ext + [""]
out += sub_resources
out += ['[node name="PoliceStation" type="Node3D"]', 'script = ExtResource("1_station")', ""]
for header, props in nodes:
    out.append(header)
    out += [f"{k} = {v}" for k, v in props.items()]
    out.append("")
OUT.parent.mkdir(parents=True, exist_ok=True)
OUT.write_text("\n".join(out))
print(f"Wrote {OUT} ({len(nodes)} nodes)")
