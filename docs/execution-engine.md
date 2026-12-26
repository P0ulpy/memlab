# Native execution engine

This is an implemented and tested **subset**, not full Cheat Engine compatibility.
Importing a table does not activate scripts. The original Hexinton table's 794
script entries have not been validated as executable against Cinder Hollow.
The independent game supplies selected owned ABI/signature fixtures, not the
original game's complete native functions or executable behavior.

## Use

See the [current original-table verification status](hexinton-status.md), including
Lua 5.3 syntax results, hierarchical GUI support and the blocked injection test.

In **Sessions**, enter the native target PID and choose **Attach native process**.
Open the table, switch to **Table entries**, select a script and use **Enable script**
or **Disable script**. The detail pane shows whether that script is enabled.
Published-session tokens expose data only; native execution needs PID attachment.

The equivalent CLI commands are:

```text
attach-pid 1234
open "own-target.CT"
scripts
enable-script 1
disable-script 1
```

Disable active scripts before replacing the table or attachment. Appending a
table keeps existing script identities. `aa-reset` restores recorded byte patches
and releases owned allocations when no tracked thread is running. It cannot undo
arbitrary effects produced by injected code or Lua. DLLs are not unloaded by disable.

## Runnable native example

Build the [independent Jai target](../tests/aa-target.jai) with the test build script
above, run `bin/aa-target.exe`, and attach MemLab to its printed PID.
Open [native-injection.CT](../examples/native-injection.CT), select its script in
**Table entries**, and enable it. The target prints `value=777` when you enter
`show`; the table's child watch resolves to the same value. Disable restores 123.
The script discovers the target through a unique data signature and needs no
address editing. It is intended only for that test executable.

## Implemented coverage

| Area | Implemented behavior |
|---|---|
| Sections and preparation | `[ENABLE]`, `[DISABLE]`, two-pass labels, `//` and brace-block comments, `{$STRICT}`, explicit errors for unknown directives/instructions |
| Symbols | Address aliases and textual byte-pattern `define` macros, `label`, `registerSymbol`, `unregisterSymbol`; module-relative expressions, pointer dereferences and offsets |
| Allocation | `alloc`, `allocnx`, optional near-address search; balanced `dealloc` on disable; owned allocations released on failed preparation |
| Scanning | `aobScan`, `aobScanModule`, `aobScanRegion`; nibble/byte wildcards; first match; native readable committed regions |
| Patching | `assert`, `readMem`, `db`, `dd`, `dq`, instruction-cache flush, temporary writable protection and restoration |
| Instructions | 32/64-bit register `mov`, register-based and RIP-relative symbol memory loads/stores, `lea`, and immediate stores; register/immediate arithmetic and comparisons; `push`, `pop`, `inc`, `dec`, `nop`, `ret`, rel32 `jmp`/`call` and conditional branches |
| Additional encodings | Register `not`/`neg`, immediate/CL shifts and rotates, two-register `imul`, register `movsxd`, explicit byte/word-memory `movzx`/`movsx`, byte/word memory immediate stores; offline golden-byte checks, not live execution validation |
| Scalar SSE | `movss/movsd`, `addss/addsd`, `mulss/mulsd`, `subss/subsd`, `divss/divsd`, `minss/minsd`, `maxss/maxsd`, `sqrtss/sqrtsd`; XMM register, register-based memory and RIP-relative symbol operands |
| Injection | `createThread`, `createThreadAndWait`, `loadLibrary` with an absolute DLL path; forwarded system export resolution in the target |
| Lua/AA composition | `{$lua}` / `{$asm}` assembly-time blocks returning assembly text or nil; `autoAssemble(text, false, disableInfo)`; bounded recursive composition |
| Inline Lua | Single-line `LuaCall(...)`, enable/disable section selection, syntax-only compilation, ignored return values; Lua braces and quoted comment markers retained |
| Watches | Unresolved native symbol expressions survive import; registered symbols resolve dynamically; disable invalidates their watches; export preserves expressions |

Native assembly currently requires a 64-bit target. Byte/data operations are
bounded to 512 bytes per directive, AOB ranges to 1 GiB per scan segment, and
Lua/AA recursion to eight levels. Ordinary numeric AA constants are hexadecimal;
`#` selects decimal and `$`/`0x` select hexadecimal. `define` supports address
aliases and identifier-token textual replacements outside quoted strings.
Macro expansion is limited to sixteen levels and 4096 bytes per expanded line.
Register-based and encodable RIP-relative symbol memory operands are implemented.
General indexed/scaled operands, far absolute-memory operands, packed SIMD, AVX,
x87 and the complete x86 instruction set are not implemented. RIP-relative memory
and branch destinations must fit rel32; far-branch expansion is not implemented.

`include`, `globalAlloc`, structures, `reassemble`, embedded C, `{$LUACODE}`,
exception directives, kernel allocation, and other unlisted CE commands are not
implemented. Many extended expression/data syntaxes are also
not implemented. They produce errors rather than being ignored.

Preparation validates instruction syntax before committing byte patches.
If a destination write fails, earlier writes are rolled back in reverse order.
Rollback failures are reported. This is **not** a transaction over arbitrary Lua,
DLL initialization, or injected-thread side effects. Assembly-time Lua runs with
`syntaxcheck=false`; there is not yet a separate syntax-check pass.

Remote threads are started after patch commitment. A synchronous wait is bounded
to five seconds. A timeout or thread-creation failure leaves the script marked
enabled so its allocations remain tracked. Disable is rejected while a tracked
thread runs. Shutdown leaves allocations intact if their thread is still running,
and reports that fact. This does not establish quiescence of unrelated target threads.

## Lua bridge

Load a trusted 64-bit Lua 5.1- or Lua 5.3-compatible DLL with **Commands > Load trusted Lua DLL**
or `lua-runtime "C:\\path\\lua51.dll"`. Standard Lua libraries have normal host access.
The runtime is persistent; no table Lua is executed during import.

Implemented target-process functions:

- `readByte`, `readSmallInteger`, `readInteger`, `readQword`, `readPointer`, `readFloat`, `readDouble`
- `writeByte`, `writeSmallInteger`, `writeInteger`, `writeQword`, `writeFloat`, `writeDouble`
- `readString`, `writeString`, `readBytes`, `writeBytes`
- `getAddress`, `getAddressSafe`, `autoAssemble`
- `allocateMemory`, `deAlloc`, `registerSymbol`, `unregisterSymbol`, `getModuleSize`
- `getProcessIDFromProcessName`, `openProcess`, `enumModules`, `targetIs64Bit`
- `AOBScan`, `AOBScanUnique`, `AOBScanModuleUnique`; exact byte-array `createMemScan`
- `copyMemory` (target-to-target, with optional owned destination allocation)
- `executeCode`, `executeCodeEx`, `executeCodeLocal`, `executeCodeLocalEx`
- `pause`, `unpause` (owned suspensions of a snapshot of existing target threads)

Reads and writes accept numeric addresses or supported CE-style symbol expressions.
Small-integer/integer reads are unsigned by default, with an optional signed flag.
`writeString` preserves spaces/quotes and does not add a terminator. Strings use
UTF-8 bytes or UTF-16LE when the wide flag is true. `readBytes` supports a returned
table or multiple return values; `writeBytes` accepts a table or numeric arguments.
Memory reads/writes also support the cooperative published region. Lua 5.3 uses
real 64-bit integers; values above Lua 5.1's exact numeric
range are not guaranteed lossless. Lua `readBytes` / `writeBytes` use heap-backed
transfers bounded to 1 MiB, with 64 KiB round trips verified under both runtimes.
String operations and watch/MemoryRecord values remain bounded to 512 bytes.
`autoAssemble` returns a MemLab-specific opaque
disable-information table; it is not CE's internal table representation.

AddressList/MemoryRecord user-data objects now support lookup, identity, hierarchy,
values, activation, common metadata, option flags and bounded `Aob.Size` resizing.
Dynamic creation, group conversion, data type edits, new assembler records and
script text edits are supported. Before/after activation/deactivation callbacks
can veto changes; errors are retained and stale references are rejected.
Appending a record to an earlier parent preserves stable row identities;
arbitrary reordering, record destruction and remaining
display/value-change callbacks are not implemented.
Inactive assembler-to-data conversion removes the script and reindexes later
script records; it requires no active assembler sessions or assembly-time Lua.
Group-to-data conversion is also supported. Both create a new watch at address
zero; assign an explicit address before using it. String.Size counts characters,
Unicode changes retain that count, and the total remains bounded to 512 bytes.
Binary.Startbit (0..7) and Size (1..64) use masked writes preserving adjacent bits.
Size/range edits are rejected while frozen. Codepage strings remain unsupported.
Address and numeric/dynamic offsets are editable through properties and methods;
`OffsetCount` remains bounded to 32. Replaced-table objects are rejected.
Timer user-data objects implement persistent and one-shot timers, interval/enabled
state, callbacks, ownership by the real GUI main form and destruction. Callbacks
are coalesced on the main event loop, not hard real-time; at most 128 are delivered
per pump. Failed callbacks are disabled and their error is reported. `sleep` is
bounded to 60 seconds; `synchronize` runs functions on the existing main-thread
Lua runtime and does not provide a foreign-thread execution facility.

`getMainForm()` returns the actual supported GUI object in GUI mode, or nil in CLI
mode. Handle, Caption, AddressList and the compact-menu aliases described below
are supported; this is not the complete CE/Lazarus form hierarchy.
Unsupported properties and methods raise errors.
Additional host/data APIs include `getFileVersion`, scalar byte-table conversions
for Word/Dword/Qword/Float/Double, 64-bit `bAnd`/`bOr`/`bXor`/`bNot`/`bShl`/`bShr`,
and `loadstring` compatibility. Lua 5.1's numeric precision limits still apply.

### Native-call and allocation limits

Native calls implement the Win64 ABI, integer/pointer/Float/Double/ASCII/UTF-16
parameters, up to 16 arguments, shadow space and stack arguments. The return is
E/RAX, not a floating-point return. A separate completion marker distinguishes a
legitimate zero return from a thread ending before completion. Local calls execute
synchronously on the calling thread; local export names resolve only in already
loaded modules. No attachment file is loaded as a DLL by these APIs.

Remote calls support infinite, timed and asynchronous waits. Pending images and
thread handles remain tracked until completion; `native-collect` reclaims completed
calls. Shutdown retains memory still potentially in use. These execution paths,
and pause/unpause, are **compiled but not live-tested in this API update**. Use the
[separate-host instructions](native-test-handoff.md).

Allocations are bounded to 64 MiB each; deallocation accepts only allocations
owned by this API. Native call images are bounded to 1 MiB. The code page changes
from RW to RX; string/result pages remain RW. Near allocations search within
approximately 2 GiB. Lua registered symbols participate in address resolution;
their `dontsave` metadata is tracked but is not yet serialized by table export.
Pause owns one suspension increment per captured thread, rolls back failures, and
resumes owned increments on unpause/shutdown. It is not an atomic barrier against
new threads. MemLab refuses self-suspension and native calls on a paused target.

### Scans and utility objects

Byte scans support nibble/byte wildcards, `+/-/*` X/W/C protection filters and
divisibility/last-hex-digits alignment. They also work against published data,
which is non-executable RW memory. Limits: 512-byte pattern, 1 GiB read budget,
65,536 returned results (an explicit limit error rather than silent truncation).
`MemScan` currently supports **exact byte-array first scans with OnlyOneResult**.
It completes synchronously; `waitTillDone` observes that completed scan and
`OnScanDone` runs on the calling thread. Numeric/refinement scans, FoundList,
background scan timing and progress-control binding are not CE-compatible yet.

`createStringList` / `createStringlist` return real userdata with zero-based
String/Strings/Data indexing, Text, Count, sorting and duplicate options, mutation,
name/value access, delimited text and bounded file load/save. Limits: 65,536 items
and 16 MiB per string/text/file operation. Case-insensitive comparisons currently
fold ASCII rather than implementing Lazarus locale collation. Automatic UTF-16
text-file detection is explicitly unsupported.

`findTableFile` searches retained source-XML snapshots, including appended tables.
CE Ascii85/raw-DEFLATE files with a size prefix and legacy hex/raw-DEFLATE files
decode to inert, bounded bytes. File userdata expose Name, saveToFile and a
read-only stream with Position, Size, read and scalar reads. Replaced-table
references raise errors. Import never exports or executes an attachment. Limits:
16 MiB decoded data and 64 MiB aggregate retained source XML. Creating/deleting
table files, writable streams and round-trip persistence are still unsupported.

### Dialogs and encoded functions

`inputQuery` and `showSelectionList` use native Jai/Win32 resizable dialogs,
keyboard navigation, Ctrl+A, cancellation and searchable selections retaining
original list indexes. Custom text is supported. Named selection-window state
persistence is not. `messageDialog` supports standard Windows button combinations;
showMessage, writeToClipboard, isKeyPressed, sendMessage, shellExecute/ShellExecute
and darkMode are also provided. shellExecute and clipboard writes return no value.
The host-access APIs operate only when explicitly called by trusted scripts.

`encodeFunction` / `decodeFunction` implement CE's custom Base85 and zlib envelope.
The selected trusted Lua runtime must accept the contained bytecode version and
format. Of ten literal payloads in the supplied table, **eight standard Lua 5.3
payloads load without invocation; two CE-specific format-1 payloads are rejected
by standard Lua 5.3**. Their headers are not rewritten and no decoded original
function was invoked by the tests.

Writable MemoryRecord dropdown lists use real StringList userdata. Linked lists
resolve by the target description at access time, share their source list and
reject cycles or missing sources explicitly. All 1,350 original links are
retained; 1,304 resolve at import, 46 refer to absent sources at that point. See
the [per-link audit](../reports/hexinton-dropdown-links.tsv). Import never invents
those records or runs scripts to create them. Read-only/description/display flags
are retained and editable. The Table tab's **Choose value...** selector writes
the real selected value, not its description; cancellation preserves memory.

Generic `createHotkey` objects accept one-to-five virtual keys and support key
and callback replacement, `DelayBetweenActivate`, Enabled and destruction. The
owned poller samples actual Windows key state every 20 ms on the main event loop.
It uses press edges with a minimum interval (zero selects a 100 ms global delay),
not CE's complete held-key repeat/thread scheduling. A callback error disables
that hotkey and records LastError. Per-record hotkey objects and imported `.CT`
hotkeys remain unimplemented; no OS keystrokes are synthesized by regression tests.

The binary TPF0 form reader lazily loads the table's serialized forms into real
Win32 controls. The ItemGib subset includes forms, menus, list views and rows,
combo boxes, labels, buttons/panels, edits/memos, named event resolution and a
bounded main-thread event queue. Dropdown values/descriptions are retained from
the original memory records. The original compact-menu and ItemGib Show/Goods/
Search/selection callbacks pass GUI regression tests without running Give.
Additional native controls include checkboxes, radio buttons, group boxes and
list boxes, with public constructors, actual Enabled/ReadOnly state and writable
combo/list-box Items. Checkbox notifications, radio exclusion, edit read-only
behavior and actual Windows item counts are tested under both runtimes.
Supported controls have live Parent reassignment to window containers, retaining
their original Owner, plus set/getPosition, set/getSize and set/getParent methods.
Forms and controls support recursive destroy, stale-object rejection, removal of
queued callbacks and cleanup following OnDestroy errors. Nil/detached parents,
ownership reassignment and the full Lazarus lifetime contract remain unsupported.
The 8,192-node limit counts identities created during the VM's lifetime, including
destroyed nodes; IDs are never recycled into stale userdata.
Unsupported component classes and properties remain explicit errors; this is
not the complete Lazarus widget library. Host compact-view aliases affect the
real Scan/Memory selectors and separator while keeping errors/details visible.

The full CE object model, remaining Lazarus forms/control hierarchy, additional event/hotkey facilities,
native Lua-thread execution, speedhack, debugger/disassembler APIs and callback
registry remain incomplete. This bridge does not turn a real-game table into a
working table for an unrelated executable. Export remains a subset: source groups,
forms, files and unsupported metadata are not fully round-tripped.

## Reproduce the tests

Build MemLab at the root, then:

```powershell
jaic build.jai - test
```

The separate-host Auto Assembler suite builds its own small test DLL with MSVC, starts an
independent Jai target and verifies actual native x64/SSE execution, code and DLL
injection, all three scan scopes, GUI activation, typed Lua access, dynamic watches,
expression export, `readMem` restoration and failure rollback. It also exercises
nested Lua/AA activation that reallocates the session registry during disable.
The central runner supplies the included Lua 5.3 DLL. Live injection was not
rerun on this host after the previously reported execution-stage termination.
Local tests do not activate the supplied native patches or original Give.
The separate-host `item-give` gate does execute the original selected scripts
against the owned Cinder Hollow native ABI and has not run successfully here.

Reference semantics: [AA commands](https://wiki.cheatengine.org/index.php?title=Auto_Assembler:Commands),
[autoAssemble](https://wiki.cheatengine.org/index.php?title=Lua:autoAssemble),
[readSmallInteger](https://wiki.cheatengine.org/index.php?title=Lua:readSmallInteger),
[writeString](https://wiki.cheatengine.org/index.php?title=Lua:writeString).
Additional API references: [MemoryRecord](https://wiki.cheatengine.org/index.php?title=Lua:Class:MemoryRecord),
[GenericHotkey](https://wiki.cheatengine.org/index.php?title=Lua:Class:GenericHotkey).
