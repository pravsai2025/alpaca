# Apex Shooter

A first-person arena shooter that runs in your browser. Survive endless waves of robots in a neon arena.
Built with plain JavaScript and [Three.js](https://threejs.org) (bundled in `lib/`), so there is no build step
and nothing to install except a way to serve the folder locally.

## Run it from VS Code

The game uses ES modules, so it must be served over `http://` (double-clicking `index.html` won't work).
Pick one:

1. **Live Server (easiest).** Install the *Live Server* extension (VS Code will suggest it when you open the
   repo), then click **Go Live** in the status bar. The game opens at `http://localhost:5500`.
2. **F5 / Run and Debug.** Choose **Play Apex Shooter (Chrome)**. This starts a local server and opens Chrome
   with the debugger attached, so you can set breakpoints in `src/`.
3. **Terminal.** From the `apex-shooter` folder run `npm start` (requires Node.js).
   On Windows PowerShell, if you get *"running scripts is disabled on this system"*, run `npm.cmd start` instead.

Click **DEPLOY** to play. Press **Esc** to pause.

## Controls

| Key | Action |
| --- | --- |
| W A S D | Move |
| Mouse | Look |
| Left click | Fire |
| Right click | Aim down sights |
| Shift | Sprint |
| Space | Jump |
| R | Reload |
| 1 / 2 / Mouse wheel | Switch weapon |
| M | Mute |
| Esc / P | Pause |

## Gameplay

- **Weapons:** VX-9 Pulse Rifle (full auto, accurate) and Breacher Shotgun (9 pellets, devastating up close).
  Headshots deal extra damage. Spread grows while moving, jumping or holding the trigger; aiming tightens it.
- **Enemies:**
  - **Runner** (orange): fast melee rusher.
  - **Gunner** (blue): keeps its distance, strafes and fires plasma bolts you can dodge.
  - **Brute** (purple): huge and tough, hits hard. Appears from wave 3.
- **Waves** grow larger and tougher. Clearing a wave gives bonus points and health.
  Enemies sometimes drop green health packs (brutes always do).
- Your best score is saved in the browser.

## Project layout

```
apex-shooter/
├── index.html      # page, HUD and menus
├── style.css       # HUD/menu styling
├── lib/            # three.js (r187, MIT)
└── src/
    ├── main.js     # setup, game states, wave logic, main loop
    ├── input.js    # keyboard/mouse state
    ├── level.js    # arena geometry, lighting, colliders, spawn points
    ├── physics.js  # box collision used by the player and enemies
    ├── player.js   # movement, jumping, camera, health
    ├── weapon.js   # weapon stats, gun models, shooting, recoil, ADS
    ├── enemies.js  # enemy types and AI, projectiles, pickups, spawning
    ├── effects.js  # particles, tracers, spawn rings
    ├── hud.js      # HUD updates
    └── audio.js    # synthesized sound effects (Web Audio, no files)
```

## Tweaking

- Weapon stats: `WEAPONS` in `src/weapon.js`
- Enemy stats: `ENEMY_TYPES` in `src/enemies.js`
- Wave size and mix: `startWave()` in `src/enemies.js`
- Arena layout: `buildLevel()` in `src/level.js`
- Open the browser console and use `window.apex` to inspect the game state while playing.
