# Standalone Jai games

Run the following from this directory:

```powershell
jaic build.jai
.\bin\orbit-salvage.exe
```

This project builds without any source, binaries, or files from the inspector.
The games do not read cheat tables. They publish an optional, bounded data
region using the v1 published-region protocol; the Windows object and property
names in the implementation are retained for wire compatibility. Press **C**
in a graphical game to copy its session token. The matching .CT files are
optional fixtures for compatible inspectors.

## Ten games and tables

| Game and table | Play | Try combining |
|---|---|---|
| [Orbit Salvage](tables/orbit-salvage.CT) | Steer a salvage ship among orbiting hazards; Space boosts. | Raise thrust, slow debris drift, and hold hull above a minimum. |
| [Alpine Slalom](tables/alpine-slalom.CT) | Steer through the downhill gates with A/D. | Increase edge grip and slope speed together; lower damage while learning. |
| [Foundry Siege](tables/foundry-siege.CT) | Steer between lanes; hold Space to fire at incoming drones. | Raise shot power through the settings chain and increase enemy speed. |
| [Tide Survey](tables/tide-survey.CT) | Move with WASD, dive with Q/E, and replenish oxygen at the surface. | Increase swim speed and oxygen drain, then freeze oxygen only when needed. |
| [Canopy Courier](tables/canopy-courier.CT) | Collect gold parcels and deliver them to the cyan pad. | Tune motor speed and the loaded speed factor independently. |
| [Prism Lab](tables/prism-lab.CT) | Push each prism onto its corresponding socket with WASD. | Adjust the input repeat interval, then use a negative move cost or freeze the move budget. |
| [Metro Switch](tables/metro-switch.CT) | A/D selects a route; Space centers it. Match incoming trains to the route color. | Increase train speed and switch bandwidth together. |
| [Glider Ring Run](tables/glider-ring-run.CT) | A/D steers and W/S changes altitude through moving rings. | Pair high glide speed with faster control response. |
| [Relay Defense](tables/relay-defense.CT) | Move to a relay and hold Space to charge it while avoiding the storm. | Increase repair strength, speed up the storm, and toggle shield mode. |
| [Crater Rally](tables/crater-rally.CT) | W accelerates, S brakes, and A/D steers through ordered checkpoints. | Reduce rolling drag, increase acceleration, and redirect the fuel watch to lap count. |

Each table has signed and unsigned counters, floats, a double timer, a HUD name,
independent bit flags, a byte signature, and two pointer chains. Try pausing
with one bit, editing the goal and speed through their watches, then unpausing:
the other flag bits are preserved. For a moving pointer, freeze **Active
counter** and press **Tab** to see the freeze follow the newly resolved address.

The three earlier terminal publishers and their tables are still built for
use from the CLI.

