# One command entry point

Run from the checkout with `jaic` on PATH:

```console
jaic build.jai +AutoRun help
jaic build.jai +AutoRun gui
jaic build.jai +AutoRun test
jaic build.jai +AutoRun inject
jaic build.jai +AutoRun package
```

`build.jai` now emits `bin/memlab-tasks.exe` as its own executable, in addition
to the inspector and compiled Jai tests. `+AutoRun` runs that executable and
forwards its options. The previous `jaic build.jai - COMMAND` syntax still works.

**CI exit codes:** the installed compiler's AutoRun plugin logs child failures but
can itself return zero. Use `jaic build.jai - test` or `bin/memlab-tasks.exe test`
when checking the process exit code. The compiled runner stops on failures and
returns nonzero. This is a compiler-plugin distinction, not a passing test result.

**Injection test, one command:** `jaic build.jai - inject`.
It builds the inspector, independent target and test DLL, prepares Lua 5.3 if
missing, then runs the native-call, Auto Assembler/code/DLL-injection suites and
the original-table Cinder Hollow item-give acceptance gate.
It uses only the owned target. Run this command on your selected test computer.
MSVC x64 C++ tools are needed to build the fixture DLL from source.

**Other computer, no compiler or MSVC needed:** extract the complete package, then:

```powershell
.\bin\memlab-tasks.exe inject
```

Both entry points use [the same Jai registry](../tools/tasks.jai). The portable
runner locates its own directory, so it also works from another working directory
and from paths containing spaces. Packaging builds but **does not execute injection**.

## Commands

| Command | Action |
|---|---|
| `build` (or no arguments) | Build `bin/memlab.exe`, `bin/memlab-tests.exe` and `bin/memlab-tasks.exe`. |
| `gui` | Build and open the GUI. |
| `cli [TOKEN]` | Build and open the console, optionally attached to a published session. |
| `test [GROUP]` | Build and run tests; default `safe` never injects. |
| `inject` | Build prerequisites; native-call, Auto Assembler/DLL and strict item-give suites; stop at first failure. |
| `games` / `souls` | Build all standalone games / Cinder Hollow. |
| `target` / `dll` / `lua` | Build the owned native target / fixture DLL / official-source Lua 5.3. |
| `report` | Refresh the original-table Lua dependency report. |
| `package` | Build and create a checksummed portable injection-test archive. |
| `help` | Print commands and test groups. |

Options can appear anywhere: `name=another-memlab` selects the inspector basename;
`--dry-run` prints the plan without executing the planned task steps. The metaprogram
`- COMMAND --dry-run` form also suppresses executable output; `+AutoRun` itself
necessarily compiles its runner before handing control to that plan.
For example: `jaic build.jai - inject --dry-run`.

For tests against binaries you have already built, use `test --no-build`
(optionally with a group and `name=...`). It runs the same Jai suites and skips
all inspector/target/DLL rebuilds or downloads, useful while an interactive
instance has its executable open. It does not check source freshness; build
first after source changes. The compiler form still emits its small task runner;
`bin/memlab-tasks.exe test --no-build` invokes the existing runner directly.
`package --no-build` likewise packages the current built files without rebuilding
them; its archive read-back and SHA256 checks still run. These are the only
commands accepting this option. It does not change any test assertions or turn a
missing prerequisite into a passing test.

Test groups: `safe`, `tasks`, `image`, `dialogs`, `smoke`, `utilities`, `scans`,
`lua-expansion`, `files`, `codec`, `gui`, `forms`, `gaps`, `contract-readonly`, `full-table`, `games`, `integration`,
`assembler`, and `item-give`. **`assembler` and `item-give` run live injection**, as does `inject`; none is
part of default tests. The default tests rebuild their owned souls target and
use Lua 5.3; Lua 5.1 is additionally tested if the optional Neovim DLL is installed.
A skipped Lua 5.1 check is printed explicitly, not reported as passed.

`forms` validates the original ItemGib metadata/UI callbacks and assembly offline,
all 1,350 linked-dropdown definitions, plus the game's inventory unit. `gaps`
checks dynamic records and activation callbacks, writable/linked dropdowns,
64 KiB byte transfers, generic hotkey lifecycles and additional instruction
encodings without activating native scripts. Both are part of the default safe
suite. `report` also writes the per-link dropdown-resolution audit.
`contract-readonly` starts the normal standalone
game and validates actual module loading, unique executable signatures and native
pointer layouts with a read-only process handle. Neither invokes original Give.
The strict final command is `jaic build.jai - test item-give`; it is reserved for
the other test computer and is not included in default safe tests.

The portable kit includes the compiled Jai test harness. It supports `inject`,
`gui`, `cli`, and tests whose data/dependencies are included; games-based suites
still need the standalone games and their tables from the checkout.

There are no PowerShell harnesses or launcher. Tests are compiled from
[tests/main.jai](../tests/main.jai), with child-process, regex, memory and Lua
checks implemented in Jai. Native process-memory tests use the owned Jai AA
target. Packaging, SHA256 checks and dependency reporting are also Jai.

The C DLL and official Lua sources are compiled through the supplied stdlib's
`BuildCpp.build_cpp_dynamic_lib` from [build_c.jai](../tools/build_c.jai). C files
remain C fixtures; no PowerShell or generated batch script drives their builds.
Lua source download uses `curl.exe`; Windows archive extraction uses `tar.exe`
after Jai checks the pinned SHA256 and archive paths. Packaging uses Jai's Archive
module directly.

Standalone subproject build files remain independent. Cinder Hollow also supports
`jaic build.jai +AutoRun --combat-test` from its own directory, or `+AutoRun` with
no options to play it. The multi-game build remains a compile-time batch build.

Native execution remains unverified on this development host; see the
[test handoff and compatibility limits](native-test-handoff.md).

All table loading uses Open Table (`open PATH` in the console). `append PATH` merges through the same parser. Retired adaptation/inspection openers and the old `load` alias are not available.
