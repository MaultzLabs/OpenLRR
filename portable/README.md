# Standalone C++ port

The Windows-hook OpenLRR source in `src/openlrr` is the recovery reference.
The libraries in this tree avoid the Windows process image and are built and
linked on their own. This is not yet an executable game. The native Swift
reference stays separate; no retail assets are needed for these tests.

```sh
cmake -S portable -B build/portable -DCMAKE_BUILD_TYPE=Release
cmake --build build/portable --parallel
ctest --test-dir build/portable --output-on-failure

cmake -S portable -B build/portable-sanitized -DOPENLRR_SANITIZE=ON
cmake --build build/portable-sanitized --parallel
ctest --test-dir build/portable-sanitized --output-on-failure
```

Sandbox environments running under ptrace may require
`ASAN_OPTIONS=detect_leaks=0` for the sanitized test invocation. This leaves
ASan bounds and lifetime checks and UBSan enabled, but not leak checks.

On Apple Silicon configure with `-DCMAKE_OSX_ARCHITECTURES=arm64`, use a
fresh build directory and run the tests there before marking ARM64 evidence.
Do not count cross-compilation or a synthetic test as a retail-game check.

## Development status

See the [workstream board](STATUS.md) for implemented code and open work.

## Master function board

```sh
python3 portable/tools/compare_recovery.py --check --output-dir build/portable/board
python3 portable/tools/function_board.py --output-dir build/portable/board
```

The primary report `recovery-comparison.csv` joins every address in
`original-functions.csv` to local C++ annotations. The original index has
been generated from upstream's [pinned Ghidra-derived Masterpiece export](https://github.com/trigger-segfault/legorockraiders-analysis/blob/f206b92c470a7fd1a4b21edc1ea05c3d12229a19/data/source_dump/source.h).
It contains symbols and addresses, not binary code or decompiled bodies.
The local scan only counts addresses inside executable text; data/import
annotations such as `timeGetTime`'s IAT slot stay in the audit CSV. The
export is the documented function universe, not proof of an exhaustive
instruction-level census. Some originals have only declarations or bindings;
some annotations identify data. Inspect the unclassified CSV to review
parser omissions rather than silently dropping them from the audit trail.
A recovered body is source evidence only, not evidence of portable behavior.
The generated board and unresolved reports are reproducible and hash-pinned
in `function-board.lock`; the maintained verification ledger is
`function-evidence.csv`. Update the ledger only with a path, test, build, or
retail comparison that supports the stated field. Review changes and run
`python3 portable/tools/function_board.py --refresh-lock` to pin them.
Unknown fields are not counted as verified. Only explicit feature-level
acceptance evidence can establish integration and original gameplay parity.
