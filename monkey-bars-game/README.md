# Monkey Bars Brainrot (Roblox)

A Roblox simulator where you swing across monkey bar courses, upgrade your
grip and launch, dodge obstacles, and collect Brainrots with mutations and traits.

It is built in phases. Each phase leaves a game you can play.

| Phase | What it adds | Status |
|------|---------------|--------|
| **1** | Monkey bar mechanics: catching, swinging, 3 s grip, launching, flight, auto-built course (3 stages), checkpoints, falling, HUD | ✅ **Done** |
| 2 | Currency, DataStore saving, Upgrade Shop (Grip + Launch, prices rise each level) | Next |
| 3 | More stages + obstacles (laser rods, laser beams that move up and down, moving laser platforms, …) | |
| 4 | Brainrot rewards per stage, rarities Common → Secret, collection/index UI | |
| 5 | Mutations (Rainbow, Bloodmoon, Halloween, Golden, Diamond, …) and traits (Taco, Brazil, La Cucaracha, …) with visual effects and value bonuses | |
| 6 | Polish: leaderboards (furthest stage), sounds, effects, balancing | |

---

## Installing it in Roblox Studio

You don't place any parts by hand. The server script builds the whole course,
the RemoteEvents and the UI when the game starts.

### Easiest: open the ready-made place file

Double-click `MonkeyBars.rbxlx`, or in Studio use **File → Open from File**, then press **Play**.
Every script is already inside. After changing the code, rebuild the file with:
```bash
python3 tools/build_place.py
```

### Option A: Rojo

1. Install [Rojo](https://rojo.space/docs/v7/getting-started/installation/) and its Studio plugin.
2. In this folder, run:
   ```bash
   rojo serve
   ```
3. In Studio, open a new **Baseplate** place, open the Rojo plugin and click **Connect**.
4. Press **Play**.

Or build a place file and open it in Studio:
```bash
rojo build -o MonkeyBars.rbxlx
```

### Option B: Copy and paste (no extra tools)

Make these objects in Studio's Explorer and paste each file's contents in.
The object type matters: **Script**, **LocalScript** or **ModuleScript**.

```
ReplicatedStorage
└── Shared                      (Folder)
    ├── Config                  (ModuleScript)  ← src/shared/Config.luau
    ├── StageDefinitions        (ModuleScript)  ← src/shared/StageDefinitions.luau
    ├── BarUtil                 (ModuleScript)  ← src/shared/BarUtil.luau
    └── Remotes                 (ModuleScript)  ← src/shared/Remotes.luau

ServerScriptService
└── Server                      (Folder)
    ├── Main                    (Script)        ← src/server/Main.server.luau
    ├── CourseBuilder           (ModuleScript)  ← src/server/CourseBuilder.luau
    ├── MonkeyBarService        (ModuleScript)  ← src/server/MonkeyBarService.luau
    └── CheckpointService       (ModuleScript)  ← src/server/CheckpointService.luau

StarterPlayer
└── StarterPlayerScripts
    └── Client                  (Folder)
        ├── Main                (LocalScript)   ← src/client/Main.client.luau
        ├── MonkeyBarController (ModuleScript)  ← src/client/MonkeyBarController.luau
        ├── HangPose            (ModuleScript)  ← src/client/HangPose.luau
        └── HUD                 (ModuleScript)  ← src/client/HUD.luau
```

The names have to match exactly, because the scripts find each other by name.

---

## How to play (Phase 1)

| Action | Keyboard | Gamepad | Touch |
|-------|----------|---------|-------|
| Catch a bar | Jump into it | A | Jump button |
| Swing (pump) | W / S | Left stick | Joystick |
| Shimmy along the bar | A / D | Left stick | Joystick |
| Let go and **launch** | Space | A | **LET GO** button |
| Launch backwards | Hold S + Space | | |

- You catch a bar when your hands get close to it, either from a jump or mid-flight.
- You can hang on a bar for **3 seconds** (the grip meter shows how long is left). When it runs out you drop, keeping whatever swing you had.
- Swing forward and let go near the front of the swing to fly furthest.
- You can't catch the bar you just let go of again until you land, so you can't reset your grip on one bar forever.
- Fall into the purple slime and you go back to your last checkpoint. Touching the glowing pad on each platform saves your checkpoint.

---

## How the code works

### Files

| File | Runs on | Job |
|------|---------|-----|
| `shared/Config` | both | Every tuning number (grip time, launch strength, swing physics, grab radius) |
| `shared/StageDefinitions` | both | Stage data: gap, height change and width of each bar |
| `shared/BarUtil` | both | Bar maths (closest point on a bar, swing direction) |
| `shared/Remotes` | both | Names and creates all RemoteEvents |
| `server/Main` | server | Starts everything in order |
| `server/CourseBuilder` | server | Builds platforms, bars, posts, rails, checkpoint pads, the pit, and the lighting |
| `server/MonkeyBarService` | server | Checks grabs and enforces the grip timer |
| `server/CheckpointService` | server | Checkpoints, falling, and stage-complete events |
| `client/MonkeyBarController` | client | The swing, launch and flight |
| `client/HangPose` | client | Raises every hanging character's arms (no animation upload needed) |
| `client/HUD` | client | Grip meter, stage banner, stats, controls hint, popups |

### Why the swing runs on the client

Roblox gives each player physics control of their own character. Running the
swing there means no input lag. While hanging, the character is a pendulum
that we work out each frame:

```
angular accel = -(SwingGravity / HangLength) * sin(angle) - damping * speed + pump
```

When you let go, the swing's speed carries into the launch (`MomentumCarry`),
plus a boost of `LaunchForward × LaunchPower` and `LaunchUp × √LaunchPower`.
Flight uses its own gravity (`FlightGravity`) and a spherecast to land on
platforms. This avoids the normal humanoid air control, which would cap your
speed at walking pace.

### What the server controls

- `GripTime` and `LaunchPower` are **player attributes set only by the server**.
  The Phase 2 shop will raise them. A client can't give itself more grip:
  `MonkeyBarService` times every hang and forces a release once
  `GripTime + 0.75 s` (for lag) has passed.
- Every grab is checked: it must be a real tagged bar inside the course, close
  to the player, and not spammed.
- Checkpoints only move forward one platform at a time, so you can't skip
  stages. Phase 4 hooks Brainrot rewards onto `CheckpointService.StageCompleted`.

### Tuning tips

Every value is in `shared/Config.luau`. With base stats, a launch carries about
14 studs from a small swing and 21 studs from a big one. Stage 3's 15-stud gaps
need a good swing, and later stages will need Launch upgrades.

- Swing feels too slow or too fast: change `SwingGravity`.
- Building a big swing is too easy or too hard: change `PumpStrength`.
- Launches feel too floaty: raise `FlightGravity`.
- Catching bars is too hard: raise `GrabRadius`.
