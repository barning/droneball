# droneball

Droneball ist eine Plattform um Variationen verschiedenster Ballspiele anstatt mit Bällen mit einer Drohne zu spielen. Die Drohne fungiert dabei als Ball, welcher sich durch die Luft zugespielt wird, wie es bei Sportarten wie Badminton oder Volleyball üblich ist.

*Droneball is a platform for playing variations of ball games with a drone
instead of a ball. The drone acts as the ball and is passed through the air,
like in badminton or volleyball.*

---

## Droneball (Godot 4 remake), in `godot/`

A 3D net sport set on a floodlit park court at night. The ball is an
autonomous, caged micro-quad. Players carry smart paddles: **hold** to wind up,
**release** to swing. The paddle sends the drone a strike vector, and the
drone's autopilot flies a believable arc over the net to the target. It speeds
up with every return, just like in the 2014 prototype.

![Rally](docs/screenshots/rally.png)

| | |
|---|---|
| ![Menu](docs/screenshots/menu.png) | ![Point](docs/screenshots/point.png) |


See **[docs/GAME_DESIGN.md](docs/GAME_DESIGN.md)** for the full design: the
real-world sport pitch, the game loop, the shot model and the architecture.

### Play

1. Install **Godot 4.5** (<https://godotengine.org/download>). On a Mac you can
   use `brew install --cask godot`.
2. Open `godot/project.godot` in Godot and press **F5**, or run
   `godot --path godot` from the command line.

| Action | Player 1 | Player 2 | Gamepad |
|---|---|---|---|
| Move | W A S D | Arrow keys | Left stick |
| Hit (hold → wind up, release → swing) | Space | Enter | A / Cross |
| Lob | E | Right Shift | B / Circle |
| Dash | Left Shift | `/` | RB / R1 |
| Pause | Esc | Esc | Start |

### Build

* **macOS** (universal and ad-hoc signed) and **Linux** builds come from
  `godot/export_presets.cfg`. GitHub Actions (`.github/workflows/build.yml`)
  runs the tests and uploads both builds as artifacts.
* To build locally, install the export templates (Editor → Manage Export
  Templates), then run
  `godot --headless --path godot --export-release "macOS" ../build/macos/Droneball.zip`.
  The first time you open the ad-hoc signed app on a Mac, right-click it and
  choose *Open*.

### Developer tools

```bash
export GODOT=/path/to/godot
tools/run_selftests.sh               # headless unit/self tests per module
tools/smoke_test.sh 20 --mode=vs_ai  # run the game headless for 20 s, fail on script errors
tools/screenshot.sh /tmp/shot.png 8 --mode=vs_ai   # real render to PNG (Xvfb)
```

---

Third-party assets (CC0, OFL and MIT) are listed in [CREDITS.md](CREDITS.md).

---

## Original Unity prototype (2014)

`Assets/` and `ProjectSettings/` hold the original Unity prototype. The
remake reuses its sounds (hit, success jingle, and the evening-forest ambience).
