# Cinder Hollow

An original standalone Jai arena game. Its game loop, combat, AI, progression,
and scene are local to this project; it does not load the earlier game framework,
MemLab code, DLLs, or cheat tables.

The native item-give contract is also local to this game: the build produces
`bin/eldenring.exe`, a **game-owned DLL image**, alongside `cinder-hollow.exe`.
Keep these two files together. Its name/version/signature contract lets the
unchanged supplied table find the game's own inventory dispatcher; it does not
contain the original game, load MemLab, or implement all unrelated table features.
The DLL calls a validated Jai inventory callback. The HUD displays the real
Smithing Stone [3] stack; **U** consumes two stones to reinforce the weapon.

`--inventory-test` validates stack changes/consumption without loading this
module or injecting code. Diagnostic `--live-test`/render/combat/scene modes
also remain non-injecting. Normal graphical play loads the companion module.

## Build and play

Run from this directory with `jaic` on PATH:

```powershell
jaic build.jai
.\bin\cinder-hollow.exe
```

### Controls

| Action | Keyboard / mouse | XInput controller |
|---|---|---|
| Camera-relative movement | WASD | Left stick, analog walking |
| Orbit camera | Mouse; arrow-key fallback | Right stick |
| Zoom | Mouse wheel | Mouse wheel / default distance |
| Light attack | LMB or J | RB |
| Heavy attack | Shift+LMB or K | RT |
| Directional roll | Space + movement; backwards if standing still | B + left stick |
| Sprint | Hold Shift while moving | Hold left-stick click while moving |
| Raise shield | Hold RMB or F | Hold LB |
| Lock / unlock target | Q or MMB | Right-stick click |
| Cycle target | Tab | D-pad right |
| Drink flask | R | X |
| Rest at shrine / restart after victory | E / Enter | A |
| Level at shrine | L | D-pad up |
| Pause / release mouse | Escape; Enter resumes | Start |
| Quit | F10 or window close | Window close |
| Copy optional diagnostic token | C | Keyboard C |

The mouse is captured only while the game is foreground and unpaused. Losing
focus pauses simulation and releases the cursor. XInput is optional, loaded from
Windows' system directory; keyboard/mouse play requires no controller runtime setup.

### Combat and animation

Light attacks have a 0.14-second windup and 0.4-second total commitment; heavy
attacks hit at 0.4 seconds and recover over a 0.9-second action. Hits are directional,
not instant radial damage, and each attack can hit an enemy only once. Buffer a
light attack near recovery to chain a three-hit combo with a stronger finisher.
An early roll/heal input does not cancel a committed attack.

Rolls capture their direction at startup, travel over 0.55 seconds and have
invulnerability only between 0.07 and 0.37 seconds. Sprinting drains stamina;
regeneration is delayed after spending it. Guarding slows movement and regeneration,
blocks frontal attacks and costs stamina. An exhausted guard breaks and exposes
the player. Hits from behind bypass the shield.

Flasks are consumed at startup, heal after a 0.5-second windup, and have recovery;
getting hit can interrupt the heal. Death has a fall animation before returning
to the shrine, with currency left behind for recovery. Defeat three sentinels to
awaken the warden; its second phase attacks and recovers faster below half health.

Original procedural poses drive articulated shoulders, elbows, hips and knees:
locomotion, alternating combo swings, overhead heavy attacks, tucked somersaults,
shield raising, drinking, stagger, guard break and death. Animation time also drives
hit windows, so the visible action and damage timing are linked. The chase camera
follows the player; lock-on keeps facing toward the selected enemy while strafing.
The camera is clamped inside the courtyard walls, not a general mesh collision solver.

These are original mini-arena mechanics and animations, not copied FromSoftware
assets or an exact recreation of any particular game's combat.

The scene uses procedural, depth-tested 3D meshes and a native OpenGL context.
It includes a flagstone courtyard, broken arches, a shrine and sealed sun gate,
articulated sword-and-shield figures, walking/swing/guard poses, drifting embers,
and expanding ground telegraphs for enemy attacks. Amber circles fill toward
the attack's actual reach; dodge before the windup completes.

The HUD shows the character name, current/maximum health, stamina and focus,
currency, flasks, progression and contextual shrine help. The warden has a
dedicated boss bar. Wider windows include a courtyard minimap. The 3D viewport
reserves space for the HUD so it cannot hide the player near the shrine.
If the normal executable is running, build a separate copy without closing it:

```powershell
jaic build.jai - name=cinder-hollow-next
```

## Optional diagnostics ABI

The game publishes only its diagnostic data region; the inspector is not
required to play. Press C to copy the session token, or use Find sessions in
a compatible inspector.

The non-executable diagnostic payload is 256 KiB, covering logical addresses
`10000000` through `1003FFFF`. These are not native process addresses.
MemLab reads, writes, scans, follows pointers and enforces freezes across this
entire span. The symbol directory itself remains in the first 4 KiB.

### GameDataMan

The `GameDataMan` symbol addresses a pointer slot at logical `10000100`.
It points to `10000200`; the pointer at that object's `+08` points to
`10000300`. This implements the following data traversals used by the
supplied table **without translating entry IDs**:

| Field | Final offset from the second object | Game use |
|---|---|---|
| Vigor | `3C` | Maximum restored health |
| Mind | `40` | Restored healing focus |
| Endurance | `44` | Maximum restored stamina |
| Strength | `48` | Melee damage |
| Level | `68` | Melee damage and leveling cost |
| Soul / Runes Held | `6C` | Spendable ember; shrine leveling consumes it |
| Total Get Soul | `70` | Lifetime ember earned; spending does not reduce it |
| PlayerName | `9C`, UTF-16LE | HUD name |

Death Count is at the first object's `+94`; PlayTime is at `+A0`.

### WorldChrMan

`WorldChrMan` addresses the pointer slot at logical `10000500`, pointing to
`10001000`. Its `+10EF8` slot points to `10014000`; successive dereferences
with offsets `0`, `190`, `0` reach the character data at `10017000`.
`LocalPlayerOffset` is exported as the hexadecimal constant `10EF8`.
The original table's `0*10` arithmetic offset is evaluated normally.

| Character field | Final offset | Game use |
|---|---|---|
| HP / Max HP | `138` / `13C` | Combat, healing, death, shrine recovery and HUD |
| FP / Max FP | `148` / `14C` | Healing focus and shrine recovery |
| SP / Max SP | `154` / `158` | Attacks, dodge, guard, regeneration and HUD |
| NoDead | `19B`, bit 0 | Prevents the death transition; minimum HP 1 |
| NoDamage | `19B`, bit 1 | Ignores enemy attack damage |
| NoFPConsume | `19B`, bit 2 | Healing does not spend focus |
| NoStaminaConsume | `19B`, bit 3 | Attack, guard and dodge preserve stamina |

`PlayAnimSpeed` uses the table's alternative `+28` dereference from the object
at `10016000`, pointing to `10019000`, then final offset `17C8`.
It scales the player's action recovery, swing and dodge timers from 0 to 5.
Zero pauses those timers; it does not pause enemy AI or the entire game.

Changing Vigor, Mind or Endurance recalculates the corresponding maximum
unless that maximum was explicitly changed at the same time. Raw maximum
fields can therefore be edited independently. Own-game health/focus/stamina
and animation limits are enforced; this is not an exact reimplementation of
Elden Ring's formulas or combat.

### Discovery and limits

The shared symbol directory at payload offset `C00` is a generic optional
extension of the published-region protocol. It contains a version marker,
a count, and up to sixteen 32-byte ASCII names with 64-bit logical addresses
or numeric offset constants. The game exposes `GameDataMan`, `WorldChrMan`
and `LocalPlayerOffset`, not aliases keyed to CheatEntry IDs.
The directory exposes no native code or OS pointers.

Only these listed fields are implemented as gameplay state. Other source-table
records can land within the diagnostic block without having game semantics.
For example, the original 264-byte `FaceData_AOB` field can be read and written,
but it does not change this game's character appearance.
The compatibility report deliberately distinguishes readable addresses from
functional compatibility. The executable does not reproduce the original
game's code, signature-scanned functions, resources, or complete memory image.

## Verification

From the repository root, run `tests/full-table.ps1` after building both projects.
It uses the original source table, checks all 12,901 report rows and the native
table-entry browser, changes real game state, tests currency progression and
animation timing, and exercises full-span scans, refinement, undo, pointer
discovery and freezes. Data conformance cases include the original 264-byte blob
and a 20-hop definition populated with temporary diagnostic nodes. They do not
claim appearance or status-effect gameplay support. The test also checks the OpenGL depth buffer. The original
table is not modified and its executable scripts are not run.

For side-by-side builds, pass `-GameExecutable` and `-InspectorExecutable`
to that PowerShell test. The game also accepts `--live-test` for hidden,
deterministic command-driven simulation and `--render-test` for 12 frames
of rendering verification. Normal gameplay needs neither test mode nor MemLab.

`--combat-test` checks combat timing, hit cones, input buffering, combos, guards,
rolling and respawn without capturing the mouse.

`--scene-test` verifies depth buffers at 640×480, 1120×800 and 1440×900, including
low-health, boss-windup, heavy/roll/heal/stagger poses, pause, death and victory scenes. An optional output prefix captures
the nine actual framebuffers as uncompressed BMPs, for example:

```powershell
.\bin\cinder-hollow.exe --scene-test bin/scene
```

The preview states exist only in the scene test; they do not activate cheats,
alter the published memory layout, or change normal progression.
