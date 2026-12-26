# Hexinton v8.0.4: verification status

**Full table runtime compatibility is not complete.** This report does not
certify the original native patches or the complete CE API.

**Mandatory final gate:** [give four Smithing Stone [3] through the unchanged
table in native-attached Cinder Hollow](item-give-acceptance.md). This gate is
implemented and awaits off-host native validation. Table import, syntax checks and
the AA fixture cannot replace its own PASS.

## Verified

- The unchanged original file loads all 12,901 entry definitions into the model,
  preserving parent/child hierarchy and the supported group option attributes.
- The Lua 5.3 syntax audit reports **820 section checks, 654 Lua-bearing script
  entries passed, 0 failed, and 140 assembler-only entries not Lua-checked**.
  Original script bodies are compiled, not executed, by this check.
- AddressList/MemoryRecord tests use the original table's IDs, names, parents,
  pointer offsets and data records against the independent Cinder Hollow target.
- Lua 5.1 and Lua 5.3 both pass cooperative-region typed memory access and record
  tests; Lua 5.3 additionally preserves tested 64-bit integer values exactly.
- Native user-data objects back AddressList, MemoryRecord, Timer and the supported
  MainForm interface. Unsupported properties raise explicit errors.
- Persistent and one-shot timers run on the command/UI thread. CLI timers execute
  while command input is idle; GUI timers are tested with the real main-form handle,
  caption updates and owner identity. Destroyed timers stop firing.
- Zero-length byte-array markers retain their addresses and can be resized via
  `MemoryRecord.Aob.Size` within the 512-byte value limit.
- Read-only dynamic offsets support arithmetic, parentheses and memory reads such
  as the table's `readByte("[SpawnedEnemy+8]+0xB")` form. They are evaluated without
  running arbitrary Lua during table refresh.
- Editable record addresses and offsets, StringList userdata, process/module
  discovery, file versions, byte conversions, bit operations, overlapping memory
  copies and protected/aligned wildcard scans pass Lua 5.1/5.3 regression tests.
- The exact byte-array/OnlyOneResult `MemScan` call shape used by the table's
  parameter resolver is implemented and tested against cooperative scratch data.
- Real resizable input/selection dialogs pass native-control Enter/Escape,
  cancellation, filtering/original-index and custom-input tests.
- The original embedded file decodes to **60,928 inert bytes**, checked against
  an independently established SHA256 oracle by the Jai test. No original attachment is exported or executed by
  the test. An owned legacy-hex fixture covers export and stale stream rejection.
- Eight of ten literal encoded Lua function payloads load in standard Lua 5.3,
  without invocation. Two CE-specific format-1 payloads remain unsupported by
  that runtime. Owned-function codec round trips run under both Lua runtimes.

## Native APIs prepared for another test host

The focused ItemGib path now has a game-owned native inventory and ABI module,
original binary-form/control loading, original dropdown data, packed AOB syntax,
`cdqe` and comma-separated `dq` support. Local tests validate the original
compact-menu and ItemGib UI-only callbacks, real Win32 events, inventory-unit
semantics, and the unchanged original buffer/stub's encoding. A read-only native
audit additionally passes actual module loading, all three unique executable
signatures, RIP-relative slots and parameter chains. **Original Give/injection
has not run on this host.** Use the strict [acceptance command](item-give-acceptance.md).

Allocation/deallocation, Lua symbol registration, remote/local Win64 calls,
ASCII/UTF-16 and FP/stack argument marshalling, and owned pause/unpause are
implemented. This update builds their native paths but does not execute them on
this machine. Offline call-image tests pass for 0..16 parameters, stack alignment,
code/data protection boundaries, completion markers and symbol ownership.
The [native test handoff](native-test-handoff.md) distinguishes those checks from
live execution and provides the separate-host command.

## GUI and memory safety fixes

The connection label previously retained a temporary string across refreshes.
It now owns its string. The former watch list reset all rows on value changes,
interrupting scrolling; the table uses a native tree with in-place visible-value
updates instead. The native-process freeze scratch array is heap allocated rather
than reserving the maximum watch count on a thread's stack.

The tree stress test loads the original file twice: **25,802 records**, 251 refreshes,
4096-byte labels, stable node handles, preserved scroll position and canaries around
the 56-byte Win64 item structure. ABI sizes are compile-time checked.
AddressSanitizer is unavailable on this Windows compiler, so these checks are not a
general proof that all memory-safety bugs have been eliminated.

Group checkboxes/Space use the shared activation model; hide, always-hide, child
activation/deactivation and recursive-value options are retained. **Show hidden
children** is an explicit inspection override. Appending retains previous files
and fixes their parent indexes. Lua references to replaced tables are invalidated
by generation rather than retaining pointers to freed records.

## Remaining gaps

### Implemented and locally verified

- Inactive assembler-to-data and group-to-data conversion now create real data
  watches. Removing an assembler record's script adjusts subsequent script
  indexes; conversion is refused while assembler sessions or assembly-time Lua
  could hold those indexes/text. New data watches require an explicit address.
- MemoryRecord `String.Size`, `String.Unicode` and `Binary.Startbit` / `Size`
  are editable and backed by the real value type. Tests cover UTF-16 character
  counts, size rejection, frozen-record rejection and preserving neighboring
  bits. Limits remain 512 bytes, start bit 0..7 and bitfield length 1..64;
  codepage=true remains explicitly unsupported, not simulated.
- Supported native controls can move between live window containers without
  changing their owner. Cycles, invalid containers and nil parents are rejected.
  Recursive destruction cleans up owned/reparented children and native windows,
  invalidates userdata and bound item lists, and drops queued events for destroyed
  controls. GUI tests cover ownership after reparenting and cleanup even when an
  OnDestroy callback fails. Basic position/size/parent methods are also tested.
- Dynamic `AddressList.createMemoryRecord`, editable data `Type`, group creation,
  new assembler records with writable `Script`, parent/child assignment to earlier
  records, value methods and `NumericalValue`. `OnActivate` / `OnDeactivate`
  run before and after the shared activation path, support vetoes and report
  callback errors. Tests cover record-array growth inside a callback and stale
  reference rejection. Test-created assembler records are not executed here.
- Writable, real StringList `DropDownList` objects, linked dropdowns and their
  read-only/description/display flags. All **1,350** original links are retained;
  **1,304 resolve at import and 46 do not**. The latter refer to `Unused_Gesture`,
  `ON_OFF`, `GRAPHICS_OPTION`, `BoolFlag`, or `ID` followed by U+2000. No substitute
  source records are invented. Links resolve again when requested, allowing a
  script-created source to become available. The [per-link report](../reports/hexinton-dropdown-links.tsv)
  identifies every link and its current reason/status.
- The Table tab has **Choose value...**, a searchable native selector using the
  original dropdown values. Read-only dropdown Apply uses that selector; cancel
  leaves memory unchanged. Live tree values can show dropdown descriptions, and
  the entry detail pane explains unresolved links. Tests exercise actual filtered
  GUI selection and its write into the owned game's memory.
- Generic `createHotkey` userdata with one-to-five keys, editable callbacks/keys,
  enable state, delay and destruction. The actual key source is Windows key state;
  deterministic tests sample press edges without synthesizing system keystrokes.
- Real native checkboxes, radio buttons, group boxes and list boxes, plus the
  previously supported controls. Constructors, checkbox events, radio exclusion,
  actual Enabled/ReadOnly state and writable combo/list-box Items are GUI-tested
  under Lua 5.1 and 5.3. The original ItemGib UI callbacks still pass without Give.
- Heap-backed Lua `readBytes` / `writeBytes`, bounded to **1 MiB per call**,
  replacing the former 512-byte transfer ceiling. Both runtimes pass an actual
  64 KiB write/read round trip and invalid-byte/bounds checks.
- Additional offline-verified assembler forms: register `not`, `neg`, shifts and
  rotates, two-register `imul`, register `movsxd`, explicit byte/word-memory
  `movzx` / `movsx`, and byte/word immediate stores. Golden-byte tests include
  high registers, signed displacements and RIP-relative instruction lengths;
  invalid widths and overflowing immediates are rejected.

### Still incomplete — not certified as full CE compatibility

| Area | Remaining work / validation boundary |
|---|---|
| Native execution | Remote/local calls, code/DLL injection, pause and the original Give path still require the separate-host live tests. The mandatory item-give gate has not passed on this host. |
| Forms and controls | Not the complete Lazarus hierarchy. Layout/anchor behavior, nil-parent/detached controls, general ownership reassignment, many widget classes and additional events remain incomplete. Supported controls have live reparenting and recursive destruction; node identities remain reserved until VM shutdown (8,192 per VM). Some retained serialized layout properties are metadata, not implemented layout behavior. |
| MemoryRecord | Record destruction/reordering, arbitrary parent moves, codepage strings, remaining type-specific settings, asynchronous activation, display/value-change events and other unlisted CE methods remain incomplete. Assembler-to-data conversion is supported only with no active assembler sessions or assembly-time Lua. |
| Hotkeys | Generic hotkeys use 20 ms main-loop polling and rising-edge activation, not CE's complete scheduling/held-key behavior. Per-record hotkey objects/actions and `.CT` hotkey restoration remain unsupported. |
| Lua native threads | No true `createThread` / `createNativeThread` Lua runtime and cross-thread synchronize queue. Existing timers and `synchronize` do not pretend to provide this. It requires thread-safe VM lifecycle, serialization and shutdown work. |
| Speedhack | No target clock-hook implementation. A no-op speed setter would not establish compatibility; any implementation also needs the separate native test host. |
| Encoded functions | Two CE-specific format-1 payloads are still explicitly rejected by standard Lua. Supporting the envelope does not implement that bytecode dialect. |
| Assembler | The complete instruction/directive set, indexed/scaled operands, far-branch expansion, packed SIMD/AVX/x87 and other limits in [execution coverage](execution-engine.md) remain. The added instructions have offline byte checks, not live execution certification. |
| Large values | Individual watch/MemoryRecord values, byte-array resizing and AA data directives still use 512-byte buffers. The new 1 MiB Lua transfer bound does not enlarge these different storage types; a safe dynamic-buffer redesign is still needed. |
| Persistence | Full group/form/file/dropdown/unsupported-metadata round-trip export is not implemented. Writable runtime objects are not a claim of lossless `.CT` serialization. |

The original game's executable semantics are not recreated merely by publishing
matching offsets or signatures. The independent game implements its own inventory
and selected ABI/parameter fixtures, not all original engine behavior.

The [textual dependency triage](../reports/hexinton-lua-dependencies.tsv) identifies
potential function references and actual runtime-global presence. Lua literal
strings/comments are masked first. The current result has
the names listed in the TSV. The Jai reporter conservatively scans retained
source text, so helper names and assembler/comment constructs may contribute;
its counts are not a support percentage. Unimplemented UI, native Lua-thread and
speedhack APIs remain. Dynamic accesses and decoded-function dependencies are not
resolved; global presence is not per-call execution certification.

## Blocked native-injection test

A current native GUI test terminates at the injection stage with exit
`0xE0000027`. CrowdStrike is running, but no matching Application-log detection was
found; attribution requires Falcon-side telemetry. We have not disabled or evaded
the security agent, and stopped retrying this blocked execution path.

Use a security-administrator-approved exception for the exact development workload
or an appropriately isolated approved test host. No broad exclusions or policy
changes are created by this project. The split GUI/Lua test runs without injection;
a successful split test must not be reported as a successful injection test.

## Reproduce the unblocked checks

The current canonical build passes the complete safe suite (including `gaps`,
forms and the read-only native audit), the integration suite, all ten standalone
game suites and the dependency/dropdown reports under the installed Lua 5.1/5.3
runtimes. No live injection or original Give was run by this update.

```powershell
jaic build.jai - test
jaic build.jai - test gaps
jaic build.jai - test forms
jaic build.jai - test games
jaic build.jai - report
```

After building, the exact prebuilt-binary runs used for the final regression were:

```powershell
bin/memlab-tasks.exe test --no-build
bin/memlab-tasks.exe test integration --no-build
bin/memlab-tasks.exe test games --no-build
```

For syntax-only validation, open the original file, configure the built Lua 5.3
runtime using `lua-runtime`, and run `check-scripts`. Neither loading nor checking
activates its scripts. The [syntax output](../reports/hexinton-lua53-syntax.txt)
records the result. [Execution coverage](execution-engine.md) lists further limits.

`gaps` is part of the default safe suite and never activates a native script.
`forms` additionally audits all original dropdown links. A running game or
inspector can lock its build outputs; close that instance before a canonical
rebuild. The read-only startup audit uses its own child process handle/PID, not
an arbitrary matching process name; existing user game instances are untouched.
