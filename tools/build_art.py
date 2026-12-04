# /// script
# requires-python = "==3.13.*"
# dependencies = ["bpy==5.2.*"]
# ///
"""Blender as a library: build the kit, art/dragon_kit.glb and art/dragon_kit.blend.

deno task art      uses Blender 5.2 (the header above)
deno task art:lts  uses Blender 4.5 LTS, for Intel Macs, which Blender 5 dropped
deno task blender  opens art/dragon_kit.blend in the Blender app, to look around

Every piece fills one 1x1 grid cell and is made by a builder function listed in
PIECES (the subway train), PROPS (the passenger), or TILES (the station floor and walls).
The builders all use voxels(), but a builder can make any geometry: swap one out and
the game picks it up by name.

Conventions the game relies on (Blender coordinates, Z up):
  - A cell spans x and y from -0.5 to 0.5. +Y is the direction of travel.
  - Openings must match Kit.OPENINGS in core/kit.gd: the head and tail join the
    body at the back and front, the turn joins the back and the right side.
  - Floors lie with their top at z = 0; everything else stands on z = 0.

Editing by hand in Blender instead:
  The game loads only art/dragon_kit.glb, never the .blend. After editing a .blend in
  Blender, export it yourself with File > Export > glTF 2.0 (.glb/.gltf):
    Format: glTF Binary (.glb)        File: art/dragon_kit.glb
    Include: no Limit to boxes ticked; Cameras and Punctual Lights unticked
    Transform: +Y Up ticked           Mesh: Apply Modifiers ticked
  and keep the object names (head, straight, turn, tail, floor, wall, ...).
  WARNING: deno task art rewrites BOTH art/dragon_kit.blend and art/dragon_kit.glb,
  erasing hand edits. Before editing, File > Save As a copy such as art/my_kit.blend
  (deno task blender art/my_kit.blend reopens it). The tradeoff: from then on the
  kit lives in that file, not in this script, so a change here no longer reaches it
  unless you redo it by hand, and a .blend is hard to review in a diff.
"""

from pathlib import Path

import bpy  # first: importing bpy is what makes bmesh and mathutils available
import bmesh
from mathutils import Matrix

# Paths from this file, not the current directory, so the script works from anywhere.
# Build them with pathlib rather than gluing strings together, as Blender's gotchas advise:
# https://docs.blender.org/api/current/info_gotchas_file_paths_and_encoding.html
ART = Path(__file__).resolve().parent.parent / "art"
GLB = ART / "dragon_kit.glb"
BLEND = ART / "dragon_kit.blend"

VOXELS = 8  # voxels per cell edge: fine enough for windows and headlights

MATERIALS = []  # every material, in order; a face's material_index points into this list
PALETTE = {}  # voxel character -> index in MATERIALS; filled in by make_materials()


def reset_scene():
    """Start from an empty file, so nothing from Blender's default scene (cube, camera,
    light) or an earlier run leaks into the kit."""
    bpy.ops.wm.read_factory_settings(use_empty=True)


# --- Materials ------------------------------------------------------------------


def pbr_material(name, color, metallic=0.0, roughness=0.5, emission=None, strength=1.0):
    """A Principled BSDF using only inputs glTF keeps. Returns its index in MATERIALS.
    Emission above about 1 blooms in the game, because the stage has glow switched on."""
    material = bpy.data.materials.new(name)
    if bpy.app.version < (5, 0):  # 4.x starts without nodes; 5.x always has them and deprecates use_nodes
        material.use_nodes = True
    # Find the node by type, not by its name, which a non-English Blender may translate:
    # https://terminalskills.io/skills/blender-scripting (section 9, Assign materials)
    bsdf = next(node for node in material.node_tree.nodes if node.type == 'BSDF_PRINCIPLED')
    bsdf.inputs["Base Color"].default_value = srgb(color)
    bsdf.inputs["Metallic"].default_value = metallic
    bsdf.inputs["Roughness"].default_value = roughness
    if emission:  # glTF keeps a color up to 1 plus a strength (KHR_materials_emissive_strength)
        bsdf.inputs["Emission Color"].default_value = srgb(emission)
        bsdf.inputs["Emission Strength"].default_value = strength
    material.diffuse_color = srgb(color)  # the viewport's solid color, for the GUI
    MATERIALS.append(material)
    return len(MATERIALS) - 1


def srgb(hex_code):
    """A hex color as Blender wants it: linear RGBA."""
    channels = [int(hex_code.lstrip("#")[i : i + 2], 16) / 255 for i in (0, 2, 4)]
    return tuple(c / 12.92 if c <= 0.04045 else ((c + 0.055) / 1.055) ** 2.4 for c in channels) + (1.0,)


def make_materials():
    """One material per voxel character. Runs after reset_scene(), which would erase them.
    The windows, headlights, tail lights, and the passenger's marker are emissive: glTF keeps
    Emission Color and Strength (KHR_materials_emissive_strength), and the stage's glow
    makes them bloom in the game."""
    PALETTE.update({
        # the train
        "#": pbr_material("Steel", "#c9ced4", metallic=0.7, roughness=0.3),
        "u": pbr_material("Roof", "#7d848c", metallic=0.5, roughness=0.5),
        "r": pbr_material("Line stripe", "#d93b2b", roughness=0.4),
        "g": pbr_material("Window", "#ffd98a", emission="#ffcf73", strength=2.5),
        "e": pbr_material("Headlight", "#fff6d8", emission="#fff1c2", strength=6.0),
        "o": pbr_material("Tail light", "#ff3b2e", emission="#ff2a1a", strength=4.0),
        "k": pbr_material("Undercarriage", "#25272b", roughness=0.8),
        # the passenger
        "p": pbr_material("Coat", "#2a9d8f", roughness=0.7),
        "f": pbr_material("Skin", "#e2b48c", roughness=0.8),
        "m": pbr_material("Stop marker", "#ffd23f", emission="#ffc61a", strength=2.0),
        # the station
        "c": pbr_material("Concrete", "#5a5d63", roughness=0.9),
        "j": pbr_material("Grit", "#4b4e54", roughness=0.95),
        "y": pbr_material("Subway tile", "#e9e4d4", roughness=0.25),
        "b": pbr_material("Line band", "#1f5fae", roughness=0.4),
        # the city streets
        "a": pbr_material("Asphalt dark", "#2a2a2a", roughness=0.95),
        "s": pbr_material("Asphalt light", "#3d3d3d", roughness=0.95),
        "d": pbr_material("Dumpster", "#6b7f4c", metallic=0.4, roughness=0.6),
        "t": pbr_material("Traffic cone orange", "#ff8c00", roughness=0.3),
        "w": pbr_material("Barrier white", "#f0f0f0", roughness=0.4),
    })


# --- Builders: each adds one piece's geometry to a bmesh ------------------------------
# bmesh builds meshes from data alone, with no edit mode or selection involved; Blender
# calls it the best way to create and edit faces:
# https://docs.blender.org/api/current/info_gotchas_meshes.html


def voxels(bm, layers, below_ground=0):
    """Add one cube per palette character. Each layer is a top-down view of the cell,
    from the ground up: the top row is the front (+Y), the bottom row is the back."""
    for z, layer in enumerate(layers):
        for row, line in enumerate(layer.split()):
            for column, char in enumerate(line):
                if char not in PALETTE:
                    continue
                center = (
                    (column + 0.5) / VOXELS - 0.5,
                    0.5 - (row + 0.5) / VOXELS,
                    (z - below_ground + 0.5) / VOXELS,
                )
                cube = bmesh.ops.create_cube(bm, size=1 / VOXELS, matrix=Matrix.Translation(center))
                for face in {f for v in cube["verts"] for f in v.link_faces}:
                    face.material_index = PALETTE[char]


# The train is drawn from a top-down shape: shape(column, row) says what each column of
# voxels is (None for empty), and car_layers() stacks it into layers from the ground up.
# Columns run left to right (-X to +X); row 0 is the front (+Y), row 7 the back.
#   "gang"  the narrow gangway at an opening, so cars read as coupled, not fused
#   "side"  the car's outer wall, where the windows go
#   "core"  the inside of the car
#   "nose"  / "rear"  the closed ends of the locomotive and the last car


def car_layers(shape, char_at=None):
    """Six layers of a subway car from shape. char_at(column, row, z, kind) can override
    a voxel (headlights, windshield); it returns None to keep the default."""
    layers = []
    for z in range(6):
        rows = []
        for row in range(VOXELS):
            line = ""
            for column in range(VOXELS):
                kind = shape(column, row)
                char = default_car_char(kind, z, column, row)
                if char_at and kind:
                    char = char_at(column, row, z, kind) or char
                line += char
            rows.append(line)
        layers.append("\n".join(rows))
    return layers


def default_car_char(kind, z, column, row):
    if kind is None:
        return "."
    if kind == "gang":  # dark rubber bellows between cars, under the roofline
        return "k" if 1 <= z <= 4 else "."
    if z == 0:  # bogies under the car, set in from its sides
        return "k" if kind == "core" else "."
    if z == 2:
        return "r"  # the line's color stripe, all the way round
    if z == 3 and kind == "side":
        return "#" if (column + row) % 3 == 0 else "g"  # window, window, pillar
    if z == 5:
        return "u" if kind == "core" else "."  # the roof, a step in from the sides
    return "#"


def straight_shape(column, row):
    if row in (0, VOXELS - 1):
        return "gang" if 2 <= column <= 5 else None
    if column in (1, 6):
        return "side"
    return "core" if 2 <= column <= 5 else None


def turn_shape(column, row):
    """A quarter ring around the cell's back-right corner, so it opens to the back and to
    the right side (Kit.OPENINGS), the same width as a straight car."""
    distance = ((VOXELS - column - 0.5) ** 2 + (VOXELS - row - 0.5) ** 2) ** 0.5
    if row == VOXELS - 1 or column == VOXELS - 1:  # at an opening: gangway width
        return "gang" if 2 <= distance <= 6 else None
    if distance < 1 or distance > 7:
        return None
    return "side" if distance < 2 or distance > 6 else "core"


def build_head(bm):
    """The locomotive: opens at the back, a nose with headlights and a windshield in front."""
    def shape(column, row):
        if row == 0:
            return "nose" if 1 <= column <= 6 else None
        return straight_shape(column, row)

    def char_at(column, row, z, kind):
        if kind == "nose":
            if z == 2:
                return "e" if column in (1, 6) else "r"
            return "#" if z <= 3 else "."  # the nose is lower than the cab: a sloped front
        if row == 1 and kind == "core" and z in (3, 4):
            return "g"  # the windshield
        return None

    voxels(bm, car_layers(shape, char_at))


def build_straight(bm):
    voxels(bm, car_layers(straight_shape))


def build_turn(bm):
    voxels(bm, car_layers(turn_shape))


def build_tail(bm):
    """The last car: opens at the front, with red tail lights on its closed back."""
    def shape(column, row):
        if row == VOXELS - 1:
            return "rear" if 1 <= column <= 6 else None
        return straight_shape(column, row)

    def char_at(column, row, z, kind):
        if kind == "rear":
            if z == 2:
                return "o" if column in (1, 6) else "r"
            return "#" if 1 <= z <= 4 else "."
        return None

    voxels(bm, car_layers(shape, char_at))


def build_passenger(bm):
    """Someone waiting for the train: a small figure on a glowing stop marker."""
    def figure(column, row, z):
        center = abs(column - 3.5) + abs(row - 3.5)
        if z == 0:  # the marker: a glowing ring on the ground
            ring = ((column - 3.5) ** 2 + (row - 3.5) ** 2) ** 0.5
            return "m" if 2 <= ring <= 3.6 else "."
        if column not in (3, 4) and not (z in (3, 4, 5) and column in (2, 5) and row in (3, 4)):
            return "."
        if row not in (3, 4):
            return "."
        if z in (1, 2):
            return "k"  # legs
        if z in (3, 4, 5):
            return "p"  # coat, with arms at its sides
        if z == 6:
            return "f"  # head
        if z == 7:
            return "k" if center < 2 else "."  # hair
        return "."

    voxels(bm, [
        "\n".join("".join(figure(c, r, z) for c in range(VOXELS)) for r in range(VOXELS))
        for z in range(8)
    ])


def build_floor(bm):
    """Station concrete, with a little grit so a big floor is not perfectly flat."""
    rows = []
    for row in range(VOXELS):
        rows.append("".join("j" if (column * 3 + row * 5) % 11 == 0 else "c"
                            for column in range(VOXELS)))
    voxels(bm, ["\n".join(rows)], below_ground=1)


def build_wall(bm):
    """A station wall: white subway tile with a band of the line's color."""
    def layer(char):
        return "\n".join([char * VOXELS] * VOXELS)

    voxels(bm, [layer("b"), layer("y"), layer("y"), layer("b"), layer("y"), layer("y")])


def build_asphalt(bm):
    """City street asphalt: dark grey with subtle variation."""
    rows = []
    for row in range(VOXELS):
        rows.append("".join("s" if (column * 7 + row * 11) % 13 == 0 else "a"
                            for column in range(VOXELS)))
    voxels(bm, ["\n".join(rows)], below_ground=1)


def build_cone(bm):
    """Traffic cone: orange cone shape on the ground, tall enough to see from camera angle."""
    def cone(column, row, z):
        center_x = abs(column - 3.5)
        center_y = abs(row - 3.5)
        distance = max(center_x, center_y)
        if z == 0:  # base
            return "t" if distance <= 2.5 else "."
        if z >= 1 and z <= 7:  # cone body, tapering up (much taller)
            radius = 2.5 - (z * 0.3)
            return "t" if distance <= radius else "."
        return "."

    voxels(bm, [
        "\n".join("".join(cone(c, r, z) for c in range(VOXELS)) for r in range(VOXELS))
        for z in range(8)
    ])


def build_dumpster(bm):
    """Dumpster: a dark green rectangular box, tall and visible."""
    def dumpster(column, row, z):
        if 1 <= column <= 6 and 2 <= row <= 6:
            if z == 0:  # base
                return "d"
            if 1 <= z <= 5:  # tall sides
                if column in (1, 6) or row in (2, 6):
                    return "d"
                elif z <= 4:  # interior, slightly lighter
                    return "d"
        return "."

    voxels(bm, [
        "\n".join("".join(dumpster(c, r, z) for c in range(VOXELS)) for r in range(VOXELS))
        for z in range(6)
    ])


def build_barrier(bm):
    """Road barrier: white horizontal bar, tall enough to block train."""
    def barrier(column, row, z):
        if 1 <= column <= 6 and 2 <= row <= 5:  # wider obstruction
            if z in (1, 2, 3):  # tall barrier
                return "w"
        return "."

    voxels(bm, [
        "\n".join("".join(barrier(c, r, z) for c in range(VOXELS)) for r in range(VOXELS))
        for z in range(4)
    ])


PIECES = {  # the train kit; the game finds each mesh by these names (core/kit.gd's Kit.Piece)
    "head": build_head,
    "straight": build_straight,
    "turn": build_turn,
    "tail": build_tail,
}
PROPS = {  # things the rules put on the board; the game finds them by name too
    "passenger": build_passenger,
}
TILES = {  # one entry per kind in core/board.gd's TILES; a new kind is one builder and one line
    "floor": build_floor,
    "wall": build_wall,
    "asphalt": build_asphalt,
    "cone": build_cone,
    "dumpster": build_dumpster,
    "barrier": build_barrier,
}


# --- Objects and layout ---------------------------------------------------------


def make_object(scene, name, build, location=(0, 0, 0)):
    """Run a builder on a fresh bmesh and turn the result into a mesh object called name.
    The game uses only the mesh; location just spreads the kit out for model viewers."""
    bm = bmesh.new()
    build(bm)
    mesh = bpy.data.meshes.new(name)
    bm.to_mesh(mesh)
    bm.free()
    # Keep only the materials this object uses, renumbering faces to match.
    used = sorted({p.material_index for p in mesh.polygons})
    mesh.polygons.foreach_set("material_index", [used.index(p.material_index) for p in mesh.polygons])
    for index in used:
        mesh.materials.append(MATERIALS[index])
    # bpy.data creates the object directly; bpy.ops.mesh.primitive_*_add would depend on
    # the active object and selection, which an operator reads from the context:
    # https://docs.blender.org/api/current/info_gotchas_operators.html
    obj = bpy.data.objects.new(name, mesh)
    # Blender quietly changes a name that is too long or already taken, and the game
    # finds pieces by name, so fail loudly instead:
    # https://docs.blender.org/api/current/info_gotchas_internal_data_and_python_objects.html
    if obj.name != name:
        raise ValueError(f"Blender renamed {name!r} to {obj.name!r}; pick a shorter, unique name")
    obj.location = location
    scene.collection.objects.link(obj)


def lay_out_kit(scene):
    """One row per registry, so a GLB viewer shows a tidy catalog instead of every piece
    stacked on the origin. Each mesh is still modeled around its own cell's center."""
    spacing = 1.5
    for row, registry in enumerate([PIECES, PROPS, TILES]):
        for column, (name, build) in enumerate(registry.items()):
            make_object(scene, name, build, location=(column * spacing, -row * spacing, 0))


# --- Export ---------------------------------------------------------------------


def export():
    """Write the .glb the game loads, then the .blend for the Blender app.
    glTF export has no data API, only an operator, so every option that could depend
    on what is selected or active is spelled out. These match the steps in the docstring.
    Enum values such as 'GLB' get single quotes, Blender's own style:
    https://docs.blender.org/api/current/info_best_practice.html"""
    bpy.ops.export_scene.gltf(
        filepath=str(GLB),
        export_format='GLB',
        use_selection=False,
        export_apply=True,
        export_cameras=False,
        export_lights=False,
    )
    # No art/dragon_kit.blend1 backup: the script is the backup, and the next run rewrites this.
    bpy.context.preferences.filepaths.save_version = 0
    bpy.ops.wm.save_as_mainfile(filepath=str(BLEND))


def main():
    reset_scene()
    make_materials()
    lay_out_kit(bpy.context.scene)
    export()
    print(f"Built {GLB.name} and {BLEND.name} with Blender {bpy.app.version_string}")


# Run only as a script, not when another file imports this one for its builders:
# https://docs.python.org/3/library/__main__.html
if __name__ == "__main__":
    main()
