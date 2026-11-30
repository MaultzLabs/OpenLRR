# Portable mission loop

Headless simulation with one Raider and a crystal storage location. Starts at a
briefing gate. Explicit drill and haul commands use a stable four-way shortest
route to a wall face or loose resources. Drilling persists across interrupted
orders. Winning requires storing the target number of individual crystals;
breaking rock, collecting a crystal and merely reaching storage do not advance
the stored total. A completed mission rejects new commands.

`MissionConfig` is the adapter contract: a row-major logical map, the Raider's
start and a reachable storage tile, drill durations in integer ticks, crystal
counts and the objective. Mission configuration must come from level assets and
game rules before claiming a Driller Night run. The test uses an explicitly
synthetic layout and objective. This slice does not implement the original
routing tie breaks, multi-Raider tasks, rubble, visibility, timed animations,
buildings, PTL/NERPs, the renderer, or campaign saves.

Behavior references: `NativeExcavationState.swift` takes a route to an adjacent
walkable wall face before contributing drill progress; the original
`src/openlrr/game/mission/Objective.cpp` evaluates stored crystals for the
crystal resource objective. This is new isolated code, not a direct port of
either complete system.

```sh
cmake -S portable/sim -B build/mission-loop -DCMAKE_BUILD_TYPE=Release
cmake --build build/mission-loop
ctest --test-dir build/mission-loop --output-on-failure
./build/mission-loop/openlrr_mission_loop_test
```
