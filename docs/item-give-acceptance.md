# Mandatory final acceptance: four Smithing Stone [3]

**Current status: the required path is implemented; native end-to-end validation
is pending on the other computer.** No local unit PASS certifies this workflow.
This is the final release requirement, not an optional example.
The [machine-readable contract](../tests/acceptance/item-give.json) records it.

1. Launch the normal standalone Cinder Hollow executable first.
2. Launch MemLab and attach that existing process by **native PID**, not token.
3. Load trusted `bin/lua53.dll`. The original initializer uses `>>`, `&` and other
   Lua 5.3 syntax; standard Neovim Lua 5.1 cannot execute that original initializer.
4. Open the unchanged original Hexinton table.
5. Enable `[ Enable ]` (ID 1337092247) and the original ItemGib v2.2 record
   (ID 1337212878) through its real ancestors.
6. In the table's ItemGib form select **Smithing Stone [3]**, quantity **4**, and Give.
7. Verify the actual game-owned inventory changes from zero to four. It must remain
   four after disabling the scripts; another grant adds four more. A new game
   resets the inventory, and the original table's hash must be unchanged.

Goods ID 10102 is packed as `0x40002776`. The original callback writes it to
`itembuffer+24`, writes quantity to `itembuffer+28` (AA hex offsets), then invokes
`executeCode("itemgib",0)`. The assembly resolves `InventoryAccessor` and calls
`AddItemFunc`. Merely observing those buffer writes does not prove item delivery.

## Concrete outstanding blockers

The previous implementation blockers now have concrete implementations:

| Requirement | Implementation / local evidence |
|---|---|
| Real inventory | Game-owned stacks, validated atomic requests, stack limits and an SRW lock; tests cover 0→4→8, rejection, consumption and fresh-game zero. The HUD displays the real count; U consumes two stones to reinforce the weapon. |
| Native functions and module | The game's own `eldenring.exe` DLL image supplies the exact table-provided `InventoryAccessor`, `AddItemFunc` and parameter-root scan contracts. The item function calls the game's Jai inventory callback, not a MemLab item-grant substitute. |
| Module version | A real PE VERSIONINFO resource identifies native ABI contract version 2.7.1.0, matching the table's numeric check. This is not a claim that the fixture contains Elden Ring. |
| Original ItemGib UI | Generic binary TPF0 form reader; real Win32 form, menus, list view, combo boxes, labels, buttons/panels, edits and queued callbacks. Native dropdown metadata is retained. Tests run the original Show/Goods/Search/selection callbacks without invoking original Give. |
| Original assembly | `cdqe`, packed/nibble AOB wildcards and comma-separated data initializers. The original ten-qword buffer and entire item stub encode unchanged in an offline test. |

The native module and inventory live entirely in the standalone game's project.
There is no MemLab runtime/binary dependency. Keep the game executable and its
companion `eldenring.exe` module together when copying the game elsewhere.
That module contains Cinder Hollow's own dispatcher and metadata. Its parameter
fixtures satisfy initializer reads; they do not implement every unrelated game
manager or every other feature of this 12,901-record table.

MainForm's compact-view host aliases control the real Scan/Memory selectors and
workspace separator; they do not hide MemLab's error/detail output. This is a
host-layout mapping, not a script or inventory-address remapping.

## Run the strict live gate on the other computer

```console
jaic build.jai - test item-give
```

Or extract the complete kit and run `bin/memlab-tasks.exe test item-give`.
`inject` also runs this gate after the owned ABI/assembler suites. It is never
part of default non-injecting tests. Close existing Cinder Hollow instances first;
the test refuses real-game/protected-launcher processes and starts only its own
fresh standalone game.

The gate drives native PID attachment, Lua DLL loading, original table opening,
real script-enable actions and the original Goods/selection/Give controls. It
only **reads** the independent inventory oracle exported by the game. It requires
0→4→8, persistence after disable/inspector exit, fresh-process zero, and the exact
original table SHA256. A request-buffer write cannot satisfy this check.

Inline `LuaCall(...)`, used by the initializer's first enable line, is now
implemented and tested for section selection, syntax-only non-execution, Lua
braces/quoted markers and discarded return values:

```powershell
jaic build.jai - test lua-expansion
```

That regression executes only owned arithmetic Lua. `jaic build.jai - test forms`
adds real UI, original UI-only callbacks, inventory-unit and original-stub checks.
Neither substitutes for the live gate. No injection or original Give action was
executed on this development computer.
