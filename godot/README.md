# Apex Garage — Godot 4 port

A Godot 4 (GDScript) version of the web game in `car-customizer/`. Phase 1 covers the core game:

- all 32 catalogue cars, with the same physics as the web version (bicycle model, tyre curves, gearbox,
  turbo lag, ABS / TCS / ESP, five drive modes, automatic / semi-automatic / manual gearbox)
- the **Midnight Expressway**: 6.5 km loop with tunnels, the suspension bridge, city skyline and neon
- traffic with the same lane-changing AI and the low-poly sedans, hatchbacks, SUVs, vans, pickups and
  the lorry you can drive under
- score attack (close overtakes, weaves, drifts, high speed, multiplier) with a local leaderboard
- chase (far / near), cockpit and hood cameras, a synthesised engine sound

Not ported yet: the garage customiser (body kits, wheels, tuning), the circuit, Neon District and drag
worlds, online play.

## Open and run

1. Install **Godot 4.3 or newer** (standard build, no .NET needed) from godotengine.org.
2. Project Manager → **Import** → choose `godot/project.godot`.
3. Press **F5** (Run Project).

The car data in `data/catalog.json` is generated from the web game's `car-customizer/js/data.js`.
After changing cars there, regenerate it from the repository root:

```bash
node godot/tools/export_catalog.mjs
```

## Controls

| Key | Action |
| --- | --- |
| W / S (or arrows) | Throttle / brake (hold S when stopped to reverse) |
| A / D | Steer |
| Space | Handbrake |
| E / Q | Shift up / down (semi-automatic and manual) |
| Left Shift | Clutch (manual gearbox) |
| T | Change gearbox type |
| M | Change drive mode |
| 1 / 2 / 3 | Toggle ABS / TCS / ESP |
| C | Change camera · V chase distance |
| L | Headlights |
| R | Back on the road |
| Esc | End the run and bank the score |

A gamepad also works (triggers, left stick, A handbrake, bumpers to shift).

## Layout

| File | What it does |
| --- | --- |
| `scripts/main.gd` | Menu, drive loop, collisions, cameras, night lighting |
| `scripts/vehicle_physics.gd` | Car physics (port of `drive.js`) |
| `scripts/highway.gd` | Road, tunnels, bridge, city, plus surface / barrier queries |
| `scripts/traffic.gd`, `traffic_models.gd` | Traffic AI and the procedural traffic vehicles (MultiMesh) |
| `scripts/car_model.gd` | The player's car, built from its real dimensions and body profile |
| `scripts/score.gd`, `hud.gd` | Scoring rules, leaderboard (saved in `user://scores.json`) and HUD |
| `scripts/engine_audio.gd` | Engine sound from an AudioStreamGenerator |
| `scripts/mesh_kit.gd` | Procedural mesh helper |
| `tools/export_catalog.mjs` | Exports the car catalogue from the web version |
