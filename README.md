# MemLab

MemLab is a Windows memory inspector with a Jai backend, a desktop GUI, and a
command-line interface. It reads and edits a 4 KiB data region another program
explicitly publishes. Each included demo is a separate native executable, so
scans, writes, and freezes operate across real processes.

MemLab is not a Cheat Engine replacement. It cannot attach by PID, read or write
arbitrary process memory, inject code, or run Auto Assembler or Lua. Cheat tables
are imported as data only.

## Desktop quick start

From the project directory, with `jaic` on `PATH`:

```powershell
jaic build.jai
powershell.exe -NoProfile -STA -File .\MemLab.ps1
```

1. In **Live demos**, choose a demo and click **Launch and load table**.
2. In **Cheat table**, double-click a watch to edit its live value. Choose a
   freeze mode and click **Apply** to hold or constrain it.
3. Go back to **Live demos** and click **Advance demo** to see how your edits
   affect the simulation. **Relocate pointer** changes the target of the
   indirect watch. **Auto advance** repeats the simulation step.

| Demo | Native executable | Table | Try editing |
|---|---|---|---|
| Training Lab | `bin/memlab-demo.exe` | [demo.CT](examples/demo.CT) | Health and gold |
| Survey Rover | `bin/memlab-rover.exe` | [rover.CT](examples/rover.CT) | Battery, samples, and telemetry flags |
| Parts Workshop | `bin/memlab-workshop.exe` | [workshop.CT](examples/workshop.CT) | Stock, parts, temperature, and name |

Pass `-Demo Training`, `-Demo Rover`, or `-Demo Workshop` to the launcher to skip
the demo picker. The GUI stops the demo it launched when you close the window.
To work with a separately launched publisher, paste its session token into the
top bar and click **Attach**.

**Open table** replaces the watch list; **Append table** keeps existing watches.
**Save as** saves watch definitions, not a snapshot of live values, and does not
overwrite an existing file. **Scan** exposes initial and refinement modes,
range, stride, and undo. **Memory** provides typed read/write, hex dumps, and
pointer search. No command-line interaction is needed inside the desktop app.

## Command-line walkthrough

From the project directory on Windows with `jaic` on `PATH`:

```powershell
jaic build.jai
.\bin\memlab-demo.exe
```

In another terminal, pass the **Session** token printed by the demo:

```powershell
.\bin\memlab.exe YOUR_SESSION_TOKEN
```

Type these commands at the `memlab>` prompt:

```text
scan u32 exact 100
results
watch-result 1 Health
set 1 250
freeze 1 exact
```

Type `tick` at the `demo>` prompt to reduce health by 7 and increase gold by 3.
Type `show` there to see health return to 250 after the next freeze tick. Use
`freeze 1 off` before another `tick` to let health change normally.

For table and pointer exploration, start a fresh inspector session and run:

```text
load examples/demo.CT
watches
get 2
find-pointers region
save my-watches.CT
```

Watch #2 points to health initially. Run `relocate` in the demo and `get 2`
again; the same watch now resolves to gold. `save` writes a new file without
overwriting an existing table. Neither `load` nor `save` writes to the region.

## Working with a session

- **Addresses:** `region` means `0x10000000`; `region+40` means `0x10000040`.
  The block ends at `0x10000FFF`. These are logical addresses, not operating
  system pointers. Values entered as integers are decimal or `0x` hexadecimal.
- **Search:** `scan <type> unknown` snapshots the range. Initial filters also
  include `exact`, `gt`, `lt`, and inclusive `between`. Refine existing matches
  with `next changed`, `next unchanged`, `next increased`, `next decreased`,
  `next incby`, or `next decby`. Use `next first ...` to compare with the initial
  snapshot rather than the previous one. `undo` restores one previous scan.
  `range` and `stride` configure new scans. Numeric types default to natural
  alignment; byte arrays, bitfields, and UTF-8 text search at one-byte steps.
- **Values:** signed and unsigned 8/16/32/64-bit integers, 32/64-bit floats,
  bitfields (`bits:START:N`, start bit 0–7, width 1–64), byte arrays (`bytes:N`),
  UTF-8 (`text:N`), and UTF-16LE (`wide:N`). Float searches compare the stored
  numeric values; they do not implement Cheat Engine's decimal rounding modes.
  Byte patterns accept nibble wildcards, e.g. `scan bytes:4 exact DB 7? ?? 4A`.
  Text scans match a prefix within each candidate slot. For terminated strings,
  leave room in the slot for the zero terminator.
- **Watch list:** `peek`, `poke`, and `dump` inspect or edit values directly.
  `watch`, `watch-result`, and `pointer` create entries with stable local IDs.
  `freeze` re-applies a value at 50 ms intervals. `min` or `max` lets a numeric
  watch move only upward or downward, respectively. If active freezes overlap,
  the earlier watch wins for the overlapping value. Detaching disables freezes.
- **Pointers:** `find-pointers` searches aligned 64-bit pointer values within the
  exported region, up to 4 hops and 50 results. By default it finds exact pointers
  up to 2 hops. Pass a maximum hexadecimal offset to search for pointers to
  neighboring addresses too. Displayed offsets are in `.CT` order (final hop
  first) and can be copied into `pointer <type> <base> <offsets> [description]`.
- **Automation:** `memlab --help` lists commands. You can also pipe UTF-8 commands
  to the tool; it exits with status 1 if any piped command reports an error.
  It can load tables and list watches before attaching.

## Cheat table compatibility

The importer reads the [Cheat Engine XML format](https://wiki.cheatengine.org/index.php?title=Cheat_Engine:Cheat_Tables).
It supports numeric, bitfield, string, byte-array, and pointer records whose
addresses are in the published block. Saved tables contain data records and
pointer offsets only; groups are flattened. The importer skips scripts, custom
types, and addresses it cannot map, including module expressions. It ignores
activation state, saved values, and hotkeys. Existing arbitrary-game tables are
not expected to work unchanged. A table load makes no changes if parsing fails.

## Publish your own data

The publisher API is in [region.jai](src/region.jai); see [demo.jai](src/demo.jai)
for a working example. A publisher allocates the region, initializes it, and
explicitly shares its token. It accesses the payload under `region_begin` /
`region_end` and calls `region_close` on exit. Use the fixed logical base when
storing pointers in the payload. Keep only the data you intend to expose in that
region. The inspector does not open a handle to the publisher process.

## Verify

```powershell
jaic build.jai
.\tests\integration.ps1
powershell.exe -NoProfile -STA -File .\MemLab.ps1 -SmokeTest
```

The test starts the two executables, checks live scans, typed writes, all three
freeze modes, pointer discovery and relocation, `.CT` round-trips, rejection of
malformed tables and out-of-range edits, and disconnect on publisher exit.
The GUI smoke test exercises the WPF controls against all three native demos.
