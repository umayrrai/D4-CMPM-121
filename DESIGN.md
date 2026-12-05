# Design

Fill this in as you go. Your partner, future teammates, and the review bot read
it to learn where your project is headed. Replace each _italic prompt_.

## Target

A night subway train threading through a station, picking up passengers who wait
on glowing stop markers; every passenger adds a car. It should feel cozy and
orderly at first, then tense as the train fills the station. Grid: 20 x 20 (an
18 x 18 floor inside a ring of station wall), one car per passenger, a tick
every 0.12 s.

## Menu choices

Two items from two different groups (see the D4 guide's "The menu" tab).

| Item                    | Group    | Done when (in your words)                                                                                                                                                                                                                                                       |
| ----------------------- | -------- | ------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| Procedural Terrain      | Content  | Seeded generator fills the 20×20 board with tile kinds (asphalt, traffic cones, dumpsters, barriers). Same seed = same map. Tests verify start cell and cell ahead are always clear (walkable), and all free cells are reachable from start.                                        |
| Powerups                | Systems  | At least 3 powerups with Strategy pattern interface. Adding a 4th needs no rules change. Each has tests. Planned: magnet (pick up passengers in radius), slow-down (double tick duration), train-car packer (shrink train without score penalty).                                |

## Words we use

Each word your project uses, what it means, and where it lives in code. A few
are already here from the starter; keep them accurate as you change things.

| Word                        | Meaning                                                                              | In code                                                                   |
| --------------------------- | ------------------------------------------------------------------------------------ | ------------------------------------------------------------------------- |
| cell                        | one square of the grid                                                               | `Vector2i`                                                                |
| session                     | one run at the game, from the first tick until it ends; owns the board and the train | `Session` in `core/session.gd`                                            |
| tick                        | one step of the rules; the train moves one cell                                      | `Session.tick()`, `Dragon.tick()`                                         |
| tile kind                   | what a cell is made of: `asphalt`, `cone`, `dumpster`, `barrier`, `wall`             | `Board.TILES`, `TILES` in `tools/build_art.py`                            |
| piece                       | one model in the kit: head, straight, turn, tail                                     | `Kit.Piece`, `PIECES` in `tools/build_art.py`                             |
| train                       | the thing the player steers; the starter's dragon, renamed in words only             | `Dragon` in `core/dragon.gd`, `Session.dragon`                            |
| locomotive / car / last car | the head, straight (and turn), and tail pieces of the train                          | `build_head`, `build_straight`, `build_turn`, `build_tail`                |
| passenger                   | what the train eats: one waits on a free cell; picking it up scores and adds cars    | `Session.passenger`, `place_passenger()`, `PROPS` in `tools/build_art.py` |
| cars owed                   | cars still to be added after a pickup; each tick pays one by keeping the last car    | `Dragon._growth`, `Dragon.grow()`, `Session.CARS_PER_PASSENGER`           |
| score                       | passengers picked up this run                                                        | `Session.score`                                                           |
| started                     | the run waits for the first arrow key before anything moves                          | `Session.started`, `Session.turn()`                                       |
| derail                      | a crash into a wall or the train's own cars; ends the run                            | `Session.over`, `Session.derailed` signal, `_derail()` in `app/main.gd`   |
| terrain                     | procedurally-generated map with asphalt ground and scattered obstacles               | `Session._generate_terrain()`, seeded RNG in `Session.rng`                |

## Where things live

Rules live in `core/`: `Dragon` moves and grows the train, `Session` owns the
board and the train and decides pickups, scoring, and crashes, `Board` says
which tiles are solid, and `Kit` picks a piece and rotation for each car.
Drawing lives in `app/`: `main.gd` keeps the clock, forwards arrow keys to
`Session.turn()`, and redraws from the session's state after each tick;
`stage.gd` builds the sky and tiles once. Events travel by signal: `Session`
emits `derailed` (and `boarded`), and `main.gd` listens to show the end screen,
so the core never reaches into the screen. Models come only from
`tools/build_art.py`.

## Adding a tile kind

1. Add a row to `TILES` in `core/board.gd` saying what it means to the rules,
   e.g. `"bench": {"solid": true}`.
2. Write a builder in `tools/build_art.py` and add it to its `TILES` dict under
   the same name, then run `deno task art`.
3. Put the kind on the board (for now by editing `Board.bordered`; later from a
   level file), add a test in `tests/board_test.gd`, and run `deno task ci`.
   `app/stage.gd` needs no change: it draws every kind it finds a mesh for.

## Patterns, and what they bought us

- **Command** (`Dragon._turns`): key presses are queued and applied one per
  tick, so two quick presses in one tick still make two turns instead of a
  reversal into the train.
- **Observer** (`Session.derailed`, `Session.boarded`): the core announces
  events and `app/main.gd` decides how they look, so the rules never depend on
  the screen (dependency inversion), and effects can be added without touching
  `core/`.
- **Type Object** (`Board.TILES`, `TILES` in `build_art.py`): a tile kind is
  data, so a new kind is added rather than edited in (open/closed).
- **Flyweight** (`meshes` in `app/main.gd`, MultiMesh in `app/stage.gd`): every
  car of the same piece shares one mesh, however long the train gets.
- **Seeded randomness** (`Session.rng`): tests pass a fixed seed and can predict
  where passengers appear; the game passes a new one each run.

## One idea we carried over

**Separating core rules from the engine adapter (dependency inversion via signals).**

- **The problem:** If a game's rules depend directly on the graphics engine, every rule change ripples through the renderer, and rules become impossible to test without a running engine. A crash anywhere in `app/` can corrupt the core's state or make it impossible to know if the rules are correct.

- **The practice:** Keep all game logic in `core/` as pure GDScript classes that extend `RefCounted` (not `Node`), so they run headless with no Godot engine running. The `app/` layer listens to signals from `core/` (e.g., `Session.derailed`, `Session.boarded`) and decides how they look, so the core never reaches into the screen and UI changes never require rule rewrites.

- **The mechanism:** Godot's signal system replaces TypeScript's callback pattern. In D3 Demos, we passed `render` callbacks into rules; here, `Session` emits signals when events happen (`emit_signal("boarded", passenger_count)`, `emit_signal("derailed")`), and `app/main.gd` connects and responds (`session.derailed.connect(_on_derail)`). This is cleaner for GDScript: signals are built in, and connections are declarative. The tradeoff: signals are dynamically typed (the signal name is a string), so a typo crashes at runtime; we defend with tests. Godot's `export_presets.cfg` lets us export headless (no screen), so `deno task test` runs `core/` in a subprocess without a window.

## Sources we relied on

Claims about how Godot or Blender behaves, checked against the documentation for
the versions we run (Godot 4.7, Blender 5.2). Add a row when a decision depends
on one.

| Claim                                                                                                                                                                                                              | Source (link)                                                                                                                                                                                                                                                 | How we checked it                                                                                                                                                                                                                                                                                     |
| ------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------ | ------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- | ----------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| Blender's glTF exporter exports the Principled BSDF's emission, and uses `KHR_materials_emissive_strength` when it is brighter than 1.0, so our windows, headlights, tail lights, and stop markers keep their glow | [Blender 5.2 manual, glTF 2.0 > Exported Materials > Emissive](https://docs.blender.org/manual/en/5.2/addons/import_export/scene_gltf2.html#emissive): "If any component of emissiveFactor is > 1.0, KHR_materials_emissive_strength extension will be used." | Set `emission=` in `pbr_material` in `tools/build_art.py`, ran `deno task art`, and saw the windows bloom in `deno task kit` and in play; a throwaway Godot script printed each imported material's emission color and energy (Window `#ffcf73` x2.5, Headlight `#fff1c2` x6.0), matching what we set |
