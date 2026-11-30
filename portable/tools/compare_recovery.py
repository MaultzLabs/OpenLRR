#!/usr/bin/env python3
"""Join the upstream Masterpiece address inventory to the local recovery ledger."""
import argparse
import csv
import hashlib
import io
import json
import re
from collections import Counter
from pathlib import Path

from function_board import MARK, CALL, ROOT, IMAGE_BASE, TEXT_START, TEXT_END, board, csv_text

UPSTREAM_COMMIT = "f206b92c470a7fd1a4b21edc1ea05c3d12229a19"
EXPORT_SHA256 = "83723abb1e60a3b543e48ef59a26ecb5d2e09c83f4baf8209eacb178efa20b3e"
INDEX_SHA256 = "572751edd0a620f5e34920d3730d1e1dda1026ec6fa5cf43f3e1ddfecdeaf227"
INDEX = ROOT / "portable/original-functions.csv"


def parse_export(data):
    if hashlib.sha256(data).hexdigest() != EXPORT_SHA256:
        raise ValueError("Source export digest differs from pinned Masterpiece inventory")
    lines = data.decode("utf-8-sig").splitlines()
    seen = {}
    for i, line in enumerate(lines):
        match = MARK.search(line)
        if not match:
            continue
        address = int(match[1], 16)
        declaration = CALL.search(lines[i + 1]) if i + 1 < len(lines) else None
        if not (TEXT_START <= address < TEXT_END and declaration and address not in seen):
            raise ValueError(f"Unexpected, duplicate or unparsed address at export line {i + 1}")
        seen[address] = (declaration[1], i + 1)
    return [(f"0x{address:08x}", f"0x{address - IMAGE_BASE:08x}", name, line)
            for address, (name, line) in sorted(seen.items())]


def compare(original, recovered):
    index = {r["address"]: r for r in original}
    local = {r["address"]: r for r in recovered}
    counts = Counter()
    result = []
    for address in sorted(index.keys() | local.keys()):
        symbol = index.get(address, {})
        source = local.get(address, {})
        relation = "both" if symbol and source else "upstream_only" if symbol else "local_only"
        availability = source.get("source_availability", "no_local_annotation")
        counts[relation] += 1
        if symbol:
            counts[f"original_{availability}"] += 1
        for key in ("portable_cpp", "portable_compile", "regression_tests",
                    "arm64_compile", "engine_integration", "original_behavior"):
            val = source.get(key)
            if symbol and val not in (None, "unknown"):
                counts[f"{key}_{val}"] += 1
        result.append((
            address, symbol.get("rva", f"0x{int(address, 16) - IMAGE_BASE:08x}"),
            symbol.get("original_symbol", ""), symbol.get("export_annotation_line", ""),
            relation, availability, source.get("original_function", ""), source.get("aliases", ""),
            source.get("decompilation", "not_established"),
            *(source.get(key, "unknown") for key in (
                "portable_cpp", "windows_dependencies_removed", "portable_compile",
                "regression_tests", "arm64_compile", "engine_integration", "original_behavior")),
            source.get("evidence", ""), source.get("source_locations", "")))
    return counts, result


def main():
    p = argparse.ArgumentParser(description=__doc__)
    p.add_argument("--upstream-export", type=Path, help="regenerate the checked-in index from the exact pinned source.h")
    p.add_argument("--output-dir", type=Path, help="output the joined CSV and JSON summary")
    p.add_argument("--check", action="store_true", help="validate index uniqueness, address range and expected row count")
    args = p.parse_args()
    if args.upstream_export:
        INDEX.write_text(csv_text(("address", "rva", "original_symbol", "export_annotation_line"),
                                  parse_export(args.upstream_export.read_bytes())), encoding="utf-8")
    index_data = INDEX.read_bytes()
    original = list(csv.DictReader(io.StringIO(index_data.decode("utf-8"))))
    if args.check:
        if hashlib.sha256(index_data).hexdigest() != INDEX_SHA256:
            p.exit(1, "Index differs from the pinned upstream export input\n")
        addresses = [int(r["address"], 16) for r in original]
        if len(addresses) != 2791 or sorted(set(addresses)) != addresses:
            p.exit(1, "Invalid original count, order, or address uniqueness\n")
        for r, address in zip(original, addresses):
            if (not TEXT_START <= address < TEXT_END or address - IMAGE_BASE != int(r["rva"], 16)
                    or not r["original_symbol"] or int(r["export_annotation_line"]) < 1):
                p.exit(1, "Invalid original address, symbol, or source line\n")
    recovered = list(csv.DictReader(io.StringIO(board(ROOT)["function-board.csv"])))
    counts, rows = compare(original, recovered)
    summary = {
        "upstream_commit": UPSTREAM_COMMIT,
        "original_inventory_count": len(original),
        "local_annotation_count": len(recovered),
        "union_count": len(rows),
        **dict(sorted(counts.items())),
    }
    result = json.dumps(summary, indent=2) + "\n"
    if args.output_dir:
        args.output_dir.mkdir(parents=True, exist_ok=True)
        columns = ("address", "rva", "original_symbol", "export_annotation_line",
                   "inventory_membership", "cpp_source_availability", "cpp_function", "cpp_aliases",
                   "decompilation", "portable_cpp", "windows_dependencies_removed", "portable_compile",
                   "regression_tests", "arm64_compile", "engine_integration", "original_behavior",
                   "evidence", "source_locations")
        (args.output_dir / "recovery-comparison.csv").write_text(csv_text(columns, rows), encoding="utf-8")
        (args.output_dir / "recovery-summary.json").write_text(result, encoding="utf-8")
    print(result, end="")


if __name__ == "__main__":
    main()
