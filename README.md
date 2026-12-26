# MemLab

MemLab is a Windows memory inspector with a native Win32 desktop interface and
a command-line interface, both written in Jai. It reads and edits a 4 KiB data
region another program explicitly publishes. The ten original 3D games use
native [WGL/OpenGL contexts](https://learn.microsoft.com/en-us/windows/win32/api/wingdi/nf-wingdi-wglcreatecontext)
and depth-tested procedural meshes. Each game is a separate executable.

MemLab is not a Cheat Engine replacement. It cannot attach by PID, read or write
arbitrary process memory, inject code, or run Auto Assembler or Lua. Cheat tables
are imported as data only.

## Desktop quick start

From the project directory, with `jaic` on `PATH`:

```powershell
jaic build.jai
.\bin\memlab.exe --gui
```

Start a game separately from the [standalone games project](games/README.md).
In MemLab, click **Find sessions**, select the publisher by name and PID, then
click **Attach selected**. Use **Open table** to load a matching table from
[games/tables](games/tables). The watch list shows each live value alongside its
type and freeze state. Select a watch to see its resolved address and prefill
**Edit value**. Enter a new value and click **Apply**, or click **Read live** to
replace your draft with a fresh reading. Background refresh never replaces the
draft for the selected watch. **Rename** uses the text in the same editor.
Attachment does not load a table, and closing MemLab
does not close the publisher. You can also attach by pasting a session token.

The GUI's **Open** replaces the watch list; **Append** keeps the existing
watches. **Save as** saves watch definitions to a new file, not live values.
For scans, select a type and choose a **Filter** such as `exact`, `between`, or
`changed`. Put filter arguments in **Scan value(s)**; **Value / name** is kept
separate for watch and memory edits. For `between`, enter two numbers
separated by a space. **Apply scan range** uses **Address** as the start and
**Range end** as the inclusive end. **Add pointer** uses **Address** as the
base and **Value / name** for comma-separated offsets in final-hop-first order.
The **Command** box accepts the same commands as the CLI.

## Command-line walkthrough

From the project directory on Windows with `jaic` on `PATH`:

```powershell
jaic build.jai
Push-Location games
jaic build.jai
Pop-Location
.\games\bin\memlab-demo.exe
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
load games/tables/demo.CT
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

Static hexadecimal address expressions such as `region + 70` and
`10000090 - 10` are accepted when the base and result stay in the published
region. The import summary distinguishes unmapped addresses, invalid records,
unsupported types, and skipped scripts.

The importer reads the [Cheat Engine XML format](https://wiki.cheatengine.org/index.php?title=Cheat_Engine:Cheat_Tables).
It supports numeric, bitfield, string, byte-array, and pointer records whose
addresses are in the published block. Saved tables contain data records and
pointer offsets only; groups are flattened. The importer skips scripts, custom
types, and addresses it cannot map, including module expressions. It ignores
activation state, saved values, and hotkeys. Existing arbitrary-game tables are
not expected to work unchanged. A table load makes no changes if parsing fails.

## Publish your own data

The standalone publisher API is in [region.jai](games/src/region.jai); see [demo.jai](games/src/demo.jai)
for a working example. A publisher allocates the region, initializes it, and
explicitly shares its token. It accesses the payload under `region_begin` /
`region_end` and calls `region_close` on exit. Use the fixed logical base when
storing pointers in the payload. Keep only the data you intend to expose in that
region. The inspector does not open a handle to the publisher process.

## Verify

```powershell
jaic build.jai
Push-Location games
jaic build.jai
Pop-Location
.\tests\integration.ps1
.\tests\games.ps1
```

The test starts the two executables, checks live scans, typed writes, all three
freeze modes, pointer discovery and relocation, `.CT` round-trips, rejection of
malformed tables and out-of-range edits, and disconnect on publisher exit.
The game suite exercises native GUI command dispatch, verifies rendered depth
in every game, and tests table edits, independent bit flags, pause/resume, and
both pointer paths across all ten game processes.
