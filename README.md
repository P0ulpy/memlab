# MemLab

MemLab is a Windows memory inspector with a native Win32 desktop interface and
a command-line interface, both written in Jai. It can inspect a data region
of 4 KiB to 1 MiB another program explicitly publishes, or attach to a Windows process
by PID to read, edit and freeze accessible memory. The ten original 3D games use
native [WGL/OpenGL contexts](https://learn.microsoft.com/en-us/windows/win32/api/wingdi/nf-wingdi-wglcreatecontext)
and depth-tested procedural meshes. Each game is a separate executable.

MemLab includes a native x64 Auto Assembler subset, code/DLL injection, and a
persistent CE-style Lua bridge. It is not a complete Cheat Engine replacement.
See the [execution coverage and remaining gaps](docs/execution-engine.md).

## Desktop quick start

From the project directory, with `jaic` on `PATH`:

```powershell
jaic build.jai +AutoRun gui
```

All builds, tests, reports and packaging use the [central Jai commands](docs/commands.md).
The build emits the Jai task runner and a compiled Jai test harness; there is no
PowerShell launcher or test dependency. `BuildCpp` builds the small C fixtures.
Use `jaic build.jai - inject` for the one-command owned-target injection test on
your selected test computer, or `jaic build.jai - package` to prepare its portable
kit. `jaic build.jai - test` never injects. See `jaic build.jai - help`.
If the inspector is already running, close it before rebuilding, or choose
`jaic build.jai - gui name=another-memlab`.

Start a game separately from the [standalone games project](games/README.md).
In MemLab, click **Find sessions**, select the publisher by name and PID, then
click **Attach selected**. Use **Open table** to load a matching table from
[games/tables](games/tables). The table tree preserves groups, scripts and nested records; visible values update
in place without resetting the scrolling area. Checkboxes/Space toggle records,
arrow keys expand/collapse, and Show hidden children is an inspection override.
The value rows show each live value alongside its
type and freeze state. Select a watch to see its resolved address and prefill
**Edit value**. Enter a new value and click **Apply**, or click **Read live** to
replace your draft with a fresh reading. Background refresh never replaces the
draft for the selected watch. **Rename** uses the text in the same editor.
For table dropdowns, use **Choose value...** to search descriptions and write
the corresponding value. Read-only dropdown Apply opens that selector; cancel
does not write. Linked dropdowns share their original source list. Unresolved
links are explained in the entry details, not replaced with guessed data.
Attachment does not load a table, and closing MemLab
does not close the publisher. You can also attach by pasting a session token.

The GUI's **Open** replaces the watch list; **Append** keeps the existing
watches. **Export** saves watch definitions and retained scripts to a new file,
not live values. It is not a lossless table round trip: group structure and
unsupported metadata are not preserved. The source file is never overwritten.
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
jaic build.jai - games
.\games\bin\memlab-demo.exe
```

In another terminal, pass the **Session** token printed by the demo:

```powershell
jaic build.jai - cli YOUR_SESSION_TOKEN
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
append games/tables/demo.CT
watches
get 2
find-pointers region
save my-watches.CT
```

Watch #2 points to health initially. Run `relocate` in the demo and `get 2`
again; the same watch now resolves to gold. `save` writes a new file without
overwriting an existing table. Neither `open` nor `save` writes to the region.

## Attaching to a process

Use the CLI, or the desktop **Command** box, to attach to a process you own:

```text
attach-pid 1234
watch u32 7FF600001000 Health
set 1 250
freeze 1 exact
```

PID mode uses hexadecimal operating-system addresses. It also accepts
module-relative addresses, such as `"game.exe"+1000`, and resolves 32-bit or
64-bit pointer chains according to the target process. Tables can be loaded
before attachment. Numeric addresses that also fit the published region bind
to the first attachment; explicit `region` expressions stay in published mode,
and module expressions always use PID mode. OS permissions and memory protections still apply;
inaccessible reads and writes fail. Bitfield writes are read-modify-write
operations and are not atomic with respect to the target process.
Freezes run every 50 ms; an enforcement failure is reported on stderr and
shown as `ERROR` in the watch state. Detaching disables all freezes. Process
mode does not yet support scanning or pointer discovery.

## Working with a published session

- **Addresses:** `region` means `0x10000000`; `region+40` means `0x10000040`.
  Default data blocks end at `0x10000FFF`; larger publishers report their actual
  span on attachment. Cinder Hollow ends at `0x1003FFFF`. These are logical addresses, not operating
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
  entire exported region, up to 8 hops and 50 results. By default it finds exact pointers
  up to 2 hops. Pass a maximum hexadecimal offset to search for pointers to
  neighboring addresses too. Displayed offsets are in `.CT` order (final hop
  first) and can be copied into `pointer <type> <base> <offsets> [description]`.
- **Automation:** `memlab --help` lists commands. You can also pipe UTF-8 commands
  to the tool; it exits with status 1 if any piped command reports an error.
  It can load tables and list watches before attaching.

## Cheat table compatibility

### Direct large-table loading

Ordinary **Open table** now accepts the unmodified 7.9 MB Hexinton file.
Limits are 16 MiB of XML, 32,768 records, and 16,384 watches. Loading retains
script text for inspection and does not execute it.
Values can occupy up to 512 bytes, and imported pointer paths support up to
32 hops. This covers the supplied table's 264-byte blob and 20-hop definitions;
address and gameplay dependencies still apply.

Build and run [Cinder Hollow](standalone-souls/README.md) independently, attach
to its **native PID**, load trusted Lua 5.3, and use **Open Table** with the
original file. Its game-owned native ABI module provides the item-giving contract;
see the [strict acceptance workflow](docs/item-give-acceptance.md).
There is no alternate importer, fixture adaptation, or record-ID remapping mode.

Optional cooperative diagnostics use the same Open Table parser with the games'
own normal tables. Published symbols are discovered generically from the target,
not substituted based on source record IDs. These data-only diagnostics do not
certify the original native script/injection path.

**Table entries** (Ctrl+6) displays **every** source entry, including unsupported
records and retained scripts. Search by description, ID, type, address or offset,
filter by status, inspect source, or jump to a data watch's editor. Refresh
explicitly to recheck live readability. The page covers all appended files,
including after **Append**. Use `table-report <file.CT>` to emit a tab-separated
assessment of every entry. [The generated reports](reports/README.md) explain the remaining
limitations. Readable addresses do not imply implemented game behavior or
executable-script compatibility; this is not full Cheat Engine compatibility.

The desktop separates **Sessions**, **Cheat table**, **Scan**, **Memory**, and
**Commands**, and **Table entries**. Use **Ctrl+1** through **Ctrl+6** to switch tabs, **Ctrl+O** to open
a table, or **Ctrl+A** to select all text in the focused edit field.

In published-session mode, static hexadecimal expressions such as
`region + 70` and `10000090 - 10` must stay in the published region. In PID
mode, static hexadecimal and `"module.exe"+offset` expressions are supported.
The import summary distinguishes unmapped addresses, invalid records and
unsupported types.

The importer reads the [Cheat Engine XML format](https://wiki.cheatengine.org/index.php?title=Cheat_Engine:Cheat_Tables).
It supports numeric, bitfield, string, byte-array, and pointer records with
supported addresses, including nested `+offset` entries when their combined
pointer path fits the existing offset limits. Saved tables retain those records,
pointer offsets and script source. The GUI retains group hierarchy; the current
watch-definition exporter still does not preserve all original XML metadata. Custom types, other
address expressions, activation state, saved values and hotkeys are not
supported. Existing arbitrary-game tables are not expected to work unchanged.
A table load makes no changes if parsing fails.

### Lua scripts

For this original table, use Lua 5.3: `jaic build.jai - lua` builds the official,
checksum-verified runtime. See the [original-table status](docs/hexinton-status.md).

Lua scripts are never executed on import. Users can explicitly load a
trusted 64-bit Lua 5.1- or 5.3-compatible DLL, preview a script, and then confirm it:

```text
lua-runtime "C:\path\to\trusted\lua51.dll"
scripts
script 1
run-script 1 confirm
```

The preview escapes backslashes, newlines, tabs and control characters.
Confirmation applies only to the last previewed script and is consumed by one
execution; changing tables invalidates it. The Commands tab also accepts these
commands and has a trusted Lua DLL picker. The selected DLL is
native code, and Lua's standard libraries allow unrestricted host access.
Use `script-lines <number> [first-line] [count]` to inspect escaped source in
pages of up to 100 lines, including Auto Assembler scripts. This partial
inspection never authorizes execution; run `script <number>` for a full preview
before confirming a Lua script.
Lua execution can modify files, run programs, and hang or terminate MemLab;
only load trusted DLLs and execute scripts after reviewing them.

The Lua state persists between confirmed runs. The bridge now supports typed
integer/float/double/string/byte-array operations, symbol resolution, assembly-time
Lua blocks and `autoAssemble` disable-information tables. See the
[execution engine reference](docs/execution-engine.md) for precise coverage,
limits and tests. The full CE Lua object model and instruction set remain incomplete.

The bridge additionally provides process/module discovery, owned native allocations
and symbols, remote/local Win64 call marshalling, byte scans, StringList userdata,
embedded-file lookup/streams, file versions, bit/conversion helpers and native
input/selection dialogs. Native execution and pause/unpause from the latest API
update await validation on the separate test machine. Use the
[native-test handoff](docs/native-test-handoff.md); full Hexinton compatibility is
**not** certified, including its two CE-specific encoded function payloads.

For native Auto Assembler scripts, attach by PID in Sessions, then select a script
in Table entries and use **Enable script** / **Disable script**. The equivalent
commands are `enable-script N` and `disable-script N`. Native symbols remain live
in watch expressions. A table import never activates scripts automatically.

## Publish your own data

The standalone publisher API is in [region.jai](games/src/region.jai); see [demo.jai](games/src/demo.jai)
for a working example. A publisher allocates the region, initializes it, and
explicitly shares its token. It accesses the payload under `region_begin` /
`region_end` and calls `region_close` on exit. Use the fixed logical base when
storing pointers in the payload. Keep only the data you intend to expose in that
region. The inspector does not open a handle to the publisher process.

## Verify

```powershell
jaic build.jai - test integration
jaic build.jai - test games
```

The test starts the two executables, checks live scans, typed writes, all three
freeze modes, pointer discovery and relocation, `.CT` round-trips, rejection of
malformed tables and out-of-range edits, and disconnect on publisher exit.
The game suite exercises native GUI command dispatch, verifies rendered depth
in every game, and tests table edits, independent bit flags, pause/resume, and
both pointer paths across all ten game processes.
