# Native API test handoff

## What has and has not run

The current Jai build passes local non-injecting regression tests: the unchanged
12,901-entry table, 25,802-node GUI stress, real input/selection dialogs, Lua
5.1/5.3 utilities, cooperative scans/copying, embedded-file decoding and ordinary
encoded-function loading. Offline native call-image checks also pass.

The **new remote/local native-call and pause/unpause paths have not run here**.
An earlier native GUI injection test terminated with `0xE0000027`; the responsible
component was not established. No security-agent bypass, exclusion or policy
change is part of this test kit.

## Run on your other Windows x64 computer

Extract the complete test archive to a writable directory. It contains the built
MemLab and independent AA target, trusted official-source Lua 5.3 runtime and its
license, the original table, and the owned native-call suite. The Lua DLL's MSVC
runtime dependency must be installed. No Jai compiler is needed for this suite.

From the extracted root:

```powershell
.\bin\memlab-tasks.exe inject
```

This single command runs the ABI and assembler suites, then the strict original-table
ItemGib gate. It stops on failure and needs neither Jai
nor MSVC on the other computer. The kit includes its owned fixture DLL.
The live suites launch **only their own AA target and fresh Cinder Hollow game** and check:

- RW allocation, typed access, symbol registration and owned deallocation;
- process/module enumeration, module size and a native bounded byte-pattern scan;
- pause/unpause of the target's captured thread snapshot;
- sixteen Win64 argument slots, integer/FP stack arguments, ASCII and UTF-16
  strings, exact 64-bit values and a zero return;
- local Win32 export resolution and an owned temporary INI-file operation;
- asynchronous execution and completed-call reclamation.
- Auto Assembler code/DLL injection, activation/disable and patch rollback.
- Original ItemGib scripts/controls granting four actual Smithing Stone [3], a
  second grant reaching eight, persistence after disable/inspector exit, and a
  fresh process resetting to zero. See the [strict gate](item-give-acceptance.md).

To run only that final gate, use `bin/memlab-tasks.exe test item-give`.
The kit includes both `standalone-souls/bin/cinder-hollow.exe` and its own native
ABI module `standalone-souls/bin/eldenring.exe`. Keep them together; the latter is
a DLL image belonging to Cinder Hollow, not the original game or a launcher.

The suite prints PASS only after its assertions finish. A build or offline-image
PASS does not substitute for this live PASS. Preserve the full output and exit
code if a check fails. Do not retry blocked execution by changing protection
settings; diagnose it through the other host's normal administration process.

For GUI inspection, run:

```powershell
.\bin\memlab-tasks.exe gui
```

Attach the independently started test target in Sessions. Opening the original
table does not activate it. The AA target is an ABI/patch fixture, **not an Elden
Ring replica**: its signatures/functions cannot make that table's game-specific
patches executable. Use the included owned native-injection table for that fixture.

## Rebuild or package from source

```powershell
jaic build.jai - package
```

This builds the prerequisites and packages them with SHA-256 checksums; it never
runs injection. Keep all extracted paths together. All other tasks and dry-run
options are listed in the [central command guide](commands.md).

## Remaining compatibility boundaries

See [execution-engine coverage](execution-engine.md) and
[original-table status](hexinton-status.md). The major remaining areas are the
Lazarus forms/control model, Lua native-thread execution, speedhack, complete AA
instruction/directive coverage, full-fidelity export, and the two CE-specific
format-1 bytecode payloads rejected by standard Lua 5.3. No claim of full CE or
full-table runtime compatibility is made by this kit.
