# Droneball — Game Design (Godot 4 remake)

> *Droneball is a platform for playing variations of ball games with a drone
> instead of a ball. The drone acts as the ball and is passed through the air,
> like in badminton or volleyball.* — original README

The 2014 Unity prototype (`Assets/`) had two local players walking on a park
lawn. You **held** a button to "catch" the drone when it was near you, and
**released** it to send it toward the other player. The drone sped up a little
with every catch, flew home to a start pad when it left the field, and a point
went to whoever touched it last before it left the field.

This remake keeps that core — **hold to catch, release to send, the rally
gets faster** — and turns it into a modern 3D net sport that could really be
played.

---

## 1. The sport (the "real-world" pitch)

The Godot game simulates a sport that could be built today with off-the-shelf
parts:

| Real thing | In game |
|---|---|
| **The ball**: a ~250 g caged micro-quad (like the drones in FAI Drone Soccer), with a 40 cm protective carbon cage, an LED ring, a downward-facing range sensor, and an onboard autopilot. | `Drone` — a caged quad with spinning props, a team-coloured LED ring, and a projected landing spot. |
| **The racket**: a padded "paddle" with an IMU and a UWB tag. A swing near the drone is detected (UWB distance + IMU swing speed), and the paddle sends the drone a *strike vector*: direction from the swing, force from swing speed. | `CourtPlayer` swings a paddle. Hold = wind up, release = swing. The swing becomes a *shot*. |
| **The autopilot**: gets the strike vector and flies a ballistic-looking arc to the target, limited by the drone's max speed and tilt. It shines a laser/LED spot on the floor where it plans to touch down, so players can read it. | `Drone.strike()` computes the arc, the flight controller follows it with limited acceleration and tilt, and a ground marker shows the predicted touchdown. |
| **The court**: a badminton-style court, 6 m × 13 m, with a 1.9 m net / light curtain. Floodlit park court. | `Arena` |
| **"Ball down"**: the drone may never go below 45 cm (its range sensor triggers a safe auto-hover; the referee system calls the point). | `Court.DEAD_HEIGHT` |

Everything in the game should stay within what such a system could do:
the drone never teleports, turns or speeds up beyond plausible quad limits,
tilts in the direction it accelerates, and props spool up audibly when it is hit.

## 2. Core loop

```
 ┌── SERVE ──► RALLY ──► POINT ──► (next serve) ──► … ──► GAME END ──► rematch
 │   drone rises from the server's pad and hovers in their strike zone
 │   server winds up and sends it over the net
 │
 │   RALLY: each side gets exactly ONE touch before the drone has to cross the net
 │          (the paddle system ignores a second touch by the same side, and you
 │          cannot reach over the net).
 │          every successful return = +4 % drone speed (escalation, from the
 │          original prototype), capped at +60 %.
 │
 │   POINT ends when:
 │     • drone goes below DEAD_HEIGHT inside a court half  → point for the OTHER side
 │     • drone goes down outside the court                 → point against the LAST HITTER
 │     • drone hits the net (crosses z=0 below NET_HEIGHT) → point against the hitter
 └── winner of the point serves next (badminton rule).
     Game to 11, win by 2, hard cap 15. Matches are best of 1 or best of 3 (menu).
```

A rally should last about 4–15 seconds. Points are short and the next serve
comes quickly (~2.5 s between points with a banner and a slow-motion replay
beat on the point-winning moment).

## 3. Controls & shot model

Movement is **screen-relative** (camera behind the near player), the same for
both players, just like broadcast-view tennis games.

| Action | P1 keyboard | P2 keyboard | Gamepad (P1 = pad 0, P2 = pad 1) |
|---|---|---|---|
| Move | W A S D | Arrow keys | Left stick / D-pad |
| Hit (hold to wind up, release to swing) | Space | Enter | A / Cross |
| Lob (hold/release, high soft arc) | E | Right Shift | B / Circle |
| Dash (short lunge, 1.2 s cooldown) | Left Shift | `/` | RB / R1 |
| Pause | Esc | Esc | Start |

**Swing.** Press → paddle winds up (charge 0→1 over 0.6 s). Release → swing,
with a 0.22 s contact window. If the drone is within reach during the window
(horizontal ≤ 1.5 m, height 0.5–2.7 m), the shot happens.

**Shot = f(timing, charge, aim, kind, context)** — computed by `ShotCalc`:

* **Aim**: the move stick *at release* steers the shot sideways and deep or
  short. No input = a safe shot to the middle and deep.
* **Charge**: a little charge = soft placement shot; full charge = fast drive.
* **Timing quality** (0–1): how close the drone is to the sweet spot (≈1.2 m
  high, 0.8 m in front of the paddle) at contact. Bad timing adds scatter, so
  the shot can go wide/long (out) or flat (into the net).
* **Smash**: drone high (> 2.0 m, overhead sweet spot at 2.3 m), hitter
  within |z| < 4.6 m and ≥ 55 % charge → steep, very fast smash. It gets slower
  and riskier the deeper you stand.
* **Lob**: high apex (4.5–6 m), slow, deep. A safe reset that can be smashed back.
* **Drop**: very little charge (< 20 %) within |z| < 5 m = short soft drop just over the net.
* **Serve**: stick short = low, short serve; stick deep = high, deep serve.
* **Pressure**: contact quality × (1 − 0.6 · pressure). Pressure grows with incoming
  drone speed, rally speed, your running speed, a recent dash, and stretching for
  the drone. Fast rallies get error-prone for everyone, as they should.

Flight time is about 0.9–2.4 s, divided by the rally speed multiplier.

## 4. Camera & presentation

* **Broadcast camera** behind and above the near baseline (≈ 8 m behind, 6 m
  up, ~30° down), which follows the drone's x a little and leans on the z axis.
  Short camera shake on smashes. Optional dynamic FOV.
* **Readability first**: the drone's LED ring takes the last hitter's team
  colour (P1 = cyan, P2 = orange, white when neutral), the projected touchdown
  marker pulses on the floor, and the strike-zone ring under each player lights
  up when the drone can be hit.
* **Point beat**: a brief slow-mo (0.35× for 0.6 s) when the point-ending event
  happens, a camera nudge toward it, a banner ("OUT!", "NET!", "DOWN!"), and the
  original success jingle.
* **Night park court**: dusk sky, four floodlights, fog, glow, trees, benches
  (a nod to the prototype's park chairs), fence, and the original
  evening-forest ambience.
* **Audio**: procedural propeller whine whose pitch and volume follow the
  drone's thrust; a swoosh when you swing; a hit sound (from the original) on
  contact; the success jingle on points.

## 5. Realism systems (wave 2)

* **Wind** (`Wind` autoload): the autopilot compensates, so predictions stay
  exact (error < 2 cm). You can see it in the windsocks, flags, trees and leaves,
  and the drone leans into gusts.
* **Battery and pit stop**: the pack drains with thrust (about 65 % per game to
  11). Between points, when it is under 20 %, the drone lands on the pad and
  swaps its pack (about 3 s, with a HUD card).
* **Line calls**: a drone that goes down within 25 cm of a line gets a
  Hawk-Eye style card ("OUT · 7 cm").
* **Crowd**: a small park crowd that follows the drone and cheers, groans and
  gasps, with synthesised crowd audio.
* **Celebrations**: after long rallies, smash winners and game wins, the drone
  does a barrel roll in the winner's colour.

## 6. Modes

* **Exhibition vs AI** (Easy / Medium / Hard) — default.
* **Local Versus** (2 players, keyboard split or two gamepads).
* **Attract mode**: AI vs AI plays behind the main menu.

## 7. Tech

* Godot **4.5**, Forward+ renderer (Metal on macOS, Vulkan on Linux).
  Everything visual is procedural (primitive meshes and materials), so there is
  no import pipeline to maintain. Audio uses the prototype's files.
* GDScript, statically typed where practical.
* Input actions are registered in code (`scripts/core/input_setup.gd`), so
  `project.godot` stays clean and rebinding is easy later.

### Coordinate system

* Y up. The net is the plane **z = 0**. The court spans x ∈ [-3, 3] and
  z ∈ [-6.5, 6.5].
* **Side +1** = near half (z > 0), facing the camera = Player 1.
  **Side −1** = far half (z < 0) = Player 2 / AI.
* All constants live in `scripts/core/court.gd` (`Court.*`).

### Module ownership

| Module | Files | Owner |
|---|---|---|
| Core / wiring | `scripts/core/*`, `scripts/main.gd`, `scenes/main.tscn`, `project.godot` | lead |
| Drone + shots | `scripts/drone/*`, `scenes/drone.tscn` | drone agent |
| Players + AI | `scripts/player/*`, `scenes/player.tscn` | player agent |
| Arena + camera | `scripts/arena/*`, `scenes/arena.tscn`, `scenes/camera_rig.tscn` | arena agent |
| Rules + UI | `scripts/game/*`, `scripts/ui/*`, `scenes/ui/*` | game/UI agent |

Cross-module communication goes **only** through the APIs documented in each
module's stub header and the `Events` autoload signal bus.
