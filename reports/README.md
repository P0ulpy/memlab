# Full-table assessment

The TSV reports contain one row for each of the **12,901** source CheatEntry
elements in the supplied Hexinton v8.0.4 file, identified by both ordinal and
original ID. IDs alone are not assumed unique.

- [Published-region baseline](hexinton-v8.0.4.tsv): no target attached.
- [Cinder Hollow snapshot](hexinton-v8.0.4-cinder.tsv): the standalone game attached.
- [Linked dropdown audit](hexinton-dropdown-links.tsv): all 1,350 original links,
  with 1,304 resolved and 46 unresolved at import. Resolution uses retained exact
  descriptions, including Unicode and trailing spaces; no original script runs.
  Unresolved names are retained and may resolve if records are created later.
  Refresh with `jaic build.jai - report`.

The [native execution engine](../docs/execution-engine.md) now implements a tested
subset, but this report is still an import/readability assessment, not an execution
certification of the original scripts.

The reports use the actual parser and pointer resolver. No scripts or patches
are executed to produce them. Statuses mean:

| Status | Meaning |
|---|---|
| `importable` | Data definition parses, without a verified live target. |
| `live-readable` | Data address resolves within the attached published region. This does **not** mean the game implements its semantics. |
| `unresolved` | Definition parses, but its pointer chain does not resolve in that snapshot. |
| `metadata-only` | Group recognized; hierarchy is retained in the native table tree. |
| `inspection-only` | Executable script retained for inspection; not executed by the loader. |
| `unsupported` | Type/encoding, offset expression, symbol, parent address, or attachment requirement cannot be resolved. See the reason column. |

## Direct support versus adaptation

MemLab now loads the unmodified large XML with the ordinary `Open table`
operation. The original `GameDataMan` and `WorldChrMan` data definitions resolve through generic
published-symbol lookup, not hardcoded record-ID aliases. Cinder Hollow implements
the original relative data offsets for name, level, four attributes, death count,
play time, currency, HP, FP, stamina, maximum values, character flags and
animation speed. See the [implemented gameplay fields](../standalone-souls/README.md).
The integration test edits these through the unmodified table.

The snapshot report contains 430 readable data entries, 251 unresolved pointer
records, 794 inspection-only scripts, 502 groups, and 10,924 unsupported entries.
Most readable entries are **not implemented gameplay features**. The report
does not promote zero-filled memory slots to functional compatibility.
The baseline, with no attachment, includes 7,337 syntactically importable
definitions; this includes native addresses that are not valid in the game's
published region. Its counts must not be interpreted as better compatibility.
Both reports retain each entry's original offset expressions.
Reasons distinguish native addresses outside the publisher, missing symbols,
unbound parent records, unsupported offset evaluation and data-size requirements.
The 207 zero-length byte-array markers are now accepted; their version-specific
addresses may still be unavailable. Runtime resizing up to 512 bytes is supported.

In the GUI, **Table entries** (Ctrl+6) displays every source record with search,
type/status filters, original ID, parent ordinal, address, offsets and an explicit
assessment. Select a script to read its source; select an imported data record
and choose **Edit selected watch** to reach the live editor. **Filter / refresh**
rechecks current readability. The page preserves all appended files, including
after an append; watch IDs are rebound to the actual live watch list.

Full binary compatibility remains unimplemented. The file assumes an existing
game image: signatures must find corresponding machine instructions; patches
assume those instructions' register/stack behavior; native calls require
functions with the expected ABI and semantics. Matching data addresses cannot
supply those missing executable behaviors. A data-only test target therefore
cannot establish full compatibility. There is no alternate record-ID remapper; imports always parse the original table definitions.

## Reproduce

Build MemLab at the repository root and Cinder Hollow in its own directory.
Run `jaic build.jai - test full-table` from the root. It opens the unchanged source file,
checks every report row, edits actual GameDataMan fields, verifies the game
observes the edits, and verifies that the source file's SHA-256 is unchanged.
It also checks real depth-buffer rendering, native GUI navigation, full-region
scanning and undo, arithmetic/symbolic offsets, pointer discovery, out-of-bounds
and invalid-chain rejection, and concurrent freeze enforcement. It also reads
and writes the original 264-byte FaceData blob and an original 20-hop pointer
record. The latter uses temporary data nodes in unused diagnostic space, not
implemented gameplay effects. It does not launch Elden Ring,
load embedded files, run the source table's scripts, or patch executable code.
